import SwiftUI

/// How the main macOS window arranges primary navigation: full sidebar on wide windows,
/// or a compact layout when the window is narrowed below the minimum sidebar threshold.
enum AppLayout: Equatable {
    case sidebar, compact

    /// Narrowest window that still fits a sidebar, main content, and player bar comfortably.
    static let minimumSidebarWidth: CGFloat = 700
    /// Narrowest content container that can fit a side-by-side detail hero (artwork + action buttons).
    static let minimumWideHeroWidth: CGFloat = 520

    static func resolve(width: CGFloat) -> AppLayout {
        width.isFinite && width >= minimumSidebarWidth ? .sidebar : .compact
    }

    /// On native macOS, the player stays integrated within the window rather than presenting
    /// a mobile-style modal sheet.
    static func usesInWindowPlayer(for layout: AppLayout) -> Bool {
        true
    }

    /// Side-by-side detail hero layout (Album, Artist, Playlist) fits when the container is
    /// wide enough for artwork plus action buttons without horizontal overflow.
    static func usesWideDetailHero(forWidth width: CGFloat) -> Bool {
        guard width.isFinite && width > 0 else { return true }
        return width >= minimumWideHeroWidth
    }
}

/// What the right-hand panel of the macOS layout shows.
enum SidePanel: String {
    case queue, lyrics
}

/// Computes fixed-size grid columns on macOS so toggling sidebars or panels does not resize cards.
struct StableCardGridLayout: Equatable {
    let cardWidth: CGFloat
    let horizontalSpacing: CGFloat
    let compactMinimumWidth: CGFloat

    static let playlists = StableCardGridLayout(cardWidth: 176, horizontalSpacing: 18, compactMinimumWidth: 156)
    static let albums = StableCardGridLayout(cardWidth: 168, horizontalSpacing: 16, compactMinimumWidth: 150)
    static let artists = StableCardGridLayout(cardWidth: 152, horizontalSpacing: 16, compactMinimumWidth: 136)

    static func usesFixedCardSize(availableWidth: CGFloat, compactMinimumWidth: CGFloat) -> Bool {
        guard availableWidth.isFinite && availableWidth > 0 else { return true }
        return availableWidth >= compactMinimumWidth
    }

    static func availableContentWidth(containerWidth: CGFloat, horizontalPadding: CGFloat) -> CGFloat {
        guard containerWidth.isFinite else { return 0 }
        let padding = horizontalPadding.isFinite ? max(0, horizontalPadding) : 0
        return max(0, containerWidth - padding * 2)
    }

    func shouldAnimateColumnReflow(
        previousAvailableWidth: CGFloat,
        newAvailableWidth: CGFloat,
        usesFixedSize: Bool
    ) -> Bool {
        guard usesFixedSize,
              previousAvailableWidth.isFinite, previousAvailableWidth > 0,
              newAvailableWidth.isFinite, newAvailableWidth > 0 else {
            return false
        }
        return columnCount(forAvailableWidth: previousAvailableWidth) != columnCount(forAvailableWidth: newAvailableWidth)
            && resolvedCardWidth(forAvailableWidth: previousAvailableWidth) == resolvedCardWidth(forAvailableWidth: newAvailableWidth)
    }

    func columnCount(forAvailableWidth availableWidth: CGFloat) -> Int {
        guard availableWidth.isFinite, availableWidth > 0 else { return 1 }
        return max(1, Int(floor((availableWidth + horizontalSpacing) / (cardWidth + horizontalSpacing))))
    }

    func resolvedCardWidth(forAvailableWidth availableWidth: CGFloat) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else { return cardWidth }
        return min(cardWidth, availableWidth)
    }

    func resolvedGridWidth(forAvailableWidth availableWidth: CGFloat) -> CGFloat? {
        guard availableWidth.isFinite, availableWidth > 0 else { return nil }
        let count = columnCount(forAvailableWidth: availableWidth)
        let width = resolvedCardWidth(forAvailableWidth: availableWidth)
        let total = CGFloat(count) * width + CGFloat(max(0, count - 1)) * horizontalSpacing
        return min(availableWidth, total)
    }

    func columns(forAvailableWidth availableWidth: CGFloat, usesFixedSize: Bool) -> [GridItem] {
        guard usesFixedSize else {
            return [GridItem(.adaptive(minimum: compactMinimumWidth), spacing: horizontalSpacing)]
        }
        guard availableWidth > 0 else {
            return [GridItem(.adaptive(minimum: compactMinimumWidth, maximum: cardWidth), spacing: horizontalSpacing)]
        }
        let width = resolvedCardWidth(forAvailableWidth: availableWidth)
        return Array(
            repeating: GridItem(.flexible(minimum: 0, maximum: width), spacing: horizontalSpacing, alignment: .top),
            count: columnCount(forAvailableWidth: availableWidth)
        )
    }
}