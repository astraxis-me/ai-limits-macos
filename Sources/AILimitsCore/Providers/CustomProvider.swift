import Foundation

public struct CustomHTTPProvider: UsageProvider {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        guard let http = config.customHTTP else {
            return .failure("Не задана HTTP-конфигурация")
        }
        let urlString = http.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: urlString), !urlString.isEmpty else {
            return .needsAuth(reason: "Укажите URL эндпоинта в настройках")
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = http.method.uppercased()
        for (key, value) in http.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let secretHeader = http.secretHeaderName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !secretHeader.isEmpty,
           let secretValue = configStore.secret(for: config.id) {
            request.setValue(secretValue, forHTTPHeaderField: secretHeader)
        }
        if let body = http.body, !body.isEmpty, request.httpMethod != "GET" {
            request.httpBody = body.data(using: .utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawText = String(data: data, encoding: .utf8) ?? ""

            if status == 401 || status == 403 {
                return .needsAuth(reason: "Ошибка авторизации HTTP \(status)")
            }
            guard status >= 200 && status < 300 else {
                return .failure("HTTP \(status)", rawDebug: rawText)
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failure("Ответ не является валидным JSON", rawDebug: rawText)
            }

            let fiveHourUsed = JSONPathExtractor.extractDouble(from: json, path: http.fiveHourUsedPath)
            let fiveHourRem = JSONPathExtractor.extractDouble(from: json, path: http.fiveHourRemainingPath)
            let fiveHourReset = JSONPathExtractor.extractDate(from: json, path: http.fiveHourResetPath)

            let weeklyUsed = JSONPathExtractor.extractDouble(from: json, path: http.weeklyUsedPath)
            let weeklyRem = JSONPathExtractor.extractDouble(from: json, path: http.weeklyRemainingPath)
            let weeklyReset = JSONPathExtractor.extractDate(from: json, path: http.weeklyResetPath)

            let planName = JSONPathExtractor.extractString(from: json, path: http.planPath)

            let fiveHourWindow: LimitWindow? = {
                if let used = fiveHourUsed {
                    return LimitWindow(id: "\(config.id)-5h", title: "5ч", kind: .fiveHour, usedPercent: used, resetsAt: fiveHourReset, windowSeconds: 18_000)
                }
                if let rem = fiveHourRem {
                    return LimitWindow(id: "\(config.id)-5h", title: "5ч", kind: .fiveHour, usedPercent: 100.0 - rem, resetsAt: fiveHourReset, windowSeconds: 18_000)
                }
                return nil
            }()

            let weeklyWindow: LimitWindow? = {
                if let used = weeklyUsed {
                    return LimitWindow(id: "\(config.id)-weekly", title: "Неделя", kind: .weekly, usedPercent: used, resetsAt: weeklyReset, windowSeconds: 604_800)
                }
                if let rem = weeklyRem {
                    return LimitWindow(id: "\(config.id)-weekly", title: "Неделя", kind: .weekly, usedPercent: 100.0 - rem, resetsAt: weeklyReset, windowSeconds: 604_800)
                }
                return nil
            }()

            guard fiveHourWindow != nil || weeklyWindow != nil else {
                return .failure("Не найдены поля 5ч/недельного лимита по указанным JSONPath", rawDebug: rawText)
            }

            return .success(UsageSnapshot(
                providerId: config.id,
                planName: planName,
                fiveHour: fiveHourWindow,
                weekly: weeklyWindow,
                sourceLabel: url.host ?? "HTTP API",
                rawDebugJSON: rawText
            ))
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)")
        }
    }
}

public struct CustomScriptProvider: UsageProvider {
    public let config: ProviderConfig

    public init(config: ProviderConfig) {
        self.config = config
    }

    public func fetchUsage() async -> UsageFetchResult {
        guard let script = config.customScript else {
            return .failure("Не задана команда скрипта")
        }
        let command = script.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return .needsAuth(reason: "Укажите shell-команду в настройках провайдера")
        }

