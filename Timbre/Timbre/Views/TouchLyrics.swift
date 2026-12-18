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
    struct Style: Codable, Equatable {
        var mode = 0, alignment = 1, theme = 0, weight = 1
        var spacing = 0.5, glow = 0.1, zoom = 0.0, transition = 0.18
        var transitionMode = 1, fps = 0, margin = 12.0, feather = 24.0
        var smart = true, dots = false, pauseTimeout = false
        var tap = false, twice = false, forward = false, back = false, hold = false
        var offsets: [String:Int] = [:]
    }
    static let names = ["苹果绿","极光绿","云音乐红","极简白","冰川蓝","梦幻紫","香槟金","青蓝渐变","封面取色","自定义"]
    static let palette = [0x30D158,0x1ED760,0xFF3B5C,0xFFFFFF,0x64D2FF,0xBF5AF2,0xFFD60A,0x42FFD1,0x30D158]
    var transport = (UserDefaults.standard.object(forKey: "touchLyrics.transport") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(transport, forKey: "touchLyrics.transport") }
    }
    var showNext = UserDefaults.standard.bool(forKey: "touchLyrics.next") {
        didSet { UserDefaults.standard.set(showNext, forKey: "touchLyrics.next") }
    }
    var cover: NSColor?
    var ink: NSColor {
        if style.theme == 8, let cover { return cover }
        return Self.color(values.sung)
    }
    func select(_ i: Int) {
        style.theme = i
        guard i < Self.palette.count else { return }
        values.sung = Self.palette[i]
        values.background = 0
        values.pending = [0x686868,0x555555,0x686868,0x606060,0x53606B,0x65566B,0x70684B,0x505050,0x606060][i]
    }
    var style = (UserDefaults.standard.data(forKey: "touchLyrics.style2")
        .flatMap { try? JSONDecoder().decode(Style.self, from: $0) }) ?? Style() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(style), forKey: "touchLyrics.style2")
        }
    }
    private init() {
        if UserDefaults.standard.data(forKey: "touchLyrics.style2") == nil {
            style.mode = values.karaoke ? 0 : 1
            style.weight = values.bold ? 2 : 1
            style.transitionMode = values.fade ? 1 : 0
            if values.sung != 0x30D158 || values.background != 0 { style.theme = 9 }
        }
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
            options.style.theme = 9
            rgb.wrappedValue = (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
        }), supportsOpacity: false)
    }

    @State private var motion = false
    @State private var sync = false
    @State private var gestures = false
    @State private var advanced = false
    private var driver: BarDriver { .shared }

    private func previewButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .frame(width: 40, height: 28)
                .foregroundStyle(.white)
                .background(Color.white.opacity(0.17), in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).accessibilityLabel(Text(label)).help(label)
            .disabled(driver.trackID == nil)
    }

    var body: some View {
        VStack(spacing: 14) {
            GroupBox {
                HStack {
                    Toggle("启用 Touch Bar", isOn: $options.values.enabled).font(.headline)
                    Spacer()
                    Toggle("播放控制", isOn: $options.transport)
                }
                StripPreview(showControls: options.transport)
                    .frame(height: 38)
                    .overlay(alignment: .leading) {
                        if options.transport {
                            HStack(spacing: 4) {
                                previewButton("backward.end.fill", "上一曲") { driver.skip(false) }
                                previewButton(driver.playing ? "pause.fill" : "play.fill", driver.playing ? "暂停" : "播放") { driver.toggle() }
                                previewButton("forward.end.fill", "下一曲") { driver.skip(true) }
                            }.padding(.horizontal, 5).frame(height: 38).background(Color.black)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack {
                    Text("循环示例 · " + driver.status).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("重新加载并显示") { driver.reload() }
                }
            }
            GroupBox {
                VStack(spacing: 12) {
                    Picker("显示模式", selection: $options.style.mode) {
                        Text("逐字染色").tag(0)
                        Text("整句").tag(1)
                        Text("聚焦").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("歌词主题", selection: Binding(get: { options.style.theme }, set: { options.select($0) })) {
                        ForEach(BarOptions.names.indices, id: \.self) { i in
                            Text(BarOptions.names[i]).tag(i)
                        }
                    }
                    HStack {
                        picker("已唱", $options.values.sung)
                        Spacer()
                        picker("未唱", $options.values.pending)
                        Spacer()
                        picker("背景", $options.values.background)
                    }
                    if options.style.theme == 8 {
                        Text("根据当前封面自动取色，无封面时使用苹果绿。").font(.caption)
                    }
                }.padding(6)
            }
            typography
            extra
            HStack {
                Spacer()
                Button("恢复默认设置") {
                    let offsets = options.style.offsets
                    options.transport = true
                    options.showNext = false
                    options.values = .init()
                    options.style = .init()
                    options.style.offsets = offsets
                    options.select(0)
                }
            }
        }.toggleStyle(.switch)
    }

    private var typography: some View {
        GroupBox("字体与排版") {
            VStack(spacing: 10) {
                HStack {
                    Picker("字体", selection: $options.values.font) {
                        Text("系统默认（中文使用苹方）").tag("")
                        ForEach(NSFontManager.shared.availableFontFamilies.sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("字重", selection: $options.style.weight) {
                        Text("常规").tag(0)
                        Text("中等").tag(1)
                        Text("粗体").tag(2)
                    }.frame(maxWidth: 150)
                }
                Slider(value: $options.values.size, in: 12...25, step: 1) { Text("字号 \(Int(options.values.size))") }
                Slider(value: $options.style.spacing, in: 0...4, step: 0.5) {
                    Text("字距 \(options.style.spacing, specifier: "%.1f")")
                }
                Toggle("空位显示下一句（右侧空间足够时）", isOn: $options.showNext)
                Picker("短句对齐", selection: $options.style.alignment) {
                    Text("左对齐").tag(0)
                    Text("居中").tag(1)
                    Text("右对齐").tag(2)
                }.pickerStyle(.segmented)
            }.padding(6)
        }
    }

    private var extra: some View {
        GroupBox {
            VStack(spacing: 12) {
                DisclosureGroup("动画效果", isExpanded: $motion) {
                    VStack {
                        Picker("换句", selection: $options.style.transitionMode) {
                            Text("无动画").tag(0)
                            Text("淡入淡出").tag(1)
                            Text("垂直滑动").tag(2)
                            Text("柔光呼吸").tag(3)
                        }
                        Slider(value: $options.style.transition, in: 0.08...0.5) {
                            Text("时长 \(Int(options.style.transition * 1000)) ms")
                        }
                        Slider(value: $options.style.glow, in: 0...1) { Text("发光强度") }
                        Slider(value: $options.style.zoom, in: 0...0.15) { Text("聚焦放大") }
                        Toggle("长句跟随滚动", isOn: $options.values.scroll)
                        Slider(value: $options.style.feather, in: 0...48) { Text("边缘渐隐") }
                    }
                }
                Divider()
                DisclosureGroup("歌词同步", isExpanded: $sync) {
                    VStack {
                        Toggle("普通 LRC 智能估算（关闭后均匀染色）", isOn: $options.style.smart)
                        Stepper("全局提前 \(Int(options.values.offset)) ms", value: $options.values.offset, in: -10000...10000, step: 50)
                        if let key = driver.trackID {
                            Stepper("本曲额外提前 \(options.style.offsets[key] ?? 0) ms",
                                    value: Binding(get: { options.style.offsets[key] ?? 0 },
                                                   set: { options.style.offsets[key] = $0 }),
                                    in: -10000...10000, step: 50)
                            Button("清除本曲校正") { options.style.offsets[key] = nil }
                        } else { Text("选择歌曲后可单独校正本曲。") }
                    }
                }
                Divider()
                DisclosureGroup("全局显示与高级设置", isExpanded: $advanced) {
                    VStack {
                        Toggle("切换应用后继续显示（实验性）", isOn: $options.values.global)
                        Toggle("请求全宽显示（系统可能保留控制栏）", isOn: $options.values.full)
                        Text(driver.geometry).font(.caption).foregroundStyle(.secondary)
                        Toggle("暂停时保留歌词", isOn: $options.values.keepPaused)
                        Toggle("暂停 30 秒后恢复系统栏", isOn: $options.style.pauseTimeout)
                        if options.transport {
                            Text("前奏和无歌词时保留播放控制。").font(.caption)
                        } else {
                            Toggle("没有歌词时恢复系统栏", isOn: $options.values.restore)
                        }
                        Toggle("前奏与间奏显示动态圆点", isOn: $options.style.dots)
                        Slider(value: $options.style.margin, in: 0...40) { Text("安全边距 \(Int(options.style.margin)) pt") }
                        Picker("刷新率", selection: $options.style.fps) {
                            Text("自动").tag(0)
                            Text("30 FPS").tag(30)
                            Text("60 FPS").tag(60)
                        }
                    }
                }
                Divider()
                DisclosureGroup("触摸手势（实验性）", isExpanded: $gestures) {
                    VStack {
                        Toggle("单击播放或暂停", isOn: $options.style.tap)
                        Toggle("双击切换主题", isOn: $options.style.twice)
                        Toggle("左滑下一首", isOn: $options.style.forward)
                        Toggle("右滑上一首", isOn: $options.style.back)
                        Toggle("长按暂时收起，换歌后恢复", isOn: $options.style.hold)
                    }
                }
            }.padding(8)
        }
    }
}
