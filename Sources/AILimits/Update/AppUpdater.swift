import AppKit
import Foundation

struct AppUpdateInfo: Sendable, Equatable {
    let version: String
    let zipURL: URL
    let releaseNotes: String?
    let htmlURL: URL?
}

enum AppUpdaterError: LocalizedError {
    case noRelease
    case noZipAsset
    case downloadFailed(String)
    case installFailed(String)
    case upToDate

    var errorDescription: String? {
        switch self {
        case .noRelease: return "Не удалось получить список релизов"
        case .noZipAsset: return "В релизе нет файла AI-Limits-macOS.zip"
        case .downloadFailed(let m): return "Ошибка загрузки: \(m)"
        case .installFailed(let m): return "Не удалось установить: \(m)"
        case .upToDate: return "У вас уже последняя версия"
        }
    }
}

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    @Published var isChecking = false
    @Published var isInstalling = false
    @Published var lastMessage: String?
    @Published var availableUpdate: AppUpdateInfo?

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = [
            "Accept": "application/vnd.github+json",
            "User-Agent": "AILimits-Updater/\(AppVersion.current)"
        ]
        return URLSession(configuration: config)
    }()

    private init() {}

    /// Silent check on launch (no alert if up to date).
    func checkOnLaunchIfNeeded() async {
        let key = "ailimits.lastUpdateCheck"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 12 * 3600 else { return }
        do {
            let info = try await fetchLatestUpdate()
            UserDefaults.standard.set(Date(), forKey: key)
            availableUpdate = info
            presentUpdateAlert(info, allowSkip: true)
        } catch AppUpdaterError.upToDate {
            UserDefaults.standard.set(Date(), forKey: key)
        } catch {
            // Silent on launch — retry next launch if network was unavailable.
        }
    }

    func checkForUpdates(interactive: Bool) async {
        isChecking = true
        lastMessage = nil
        defer { isChecking = false }
        do {
            let info = try await fetchLatestUpdate()
            availableUpdate = info
            if interactive {
                presentUpdateAlert(info, allowSkip: true)
            }
            lastMessage = "Доступна версия \(info.version)"
        } catch AppUpdaterError.upToDate {
            availableUpdate = nil
            lastMessage = "У вас актуальная версия \(AppVersion.current)"
            if interactive {
                presentInfo(title: "Обновления", message: lastMessage!)
            }
        } catch {
            lastMessage = error.localizedDescription
            if interactive {
                presentInfo(title: "Обновления", message: error.localizedDescription)
            }
        }
    }

    func install(_ info: AppUpdateInfo) async {
        isInstalling = true
        lastMessage = "Скачивание \(info.version)…"
        defer { isInstalling = false }
        do {
            let zipURL = try await downloadZip(from: info.zipURL)
            lastMessage = "Установка в /Applications…"
            try await installZipReplacingApp(zipURL: zipURL, version: info.version)
        } catch {
            lastMessage = error.localizedDescription
            presentInfo(title: "Ошибка обновления", message: error.localizedDescription)
        }
    }

    // MARK: - Network

    private func fetchLatestUpdate() async throws -> AppUpdateInfo {
        let (data, response) = try await session.data(from: AppVersion.releasesAPIURL)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AppUpdaterError.noRelease }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppUpdaterError.noRelease
        }
        let tag = (json["tag_name"] as? String) ?? ""
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty else { throw AppUpdaterError.noRelease }

        if !AppVersion.isNewer(version, than: AppVersion.current) {
            throw AppUpdaterError.upToDate
        }

        let assets = json["assets"] as? [[String: Any]] ?? []
        let zipAsset = assets.first { asset in
            let name = (asset["name"] as? String)?.lowercased() ?? ""
            return name.hasSuffix(".zip") && (name.contains("ai-limits") || name.contains("ailimits") || name == "ai-limits-macos.zip")
        }
        guard let zipAsset,
              let urlString = zipAsset["browser_download_url"] as? String,
              let zipURL = URL(string: urlString) else {
            throw AppUpdaterError.noZipAsset
        }

        let notes = json["body"] as? String
        let html = (json["html_url"] as? String).flatMap(URL.init(string:))
        return AppUpdateInfo(version: version, zipURL: zipURL, releaseNotes: notes, htmlURL: html)
    }

    private func downloadZip(from url: URL) async throws -> URL {
        let (tempURL, response) = try await session.download(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw AppUpdaterError.downloadFailed("HTTP \(status)")
        }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("AI-Limits-update-\(UUID().uuidString).zip")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    /// Unzip, replace `/Applications/AI Limits.app`, relaunch.
    private func installZipReplacingApp(zipURL: URL, version: String) async throws {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("ailimits-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipURL.path, workDir.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else {
            throw AppUpdaterError.installFailed("не удалось распаковать архив")
        }

        guard let appURL = findAppBundle(in: workDir) else {
            throw AppUpdaterError.installFailed("в архиве нет AI Limits.app")
        }

        let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw AppUpdaterError.installFailed("в бандле отсутствует или повреждён Info.plist")
        }
        let bundleId = plist["CFBundleIdentifier"] as? String
        let shortVersion = plist["CFBundleShortVersionString"] as? String
        guard bundleId == "com.batyaos.ailimits" else {
            throw AppUpdaterError.installFailed("неверный CFBundleIdentifier: \(bundleId ?? "nil")")
        }
        guard shortVersion == version else {
            throw AppUpdaterError.installFailed("версия бандла (\(shortVersion ?? "nil")) не совпадает с релизом (\(version))")
        }

        let target = URL(fileURLWithPath: "/Applications/AI Limits.app")
        let staging = URL(fileURLWithPath: "/Applications/.AI Limits.app.new")
        let backup = URL(fileURLWithPath: "/Applications/.AI Limits.app.backup")
        let companion = workDir.appendingPathComponent("install-and-relaunch.sh")
        let script = """
        #!/bin/zsh
        set -euo pipefail

        TARGET=\(shellQuote(target.path))
        STAGING=\(shellQuote(staging.path))
        BACKUP=\(shellQuote(backup.path))
        SRC=\(shellQuote(appURL.path))
        WORKDIR=\(shellQuote(workDir.path))
        ZIPFILE=\(shellQuote(zipURL.path))

        moved_backup=0
        installed_new=0

        cleanup() {
            local rc=$?
            if [[ $rc -ne 0 ]]; then
                /bin/rm -rf "$STAGING" || true
                if [[ $moved_backup -eq 1 && $installed_new -eq 0 && -d "$BACKUP" ]]; then
                    /bin/rm -rf "$TARGET" || true
                    /bin/mv "$BACKUP" "$TARGET" || true
                fi
            fi
            /bin/rm -rf "$WORKDIR" || true
            /bin/rm -f "$ZIPFILE" || true
        }
        trap cleanup EXIT

        sleep 1
        /usr/bin/pkill -x AILimits 2>/dev/null || true
        sleep 0.5

        /bin/rm -rf "$STAGING" "$BACKUP"
        /usr/bin/ditto --norsrc "$SRC" "$STAGING"
        /usr/bin/xattr -cr "$STAGING"
        /usr/bin/codesign --force --deep --sign - "$STAGING"
        /usr/bin/codesign --verify --deep --strict "$STAGING"

        if [[ -d "$TARGET" ]]; then
            /bin/mv "$TARGET" "$BACKUP"
            moved_backup=1
        fi

        /bin/mv "$STAGING" "$TARGET"
        /usr/bin/open "$TARGET"
        installed_new=1
        /bin/rm -rf "$BACKUP"
        """
        try script.write(to: companion, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: companion.path)

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/zsh")
        launcher.arguments = [companion.path]
        try launcher.run()

        lastMessage = "Устанавливается \(version)…"
        NSApp.terminate(nil)
    }

    private func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                if url.pathExtension == "app", url.lastPathComponent == "AI Limits.app" {
                    return url
                }
            }
        }
        return nil
    }

    private func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - UI

    private func presentUpdateAlert(_ info: AppUpdateInfo, allowSkip: Bool) {
        let alert = NSAlert()
        alert.messageText = "Доступна версия \(info.version)"
        alert.informativeText = [
            "Сейчас установлена \(AppVersion.current).",
            "Обновление скачается и заменит приложение в /Applications.",
            info.releaseNotes.map { String($0.prefix(400)) }
        ].compactMap { $0 }.joined(separator: "\n\n")
        alert.addButton(withTitle: "Обновить")
        if allowSkip {
            alert.addButton(withTitle: "Позже")
        }
        if info.htmlURL != nil {
            alert.addButton(withTitle: "Страница релиза")
        }
        let response = alert.runModal()
        let releaseBtn: NSApplication.ModalResponse = allowSkip ? .alertThirdButtonReturn : .alertSecondButtonReturn
        if response == .alertFirstButtonReturn {
            Task { await install(info) }
        } else if info.htmlURL != nil, response == releaseBtn, let url = info.htmlURL {
            NSWorkspace.shared.open(url)
        }
    }

    private func presentInfo(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
