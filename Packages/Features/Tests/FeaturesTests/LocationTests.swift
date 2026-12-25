import Core
import CoreLocation
import Foundation
import Testing

@testable import Features

@Suite struct LocationTests {
    private func fix(
        _ latitude: Double, _ longitude: Double, accuracy: Double = 50, age: Double = 0
    )
        -> CLLocation
    {
        CLLocation(
            coordinate: .init(latitude: latitude, longitude: longitude), altitude: 0,
            horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: Date(timeIntervalSinceNow: -age))
    }

    @Test func anotherAreaIsAdopted() {
        let home = Location.sample
        #expect(PrayerTimeModel.step(from: nil, declined: nil, to: fix(50.1, 11)) == .adopt)
        #expect(
            PrayerTimeModel.step(from: home, declined: nil, to: fix(home.latitude + 0.01, home.longitude))
                == .keep)
        #expect(PrayerTimeModel.step(from: home, declined: nil, to: fix(49.45, 11.08)) == .adopt)
    }

    /// „Geri al“ holds as long as the user stays in that area, not for a third place.
    @Test func declinedPlaceStaysAway() {
        let nuremberg = Location(
            name: "Nürnberg", latitude: 49.45, longitude: 11.08, timeZoneIdentifier: "Europe/Berlin")
        let home = Location.sample
        #expect(PrayerTimeModel.step(from: home, declined: nuremberg, to: fix(49.46, 11.09)) == .keep)
        #expect(PrayerTimeModel.step(from: home, declined: nuremberg, to: fix(48.14, 11.58)) == .adopt)
    }

    @Test func missingNameIsLookedUpAgain() {
        let nameless = Location(
            name: "50.15, 11.06", latitude: 50.155, longitude: 11.06, timeZoneIdentifier: "Europe/Berlin")
        #expect(PrayerTimeModel.step(from: nameless, declined: nil, to: fix(50.16, 11.07)) == .name)
    }

    @Test func oldFixIsOnlyAStopgap() async {
        let best = BestLocation(reduced: false)
        #expect(await !best.take(fix(50, 11, accuracy: 10, age: 3_600)))
        #expect(await best.location?.coordinate.latitude == 50)
        #expect(await !best.take(fix(49, 11, accuracy: 3_000)))
        #expect(await best.location?.coordinate.latitude == 49)
        #expect(await best.take(fix(48, 11, accuracy: 100)))
        #expect(await best.location?.coordinate.latitude == 48)
    }

    /// „Genauer Standort“ off: iOS only delivers areas of several kilometers.
    @Test func reducedAccuracyIsEnough() async {
        #expect(await !BestLocation(reduced: false).take(fix(50, 11, accuracy: 12_000)))
        #expect(await BestLocation(reduced: true).take(fix(50, 11, accuracy: 12_000)))
    }

    /// The limit also holds against work that ignores cancellation.
    @Test func limitDoesNotWaitForTheWork() async {
        let clock = ContinuousClock()
        let began = clock.now
        let late: Int? = await firstResult(within: .milliseconds(100)) {
            await withCheckedContinuation { c in
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume(returning: 1) }
            }
        }
        #expect(late == nil)
        #expect(clock.now - began < .seconds(2))
        #expect(await firstResult(within: .seconds(5)) { 7 } == 7)
    }
}
