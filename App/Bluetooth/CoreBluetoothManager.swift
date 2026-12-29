import BandKit
import CoreBluetooth
import Foundation

struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int?
    let isSystemConnected: Bool
    let advertisesFE95: Bool
}

struct GATTCharacteristicInfo: Identifiable, Equatable {
    let id: String
    let uuid: String
    let properties: [String]
}

struct GATTServiceInfo: Identifiable, Equatable {
    let id: String
    let uuid: String
    let characteristics: [GATTCharacteristicInfo]
}

enum BluetoothError: LocalizedError {
    case bluetoothUnavailable(CBManagerState)
    case deviceNotFound
    case connectTimeout
    case discoveryTimeout
    case notifyTimeout
    case missingXiaomiV2Characteristics(found: [String])
    case disconnected
    case writeTimeout

    var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let state):
            return String(format: String(localized: "Bluetooth unavailable (state %d). Check permissions and Bluetooth status."), state.rawValue)
        case .deviceNotFound:
            return String(localized: "BLE device not found. Run a new scan.")
        case .connectTimeout:
            return String(localized: "BLE connection timed out. Force-close Mi Fitness and keep the band nearby.")
        case .discoveryTimeout:
            return String(localized: "Timed out while reading GATT services.")
        case .notifyTimeout:
            return String(localized: "Timed out enabling notifications on 005E (pairing prompt may be incomplete).")
        case .missingXiaomiV2Characteristics(let found):
            let list = found.isEmpty ? String(localized: "none") : found.joined(separator: ", ")
            return String(format: String(localized: "Xiaomi BLE V2 characteristics (005E/005F) not found under FE95. Found: %@."), list)
        case .disconnected:
            return String(localized: "Peripheral disconnected.")
        case .writeTimeout:
            return String(localized: "BLE write without response timed out (CoreBluetooth backpressure).")
        }
    }
}

/// Gestore CoreBluetooth per scoperta, ispezione GATT e trasporto BLE V2 verso Xiaomi Smart Band 11.
/// UUID e flusso di probe/backpressure basati su:
/// - Gadgetbridge: XiaomiUuids.java (`FE95`, `005E`, `005F`)
/// - AstroBox-NG-Module-Bluetooth: src/stdimp.rs (righe 378-381, 503-534, 788-825, 920-942)
@MainActor
final class CoreBluetoothManager: NSObject, ObservableObject, BLETransport {
    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var isScanning = false
    @Published private(set) var isConnected = false
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var discoveredDevices: [DiscoveredDevice] = []
    @Published private(set) var gattServices: [GATTServiceInfo] = []
    @Published private(set) var hasRequiredV2Characteristics = false

    var onReceiveBLEData: ((Data) -> Void)?
    var onLog: ((SanitizedLogEntry) -> Void)?
    var onUnexpectedDisconnect: ((String) -> Void)?

    var maxWriteLength: Int {
        guard let peripheral = activePeripheral else { return 20 }
        let len = peripheral.maximumWriteValueLength(for: .withoutResponse)
        return len > 0 ? len : 20
    }

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var activePeripheral: CBPeripheral?
    private var rxCharacteristic: CBCharacteristic?
    private var txCharacteristic: CBCharacteristic?
    private var probeCharacteristic: CBCharacteristic?

    private var scanStopTask: Task<Void, Never>?
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var connectWaiterID: UUID?
    private var connectTimeoutTask: Task<Void, Never>?
    private var serviceDiscoveryContinuation: CheckedContinuation<Void, Error>?
    private var serviceDiscoveryWaiterID: UUID?
    private var serviceDiscoveryTimeoutTask: Task<Void, Never>?
    private var pendingCharServices = Set<CBUUID>()
    private var charDiscoveryContinuation: CheckedContinuation<Void, Error>?
    private var charDiscoveryWaiterID: UUID?
    private var charDiscoveryTimeoutTask: Task<Void, Never>?
    private var notifyContinuation: CheckedContinuation<Void, Error>?
    private var notifyWaiterID: UUID?
    private var notifyTimeoutTask: Task<Void, Never>?
    private var probeContinuation: CheckedContinuation<Void, Never>?
    private var probeWaiterID: UUID?
    private var probeTimeoutTask: Task<Void, Never>?

