import Dispatch
import Foundation
import Synchronization
import FyreBridge
#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
#endif

/// Observes Apple OS memory-pressure signals and forwards them to ``FyreEngine/handleMemoryPressure(_:)``.
///
/// Uses `UIApplication.didReceiveMemoryWarningNotification` on iOS/tvOS/visionOS and
/// `DispatchSource.makeMemoryPressureSource` on macOS/watchOS, releasing all observers on `stop()`/`deinit`.
@MainActor
final class FyreMemoryPressureMonitor {
    private struct Storage: @unchecked Sendable {
        var notificationObserver: (any NSObjectProtocol)?
        var dispatchSource: (any DispatchSourceMemoryPressure)?
    }

    private let storage = Mutex(Storage())

    init() {}

    deinit {
        let (observer, source) = storage.withLock { state -> ((any NSObjectProtocol)?, (any DispatchSourceMemoryPressure)?) in
            let pair = (state.notificationObserver, state.dispatchSource)
            state.notificationObserver = nil
            state.dispatchSource = nil
            return pair
        }
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        source?.cancel()
    }

    func start(handler: @escaping @MainActor (FyreMemoryPressureLevel) -> Void) {
        stop()

        #if os(iOS) || os(tvOS) || os(visionOS)
        let observer: (any NSObjectProtocol)? = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                handler(.critical)
            }
        }
        #else
        let observer: (any NSObjectProtocol)? = nil
        #endif

        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak source] in
            guard let source else { return }
            let event = source.data
            let level: FyreMemoryPressureLevel = event.contains(.critical) ? .critical : .warning
            Task { @MainActor in
                handler(level)
            }
        }
        source.resume()

        storage.withLock { state in
            state.notificationObserver = observer
            state.dispatchSource = source
        }
    }

    func stop() {
        let (observer, source) = storage.withLock { state -> ((any NSObjectProtocol)?, (any DispatchSourceMemoryPressure)?) in
            let pair = (state.notificationObserver, state.dispatchSource)
            state.notificationObserver = nil
            state.dispatchSource = nil
            return pair
        }
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        source?.cancel()
    }
}
