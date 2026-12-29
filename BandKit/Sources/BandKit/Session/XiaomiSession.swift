import Foundation
import Security

/// Manages the lifecycle of the Xiaomi Vela BLE V2 session:
/// prioritized serialized queue -> L1 session -> mutual auth -> System / Watchface / MASS commands.
///
/// Security invariant: Auth Keys and session keys stay strictly in memory or the iOS Keychain
/// and are never written to disk or logs. No firmware/OTA commands exist intentionally.
@MainActor
public final class XiaomiSession {
    public typealias LogHandler = (SanitizedLogEntry) -> Void
    public typealias RandomProvider = (Int) -> Data

    struct InFlightFrame {
        let seq: UInt8
        let encoded: Data
        var sentAt: Date
        var retries: Int
        var partNumber: Int?
    }

    struct PendingWaiter<T> {
        let id: UUID
        let continuation: CheckedContinuation<T, Error>
        var timeoutTask: Task<Void, Never>?
    }

    struct QueuedDataWrite {
        let frame: Data
        let completion: CheckedContinuation<Void, Error>?
    }

    let transport: BLETransport
    let patience: TimeInterval
    let maxRetries: Int
    private let randomProvider: RandomProvider
    private let onLog: LogHandler?

    var parser = L1StreamParser()
    var inFlight: [InFlightFrame] = []
    var windowWaiters: [CheckedContinuation<Void, Error>] = []
    var drainWaiters: [CheckedContinuation<Void, Error>] = []
    var drainTimeoutTask: Task<Void, Never>?
    var nextTxSeq: UInt8 = 0
    var expectedRxSeq: UInt8?
    var effectiveWindow = 4
    var negotiatedMPS: Int = Int(XiaomiConstants.l1DefaultMPS)
    var negotiatedSendTimeoutMs: UInt16?
    var activePatienceOverride: TimeInterval?
    var lastNakSeq: UInt8?
    var lastNakTime: Date?
    var retransmitTask: Task<Void, Never>?

    var controlWriteQueue: [Data] = []
    var dataWriteQueue: [QueuedDataWrite] = []
    var isDrainingWrites = false

    var sessionKeys: SessionKeys?
    var encryptionInitialized = false
    var isOperating = false

    var sessionReadyWaiter: PendingWaiter<Void>?
    var authVerifyWaiter: PendingWaiter<WearPacketEnvelope>?
    var authConfirmWaiter: PendingWaiter<WearPacketEnvelope>?
    var deviceInfoWaiter: PendingWaiter<WearPacketEnvelope>?
    var deviceStatusWaiter: PendingWaiter<WearPacketEnvelope>?

    var watchfaceListWaiter: PendingWaiter<WearPacketEnvelope>?
    var watchfaceSetWaiter: PendingWaiter<WearPacketEnvelope>?
    var watchfaceRemoveWaiter: PendingWaiter<WearPacketEnvelope>?
    var watchfacePrepareWaiter: PendingWaiter<WearPacketEnvelope>?
    var watchfaceInstallResultWaiter: PendingWaiter<WearPacketEnvelope>?
    var bufferedInstallResult: WearPacketEnvelope?
    var isAwaitingInstallResult = false
    var massPrepareWaiter: PendingWaiter<WearPacketEnvelope>?

    var onMassPartAcked: ((Int) -> Void)?
    var highestSentMassPart = 0

    public var phase: SessionPhase = .idle
    public internal(set) var lastDeviceInfo: DeviceInfo?
    public internal(set) var lastBattery: DeviceBattery?
    public internal(set) var lastInstalledWatchfaces: [InstalledWatchface] = []

    var effectivePatience: TimeInterval {
        activePatienceOverride ?? patience
    }

    public init(
        transport: BLETransport,
        patience: TimeInterval = 5.0,
        maxRetries: Int = 3,
        randomProvider: @escaping RandomProvider = XiaomiSession.secureRandomBytes,
        onLog: LogHandler? = nil
    ) {
        self.transport = transport
        self.patience = patience
        self.maxRetries = maxRetries
        self.randomProvider = randomProvider
        self.onLog = onLog
        self.transport.onReceiveBLEData = { [weak self] data in
            self?.handleIncomingBLEData(data)
        }
    }

    deinit {
        retransmitTask?.cancel()
        drainTimeoutTask?.cancel()
    }

