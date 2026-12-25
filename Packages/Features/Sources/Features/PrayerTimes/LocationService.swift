import Core
import CoreLocation
import MapKit
import PrayerTimes

/// Place via GPS and place search. The place stays on the device; only the
/// İlçe request goes to the own prayer-time service, if one is entered.
///
/// With the İlçe bundle both also work without a network: the search finds Diyanet's places first,
/// and a GPS location gets the nearest İlçe within at most `districtMeters` distance.
@MainActor final class LocationService {
    enum LoadStatus: Equatable {
        case unknown
        case noPermission
        case ready
    }

    /// A search hit with the line below it (state and country, otherwise the time zone).
    struct PlaceResult: Hashable {
        let location: Location
        let explanation: String
    }

    let districts: (any DistrictDirectory)?
    /// How far the nearest İlçe may be from the location for its times to apply.
    static let districtMeters = 15_000.0

    init(districts: (any DistrictDirectory)? = nil) {
        self.districts = districts
    }

    var status: LoadStatus {
        switch CLLocationManager().authorizationStatus {
        case .denied, .restricted: .noPermission
        case .notDetermined: .unknown
        default: .ready
        }
    }

    /// The longest a fix may take; after that the best fix seen so far counts.
    nonisolated static let fixTimeout: Duration = .seconds(15)
    /// How long the system prompt may stay open; reading it must not use up the time for the fix.
    nonisolated static let promptTimeout: Duration = .seconds(120)
    /// From this accuracy (meters) on there is no further waiting.
    nonisolated static let goodAccuracy = 1_000.0

