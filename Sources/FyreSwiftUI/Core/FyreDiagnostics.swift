import Foundation
import os

/// Severity level for a Fyre runtime diagnostic event.
public enum FyreDiagnosticSeverity: String, Sendable, Comparable, CaseIterable {
    case info
    case warning
    case error

    private var rank: Int {
        switch self {
        case .info: return 0
        case .warning: return 1
        case .error: return 2
        }
    }

    public static func < (lhs: FyreDiagnosticSeverity, rhs: FyreDiagnosticSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// Functional subsystem category for a Fyre runtime diagnostic event.
public enum FyreDiagnosticCategory: String, Sendable, CaseIterable {
    case view
    case tag
    case modifier
    case attribute
    case navigation
    case presentation
    case environment
    case platform
    case bridge
    case commit
    case event
    case console
    case network
    case media
    case general
}

/// A structured, developer-actionable runtime diagnostic emitted whenever Fyre
/// degrades gracefully instead of crashing (unsupported tag, misparsed modifier,
/// malformed attribute, missing environment, or stalled SwiftUI navigation/presentation).
public struct FyreDiagnosticEvent: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let severity: FyreDiagnosticSeverity
    public let category: FyreDiagnosticCategory
    public let code: String
    public let nodeSummary: String?
    public let message: String
    public let hint: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        severity: FyreDiagnosticSeverity,
        category: FyreDiagnosticCategory,
        code: String,
        nodeSummary: String? = nil,
        message: String,
        hint: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.severity = severity
        self.category = category
        self.code = code
        self.nodeSummary = nodeSummary
        self.message = message
        self.hint = hint
    }

    /// Single-line summary suitable for compact banners and pills.
    public var compactDescription: String {
        if let nodeSummary {
            return "[\(code)] \(nodeSummary): \(message)"
        }
        return "[\(code)] \(message)"
    }

    /// Multi-line developer-friendly console message including the fix hint.
    public var formattedConsoleLine: String {
        let level = severity.rawValue.uppercased()
        var line = "[Fyre \(level)][\(code)][\(category.rawValue)]"
        if let nodeSummary {
            line += " \(nodeSummary):"
        }
        line += " \(message)"
        if let hint, !hint.isEmpty {
            line += "\n  Hint: \(hint)"
        }
        return line
    }
}

/// Central runtime diagnostics hub for `FyreSwiftUI`.
///
/// Whenever `FyreSwiftUI` encounters unsupported markup, invalid modifier syntax,
/// malformed numeric attributes, missing SwiftUI environment objects, or stalled
/// native navigation/sheet transitions, it degrades safely AND reports a structured
/// ``FyreDiagnosticEvent`` through this hub so developers immediately see **what**
/// went wrong, **where** in the VML tree it occurred, and **how** to fix it.
@MainActor
public enum FyreDiagnostics {
    private static let maxDedupeKeys = 1024

    private nonisolated static let stderrQueue = DispatchQueue(
        label: "dev.fyre.swiftui.diagnostics.stderr",
        qos: .utility
    )

    /// Minimum severity emitted to logs and `stderr`.
    #if DEBUG
    public static var minimumSeverity: FyreDiagnosticSeverity = .warning
    #else
    public static var minimumSeverity: FyreDiagnosticSeverity = .error
    #endif

    /// Whether formatted diagnostics are mirrored directly to `stderr` so developers
    /// running via `swift run` or terminal shells immediately see actionable errors
    /// without opening Console.app. Defaults to `true` in `DEBUG` builds.
    #if DEBUG
    public static var mirrorToStderr: Bool = true
    #else
    public static var mirrorToStderr: Bool = false
    #endif

    /// Optional observer callback invoked for every emitted event (used by host apps,
    /// DevTools console forwarding, and automated tests).
    public static var onEvent: (@MainActor (FyreDiagnosticEvent) -> Void)?

    private static var observers: [UUID: @MainActor (FyreDiagnosticEvent) -> Void] = [:]
    private static var seenDedupeKeys: Set<String> = []
    private static var dedupeRing: [String] = []
    private static var dedupeCursor: Int = 0
    private static var loggers: [FyreDiagnosticCategory: Logger] = [:]

    /// Registers an additional observer invoked for every emitted event alongside ``onEvent``.
    /// Returns a token suitable for ``removeObserver(_:)``.
    @discardableResult
    public static func addObserver(
        _ observer: @escaping @MainActor (FyreDiagnosticEvent) -> Void
    ) -> UUID {
        let token = UUID()
        observers[token] = observer
        return token
    }

    /// Unregisters a previously added observer token.
    public static func removeObserver(_ token: UUID) {
        observers.removeValue(forKey: token)
    }

    private static func notifyObservers(_ event: FyreDiagnosticEvent) {
        onEvent?(event)
        let tokens = Array(observers.keys)
        for token in tokens {
            guard let observer = observers[token] else { continue }
            observer(event)
        }
    }

