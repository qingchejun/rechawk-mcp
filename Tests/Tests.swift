import Foundation

var failures = 0
var passed = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() { passed += 1 } else { failures += 1; print("  ✗ line \(line): \(message)") }
}

/// A data folder in /tmp with recordings and an access file
func makeLibrary(pro: Bool, readable: [String], recordings: [AIReadFile], writeAccess: Bool = true) -> Library {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("rechawk-mcp-test-\(UUID().uuidString)")
    let sessions = root.appendingPathComponent("Sessions")
    try! FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    let enc = AIReadCoding.encoder()
    for r in recordings {
        let folder = sessions.appendingPathComponent(r.id)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try! enc.encode(r).write(to: folder.appendingPathComponent(AIReadFile.fileName))
    }
    if writeAccess {
        let access = AIAccessFile(pro: pro, readable: readable, buyURL: "https://rechawk.com/#pricing", updatedAt: Date())
        try! enc.encode(access).write(to: root.appendingPathComponent(AIAccessFile.fileName))
    }
    return Library(root: root)
}

func recording(_ id: String, title: String, day: String, paragraphs: [(Double, String?, String)], notes: String? = nil) -> AIReadFile {
    let f = ISO8601DateFormatter()
    return AIReadFile(id: id, title: title, kind: "online", createdAt: f.date(from: day + "T10:00:00Z")!, duration: 3600,
                      series: nil, language: "en-US", speakers: Array(Set(paragraphs.compactMap { $0.1 })).sorted(),
                      paragraphs: paragraphs.map { AIReadParagraph(start: $0.0, end: $0.0 + 10, speaker: $0.1, text: $0.2) },
                      notes: notes, marks: [AIReadMoment(time: 30, text: "pricing idea")], slides: [], source: "x")
}

let budget = recording("2026-12-01_100000", title: "Budget meeting", day: "2026-12-01",
                       paragraphs: [(0, "Anna", "Welcome everyone."), (12, "Ben", "The marketing budget is forty thousand."), (25, "Anna", "Agreed, ship it in March.")],
                       notes: "- Budget set at 40k")
let lecture = recording("2026-12-05_090000", title: "Transformer lecture", day: "2026-12-05",
                        paragraphs: [(0, nil, "Attention is computed from queries and keys."), (70, nil, "注意力机制的计算方式。")])
let secret = recording("2026-12-08_150000", title: "Board call", day: "2026-12-08",
                       paragraphs: [(0, nil, "The budget for next year doubles.")])

let tz = TimeZone(identifier: "UTC")!
func tools(_ lib: Library) -> Tools {
    Tools(library: lib, now: { ISO8601DateFormatter().date(from: "2026-12-10T08:00:00Z")! }, timeZone: tz)
}

