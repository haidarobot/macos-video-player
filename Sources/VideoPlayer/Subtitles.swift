import Foundation

struct SubCue {
    let start: Double
    let end: Double
    let text: String
}

enum SubtitleParser {
    static func load(_ url: URL) -> [SubCue] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let raw = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return parse(raw)
    }

    static func parse(_ raw: String) -> [SubCue] {
        let text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var cues: [SubCue] = []
        for block in text.components(separatedBy: "\n\n") {
            let lines = block.components(separatedBy: "\n")
            guard let ti = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[ti].components(separatedBy: "-->")
            guard parts.count == 2,
                  let s = time(parts[0]),
                  let e = time(parts[1]) else { continue }
            let body = lines[(ti + 1)...].joined(separator: "\n")
            let clean = body
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\{\\\\[^}]*\\}", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { cues.append(SubCue(start: s, end: e, text: clean)) }
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func time(_ s: String) -> Double? {
        // "00:01:02,500" or "01:02.500" (ignore cue settings after a space)
        let t = s.trimmingCharacters(in: .whitespaces)
            .components(separatedBy: " ").first ?? ""
        let norm = t.replacingOccurrences(of: ",", with: ".")
        let comps = norm.split(separator: ":").map(String.init)
        guard !comps.isEmpty, comps.count <= 3 else { return nil }
        var total = 0.0
        for c in comps {
            guard let v = Double(c) else { return nil }
            total = total * 60 + v
        }
        return total
    }

    static func cue(at t: Double, in cues: [SubCue]) -> SubCue? {
        guard !cues.isEmpty else { return nil }
        var lo = 0, hi = cues.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        // cues can overlap slightly; look back a few
        var i = found
        var steps = 0
        while i >= 0 && steps < 4 {
            if t <= cues[i].end { return cues[i] }
            i -= 1; steps += 1
        }
        return nil
    }
}
