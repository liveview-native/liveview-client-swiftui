import Foundation
import FyreBridge
#if canImport(CoreLocation)
import CoreLocation
#endif

/// Opt-in `CoreLocation` provider implementing ``FyreGeolocationCapability`` for `navigator.geolocation`.
///
/// Packaged as a separate SwiftPM library (`FyreLocation`) so apps that do not use geolocation
/// never link `CoreLocation` or trigger App Store privacy audit findings.
public final class FyreLocationProvider: FyreGeolocationCapability, Sendable {
    public let capabilityID: String
    public let timeout: Duration

    private let customRequestHandler: (@Sendable () async -> FyreGeolocationCoordinates?)?

    public init(
        capabilityID: String = FyreCapabilityID.geolocation,
        timeout: Duration = .seconds(15)
    ) {
        self.capabilityID = capabilityID
        self.timeout = timeout
        self.customRequestHandler = nil
    }

    /// Creates a provider backed by a custom handler (for deterministic unit tests).
    public init(
        capabilityID: String = FyreCapabilityID.geolocation,
        timeout: Duration = .seconds(15),
        requestPosition: @escaping @Sendable () async -> FyreGeolocationCoordinates?
    ) {
        self.capabilityID = capabilityID
        self.timeout = timeout
        self.customRequestHandler = requestPosition
    }

    public func requestCurrentPosition() async -> FyreGeolocationCoordinates? {
        if let customRequestHandler {
            return await customRequestHandler()
        }
        #if canImport(CoreLocation)
        return await CoreLocationOneShotRequest.execute(timeout: timeout)
        #else
        return nil
        #endif
    }
}

#if canImport(CoreLocation)
@MainActor
private final class CoreLocationOneShotRequest: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<FyreGeolocationCoordinates?, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var isFinished = false

    static func execute(timeout: Duration) async -> FyreGeolocationCoordinates? {
        guard !Task.isCancelled else { return nil }
        let request = CoreLocationOneShotRequest()
        return await withTaskCancellationHandler {
            await request.run(timeout: timeout)
        } onCancel: {
            Task { @MainActor in
                request.finish(with: nil)
            }
        }
    }

    private func run(timeout: Duration) async -> FyreGeolocationCoordinates? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters

            timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                self?.finish(with: nil)
            }

            let status = manager.authorizationStatus
            if Self.isAuthorized(status) {
                manager.requestLocation()
            } else if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                finish(with: nil)
            }
        }
    }

    private static func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        #if os(macOS)
        return status == .authorizedAlways
        #elseif os(tvOS) || os(visionOS)
        return status == .authorizedWhenInUse
        #else
        return status == .authorizedWhenInUse || status == .authorizedAlways
        #endif
    }

    private func finish(with coordinates: FyreGeolocationCoordinates?) {
        guard !isFinished else { return }
        isFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil
        manager.stopUpdatingLocation()
        manager.delegate = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: coordinates)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, !self.isFinished else { return }
            if Self.isAuthorized(status) {
                self.manager.requestLocation()
            } else if status != .notDetermined {
                self.finish(with: nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coords = FyreGeolocationCoordinates(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracy: max(0, location.horizontalAccuracy),
            altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
            altitudeAccuracy: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil,
            heading: location.course >= 0 ? location.course : nil,
            speed: location.speed >= 0 ? location.speed : nil
        )
        Task { @MainActor [weak self] in
            self?.finish(with: coords)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: nil)
        }
    }
}
#endif
