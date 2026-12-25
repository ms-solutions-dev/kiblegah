import CoreLocation
import Foundation

#if os(iOS)
    import UIKit

    /// Follows larger moves while the app is closed: iOS wakes it after roughly 500 m and more, without
    /// running GPS („significant location change“). Only with the switch in Ayarlar and the
    /// permission „Immer“; checking when the app opens works without it.
    @MainActor final class LocationMonitor: NSObject, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private let receive: @MainActor (CLLocation) async -> Void
        private let permissionChanged: @MainActor () -> Void

        static var isAvailable: Bool { CLLocationManager.significantLocationChangeMonitoringAvailable() }

        init(
            receive: @escaping @MainActor (CLLocation) async -> Void,
            permissionChanged: @escaping @MainActor () -> Void
        ) {
            self.receive = receive
            self.permissionChanged = permissionChanged
            super.init()
            manager.delegate = self
        }

        var isAllowed: Bool { manager.authorizationStatus == .authorizedAlways }

        func requestPermission() { manager.requestAlwaysAuthorization() }

        func run(_ on: Bool) {
            if on, isAllowed, Self.isAvailable {
                manager.startMonitoringSignificantLocationChanges()
            } else if UIApplication.shared.isProtectedDataAvailable {
                // Locked, the switch may merely be unreadable; stopping would last until the next launch.
                manager.stopMonitoringSignificantLocationChanges()
            }
        }

        // The manager was created on the main thread, so its callbacks arrive there.
        nonisolated func locationManager(_: CLLocationManager, didUpdateLocations places: [CLLocation]) {
            guard let place = places.last else { return }
            MainActor.assumeIsolated { handle(place) }
        }

        nonisolated func locationManager(_: CLLocationManager, didFailWithError _: any Error) {}

        nonisolated func locationManagerDidChangeAuthorization(_: CLLocationManager) {
            MainActor.assumeIsolated { permissionChanged() }
        }

        /// Asks iOS for enough time to renew times, widget and notifications before it suspends the app.
        private func handle(_ place: CLLocation) {
            var token = UIBackgroundTaskIdentifier.invalid
            let end: @MainActor () -> Void = {
                guard token != .invalid else { return }
                UIApplication.shared.endBackgroundTask(token)
                token = .invalid
            }
            token = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { end() } }
            Task {
                await receive(place)
                end()
            }
        }
    }
#endif