    public func start(
        authKey: Data,
        companionType: CompanionDeviceType = .ios,
        appDeviceID: String? = nil
    ) async throws -> (DeviceInfo, DeviceBattery) {
        guard authKey.count == 16 else { throw SessionError.invalidAuthKey }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        resetStateOnly()
        transport.onReceiveBLEData = { [weak self] data in
            self?.handleIncomingBLEData(data)
        }
        startRetransmitLoop()

        do {
            phase = .startingL1
            try await openL1Session()

            phase = .authenticating
            try await authenticate(
                authKey: authKey,
                companionType: companionType,
                appDeviceID: appDeviceID
            )

            phase = .readingStatus
            let info = try await fetchDeviceInfo()
            let battery = try await fetchBattery()
            lastDeviceInfo = info
            lastBattery = battery
            phase = .authenticated
            log("Phase 1 completed: device info and battery read successfully")
            return (info, battery)
        } catch {
            phase = .failed(error.localizedDescription)
            log("Session error: \(error.localizedDescription)")
            resetStateOnly()
            throw error
        }
    }

    public func refreshDeviceInfo() async throws -> DeviceInfo {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        let info = try await fetchDeviceInfo()
        lastDeviceInfo = info
        return info
    }

    public func refreshBattery() async throws -> DeviceBattery {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        let battery = try await fetchBattery()
        lastBattery = battery
        return battery
    }

    public func reset() {
        resetStateOnly()
        phase = .idle
        log("Session reset")
    }

    // MARK: - L1 Session & Authentication

    private func openL1Session() async throws {
        let params = SarLinkParams.ble(maxWriteLength: transport.maxWriteLength)
        effectiveWindow = params.txWin
        let config = L1SessionConfig(
            opcode: L1SessionConfig.opcodeStartRequest,
            version: XiaomiConstants.l1ProtocolVersion,
            maxPacketSize: XiaomiConstants.l1DefaultMPS,
            txWin: UInt16(params.txWin),
            sendTimeoutMs: params.sendTimeoutMs
        )
        let frame = L1Frame(type: .sessionConfig, seq: 0, payload: config.encode()).encode()
        log("Sending L1StartReq (txWin=\(params.txWin), timeoutMs=\(params.sendTimeoutMs))")

        let perAttempt = max(0.3, min(4.0, patience))
        for attempt in 1...3 {
            do {
                try await waitForL1Start(encodedFrame: frame, timeoutSeconds: perAttempt)
                log("L1 session opened (win=\(effectiveWindow), mps=\(negotiatedMPS))")
                return
            } catch SessionError.timeout {
                log("L1StartRsp not received (attempt \(attempt)/3)")
            }
        }
        throw SessionError.timeout(BandKitL10n.string("L1 session start"))
    }

