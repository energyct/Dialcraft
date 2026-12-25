import Foundation

/// Estensione Fase 2 di `XiaomiSession` per gestione quadranti e upload MASS (`data_type = 16`).
/// Fonti:
/// - Gadgetbridge: XiaomiWatchfaceService.java, XiaomiDataUploadService.java
/// - Facet: app/src/main/java/com/facet/band/link/MiBand.java (righe 290-455)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/components/watchface.rs, install.rs, mass.rs
extension XiaomiSession {
    public func listWatchfaces() async throws -> [InstalledWatchface] {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        let faces = try await fetchWatchfaceListInternal()
        lastInstalledWatchfaces = faces
        return faces
    }

    public func setWatchface(id: String) async throws -> Bool {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        let ok = try await setWatchfaceInternal(id: id)
        if ok, let refreshed = try? await fetchWatchfaceListInternal() {
            lastInstalledWatchfaces = refreshed
        }
        return ok
    }

    public func removeWatchface(id: String) async throws -> Bool {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }
        isOperating = true
        defer { isOperating = false }

        let ok = try await removeWatchfaceInternal(id: id)
        if ok, let refreshed = try? await fetchWatchfaceListInternal() {
            lastInstalledWatchfaces = refreshed
        }
        return ok
    }

    /// Valida, trasferisce e attiva una watchface `.bin` / `.face` gia' compilata.
    /// Non modifica alcun byte del file e rifiuta qualsiasi file privo di magic `5A A5 34 12`.
    public func installWatchface(
        fileData: Data,
        onProgress: ((WatchfaceUploadProgress) -> Void)? = nil
    ) async throws -> [InstalledWatchface] {
        guard encryptionInitialized else { throw SessionError.notAuthenticated }
        guard !isOperating else { throw SessionError.alreadyInProgress }

        let fileInfo: WatchfaceFileInfo
        do {
            fileInfo = try WatchfaceFileInfo.parse(fileData)
        } catch {
            throw SessionError.watchfaceFileInvalid(error.localizedDescription)
        }

        isOperating = true
        defer {
            onMassPartAcked = nil
            activePatienceOverride = nil
            isAwaitingInstallResult = false
            bufferedInstallResult = nil
            isOperating = false
            if case .failed = phase {
                // Mantiene lo stato di errore per la UI.
            } else if encryptionInitialized {
                phase = .authenticated
            }
        }

        do {
            phase = .preparingWatchface
            log("Installazione watchface id=\(fileInfo.id), size=\(fileInfo.fileSize) B, ver=\(fileInfo.versionCode)")

            var installed = try await fetchWatchfaceListInternal()
            lastInstalledWatchfaces = installed
            let hadSameID = installed.contains { $0.id == fileInfo.id }

            if let existing = installed.first(where: { $0.id == fileInfo.id }), existing.canRemove {
                log("Watchface \(fileInfo.id) gia' presente: rimozione preventiva...")
                if existing.isCurrent, let fallback = pickFallbackWatchface(from: installed, excluding: existing.id) {
                    _ = try await setWatchfaceInternal(id: fallback.id)
                }
                _ = try await removeWatchfaceInternal(id: existing.id)
                installed = (try? await fetchWatchfaceListInternal()) ?? installed
            }

            let installAck = try await prepareInstallWithSingleRetry(
                fileInfo: fileInfo,
                allowDuplicateRemoval: hadSameID
            )
            log("Prepare watchface READY (sliceHint=\(installAck.expectedSliceLength.map(String.init) ?? "none"))")

            let massAck = try await sendMassPrepare(fileInfo: fileInfo)
            guard massAck.status == .ready else {
                throw SessionError.prepareRejected(massAck.status, massAck.rawStatus)
            }

            let sliceLength = MassFraming.resolveSliceLength(
                massPrepareSlice: massAck.expectedSliceLength,
                installPrepareSlice: installAck.expectedSliceLength,
                negotiatedMPS: negotiatedMPS
            )
            let resumeOffset = min(Int(massAck.remainedDataLength), fileData.count)
            let massPayload = try MassFraming.buildPayload(
                fileData: fileData,
                dataType: .watchface,
                md5: fileInfo.md5,
                resumeOffset: resumeOffset
            )
            let parts = try MassFraming.splitIntoParts(payload: massPayload, sliceLength: sliceLength)
            log("MASS pronto: slice=\(sliceLength), parti=\(parts.count), resume=\(resumeOffset)")

            // Abilita il buffering di REPORT_INSTALL_RESULT prima dell'invio MASS
            // cosi' un esito immediato non viene mai perso.
            bufferedInstallResult = nil
            isAwaitingInstallResult = true

            try await uploadMassParts(parts, onProgress: onProgress)
            phase = .verifyingWatchface
            log("Tutte le parti confermate; attesa verifica finale del Band...")

            let resultEnvelope = try await awaitInstallResult(timeoutSeconds: max(30.0, patience * 12.0))
            isAwaitingInstallResult = false
            bufferedInstallResult = nil
            guard let watchFaceData = resultEnvelope.watchFace else {
                throw SessionError.protocolError("REPORT_INSTALL_RESULT privo di payload watchFace")
            }
            let result = try WearMessages.parseWatchfaceInstallResult(watchFaceData: watchFaceData)
            log("Esito installazione: id=\(result.id), code=\(result.rawCode) (\(result.code.displayName))")

            guard result.code == .installSuccess || result.code == .installUsed else {
                throw SessionError.installFailed(result.code, result.rawCode)
            }

            if result.code == .installSuccess {
                phase = .activatingWatchface
                let activated = try await setWatchfaceInternal(id: fileInfo.id)
                log("Attivazione watchface \(fileInfo.id): \(activated ? "ok" : "non confermata")")
            }

            let updatedList = (try? await fetchWatchfaceListInternal()) ?? installed
            lastInstalledWatchfaces = updatedList
            phase = .authenticated
            return updatedList
        } catch {
            if let waiter = watchfaceInstallResultWaiter {
                watchfaceInstallResultWaiter = nil
                waiter.timeoutTask?.cancel()
                waiter.continuation.resume(throwing: error)
            }
            phase = .failed(error.localizedDescription)
            log("Installazione watchface fallita: \(error.localizedDescription)")
            throw error
        }
    }

    // MARK: - Internal Helpers

    private func awaitInstallResult(timeoutSeconds: TimeInterval) async throws -> WearPacketEnvelope {
        if let buffered = bufferedInstallResult {
            bufferedInstallResult = nil
            return buffered
        }
        let waiterID = UUID()
        return try await withCheckedThrowingContinuation { continuation in
            let timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.failPacketWaiterIfMatching(
                    id: waiterID,
                    error: SessionError.timeout("esito installazione watchface")
                )
            }
            watchfaceInstallResultWaiter = PendingWaiter(
                id: waiterID,
                continuation: continuation,
                timeoutTask: timeoutTask
            )
        }
    }

    private func uploadMassParts(
        _ parts: [Data],
        onProgress: ((WatchfaceUploadProgress) -> Void)?
    ) async throws {
        // Su watchface grandi il Band puo' mettere in pausa gli ACK durante la scrittura su flash.
        // Rispetta il sendTimeoutMs negoziato da L1 (10-15s) per l'intero trasferimento MASS.
        if patience >= 3.0 {
            let negotiatedSecs = Double(negotiatedSendTimeoutMs ?? 12_000) / 1000.0
            activePatienceOverride = max(patience, min(15.0, max(10.0, negotiatedSecs)))
        }
        defer { activePatienceOverride = nil }

        let total = parts.count
        var highestAcked = 0
        var lastShownPercent = -1

        phase = .uploadingWatchface(0)
        onProgress?(WatchfaceUploadProgress(sentParts: 0, totalParts: total, ackedParts: 0, percent: 0))

        onMassPartAcked = { [weak self] partNumber in
            guard let self else { return }
            if partNumber > highestAcked {
                highestAcked = partNumber
                let pct = min(99, Int((Double(highestAcked) * 99.0) / Double(max(1, total))))
                if pct != lastShownPercent {
                    lastShownPercent = pct
                    self.phase = .uploadingWatchface(pct)
                    onProgress?(
                        WatchfaceUploadProgress(
                            sentParts: max(highestAcked, partNumber),
                            totalParts: total,
                            ackedParts: highestAcked,
                            percent: pct
                        )
                    )
                }
            }
        }

        for (index, part) in parts.enumerated() {
            let partNumber = index + 1
            let l2 = L2Packet.encodePlain(channel: .mass, payload: part)
            try await sendDataFrame(l2Data: l2, partNumber: partNumber)
        }

        let drainTimeout = max(10.0, effectivePatience * Double(maxRetries + 2))
        try await waitForInFlightDrain(timeoutSeconds: drainTimeout)
        onMassPartAcked = nil
        phase = .uploadingWatchface(99)
        onProgress?(WatchfaceUploadProgress(sentParts: total, totalParts: total, ackedParts: total, percent: 99))
    }

    private func prepareInstallWithSingleRetry(
        fileInfo: WatchfaceFileInfo,
        allowDuplicateRemoval: Bool
    ) async throws -> WatchfacePrepareAck {
        for attempt in 1...2 {
            let ack = try await sendWatchfacePrepare(fileInfo: fileInfo)
            if ack.status == .ready {
                return ack
            }
            if (ack.status == .duplicated || ack.status == .downgrade), allowDuplicateRemoval, attempt == 1 {
                log("Prepare status=\(ack.rawStatus), rimozione vecchia watchface \(fileInfo.id) e nuovo tentativo")
                _ = try await removeWatchfaceInternal(id: fileInfo.id)
                continue
            }
            throw SessionError.prepareRejected(ack.status, ack.rawStatus)
        }
        throw SessionError.prepareRejected(.failed, 255)
    }

    private func sendWatchfacePrepare(fileInfo: WatchfaceFileInfo) async throws -> WatchfacePrepareAck {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildPrepareInstallWatchface(
            id: fileInfo.id,
            size: fileInfo.fileSize,
            versionCode: UInt64(fileInfo.versionCode)
        )
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Invio PREPARE_INSTALL_WATCH_FACE (type=4, id=4)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "risposta PREPARE_INSTALL_WATCH_FACE",
            timeoutSeconds: max(15.0, patience * 4.0),
            assign: { self.watchfacePrepareWaiter = $0 }
        )
        guard let wfData = reply.watchFace else {
            throw SessionError.protocolError("risposta PREPARE_INSTALL_WATCH_FACE senza payload")
        }
        return try WearMessages.parseWatchfacePrepareAck(watchFaceData: wfData)
    }

    private func sendMassPrepare(fileInfo: WatchfaceFileInfo) async throws -> MassPrepareAck {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildMassPrepareWatchface(
            md5: fileInfo.md5,
            fileLength: fileInfo.fileSize
        )
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Invio MASS PREPARE (type=22, id=0, data_type=16)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "risposta MASS PREPARE",
            timeoutSeconds: max(15.0, patience * 4.0),
            assign: { self.massPrepareWaiter = $0 }
        )
        guard let massData = reply.mass else {
            throw SessionError.protocolError("risposta MASS PREPARE senza payload")
        }
        return try WearMessages.parseMassPrepareAck(massData: massData)
    }

    private func fetchWatchfaceListInternal() async throws -> [InstalledWatchface] {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildGetWatchfaceList()
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Richiesta lista quadranti (type=4, id=0)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "lista quadranti",
            assign: { self.watchfaceListWaiter = $0 }
        )
        guard let wfData = reply.watchFace else {
            throw SessionError.protocolError("risposta GET_INSTALLED_LIST senza payload")
        }
        let faces = try WearMessages.parseWatchfaceList(watchFaceData: wfData)
        log("Lista quadranti ricevuta: \(faces.count) elementi")
        return faces
    }

    private func setWatchfaceInternal(id: String) async throws -> Bool {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildSetWatchface(id: id)
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Attivazione quadrante \(id) (type=4, id=1)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "attivazione quadrante",
            assign: { self.watchfaceSetWaiter = $0 }
        )
        guard let wfData = reply.watchFace else { return false }
        return try WearMessages.parseWatchfaceSuccess(watchFaceData: wfData)
    }

    private func removeWatchfaceInternal(id: String) async throws -> Bool {
        guard let keys = sessionKeys, encryptionInitialized else {
            throw SessionError.notAuthenticated
        }
        let plain = WearMessages.buildRemoveWatchface(id: id)
        let l2 = try L2Packet.encodeEncrypted(channel: .pb, payload: plain, key: keys.encKey)
        log("Rimozione quadrante \(id) (type=4, id=2)")
        let reply = try await sendAndAwaitPacket(
            l2Data: l2,
            step: "rimozione quadrante",
            assign: { self.watchfaceRemoveWaiter = $0 }
        )
        guard let wfData = reply.watchFace else { return false }
        return try WearMessages.parseWatchfaceSuccess(watchFaceData: wfData)
    }

    private func pickFallbackWatchface(
        from list: [InstalledWatchface],
        excluding id: String
    ) -> InstalledWatchface? {
        let candidates = list.filter { $0.id != id }
        return candidates.first(where: { !$0.canRemove }) ?? candidates.first
    }
}
