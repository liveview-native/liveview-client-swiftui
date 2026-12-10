import Testing
@testable import FyreSwiftUI

/// Coordinates access to process-global mutable test state (`FyreDiagnostics` settings/deduplication
/// and live AppKit/UIKit host windows + `RunLoop.main` pumps) across parallel Swift Testing suites.
@MainActor
enum TestGlobalStateGate {
    private static var diagWaiters: [CheckedContinuation<Void, Never>] = []
    private static var diagLocked = false
    private static var windowWaiters: [CheckedContinuation<Void, Never>] = []
    private static var windowLocked = false

    private static func acquireDiagnosticsLock() async {
        if !diagLocked {
            diagLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            diagWaiters.append(continuation)
        }
    }

    private static func releaseDiagnosticsLock() {
        if !diagWaiters.isEmpty {
            let next = diagWaiters.removeFirst()
            next.resume()
        } else {
            diagLocked = false
        }
    }

    private static func acquireWindowLock() async {
        if !windowLocked {
            windowLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            windowWaiters.append(continuation)
        }
    }

    private static func releaseWindowLock() {
        if !windowWaiters.isEmpty {
            let next = windowWaiters.removeFirst()
            next.resume()
        } else {
            windowLocked = false
        }
    }

    /// Serializes tests that inspect `FyreDiagnostics` observers/warnings or reset deduplication,
    /// ensuring consistent `minimumSeverity` across Debug and Release (`swift test -c release`) builds
    /// and restoring prior global state on exit.
    static func withDiagnosticsIsolation<T: Sendable>(
        minimumSeverity: FyreDiagnosticSeverity = .warning,
        resetDeduplication: Bool = true,
        _ body: @MainActor () async throws -> T
    ) async rethrows -> T {
        await acquireDiagnosticsLock()
        let previousMinimumSeverity = FyreDiagnostics.minimumSeverity
        let previousOnEvent = FyreDiagnostics.onEvent
        FyreDiagnostics.minimumSeverity = minimumSeverity
        if resetDeduplication {
            FyreDiagnostics.resetDeduplication()
        }
        defer {
            FyreDiagnostics.minimumSeverity = previousMinimumSeverity
            FyreDiagnostics.onEvent = previousOnEvent
            FyreDiagnostics.resetDeduplication()
            releaseDiagnosticsLock()
        }
        return try await body()
    }

    /// Serializes tests that create live `NSWindow` / `NSHostingView` / `UIHostingController`
    /// instances or pump `RunLoop.main` so concurrent suites never race on window focus or run-loop turns.
    static func withMainHostWindowIsolation<T: Sendable>(
        _ body: @MainActor () async throws -> T
    ) async rethrows -> T {
        await acquireWindowLock()
        defer {
            releaseWindowLock()
        }
        return try await body()
    }
}
