import Core
import CoreLocation
import Foundation
import Observation
import PrayerTimes
import UserData

/// Holds the table for the UI package: load stock, reload, track place.
@MainActor @Observable public final class PrayerTimeModel {
    public private(set) var table: PrayerTimeTable?
    public private(set) var isLoading = false
    /// The background switch is on, but iOS does not allow „Immer“ (hint in Ayarlar).
    private(set) var backgroundPermissionMissing = false
    /// Kandil and Eid of the current year (Diyanet preferred).
    public private(set) var religiousDays: [ReligiousDay] = []

    private var store: PrayerTimesStore?
    /// Server and calculation method with which `store` is built.
    private var storeSetting: String?
    /// Diyanet's place list without network (bundle `district`); `nil` if the bundle is missing.
    let districts: (any DistrictDirectory)?
    let locationService: LocationService
    /// Reschedules after every load.
    public let notification = NotificationManager()
    /// From this distance a location counts as a location change.
    nonisolated static let locationChangeMeters = 15_000.0
    /// Coarser fixes do not move the place on their own.
    nonisolated static let followAccuracyMeters = 5_000.0

    public init(districts: (any DistrictDirectory)? = nil) {
        self.districts = districts
        locationService = LocationService(districts: districts)
    }

    /// For previews and tests: a fixed table.
    init(table: PrayerTimeTable) {
        districts = nil
        locationService = LocationService()
        self.table = table
    }

    var noLocationPermission: Bool { locationService.status == .noPermission }

    /// No own prayer-time service in this build: times are calculated on the device.
    func server(_ settings: AppSettings) -> ServerSource? { nil }

    /// „Konumuma göre“ calculates with the location: then neither Diyanet coordinate nor server table.
    private func prepareStore(_ settings: AppSettings) -> PrayerTimesStore {
        let setting = settings.prayerTimeMethod.rawValue
        if let store, storeSetting == setting { return store }
        let diyanet = settings.prayerTimeMethod == .diyanet
        let yeni = PrayerTimesStore(
            folder: PrayerTimesStore.defaultFolder(appGroup: AppSettings.appGroup),
            source: HybridSource(
                server: diyanet ? server(settings) : nil,
                device: OnDeviceSource(districts: diyanet ? districts : nil)))
        store = yeni
        storeSetting = setting
        return yeni
    }

    /// After a change of calculation method, fetch the table again.
    func changeCalculation(_ settings: AppSettings) async {
        guard let k = settings.location else { return }
        await refresh(k, settings: settings, force: true)
    }

    /// At launch and when returning to the app; `background`: woken by iOS without a screen.
    ///
    /// The location starts at once and next to the refresh. It used to wait for it, and on the road
    /// the unreachable home server held it up until the phone was locked again.
    public func start(_ settings: AppSettings, background: Bool = false) async {
        let d = prepareStore(settings)
        if table == nil {
            table = await d.stored()
            // The stock is enough for the widget; it does not have to wait for the refresh.
            if let table { WidgetWriter.save(table, settings: settings) }
        }
        let locating = Task { await followLocation(settings, background: background) }
        if let k = settings.location { await refresh(k, settings: settings) }
        await locating.value
    }

    /// The running `refresh` pass; the next one waits for it, so that launch, foreground and
    /// location change do not reschedule notifications and alarms at the same time.
    private var refreshTask: Task<Void, Never>?
    private var religiousDaysTask: Task<Void, Never>?
    private var notificationTask: Task<Void, Never>?

