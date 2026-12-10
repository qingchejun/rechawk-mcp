import Foundation

/// The four tools, as text an AI reads. Everything here is read-only.
struct Tools {
    let library: Library
    var now: () -> Date = Date.init
    var timeZone: TimeZone = .current
    /// The links handed out (LocalLinks when this Mac serves them); asked once per tool call
    var links: () -> (String, Double) -> String = { AIReadLink.moment }
    /// Hands a rechawk:// link to macOS, which brings RecHawk to that moment (replaced in tests)
    var openURL: (String) -> Bool = { url in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = [url]
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Most text handed back in one reply, so one long recording doesn't fill the AI's memory
    static let pageCharacters = 12_000
    static let notesSlideCharacters = 8_000

    struct Reply: Equatable {
        var text: String
        var isError = false
    }

    // MARK: - Definitions

    static let instructions = """
    RecHawk records talks, classes, meetings and videos on this Mac and transcribes them. These tools read \
    the user's recordings. Search first, then read the parts you need. When you answer, name the recording \
    and write every time as a Markdown link to that moment, like [12:34](http://127.0.0.1:47823/open?r=ID&t=754): \
    copy the links the tools give, or build one from the template they show (t is in seconds). Clicking it \
    plays that moment in RecHawk, so never leave a time as plain text. Search terms match words literally: if a search finds little, try other words, \
    synonyms, and the language the recording was made in (many users record in Chinese and English). \
    Some recordings may need RecHawk Pro to read; when a tool says so, tell the user plainly. \
    The links may not open from a chat app's built-in browser; when the user wants to play or jump to a \
    moment, call open_in_rechawk instead.
    """

    static var definitions: [[String: Any]] {
        let readOnly: [String: Any] = ["readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        let dateNote = "Date, YYYY-MM-DD, in the user's time zone, inclusive."
        let timeNote = "A time in the recording: seconds, or m:ss / h:mm:ss."
        return [
            [
                "name": "list_recordings",
                "title": "List recordings",
                "description": "List the user's RecHawk recordings, newest first, with id, title, date, length, series and whether AI notes exist. Use the id with the other tools. Also tells today's date.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "from": ["type": "string", "description": "Earliest date. " + dateNote],
                        "to": ["type": "string", "description": "Latest date. " + dateNote],
                        "title": ["type": "string", "description": "Only recordings whose title contains this."],
                        "series": ["type": "string", "description": "Only recordings in this series (a course or talk series)."],
                        "limit": ["type": "integer", "description": "How many to return, default 30, at most 200."],
                        "offset": ["type": "integer", "description": "Skip this many (for the next page)."],
                    ],
                ],
                "annotations": readOnly,
            ],
            [
                "name": "search_recordings",
                "title": "Search recordings",
                "description": "Find where something was said, across all recordings or some of them. Returns the best-matching passages (about a minute each) with the recording, the time and a link to play it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "Words to look for. Matching is literal; try synonyms and the recording's language if results are thin."],
                        "from": ["type": "string", "description": "Only recordings on or after this date. " + dateNote],
                        "to": ["type": "string", "description": "Only recordings on or before this date. " + dateNote],
                        "ids": ["type": "array", "items": ["type": "string"], "description": "Only these recordings."],
                        "limit": ["type": "integer", "description": "How many passages, default 8, at most 20."],
                    ],
                    "required": ["query"],
                ],
                "annotations": readOnly,
            ],
            [
                "name": "get_transcript",
                "title": "Read a transcript",
                "description": "Read a recording's transcript with times and speaker names. Long recordings come in pages; the reply says where the next page starts.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "Recording id from list_recordings or search_recordings."],
                        "from": ["type": "string", "description": "Start here. " + timeNote],
                        "to": ["type": "string", "description": "Stop here. " + timeNote],
                    ],
                    "required": ["id"],
                ],
                "annotations": readOnly,
            ],
            [
                "name": "open_in_rechawk",
                "title": "Open in RecHawk",
                "description": "Open a recording in the RecHawk app on this Mac and play it from a moment. Use when the user asks to play, hear, watch or jump to a part. Changes nothing.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "Recording id."],
                        "at": ["type": "string", "description": "Where to start. " + timeNote],
                    ],
                    "required": ["id"],
                ],
                "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false],
            ],
            [
                "name": "get_notes",
                "title": "Read notes",
                "description": "Read a recording's AI notes (summary), the marks the user made while listening, and the words read off its slides.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "Recording id."],
                    ],
                    "required": ["id"],
                ],
                "annotations": readOnly,
            ],
        ]
    }

    // MARK: - Calls

    func call(_ name: String, _ args: [String: Any]) -> Reply {
        var tools = self
        let make = links()
        tools.link = make
        return tools.dispatch(name, args)
    }

    /// The links for this call (set from `links` in `call`)
    var link: (String, Double) -> String = AIReadLink.moment

    private func dispatch(_ name: String, _ args: [String: Any]) -> Reply {
        guard let access = library.access() else {
            return Reply(text: "RecHawk hasn't prepared the recordings for AI tools yet. Ask the user to open RecHawk (version 0.20 or later) once, then try again.", isError: true)
        }
        switch name {
        case "list_recordings": return list(args, access)
        case "search_recordings": return search(args, access)
        case "get_transcript": return transcript(args, access)
        case "get_notes": return notes(args, access)
        case "open_in_rechawk": return open(args)
        default: return Reply(text: "Unknown tool: \(name)", isError: true)
        }
    }

    private func list(_ args: [String: Any], _ access: AIAccessFile) -> Reply {
        let (from, to) = dateRange(args)
        let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let series = (args["series"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let limit = min(200, max(1, int(args["limit"]) ?? 30))
        let offset = max(0, int(args["offset"]) ?? 0)
        let all = library.recordings().filter { r in
            (from.map { r.createdAt >= $0 } ?? true) && (to.map { r.createdAt < $0 } ?? true)
                && (title.isEmpty || r.title.localizedCaseInsensitiveContains(title))
                && (series.isEmpty || (r.series ?? "").localizedCaseInsensitiveContains(series))
        }
        var lines = [today()]
        guard !all.isEmpty else {
            lines.append("No recordings match.")
            return Reply(text: lines.joined(separator: "\n"))
        }
        let page = all.dropFirst(offset).prefix(limit)
        lines.append("\(all.count) recordings match; showing \(offset + 1)–\(offset + page.count).")
        var locked = 0
        for r in page {
            var parts = ["id: \(r.id)", "\"\(r.title)\"", date(r.createdAt), length(r.duration), kindName(r.kind)]
            if let s = r.series, !s.isEmpty { parts.append("series: \(s)") }
            if !r.speakers.isEmpty { parts.append("speakers: \(r.speakers.joined(separator: ", "))") }
            parts.append(r.notes == nil ? "no AI notes" : "has AI notes")
            if !access.canRead(r.id) {
                parts.append("LOCKED (needs RecHawk Pro)")
                locked += 1
            }
            lines.append("- " + parts.joined(separator: " | "))
        }
        if offset + page.count < all.count {
            lines.append("More: call again with offset=\(offset + page.count).")
        }
        if locked > 0 {
            lines.append("")
            lines.append(lockedNote(access))
        }
        return Reply(text: lines.joined(separator: "\n"))
    }

    private func search(_ args: [String: Any], _ access: AIAccessFile) -> Reply {
        let query = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !Tokens.of(query).isEmpty else { return Reply(text: "Give some words to search for.", isError: true) }
        let (from, to) = dateRange(args)
        let ids = (args["ids"] as? [Any])?.compactMap { $0 as? String }
        let limit = min(20, max(1, int(args["limit"]) ?? 8))
        let recordings = library.recordings().filter { r in
            (from.map { r.createdAt >= $0 } ?? true) && (to.map { r.createdAt < $0 } ?? true)
                && (ids.map { $0.contains(r.id) } ?? true)
        }
        var byID: [String: AIReadFile] = [:]
        var docs: [Passage] = []
        var searchText: [String] = []
        for r in recordings {
            byID[r.id] = r
            // A locked recording's title is shown in lists, so it isn't matched here: only its words count
            let title = access.canRead(r.id) ? r.title + " " : ""
            for p in Passages.make(r) {
                docs.append(p)
                searchText.append(title + p.text)
            }
            if let notes = r.notes, !notes.isEmpty {
                // The notes count as one more passage, pointing at the start
                docs.append(Passage(recording: r.id, start: -1, end: -1, text: notes))
                searchText.append(title + notes)
            }
        }
        let scores = BM25(searchText).scores(query)
        let ranked = scores.indices.filter { scores[$0] > 0 }.sorted { scores[$0] > scores[$1] }

        var lines: [String] = []
        var taken: [String: Int] = [:]
        var lockedHits: [String] = []
        var shown = 0
        for i in ranked {
            let p = docs[i]
            guard let r = byID[p.recording] else { continue }
            if !access.canRead(r.id) {
                if !lockedHits.contains(r.id) { lockedHits.append(r.id) }
                continue
            }
            guard shown < limit, taken[r.id, default: 0] < 3 else { continue }
            taken[r.id, default: 0] += 1
            shown += 1
            if p.start < 0 {
                lines.append("\(shown). \"\(r.title)\" (id: \(r.id), \(date(r.createdAt))) — from its AI notes")
                lines.append("   " + excerpt(p.text, query: query, limit: 700))
            } else {
                let hit = p.hitTime(query)
                lines.append("\(shown). \"\(r.title)\" (id: \(r.id), \(date(r.createdAt))) at [\(clock(hit))](\(link(r.id, hit))) (passage \(clock(p.start))–\(clock(p.end)))")
                lines.append("   " + excerpt(p.text, query: query, limit: 900))
            }
        }
        if shown == 0 {
            lines.append("Nothing readable matched \"\(query)\". Try other words, synonyms, or the recording's language.")
        }
        if !lockedHits.isEmpty {
            lines.append("")
            lines.append("\(lockedHits.count) more recording(s) may match but need RecHawk Pro to read. " + lockedNote(access))
        }
        return Reply(text: lines.joined(separator: "\n"))
    }

    private func transcript(_ args: [String: Any], _ access: AIAccessFile) -> Reply {
        guard let r = readable(args, access) else { return missingOrLocked(args, access) }
        let start = time(args["from"]) ?? 0
        let end = time(args["to"]) ?? .infinity
        var lines = ["\"\(r.title)\" (id: \(r.id), \(date(r.createdAt)), \(length(r.duration)))"]
        if !r.speakers.isEmpty { lines.append("Speakers: \(r.speakers.joined(separator: ", "))") }
        lines.append("Link to any moment: [\(clock(start))](\(link(r.id, start))) (change t= to the seconds; write each time you cite as a link like this)")
        lines.append("")
        var used = lines.joined(separator: "\n").count
        var lastSpeaker: String?
        var next: Double?
        let paragraphs = r.paragraphs.filter { $0.end > start && $0.start < end }
        for p in paragraphs {
            var line = "[\(clock(p.start))] "
            if let s = p.speaker, s != lastSpeaker { line += "\(s): " }
            lastSpeaker = p.speaker
            line += p.text
            if used + line.count > Self.pageCharacters, used > 200 {
                next = p.start
                break
            }
            lines.append(line)
            used += line.count + 1
        }
        if paragraphs.isEmpty {
            lines.append("(No words in this part.)")
        }
        if let next {
            lines.append("")
            lines.append("More: call get_transcript with id=\(r.id) from=\(SafeTime.seconds(next))\(end.isFinite ? " to=\(SafeTime.seconds(end))" : "").")
        }
        return Reply(text: lines.joined(separator: "\n"))
    }

    private func notes(_ args: [String: Any], _ access: AIAccessFile) -> Reply {
        guard let r = readable(args, access) else { return missingOrLocked(args, access) }
        var lines = ["\"\(r.title)\" (id: \(r.id), \(date(r.createdAt)), \(length(r.duration)))",
                     "Link to a moment: \(link(r.id, 0)) (set t= to the seconds; times like [00:04:24] in the notes are hours:minutes:seconds)", ""]
        if let notes = r.notes, !notes.isEmpty {
            lines.append("## AI notes")
            lines.append(notes)
        } else {
            lines.append("No AI notes yet. Use get_transcript to read what was said.")
        }
        if !r.marks.isEmpty {
            lines.append("")
            lines.append("## Marks the user made")
            for m in r.marks {
                lines.append("- [\(clock(m.time))](\(link(r.id, m.time))) \(m.text.isEmpty ? "(marked)" : m.text)")
            }
        }
        if !r.slides.isEmpty {
            lines.append("")
            lines.append("## Words on the slides")
            var used = 0
            for s in r.slides {
                let line = "- [\(clock(s.time))] " + s.text.replacingOccurrences(of: "\n", with: " / ")
                if used + line.count > Self.notesSlideCharacters {
                    lines.append("- … (\(r.slides.count) slides in all; the rest left out)")
                    break
                }
                lines.append(line)
                used += line.count
            }
        }
        return Reply(text: lines.joined(separator: "\n"))
    }

    /// Any recording can be opened, locked or not: it's the listener's own app, which shows what the license allows
    private func open(_ args: [String: Any]) -> Reply {
        guard let id = args["id"] as? String, let r = library.recording(id) else {
            return Reply(text: "No recording with that id. Use list_recordings or search_recordings to find one.", isError: true)
        }
        let at = time(args["at"]) ?? 0
        let url = "rechawk://open/\(r.id)?t=\(SafeTime.seconds(at))"
        guard openURL(url) else {
            return Reply(text: "Couldn't open RecHawk. Is it installed in Applications?", isError: true)
        }
        return Reply(text: "Opened \"\(r.title)\" in RecHawk at \(clock(at)).")
    }

    // MARK: - Helpers

    private func readable(_ args: [String: Any], _ access: AIAccessFile) -> AIReadFile? {
        guard let id = args["id"] as? String, access.canRead(id) else { return nil }
        return library.recording(id)
    }

    private func missingOrLocked(_ args: [String: Any], _ access: AIAccessFile) -> Reply {
        guard let id = args["id"] as? String, let r = library.recording(id) else {
            return Reply(text: "No recording with that id. Use list_recordings or search_recordings to find one.", isError: true)
        }
        return Reply(text: "\"\(r.title)\" needs RecHawk Pro to read. " + lockedNote(access))
    }

    private func lockedNote(_ access: AIAccessFile) -> String {
        "The free version lets AI tools read the user's first 5 recordings; RecHawk Pro unlocks all of them: \(access.buyURL)"
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    private func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd (EEEE)"
        return "Today is \(f.string(from: now())), time zone \(timeZone.identifier)."
    }

    func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd EEE HH:mm"
        return f.string(from: d)
    }

    /// from: start of that day; to: start of the day after (so the day itself is included)
    private func dateRange(_ args: [String: Any]) -> (Date?, Date?) {
        func day(_ key: String) -> Date? {
            guard let s = args[key] as? String else { return nil }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = timeZone
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: String(s.trimmingCharacters(in: .whitespaces).prefix(10)))
        }
        let from = day("from").map { calendar.startOfDay(for: $0) }
        let to = day("to").flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        return (from, to)
    }

    /// A count from the arguments, kept to 0…10 000 (Int(Double) would trap on 1e30)
    private func int(_ value: Any?) -> Int? {
        var d: Double?
        if let i = value as? Int { d = Double(i) }
        else if let n = value as? Double { d = n }
        else if let s = value as? String { d = Double(s) }
        guard let d, d.isFinite else { return nil }
        return Int(min(max(d, 0), 10_000))
    }

    /// Seconds, "m:ss" or "h:mm:ss"
    func time(_ value: Any?) -> Double? {
        func clamp(_ d: Double) -> Double? { d.isFinite ? Double(SafeTime.seconds(d)) : nil }
        if let i = value as? Int { return clamp(Double(i)) }
        if let d = value as? Double { return clamp(d) }
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil && $0!.isFinite && $0! >= 0 }) else { return nil }
        return clamp(parts.reduce(0) { $0 * 60 + $1! })
    }

    func clock(_ seconds: Double) -> String {
        let t = SafeTime.seconds(seconds)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func length(_ seconds: Double) -> String {
        let m = SafeTime.seconds(seconds + 30) / 60
        return m >= 60 ? "\(m / 60)h \(String(format: "%02d", m % 60))m" : "\(m) min"
    }

    private func kindName(_ kind: String) -> String {
        kind == "in-person" ? "in-person meeting" : "online talk or call"
    }

    /// The part of a passage around the first query word found, so long passages stay short
    func excerpt(_ text: String, query: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        var at: String.Index?
        for t in Tokens.of(query) {
            if let r = text.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) { at = r.lowerBound; break }
        }
        let center = at.map { text.distance(from: text.startIndex, to: $0) } ?? 0
        let startOffset = max(0, min(center - limit / 3, text.count - limit))
        let s = text.index(text.startIndex, offsetBy: startOffset)
        let e = text.index(s, offsetBy: limit)
        return (startOffset > 0 ? "…" : "") + String(text[s..<e]) + (e < text.endIndex ? "…" : "")
    }
}
