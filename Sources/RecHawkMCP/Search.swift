import Foundation

/// About a minute of a transcript: what a search hit points at
struct Passage: Equatable {
    var recording: String
    var start: Double
    var end: Double
    var text: String
    /// Where each paragraph in it starts, and its words: a hit links to the line that matched
    var lines: [(start: Double, text: String)] = []

    static func == (a: Passage, b: Passage) -> Bool {
        a.recording == b.recording && a.start == b.start && a.end == b.end && a.text == b.text
    }

    /// The start of the first line holding any of the query's words (the passage start when none does)
    func hitTime(_ query: String) -> Double {
        let terms = Set(Tokens.of(query))
        for line in lines where !terms.isDisjoint(with: Tokens.of(line.text)) { return line.start }
        return start
    }
}

enum Passages {
    /// A passage ends once it covers this many seconds…
    static let span: Double = 60
    /// …or holds this much text (Chinese, Japanese and Korean characters count one, other words two)
    static let maxUnits = 400

    static func make(_ file: AIReadFile) -> [Passage] {
        var out: [Passage] = []
        var current: Passage?
        var units = 0
        var lastSpeaker: String?
        for p in file.paragraphs {
            var text = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let s = p.speaker, s != lastSpeaker || current == nil {
                text = "\(s): \(text)"
            }
            lastSpeaker = p.speaker
            if current == nil {
                current = Passage(recording: file.id, start: p.start, end: p.end, text: "")
                units = 0
            }
            current!.text += current!.text.isEmpty ? text : " " + text
            current!.lines.append((p.start, text))
            current!.end = max(current!.end, p.end)
            units += Self.units(text)
            if current!.end - current!.start >= span || units >= maxUnits {
                out.append(current!)
                current = nil
            }
        }
        if let current { out.append(current) }
        return out
    }

    static func units(_ text: String) -> Int {
        var n = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if Tokens.isCJK(scalar) {
                n += 1
                inWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inWord { n += 2 }
                inWord = true
            } else {
                inWord = false
            }
        }
        return n
    }
}

enum Tokens {
    private static let stopWords: Set<String> = [
        "a", "an", "the", "of", "to", "in", "on", "at", "for", "by", "with", "and", "or", "but", "is", "are", "was",
        "were", "be", "been", "it", "its", "this", "that", "these", "those", "i", "you", "he", "she", "we", "they",
        "do", "does", "did", "how", "what", "which", "who", "why", "when", "where", "can", "could", "should", "would",
        "will", "about", "from", "as", "so", "if", "my", "your", "me", "there", "any", "some",
    ]

    /// Words (lowercased, accents off); for Chinese, Japanese and Korean, every pair of neighbouring
    /// characters, which matches words without a dictionary
    static func of(_ text: String) -> [String] {
        var out: [String] = []
        var word = ""
        var run: [Character] = []
        func flushWord() {
            guard !word.isEmpty else { return }
            let w = word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if !stopWords.contains(w) { out.append(w) }
            word = ""
        }
        func flushRun() {
            guard !run.isEmpty else { return }
            if run.count == 1 {
                out.append(String(run))
            } else {
                for i in 0..<(run.count - 1) { out.append(String(run[i...i + 1])) }
            }
            run = []
        }
        for ch in text {
            guard let scalar = ch.unicodeScalars.first else { continue }
            if isCJK(scalar) {
                flushWord()
                run.append(ch)
            } else if ch.isLetter || ch.isNumber {
                flushRun()
                word.append(ch)
            } else {
                flushWord()
                flushRun()
            }
        }
        flushWord()
        flushRun()
        return out
    }

    static func isCJK(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F,
             0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F:
            return true
        default:
            return false
        }
    }
}

/// Okapi BM25 over a set of texts
struct BM25 {
    static let k1 = 1.2
    static let b = 0.75

    private let counts: [[String: Int]]
    private let lengths: [Double]
    private let df: [String: Int]
    private let average: Double

    init(_ texts: [String]) {
        var counts: [[String: Int]] = []
        var df: [String: Int] = [:]
        var lengths: [Double] = []
        for text in texts {
            var c: [String: Int] = [:]
            let tokens = Tokens.of(text)
            for t in tokens { c[t, default: 0] += 1 }
            for t in c.keys { df[t, default: 0] += 1 }
            counts.append(c)
            lengths.append(Double(tokens.count))
        }
        self.counts = counts
        self.df = df
        self.lengths = lengths
        average = lengths.isEmpty ? 1 : max(1, lengths.reduce(0, +) / Double(lengths.count))
    }

    func scores(_ query: String) -> [Double] {
        let terms = Set(Tokens.of(query))
        let n = Double(counts.count)
        return counts.indices.map { i in
            var score = 0.0
            for t in terms {
                guard let tf = counts[i][t], let d = df[t] else { continue }
                let idf = log(1 + (n - Double(d) + 0.5) / (Double(d) + 0.5))
                let f = Double(tf)
                score += idf * f * (Self.k1 + 1) / (f + Self.k1 * (1 - Self.b + Self.b * lengths[i] / average))
            }
            return score
        }
    }
}
