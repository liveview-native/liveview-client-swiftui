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
        let normalizedValue = (value == 0) ? 0.0 : value
        let cgValue = CGFloat(normalizedValue)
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
        return cgValue == 0 ? 0 : cgValue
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

    /// Parses an ordered, finite, non-degenerate `ClosedRange<Double>` from minimum/maximum attributes.
    ///
    /// Guarantees `lower < upper` with a finite span:
    /// - Normalizes explicitly inverted `min > max` inputs with a `FYRE-ATTR-001` warning.
    /// - Avoids inverting omitted bounds against defaults (e.g. `min="10"` without `max` expands upper bound).
    /// - Expands degenerate zero-width `x...x` ranges (or falls back to defaults when expansion cannot advance).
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
            if low < high && (high - low).isFinite {
                safeDefaultLower = low == 0 ? 0.0 : low
                safeDefaultUpper = high == 0 ? 0.0 : high
            } else if low == high, (low + 1.0) > low, ((low + 1.0) - low).isFinite {
                safeDefaultLower = low == 0 ? 0.0 : low
                safeDefaultUpper = low + 1.0
            } else {
                safeDefaultLower = 0.0
                safeDefaultUpper = 1.0
            }
        } else {
            safeDefaultLower = 0.0
            safeDefaultUpper = 1.0
        }

        let defaultSpan = max(1.0, safeDefaultUpper - safeDefaultLower)

        let explicitMin = finiteDouble(for: minAttribute, session: session)
            ?? fallbackMinAttribute.flatMap { finiteDouble(for: $0, session: session) }
        let explicitMax = finiteDouble(for: maxAttribute, session: session)
            ?? fallbackMaxAttribute.flatMap { finiteDouble(for: $0, session: session) }

        var lower: Double
        var upper: Double

        switch (explicitMin, explicitMax) {
        case (let minVal?, let maxVal?):
            if minVal > maxVal {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Normalized inverted range \(minAttribute)=\(minVal) > \(maxAttribute)=\(maxVal) to \(maxVal)...\(minVal).",
                    hint: "Ensure '\(minAttribute)' is less than '\(maxAttribute)'.",
                    node: self,
                    session: session,
                    dedupeKey: "attr-range-inv:\(id):\(minAttribute):\(minVal):\(maxVal)",
                    deferSessionRecord: true
                )
                lower = maxVal
                upper = minVal
            } else {
                lower = minVal
                upper = maxVal
            }

        case (let minVal?, nil):
            lower = minVal
            if minVal < safeDefaultUpper {
                upper = safeDefaultUpper
            } else {
                let expandedUpper = minVal + defaultSpan
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Attribute \(minAttribute)=\(minVal) exceeded default upper bound \(safeDefaultUpper) with '\(maxAttribute)' omitted — expanded upper bound.",
                    hint: "Specify '\(maxAttribute)' greater than '\(minAttribute)'.",
                    node: self,
                    session: session,
                    dedupeKey: "attr-range-omitted-max:\(id):\(minAttribute):\(minVal)",
                    deferSessionRecord: true
                )
                if expandedUpper.isFinite && expandedUpper > minVal && (expandedUpper - minVal).isFinite {
                    upper = expandedUpper
                } else {
                    return safeDefaultLower...safeDefaultUpper
                }
            }

        case (nil, let maxVal?):
            upper = maxVal
            if safeDefaultLower < maxVal {
                lower = safeDefaultLower
            } else {
                let expandedLower = maxVal - defaultSpan
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Attribute \(maxAttribute)=\(maxVal) fell below default lower bound \(safeDefaultLower) with '\(minAttribute)' omitted — expanded lower bound.",
                    hint: "Specify '\(minAttribute)' less than '\(maxAttribute)'.",
                    node: self,
                    session: session,
                    dedupeKey: "attr-range-omitted-min:\(id):\(maxAttribute):\(maxVal)",
                    deferSessionRecord: true
                )
                if expandedLower.isFinite && expandedLower < maxVal && (maxVal - expandedLower).isFinite {
                    lower = expandedLower
                } else {
                    return safeDefaultLower...safeDefaultUpper
                }
            }

        case (nil, nil):
            return safeDefaultLower...safeDefaultUpper
        }

        if lower == 0 { lower = 0.0 }
        if upper == 0 { upper = 0.0 }

        if lower == upper {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Degenerate zero-width range \(lower)...\(upper) for '\(minAttribute)'/'\(maxAttribute)' — expanded upper bound.",
                hint: "Ensure '\(minAttribute)' is strictly less than '\(maxAttribute)'.",
                node: self,
                session: session,
                dedupeKey: "attr-range-degen:\(id):\(minAttribute):\(lower)",
                deferSessionRecord: true
            )
            let expandedUpper = lower + defaultSpan
            if expandedUpper.isFinite && expandedUpper > lower && (expandedUpper - lower).isFinite {
                upper = expandedUpper == 0 ? 0.0 : expandedUpper
            } else {
                return safeDefaultLower...safeDefaultUpper
            }
        }

        guard lower < upper, (upper - lower).isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Range \(lower)...\(upper) exceeded finite Double span — fell back to \(safeDefaultLower)...\(safeDefaultUpper).",
                hint: "Reduce the span between '\(minAttribute)' and '\(maxAttribute)'.",
                node: self,
                session: session,
                dedupeKey: "attr-range-span:\(id):\(minAttribute)",
                deferSessionRecord: true
            )
            return safeDefaultLower...safeDefaultUpper
        }
        return lower...upper
    }

    // MARK: - Safe URL Allowlists & Parsing

    /// Default safe web URL schemes (`http`, `https`).
    public nonisolated static let defaultAllowedURLSchemes: Set<String> = ["http", "https"]

    /// Allowed URL schemes for `<Link>` destinations (`http`, `https`, `mailto`, `tel`, `sms`).
    public nonisolated static let linkAllowedURLSchemes: Set<String> = ["http", "https", "mailto", "tel", "sms"]

    /// Allowed URL schemes for `<ShareLink>` URL items (`http`, `https`, `mailto`, `tel`).
    public nonisolated static let shareLinkAllowedURLSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    /// Allowed URL schemes for remote images such as `<AsyncImage>` (`http`, `https`).
    public nonisolated static let remoteImageAllowedURLSchemes: Set<String> = ["http", "https"]

    /// Parses and validates a raw URL string against `allowedSchemes` without emitting diagnostics.
    ///
    /// Rejects dangerous schemes (`file:`, `javascript:`, `data:`, etc.), schemeless URLs,
    /// `http`/`https` URLs with empty hosts, and `mailto`/`tel`/`sms` URLs with empty payloads.
    public nonisolated static func sanitizedURL(
        from raw: String,
        relativeTo baseURL: URL? = nil,
        allowedSchemes: Set<String> = FyreNode.defaultAllowedURLSchemes
    ) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate: URL?
        if let baseURL, let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            candidate = resolved
        } else {
            candidate = URL(string: trimmed)
        }

        guard let url = candidate,
              let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty,
              allowedSchemes.contains(scheme)
        else {
            return nil
        }

        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty else {
                return nil
            }
        } else {
            // Require a non-empty scheme-specific payload (e.g. "mailto:a@b.com", "tel:+15551234").
            let afterColon = url.absoluteString.dropFirst(scheme.count + 1)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !afterColon.isEmpty else {
                return nil
            }
        }

        return url
    }

    /// Safely parses a URL attribute, optionally resolved relative to `baseURL`, enforcing
    /// `allowedSchemes` (defaulting to `http` and `https`) and emitting a `FYRE-ATTR-001`
    /// diagnostic whenever a non-empty URL is malformed or uses a disallowed scheme.
    public func safeURL(
        for name: String,
        relativeTo baseURL: URL? = nil,
        allowedSchemes: Set<String> = FyreNode.defaultAllowedURLSchemes,
        session: FyreTabSession? = nil
    ) -> URL? {
        guard let raw = attributeValue(for: name)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }

        if let validated = Self.sanitizedURL(
            from: raw,
            relativeTo: baseURL,
            allowedSchemes: allowedSchemes
        ) {
            return validated
        }

        let allowedList = allowedSchemes.sorted().joined(separator: ", ")
        FyreDiagnostics.emit(
            severity: .warning,
            category: .attribute,
            code: "FYRE-ATTR-001",
            message: "Ignored invalid or disallowed URL attribute \(name)=\"\(raw)\" (allowed schemes: \(allowedList)).",
            hint: "Use a valid URL with an allowed scheme (\(allowedList)) for '\(name)'.",
            node: self,
            session: session,
            dedupeKey: "attr-url:\(id):\(name):\(raw)",
            deferSessionRecord: true
        )
        return nil
    }

    /// Convenience alias for ``safeURL(for:relativeTo:allowedSchemes:session:)``.
    public func safeURL(
        forKey key: String,
        relativeTo baseURL: URL? = nil,
        allowedSchemes: Set<String> = FyreNode.defaultAllowedURLSchemes,
        session: FyreTabSession? = nil
    ) -> URL? {
        safeURL(for: key, relativeTo: baseURL, allowedSchemes: allowedSchemes, session: session)
    }

    /// Parses a `<Link>` URL attribute using ``linkAllowedURLSchemes`` (`http`, `https`, `mailto`, `tel`, `sms`).
    public func safeLinkURL(
        for name: String,
        relativeTo baseURL: URL? = nil,
        session: FyreTabSession? = nil
    ) -> URL? {
        safeURL(for: name, relativeTo: baseURL, allowedSchemes: Self.linkAllowedURLSchemes, session: session)
    }

    /// Parses a `<ShareLink>` URL attribute using ``shareLinkAllowedURLSchemes`` (`http`, `https`, `mailto`, `tel`).
    public func safeShareURL(
        for name: String,
        relativeTo baseURL: URL? = nil,
        session: FyreTabSession? = nil
    ) -> URL? {
        safeURL(for: name, relativeTo: baseURL, allowedSchemes: Self.shareLinkAllowedURLSchemes, session: session)
    }

    /// Parses an `<AsyncImage>` URL attribute using ``remoteImageAllowedURLSchemes`` (`http`, `https`).
    public func safeImageURL(
        for name: String,
        relativeTo baseURL: URL? = nil,
        session: FyreTabSession? = nil
    ) -> URL? {
        safeURL(for: name, relativeTo: baseURL, allowedSchemes: Self.remoteImageAllowedURLSchemes, session: session)
    }
}

