import AppKit
import CoreImage
import ObjectiveC
import Observation

// Limit the undocumented API to this adapter. Never present without a dismissal path.
@MainActor
private enum ModalBar {
    static let show = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    static let hide = NSSelectorFromString("dismissSystemModalTouchBar:")
    static func present(_ bar: NSTouchBar, full: Bool) -> Bool {
        guard let method = class_getClassMethod(NSTouchBar.self, show),
              class_getClassMethod(NSTouchBar.self, hide) != nil else { return false }
        typealias Present = @convention(c) (AnyClass, Selector, NSTouchBar, Int, NSString?) -> Void
        let call = unsafeBitCast(method_getImplementation(method), to: Present.self)
        call(NSTouchBar.self, show, bar, full ? 1 : 0, nil)
        return true
    }
    static func dismiss(_ bar: NSTouchBar) {
        guard let method = class_getClassMethod(NSTouchBar.self, hide) else { return }
        typealias Dismiss = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        unsafeBitCast(method_getImplementation(method), to: Dismiss.self)(NSTouchBar.self, hide, bar)
    }
}

@MainActor @Observable
final class BarDriver: NSObject {
    static let shared = BarDriver()
    private(set) var status = "等待播放"
    private weak var player: PlayerController?
    private var timer: Timer?
    private var file: URL?
    private var song = Karaoke("")
    private var loading: Task<Void, Never>?
    private var presented: Bool?
    private var started = false
    private let panel = PlaybackStrip(hardware: true)
    private var strip: LyricStrip { panel.lyrics }
    @ObservationIgnored private var displayed: (Karaoke.Line, Double)?
    @ObservationIgnored private var displayTime = 0.0
    @ObservationIgnored private var displayDots = false
    private var testStart: TimeInterval?
    private var sourceStatus = "正在读取歌词"
    var testing: Bool { testStart != nil }

    func toggleTest() {
        testStart = testing ? nil : ProcessInfo.processInfo.systemUptime
        suspended = false
        lastConfig = nil
        updateBar()
    }

    func mirror(to preview: LyricStrip) {
        preview.displayFrame(displayed, time: displayTime, dots: displayDots)
    }

    private func render(_ frame: (Karaoke.Line, Double)?, at time: Double, dots: Bool) {
        displayed = frame
        displayTime = time
        displayDots = dots
        strip.displayFrame(frame, time: time, dots: dots)
    }
    private let bar = NSTouchBar()

    private(set) var trackID: String?
    private var pausedAt: Date?
    private var suspended = false
    private var smart = true
    private var artwork: String?
    private var lastConfig: BarOptions.Values?
    private var lastStyle: BarOptions.Style?
    private(set) var geometry = "播放时显示 Touch Bar 实际布局"
    private var lastNext = false
    private var lastClock = -1.0

    private(set) var playing = false

    @objc func toggle() {
        player?.togglePlayPause()
        syncButtons()
    }
    private func syncButtons() {
        let state = player?.isPlaying == true
        if playing != state { lastConfig = nil; playing = state }
        panel.sync(controls: BarOptions.shared.transport, playing: state, enabled: player?.currentTrack != nil)
    }

    func skip(_ forward: Bool) {
        if forward { player?.next() } else { player?.previousTrack() }
        syncButtons()
    }
    func suspend() {
        suspended = true
        dismiss()
        status = "已收起，换歌或重新加载后恢复"
    }

