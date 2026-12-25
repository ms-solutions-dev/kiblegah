import Core
import DesignSystem
import SwiftUI
import UserData

struct DiscoverScreen: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(AppSettings.self) private var settings
    @Environment(UserStore.self) private var store
    @Environment(Router.self) private var direction
    @Environment(\.plugins) private var plugins

    /// The tabs of this edition: what is there does not appear here again.
    private var tabs: [AppTab] { plugins.tabs(settings.tabs) }

    var body: some View {
        let _ = store.version
        List {
            Section {
                searchAndAsk
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                DiscoverTodayCards()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                Text(app: "kesfet.bugun")
            }
            Section {
                CategoryTileGrid(tiles: tiles) { direction.open($0, tabs: settings.tabs) }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if let library = plugins.libraryEntry() {
                    NavigationLink(value: library.goal) {
                        label(
                            Text(verbatim: localized(key: library.titleKey)),
                            bottom: localized(key: library.subKey), icon: library.icon, ton: .sage)
                    }
                } else {
                    row(
                        .freeBooks, "kitaplik.baslik", bottom: localized("kesfet.kitaplik.alt"),
                        icon: "books.vertical", ton: .sage)
                }
                row(
                    .calendar, "takvim.baslik", bottom: localized("kesfet.takvim.alt"), icon: "calendar",
                    ton: .rose)
                if Backlog.prayerGuide {
                    row(
                        .guide, "rehber.baslik", bottom: localized("kesfet.rehber.alt"), icon: "figure.stand",
                        ton: .olive)
                }
                row(
                    .collections, "koleksiyon.ekran", bottom: localized("ipad.entdecken.sammlungen"),
                    icon: "folder", ton: .neutral)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: Goal.settings) { Image(systemName: "gearshape") }
                    .accessibilityLabel(localized("ayarlar.baslik"))
            }
        }
        .pageBackground()
        .navigationTitle(Text(app: "sekme.kesfet"))
    }

    /// What is opened often, as tiles; areas that already are tabs do not appear again.
    private var tiles: [CategoryTile] {
        let order: [AppTab] = [.duas, .dhikr, .divineNames, .hadith, .quiz]
        let rest = AppTab.selectable.filter { !order.contains($0) && plugins.provides($0) }
        let areas = (order + rest).filter { !tabs.contains($0) }.map {
            CategoryTile(
                id: $0.rawValue, title: localized(key: $0.titleName), icon: $0.icon,
                tone: $0.discoverTone, goal: $0.goal)
        }
        return areas
            + plugins.discoverTiles().map {
                CategoryTile(
                    id: $0.id, title: localized(key: $0.titleKey), icon: $0.icon, tone: .purple, goal: $0.goal
                )
            }
    }

    /// Search as a field, „Sor“ as a short button next to it; from `.xxLarge` stacked, otherwise
    /// the placeholder is cut off even before the AX sizes. „Sor“ opens
    /// the conversation history so that begun conversations stay visible; without
    /// a conversation, directly the new question, one tap to the question.
    /// Buttons instead of `NavigationLink`, because the list would otherwise put an arrow behind every capsule.
    private var searchAndAsk: some View {
        let arrangement =
            size >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return arrangement {
            Button {
                direction.open(.search, tabs: settings.tabs)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    Text(app: "kesfet.ara").lineLimit(1)
                    Spacer(minLength: 0)
                }
                .typography(.body)
                .foregroundStyle(theme.colors.text2)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(theme.colors.surface, in: .capsule)
                .overlay(Capsule().strokeBorder(theme.colors.line))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localized("arama.baslik"))
            // „Sor“.
            SlotView(.discoverAsk)
        }
    }

    private func row(
        _ h: Goal, _ title: LocalizedStringKey, bottom: String, icon: String, ton: CategoryTone
    )
        -> some View
    {
        NavigationLink(value: h) { label(Text(app: title), bottom: bottom, icon: icon, ton: ton) }
    }

    private func label(
        _ title: Text, bottom: String, icon: String, ton: CategoryTone
    ) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                title.typography(.emphasized)
                Text(verbatim: bottom).typography(.footnote).foregroundStyle(theme.colors.text2)
            }
        } icon: {
            IconTile(icon, tone: ton)
        }
    }
}

extension AppTab {
    /// The jump target that opens this area outside the tab bar.
    var goal: Goal {
        switch self {
        case .dhikr: .dhikr
        case .divineNames: .divineName
        case .hadith: .hadith
        case .talks: .talks
        case .quiz: .quiz
        case .duas, .quran, .qibla: .section(self)
        default: .allPrayerTimes
        }
    }

    /// The tone of an area, the same everywhere (Keşfet, carousel).
    var discoverTone: CategoryTone {
        switch self {
        case .duas: .clay
        case .quran: .sage
        case .qibla: .olive
        case .dhikr: .turquoise
        case .divineNames: .saffron
        case .hadith: .sea
        case .talks: .purple
        case .quiz: .olive
        case .prayerTimes, .discover: .neutral
        }
    }
}