        let timeout = TimeInterval(max(1, script.timeoutSeconds))
        let providerId = config.id

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Self.runCommand(command, providerId: providerId, timeoutSeconds: timeout)
                continuation.resume(returning: result)
            }
        }
    }

    public static func runCommand(_ command: String, providerId: String, timeoutSeconds: TimeInterval) -> UsageFetchResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutHandle = stdoutPipe.fileHandleForReading
        let stderrHandle = stderrPipe.fileHandleForReading
        let lock = NSLock()
        let maxRetainedBytes = 512 * 1024
        var outData = Data()
        var errData = Data()
        var outClosed = false
        var errClosed = false

        let ioGroup = DispatchGroup()
        ioGroup.enter()
        ioGroup.enter()

        stdoutHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            lock.lock()
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                if !outClosed {
                    outClosed = true
                    ioGroup.leave()
                }
            } else if outData.count < maxRetainedBytes {
                outData.append(chunk.prefix(maxRetainedBytes - outData.count))
            }
            lock.unlock()
        }

        stderrHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            lock.lock()
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                if !errClosed {
                    errClosed = true
                    ioGroup.leave()
                }
            } else if errData.count < maxRetainedBytes {
                errData.append(chunk.prefix(maxRetainedBytes - errData.count))
            }
            lock.unlock()
        }

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            semaphore.signal()
        }

        do {
            try process.run()
        } catch {
            lock.lock()
            stdoutHandle.readabilityHandler = nil
            stderrHandle.readabilityHandler = nil
            if !outClosed { outClosed = true; ioGroup.leave() }
            if !errClosed { errClosed = true; ioGroup.leave() }
            lock.unlock()
            return .failure("Не удалось запустить скрипт: \(error.localizedDescription)")
        }

        let waitResult = semaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            if process.isRunning {
                process.terminate()
            }
            lock.lock()
            stdoutHandle.readabilityHandler = nil
            stderrHandle.readabilityHandler = nil
            if !outClosed { outClosed = true; ioGroup.leave() }
            if !errClosed { errClosed = true; ioGroup.leave() }
            lock.unlock()
            return .failure("Таймаут выполнения скрипта (\(Int(timeoutSeconds))с)")
        }

        _ = ioGroup.wait(timeout: .now() + 0.5)

        lock.lock()
        stdoutHandle.readabilityHandler = nil
        stderrHandle.readabilityHandler = nil
        if !outClosed { outClosed = true; ioGroup.leave() }
        if !errClosed { errClosed = true; ioGroup.leave() }
        let capturedOut = outData
        let capturedErr = errData
        lock.unlock()

        let outText = String(data: capturedOut, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let errText = String(data: capturedErr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if process.terminationStatus != 0 {
            let msg = errText.isEmpty ? "Код возврата \(process.terminationStatus)" : errText
            return .failure("Ошибка скрипта: \(msg)", rawDebug: outText.isEmpty ? nil : outText)
        }

        return parseScriptJSONOutput(outText, providerId: providerId)
    }

    public static func parseScriptJSONOutput(_ jsonString: String, providerId: String, now: Date = Date()) -> UsageFetchResult {
        guard let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure("Скрипт должен вывести JSON в stdout", rawDebug: jsonString)
        }

        let plan = root["plan"] as? String
        let account = root["account"] as? String
        let fiveHour = parseScriptWindow(root["fiveHour"] as? [String: Any], id: "\(providerId)-5h", defaultTitle: "5ч", kind: .fiveHour, defaultSeconds: 18_000, now: now)
        let weekly = parseScriptWindow(root["weekly"] as? [String: Any], id: "\(providerId)-weekly", defaultTitle: "Неделя", kind: .weekly, defaultSeconds: 604_800, now: now)

        guard fiveHour != nil || weekly != nil else {
            return .failure("В JSON скрипта нет `fiveHour` или `weekly`", rawDebug: jsonString)
        }

        return .success(UsageSnapshot(
            providerId: providerId,
            accountLabel: account,
            planName: plan,
            fiveHour: fiveHour,
            weekly: weekly,
            fetchedAt: now,
            sourceLabel: "Скрипт",
            rawDebugJSON: jsonString
        ))
    }

    private static func parseScriptWindow(
        _ dict: [String: Any]?,
        id: String,
        defaultTitle: String,
        kind: LimitWindowKind,
        defaultSeconds: Int,
        now: Date
    ) -> LimitWindow? {
        guard let dict else { return nil }
        let usedVal = Formatting.parseDouble(dict["used"])
        let limitVal = Formatting.parseDouble(dict["limit"])
        let unit = dict["unit"] as? String
        let resetsAt = Formatting.parseFlexibleDate(dict["resetsAt"], now: now)

        let usedPercent: Double
        if let pct = Formatting.parseDouble(dict["usedPercent"]) {
            usedPercent = pct
        } else if let remPct = Formatting.parseDouble(dict["remainingPercent"]) {
            usedPercent = 100.0 - remPct
        } else if let usedVal, let limitVal, limitVal > 0 {
            usedPercent = (usedVal / limitVal) * 100.0
        } else {
            return nil
        }

        let title = (dict["title"] as? String) ?? defaultTitle
        return LimitWindow(
            id: id,
            title: title,
            kind: kind,
            usedPercent: usedPercent,
            usedValue: usedVal,
            limitValue: limitVal,
            unit: unit,
            resetsAt: resetsAt,
            windowSeconds: defaultSeconds
        )
    }
}
