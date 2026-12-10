import Foundation

/// MCP over standard input and output: one JSON-RPC message per line.
/// Nothing but protocol messages may go to standard output; notes go to standard error.
struct Server {
    static let name = "rechawk"
    static let version = "1.0.0"
    /// Newest first; a client asking for one of these gets it, anything else gets the newest
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    let tools: Tools

    /// The reply to one incoming line, or nil when none is due (a notification, or nothing readable)
    func handle(_ line: String) -> [String: Any]? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let data = trimmed.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return error(NSNull(), -32700, "Parse error")
        }
        guard let method = message["method"] as? String else { return nil } // a reply to us: we never ask
        guard let id = message["id"], !(id is NSNull) else { return nil } // a notification
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
            return result(id, [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": Self.name, "title": "RecHawk", "version": Self.version],
                "instructions": Tools.instructions,
            ])
        case "ping":
            return result(id, [:])
        case "tools/list":
            return result(id, ["tools": Tools.definitions])
        case "tools/call":
            guard let name = params["name"] as? String else { return error(id, -32602, "Missing tool name") }
            let reply = tools.call(name, params["arguments"] as? [String: Any] ?? [:])
            return result(id, ["content": [["type": "text", "text": reply.text]], "isError": reply.isError])
        case "resources/list":
            return result(id, ["resources": []])
        case "prompts/list":
            return result(id, ["prompts": []])
        default:
            return error(id, -32601, "Method not found: \(method)")
        }
    }

    private func result(_ id: Any, _ result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private func error(_ id: Any, _ code: Int, _ message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    static func encode(_ message: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(message),
              var data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return nil }
        data.append(0x0A)
        return data
    }

    /// Serves until the client closes standard input
    func run() {
        let out = FileHandle.standardOutput
        while let line = readLine(strippingNewline: true) {
            guard let reply = handle(line), let data = Self.encode(reply) else { continue }
            out.write(data)
        }
    }
}

enum Log {
    static func note(_ text: String) {
        FileHandle.standardError.write(Data("rechawk-mcp: \(text)\n".utf8))
    }
}
