import Foundation
import Synchronization
import FyreBridge
#if canImport(CoreMotion)
import CoreMotion
#endif

/// Opt-in `CoreMotion` provider implementing ``FyreMotionCapability`` for
/// `DeviceMotionEvent` and `DeviceOrientationEvent`.
///
/// Packaged as a separate SwiftPM library (`FyreMotion`) so apps that do not use motion
/// sensors never link `CoreMotion`.
public final class FyreMotionProvider: FyreMotionCapability, Sendable {
    public let capabilityID: String
    public let sampleTimeout: Duration

    private let customHandler: (@Sendable () async -> FyreDeviceMotionSnapshot?)?

    public init(
        capabilityID: String = FyreCapabilityID.motion,
        sampleTimeout: Duration = .seconds(2)
    ) {
        self.capabilityID = capabilityID
        self.sampleTimeout = sampleTimeout
        self.customHandler = nil
    }

    /// Creates a provider backed by a custom sampler (for deterministic unit tests).
    public init(
        capabilityID: String = FyreCapabilityID.motion,
        sampleTimeout: Duration = .seconds(2),
        sample: @escaping @Sendable () async -> FyreDeviceMotionSnapshot?
    ) {
        self.capabilityID = capabilityID
        self.sampleTimeout = sampleTimeout
        self.customHandler = sample
    }

    /// Whether hardware device motion sensing is supported on the current OS/hardware.
    public var isAvailable: Bool {
        if customHandler != nil { return true }
        #if canImport(CoreMotion) && (os(iOS) || os(watchOS))
        return CMMotionManager().isDeviceMotionAvailable
        #else
        return false
        #endif
    }

    public func requestCurrentMotion() async -> FyreDeviceMotionSnapshot? {
        if let customHandler {
            return await customHandler()
        }
        #if canImport(CoreMotion) && (os(iOS) || os(watchOS))
        return await CoreMotionOneShotSampler.sample(timeout: sampleTimeout)
        #else
        return nil
        #endif
    }
}

#if canImport(CoreMotion) && (os(iOS) || os(watchOS))
private final class CoreMotionOneShotSampler: @unchecked Sendable {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "dev.fyre.crane.motion"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private let lock = Mutex<CheckedContinuation<FyreDeviceMotionSnapshot?, Never>?>(nil)
    private let finished = Mutex<Bool>(false)

    static func sample(timeout: Duration) async -> FyreDeviceMotionSnapshot? {
        guard !Task.isCancelled else { return nil }
        let sampler = CoreMotionOneShotSampler()
        guard sampler.manager.isDeviceMotionAvailable else { return nil }

        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            sampler.complete(with: nil)
        }
        defer { timeoutTask.cancel() }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                sampler.lock.withLock { $0 = continuation }
                sampler.manager.deviceMotionUpdateInterval = 1.0 / 60.0
                sampler.manager.startDeviceMotionUpdates(to: sampler.queue) { [weak sampler] motion, _ in
                    guard let sampler else { return }
                    guard let motion else {
                        sampler.complete(with: nil)
                        return
                    }
                    let snapshot = FyreDeviceMotionSnapshot(
                        accelerationX: motion.userAcceleration.x,
                        accelerationY: motion.userAcceleration.y,
                        accelerationZ: motion.userAcceleration.z,
                        rotationRateAlpha: motion.rotationRate.z,
                        rotationRateBeta: motion.rotationRate.x,
                        rotationRateGamma: motion.rotationRate.y,
                        attitudeRoll: motion.attitude.roll,
                        attitudePitch: motion.attitude.pitch,
                        attitudeYaw: motion.attitude.yaw,
                        timestamp: motion.timestamp
                    )
                    sampler.complete(with: snapshot)
                }
            }
        } onCancel: {
            sampler.complete(with: nil)
        }
    }

    private func complete(with snapshot: FyreDeviceMotionSnapshot?) {
        let shouldFinish = finished.withLock { already -> Bool in
            if already { return false }
            already = true
            return true
        }
        guard shouldFinish else { return }
        manager.stopDeviceMotionUpdates()
        let continuation = lock.withLock { current -> CheckedContinuation<FyreDeviceMotionSnapshot?, Never>? in
            let c = current
            current = nil
            return c
        }
        continuation?.resume(returning: snapshot)
    }
}
#endif
