import ContentPacks
import Core
import DesignSystem
import PrayerTimes
import SwiftUI
import UserData

/// The lower part of „Bugün“: the swipe stack with the verse first, then one card for week and daily points.
///
/// `day` is the calendar day of the device - the same one by which reading, dhikr and the answer to
/// the question are counted; otherwise after a trip the question would stand on a different day than
/// its point.
struct TodayCards: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(UserStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    let day: Day
    @State private var page: Int? = 0

    static let cardCount = 3

    var body: some View {
        let _ = store.version
        let n = store.dailyPoints()
        VStack(alignment: .leading, spacing: 16) {
            path
            WeekCard(
                page: Binding(get: { page ?? 0 }, set: { page = $0 }), points: n,
                reading: store.weeklyReading())
        }
    }

    /// The last reading position of the active reading state, otherwise of the default khatm.
    private var lastPosition: ContentKey? {
        (store.lastPosition(khatm: settings.activeKhatm) ?? store.lastPosition()).flatMap {
            ContentKey(text: $0)
        }
    }

    private var continueTarget: ContentKey { lastPosition ?? .verse(surah: 1, verse: 1) }

    // MARK: Swipe stack

    private var path: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(0..<Self.cardCount, id: \.self) { i in
                        Group {
                            switch i {
                            case 0: VerseOfTheDayCard(day: day)
                            case 1: QuestionOfTheDayCard(day: day)
                            default: ContinueCard(lastPosition: lastPosition)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.colors.surface, in: .rect(cornerRadius: 22))
                        .containerRelativeFrame(.horizontal) { w, _ in max(200, w - 56) }
                        .accessibilityElement(children: .contain)
                        .id(i)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollClipDisabled()
            .padding(.horizontal, -16)
            HStack(spacing: 8) {
                Text(app: "bugun.kaydir").typography(.footnote).foregroundStyle(theme.colors.text2)
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    ForEach(0..<Self.cardCount, id: \.self) { i in
                        Circle()
                            .fill(i == (page ?? 0) ? theme.colors.accent : theme.colors.text2.opacity(0.35))
                            .frame(width: 7, height: 7)
                    }
                }
                Text(verbatim: "\((page ?? 0) + 1) / \(Self.cardCount)").typography(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(theme.colors.text2)
            }
            .accessibilityHidden(true)
        }
    }
}