    override init() {
        super.init()
        self.central = CBCentralManager(delegate: self, queue: .main)
    }

    func refreshDevices() {
        guard central.state == .poweredOn else {
            log("Bluetooth not ready (state=\(central.state.rawValue))")
            return
        }

        stopScan()
        discoveredDevices.removeAll()

        let fe95 = CBUUID(string: XiaomiConstants.xiaomiServiceShortUUID)
        let systemConnected = central.retrieveConnectedPeripherals(withServices: [fe95])
        for peripheral in systemConnected {
            peripherals[peripheral.identifier] = peripheral
            upsertDevice(
                id: peripheral.identifier,
                name: peripheral.name ?? "Connected FE95 Device",
                rssi: nil,
                isSystemConnected: true,
                advertisesFE95: true
            )
        }
        if !systemConnected.isEmpty {
            log("Found \(systemConnected.count) FE95 device(s) already connected to iOS")
        }

        isScanning = true
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        log("BLE scan started (10 seconds)")

        scanStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stopScan()
        }
    }

    func stopScan() {
        scanStopTask?.cancel()
        scanStopTask = nil
        if isScanning {
            central.stopScan()
            isScanning = false
            log("BLE scan finished")
        }
    }

    /// Connette la periferica e legge tutti i servizi/caratteristiche GATT (utile anche senza Auth Key).
    func connectAndInspect(deviceID: UUID) async throws {
        guard central.state == .poweredOn else {
            throw BluetoothError.bluetoothUnavailable(central.state)
        }
        guard let peripheral = peripherals[deviceID] else {
            throw BluetoothError.deviceNotFound
        }

        stopScan()
        disconnect()

        activePeripheral = peripheral
        peripheral.delegate = self
        gattServices.removeAll()
        rxCharacteristic = nil
        txCharacteristic = nil
        probeCharacteristic = nil
        hasRequiredV2Characteristics = false

        log("Connecting BLE to \(peripheral.name ?? "Xiaomi Band")...")
        try await waitForConnect(peripheral: peripheral, timeoutSeconds: 25)
        isConnected = true
        connectedDeviceName = peripheral.name ?? "Xiaomi Band"
        log("Link-layer connection established")

        try await discoverAllServices(peripheral: peripheral, timeoutSeconds: 20)
        try await discoverAllCharacteristics(peripheral: peripheral, timeoutSeconds: 20)
        resolveXiaomiCharacteristics(peripheral: peripheral)

        let totalChars = gattServices.reduce(0) { $0 + $1.characteristics.count }
        log("GATT discovery complete: \(gattServices.count) services, \(totalChars) characteristics")
    }

    /// Abilita le notifiche su 005E ed esegue la lettura probe opzionale su 0050 per completare
    /// l'eventuale popup di pairing BLE prima dell'handshake L1.
    func prepareXiaomiV2Channel() async throws {
        guard let peripheral = activePeripheral, isConnected else {
            throw BluetoothError.disconnected
        }
        guard let rxChar = rxCharacteristic, txCharacteristic != nil else {
            let fe95Chars = gattServices
                .filter { XiaomiConstants.uuidMatchesKeyword($0.uuid, keyword: XiaomiConstants.xiaomiServiceShortUUID) }
                .flatMap(\.characteristics)
                .map(\.uuid)
            throw BluetoothError.missingXiaomiV2Characteristics(found: fe95Chars)
        }

        log("Enabling notifications on RX (\(rxChar.uuid.uuidString))...")
        try await enableNotifications(peripheral: peripheral, characteristic: rxChar, timeoutSeconds: 20)
        log("Notifications enabled; maxWriteLength=\(maxWriteLength) bytes")

        if let probeChar = probeCharacteristic, probeChar.properties.contains(.read) {
            log("Reading probe on \(probeChar.uuid.uuidString) to finish iOS pairing if needed...")
            await readProbeBestEffort(peripheral: peripheral, characteristic: probeChar, timeoutSeconds: 15)
            log("Probe complete")
        }
    }

    func disconnect() {
        resetConnectionAndFailWaiters(error: BluetoothError.disconnected, cancelPeripheral: true)
    }

    private func resetConnectionAndFailWaiters(error: Error, cancelPeripheral: Bool) {
        connectTimeoutTask?.cancel(); connectTimeoutTask = nil; connectWaiterID = nil
        serviceDiscoveryTimeoutTask?.cancel(); serviceDiscoveryTimeoutTask = nil; serviceDiscoveryWaiterID = nil
        charDiscoveryTimeoutTask?.cancel(); charDiscoveryTimeoutTask = nil; charDiscoveryWaiterID = nil
        notifyTimeoutTask?.cancel(); notifyTimeoutTask = nil; notifyWaiterID = nil
        probeTimeoutTask?.cancel(); probeTimeoutTask = nil; probeWaiterID = nil
        pendingCharServices.removeAll()

        if let cont = connectContinuation {
            connectContinuation = nil
            cont.resume(throwing: error)
        }
        if let cont = serviceDiscoveryContinuation {
            serviceDiscoveryContinuation = nil
            cont.resume(throwing: error)
        }
        if let cont = charDiscoveryContinuation {
            charDiscoveryContinuation = nil
            cont.resume(throwing: error)
        }
        if let cont = notifyContinuation {
            notifyContinuation = nil
            cont.resume(throwing: error)
        }
        if let cont = probeContinuation {
            probeContinuation = nil
            cont.resume()
        }

        let peripheralToCancel = activePeripheral
        activePeripheral = nil
        rxCharacteristic = nil
        txCharacteristic = nil
        probeCharacteristic = nil
        isConnected = false
        connectedDeviceName = nil
        hasRequiredV2Characteristics = false
        gattServices.removeAll()
        if cancelPeripheral, let peripheralToCancel {
            central.cancelPeripheralConnection(peripheralToCancel)
        }
    }

    func sendBLEChunks(_ chunks: [Data]) async throws {
        guard let peripheral = activePeripheral, isConnected, let txChar = txCharacteristic else {
            throw BluetoothError.disconnected
        }

        let writeType: CBCharacteristicWriteType =
            txChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse

        for chunk in chunks {
            guard isConnected,
                  let current = activePeripheral,
                  current === peripheral,
                  let currentTx = txCharacteristic,
                  currentTx === txChar else {
                throw BluetoothError.disconnected
            }
            if writeType == .withoutResponse {
                try await waitUntilReadyToWriteWithoutResponse(peripheral: current, budgetSeconds: 8.0)
                guard isConnected,
                      let stillCurrent = activePeripheral,
                      stillCurrent === peripheral,
                      let stillTx = txCharacteristic,
                      stillTx === txChar else {
                    throw BluetoothError.disconnected
                }
            }
            current.writeValue(chunk, for: txChar, type: writeType)
        }
    }

    // MARK: - Async CoreBluetooth Helpers

    private func waitForConnect(peripheral: CBPeripheral, timeoutSeconds: TimeInterval) async throws {
        let waiterID = UUID()
        try await withCheckedThrowingContinuation { continuation in
            connectWaiterID = waiterID
            connectContinuation = continuation
            connectTimeoutTask?.cancel()
            connectTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, self.connectWaiterID == waiterID,
                      let cont = self.connectContinuation else { return }
                self.connectContinuation = nil
                self.connectWaiterID = nil
                self.connectTimeoutTask = nil
                self.central.cancelPeripheralConnection(peripheral)
                cont.resume(throwing: BluetoothError.connectTimeout)
            }
            central.connect(peripheral, options: nil)
        }
    }

    private func discoverAllServices(peripheral: CBPeripheral, timeoutSeconds: TimeInterval) async throws {
        let waiterID = UUID()
        try await withCheckedThrowingContinuation { continuation in
            serviceDiscoveryWaiterID = waiterID
            serviceDiscoveryContinuation = continuation
            serviceDiscoveryTimeoutTask?.cancel()
            serviceDiscoveryTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, self.serviceDiscoveryWaiterID == waiterID,
                      let cont = self.serviceDiscoveryContinuation else { return }
                self.serviceDiscoveryContinuation = nil
                self.serviceDiscoveryWaiterID = nil
                self.serviceDiscoveryTimeoutTask = nil
                cont.resume(throwing: BluetoothError.discoveryTimeout)
            }
            peripheral.discoverServices(nil)
        }
    }

    private func discoverAllCharacteristics(peripheral: CBPeripheral, timeoutSeconds: TimeInterval) async throws {
        let services = peripheral.services ?? []
        guard !services.isEmpty else { return }
        pendingCharServices = Set(services.map(\.uuid))
        let waiterID = UUID()

        try await withCheckedThrowingContinuation { continuation in
            charDiscoveryWaiterID = waiterID
            charDiscoveryContinuation = continuation
            charDiscoveryTimeoutTask?.cancel()
            charDiscoveryTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, self.charDiscoveryWaiterID == waiterID,
                      let cont = self.charDiscoveryContinuation else { return }
                self.charDiscoveryContinuation = nil
                self.charDiscoveryWaiterID = nil
                self.charDiscoveryTimeoutTask = nil
                self.pendingCharServices.removeAll()
                cont.resume(throwing: BluetoothError.discoveryTimeout)
            }
            for service in services {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    private func enableNotifications(
        peripheral: CBPeripheral,
        characteristic: CBCharacteristic,
        timeoutSeconds: TimeInterval
    ) async throws {
        let waiterID = UUID()
        try await withCheckedThrowingContinuation { continuation in
            notifyWaiterID = waiterID
            notifyContinuation = continuation
            notifyTimeoutTask?.cancel()
            notifyTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, self.notifyWaiterID == waiterID,
                      let cont = self.notifyContinuation else { return }
                self.notifyContinuation = nil
                self.notifyWaiterID = nil
                self.notifyTimeoutTask = nil
                cont.resume(throwing: BluetoothError.notifyTimeout)
            }
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    private func readProbeBestEffort(
        peripheral: CBPeripheral,
        characteristic: CBCharacteristic,
        timeoutSeconds: TimeInterval
    ) async {
        let waiterID = UUID()
        await withCheckedContinuation { continuation in
            probeWaiterID = waiterID
            probeContinuation = continuation
            probeTimeoutTask?.cancel()
            probeTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, self.probeWaiterID == waiterID,
                      let cont = self.probeContinuation else { return }
                self.probeContinuation = nil
                self.probeWaiterID = nil
                self.probeTimeoutTask = nil
                self.log("Probe 0050 read timed out (continuing)")
                cont.resume()
            }
            peripheral.readValue(for: characteristic)
        }
    }

    private func waitUntilReadyToWriteWithoutResponse(
        peripheral: CBPeripheral,
        budgetSeconds: TimeInterval
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .milliseconds(Int(budgetSeconds * 1000)))
        while !peripheral.canSendWriteWithoutResponse {
            guard isConnected else { throw BluetoothError.disconnected }
            if clock.now >= deadline {
                throw BluetoothError.writeTimeout
            }
            try await Task.sleep(nanoseconds: 80_000_000)
        }
    }

    private func resolveXiaomiCharacteristics(peripheral: CBPeripheral) {
        var collected: [GATTServiceInfo] = []
        for service in peripheral.services ?? [] {
            let serviceUUID = service.uuid.uuidString
            let isXiaomi = XiaomiConstants.uuidMatchesKeyword(
                serviceUUID,
                keyword: XiaomiConstants.xiaomiServiceShortUUID
            )
            let chars = (service.characteristics ?? []).map { char -> GATTCharacteristicInfo in
                let uuidStr = char.uuid.uuidString
                if isXiaomi {
                    if XiaomiConstants.uuidMatchesKeyword(uuidStr, keyword: XiaomiConstants.bleV2RxKeyword) {
                        rxCharacteristic = char
                    } else if XiaomiConstants.uuidMatchesKeyword(uuidStr, keyword: XiaomiConstants.bleV2TxKeyword) {
                        txCharacteristic = char
                    } else if XiaomiConstants.uuidMatchesKeyword(uuidStr, keyword: XiaomiConstants.bleV2ServiceProbeKeyword) {
                        probeCharacteristic = char
                    }
                }
                return GATTCharacteristicInfo(
                    id: "\(serviceUUID)/\(uuidStr)",
                    uuid: uuidStr,
                    properties: Self.describeProperties(char.properties)
                )
            }
            collected.append(
                GATTServiceInfo(id: serviceUUID, uuid: serviceUUID, characteristics: chars)
            )
        }
        gattServices = collected.sorted { lhs, rhs in
            let lFe = XiaomiConstants.uuidMatchesKeyword(lhs.uuid, keyword: XiaomiConstants.xiaomiServiceShortUUID)
            let rFe = XiaomiConstants.uuidMatchesKeyword(rhs.uuid, keyword: XiaomiConstants.xiaomiServiceShortUUID)
            if lFe != rFe { return lFe }
            return lhs.uuid < rhs.uuid
        }
        hasRequiredV2Characteristics = (rxCharacteristic != nil && txCharacteristic != nil)
    }

    private func upsertDevice(
        id: UUID,
        name: String,
        rssi: Int?,
        isSystemConnected: Bool,
        advertisesFE95: Bool
    ) {
        let entry = DiscoveredDevice(
            id: id,
            name: name,
            rssi: rssi,
            isSystemConnected: isSystemConnected,
            advertisesFE95: advertisesFE95
        )
        if let index = discoveredDevices.firstIndex(where: { $0.id == id }) {
            let existing = discoveredDevices[index]
            discoveredDevices[index] = DiscoveredDevice(
                id: id,
                name: name.isEmpty ? existing.name : name,
                rssi: rssi ?? existing.rssi,
                isSystemConnected: existing.isSystemConnected || isSystemConnected,
                advertisesFE95: existing.advertisesFE95 || advertisesFE95
            )
        } else {
            discoveredDevices.append(entry)
        }
        discoveredDevices.sort { lhs, rhs in
            if lhs.advertisesFE95 != rhs.advertisesFE95 { return lhs.advertisesFE95 }
            if lhs.isSystemConnected != rhs.isSystemConnected { return lhs.isSystemConnected }
            let lBand = lhs.name.localizedCaseInsensitiveContains("Band")
            let rBand = rhs.name.localizedCaseInsensitiveContains("Band")
            if lBand != rBand { return lBand }
            return (lhs.rssi ?? -127) > (rhs.rssi ?? -127)
        }
    }

    private func log(_ message: String) {
        onLog?(SanitizedLogEntry(message: message))
    }

    private static func describeProperties(_ props: CBCharacteristicProperties) -> [String] {
        var names: [String] = []
        if props.contains(.read) { names.append("Read") }
        if props.contains(.write) { names.append("Write") }
        if props.contains(.writeWithoutResponse) { names.append("WriteNoResp") }
        if props.contains(.notify) { names.append("Notify") }
        if props.contains(.indicate) { names.append("Indicate") }
        return names
    }
}

