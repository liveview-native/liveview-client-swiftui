import CoreGraphics
import Foundation

/// Central validated attribute extractors on ``FyreNode``.
///
/// Mirrors browser WebIDL/CSS coercion: invalid, `NaN`, non-finite, C99 hex-float,
/// or inverted numeric/range values are rejected or clamped once at the read boundary so
/// individual views and add-ons never trap on malformed markup attributes.
extension FyreNode {
    /// Parses a finite decimal `Double` attribute (rejecting `NaN`, `+infinity`,
    /// `-infinity`, and C99 hexadecimal floating-point literals).
    public func finiteDouble(for name: String, session: FyreTabSession? = nil) -> Double? {
        guard let raw = attributeValue(for: name)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        guard !raw.contains("x"), !raw.contains("X"),
              let parsed = Double(raw),
              parsed.isFinite
        else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored invalid numeric attribute \(name)=\"\(raw)\" (expected a finite decimal number).",
                hint: "Provide a finite decimal number for '\(name)' instead of '\(raw)'.",
                node: self,
                session: session,
                dedupeKey: "attr-num:\(id):\(name):\(raw)",
                deferSessionRecord: true
            )
            return nil
        }
        return parsed
    }

    /// Parses a finite `CGFloat` attribute, guarding against 32-bit `CGFloat` overflow (e.g. `arm64_32`).
    public func finiteCGFloat(for name: String, session: FyreTabSession? = nil) -> CGFloat? {
        guard let value = finiteDouble(for: name, session: session) else {
            return nil
        }
        let cgValue = CGFloat(value)
        guard cgValue.isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored out-of-range CGFloat attribute \(name)=\"\(value)\".",
                hint: "Provide a smaller finite number representable as CGFloat for '\(name)'.",
                node: self,
                session: session,
                dedupeKey: "attr-cgfloat:\(id):\(name):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        return cgValue
    }

    /// Parses a finite non-negative `CGFloat` attribute (`>= 0`).
    public func nonNegativeCGFloat(for name: String, session: FyreTabSession? = nil) -> CGFloat? {
        guard let value = finiteDouble(for: name, session: session) else {
            return nil
        }
        guard value >= 0 else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored negative attribute \(name)=\"\(value)\" (must be >= 0).",
                hint: "Provide a non-negative value (>= 0) for '\(name)'.",
                node: self,
                session: session,
                dedupeKey: "attr-nonneg:\(id):\(name):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        let cgValue = CGFloat(value)
        guard cgValue.isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored out-of-range CGFloat attribute \(name)=\"\(value)\".",
                hint: "Provide a smaller non-negative value representable as CGFloat for '\(name)'.",
                node: self,
                session: session,
                dedupeKey: "attr-nonneg-cgfloat:\(id):\(name):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        return cgValue
    }

    /// Parses a finite positive `Double` attribute (`> 0`).
    public func positiveDouble(for name: String, session: FyreTabSession? = nil) -> Double? {
        guard let value = finiteDouble(for: name, session: session) else {
            return nil
        }
        guard value > 0 else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-positive attribute \(name)=\"\(value)\" (must be > 0).",
                hint: "Provide a positive value (> 0) for '\(name)'.",
                node: self,
                session: session,
                dedupeKey: "attr-pos:\(id):\(name):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        return value
    }

    /// Parses a finite positive `CGFloat` attribute (`> 0` after `CGFloat` conversion,
    /// protecting against 32-bit underflow to `0` and overflow to `.infinity`).
    public func positiveCGFloat(for name: String, session: FyreTabSession? = nil) -> CGFloat? {
        guard let value = positiveDouble(for: name, session: session) else {
            return nil
        }
        let cgValue = CGFloat(value)
        guard cgValue.isFinite && cgValue > 0 else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored out-of-range positive CGFloat attribute \(name)=\"\(value)\".",
                hint: "Provide a positive value representable as a finite positive CGFloat for '\(name)'.",
                node: self,
                session: session,
                dedupeKey: "attr-pos-cgfloat:\(id):\(name):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        return cgValue
    }

    /// Parses a finite `Double` attribute clamped into `range`.
    public func clampedDouble(
        for name: String,
        in range: ClosedRange<Double>,
        session: FyreTabSession? = nil
    ) -> Double? {
        guard let value = finiteDouble(for: name, session: session) else {
            return nil
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Parses an ordered, finite `ClosedRange<Double>` from minimum/maximum attributes.
    ///
    /// Guarantees `lower <= upper` (normalizing inverted inputs and guarding against
    /// non-finite spans and invalid defaults) so callers never trap constructing `lower...upper`.
    public func safeClosedRange(
        minAttribute: String,
        maxAttribute: String,
        fallbackMinAttribute: String? = nil,
        fallbackMaxAttribute: String? = nil,
        defaultMin: Double = 0,
        defaultMax: Double = 1,
        session: FyreTabSession? = nil
    ) -> ClosedRange<Double> {
        let safeDefaultLower: Double
        let safeDefaultUpper: Double
        if defaultMin.isFinite && defaultMax.isFinite {
            let low = min(defaultMin, defaultMax)
            let high = max(defaultMin, defaultMax)
            if (high - low).isFinite {
                safeDefaultLower = low
                safeDefaultUpper = high
            } else {
                safeDefaultLower = 0
                safeDefaultUpper = 1
            }
        } else {
            safeDefaultLower = 0
            safeDefaultUpper = 1
        }

        let rawMin = finiteDouble(for: minAttribute, session: session)
            ?? fallbackMinAttribute.flatMap { finiteDouble(for: $0, session: session) }
            ?? safeDefaultLower
        let rawMax = finiteDouble(for: maxAttribute, session: session)
            ?? fallbackMaxAttribute.flatMap { finiteDouble(for: $0, session: session) }
            ?? safeDefaultUpper

        let lower = rawMin.isFinite ? rawMin : safeDefaultLower
        let upper = rawMax.isFinite ? rawMax : safeDefaultUpper
        if lower > upper {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Normalized inverted range \(minAttribute)=\(lower) > \(maxAttribute)=\(upper) to \(upper)...\(lower).",
                hint: "Ensure '\(minAttribute)' is less than or equal to '\(maxAttribute)'.",
                node: self,
                session: session,
                dedupeKey: "attr-range-inv:\(id):\(minAttribute):\(lower):\(upper)",
                deferSessionRecord: true
            )
        }
        let orderedLower = min(lower, upper)
        let orderedUpper = max(lower, upper)

        guard (orderedUpper - orderedLower).isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Range \(orderedLower)...\(orderedUpper) exceeded finite Double span — fell back to \(safeDefaultLower)...\(safeDefaultUpper).",
                hint: "Reduce the span between '\(minAttribute)' and '\(maxAttribute)'.",
                node: self,
                session: session,
                dedupeKey: "attr-range-span:\(id):\(minAttribute)",
                deferSessionRecord: true
            )
            return safeDefaultLower...safeDefaultUpper
        }
        return orderedLower...orderedUpper
    }

    /// Safely parses a URL attribute, optionally resolved relative to `baseURL`.
    public func safeURL(
        for name: String,
        relativeTo baseURL: URL? = nil,
        session: FyreTabSession? = nil
    ) -> URL? {
        _ = session
        guard let raw = attributeValue(for: name)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        if let baseURL, let resolved = URL(string: raw, relativeTo: baseURL)?.absoluteURL {
            return resolved
        }
        return URL(string: raw)
    }
}