    /// Asks for permission if needed and returns a usable location.
    ///
    /// Never waits without limit: indoors a fix under one kilometer often does not come, so after
    /// `fixTimeout` the best one so far counts. The session belongs to the call itself,
    /// so a second call (launch and button at the same time) does not take the permission away
    /// from the first.
    func currentLocation() async -> CLLocation? {
        #if os(iOS)
            let session = CLServiceSession(authorization: .whenInUse)
            defer { withExtendedLifetime(session) {} }
        #endif
        let promptEnd = ContinuousClock.now + Self.promptTimeout
        while status == .unknown {
            guard ContinuousClock.now < promptEnd, !Task.isCancelled else { return nil }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard status == .ready else { return nil }
        let reduced = CLLocationManager().accuracyAuthorization == .reducedAccuracy
        let best = BestLocation(reduced: reduced)
        let good = await firstResult(within: Self.fixTimeout) { () async -> CLLocation? in
            do {
                for try await updated in CLLocationUpdate.liveUpdates() {
                    if updated.authorizationDenied || updated.authorizationDeniedGlobally { return nil }
                    if let k = updated.location, await best.take(k) { return k }
                }
            } catch {}
            return nil
        }
        if let good { return good }
        return await best.location
    }

    /// Place name, time zone and (via the service) Diyanet İlçe for a location.
    func location(_ place: CLLocation, server: ServerSource?) async -> Location {
        let item = await Self.placeName(place)
        return await location(item, place: place, server: server)
    }

    /// The longest the place name may take; after that the coordinates stand in.
    nonisolated static let nameTimeout: Duration = .seconds(6)

    /// Apple's reverse geocoding with a limit, tried twice: on the iPad behind a VPN the first answer
    /// often did not come, and the button kept spinning (24.11.).
    private static func placeName(_ place: CLLocation) async -> MKMapItem? {
        for _ in 0..<2 {
            let found = await firstResult(within: nameTimeout) { await reverseGeocode(place) }
            if let item = found?.item { return item }
        }
        return nil
    }

    private static func reverseGeocode(_ place: CLLocation) async -> FoundItem {
        guard let request = MKReverseGeocodingRequest(location: place) else { return FoundItem(item: nil) }
        do {
            return FoundItem(item: try await request.mapItems.first)
        } catch {
            return FoundItem(item: nil)
        }
    }

    /// Diyanet's places for the query, without network.
    func localSearch(_ text: String) -> [PlaceResult] {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        guard cleaned.count >= 2, let districts else { return [] }
        return districts.search(cleaned, limit: 12).map {
            PlaceResult(location: $0.location, explanation: $0.explanation)
        }
    }

    /// City search via Apple Maps. Empty on no hit or without network.
    func search(_ text: String, server: ServerSource?) async -> [PlaceResult] {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        guard cleaned.count >= 2, let request = MKGeocodingRequest(addressString: cleaned),
            let items = try? await request.mapItems
        else { return [] }
        // Resolve all hits at once; one after another the waiting times added up.
        let locations = await withTaskGroup(of: (Int, Location).self) { group in
            for (i, item) in items.prefix(8).enumerated() {
                // MKMapItem is not Sendable, but is only read here and runs on the MainActor.
                nonisolated(unsafe) let o = item
                group.addTask { @MainActor in (i, await self.location(o, place: o.location, server: server)) }
            }
            var all: [(Int, Location)] = []
            for await t in group { all.append(t) }
            return all.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var result: [PlaceResult] = []
        for k in locations {
            if !result.contains(where: {
                $0.location.name == k.name && abs($0.location.latitude - k.latitude) < 0.05
            }) {
                result.append(PlaceResult(location: k, explanation: k.timeZoneIdentifier))
            }
        }
        return result
    }

    /// First the Diyanet places, then Apple Maps hits that are not already listed as İlçe.
    static func merge(local: [PlaceResult], online: [PlaceResult]) -> [PlaceResult] {
        local
            + online.filter { c in
                !local.contains { y in
                    (c.location.diyanetDistrict != nil
                        && c.location.diyanetDistrict == y.location.diyanetDistrict)
                        || (TurkishText.searchForm(c.location.name) == TurkishText.searchForm(y.location.name)
                            && c.location.distance(y.location) < 10_000)
                }
            }
    }

    private func location(_ item: MKMapItem?, place: CLLocation, server: ServerSource?) async -> Location {
        let representations = item?.addressRepresentations
        // The bundle on the device first: instant and without network. The server (possibly on a
        // local network) may be unreachable on the road and must not hold up the choice.
        let district = districts?.nearest(
            latitude: place.coordinate.latitude, longitude: place.coordinate.longitude,
            atMostMeters: Self.districtMeters)
        let name =
            representations?.cityName ?? item?.name ?? district?.name
            ?? String(format: "%.2f, %.2f", place.coordinate.latitude, place.coordinate.longitude)
        var k = Location(
            name: name, latitude: place.coordinate.latitude, longitude: place.coordinate.longitude,
            timeZoneIdentifier: (item?.timeZone ?? .current).identifier)
        k.diyanetDistrict = district?.id
        if k.diyanetDistrict == nil, let server, let code = representations?.region?.identifier {
            // Diyanet lists countries under their Turkish name („ALMANYA“).
            let country = Locale(identifier: "tr").localizedString(forRegionCode: code) ?? code
            k.diyanetDistrict = await server.findDistrict(
                country: country, region: representations?.regionName ?? "", city: name)
        }
        return k
    }
}

extension Location {
    /// Distance in meters to a GPS fix.
    func distance(to fix: CLLocation) -> Double {
        fix.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }

    /// Distance in meters between two places.
    func distance(_ other: Location) -> Double {
        CLLocation(latitude: latitude, longitude: longitude).distance(
            from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

/// Carries a map item out of the race against the timeout. MKMapItem is not Sendable, but it is created on
/// the MainActor and only read there afterwards.
private struct FoundItem: @unchecked Sendable {
    let item: MKMapItem?
}

/// The best fix of one location request, shared between the request and the timeout.
///
/// The system likes to start with the last known place. After a flight or a drive that is the old
/// one, so an old fix only counts if nothing newer arrives.
actor BestLocation {
    /// Older fixes (seconds) are only a stopgap.
    static let freshSeconds = 300.0
    private let reduced: Bool
    private var fresh: CLLocation?
    private var stale: CLLocation?

    /// `reduced`: „Genauer Standort“ is off. iOS then only delivers areas of several kilometers,
    /// and waiting for a better fix is pointless.
    init(reduced: Bool) { self.reduced = reduced }

    var location: CLLocation? { fresh ?? stale }

    /// Remembers the fix; `true` when it is good enough to stop waiting.
    func take(_ k: CLLocation, now: Date = .now) -> Bool {
        guard k.horizontalAccuracy >= 0, k.horizontalAccuracy < (reduced ? 30_000 : 5_000) else {
            return false
        }
        guard now.timeIntervalSince(k.timestamp) < Self.freshSeconds else {
            if stale.map({ k.timestamp > $0.timestamp }) ?? true { stale = k }
            return false
        }
        if fresh.map({ k.horizontalAccuracy < $0.horizontalAccuracy }) ?? true { fresh = k }
        return reduced || k.horizontalAccuracy <= LocationService.goodAccuracy
    }
}

/// The result of `operation`, or `nil` once `limit` has passed.
///
/// A task group would wait for its children even after the limit, and an operation that ignores
/// cancellation (system calls behind a VPN) then holds up everything. This one returns on time.
func firstResult<T: Sendable>(
    within limit: Duration, _ operation: @escaping @Sendable () async -> T?
) async -> T? {
    let (results, sink) = AsyncStream.makeStream(of: T?.self, bufferingPolicy: .bufferingOldest(1))
    let work = Task { sink.yield(await operation()) }
    let clock = Task {
        try? await Task.sleep(for: limit)
        sink.yield(nil)
    }
    defer {
        work.cancel()
        clock.cancel()
        sink.finish()
    }
    for await first in results { return first }
    return nil
}
