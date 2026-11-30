import Foundation
import Darwin

public final class LoopbackOAuthServer: @unchecked Sendable {
    private let port: UInt16
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var stopped = false

    public init(port: UInt16) {
        self.port = port
    }

    public func start(
        pathPrefix: String = "/callback",
        onCallback: @escaping @Sendable (Result<(code: String?, state: String?, error: String?), Error>) -> Void
    ) throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "LoopbackOAuthServer", code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Не удалось создать локальный сокет для OAuth callback"
            ])
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: "LoopbackOAuthServer", code: Int(err), userInfo: [
                NSLocalizedDescriptionKey: "Порт \(port) занят другим процессом (код \(err))"
            ])
        }

        guard Darwin.listen(fd, 8) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: "LoopbackOAuthServer", code: Int(err), userInfo: [
                NSLocalizedDescriptionKey: "Ошибка listen на порту \(port) (код \(err))"
            ])
        }

        lock.lock()
        self.listenFD = fd
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.acceptLoop(pathPrefix: pathPrefix, onCallback: onCallback)
        }
    }

    private func acceptLoop(
        pathPrefix: String,
        onCallback: @escaping @Sendable (Result<(code: String?, state: String?, error: String?), Error>) -> Void
    ) {
        while true {
            lock.lock()
            let fd = listenFD
            let isStopped = stopped
            lock.unlock()
            if isStopped || fd < 0 { break }

            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr -> Int32 in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(fd, sockPtr, &addrLen)
                }
            }
            if clientFD < 0 {
                break
            }

            var buffer = [UInt8](repeating: 0, count: 16_384)
            let bytesRead = Darwin.recv(clientFD, &buffer, buffer.count, 0)
            if bytesRead > 0,
               let rawRequest = String(bytes: buffer.prefix(bytesRead), encoding: .utf8),
               let parsed = Self.parseCallbackRequestTarget(rawRequest, pathPrefix: pathPrefix) {
                let isSuccess = parsed.error == nil && parsed.code != nil
                let html = isSuccess
                    ? Self.responseHTML(title: "Готово!", body: "Авторизация выполнена. Эту вкладку можно закрыть и вернуться в AI Limits.")
                    : Self.responseHTML(title: "Ошибка входа", body: "Авторизация не завершена (\(parsed.error ?? "отменено")). Вернитесь в AI Limits.")
                Self.sendHTTP(clientFD: clientFD, status: "200 OK", html: html)
                Darwin.close(clientFD)
                stop()
                onCallback(.success(parsed))
                return
            } else {
                Self.sendHTTP(clientFD: clientFD, status: "404 Not Found", html: "<html><body>Not Found</body></html>")
                Darwin.close(clientFD)
            }
        }
    }

    public func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let fd = listenFD
        listenFD = -1
        lock.unlock()
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    public static func parseCallbackRequestTarget(
        _ rawHTTPRequest: String,
        pathPrefix: String
    ) -> (code: String?, state: String?, error: String?)? {
        guard let firstLine = rawHTTPRequest.split(whereSeparator: \.isNewline).first else {
            return nil
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let target = String(parts[1])
        guard target.hasPrefix(pathPrefix) else {
            return nil
        }
        guard let comps = URLComponents(string: "http://127.0.0.1\(target)") else {
            return nil
        }
        let items = comps.queryItems ?? []
        let code = items.first(where: { $0.name == "code" })?.value
        let state = items.first(where: { $0.name == "state" })?.value
        let error = items.first(where: { $0.name == "error_description" })?.value
            ?? items.first(where: { $0.name == "error" })?.value
        return (code, state, error)
    }

    private static func sendHTTP(clientFD: Int32, status: String, html: String) {
        let bodyData = Data(html.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(bodyData)
        payload.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                _ = Darwin.send(clientFD, base, payload.count, 0)
            }
        }
    }

    private static func responseHTML(title: String, body: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <title>\(title)</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
          .card { background: rgba(30, 41, 59, 0.9); border: 1px solid rgba(148, 163, 184, 0.25); border-radius: 16px; padding: 28px 32px; max-width: 420px; text-align: center; }
          h1 { margin: 0 0 10px; font-size: 20px; color: #38bdf8; }
          p { margin: 0; font-size: 14px; line-height: 1.5; color: #cbd5e1; }
        </style>
        </head>
        <body>
          <div class="card">
            <h1>\(title)</h1>
            <p>\(body)</p>
          </div>
        </body>
        </html>
        """
    }
}