let tests: [(String, () -> Void)] = [
    ("free user reads only readable recordings", {
        let lib = makeLibrary(pro: false, readable: [budget.id, lecture.id], recordings: [budget, lecture, secret])
        let t = tools(lib)
        let list = t.call("list_recordings", [:]).text
        expect(list.contains("Today is 2026-12-10 (Thursday)"), "list says today")
        expect(list.contains("3 recordings match"), "locked titles still listed")
        expect(list.contains("\"Board call\"") && list.contains("LOCKED"), "locked one marked")
        let read = t.call("get_transcript", ["id": secret.id])
        expect(read.text.contains("needs RecHawk Pro") && !read.text.contains("doubles"), "locked transcript not given")
        let notes = t.call("get_notes", ["id": secret.id]).text
        expect(!notes.contains("doubles"), "locked notes not given")
        let search = t.call("search_recordings", ["query": "budget"]).text
        expect(search.contains("Budget meeting"), "readable hit shown")
        expect(!search.contains("doubles"), "locked text not shown")
        expect(search.contains("1 more recording(s) may match") && !search.contains("Board call"), "locked hit counted, title not given")
        let byTitle = t.call("search_recordings", ["query": "board"]).text
        expect(!byTitle.contains("may match"), "a locked title alone doesn't match")
    }),
    ("pro reads everything", {
        let lib = makeLibrary(pro: true, readable: [], recordings: [budget, secret])
        let t = tools(lib)
        expect(t.call("get_transcript", ["id": secret.id]).text.contains("doubles"), "pro reads locked")
        expect(!t.call("list_recordings", [:]).text.contains("LOCKED"), "nothing locked")
    }),
    ("pro lapses when RecHawk hasn't vouched for it", {
        let root = makeLibrary(pro: false, readable: [budget.id], recordings: [budget, secret])
        let access = AIAccessFile(pro: true, proUntil: Date().addingTimeInterval(-60), readable: [budget.id], buyURL: "x", updatedAt: Date())
        try! AIReadCoding.encoder().encode(access).write(to: root.root.appendingPathComponent(AIAccessFile.fileName))
        let t = tools(root)
        expect(t.call("get_transcript", ["id": secret.id]).text.contains("needs RecHawk Pro"), "expired pro: free rule")
        expect(t.call("get_transcript", ["id": budget.id]).text.contains("forty thousand"), "full ones still readable")
        var later = access
        later.proUntil = Date().addingTimeInterval(3600)
        expect(later.canRead(secret.id), "pro within its time")
    }),
    ("open in RecHawk", {
        var t = tools(makeLibrary(pro: false, readable: [], recordings: [budget]))
        var opened: [String] = []
        t.openURL = { opened.append($0); return true }
        let r = t.call("open_in_rechawk", ["id": budget.id, "at": "1:05"])
        expect(!r.isError && r.text.contains("1:05") && opened == ["rechawk://open/2026-12-01_100000?t=65"], "opens at the moment: \(opened)")
        expect(t.call("open_in_rechawk", ["id": "../etc"]).isError && opened.count == 1, "unknown id never opened")
        t.openURL = { _ in false }
        expect(t.call("open_in_rechawk", ["id": budget.id]).isError, "failure reported")
    }),
    ("local links open RecHawk from a click, and nothing else", {
        var opened: [String] = []
        let links = LocalLinks(isKnown: { $0 == "2026-12-03_200249" }, open: { opened.append($0); return true })
        func get(_ path: String, host: String = "127.0.0.1:47823", mode: String? = "navigate") -> String {
            var r = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\n"
            if let mode { r += "Sec-Fetch-Mode: \(mode)\r\n" }
            return links.respond(r + "\r\n").status
        }
        expect(get("/open?r=2026-12-03_200249&t=2272").hasPrefix("200") && opened == ["rechawk://open/2026-12-03_200249?t=2272"], "click opens the moment")
        expect(get("/open?r=2026-12-03_200249&t=5", mode: nil).hasPrefix("200"), "older browsers without the header still work")
        expect(get("/open?r=2026-12-03_200249&t=5", mode: "no-cors").hasPrefix("403"), "a page fetching it in the background is refused")
        expect(get("/open?r=2026-12-03_200249&t=5", host: "evil.example:47823").hasPrefix("403"), "another host name (DNS rebinding) refused")
        expect(get("/open?r=unknown&t=5").hasPrefix("404"), "only recordings on this Mac")
        expect(get("/open?r=..%2Fx&t=5").hasPrefix("404"), "no path tricks")
        expect(get("/open?r=2026-12-03_200249&t=1e300").hasPrefix("200") && opened.last == "rechawk://open/2026-12-03_200249?t=31536000", "huge time clamped")
        expect(links.respond("POST /open HTTP/1.1\r\nHost: 127.0.0.1:47823\r\n\r\n").status.hasPrefix("400"), "GET only")
        expect(links.respond("GET /rechawk HTTP/1.1\r\nHost: 127.0.0.1:47823\r\n\r\n").body == "rechawk-mcp", "says who it is")
        expect(opened.count == 3, "nothing else opened")
        expect(LocalLinks.page("Opened", ok: true).contains("window.close()") && !LocalLinks.page("No", ok: false).contains("window.close()"), "closes its tab only after opening")
        expect(LocalLinks.link("a b", 90) == "http://127.0.0.1:47823/open?r=a%20b&t=90", "link format")
    }),
    ("tools hand out the links in use", {
        var t = tools(makeLibrary(pro: true, readable: [], recordings: [budget]))
        t.links = { LocalLinks.link }
        expect(t.call("search_recordings", ["query": "marketing"]).text.contains("http://127.0.0.1:47823/open?r=2026-12-01_100000&t=12"), "local link in results")
    }),
    ("huge numbers don't crash", {
        let t = tools(makeLibrary(pro: true, readable: [], recordings: [budget]))
        expect(t.call("list_recordings", ["limit": 1e30, "offset": 1e300]).text.contains("match"), "limit/offset clamped")
        expect(!t.call("get_transcript", ["id": budget.id, "from": "1e30", "to": 1e300]).isError, "times clamped")
        expect(t.call("get_transcript", ["id": budget.id, "from": "9999999999999:00"]).text.contains("No words"), "huge clock text")
        expect(AIReadLink.moment("a", 1e300).hasSuffix("t=31536000") && t.clock(.infinity) == "0:00", "link and clock clamp")
    }),
    ("no access file yet", {
        let lib = makeLibrary(pro: true, readable: [], recordings: [budget], writeAccess: false)
        let r = tools(lib).call("list_recordings", [:])
        expect(r.isError && r.text.contains("open RecHawk"), "asks to open RecHawk")
    }),
    ("search links and speakers", {
        let lib = makeLibrary(pro: true, readable: [], recordings: [budget, lecture])
        let t = tools(lib)
        let s = t.call("search_recordings", ["query": "marketing budget"]).text
        expect(s.contains("https://rechawk.com/open#2026-12-01_100000&t=12"), "moment link points at the matching line: \(s)")
        expect(s.contains("Ben: The marketing budget"), "speaker name in passage")
        let zh = t.call("search_recordings", ["query": "注意力"]).text
        expect(zh.contains("Transformer lecture") && zh.contains("at [1:10](") && zh.contains("open#2026-12-05_090000&t=70)"), "Chinese search links to the matching line: \(zh)")
        let none = t.call("search_recordings", ["query": "giraffe"]).text
        expect(none.contains("Nothing readable matched"), "no match message")
        expect(t.call("search_recordings", ["query": "  "]).isError, "empty query is an error")
        let notesHit = t.call("search_recordings", ["query": "40k"]).text
        expect(notesHit.contains("from its AI notes"), "notes are searched")
    }),
    ("dates and filters", {
        let lib = makeLibrary(pro: true, readable: [], recordings: [budget, lecture, secret])
        let t = tools(lib)
        let one = t.call("list_recordings", ["from": "2026-12-05", "to": "2026-12-05"]).text
        expect(one.contains("1 recordings match") && one.contains("Transformer"), "single day inclusive: \(one)")
        let titled = t.call("list_recordings", ["title": "board"]).text
        expect(titled.contains("Board call") && !titled.contains("Budget meeting"), "title filter")
        let paged = t.call("list_recordings", ["limit": 1]).text
        expect(paged.contains("offset=1"), "next page hint")
        let scoped = t.call("search_recordings", ["query": "budget", "ids": [budget.id]]).text
        expect(!scoped.contains("Board call"), "ids limit search")
    }),
    ("transcript pages and ranges", {
        var long = budget
        long.paragraphs = (0..<400).map { AIReadParagraph(start: Double($0 * 10), end: Double($0 * 10 + 10), speaker: nil, text: String(repeating: "word ", count: 20) + "\($0)") }
        let lib = makeLibrary(pro: true, readable: [], recordings: [long])
        let t = tools(lib)
        let first = t.call("get_transcript", ["id": long.id]).text
        expect(first.count <= Tools.pageCharacters + 400, "page is capped: \(first.count)")
        expect(first.contains("More: call get_transcript"), "next page hint")
        let part = t.call("get_transcript", ["id": long.id, "from": "1:00", "to": 90]).text
        expect(part.contains("[1:00]") && part.contains("[1:20]") && !part.contains("[1:40]") && !part.contains("[0:40]"), "range: \(part)")
        expect(t.call("get_transcript", ["id": "nope"]).isError, "unknown id is an error")
    }),
    ("time parsing and clock", {
        let t = tools(makeLibrary(pro: true, readable: [], recordings: []))
        expect(t.time("1:02:03") == 3723, "h:mm:ss")
        expect(t.time("12:34") == 754, "m:ss")
        expect(t.time(90) == 90, "int")
        expect(t.time("abc") == nil, "bad text")
        expect(t.clock(3723) == "1:02:03" && t.clock(75) == "1:15", "clock")
        expect(AIReadLink.moment("a b", .nan) == "https://rechawk.com/open#a%20b&t=0", "link escapes and survives nan")
    }),
    ("protocol", {
        let s = Server(tools: tools(makeLibrary(pro: true, readable: [], recordings: [budget])))
        let initReply = s.handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
        let r = initReply?["result"] as? [String: Any]
        expect(r?["protocolVersion"] as? String == "2025-11-25", "echoes known version")
        expect((r?["instructions"] as? String)?.isEmpty == false, "has instructions")
        let old = s.handle(#"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        expect((old?["result"] as? [String: Any])?["protocolVersion"] as? String == Server.protocolVersions[0], "unknown version gets newest")
        expect(s.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil, "notification: no reply")
        let unknown = s.handle(#"{"jsonrpc":"2.0","id":"x","method":"server/discover"}"#)
        expect((unknown?["error"] as? [String: Any])?["code"] as? Int == -32601, "unknown method: not found, no crash")
        expect((s.handle("not json")?["error"] as? [String: Any])?["code"] as? Int == -32700, "parse error")
        let list = s.handle(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#)
        let names = ((list?["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        expect(names == ["list_recordings", "search_recordings", "get_transcript", "open_in_rechawk", "get_notes"], "five tools")
        let call = s.handle(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_notes","arguments":{"id":"2026-12-01_100000"}}}"#)
        let content = ((call?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String
        expect(content?.contains("Budget set at 40k") == true && content?.contains("pricing idea") == true, "notes and marks")
        expect(Server.encode(call!) != nil, "reply encodes")
    }),
]

@main
enum Runner {
    static func main() {
        for (name, test) in tests {
            let before = failures
            test()
            print(failures == before ? "✓ \(name)" : "✗ \(name)")
        }
        print("\n\(passed) assertions passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
