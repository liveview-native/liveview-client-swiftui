import CoreText
import CryptoKit
import Foundation
import os
import Synchronization

/// Errors raised when registering custom fonts with CoreText via ``FyreFontRegistry``.
public enum FyreFontRegistrationError: Error, LocalizedError, Sendable, Equatable {
    case invalidFileURL(URL)
    case emptyData
    case dataTooLarge(limitBytes: Int)
    case invalidFontData
    case registrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFileURL(let url):
            return "Font URL '\(url.absoluteString)' must be an existing local file URL."
        case .emptyData:
            return "Font data is empty."
        case .dataTooLarge(let limitBytes):
            return "Font data exceeded the maximum allowed size (\(limitBytes) bytes)."
        case .invalidFontData:
            return "Data does not contain valid CoreText font descriptors."
        case .registrationFailed(let reason):
            return "CoreText font registration failed: \(reason)"
        }
    }
}

/// Metadata describing a custom font registered in the current process.
public struct FyreRegisteredFont: Sendable, Equatable {
    public let familyNames: [String]
    public let postScriptNames: [String]
    public let fileURL: URL

    public init(familyNames: [String], postScriptNames: [String], fileURL: URL) {
        self.familyNames = familyNames
        self.postScriptNames = postScriptNames
        self.fileURL = fileURL
    }
}

/// Thread-safe CoreText process-scoped custom font registry for bundled and downloaded fonts.
///
/// Uses non-deprecated `CTFontManagerRegisterFontsForURL` and `CTFontManagerCreateFontDescriptorsFromData`
/// across all five Apple platforms (iOS, macOS, tvOS, watchOS, visionOS), deduplicating repeated
/// registrations and reporting failures through ``FyreDiagnostics``.
public final class FyreFontRegistry: Sendable {
    public static let maxFontBytes = 16 * 1024 * 1024

    private struct State: Sendable {
        var byURL: [URL: FyreRegisteredFont] = [:]
        var byDigest: [String: FyreRegisteredFont] = [:]
        var ownedTempURLs: Set<URL> = []
        var registeredFamilyNames: Set<String> = []
        var registeredPostScriptNames: Set<String> = []
    }

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    private let state: Mutex<State>
    private let tempDirectory: URL

    public init() {
        self.state = Mutex(State())
        self.tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dev.fyre.crane.fonts", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    deinit {
        unregisterAll()
    }

