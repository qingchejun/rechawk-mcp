import Foundation

// rechawk-mcp: lets AI tools (Claude, Codex, Cursor…) read the recordings RecHawk made on this Mac.
//   rechawk-mcp                 serve MCP on standard input/output
//   rechawk-mcp --data <folder> read another RecHawk data folder (testing)
//   rechawk-mcp --version

var root = Library.standardRoot
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let arg = args.removeFirst()
    switch arg {
    case "--version":
        print("rechawk-mcp \(Server.version)")
        exit(0)
    case "--data":
        guard !args.isEmpty else { Log.note("--data needs a folder"); exit(2) }
        root = URL(fileURLWithPath: (args.removeFirst() as NSString).expandingTildeInPath, isDirectory: true)
    default:
        break // unknown flags are ignored, so older and newer RecHawk builds can share a command line
    }
}

Log.note("serving \(root.path)")
let library = Library(root: root)
var tools = Tools(library: library)
// Only recordings RecHawk prepared get opened from a link (checked on disk: links are answered on another thread)
let sessions = library.sessions
let links = LocalLinks(isKnown: { (id: String) -> Bool in
    FileManager.default.fileExists(atPath: sessions.appendingPathComponent(id).appendingPathComponent(AIReadFile.fileName).path)
}, open: tools.openURL)
if !links.start() { Log.note("link port \(LocalLinks.port) in use; sharing it or using rechawk.com links") }
tools.links = { () -> (String, Double) -> String in links.current() }
Server(tools: tools).run()
