import Foundation
import Testing

@testable import Features

/// The circles on Bugün must stand under the right weekday.
@Suite struct WeekDaysTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        c.firstWeekday = firstWeekday
        return c
    }

    /// Friday, 25.12.2026.
    private let friday = Date(timeIntervalSince1970: 1_798_200_000)

    @Test func daysOfTheCalendarWeek() {
        // Saturday … Friday: activity on Saturday (last week), Wednesday and today.
        let w = WeekDays(
            [true, false, false, false, true, false, true], now: friday, calendar: calendar(firstWeekday: 2),
            locale: Locale(identifier: "tr"))
        #expect(w.days.map(\.letter) == ["P", "S", "Ç", "P", "C", "C", "P"])
        #expect(w.days.map(\.done) == [false, false, true, false, true, false, false])
        #expect(w.days.firstIndex(where: \.isToday) == 4)
    }

    @Test func weekCanBeginOnSunday() {
        let w = WeekDays(
            Array(repeating: true, count: 7), now: friday, calendar: calendar(firstWeekday: 1),
            locale: Locale(identifier: "en"))
        #expect(w.days.map(\.letter).joined() == "SMTWTFS")
        #expect(w.days.map(\.done) == [true, true, true, true, true, true, false])
        #expect(WeekDays([], now: friday, calendar: calendar(firstWeekday: 2)).days.allSatisfy { !$0.done })
    }
}
