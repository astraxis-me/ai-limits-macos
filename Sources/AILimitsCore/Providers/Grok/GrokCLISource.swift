import Foundation

public enum GrokCLISource {
    public static func authFileURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".grok/auth.json")
    }

    public static func loadIdentity() -> GrokCLIIdentity? {
        guard let data = try? Data(contentsOf: authFileURL()) else {
            return nil
        }
        return GrokParsers.parseGrokAuthFile(data: data)
    }

    public static func findGrokExecutable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/grok",
            "/usr/local/bin/grok",
            "\(home)/.local/bin/grok",
            "\(home)/.grok/bin/grok",
            "\(home)/.cargo/bin/grok",
            "\(home)/.npm-global/bin/grok",
            "\(home)/bin/grok"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let full = "\(dir)/grok"
                if FileManager.default.isExecutableFile(atPath: full) {
                    return full
                }
            }
        }
        return nil
    }

    public static func fetchUsage(
        providerId: String = GrokOAuthService.legacyProviderId,
        timeoutSeconds: TimeInterval = 10.0
    ) async -> UsageFetchResult {
        let identity = loadIdentity()
        guard let executablePath = findGrokExecutable() else {
            if identity != nil {
                return .failure("Найден ~/.grok/auth.json, но бинарник `grok` не найден в PATH")
            }
            return .needsAuth(reason: "Grok CLI не установлен и не найден ~/.grok/auth.json")
        }

        if identity == nil {
            return .needsAuth(reason: "Файл ~/.grok/auth.json не найден — выполните вход в `grok`")
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = runACPProcess(
                    executablePath: executablePath,
                    identity: identity,
                    providerId: providerId,
                    timeoutSeconds: timeoutSeconds
                )
                continuation.resume(returning: result)
            }
        }
    }

    private static func runACPProcess(
        executablePath: String,
        identity: GrokCLIIdentity?,
        providerId: String,
        timeoutSeconds: TimeInterval
    ) -> UsageFetchResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = ["agent", "stdio"]

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let lock = NSLock()
        var stdoutBuffer = Data()
        var stderrBuffer = Data()
        var billingResponseObj: Any?
        var billingRawString: String?
        var rpcErrorMessage: String?
        var initDone = false
        let semaphore = DispatchSemaphore(value: 0)
        var didSignal = false

        func signalOnce() {
            lock.lock()
            let shouldSignal = !didSignal
            didSignal = true
            lock.unlock()
            if shouldSignal {
                semaphore.signal()
            }
        }

        func sendRPC(_ payload: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: payload),
                  var line = String(data: data, encoding: .utf8) else { return }
            line.append("\n")
            if let outData = line.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(outData)
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                signalOnce()
                return
            }
            lock.lock()
            stdoutBuffer.append(chunk)
            while let newlineRange = stdoutBuffer.firstRange(of: Data([0x0A])) {
                let lineData = stdoutBuffer.subdata(in: 0..<newlineRange.lowerBound)
                stdoutBuffer.removeSubrange(0..<newlineRange.upperBound)
                if lineData.isEmpty { continue }
                if let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                   let idVal = json["id"] as? Int {
                    if idVal == 1 && !initDone {
                        initDone = true
                        let billingReq: [String: Any] = [
                            "jsonrpc": "2.0",
                            "id": 2,
                            "method": "_x.ai/billing",
                            "params": [String: Any]()
                        ]
                        sendRPC(billingReq)
                    } else if idVal == 2 {
                        if let err = json["error"] as? [String: Any] {
                            rpcErrorMessage = (err["message"] as? String) ?? "ACP _x.ai/billing error"
                        } else {
                            billingResponseObj = json
                            billingRawString = String(data: lineData, encoding: .utf8)
                        }
                        lock.unlock()
                        signalOnce()
                        return
                    }
                }
            }
            lock.unlock()
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty {
                lock.lock()
                stderrBuffer.append(chunk)
                lock.unlock()
            }
        }

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            return .failure("Не удалось запустить `grok agent stdio`: \(error.localizedDescription)")
        }

        let initReq: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": [
                "protocolVersion": 1,
                "clientCapabilities": [String: Any]()
            ]
        ]
        sendRPC(initReq)

        let waitResult = semaphore.wait(timeout: .now() + timeoutSeconds)

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        try? stdinPipe.fileHandleForWriting.close()
        if process.isRunning {
            process.terminate()
        }

        if waitResult == .timedOut && billingResponseObj == nil && rpcErrorMessage == nil {
            return .failure("Таймаут ответа от `grok agent stdio` (\(Int(timeoutSeconds))с)")
        }

        if let rpcErrorMessage {
            let lower = rpcErrorMessage.lowercased()
            if lower.contains("auth") || lower.contains("unauth") || lower.contains("login") {
                return .needsAuth(reason: rpcErrorMessage)
            }
            return .failure("Grok CLI: \(rpcErrorMessage)")
        }

        guard let billingResponseObj else {
            let errText = String(data: stderrBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let errText, !errText.isEmpty {
                return .failure("Grok CLI не вернул данные биллинга: \(errText)")
            }
            return .needsAuth(reason: "Grok CLI не вернул данные биллинга")
        }

        let rawStr = billingRawString ?? "{}"
        if let snapshot = GrokParsers.parseACPBillingPayload(
            jsonObject: billingResponseObj,
            identity: identity,
            rawJSON: rawStr,
            providerId: providerId
        ) {
            return .success(snapshot)
        }

        return .failure("Grok CLI вернул ответ без данных о квотах", rawDebug: rawStr)
    }
}
