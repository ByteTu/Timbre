import Foundation

struct Karaoke {
    struct Line {
        let start: Double
        var text = ""
        var marks: [(time: Double, index: Int)] = []

        // Grapheme position, including a fractional part for the moving edge.
        func position(_ time: Double, end: Double) -> Double {
            var left = (time: start, index: 0)
            for right in marks + [(time: end, index: text.count)] {
                if time < right.time && right.time > left.time {
                    let ratio = max(0, (time - left.time) / (right.time - left.time))
                    return Double(left.index) + Double(right.index - left.index) * ratio
                }
                left = right
            }
            return Double(text.count)
        }
    }

    var lines: [Line] = []
    var offset = 0.0

    init(_ source: String) {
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
    }

    func frame(at clock: Double, duration: Double) -> (Line, Double)? {
        let t = clock + offset
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].start <= t { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let line = lines[low - 1]
        guard !line.text.isEmpty else { return nil }
        let end = low < lines.count ? lines[low].start :
            (duration > line.start ? duration : line.start + 5)
        return (line, line.position(t, end: end))
    }
}