// MARK: - CBCentralManagerDelegate

extension CoreBluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            self.bluetoothState = state
            self.log("Bluetooth state: \(state.rawValue)")
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? "Unnamed"
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let hasFE95 = serviceUUIDs.contains {
            XiaomiConstants.uuidMatchesKeyword($0.uuidString, keyword: XiaomiConstants.xiaomiServiceShortUUID)
        }
        let rssiValue = RSSI.intValue == 127 ? nil : RSSI.intValue

        MainActor.assumeIsolated {
            self.peripherals[peripheral.identifier] = peripheral
            self.upsertDevice(
                id: peripheral.identifier,
                name: advertisedName,
                rssi: rssiValue,
                isSystemConnected: false,
                advertisesFE95: hasFE95
            )
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            self.connectTimeoutTask?.cancel()
            self.connectTimeoutTask = nil
            self.connectWaiterID = nil
            self.isConnected = true
            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume()
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            self.connectTimeoutTask?.cancel()
            self.connectTimeoutTask = nil
            self.connectWaiterID = nil
            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume(throwing: error ?? BluetoothError.disconnected)
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let detail = error?.localizedDescription ?? "disconnected by device"
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            let hadActiveLink = self.isConnected || self.connectContinuation != nil
                || self.serviceDiscoveryContinuation != nil || self.charDiscoveryContinuation != nil
                || self.notifyContinuation != nil || self.probeContinuation != nil
            self.resetConnectionAndFailWaiters(error: BluetoothError.disconnected, cancelPeripheral: false)
            if hadActiveLink {
                self.onUnexpectedDisconnect?(detail)
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension CoreBluetoothManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            self.serviceDiscoveryTimeoutTask?.cancel()
            self.serviceDiscoveryTimeoutTask = nil
            self.serviceDiscoveryWaiterID = nil
            guard let cont = self.serviceDiscoveryContinuation else { return }
            self.serviceDiscoveryContinuation = nil
            if let error {
                cont.resume(throwing: error)
            } else {
                cont.resume()
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        let serviceUUID = service.uuid
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if let error, let cont = self.charDiscoveryContinuation {
                self.charDiscoveryTimeoutTask?.cancel()
                self.charDiscoveryTimeoutTask = nil
                self.charDiscoveryWaiterID = nil
                self.charDiscoveryContinuation = nil
                self.pendingCharServices.removeAll()
                cont.resume(throwing: error)
                return
            }
            self.pendingCharServices.remove(serviceUUID)
            if self.pendingCharServices.isEmpty, let cont = self.charDiscoveryContinuation {
                self.charDiscoveryTimeoutTask?.cancel()
                self.charDiscoveryTimeoutTask = nil
                self.charDiscoveryWaiterID = nil
                self.charDiscoveryContinuation = nil
                cont.resume()
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier,
                  characteristic.uuid == self.rxCharacteristic?.uuid else { return }
            self.notifyTimeoutTask?.cancel()
            self.notifyTimeoutTask = nil
            self.notifyWaiterID = nil
            guard let cont = self.notifyContinuation else { return }
            self.notifyContinuation = nil
            if let error {
                cont.resume(throwing: error)
            } else if !characteristic.isNotifying {
                cont.resume(throwing: BluetoothError.notifyTimeout)
            } else {
                cont.resume()
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        let value = characteristic.value
        let uuid = characteristic.uuid
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if let probe = self.probeCharacteristic, uuid == probe.uuid, let cont = self.probeContinuation {
                self.probeTimeoutTask?.cancel()
                self.probeTimeoutTask = nil
                self.probeWaiterID = nil
                self.probeContinuation = nil
                if let error {
                    self.log("Probe read failed: \(error.localizedDescription)")
                }
                cont.resume()
                return
            }
            if let rx = self.rxCharacteristic, uuid == rx.uuid {
                if let error {
                    self.log("RX notification error: \(error.localizedDescription)")
                } else if let value {
                    self.onReceiveBLEData?(value)
                }
            }
        }
    }
}