// MARK: - Numeric Range Parsing

extension FyreNumberParsing {
    /// Parses a numeric range attribute of the form `"lower...upper"` (closed) or
    /// `"lower..<upper"` (half-open) into `(lower: Double, upper: Double)`.
    ///
    /// - Returns `nil` silently when the attribute is absent or whitespace-only.
    /// - Emits a `FYRE-ATTR-001` warning and returns `nil` when the range operator is missing or
    ///   duplicated, either bound is non-numeric / hex-float / `NaN` / non-finite, or a half-open
    ///   range is empty or inverted (`upper <= lower`).
    /// - For closed ranges (`a...b`), returns `(lower: a, upper: b)` so callers normalize inverted
    ///   (`a > b`) or degenerate (`a == b`) ranges with their existing diagnostics.
    /// - For half-open ranges (`a..<b` with `b > a`), returns `(lower: a, upper: b.nextDown)`.
    @MainActor
    public static func parseNumericRange(
        node: FyreNode,
        attribute: String = "in",
        session: FyreTabSession? = nil
    ) -> (lower: Double, upper: Double)? {
        guard let raw = node.attributeValue(for: attribute) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        func emitInvalid(_ message: String, hint: String) {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: message,
                hint: hint,
                node: node,
                session: session,
                dedupeKey: "attr-range:\(node.id):\(attribute):\(trimmed)",
                deferSessionRecord: true
            )
        }

