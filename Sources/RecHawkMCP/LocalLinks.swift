import Foundation
import Network

/// Links that open a moment in RecHawk with one click, from any chat app.
///
/// Claude desktop opens links in its own built-in browser, which won't hand rechawk:// to macOS (tried
/// 2026-12-10). So while this server runs it also answers http://127.0.0.1:47823/open?r=<id>&t=<seconds>
/// on this Mac only: the click reaches us, and we open RecHawk ourselves. Nothing leaves the Mac.
/// Several AI tools may each start rechawk-mcp; the first one gets the port and the others rely on it.
/// When nobody serves it, links fall back to rechawk.com/open, which works from a real browser.
final class LocalLinks {
    static let port: UInt16 = 47823
    static let host = "127.0.0.1"

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "rechawk-mcp.links")
    private let isKnown: (String) -> Bool
    private let open: (String) -> Bool

    /// `isKnown`: is this a recording here (nothing else gets opened); `open`: hands a rechawk:// URL to macOS
    init(isKnown: @escaping (String) -> Bool, open: @escaping (String) -> Bool) {
        self.isKnown = isKnown
        self.open = open
    }

    static func link(_ id: String, _ seconds: Double) -> String {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? id
        return "http://\(host):\(port)/open?r=\(safe)&t=\(SafeTime.seconds(seconds))"
    }

    /// Starts serving; false when the port is taken (by another rechawk-mcp, or something else)
    func start() -> Bool {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(Self.host), port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = false
        guard let listener = try? NWListener(using: params) else { return false }
        let ready = DispatchSemaphore(value: 0)
        var ok = false
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: ok = true; ready.signal()
            case .failed, .cancelled: ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 2)
        if ok { self.listener = listener } else { listener.cancel() }
        return ok
    }

    /// Is some rechawk-mcp answering links on this Mac right now
    static func someoneServes() -> Bool {
        guard let url = URL(string: "http://\(host):\(port)/rechawk") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 1)
        request.httpMethod = "GET"
        let done = DispatchSemaphore(value: 0)
        var mine = false
        URLSession.shared.dataTask(with: request) { data, _, _ in
            mine = data.map { String(decoding: $0, as: UTF8.self) } == "rechawk-mcp"
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 1.5)
        return mine
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { connection.cancel(); return }
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let (status, type, body) = self.respond(request)
            let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
        // A client that never sends anything doesn't keep a connection open
        queue.asyncAfter(deadline: .now() + 5) { connection.cancel() }
    }

    /// The reply to one raw HTTP request (pure apart from `open`; tested)
    func respond(_ request: String) -> (status: String, type: String, body: String) {
        let lines = request.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET", let url = URLComponents(string: String(parts[1])) else {
            return ("400 Bad Request", "text/plain", "bad request")
        }
        // Only a page loaded by this Mac's own address: a web page that renamed itself to point here
        // (DNS rebinding) sends its own host name and gets nothing
        let host = lines.dropFirst().first { $0.lowercased().hasPrefix("host:") }?
            .dropFirst(5).trimmingCharacters(in: .whitespaces) ?? ""
        guard host == "\(Self.host):\(Self.port)" || host == "localhost:\(Self.port)" else {
            return ("403 Forbidden", "text/plain", "forbidden")
        }
        if url.path == "/rechawk" { return ("200 OK", "text/plain", "rechawk-mcp") }
        guard url.path == "/open" else { return ("404 Not Found", "text/plain", "not found") }
        // Opened by a click, not fetched behind the scenes by some other page (browsers say which)
        let mode = lines.first { $0.lowercased().hasPrefix("sec-fetch-mode:") }?
            .dropFirst("sec-fetch-mode:".count).trimmingCharacters(in: .whitespaces).lowercased()
        if let mode, mode != "navigate" { return ("403 Forbidden", "text/plain", "forbidden") }
        let id = url.queryItems?.first { $0.name == "r" }?.value ?? ""
        let t = url.queryItems?.first { $0.name == "t" }?.value.flatMap(Double.init) ?? 0
        guard id.range(of: "^[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil, !id.contains(".."), isKnown(id) else {
            return ("404 Not Found", "text/html; charset=utf-8", Self.page("This recording isn't on this Mac.", ok: false))
        }
        guard open("rechawk://open/\(id)?t=\(SafeTime.seconds(t))") else {
            return ("500 Internal Server Error", "text/html; charset=utf-8", Self.page("Couldn't open RecHawk. Is it in Applications?", ok: false))
        }
        return ("200 OK", "text/html; charset=utf-8", Self.page("Opened in RecHawk", ok: true))
    }

    /// The links to hand out now: this Mac's own while someone serves them (trying to become that someone
    /// when the port is free), rechawk.com's otherwise
    func current() -> (String, Double) -> String {
        if listener != nil || start() || Self.someoneServes() { return Self.link }
        return AIReadLink.moment
    }

    /// The page left behind by the click. When it worked, it closes its own tab: a tab another app opened
    /// with nothing else in its history may be closed by its page (HTML's "script-closable"), so nothing
    /// is left over. Where a browser won't, it says the tab can go
    static func page(_ message: String, ok: Bool) -> String {
        let closing = ok ? "<script>setTimeout(function(){window.close()},150)</script>" : ""
        let hint = ok ? "<p style=\"color:#6e6e73;font-size:14px\">You can close this tab.</p>" : ""
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="robots" content="noindex">\
        <title>RecHawk</title></head><body style="font:16px -apple-system,sans-serif;color:#1d1d1f;\
        background:#fbfaf8;display:grid;place-items:center;align-content:center;min-height:90vh;margin:0;text-align:center">\
        <p>\(message)</p>\(hint)\(closing)</body></html>
        """
    }
}