    private func coverColor(_ image: NSImage?) -> NSColor? {
        guard let data = image?.tiffRepresentation, let input = CIImage(data: data),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: input, "inputExtent": CIVector(cgRect: input.extent)
              ]), let output = filter.outputImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &pixels, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let base = NSColor(srgbRed: CGFloat(pixels[0])/255, green: CGFloat(pixels[1])/255,
                           blue: CGFloat(pixels[2])/255, alpha: 1)
        return NSColor(calibratedHue: base.hueComponent, saturation: min(0.85, base.saturationComponent * 1.6),
                       brightness: max(0.92, base.brightnessComponent), alpha: 1)
    }

    @objc private func wake() {
        if !suspended { reload() }
    }

    func start(_ controller: PlayerController) {
        player = controller
        guard timer == nil else { return }
        let id = NSTouchBarItem.Identifier("Timbre.localLyrics")
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = panel
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
        bar.templateItems = [item]
        bar.defaultItemIdentifiers = [id]
        item.visibilityPriority = .high
        NotificationCenter.default.addObserver(self, selector: #selector(stop),
            name: NSApplication.willTerminateNotification, object: nil)
        schedule(0.25)
    }

    private func schedule(_ interval: Double) {
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let next = Timer(timeInterval: interval, target: self, selector: #selector(updateBar),
                         userInfo: nil, repeats: true)
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    @objc private func stop() {
        timer?.invalidate()
        timer = nil
        reload()
    }

    private func dismiss() {
        if presented != nil { ModalBar.dismiss(bar) }
        if presented != nil {
            presented = nil
            geometry = "播放时显示 Touch Bar 实际布局"
        }
    }

    func reload() { clearLyrics(keepTransport: false) }

    private func clearLyrics(keepTransport: Bool) {
        loading?.cancel()
        loading = nil
        file = nil
        song = Karaoke("")
        suspended = false
        lastConfig = nil
        render(nil, at: 0, dots: false)
        strip.needsDisplay = true
        if !keepTransport { dismiss() }
    }

    private func load(_ url: URL) {
        file = url
        sourceStatus = "正在读取同名 LRC"
        status = sourceStatus
        loading = Task {
            let data = await Task.detached(priority: .utility) {
                try? Data(contentsOf: url)
            }.value
            guard !Task.isCancelled else { return }
            if let data, let text = LRCParser.decode(data) {
                song = Karaoke(text, smart: smart, duration: player?.duration ?? 0)
                sourceStatus = song.lines.isEmpty ? "LRC 缺少有效时间戳" : "已读取定时歌词"
            } else {
                sourceStatus = data == nil ? "未找到或无法读取同名 LRC" : "无法解码 LRC"
            }
            lastConfig = nil
            loading = nil
        }
    }

    @objc private func updateBar() {
        let options = BarOptions.shared
        let v = options.values, s = options.style
        guard let player else { return }
        syncButtons()
        let transport = options.transport
        if trackID != player.currentTrack?.id {
            clearLyrics(keepTransport: transport && player.currentTrack != nil)
            testStart = nil
            trackID = player.currentTrack?.id
            started = false
            pausedAt = nil
        }
        guard v.enabled, let track = player.currentTrack, let audio = player.library.url(for: track) else {
            if file != nil || presented != nil { reload() }
            schedule(0.25)
            let message = v.enabled ? "等待播放" : "已关闭"
            if status != message { status = message }
            return
        }
        if suspended || (!v.global && !NSApp.isActive) {
            dismiss()
            schedule(0.25)
            return
        }
        if player.isPlaying {
            if !started { started = true }
            if pausedAt != nil { pausedAt = nil }
        } else if pausedAt == nil { pausedAt = Date() }
        let expired = s.pauseTimeout && (pausedAt?.timeIntervalSinceNow ?? 0) <= -30
        guard testing || player.isPlaying || (!expired && (transport || (started && v.keepPaused))) else {
            dismiss()
            schedule(0.25)
            if status != "等待播放" { status = "等待播放" }
            return
        }
        if s.theme == 8 && artwork != track.artworkKey {
            artwork = track.artworkKey
            options.cover = coverColor(artwork.flatMap { player.library.artwork.image(forKey: $0) })
        }
        let url = audio.deletingPathExtension().appendingPathExtension("lrc")
        if file != url || smart != s.smart {
            clearLyrics(keepTransport: transport)
            smart = s.smart
            load(url)
        }
        guard loading == nil || transport || testing else { return }
        let sample = testStart.map { ProcessInfo.processInfo.systemUptime - $0 }
        if let sample, sample >= 8 {
            testStart = nil
            lastConfig = nil
        }
        let clock = player.lyricClock + (v.offset + Double(s.offsets[track.id] ?? 0)) / 1000
        guard clock.isFinite else { return }
        let timed = !song.lines.isEmpty
        let auto = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        let rate = s.fps == 0 ? auto : s.fps
        if !player.isPlaying { schedule(0.25) }
        if presented != nil {
            let area = strip.viewport
            let measured = panel.window != nil && area.width > 0 ? "整栏 \(Int(panel.bounds.width)) pt · 歌词区 \(Int(area.width)) pt" : "等待系统分配显示区域"
            if geometry != measured { geometry = measured }
        }
        if !testing && lastNext == options.showNext && !player.isPlaying && lastClock == clock && lastConfig == v && lastStyle == s && presented != nil { return }
        let showLine = player.isPlaying || v.keepPaused
        let frame = testing ? StripPreview.demo.frame(at: sample ?? 0, duration: 13) :
            (showLine ? song.frame(at: clock, duration: player.duration) : nil)
        let dots = showLine && s.dots && timed && frame == nil
        if !transport && frame == nil && v.restore && !dots {
            dismiss()
            schedule(timed && player.isPlaying ? 0.1 : 0.25)
            let message = timed ? "等待下一句" : sourceStatus
            if status != message { status = message }
            return
        }
        if presented != v.full {
            dismiss()
            guard ModalBar.present(bar, full: v.full) else {
                status = "系统不支持全局 Touch Bar 接口"
                return
            }
            presented = v.full
            status = "已请求显示 · 若被系统收起，请点重新加载"
        }
        let message: String
        if testing { message = "测试歌词 · 8 秒后恢复" }
        else if !timed { message = sourceStatus }
        else if frame == nil { message = showLine ? "已读取歌词 · 等待下一句" : "已暂停 · 歌词已隐藏" }
        else if panel.window != nil && strip.bounds.width < 60 { message = "歌词区域宽度不足" }
        else { message = playing ? "当前歌曲 · 播放中" : "当前歌曲 · 已暂停" }
        if status != message { status = message }
        schedule(testing ? 1.0 / 30 : player.isPlaying && timed ? (frame == nil && !dots ? 0.1 : 1.0 / Double(rate)) : 0.25)
        lastNext = options.showNext
        lastClock = clock
        lastConfig = v
        lastStyle = s
        render(frame, at: testing ? (sample ?? 0) : clock + song.offset, dots: dots)
    }
}