/// Week and daily points in one card: the figures of this week, its days with
/// their letters, below that what is still open today. Before, three blocks without explanation stood
/// above the verse.
struct WeekCard: View {
    @Environment(UserStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    @Binding var page: Int
    let points: DailyPoints
    let reading: WeeklyReading

    private var lastPosition: ContentKey? {
        (store.lastPosition(khatm: settings.activeKhatm) ?? store.lastPosition()).flatMap {
            ContentKey(text: $0)
        }
    }

    private var continueTarget: ContentKey { lastPosition ?? .verse(surah: 1, verse: 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: Goal.readingGoals) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text(app: "bugun.okuma.baslik").typography(.footnote).textCase(.uppercase)
                            .foregroundStyle(theme.colors.label)
                        Spacer(minLength: 4)
                        streak(points)
                        Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                            .foregroundStyle(theme.colors.text2).accessibilityHidden(true)
                    }
                    if reading.verse == 0 && reading.minutes == 0 {
                        Text(app: "bugun.okuma.bos").typography(.body).foregroundStyle(theme.colors.text)
                            .multilineTextAlignment(.leading)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 12) { boxes }
                            VStack(alignment: .leading, spacing: 8) { boxes }
                        }
                    }
                    days
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Divider().overlay(theme.colors.line)
            VStack(alignment: .leading, spacing: 0) {
                Text(app: "bugun.bugun").typography(.footnote).foregroundStyle(theme.colors.text2)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { dotButtons(points) }
                    VStack(alignment: .leading, spacing: 0) { dotButtons(points) }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.colors.surface, in: .rect(cornerRadius: 22))
    }

    @ViewBuilder
    private var boxes: some View {
        box(reading.verse, "bugun.okuma.ayet")
        box(reading.minutes, "bugun.okuma.dakika")
        box(reading.day, "bugun.okuma.gun")
    }

    private func box(_ number: Int, _ label: String.LocalizationValue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: number.formatted(.number.locale(AppLanguage.locale))).typography(.title1)
                .foregroundStyle(theme.colors.text).monospacedDigit()
            Text(verbatim: localized(label)).typography(.footnote).foregroundStyle(theme.colors.text2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The calendar week the figures above count, so that letters and numbers mean the same days.
    private var days: some View {
        let week = WeekDays(points.week)
        return HStack(spacing: 0) {
            ForEach(week.days) { d in
                VStack(spacing: 4) {
                    Text(verbatim: d.letter).typography(.footnote).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(d.isToday ? theme.colors.accent : theme.colors.text2)
                        .fontWeight(d.isToday ? .bold : .regular)
                    Circle()
                        .fill(d.done ? theme.colors.sage : .clear)
                        .strokeBorder(
                            d.isToday
                                ? theme.colors.accent : theme.colors.text2.opacity(d.done ? 0 : 0.35),
                            lineWidth: d.isToday ? 2 : 1.5
                        )
                        .frame(width: 20, height: 20)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localized("bugun.hafta.sesli \(week.days.filter(\.done).count)"))
    }

    @ViewBuilder
    private func dotButtons(_ n: DailyPoints) -> some View {
        NavigationLink(value: Goal.verse(continueTarget)) {
            point("bugun.nokta.ayet", n.verse)
        }
        .buttonStyle(.plain)
        NavigationLink(value: Goal.dhikr) {
            point("bugun.nokta.zikir", n.dhikr)
        }
        .buttonStyle(.plain)
        // If the daily question is answered, „Soru“ opens the quiz section instead of just swiping to the card.
        if n.question {
            NavigationLink(value: Goal.quiz) {
                point("bugun.nokta.soru", n.question)
            }
            .buttonStyle(.plain)
        } else {
            Button {
                withAnimation { page = 1 }
            } label: {
                point("bugun.nokta.soru", n.question)
            }
            .buttonStyle(.plain)
        }
    }

    private func point(_ key: String.LocalizationValue, _ done: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? theme.colors.sage : theme.colors.text2)
                .accessibilityHidden(true)
            Text(verbatim: localized(key)).typography(.secondary).foregroundStyle(theme.colors.text)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(localized(done ? "bugun.nokta.tamam" : "bugun.nokta.acik"))
    }

    @ViewBuilder
    private func streak(_ n: DailyPoints) -> some View {
        HStack(spacing: 4) {
            Image(systemName: n.streak > 0 ? "flame.fill" : "flame")
                .foregroundStyle(n.streak > 0 ? theme.colors.accent : theme.colors.text2)
                .accessibilityHidden(true)
            if n.streak > 0 {
                Text(app: "bugun.seri \(n.streak)").typography(.emphasized).foregroundStyle(
                    theme.colors.accent)
            } else {
                Text(app: "bugun.seri.basla").typography(.secondary).foregroundStyle(theme.colors.text2)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            n.streak > 0 ? localized("bugun.seri.sesli \(n.streak)") : localized("bugun.seri.basla"))
    }
}

/// The days of the current calendar week from the last seven days (``DailyPoints/week``, today last).
struct WeekDays {
    struct Day: Identifiable {
        let id: Int
        let letter: String
        let done: Bool
        let isToday: Bool
    }
    let days: [Day]

    init(
        _ lastSeven: [Bool], now: Date = .now, calendar: Calendar = .current,
        locale: Locale = AppLanguage.locale
    ) {
        var named = calendar
        named.locale = locale
        let letters = named.veryShortStandaloneWeekdaySymbols
        let today = (calendar.component(.weekday, from: now) - calendar.firstWeekday + 7) % 7
        days = (0..<7).map { i in
            // Today is the last of the seven values, the day before it the one before.
            let index = lastSeven.count - 1 - (today - i)
            return Day(
                id: i, letter: letters[(calendar.firstWeekday - 1 + i) % 7],
                done: i <= today && lastSeven.indices.contains(index) && lastSeven[index], isToday: i == today
            )
        }
    }
}

/// The verse of the day as first card of the stack: Arabic, translation, share.
struct VerseOfTheDayCard: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    let day: Day

    var body: some View {
        if let contentProvider,
            let v = VerseOfTheDay(
                day, contentProvider, pack: activeTranslations(contentProvider, settings).first)
        {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text(verbatim: v.heading)
                        .typography(.footnote).textCase(.uppercase).foregroundStyle(theme.colors.label)
                    Spacer(minLength: 4)
                    ShareButton(
                        .verse(
                            arabic: v.arabic, translation: v.translation, source: v.source,
                            surah: v.surah, verse: v.verse, parent: v.heading)
                    )
                    .frame(minWidth: 44, minHeight: 44)
                }
                NavigationLink(value: Goal.verse(v.key)) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: v.arabic)
                            .typography(.arabic(size: min(settings.arabicSize, 28)))
                            .foregroundStyle(theme.colors.text)
                            .multilineTextAlignment(.trailing)
                            // Never cut off, not even in the largest type.
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(verbatim: v.translation).typography(.emphasized).foregroundStyle(
                            theme.colors.text
                        )
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: v.pack).typography(.footnote).foregroundStyle(theme.colors.text2)
                            .multilineTextAlignment(.leading)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(localized("bugun.ayet.ac"))
            }
        }
    }
}

/// Continue reading: the last reading position of the active reading state, otherwise the beginning.
struct ContinueCard: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    let lastPosition: ContentKey?
    var showsTitle = true

    var body: some View {
        let goal = lastPosition ?? .verse(surah: 1, verse: 1)
        VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                Text(app: "kuran.kaldigin_yer").typography(.footnote).textCase(.uppercase)
                    .foregroundStyle(theme.colors.label)
            }
            if lastPosition != nil, let contentProvider, case .verse(let s, let n) = goal,
                let surah = contentProvider.surah(s)
            {
                Text(app: "kuran.kaldigin.ayet \(surah.name(language: translationLanguage())) \(n)")
                    .typography(.title2)
                    .foregroundStyle(theme.colors.text)
                if let p = activeTranslations(contentProvider, settings).first,
                    let m = contentProvider.translation(goal, pack: p.id)
                {
                    SharedTranslationNote(shared: m.shared)
                    Text(verbatim: m.text).typography(.body).foregroundStyle(theme.colors.text2).lineLimit(4)
                }
            } else {
                Text(app: "kuran.basla").typography(.title2).foregroundStyle(theme.colors.text)
                Text(app: "kuran.basla.alt").typography(.body).foregroundStyle(theme.colors.text2)
            }
            Spacer(minLength: 0)
            NavigationLink(value: Goal.verse(goal)) {
                Label(localized("bugun.devam.dugme"), systemImage: "book")
            }
            .buttonStyle(PrimaryButton())
        }
    }
}
