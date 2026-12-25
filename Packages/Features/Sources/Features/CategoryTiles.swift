import Core
import DesignSystem
import SwiftUI

/// One area or category as a colored tile (Keşfet, Dualar and Hadis on the iPad).
struct CategoryTile: Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    let icon: String
    let tone: CategoryTone
    let goal: Goal
}

/// The tiles in a grid. Buttons and not links: inside a list row links would trigger all at once.
struct CategoryTileGrid: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    let tiles: [CategoryTile]
    var columns = 2
    /// Icon above the title, for the wide iPad page.
    var tall = false
    let open: (Goal) -> Void

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : columns),
            spacing: 10
        ) {
            ForEach(tiles) { t in
                Button {
                    open(t.goal)
                } label: {
                    label(t)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func label(_ t: CategoryTile) -> some View {
        let color = theme.colors.category(t.tone)
        let layout =
            tall
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Image(systemName: t.icon).font(.system(size: tall ? 22 : 18, weight: .semibold))
                .frame(minWidth: tall ? 0 : 24, alignment: tall ? .leading : .center).accessibilityHidden(
                    true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: t.title).typography(.emphasized).multilineTextAlignment(.leading)
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let s = t.subtitle { Text(verbatim: s).typography(.footnote) }
            }
            if !tall { Spacer(minLength: 0) }
        }
        .foregroundStyle(color.icon)
        .padding(.horizontal, 14).padding(.vertical, tall ? 16 : 12)
        .frame(maxWidth: .infinity, minHeight: tall ? 104 : 56, alignment: .leading)
        .background(color.background, in: .rect(cornerRadius: 18))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Opens a category. A value instead of a bare closure, like `VerseHadithNotice`.
struct CategoryOpening {
    let open: (Goal) -> Void
}

extension EnvironmentValues {
    /// Set while an area fills the whole iPad page because nothing is chosen yet: categories are then large
    /// tiles, and this opens one.
    @Entry var padOpenCategory: CategoryOpening? = nil
}
