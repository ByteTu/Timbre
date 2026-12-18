import Foundation

let plain = Karaoke("[00:01]星光闪烁\n[00:05]\n[00:08]尾声")
precondition(plain.frame(at: 0, duration: 10) == nil)
precondition(plain.frame(at: 3, duration: 10)?.1 == 2)
precondition(plain.frame(at: 6, duration: 10) == nil)
precondition(plain.frame(at: 9, duration: 10)?.1 == 1)
let enhanced = Karaoke("[offset:+100]\n[00:01][00:11]<00:01>天<00:02>空<00:05>")
precondition(enhanced.frame(at: 1.9, duration: 18)?.0.text == "天空")
precondition(abs(enhanced.frame(at: 3.4, duration: 18)!.1 - 1.5) < 0.001)
precondition(enhanced.frame(at: 11.9, duration: 18)?.1 == 1)
precondition(Karaoke("untimed").lines.isEmpty)
print("LRC timing checks passed")
for width in [480.0, 685, 1004, 1085, 1370] {
    let center = StripLayout.origin(width: width, text: 180, edge: 70, alignment: 1, scroll: true)
    precondition(center + 90 == width / 2)
    var previous = 0.0
    for x in stride(from: 0.0, through: 1800, by: 1) {
        let origin = StripLayout.origin(width: width, text: 1800, edge: x, alignment: 1, scroll: true)
        precondition(origin <= previous && origin >= width - 1800)
        if x <= width * 0.55 { precondition(origin == 0) }
        previous = origin
    }
    precondition(previous == width - 1800)
}
let smart = Karaoke("[00:00]Hi 星，夜！\n[00:25]再见", smart: true, duration: 29)
precondition(smart.frame(at: 15, duration: 29)?.0.text == "Hi 星，夜！")
precondition(smart.frame(at: 26, duration: 29)?.1 == 0.5)
precondition(enhanced.frame(at: 6, duration: 18) == nil)
print("Layout and interlude checks passed")

precondition(StripLayout.nextX(width: 640, currentEnd: 280, next: 200) == 440)
precondition(StripLayout.nextX(width: 500, currentEnd: 280, next: 200) == nil)
for width in [340.0, 685, 1004, 1085] {
    precondition(StripLayout.origin(width: width, text: 240, edge: 75, alignment: 0, scroll: true) == 0)
    precondition(StripLayout.origin(width: width, text: 240, edge: 75, alignment: 2, scroll: true) == width - 240)
}
let breaks = Karaoke("[00:01]星\n[00:10]\n[00:30]月", smart: true, duration: 36)
precondition(breaks.frame(at: 9, duration: 36)?.0.following == "")
precondition(breaks.frame(at: 12, duration: 36) == nil)
precondition(breaks.frame(at: 36, duration: 36) == nil)

for total in [340.0, 480, 685, 1004, 1085] {
    let area = total - 141 - 8 - 24
    precondition(StripLayout.fit(width: area, text: area + 6) < 1)
    precondition(StripLayout.fit(width: area, text: 2 * area) == 1)
    for length in [area + 1, area * 1.2, area * 4] {
        var last = 0.0
        for step in 0...1000 {
            let edge = length * Double(step) / 1000
            let x = StripLayout.origin(width: area, text: length, edge: edge, alignment: 1, scroll: true)
            precondition(x <= last + 0.001 && x >= area - length)
            precondition(edge + x >= -0.001 && edge + x <= area + 0.001)
            last = x
        }
        precondition(abs(last - (area - length)) < 0.001)
    }
}
print("Transport width and lyric follow checks passed")

for width in [180.0, 240, 320, 480, 685, 1004, 1085] {
    for enabled in [true, false] {
        let buttons = StripLayout.buttonArea(width: width, enabled: enabled)
        let remaining = width - buttons
        let lyrics = remaining - 2 * StripLayout.inset(width: remaining, requested: 40)
        precondition(lyrics >= width * 0.39)
        precondition(enabled ? buttons > 0 && buttons <= 148 : buttons == 0)
        let x = StripLayout.origin(width: lyrics, text: 980, edge: 620, alignment: 1, scroll: true)
        precondition(x + 620 >= 0 && x + 620 <= lyrics)
    }
}
print("Shared item layout tests passed")
