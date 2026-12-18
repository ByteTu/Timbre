import Foundation

struct Karaoke {
    struct Line {
        let start: Double
        var text = ""
        var marks: [(time: Double, index: Int)] = []

        var end = 0.0
        var estimated = false
        var following = ""

        mutating func estimate() {
            guard marks.isEmpty, !text.isEmpty else { return }
            estimated = true
            let chars = Array(text)
            var weights = [Double]()
            for (i, ch) in chars.enumerated() {
                if ch.isWhitespace { weights.append(0) }
                else if "，,、；;".contains(ch) { weights.append(0.55) }
                else if "。！？.!?".contains(ch) { weights.append(0.8) }
                else if ch.isPunctuation { weights.append(0) }
                else if ch.isASCII && ch.isLetter {
                    let begins = i == 0 || !chars[i-1].isASCII || !chars[i-1].isLetter
                    weights.append(begins ? 0.65 : 0.24)
                } else { weights.append(1) }
            }
            let total = weights.reduce(0,+)
            guard total > 0 else { return }
            let finish = min(end, start + max(4, total * 0.65 + 1))
            var sum = 0.0
            for (i, weight) in weights.enumerated() {
                sum += weight
                marks.append((start + (finish - start) * sum / total, i + 1))
            }
        }

        // Grapheme position, including a fractional part for the moving edge.
        func position(_ time: Double, end: Double) -> Double {
            var left = (time: start, index: 0)
            for right in marks {
                if time < right.time && right.time > left.time {
                    let ratio = max(0, (time - left.time) / (right.time - left.time))
                    return Double(left.index) + Double(right.index - left.index) * ratio
                }
                left = right
            }
            if end > left.time && time < end {
                let ratio = max(0, (time - left.time) / (end - left.time))
                return Double(left.index) + Double(text.count - left.index) * ratio
            }
            return Double(text.count)
        }
    }

    var lines: [Line] = []
    var offset = 0.0

    init(_ source: String, smart: Bool = false, duration: Double = 0) {
        if let tag = source.lowercased().firstMatch(of: #/\[offset:\s*([+-]?[0-9]+)\]/#),
           let ms = Int(tag.1) { offset = Double(ms) / 1000 }
        var anchors: [String: Double] = [:]
        for row in LRCParser.parse(source).lines {
            guard let start = row.time else { continue }
            var line = Line(start: start)
            let anchor = anchors[row.text] ?? start
            anchors[row.text] = anchor
            var cursor = row.text.startIndex
            for match in row.text.matches(of: #/<([0-9]{1,3}):([0-9]{1,2})(?:[.:]([0-9]{1,3}))?>/#) {
                line.text += String(row.text[cursor..<match.range.lowerBound])
                cursor = match.range.upperBound
                let seconds = Double(match.1)! * 60 + Double(match.2)!
                let fraction = Double("0." + String(match.3 ?? "0")) ?? 0
                let stamp = seconds + fraction + (start - anchor)
                if stamp >= (line.marks.last?.time ?? start) {
                    line.marks.append((stamp, line.text.count))
                }
            }
            line.text += String(row.text[cursor...])
            lines.append(line)
        }
        for i in lines.indices {
            let start = lines[i].start
            lines[i].end = i + 1 < lines.count ? lines[i+1].start : (duration > start ? duration : start + 5)
            if i + 1 < lines.count { lines[i].following = lines[i+1].text }
            if smart { lines[i].estimate() }
        }
    }

    func frame(at clock: Double, duration: Double) -> (Line, Double)? {
        let t = clock + offset
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].start <= t { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        var line = lines[low - 1]
        guard !line.text.isEmpty else { return nil }
        if low == lines.count && !line.estimated && duration > line.start { line.end = duration }
        if t >= line.end { return nil }
        if !line.estimated, let last = line.marks.last, last.index == line.text.count && last.time > line.start {
            line.end = min(line.end, last.time)
            if t >= line.end { return nil }
        }
        return (line, line.position(t, end: line.end))
    }
}

enum StripLayout {
    // Use the actual allocation after macOS reserves the Control Strip.
    static func buttonArea(width: Double, enabled: Bool) -> Double {
        guard enabled else { return 0 }
        return min(148, max(0, width * 0.48))
    }

    static func inset(width: Double, requested: Double) -> Double {
        min(max(0, requested), max(0, width * 0.12))
    }

    // Shrink only near-fitting lines. Longer lines retain the chosen font and scroll.
    static func fit(width: Double, text: Double) -> Double {
        guard text > width, width > 0, width >= text * 0.91 else { return 1 }
        return width / text
    }

    static func nextX(width: Double, currentEnd: Double, next: Double) -> Double? {
        guard next > 0, currentEnd + 32 + next <= width else { return nil }
        return width - next
    }

    static func origin(width: Double, text: Double, edge: Double, alignment: Int, scroll: Bool) -> Double {
        let spare = width - text
        if spare >= 0 { return spare * Double(alignment) / 2 }
        guard scroll else { return 0 }
        // Smooth the transition from stationary to following the sung syllable.
        let distance = edge - width * 0.55
        let ease = min(24, width * 0.05)
        guard distance > 0, ease > 0 else { return 0 }
        let shift = distance < ease ? distance * distance / (2 * ease) : distance - ease / 2
        // Ease into the trailing stop without moving beyond the end of the line.
        let remaining = -spare - distance
        if distance >= -spare { return spare }
        if remaining < ease && -spare >= 2 * ease {
            let t = remaining / ease
            return spare + ease * (3.5 * t * t - 2 * t * t * t)
        }
        return max(spare, -shift)
    }
}
