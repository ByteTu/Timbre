import AppKit
import SwiftUI
import ObjectiveC

@MainActor @Observable
final class BarOptions {
    static let shared = BarOptions()
    struct Values: Codable, Equatable {
        var enabled = true, global = true, full = true, karaoke = true
        var scroll = true, fade = true, keepPaused = true, restore = true
        var size = 22.0, offset = 0.0
        var font = "", bold = false
        var sung = 0x30D158, pending = 0x808080, background = 0
    }
    var values = (UserDefaults.standard.data(forKey: "touchLyrics.v1")
        .flatMap { try? JSONDecoder().decode(Values.self, from: $0) }) ?? Values() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(values), forKey: "touchLyrics.v1")
        }
    }
    static func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255,
                green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

struct TouchLyricsSettings: View {
    @Bindable private var options = BarOptions.shared
    private func picker(_ title: String, _ rgb: Binding<Int>) -> some View {
        ColorPicker(title, selection: Binding(get: {
            Color(nsColor: BarOptions.color(rgb.wrappedValue))
        }, set: { value in
            guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
            func byte(_ v: CGFloat) -> Int { Int((v * 255).rounded()) }
            rgb.wrappedValue = (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
        }), supportsOpacity: false)
    }

    var body: some View {
        GroupBox("Touch Bar · 本地歌词") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("启用歌词", isOn: $options.values.enabled)
                Toggle("切换应用后继续显示（实验性）", isOn: $options.values.global)
                Toggle("占满 Touch Bar，隐藏控制栏", isOn: $options.values.full)
                Text(BarDriver.shared.status).font(.caption).foregroundStyle(.secondary)
                Divider()
                Toggle("卡拉 OK 逐字高亮", isOn: $options.values.karaoke)
                HStack {
                    picker("已唱", $options.values.sung)
                    picker("未唱", $options.values.pending)
                    picker("背景", $options.values.background)
                }
                HStack {
                    Picker("字体", selection: $options.values.font) {
                        Text("系统默认").tag("")
                        ForEach(NSFontManager.shared.availableFontFamilies.sorted(), id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    Toggle("粗体", isOn: $options.values.bold)
                }
                Slider(value: $options.values.size, in: 12...25, step: 1) {
                    Text("字号 \(Int(options.values.size))")
                }
                Stepper("歌词提前 \(Int(options.values.offset)) ms", value: $options.values.offset,
                        in: -10000...10000, step: 50)
                Toggle("长句横向滚动", isOn: $options.values.scroll)
                Toggle("换句淡入淡出", isOn: $options.values.fade)
                Toggle("暂停时保留歌词", isOn: $options.values.keepPaused)
                Toggle("没有歌词时恢复系统栏", isOn: $options.values.restore)
                HStack {
                    Button("重新加载并显示") { BarDriver.shared.reload() }
                    Button("恢复默认设置") { options.values = .init() }
                }
            }.padding(10).toggleStyle(.switch)
        }
    }
}

@MainActor
final class LyricStrip: NSView {
    var phrase = ""
    var position = 0.0
    var opacity = 1.0
    override var intrinsicContentSize: NSSize { NSSize(width: 2000, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let v = BarOptions.shared.values
        BarOptions.color(v.background).setFill()
        bounds.fill()
        guard !phrase.isEmpty else { return }
        let font = NSFontManager.shared.font(withFamily: v.font, traits: v.bold ? .boldFontMask : [],
                                             weight: v.bold ? 9 : 6, size: v.size)
            ?? NSFont.systemFont(ofSize: v.size, weight: v.bold ? .bold : .medium)
        var attrs: [NSAttributedString.Key: Any] = [.font: font]
        let size = (phrase as NSString).size(withAttributes: attrs)
        let i = min(phrase.count, Int(position))
        func width(_ count: Int) -> CGFloat {
            (String(phrase.prefix(count)) as NSString).size(withAttributes: attrs).width
        }
        let a = width(i)
        let edge = a + (width(i + 1) - a) * (position - Double(i))
        var x = bounds.midX - size.width / 2
        if size.width > bounds.width {
            x = v.scroll ? max(bounds.width - size.width, min(0, bounds.midX - edge)) : 0
        }
        let point = NSPoint(x: x, y: bounds.midY - size.height / 2)
        func paint(_ rgb: Int) {
            attrs[.foregroundColor] = BarOptions.color(rgb).withAlphaComponent(opacity)
            (phrase as NSString).draw(at: point, withAttributes: attrs)
        }
        paint(v.karaoke ? v.pending : v.sung)
        if v.karaoke {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: x, y: 0, width: edge, height: bounds.height)).addClip()
            paint(v.sung)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}