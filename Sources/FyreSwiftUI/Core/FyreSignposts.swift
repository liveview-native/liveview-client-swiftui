import Foundation
import os

/// Low-overhead `OSSignposter` wrapper emitting Instruments intervals under `dev.fyre.crane`.
///
/// Signposts incur negligible overhead when Instruments / `xctrace` is detached while giving
/// full per-commit, cold modifier parse, and image decode flamegraphs during profiling.
public enum FyreSignposts {
    public static let signposter = OSSignposter(logger: FyreLoggers.engine)

    @inline(__always)
    public static func beginInterval(_ name: StaticString) -> OSSignpostIntervalState {
        let id = signposter.makeSignpostID()
        return signposter.beginInterval(name, id: id)
    }

    @inline(__always)
    public static func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }
}
