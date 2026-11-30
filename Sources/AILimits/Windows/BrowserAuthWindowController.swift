import AppKit
import SwiftUI
import AILimitsCore

@MainActor
public final class BrowserAuthWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let manager: UsageManager
    private let sessionBox = OAuthSessionBox()

    public init(manager: UsageManager) {
        self.manager = manager
        super.init()
    }

    public func show() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            sessionBox.triggerStart?()
            return
        }

        let view = BrowserAuthView(manager: manager, sessionBox: sessionBox) { [weak self] in
            self?.window?.close()
        }
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Авторизация Grok"
        win.styleMask = [.titled, .closable]
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        sessionBox.cancelCurrent()
    }
}

@MainActor
private final class OAuthSessionBox {
    var current: GrokOAuthSession?
    var triggerStart: (() -> Void)?

    func cancelCurrent() {
        current?.cancel()
        current = nil
    }
}

private struct BrowserAuthView: View {
    @ObservedObject var manager: UsageManager
    let sessionBox: OAuthSessionBox
    let onClose: () -> Void

    @State private var isRunning = false
    @State private var statusText: String = "Подготовка авторизации..."
    @State private var errorMessage: String?
    @State private var lastAuthURL: URL?

    @State private var showCurlFallback = false
    @State private var curlOrCookieInput = ""
    @State private var fallbackMessage: String?
    @State private var fallbackSuccess = false

    private var defaultBrowserName: String {
        BrowserCookieReader.defaultBrowserDisplayName()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "safari.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color(hex: "#38BDF8"))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Авторизация Grok в \(defaultBrowserName)")
                        .font(.system(size: 15, weight: .bold))
                    Text("Войдите в свой аккаунт подписки xAI / SuperGrok в открывшемся окне браузера.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if isRunning {
                        ProgressView().controlSize(.small)
                    } else if errorMessage != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Text(statusText)
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if isRunning {
                        if let lastAuthURL {
                            Button("Открыть страницу входа снова") {
                                NSWorkspace.shared.open(lastAuthURL)
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Button("Отмена") {
                            sessionBox.cancelCurrent()
                            isRunning = false
                            errorMessage = "Авторизация отменена."
                            statusText = "Ожидание действия"
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button("Повторить вход") {
                            Task { await beginBrowserOAuth() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))

            DisclosureGroup("Запасной способ: вставить cURL / Cookie", isExpanded: $showCurlFallback) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Если вход по OAuth недоступен, вставьте `Copy as cURL` с `grok.com` из DevTools → Network или строку `Cookie`:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField("curl 'https://grok.com/...' -H 'cookie: ...' или sso=...", text: $curlOrCookieInput)
                            .textFieldStyle(.roundedBorder)
                        Button("Применить") {
                            Task { await applyManualInput() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(curlOrCookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let fallbackMessage {
                        Text(fallbackMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(fallbackSuccess ? .green : .orange)
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12, weight: .medium))
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            sessionBox.triggerStart = {
                if !isRunning {
                    Task { await beginBrowserOAuth() }
                }
            }
            Task { await beginBrowserOAuth() }
        }
    }

    private func beginBrowserOAuth() async {
        guard !isRunning else { return }
        sessionBox.cancelCurrent()

        isRunning = true
        errorMessage = nil
        lastAuthURL = nil
        statusText = "Открываем \(defaultBrowserName)..."

        let session = GrokOAuthSession()
        sessionBox.current = session

        let result = await GrokOAuthService.startBrowserLogin(
            configStore: manager.configStore,
            session: session,
            onOpenURL: { url in
                Task { @MainActor in
                    lastAuthURL = url
                    NSWorkspace.shared.open(url)
                }
            },
            onStatus: { msg in
                Task { @MainActor in
                    statusText = msg
                }
            }
        )

        sessionBox.current = nil
        isRunning = false

        switch result {
        case .success(let tokens):
            statusText = "Вход выполнен\(tokens.email.map { " (\($0))" } ?? "")! Загружаем лимиты..."
            await manager.refreshGrokCookieStatus()
            await manager.refreshProvider("grok")
            if case .connected = manager.states["grok"] {
                statusText = "Готово! Подписка Grok подключена."
                try? await Task.sleep(nanoseconds: 450_000_000)
                onClose()
            } else if case .error(let msg) = manager.states["grok"] {
                errorMessage = "Токен получен, но проверка лимитов вернула: \(msg)"
                statusText = "Проверьте подписку и попробуйте снова"
            } else {
                onClose()
            }

        case .failure(let error):
            statusText = "Вход не завершён"
            errorMessage = error.localizedDescription
        }
    }

    private func applyManualInput() async {
        fallbackMessage = nil
        if let err = await manager.applyManualGrokCookieInput(curlOrCookieInput) {
            fallbackSuccess = false
            fallbackMessage = err
        } else {
            fallbackSuccess = true
            fallbackMessage = "Готово! Лимиты Grok обновлены."
            try? await Task.sleep(nanoseconds: 400_000_000)
            onClose()
        }
    }
}