    func refresh(_ location: Location, settings: AppSettings, force: Bool = false) async {
        let previous = refreshTask
        // A new place or method makes the running pass pointless; do not wait for its server.
        if force { previous?.cancel() }
        let loadTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await refreshSequentially(location, settings: settings, force: force)
        }
        refreshTask = loadTask
        await loadTask.value
        // In the background iOS suspends the app as soon as the caller is done.
        await notificationTask?.value
    }

    private func refreshSequentially(_ location: Location, settings: AppSettings, force: Bool) async {
        isLoading = true
        defer { isLoading = false }
        // First or another place: show calculated times at once, the server's table replaces them later.
        if table?.location != location {
            let device = OnDeviceSource(districts: settings.prayerTimeMethod == .diyanet ? districts : nil)
            let yesterday = Day(.now, timeZoneIdentifier: location.timeZone).added(-1)
            if let quick = try? await device.table(
                location: location, start: yesterday, dayCount: PrayerTimesStore.targetDay)
            {
                table = quick
                WidgetWriter.save(quick, settings: settings)
            }
        }
        let updated = await prepareStore(settings).update(
            location: location, force: force, keepsDiyanet: settings.prayerTimeMethod == .diyanet)
        guard !Task.isCancelled else { return }
        table = updated
        // Widget and notifications first: religious days may wait on the network (home server behind a
        // VPN), and the widget stayed empty until they were done (iPad, 24.11.).
        if let table { WidgetWriter.save(table, settings: settings) }
        religiousDaysTask?.cancel()
        religiousDaysTask = Task { await loadReligiousDays(settings) }
        scheduleNotifications(settings)
    }

    /// Outside the refresh pass: right after a restart of the device the system's notification service
    /// answers late, and the times of a new place had to wait for it. Still one after the other.
    private func scheduleNotifications(_ settings: AppSettings) {
        let previous = notificationTask
        previous?.cancel()
        notificationTask = Task {
            if let previous {
                _ = await firstResult(within: .seconds(10)) { () async -> Bool? in
                    await previous.value
                    return true
                }
            }
            guard !Task.isCancelled else { return }
            await notification.schedule(table: table, settings: settings)
        }
    }

    /// After a change in Ayarlar: every screen goes through here, so that two switches in a row cannot
    /// leave notifications or alarms behind that were just turned off.
    public func settingsChanged(_ settings: AppSettings) async {
        if let table { WidgetWriter.save(table, settings: settings) }
        scheduleNotifications(settings)
        await notificationTask?.value
    }

    private func loadReligiousDays(_ settings: AppSettings) async {
        guard let table else { return }
        let today = Day(.now, timeZoneIdentifier: table.location.timeZone)
        let adjustment = HijriDate.adjustment(table)
        // Late in December the next Kandil can already lie in January.
        let next =
            today.month == 12 ? ReligiousDay.calculate(year: today.year + 1, adjustment: adjustment) : []
        let calculated = ReligiousDay.calculate(year: today.year, adjustment: adjustment)
        if religiousDays.isEmpty { religiousDays = calculated + next }
        let fetched = try? await server(settings)?.religiousDays(year: today.year)
        guard !Task.isCancelled else { return }
        religiousDays = (fetched.flatMap { $0.isEmpty ? nil : $0 } ?? calculated) + next
    }

    // MARK: Location

    /// What a new fix means for the saved place.
    enum LocationStep: Equatable {
        /// Same area: nothing to do, and no place name to look up.
        case keep
        /// Same area, but the place name is still missing („50.15, 11.08“).
        case name
        case adopt
    }

    /// `declined`: a place the user took back; it stays away until the user has left it.
    nonisolated static func step(
        from saved: Location?, declined: Location?, to fix: CLLocation
    )
        -> LocationStep
    {
        guard let saved else { return .adopt }
        if saved.distance(to: fix) <= locationChangeMeters {
            return isCoordinateName(saved.name) ? .name : .keep
        }
        if let declined, declined.distance(to: fix) <= locationChangeMeters { return .keep }
        return .adopt
    }

    /// The running automatic check and when it began.
    private var automaticCheck: (task: Task<Void, Never>, began: ContinuousClock.Instant)?

    /// The automatic check: at launch, on return and in the background.
    private func followLocation(_ settings: AppSettings, background: Bool) async {
        // No system prompt before onboarding: there a custom screen explains first.
        guard settings.onboardingDone, settings.automaticLocation, locationService.status != .noPermission
        else { return }
        if background {
            // Without a screen iOS delivers no live fix; the last known one is enough here.
            #if os(iOS)
                guard settings.backgroundLocation, monitor?.isAllowed == true,
                    let place = CLLocationManager().location
                else { return }
                await follow(place, settings: settings)
            #endif
            return
        }
        // Launch and foreground report shortly after each other: one check is enough. One that iOS
        // suspended together with the app has expired and gets replaced.
        if let running = automaticCheck, running.began.duration(to: .now) < LocationService.fixTimeout {
            return await running.task.value
        }
        automaticCheck?.task.cancel()
        // Its own task: the caller's ends as soon as Control Center or a prompt covers the app.
        let task = Task {
            guard let place = await locationService.currentLocation(), !Task.isCancelled else { return }
            await follow(place, settings: settings)
        }
        automaticCheck = (task, .now)
        await task.value
    }

    /// Takes over a fix nobody asked for, if it lies in another area.
    func follow(_ place: CLLocation, settings: AppSettings) async {
        // A cell-tower fix can be off by more than the threshold: then the place jumped to the next town.
        guard settings.onboardingDone, settings.automaticLocation,
            (0...Self.followAccuracyMeters).contains(place.horizontalAccuracy),
            abs(place.timestamp.timeIntervalSinceNow) < 1_800
        else { return }
        let saved = settings.location
        if let d = settings.declinedLocation, d.distance(to: place) > Self.locationChangeMeters {
            settings.declinedLocation = nil
        }
        let step = Self.step(from: saved, declined: settings.declinedLocation, to: place)
        guard step != .keep else { return }
        let found = await locationService.location(place, server: server(settings))
        // Meanwhile the user may have chosen a city by hand.
        guard settings.automaticLocation, settings.location == saved else { return }
        if step == .name, Self.isCoordinateName(found.name) { return }
        settings.location = found
        if step == .adopt { settings.previousLocation = saved }
        await refresh(found, settings: settings, force: true)
    }

    /// „Konumumu kullan“: the location applies at once, however close it is to the saved place.
    /// - Returns: `false` when no location could be obtained.
    @discardableResult
    func useCurrentLocation(_ settings: AppSettings) async -> Bool {
        guard let place = await locationService.currentLocation() else { return false }
        let found = await locationService.location(place, server: server(settings))
        // The table loads behind the closing sheet.
        Task { await selectLocation(found, settings: settings, automatic: true) }
        return true
    }

    func selectLocation(_ k: Location, settings: AppSettings, automatic: Bool) async {
        settings.location = k
        settings.automaticLocation = automatic
        settings.previousLocation = nil
        settings.declinedLocation = nil
        #if os(iOS)
            updateMonitor(settings)
        #endif
        await refresh(k, settings: settings, force: true)
    }

    /// „Geri al“ on the notice: back to the old place, and the new one stays away until it is left.
    func undoLocationChange(_ settings: AppSettings) async {
        guard let old = settings.previousLocation else { return }
        settings.declinedLocation = settings.location
        settings.previousLocation = nil
        settings.location = old
        await refresh(old, settings: settings, force: true)
    }

    #if os(iOS)
        private var monitor: LocationMonitor?

        /// Once at launch, also when iOS starts the app in the background: only then does the fix
        /// it was woken for arrive.
        public func connectMonitor(_ settings: AppSettings) {
            monitor = LocationMonitor(
                receive: { [weak self] in await self?.follow($0, settings: settings) },
                permissionChanged: { [weak self] in self?.updateMonitor(settings) })
            // Never stop here: before the first unlock after a restart the settings read as „off“.
            if settings.backgroundLocation { updateMonitor(settings) }
        }

        /// The switch in Ayarlar; turning it on asks for „Immer“.
        func setBackgroundLocation(_ on: Bool, settings: AppSettings) {
            settings.backgroundLocation = on
            if on, monitor?.isAllowed == false { monitor?.requestPermission() }
            updateMonitor(settings)
        }

        private func updateMonitor(_ settings: AppSettings) {
            let on = settings.backgroundLocation && settings.automaticLocation
            monitor?.run(on)
            backgroundPermissionMissing = on && monitor?.isAllowed == false
        }
    #endif

    /// The stand-in name of `LocationService` when no place name came: „50.15, 11.08“.
    nonisolated static func isCoordinateName(_ name: String) -> Bool {
        name.wholeMatch(of: /-?\d{1,3}\.\d{2}, -?\d{1,3}\.\d{2}/) != nil
    }

    /// For the theme „vakte göre“: between Maghrib and Sunrise it is night.
    public func isNight(_ time: Date = .now) -> Bool {
        guard let t = table else { return false }
        let today = Day(time, timeZoneIdentifier: t.location.timeZone)
        guard let g = t.day(today) else { return false }
        return time >= g[.maghrib] || time < g[.sunrise]
    }

    /// The next Kandil/Eid from today, at most `day` days ahead.
    func upcomingReligiousDay(today: Day, day: Int = 3) -> ReligiousDay? {
        religiousDays.first { $0.day >= today && $0.day <= today.added(day) }
    }
}