    private func waitForL1Start(encodedFrame: Data, timeoutSeconds: TimeInterval) async throws {
        let waiterID = UUID()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.failSessionWaiterIfMatching(id: waiterID, error: SessionError.timeout(BandKitL10n.string("L1StartRsp response")))
            }
            sessionReadyWaiter = PendingWaiter(id: waiterID, continuation: continuation, timeoutTask: timeoutTask)
            enqueueControlFrame(encodedFrame)
        }
    }

    private func authenticate(
        authKey: Data,
        companionType: CompanionDeviceType,
        appDeviceID: String?
    ) async throws {
        let appRandom = randomProvider(16)
        guard appRandom.count == 16 else {
            throw SessionError.protocolError(BandKitL10n.string("random nonce generation failed"))
        }

        let verifyPayload = WearMessages.buildAuthAppVerify(
            appRandom: appRandom,
            appDeviceID: appDeviceID
        )
        log("Auth step 1: sending AUTH_VERIFY (type=1, id=26)")
        let verifyReply = try await sendAndAwaitPacket(
            l2Data: L2Packet.encodePlain(channel: .pb, payload: verifyPayload),
            step: BandKitL10n.string("AUTH_VERIFY response"),
            assign: { self.authVerifyWaiter = $0 }
        )

        guard let accountData1 = verifyReply.account else {
            throw SessionError.authRejected(BandKitL10n.string("AUTH_VERIFY response missing account payload"))
        }
        let (deviceRandom, deviceSign) = try parseVerifySafely(accountData: accountData1)
        guard deviceRandom.count == 16, deviceSign.count == 32 else {
            throw SessionError.authRejected(BandKitL10n.string("invalid nonce or signature length"))
        }

        let keys = try XiaomiCrypto.deriveSessionKeys(
            authKey: authKey,
            appRandom: appRandom,
            deviceRandom: deviceRandom
        )
        var verifyCheckMsg = Data(capacity: 32)
        verifyCheckMsg.append(deviceRandom)
        verifyCheckMsg.append(appRandom)
        let expectedDeviceSign = XiaomiCrypto.hmacSHA256(key: keys.decKey, message: verifyCheckMsg)
        guard XiaomiCrypto.constantTimeEqual(expectedDeviceSign, deviceSign) else {
            throw SessionError.wrongAuthKey
        }
        log("Auth step 1: band signature verified")

        var appSignMsg = Data(capacity: 32)
        appSignMsg.append(appRandom)
        appSignMsg.append(deviceRandom)
        let appSign = XiaomiCrypto.hmacSHA256(key: keys.encKey, message: appSignMsg)

        let companionPlain = WearMessages.encodeCompanionDevice(
            type: companionType,
            deviceName: "Dialcraft"
        )
        let ccmNonce = try XiaomiCrypto.buildAuthConfirmNonce(encNonce4: keys.encNonce)
        let encryptedCompanion = try XiaomiCrypto.aes128CCMEncrypt(
            key: keys.encKey,
            nonce: ccmNonce,
            plaintext: companionPlain
        )

        sessionKeys = keys
        let confirmPayload = WearMessages.buildAuthAppConfirm(
            appSign: appSign,
            encryptedCompanionDevice: encryptedCompanion
        )
        log("Auth step 2: sending AUTH_CONFIRM (type=1, id=27, companion=\(companionType.displayName))")
        let confirmReply = try await sendAndAwaitPacket(
            l2Data: L2Packet.encodePlain(channel: .pb, payload: confirmPayload),
            step: BandKitL10n.string("AUTH_CONFIRM response"),
            assign: { self.authConfirmWaiter = $0 }
        )

        if let topErr = confirmReply.errorCode, topErr != 0 {
            sessionKeys = nil
            throw SessionError.authRejected(BandKitL10n.format("top-level error %d", Int(topErr)))
        }
        guard let accountData2 = confirmReply.account else {
            sessionKeys = nil
            throw SessionError.authRejected(BandKitL10n.string("AUTH_CONFIRM response missing account payload"))
        }
        let accepted = try parseConfirmSafely(accountData: accountData2)
        guard accepted else {
            sessionKeys = nil
            throw SessionError.wrongAuthKey
        }

        encryptionInitialized = true
        log("Authentication completed; subsequent commands encrypted with AES-128-CTR")
    }

    private func fetchDeviceInfo() async throws -> DeviceInfo {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildGetDeviceInfo()
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Requesting device info (type=2, id=2)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: BandKitL10n.string("device info"),
            assign: { self.deviceInfoWaiter = $0 }
        )
        guard let systemData = reply.system else {
            throw SessionError.protocolError(BandKitL10n.string("GET_DEVICE_INFO response missing system payload"))
        }
        let info = try WearMessages.parseDeviceInfo(systemData: systemData)
        log("Device info read: model=\(info.model), firmware=\(info.firmwareVersion)")
        return info
    }

    private func fetchBattery() async throws -> DeviceBattery {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildGetDeviceStatus()
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Requesting battery status (type=2, id=1)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: BandKitL10n.string("battery status"),
            assign: { self.deviceStatusWaiter = $0 }
        )
        guard let systemData = reply.system else {
            throw SessionError.protocolError(BandKitL10n.string("GET_DEVICE_STATUS response missing system payload"))
        }
        let battery = try WearMessages.parseDeviceStatus(systemData: systemData)
        log("Battery read: \(battery.capacity)%")
        return battery
    }

    // MARK: - Helpers

    private func parseVerifySafely(accountData: Data) throws -> (Data, Data) {
        do {
            return try WearMessages.parseAuthDeviceVerify(accountData: accountData)
        } catch WearMessageError.accountError(let code) {
            throw SessionError.authRejected(BandKitL10n.format("account error %llu", code))
        }
    }

    private func parseConfirmSafely(accountData: Data) throws -> Bool {
        do {
            return try WearMessages.parseAuthDeviceConfirm(accountData: accountData)
        } catch WearMessageError.accountError(let code) {
            throw SessionError.authRejected(BandKitL10n.format("account error %llu", code))
        }
    }

    func log(_ message: String) {
        onLog?(SanitizedLogEntry(message: message))
    }

    public nonisolated static func secureRandomBytes(count: Int) -> Data {
        guard count > 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
        }
        var generator = SystemRandomNumberGenerator()
        for i in 0..<count {
            bytes[i] = UInt8.random(in: 0...255, using: &generator)
        }
        return Data(bytes)
    }
}