    /// Registers a local font file (`.ttf`, `.otf`, `.ttc`, `.woff2`) for the current process.
    ///
    /// Repeated calls for the same standardized file URL are idempotent.
    @discardableResult
    public func registerFont(at url: URL) throws -> FyreRegisteredFont {
        guard url.isFileURL else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Cannot register non-file font URL '\(url.absoluteString)'.",
                hint: "Pass a local bundle/cache file URL to registerFont(at:), or download bytes and call registerFont(data:)."
            )
            throw FyreFontRegistrationError.invalidFileURL(url)
        }

        let canonicalURL = url.standardizedFileURL

        if let existing = state.withLock({ $0.byURL[canonicalURL] }) {
            return existing
        }

        guard FileManager.default.fileExists(atPath: canonicalURL.path) else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Font file does not exist at '\(canonicalURL.path)'.",
                hint: "Verify the font resource is included in the app bundle or downloaded before registration."
            )
            throw FyreFontRegistrationError.invalidFileURL(canonicalURL)
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(canonicalURL as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Font file '\(canonicalURL.lastPathComponent)' did not contain valid font descriptors.",
                hint: "Ensure the font file is an uncorrupted TTF, OTF, TTC, or WOFF2 font."
            )
            throw FyreFontRegistrationError.invalidFontData
        }

        try registerFileURLWithCoreText(canonicalURL)

        let metadata = Self.extractMetadata(from: descriptors, fileURL: canonicalURL)
        recordRegistration(metadata, digest: nil, isOwnedTempFile: false)
        return metadata
    }

    /// Validates raw font bytes with CoreText and registers them for the current process.
    ///
    /// Identical byte buffers are deduplicated via SHA-256 so repeated `@font-face` deliveries
    /// do not write duplicate files or re-register with CoreText.
    @discardableResult
    public func registerFont(data: Data, fileExtension: String = "ttf") throws -> FyreRegisteredFont {
        guard !data.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Ignored empty font data payload.",
                hint: "Ensure the font resource completed downloading before registering it."
            )
            throw FyreFontRegistrationError.emptyData
        }
        guard data.count <= Self.maxFontBytes else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Rejected font payload of \(data.count) bytes (limit: \(Self.maxFontBytes) bytes).",
                hint: "Subset or compress large custom web fonts (e.g. WOFF2) before bundling or serving."
            )
            throw FyreFontRegistrationError.dataTooLarge(limitBytes: Self.maxFontBytes)
        }

        let digest = Self.sha256Hex(data)
        if let existing = state.withLock({ $0.byDigest[digest] }) {
            return existing
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Rejected invalid font byte payload (\(data.count) bytes) — CoreText found no font descriptors.",
                hint: "Verify the server returned raw font bytes rather than an HTML error page."
            )
            throw FyreFontRegistrationError.invalidFontData
        }

        let safeExtension = Self.sanitizedExtension(fileExtension)
        let fileURL: URL
        do {
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            fileURL = tempDirectory
                .appendingPathComponent("\(digest).\(safeExtension)", isDirectory: false)
                .standardizedFileURL
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                try data.write(to: fileURL, options: .atomic)
            }
        } catch {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Failed to stage custom font file: \(error.localizedDescription)",
                hint: "Check available disk space in the app temporary directory."
            )
            throw FyreFontRegistrationError.registrationFailed(error.localizedDescription)
        }

        do {
            try registerFileURLWithCoreText(fileURL)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }

        let metadata = Self.extractMetadata(from: descriptors, fileURL: fileURL)
        recordRegistration(metadata, digest: digest, isOwnedTempFile: true)
        return metadata
    }

    /// Returns all font family names registered through this registry.
    public var registeredFamilyNames: Set<String> {
        state.withLock { $0.registeredFamilyNames }
    }

    /// Returns all PostScript font names registered through this registry.
    public var registeredPostScriptNames: Set<String> {
        state.withLock { $0.registeredPostScriptNames }
    }

    /// Number of distinct font files currently registered through this registry.
    public var registeredFontCount: Int {
        state.withLock { $0.byURL.count }
    }

    /// Returns whether a font with `familyName` has been registered through this registry.
    public func isRegistered(familyName: String) -> Bool {
        state.withLock { $0.registeredFamilyNames.contains(familyName) }
    }

    /// Unregisters all process-scoped fonts registered through this instance and cleans up staged files.
    public func unregisterAll() {
        let (urlsToUnregister, ownedFiles): ([URL], Set<URL>) = state.withLock { state in
            let urls = Array(state.byURL.keys)
            let tempFiles = state.ownedTempURLs
            state.byURL.removeAll(keepingCapacity: false)
            state.byDigest.removeAll(keepingCapacity: false)
            state.ownedTempURLs.removeAll(keepingCapacity: false)
            state.registeredFamilyNames.removeAll(keepingCapacity: false)
            state.registeredPostScriptNames.removeAll(keepingCapacity: false)
            return (urls, tempFiles)
        }

        for url in urlsToUnregister {
            _ = CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
        }
        for tempURL in ownedFiles {
            try? FileManager.default.removeItem(at: tempURL)
        }
        if !ownedFiles.isEmpty {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
    }

    // MARK: - Private Helpers

    private func registerFileURLWithCoreText(_ fileURL: URL) throws {
        var cfError: Unmanaged<CFError>?
        let succeeded = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &cfError)
        if succeeded {
            FyreLoggers.media.debug("Registered custom font at \(fileURL.lastPathComponent, privacy: .public)")
            return
        }

        if let error = cfError?.takeRetainedValue() {
            let domain = CFErrorGetDomain(error) as String?
            let code = CFErrorGetCode(error)
            if domain == (kCTFontManagerErrorDomain as String),
               code == CTFontManagerError.alreadyRegistered.rawValue {
                return
            }
            let description = (CFErrorCopyDescription(error) as String?) ?? "CoreText error \(code)"
            reportFailure(
                code: "FYRE-FONT-001",
                message: "CoreText failed to register '\(fileURL.lastPathComponent)': \(description)",
                hint: "Confirm the font format is supported by CoreText on this Apple platform."
            )
            throw FyreFontRegistrationError.registrationFailed(description)
        }

        reportFailure(
            code: "FYRE-FONT-001",
            message: "CoreText failed to register '\(fileURL.lastPathComponent)'.",
            hint: "Confirm the font file is readable and valid."
        )
        throw FyreFontRegistrationError.registrationFailed("Unknown CoreText registration error")
    }

    private func recordRegistration(_ font: FyreRegisteredFont, digest: String?, isOwnedTempFile: Bool) {
        state.withLock { state in
            state.byURL[font.fileURL] = font
            if let digest {
                state.byDigest[digest] = font
            }
            if isOwnedTempFile {
                state.ownedTempURLs.insert(font.fileURL)
            }
            state.registeredFamilyNames.formUnion(font.familyNames)
            state.registeredPostScriptNames.formUnion(font.postScriptNames)
        }
    }

    private func reportFailure(code: String, message: String, hint: String) {
        FyreLoggers.media.warning("[\(code, privacy: .public)] \(message, privacy: .public)")
        Task { @MainActor in
            FyreDiagnostics.emit(
                severity: .warning,
                category: .media,
                code: code,
                message: message,
                hint: hint
            )
        }
    }

    private static func extractMetadata(
        from descriptors: [CTFontDescriptor],
        fileURL: URL
    ) -> FyreRegisteredFont {
        var families: [String] = []
        var seenFamilies: Set<String> = []
        var postScripts: [String] = []
        var seenPostScripts: Set<String> = []

        for descriptor in descriptors {
            if let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String,
               !family.isEmpty,
               seenFamilies.insert(family).inserted {
                families.append(family)
            }
            if let psName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
               !psName.isEmpty,
               seenPostScripts.insert(psName).inserted {
                postScripts.append(psName)
            }
        }

        return FyreRegisteredFont(
            familyNames: families,
            postScriptNames: postScripts,
            fileURL: fileURL
        )
    }

    private static func sanitizedExtension(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "ttf", "otf", "ttc", "woff", "woff2":
            return lower
        default:
            return "ttf"
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0f)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
