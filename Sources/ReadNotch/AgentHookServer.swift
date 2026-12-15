import Foundation
import Network

/// Lightweight local-only HTTP server on 127.0.0.1 so any AI agent hook (Claude Code, Codex, Cursor, shell)
/// can trigger ReadNotch with a single `curl`:
///   curl -s http://127.0.0.1:47891/agent/start?name=Claude
///   curl -s http://127.0.0.1:47891/agent/stop
///   curl -s http://127.0.0.1:47891/status
final class AgentHookServer: @unchecked Sendable {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "dev.readnotch.hookserver")
    private let port: UInt16
    private let onStart: @Sendable (String) -> Void
    private let onStop: @Sendable () -> Void
    private let onToggle: @Sendable () -> Void
    private let onBookmark: @Sendable () async -> Bool
    private let statusProvider: @Sendable () async -> String

    init(
        port: UInt16,
        onStart: @escaping @Sendable (String) -> Void,
        onStop: @escaping @Sendable () -> Void,
        onToggle: @escaping @Sendable () -> Void,
        onBookmark: @escaping @Sendable () async -> Bool,
        statusProvider: @escaping @Sendable () async -> String
    ) {
        self.port = port
        self.onStart = onStart
        self.onStop = onStop
        self.onToggle = onToggle
        self.onBookmark = onBookmark
        self.statusProvider = statusProvider
    }

    func start() {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            // Port busy — app still runs fine with manual trigger
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            self.route(request: request, connection: connection)
        }
    }

    private func route(request: String, connection: NWConnection) {
        let firstLine = request.split(separator: "\r\n", maxSplits: 1).first ?? ""
        let parts = firstLine.split(separator: " ")
        let rawTarget = parts.count >= 2 ? String(parts[1]) : "/"
        let components = URLComponents(string: "http://127.0.0.1\(rawTarget)")
        let path = components?.path ?? "/"
        let queryName = components?.queryItems?.first(where: { $0.name == "name" })?.value ?? "Agent"

        switch path {
        case "/agent/start":
            onStart(queryName)
            sendResponse(connection: connection, body: #"{"ok":true,"state":"running"}"#)
        case "/agent/stop":
            onStop()
            sendResponse(connection: connection, body: #"{"ok":true,"state":"stopped"}"#)
        case "/toggle":
            onToggle()
            sendResponse(connection: connection, body: #"{"ok":true,"toggled":true}"#)
        case "/bookmark":
            let bookmarkHandler = onBookmark
            Task {
                let saved = await bookmarkHandler()
                self.sendResponse(connection: connection, body: #"{"ok":true,"saved":\#(saved)}"#)
            }
        case "/status":
            let provider = statusProvider
            Task {
                let json = await provider()
                self.sendResponse(connection: connection, body: json)
            }
        default:
            sendResponse(
                connection: connection,
                status: "404 Not Found",
                body: #"{"error":"not_found","endpoints":["/agent/start","/agent/stop","/toggle","/bookmark","/status"]}"#
            )
        }
    }

    private func sendResponse(connection: NWConnection, status: String = "200 OK", body: String) {
        let response = """
        HTTP/1.1 \(status)\r
        Content-Type: application/json\r
        Content-Length: \(body.utf8.count)\r
        Connection: close\r
        \r
        \(body)
        """
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