        let closedMatch = trimmed.range(of: "...")
        let halfOpenMatch = trimmed.range(of: "..<")

        let operatorRange: Range<String.Index>
        let isHalfOpen: Bool

        switch (closedMatch, halfOpenMatch) {
        case (let range?, nil):
            guard !trimmed[range.upperBound...].contains("...") else {
                emitInvalid(
                    "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (multiple range operators).",
                    hint: "Provide a single numeric range such as '0...100' or '0..<100' for '\(attribute)'."
                )
                return nil
            }
            operatorRange = range
            isHalfOpen = false

        case (nil, let range?):
            guard !trimmed[range.upperBound...].contains("..<") else {
                emitInvalid(
                    "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (multiple range operators).",
                    hint: "Provide a single numeric range such as '0...100' or '0..<100' for '\(attribute)'."
                )
                return nil
            }
            operatorRange = range
            isHalfOpen = true

        case (nil, nil):
            emitInvalid(
                "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (missing '...' or '..<' range operator).",
                hint: "Provide a numeric range using '...' or '..<' for '\(attribute)' (e.g. '0...100')."
            )
            return nil

        case (_?, _?):
            emitInvalid(
                "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (multiple or ambiguous range operators).",
                hint: "Provide a single numeric range such as '0...100' or '0..<100' for '\(attribute)'."
            )
            return nil
        }

        let lhsSlice = trimmed[..<operatorRange.lowerBound]
        let rhsSlice = trimmed[operatorRange.upperBound...]

        guard !lhsSlice.hasSuffix("."), !rhsSlice.hasPrefix(".") else {
            emitInvalid(
                "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (malformed range operator).",
                hint: "Provide a numeric range using '...' or '..<' for '\(attribute)' (e.g. '0...100')."
            )
            return nil
        }

        guard let parsedLower = parseDouble(String(lhsSlice)),
              let parsedUpper = parseDouble(String(rhsSlice))
        else {
            emitInvalid(
                "Ignored invalid numeric range attribute \(attribute)=\"\(trimmed)\" (expected finite decimal bounds).",
                hint: "Provide finite decimal numbers on both sides of '\(isHalfOpen ? "..<" : "...")' for '\(attribute)'."
            )
            return nil
        }

        let lower = parsedLower == 0 ? 0.0 : parsedLower
        let upper = parsedUpper == 0 ? 0.0 : parsedUpper

        if isHalfOpen {
            guard upper > lower else {
                emitInvalid(
                    "Invalid empty or inverted half-open range \(attribute)=\"\(trimmed)\" (upper bound must be strictly greater than lower bound).",
                    hint: "Ensure the lower bound is strictly less than the upper bound for '\(attribute)' (e.g. '0..<100')."
                )
                return nil
            }
            let adjustedUpper = upper.nextDown
            return (lower: lower, upper: adjustedUpper == 0 ? 0.0 : adjustedUpper)
        }

        return (lower: lower, upper: upper)
    }
}
