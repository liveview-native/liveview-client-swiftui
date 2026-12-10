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
              !raw.isEmpty,
              let parsed = Double(raw),
              parsed.isFinite
        else {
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
        guard let value = finiteDouble(for: name), value >= 0 else {
            return nil
        }
        return CGFloat(value)
    }

    /// Parses a finite positive `Double` attribute (`> 0`).
    public func positiveDouble(for name: String) -> Double? {
        guard let value = finiteDouble(for: name), value > 0 else {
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
        let orderedLower = min(lower, upper)
        let orderedUpper = max(lower, upper)

        guard (orderedUpper - orderedLower).isFinite else {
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
