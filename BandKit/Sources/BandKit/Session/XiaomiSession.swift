import Foundation
import Security

/// Gestisce il ciclo di vita della sessione sul canale BLE V2 Xiaomi Vela:
/// coda serializzata prioritaria -> sessione L1 -> auth mutua -> comandi System / Watchface / MASS.
///
/// Regola di sicurezza: la Auth Key e le chiavi di sessione non vengono mai salvate su disco
/// ne' scritte nei log. Nessun comando firmware/OTA e' presente intenzionalmente.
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

    private struct QueuedDataWrite {
        let frame: Data
        let completion: CheckedContinuation<Void, Error>?
    }

    let transport: BLETransport
    let patience: TimeInterval
    let maxRetries: Int
    private let randomProvider: RandomProvider
    private let onLog: LogHandler?

    private var parser = L1StreamParser()
    private var inFlight: [InFlightFrame] = []
    private var windowWaiters: [CheckedContinuation<Void, Error>] = []
    private var drainWaiters: [CheckedContinuation<Void, Error>] = []
    private var drainTimeoutTask: Task<Void, Never>?
    private var nextTxSeq: UInt8 = 0
    private var expectedRxSeq: UInt8?
    var effectiveWindow = 4
    var negotiatedMPS: Int = Int(XiaomiConstants.l1DefaultMPS)
    var negotiatedSendTimeoutMs: UInt16?
    var activePatienceOverride: TimeInterval?
    private var lastNakSeq: UInt8?
    private var lastNakTime: Date?
    private var retransmitTask: Task<Void, Never>?

    // Coda di scrittura serializzata con priorita' ai frame di controllo (ACK/NAK/L1Start),
    // analoga a `Outbound` in AstroBox-NG-Module-Core/src/device/xiaomi/sar/mod.rs.
    private var controlWriteQueue: [Data] = []
    private var dataWriteQueue: [QueuedDataWrite] = []
    private var isDrainingWrites = false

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
            log("Fase 1 completata: info e batteria lette con successo")
            return (info, battery)
        } catch {
            phase = .failed(error.localizedDescription)
            log("Errore sessione: \(error.localizedDescription)")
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
        log("Sessione reimpostata")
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
        log("Invio L1StartReq (txWin=\(params.txWin), timeoutMs=\(params.sendTimeoutMs))")

        let perAttempt = max(0.3, min(4.0, patience))
        for attempt in 1...3 {
            do {
                try await waitForL1Start(encodedFrame: frame, timeoutSeconds: perAttempt)
                log("Sessione L1 aperta (win=\(effectiveWindow), mps=\(negotiatedMPS))")
                return
            } catch SessionError.timeout {
                log("L1StartRsp non ricevuta (tentativo \(attempt)/3)")
            }
        }
        throw SessionError.timeout("avvio sessione L1")
    }

    private func waitForL1Start(encodedFrame: Data, timeoutSeconds: TimeInterval) async throws {
        let waiterID = UUID()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.failSessionWaiterIfMatching(id: waiterID, error: SessionError.timeout("risposta L1StartRsp"))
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
            throw SessionError.protocolError("generazione nonce casuale fallita")
        }

        let verifyPayload = WearMessages.buildAuthAppVerify(
            appRandom: appRandom,
            appDeviceID: appDeviceID
        )
        log("Auth step 1: invio AUTH_VERIFY (type=1, id=26)")
        let verifyReply = try await sendAndAwaitPacket(
            l2Data: L2Packet.encodePlain(channel: .pb, payload: verifyPayload),
            step: "risposta AUTH_VERIFY",
            assign: { self.authVerifyWaiter = $0 }
        )

        guard let accountData1 = verifyReply.account else {
            throw SessionError.authRejected("risposta AUTH_VERIFY priva di payload account")
        }
        let (deviceRandom, deviceSign) = try parseVerifySafely(accountData: accountData1)
        guard deviceRandom.count == 16, deviceSign.count == 32 else {
            throw SessionError.authRejected("dimensioni nonce/firma non valide")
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
        log("Auth step 1: firma del Band verificata")

        var appSignMsg = Data(capacity: 32)
        appSignMsg.append(appRandom)
        appSignMsg.append(deviceRandom)
        let appSign = XiaomiCrypto.hmacSHA256(key: keys.encKey, message: appSignMsg)

        let companionPlain = WearMessages.encodeCompanionDevice(
            type: companionType,
            deviceName: "Band11Face"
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
        log("Auth step 2: invio AUTH_CONFIRM (type=1, id=27, companion=\(companionType.displayName))")
        let confirmReply = try await sendAndAwaitPacket(
            l2Data: L2Packet.encodePlain(channel: .pb, payload: confirmPayload),
            step: "risposta AUTH_CONFIRM",
            assign: { self.authConfirmWaiter = $0 }
        )

        if let topErr = confirmReply.errorCode, topErr != 0 {
            sessionKeys = nil
            throw SessionError.authRejected("errore top-level \(topErr)")
        }
        guard let accountData2 = confirmReply.account else {
            sessionKeys = nil
            throw SessionError.authRejected("risposta AUTH_CONFIRM priva di payload account")
        }
        let accepted = try parseConfirmSafely(accountData: accountData2)
        guard accepted else {
            sessionKeys = nil
            throw SessionError.wrongAuthKey
        }

        encryptionInitialized = true
        log("Autenticazione completata; comandi successivi cifrati con AES-128-CTR")
    }

    private func fetchDeviceInfo() async throws -> DeviceInfo {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildGetDeviceInfo()
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Richiesta info dispositivo (type=2, id=2)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "info dispositivo",
            assign: { self.deviceInfoWaiter = $0 }
        )
        guard let systemData = reply.system else {
            throw SessionError.protocolError("risposta GET_DEVICE_INFO senza payload system")
        }
        let info = try WearMessages.parseDeviceInfo(systemData: systemData)
        log("Info lette: modello=\(info.model), firmware=\(info.firmwareVersion)")
        return info
    }

    private func fetchBattery() async throws -> DeviceBattery {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildGetDeviceStatus()
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Richiesta stato batteria (type=2, id=1)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "stato batteria",
            assign: { self.deviceStatusWaiter = $0 }
        )
        guard let systemData = reply.system else {
            throw SessionError.protocolError("risposta GET_DEVICE_STATUS senza payload system")
        }
        let battery = try WearMessages.parseDeviceStatus(systemData: systemData)
        log("Batteria letta: \(battery.capacity)% (\(battery.chargeStatus.displayName))")
        return battery
    }

    // MARK: - Incoming Frame Handling

    public func handleIncomingBLEData(_ data: Data) {
        let frames = parser.append(data)
        for frame in frames {
            handleFrame(frame)
        }
    }

    private func handleFrame(_ frame: L1Frame) {
        switch frame.type {
        case .ack:
            confirmUpTo(seq: frame.seq)
        case .nak:
            handleNak(expectedSeq: frame.seq)
        case .sessionConfig:
            handleSessionConfig(frame.payload)
        case .data:
            handleDataFrame(frame)
        }
    }

    private func handleSessionConfig(_ payload: Data) {
        guard let config = L1SessionConfig.decode(payload) else {
            log("L1 session config non decodificabile")
            return
        }
        if let mps = config.maxPacketSize, mps > 0 {
            negotiatedMPS = Int(mps)
        }
        if let bandWin = config.txWin, bandWin > 0 {
            let localCap = SarLinkParams.ble(maxWriteLength: transport.maxWriteLength).txWin
            effectiveWindow = max(1, min(Int(bandWin), localCap))
        }
        if let sendTimeoutMs = config.sendTimeoutMs, sendTimeoutMs > 0 {
            negotiatedSendTimeoutMs = sendTimeoutMs
        }
        log("Ricevuto L1 session config opcode=\(config.opcode), timeoutMs=\(config.sendTimeoutMs.map(String.init) ?? "none")")
        if config.opcode == L1SessionConfig.opcodeStartResponse {
            resolveSessionWaiter(with: .success(()))
        }
    }

    private func handleDataFrame(_ frame: L1Frame) {
        if expectedRxSeq == nil {
            expectedRxSeq = frame.seq
        }
        guard let expect = expectedRxSeq else { return }
        let ahead = frame.seq &- expect

        if ahead == 0 {
            expectedRxSeq = expect &+ 1
            enqueueControlFrame(L1Frame(type: .ack, seq: frame.seq).encode())
            decodeAndRouteL2(frame.payload)
        } else if ahead < 128 {
            log("Frame L1 fuori sequenza: ricevuto=\(frame.seq), atteso=\(expect) -> invio NAK")
            enqueueControlFrame(L1Frame(type: .nak, seq: expect).encode())
        } else {
            enqueueControlFrame(L1Frame(type: .ack, seq: expect &- 1).encode())
        }
    }

    private func decodeAndRouteL2(_ rawL2: Data) {
        do {
            let l2 = try L2Packet.decode(rawL2, decryptKey: sessionKeys?.decKey)
            guard l2.channel == .pb else {
                log("Pacchetto L2 su canale non gestito: \(l2.channel.rawValue)")
                return
            }
            let envelope = try WearMessages.parseWearPacket(l2.payload)
            log("RX WearPacket type=\(envelope.type) id=\(envelope.id) op=\(l2.opcode.rawValue)")
            routeWearPacket(envelope)
        } catch {
            log("Impossibile decodificare pacchetto L2/PB: \(error)")
        }
    }

    private func routeWearPacket(_ envelope: WearPacketEnvelope) {
        switch (envelope.type, envelope.id) {
        case (WearPacketType.account.rawValue, AccountCommandID.authVerify.rawValue):
            resolveWaiter(&authVerifyWaiter, with: .success(envelope))
        case (WearPacketType.account.rawValue, AccountCommandID.authConfirm.rawValue):
            resolveWaiter(&authConfirmWaiter, with: .success(envelope))
        case (WearPacketType.system.rawValue, SystemCommandID.getDeviceInfo.rawValue):
            resolveWaiter(&deviceInfoWaiter, with: .success(envelope))
        case (WearPacketType.system.rawValue, SystemCommandID.getDeviceStatus.rawValue):
            resolveWaiter(&deviceStatusWaiter, with: .success(envelope))
        case (WearPacketType.watchFace.rawValue, WatchFaceCommandID.getInstalledList.rawValue):
            resolveWaiter(&watchfaceListWaiter, with: .success(envelope))
        case (WearPacketType.watchFace.rawValue, WatchFaceCommandID.setWatchFace.rawValue):
            resolveWaiter(&watchfaceSetWaiter, with: .success(envelope))
        case (WearPacketType.watchFace.rawValue, WatchFaceCommandID.removeWatchFace.rawValue):
            resolveWaiter(&watchfaceRemoveWaiter, with: .success(envelope))
        case (WearPacketType.watchFace.rawValue, WatchFaceCommandID.prepareInstall.rawValue):
            resolveWaiter(&watchfacePrepareWaiter, with: .success(envelope))
        case (WearPacketType.watchFace.rawValue, WatchFaceCommandID.reportInstallResult.rawValue):
            if watchfaceInstallResultWaiter != nil {
                resolveWaiter(&watchfaceInstallResultWaiter, with: .success(envelope))
            } else if isAwaitingInstallResult {
                bufferedInstallResult = envelope
            }
        case (WearPacketType.mass.rawValue, MassCommandID.prepare.rawValue):
            resolveWaiter(&massPrepareWaiter, with: .success(envelope))
        default:
            break
        }
    }

    // MARK: - Outgoing Window, Serial Queue & Retransmission

    func sendAndAwaitPacket(
        l2Data: Data,
        step: String,
        timeoutSeconds: TimeInterval? = nil,
        assign: (PendingWaiter<WearPacketEnvelope>) -> Void
    ) async throws -> WearPacketEnvelope {
        let waiterID = UUID()
        let timeout = timeoutSeconds ?? max(1.0, patience * 2.0)
        return try await withCheckedThrowingContinuation { continuation in
            let timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.failPacketWaiterIfMatching(id: waiterID, error: SessionError.timeout(step))
            }
            assign(PendingWaiter(id: waiterID, continuation: continuation, timeoutTask: timeoutTask))
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.sendDataFrame(l2Data: l2Data, partNumber: nil)
                } catch {
                    self.failPacketWaiterIfMatching(id: waiterID, error: error)
                }
            }
        }
    }

    func sendDataFrame(l2Data: Data, partNumber: Int?) async throws {
        while inFlight.count >= effectiveWindow {
            try await withCheckedThrowingContinuation { continuation in
                windowWaiters.append(continuation)
            }
        }
        let seq = nextTxSeq
        nextTxSeq = nextTxSeq &+ 1
        let encoded = L1Frame(type: .data, seq: seq, payload: l2Data).encode()
        inFlight.append(
            InFlightFrame(seq: seq, encoded: encoded, sentAt: Date(), retries: 0, partNumber: partNumber)
        )
        try await enqueueDataFrameAndAwaitWrite(encoded)
    }

    func waitForInFlightDrain(timeoutSeconds: TimeInterval) async throws {
        if inFlight.isEmpty { return }
        drainTimeoutTask?.cancel()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            drainWaiters.append(continuation)
            drainTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, !self.inFlight.isEmpty else { return }
                self.failDrainWaiters(with: SessionError.timeout("conferma ACK finali trasferimento"))
            }
        }
    }

    private func enqueueControlFrame(_ encoded: Data) {
        controlWriteQueue.append(encoded)
        kickWriteDrain()
    }

    private func enqueueDataFrameAndAwaitWrite(_ encoded: Data) async throws {
        try await withCheckedThrowingContinuation { continuation in
            dataWriteQueue.append(QueuedDataWrite(frame: encoded, completion: continuation))
            kickWriteDrain()
        }
    }

    private func kickWriteDrain() {
        guard !isDrainingWrites else { return }
        isDrainingWrites = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isDrainingWrites = false }
            while !self.controlWriteQueue.isEmpty || !self.dataWriteQueue.isEmpty {
                if !self.controlWriteQueue.isEmpty {
                    let frame = self.controlWriteQueue.removeFirst()
                    try? await self.writeRawFrame(frame)
                    continue
                }
                let item = self.dataWriteQueue.removeFirst()
                do {
                    try await self.writeRawFrame(item.frame)
                    item.completion?.resume()
                } catch {
                    item.completion?.resume(throwing: error)
                }
            }
        }
    }

    private func confirmUpTo(seq: UInt8) {
        var removedAny = false
        while let first = inFlight.first, (seq &- first.seq) < 128 {
            inFlight.removeFirst()
            removedAny = true
            if let part = first.partNumber {
                onMassPartAcked?(part)
            }
        }
        if removedAny {
            if !inFlight.isEmpty {
                inFlight[0].sentAt = Date()
                inFlight[0].retries = 0
            } else {
                resumeDrainWaiters()
            }
            resumeWindowWaitersIfAvailable()
        }
    }

    private func handleNak(expectedSeq: UInt8) {
        confirmUpTo(seq: expectedSeq &- 1)
        guard !inFlight.isEmpty else { return }
        let now = Date()
        if lastNakSeq == expectedSeq,
           let lastNakTime,
           now.timeIntervalSince(lastNakTime) < (effectivePatience / 4.0) {
            return
        }
        lastNakSeq = expectedSeq
        lastNakTime = now
        log("Ricevuto NAK (atteso=\(expectedSeq)): ritrasmissione di \(inFlight.count) frame")
        retransmitInFlight()
    }

    private func startRetransmitLoop() {
        retransmitTask?.cancel()
        retransmitTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { break }
                self?.checkRetransmissions()
            }
        }
    }

    private func checkRetransmissions() {
        guard !inFlight.isEmpty else { return }
        let elapsed = Date().timeIntervalSince(inFlight[0].sentAt)
        guard elapsed >= effectivePatience else { return }

        if inFlight[0].retries >= maxRetries {
            let err = SessionError.timeout("conferma ACK per frame \(inFlight[0].seq)")
            phase = .failed(err.localizedDescription)
            failAllWaiters(with: err)
            resetStateOnly()
            return
        }

        inFlight[0].retries += 1
        inFlight[0].sentAt = Date()
        log("Timeout ACK frame \(inFlight[0].seq): ritrasmissione \(inFlight[0].retries)/\(maxRetries)")
        retransmitInFlight()
    }

    private func retransmitInFlight() {
        for frame in inFlight {
            dataWriteQueue.append(QueuedDataWrite(frame: frame.encoded, completion: nil))
        }
        kickWriteDrain()
    }

    private func writeRawFrame(_ frame: Data) async throws {
        let chunkSize = max(20, transport.maxWriteLength)
        let chunks = Self.splitIntoChunks(frame, size: chunkSize)
        try await transport.sendBLEChunks(chunks)
    }

    // MARK: - Helpers

    private func parseVerifySafely(accountData: Data) throws -> (Data, Data) {
        do {
            return try WearMessages.parseAuthDeviceVerify(accountData: accountData)
        } catch WearMessageError.accountError(let code) {
            throw SessionError.authRejected("codice account \(code)")
        }
    }

    private func parseConfirmSafely(accountData: Data) throws -> Bool {
        do {
            return try WearMessages.parseAuthDeviceConfirm(accountData: accountData)
        } catch WearMessageError.accountError(let code) {
            throw SessionError.authRejected("codice account \(code)")
        }
    }

    private func resolveSessionWaiter(with result: Result<Void, Error>) {
        guard let waiter = sessionReadyWaiter else { return }
        sessionReadyWaiter = nil
        waiter.timeoutTask?.cancel()
        waiter.continuation.resume(with: result)
    }

    private func failSessionWaiterIfMatching(id: UUID, error: Error) {
        guard sessionReadyWaiter?.id == id else { return }
        resolveSessionWaiter(with: .failure(error))
    }

    func resolveWaiter<T>(
        _ slot: inout PendingWaiter<T>?,
        with result: Result<T, Error>
    ) {
        guard let waiter = slot else { return }
        slot = nil
        waiter.timeoutTask?.cancel()
        waiter.continuation.resume(with: result)
    }

    func failPacketWaiterIfMatching(id: UUID, error: Error) {
        if authVerifyWaiter?.id == id {
            resolveWaiter(&authVerifyWaiter, with: .failure(error))
        } else if authConfirmWaiter?.id == id {
            resolveWaiter(&authConfirmWaiter, with: .failure(error))
        } else if deviceInfoWaiter?.id == id {
            resolveWaiter(&deviceInfoWaiter, with: .failure(error))
        } else if deviceStatusWaiter?.id == id {
            resolveWaiter(&deviceStatusWaiter, with: .failure(error))
        } else if watchfaceListWaiter?.id == id {
            resolveWaiter(&watchfaceListWaiter, with: .failure(error))
        } else if watchfaceSetWaiter?.id == id {
            resolveWaiter(&watchfaceSetWaiter, with: .failure(error))
        } else if watchfaceRemoveWaiter?.id == id {
            resolveWaiter(&watchfaceRemoveWaiter, with: .failure(error))
        } else if watchfacePrepareWaiter?.id == id {
            resolveWaiter(&watchfacePrepareWaiter, with: .failure(error))
        } else if watchfaceInstallResultWaiter?.id == id {
            resolveWaiter(&watchfaceInstallResultWaiter, with: .failure(error))
        } else if massPrepareWaiter?.id == id {
            resolveWaiter(&massPrepareWaiter, with: .failure(error))
        }
    }

    private func resumeWindowWaitersIfAvailable() {
        while inFlight.count < effectiveWindow, !windowWaiters.isEmpty {
            windowWaiters.removeFirst().resume()
        }
    }

    private func resumeDrainWaiters() {
        drainTimeoutTask?.cancel()
        drainTimeoutTask = nil
        while !drainWaiters.isEmpty {
            drainWaiters.removeFirst().resume()
        }
    }

    private func failDrainWaiters(with error: Error) {
        drainTimeoutTask?.cancel()
        drainTimeoutTask = nil
        while !drainWaiters.isEmpty {
            drainWaiters.removeFirst().resume(throwing: error)
        }
    }

    private func failAllWaiters(with error: Error) {
        resolveSessionWaiter(with: .failure(error))
        resolveWaiter(&authVerifyWaiter, with: .failure(error))
        resolveWaiter(&authConfirmWaiter, with: .failure(error))
        resolveWaiter(&deviceInfoWaiter, with: .failure(error))
        resolveWaiter(&deviceStatusWaiter, with: .failure(error))
        resolveWaiter(&watchfaceListWaiter, with: .failure(error))
        resolveWaiter(&watchfaceSetWaiter, with: .failure(error))
        resolveWaiter(&watchfaceRemoveWaiter, with: .failure(error))
        resolveWaiter(&watchfacePrepareWaiter, with: .failure(error))
        resolveWaiter(&watchfaceInstallResultWaiter, with: .failure(error))
        resolveWaiter(&massPrepareWaiter, with: .failure(error))
        while !windowWaiters.isEmpty {
            windowWaiters.removeFirst().resume(throwing: error)
        }
        failDrainWaiters(with: error)
        while !dataWriteQueue.isEmpty {
            dataWriteQueue.removeFirst().completion?.resume(throwing: error)
        }
    }

    private func resetStateOnly() {
        retransmitTask?.cancel()
        retransmitTask = nil
        onMassPartAcked = nil
        isAwaitingInstallResult = false
        bufferedInstallResult = nil
        failAllWaiters(with: SessionError.disconnected)
        parser.reset()
        controlWriteQueue.removeAll()
        inFlight.removeAll()
        nextTxSeq = 0
        expectedRxSeq = nil
        lastNakSeq = nil
        lastNakTime = nil
        negotiatedSendTimeoutMs = nil
        activePatienceOverride = nil
        sessionKeys = nil
        encryptionInitialized = false
    }

    func log(_ message: String) {
        onLog?(SanitizedLogEntry(message: message))
    }

    private static func splitIntoChunks(_ data: Data, size: Int) -> [Data] {
        guard data.count > size else { return [data] }
        let bytes = Array(data)
        var chunks: [Data] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + size, bytes.count)
            chunks.append(Data(bytes[offset..<end]))
            offset = end
        }
        return chunks
    }

    public static func secureRandomBytes(count: Int) -> Data {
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