    /// Clears the deduplication ring (useful between test runs or hot reloads).
    public static func resetDeduplication() {
        seenDedupeKeys.removeAll(keepingCapacity: false)
        dedupeRing.removeAll(keepingCapacity: false)
        dedupeCursor = 0
    }

    /// Formats a concise node identifier such as `<Button#42 id="btn-save">`.
    public static func describe(_ node: FyreNode) -> String {
        switch node.kind {
        case .element:
            if let elementID = node.explicitID, !elementID.isEmpty {
                return "<\(node.tagName)#\(node.id) id=\"\(elementID)\">"
            }
            return "<\(node.tagName)#\(node.id)>"
        case .text:
            return "#text(\(node.id))"
        case .template:
            return "<template#\(node.id)>"
        default:
            return "\(node.kind)#\(node.id)"
        }
    }

    /// Emits a structured runtime diagnostic to `os.Logger`, `stderr` (when enabled),
    /// ``onEvent``, and optionally schedules it onto `session.debugDiagnostics`.
    ///
    /// Pass `dedupeKey` when emitting from SwiftUI `View.body` or attribute getters so
    /// repeated re-renders of the same malformed node emit once rather than flooding logs.
    public static func emit(
        severity: FyreDiagnosticSeverity,
        category: FyreDiagnosticCategory,
        code: String,
        message: String,
        hint: String? = nil,
        node: FyreNode? = nil,
        session: FyreTabSession? = nil,
        dedupeKey: String? = nil,
        deferSessionRecord: Bool = false
    ) {
        guard severity >= minimumSeverity else { return }

        if let dedupeKey {
            let scopedKey = session.map { "tab:\($0.id):\(dedupeKey)" } ?? dedupeKey
            guard recordDedupeKey(scopedKey) else { return }
        }

        let event = FyreDiagnosticEvent(
            severity: severity,
            category: category,
            code: code,
            nodeSummary: node.map(describe),
            message: message,
            hint: hint
        )

        let logger = logger(for: category)
        let consoleLine = event.formattedConsoleLine
        switch severity {
        case .info:
            logger.info("\(consoleLine, privacy: .public)")
        case .warning:
            logger.warning("\(consoleLine, privacy: .public)")
        case .error:
            logger.error("\(consoleLine, privacy: .public)")
        }

        if mirrorToStderr {
            if let data = (consoleLine + "\n").data(using: .utf8) {
                stderrQueue.async {
                    try? FileHandle.standardError.write(contentsOf: data)
                }
            }
        }

        if deferSessionRecord {
            if onEvent != nil || !observers.isEmpty {
                Task { @MainActor in
                    notifyObservers(event)
                }
            }
        } else {
            notifyObservers(event)
        }

        if let session {
            if deferSessionRecord {
                session.scheduleDiagnostic(
                    event.compactDescription,
                    category: category.rawValue,
                    severity: severity,
                    code: code,
                    hint: hint,
                    logToOSLog: false
                )
            } else {
                session.recordDiagnostic(
                    event.compactDescription,
                    category: category.rawValue,
                    severity: severity,
                    code: code,
                    hint: hint,
                    logToOSLog: false
                )
            }
        }
    }

    /// Emits diagnostics for every unresolved or misparsed modifier in `parsed` on `node`.
    public static func reportModifierIssues(
        _ parsed: ParsedModifierCollection,
        style: String,
        on node: FyreNode,
        session: FyreTabSession?
    ) {
        guard minimumSeverity <= .warning, parsed.hasIssues else { return }
        for issue in parsed.issues {
            let dedupeKey = "mod:\(node.id):\(issue.code):\(issue.name):\(issue.rawSyntax)"
            emit(
                severity: .warning,
                category: .modifier,
                code: issue.code,
                message: issue.message,
                hint: issue.hint,
                node: node,
                session: session,
                dedupeKey: dedupeKey,
                deferSessionRecord: true
            )
        }
    }

    private static func recordDedupeKey(_ key: String) -> Bool {
        guard seenDedupeKeys.insert(key).inserted else {
            return false
        }
        if dedupeRing.count < maxDedupeKeys {
            dedupeRing.append(key)
        } else {
            let evicted = dedupeRing[dedupeCursor]
            seenDedupeKeys.remove(evicted)
            dedupeRing[dedupeCursor] = key
            dedupeCursor = (dedupeCursor + 1) % maxDedupeKeys
        }
        return true
    }

    private static func logger(for category: FyreDiagnosticCategory) -> Logger {
        if let existing = loggers[category] {
            return existing
        }
        let created: Logger
        switch category {
        case .console:
            created = FyreLoggers.console
        case .network:
            created = FyreLoggers.network
        case .modifier:
            created = FyreLoggers.modifiers
        case .navigation, .presentation:
            created = FyreLoggers.navigation
        case .media:
            created = FyreLoggers.media
        case .view, .tag, .attribute, .commit:
            created = FyreLoggers.dom
        default:
            created = Logger(subsystem: FyreLoggers.subsystem, category: category.rawValue)
        }
        loggers[category] = created
        return created
    }
}
