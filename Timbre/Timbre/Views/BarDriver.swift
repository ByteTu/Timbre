import AppKit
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
    private let strip = LyricStrip(frame: .zero)
    private let bar = NSTouchBar()

    func start(_ controller: PlayerController) {
        player = controller
        guard timer == nil else { return }
        let id = NSTouchBarItem.Identifier("Timbre.localLyrics")
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = strip
        bar.templateItems = [item]
        bar.defaultItemIdentifiers = [id]
        bar.principalItemIdentifier = id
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
        presented = nil
    }

    func reload() {
        loading?.cancel()
        loading = nil
        file = nil
        song = Karaoke("")
        strip.phrase = ""
        strip.needsDisplay = true
        dismiss()
    }

    private func load(_ url: URL) {
        file = url
        status = "正在读取同名 LRC"
        loading = Task {
            let data = await Task.detached(priority: .utility) {
                try? Data(contentsOf: url)
            }.value
            guard !Task.isCancelled else { return }
            if let data, let text = LRCParser.decode(data) { song = Karaoke(text) }
            loading = nil
        }
    }

    @objc private func updateBar() {
        let v = BarOptions.shared.values
        guard let player, v.enabled, v.global || NSApp.isActive,
              let track = player.currentTrack, let audio = player.library.url(for: track) else {
            if file != nil { reload() }
            started = false
            schedule(0.25)
            status = v.enabled ? "等待播放或返回前台" : "已关闭"
            return
        }
        if player.isPlaying { started = true }
        guard player.isPlaying || (started && v.keepPaused) else {
            dismiss()
            schedule(0.25)
            status = "等待播放"
            return
        }
        let url = audio.deletingPathExtension().appendingPathExtension("lrc")
        if file != url {
            reload()
            load(url)
        }
        guard loading == nil else { return }
        let t = player.lyricClock + v.offset / 1000
        guard t.isFinite else { return }
        let frame = song.frame(at: t, duration: player.duration)
        schedule(player.isPlaying && !song.lines.isEmpty ? 1.0 / 30 : 0.25)
        if frame == nil && v.restore {
            dismiss()
            status = song.lines.isEmpty ? "未找到同名定时 LRC" : "等待下一句"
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
        strip.phrase = frame?.0.text ?? ""
        strip.position = frame?.1 ?? 0
        strip.opacity = 1
        if v.fade, let line = frame?.0 {
            let now = t + song.offset
            let next = song.lines.first { $0.start > now }?.start ?? player.duration
            strip.opacity = max(0, min(1, (now - line.start) / 0.10, (next - now) / 0.10))
        }
        strip.needsDisplay = true
    }
}