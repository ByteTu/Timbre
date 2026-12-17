import SwiftUI

private struct PlayerScrubberFillColorKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var playerScrubberFillColor: Color? {
        get { self[PlayerScrubberFillColorKey.self] }
        set { self[PlayerScrubberFillColorKey.self] = newValue }
    }
}

/// The seek bar with elapsed and remaining time, without accent tint or thumb handle.
struct PlaybackScrubber: View {
    enum Style {
        /// Times on a line under the bar (full player).
        case stacked
        /// Times on either side of the bar (player bar).
        case inline
    }

    var style: Style = .stacked
    @Environment(PlayerController.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerScrubberFillColor) private var fullPlayerFillColor
    /// Bar position while the user is dragging.
    @State private var scrubTime: Double = 0
    @State private var isScrubbing = false

    private var activeFillColor: Color {
        fullPlayerFillColor ?? Color.primary.opacity(0.97)
    }

    var body: some View {
        let duration = max(player.duration, 1)
        let shown = isScrubbing ? scrubTime : min(player.currentTime, duration)
        let progress = min(max(shown / duration, 0), 1)

        let trackHeight: CGFloat = (style == .inline) ? 6 : 7
        let hitHeight: CGFloat = 22

        let bar = GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let fillWidth = width * progress

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.18))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(activeFillColor)
                    .frame(width: fillWidth, height: trackHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clampedX = min(max(value.location.x, 0), width)
                        let targetTime = (clampedX / width) * duration
                        if !isScrubbing {
                            isScrubbing = true
                        }
                        scrubTime = targetTime
                    }
                    .onEnded { value in
                        let clampedX = min(max(value.location.x, 0), width)
                        let targetTime = (clampedX / width) * duration
                        scrubTime = targetTime
                        player.seek(to: targetTime)
                        isScrubbing = false
                    }
            )
        }
        .frame(height: hitHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("Playback position"))
        .accessibilityValue(formatTime(shown))

        let elapsed = Text(formatTime(shown))
            .fontWeight(isScrubbing ? .semibold : .regular)
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
        let remaining = Text("-" + formatTime(max(player.duration - shown, 0)))
            .fontWeight(isScrubbing ? .semibold : .regular)
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())

        Group {
            switch style {
            case .stacked:
                VStack(spacing: 2) {
                    bar
                    HStack {
                        elapsed
                        Spacer()
                        remaining
                    }
                }
            case .inline:
                HStack(spacing: 8) {
                    elapsed
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 40, alignment: .trailing)
                    bar
                    remaining
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 44, alignment: .leading)
                }
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}