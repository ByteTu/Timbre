import SwiftUI

struct CompactMiniWindowView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(QueueStore.self) private var queues
    @Environment(\.themeManager) private var themeManager
    @Environment(\.languageManager) private var languageManager
    @Environment(\.toastManager) private var toastManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isWindowHovered = false
    @State private var isCloseHovered = false

    private var clampedDuration: Double {
        max(player.duration, 0)
    }

    private var clampedCurrentTime: Double {
        min(max(player.currentTime, 0), clampedDuration > 0 ? clampedDuration : max(player.currentTime, 0))
    }

    private var progressFraction: Double {
        let total = max(clampedDuration, 0.01)
        return min(max(clampedCurrentTime / total, 0), 1)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let totalSeconds = Int(seconds.rounded(.down))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    var body: some View {
        let track = player.currentTrack
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkView(
                    artworkKey: track?.artworkKey,
                    size: 56,
                    cornerRadius: 10
                )
                .shadow(color: .black.opacity(0.16), radius: 6, y: 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.title ?? L10n.tr("Not Playing"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(track.map { L10n.displayArtist($0.artist) } ?? L10n.tr("Pick a song from your library"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Button {
                        player.previous()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.subheadline)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderless)
                    .disabled(track == nil)
                    .accessibilityLabel(L10n.tr("Previous"))
                    .help(L10n.tr("Previous"))

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 30, height: 28)
                    }
                    .buttonStyle(.borderless)
                    .disabled(track == nil)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(TimbreMotion.symbolToggle(reduceMotion: reduceMotion), value: player.isPlaying)
                    .accessibilityLabel(L10n.tr("Play or Pause"))
                    .help(L10n.tr("Play or Pause"))

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.subheadline)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderless)
                    .disabled(track == nil)
                    .accessibilityLabel(L10n.tr("Next"))
                    .help(L10n.tr("Next"))
                }
            }

            HStack(spacing: 8) {
                Text(formatTime(clampedCurrentTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.16))
                        Capsule()
                            .fill(Color.primary.opacity(0.68))
                            .frame(width: proxy.size.width * progressFraction)
                            .animation(reduceMotion ? nil : .linear(duration: 0.2), value: progressFraction)
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)

                Text(formatTime(clampedDuration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .padding(.top, 22)
        .padding(.bottom, 12)
        .padding(.horizontal, 14)
        .frame(minWidth: 360, idealWidth: 392, maxWidth: 460, minHeight: 118, idealHeight: 126, maxHeight: 142)
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.primary.opacity(isCloseHovered ? 0.95 : 0.72))
                    .frame(width: 20, height: 20)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isCloseHovered ? 0.22 : 0.12))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { isCloseHovered = $0 }
            .padding(.top, 10)
            .padding(.trailing, 10)
            .opacity(isWindowHovered ? 1 : 0)
            .allowsHitTesting(isWindowHovered)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: isWindowHovered)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: isCloseHovered)
            .accessibilityLabel(L10n.tr("Close"))
            .help(L10n.tr("Close"))
        }
        .onHover { isWindowHovered = $0 }
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            if #available(macOS 26.0, *) {
                shape
                    .fill(.clear)
                    .glassEffect(
                        .regular.tint(.black.opacity(0.16)),
                        in: shape
                    )
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
        .environment(\.locale, languageManager.effectiveLocale)
        .applyTheme(themeManager)
    }
}
