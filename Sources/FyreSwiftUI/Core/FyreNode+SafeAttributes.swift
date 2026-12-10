import CoreGraphics
import Foundation

/// Central validated attribute extractors on ``FyreNode``.
///
/// Mirrors browser WebIDL/CSS coercion: invalid, `NaN`, non-finite, or inverted
/// numeric/range values are rejected or clamped once at the read boundary so
/// individual views and add-ons never trap on malformed markup attributes.
extension FyreNode {
    /// Parses a finite `Double` attribute (rejecting `NaN`, `+infinity`, and `-infinity`).
    public func finiteDouble(for name: String) -> Double? {
        guard let raw = attributeValue(for: name)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        guard let parsed = Double(raw), parsed.isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored invalid numeric attribute \(name)=\"\(raw)\" (expected a finite number).",
                hint: "Provide a finite decimal number for '\(name)' instead of '\(raw)'.",
                node: self,
                dedupeKey: "attr-num:\(id):\(name):\(raw)"
            )
            return nil
        }
        return parsed
    }

    /// Parses a finite `CGFloat` attribute.
    public func finiteCGFloat(for name: String) -> CGFloat? {
        finiteDouble(for: name).map { CGFloat($0) }
    }

    /// Parses a finite non-negative `CGFloat` attribute (`>= 0`).
    public func nonNegativeCGFloat(for name: String) -> CGFloat? {
        guard let value = finiteDouble(for: name) else {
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
                dedupeKey: "attr-nonneg:\(id):\(name):\(value)"
            )
            return nil
        }
        return CGFloat(value)
    }

    /// Parses a finite positive `Double` attribute (`> 0`).
    public func positiveDouble(for name: String) -> Double? {
        guard let value = finiteDouble(for: name) else {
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
                dedupeKey: "attr-pos:\(id):\(name):\(value)"
            )
            return nil
        }
        return value
    }

    /// Parses a finite `Double` attribute clamped into `range`.
    public func clampedDouble(for name: String, in range: ClosedRange<Double>) -> Double? {
        guard let value = finiteDouble(for: name) else {
            return nil
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Parses an ordered, finite `ClosedRange<Double>` from minimum/maximum attributes.
    ///
    /// Guarantees `lower <= upper` (normalizing inverted inputs and guarding against
    /// non-finite spans) so callers never trap constructing `lower...upper`.
    public func safeClosedRange(
        minAttribute: String,
        maxAttribute: String,
        fallbackMinAttribute: String? = nil,
        fallbackMaxAttribute: String? = nil,
        defaultMin: Double = 0,
        defaultMax: Double = 1
    ) -> ClosedRange<Double> {
        let rawMin = finiteDouble(for: minAttribute)
            ?? fallbackMinAttribute.flatMap { finiteDouble(for: $0) }
            ?? defaultMin
        let rawMax = finiteDouble(for: maxAttribute)
            ?? fallbackMaxAttribute.flatMap { finiteDouble(for: $0) }
            ?? defaultMax

        let lower = rawMin.isFinite ? rawMin : defaultMin
        let upper = rawMax.isFinite ? rawMax : defaultMax
        if lower > upper {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Normalized inverted range \(minAttribute)=\(lower) > \(maxAttribute)=\(upper) to \(upper)...\(lower).",
                hint: "Ensure '\(minAttribute)' is less than or equal to '\(maxAttribute)'.",
                node: self,
                dedupeKey: "attr-range-inv:\(id):\(minAttribute):\(lower):\(upper)"
            )
        }
        let orderedLower = min(lower, upper)
        let orderedUpper = max(lower, upper)

        guard (orderedUpper - orderedLower).isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Range \(orderedLower)...\(orderedUpper) exceeded finite Double span — fell back to \(defaultMin)...\(defaultMax).",
                hint: "Reduce the span between '\(minAttribute)' and '\(maxAttribute)'.",
                node: self,
                dedupeKey: "attr-range-span:\(id):\(minAttribute)"
            )
            return min(defaultMin, defaultMax)...max(defaultMin, defaultMax)
        }
        return orderedLower...orderedUpper
    }

    /// Safely parses a URL attribute, optionally resolved relative to `baseURL`.
    public func safeURL(for name: String, relativeTo baseURL: URL? = nil) -> URL? {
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
