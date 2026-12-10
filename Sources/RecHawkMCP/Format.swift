import Foundation

// The files RecHawk writes for AI tools, and the only thing rechawk-mcp reads.
// RecHawk compiles this same file, so the two sides can't drift apart.
//
//   <data folder>/ai-access.json              which recordings may be read
//   <data folder>/Sessions/<id>/ai-read.json  one recording, ready to read
//
// <data folder> is ~/Library/Application Support/RecHawk.

/// One paragraph of a transcript. Times are seconds from the start of the recording.
struct AIReadParagraph: Codable, Equatable {
    var start: Double
    var end: Double
    /// The speaker's name, when RecHawk told the voices apart
    var speaker: String?
    var text: String
}

/// Something at a moment in the recording: a mark the listener made, or the words on a slide
struct AIReadMoment: Codable, Equatable {
    var time: Double
    var text: String
}

/// One recording, as the listener sees it in RecHawk: proofread text, names, edits applied
struct AIReadFile: Codable, Equatable {
    static let fileName = "ai-read.json"
    static let currentVersion = 1

    var version = AIReadFile.currentVersion
    var id: String
    var title: String
    /// "online" (a call or an online talk) or "in-person"
    var kind: String
    var createdAt: Date
    /// Seconds
    var duration: Double
    /// The course or talk series it belongs to
    var series: String?
    /// Speech language, like "en-US" or "zh-CN"
    var language: String
    /// Everyone who spoke, in order of first appearance; empty when voices weren't told apart
    var speakers: [String]
    var paragraphs: [AIReadParagraph]
    /// The AI notes (Markdown), if there are any
    var notes: String?
    var marks: [AIReadMoment]
    var slides: [AIReadMoment]
    /// RecHawk's own fingerprint of what this was made from (tells it when to write it again)
    var source: String
}

/// Which recordings an AI tool may read. RecHawk works this out from the license; rechawk-mcp just follows it.
struct AIAccessFile: Codable, Equatable {
    static let fileName = "ai-access.json"
    static let currentVersion = 1

    var version = AIAccessFile.currentVersion
    /// RecHawk Pro: every recording can be read
    var pro: Bool
    /// Pro counts until then: RecHawk checks the license online now and then, and when it hasn't for a
    /// while (or the app hasn't run), the free-version rule applies again. nil: no end
    var proUntil: Date? = nil
    /// Ids of the recordings that can be read (all of them with Pro)
    var readable: [String]
    /// Where to get RecHawk Pro
    var buyURL: String
    var updatedAt: Date
}

enum AIReadCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

enum AIReadLink {
    /// A link that opens the recording in RecHawk at that moment. AI chat apps drop rechawk:// links, so it
    /// goes through a page on rechawk.com that hands over to RecHawk. Everything after # stays in the
    /// browser: the site never learns which recording.
    static func moment(_ id: String, _ seconds: Double) -> String {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? id
        return "https://rechawk.com/open#\(safe)&t=\(SafeTime.seconds(seconds))"
    }
}

enum SafeTime {
    /// Whole seconds, 0…a year: Int(Double) traps on NaN, infinity and huge values
    static func seconds(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(0, value), 31_536_000).rounded(.down))
    }
}
