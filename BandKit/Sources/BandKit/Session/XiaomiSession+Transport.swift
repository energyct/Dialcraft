import Foundation

extension XiaomiSession {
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
            log("Undecodable L1 session config (len=\(payload.count))")
            return
        }
        if config.opcode == L1SessionConfig.opcodeStopRequest {
            log("Received L1 stop request (opcode=3); resetting session")
            failAllWaiters(with: SessionError.disconnected)
            resetStateOnly()
            phase = .idle
            return
        }

        let isHandshakeActive = sessionReadyWaiter != nil
        log("Received L1 session config opcode=\(config.opcode), timeoutMs=\(config.sendTimeoutMs.map(String.init) ?? "none"), handshake=\(isHandshakeActive)")

        guard isHandshakeActive else {
            if config.opcode == L1SessionConfig.opcodeStartResponse {
                log("Unsolicited L1 session config opcode=2 ignored")
            }
            return
        }

        if let mps = config.maxPacketSize, mps >= 22 {
            negotiatedMPS = Int(mps)
        }
        if let bandWin = config.txWin, bandWin > 0 {
            let localCap = SarLinkParams.ble(maxWriteLength: transport.maxWriteLength).txWin
            effectiveWindow = max(1, min(Int(bandWin), localCap))
        }
        if let sendTimeoutMs = config.sendTimeoutMs, sendTimeoutMs > 0 {
            negotiatedSendTimeoutMs = sendTimeoutMs
        }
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
            decodeAndRouteL2(frame.payload, seq: frame.seq, frx: frame.frx)
        } else if ahead < 128 {
            log("Out-of-order L1 frame: got=\(frame.seq), expected=\(expect) -> sending NAK")
            enqueueControlFrame(L1Frame(type: .nak, seq: expect).encode())
        } else {
            enqueueControlFrame(L1Frame(type: .ack, seq: expect &- 1).encode())
        }
    }

    private func decodeAndRouteL2(_ rawL2: Data, seq: UInt8, frx: Bool) {
        do {
            let l2 = try L2Packet.decode(rawL2, decryptKey: sessionKeys?.decKey)
            guard l2.channel == .pb else {
                log("Unhandled L2 channel=\(l2.channel.rawValue) (seq=\(seq), frx=\(frx), len=\(rawL2.count), op=\(l2.opcode.rawValue))")
                return
            }
            if encryptionInitialized && l2.opcode != .writeEnc {
                log("Dropped unencrypted post-auth L2 packet (seq=\(seq), frx=\(frx), len=\(rawL2.count), op=\(l2.opcode.rawValue))")
                return
            }
            let envelope = try WearMessages.parseWearPacket(l2.payload)
            log("RX WearPacket type=\(envelope.type) id=\(envelope.id) op=\(l2.opcode.rawValue)")
            routeWearPacket(envelope)
        } catch {
            log("Failed to decode L2/PB packet (seq=\(seq), frx=\(frx), len=\(rawL2.count)): \(error)")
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
            log("Ignored WearPacket type=\(envelope.type) id=\(envelope.id)")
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
        do {
            try await enqueueDataFrameAndAwaitWrite(encoded)
        } catch {
            inFlight.removeAll { $0.seq == seq }
            resumeWindowWaitersIfAvailable()
            throw error
        }
    }

    func waitForInFlightDrain(timeoutSeconds: TimeInterval) async throws {
        if inFlight.isEmpty { return }
        drainTimeoutTask?.cancel()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            drainWaiters.append(continuation)
            drainTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self, !self.inFlight.isEmpty else { return }
                self.failDrainWaiters(with: SessionError.timeout(BandKitL10n.string("final transfer ACKs")))
            }
        }
    }

    func enqueueControlFrame(_ encoded: Data) {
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
                    do {
                        try await self.writeRawFrame(frame)
                    } catch {
                        self.log("Control frame write failed: \(error.localizedDescription)")
                    }
                    continue
                }
                let item = self.dataWriteQueue.removeFirst()
                do {
                    try await self.writeRawFrame(item.frame)
                    item.completion?.resume()
                } catch {
                    if let completion = item.completion {
                        completion.resume(throwing: error)
                    } else {
                        self.log("Retransmit write failed: \(error.localizedDescription)")
                    }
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
        log("Received NAK (expected=\(expectedSeq)): retransmitting \(inFlight.count) frame(s)")
        retransmitInFlight()
    }

    func startRetransmitLoop() {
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
            let err = SessionError.timeout(BandKitL10n.format("ACK confirmation for frame %d", Int(inFlight[0].seq)))
            phase = .failed(err.localizedDescription)
            failAllWaiters(with: err)
            resetStateOnly()
            return
        }

        inFlight[0].retries += 1
        inFlight[0].sentAt = Date()
        log("ACK timeout for frame \(inFlight[0].seq): retransmit \(inFlight[0].retries)/\(maxRetries)")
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

    // MARK: - Waiter Management & Reset

    func resolveSessionWaiter(with result: Result<Void, Error>) {
        guard let waiter = sessionReadyWaiter else { return }
        sessionReadyWaiter = nil
        waiter.timeoutTask?.cancel()
        waiter.continuation.resume(with: result)
    }

    func failSessionWaiterIfMatching(id: UUID, error: Error) {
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

    func failAllWaiters(with error: Error) {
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

    func resetStateOnly() {
        retransmitTask?.cancel()
        retransmitTask = nil
        drainTimeoutTask?.cancel()
        drainTimeoutTask = nil
        onMassPartAcked = nil
        highestSentMassPart = 0
        isAwaitingInstallResult = false
        bufferedInstallResult = nil
        failAllWaiters(with: SessionError.disconnected)
        parser.reset()
        controlWriteQueue.removeAll()
        inFlight.removeAll()
        nextTxSeq = 0
        expectedRxSeq = nil
        effectiveWindow = 4
        negotiatedMPS = Int(XiaomiConstants.l1DefaultMPS)
        lastNakSeq = nil
        lastNakTime = nil
        negotiatedSendTimeoutMs = nil
        activePatienceOverride = nil
        sessionKeys = nil
        encryptionInitialized = false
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
}
