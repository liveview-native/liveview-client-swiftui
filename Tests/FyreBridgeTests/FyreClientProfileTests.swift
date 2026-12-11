import Foundation
import Testing
@testable import FyreBridge

@Suite("FyreClientProfile & RFC 9110 Accept Header Negotiation")
struct FyreClientProfileTests {
    @Test("Serializes and round-trip parses all RFC 9110 text/swiftui+vml parameters including quoted timezones")
    func roundTripAcceptHeaderSerializationAndParsing() throws {
        let profile = FyreClientProfile(
            target: .visionos,
            osVersion: "27.0",
            input: .gaze,
            spatial: .volume,
            orientation: .landscape,
            horizontalSizeClass: .regular,
            verticalSizeClass: .regular,
            displayScale: 2.0,
            displayGamut: .p3,
            colorScheme: .dark,
            contrast: .increased,
            reducedMotion: true,
            reducedTransparency: false,
            dynamicType: "xLarge",
            boldText: true,
            locale: "ja-JP",
            layoutDirection: .ltr,
            timeZone: "Asia/Tokyo",
            calendar: "japanese",
            measurementSystem: .metric,
            hourCycle: .h23
        )

        let header = profile.acceptHeaderValue
        #expect(header.hasPrefix("text/swiftui+vml; "))
        #expect(header.contains("target=visionos"))
        #expect(header.contains("spatial=volume"))
        #expect(header.contains(#"tz="Asia/Tokyo""#))
        #expect(header.contains("color-scheme=dark"))
        #expect(header.contains("dynamic-type=xLarge"))
        #expect(header.contains("locale=ja-JP"))

        let parsed = try #require(FyreAcceptHeader.parse(header))
        #expect(parsed.mediaType == FyreMediaType.swiftUIVML)
        #expect(parsed.quality == 1.0)
        #expect(parsed.profile == profile)
        #expect(parsed.parameters["tz"] == "Asia/Tokyo")
        #expect(parsed.parameters["target"] == "visionos")
    }

    @Test("Accept parser handles multiple media ranges, quality weights, RTL/quoted values, and legacy alias")
    func parsesMultiRangeQualityAndLegacyAlias() throws {
        let multi = #"text/html; q=0.5, application/swiftui+vml; target=ios; q=0.7, text/swiftui+vml; target=ipados; orientation=portrait; dir=rtl; tz="America/New_York"; q=0.95"#
        let parsed = try #require(FyreAcceptHeader.parse(multi))
        #expect(parsed.mediaType == "text/swiftui+vml")
        #expect(parsed.quality == 0.95)
        #expect(parsed.profile.target == .ipados)
        #expect(parsed.profile.orientation == .portrait)
        #expect(parsed.profile.layoutDirection == .rtl)
        #expect(parsed.profile.timeZone == "America/New_York")

        // Legacy application/swiftui+vml works when text/swiftui+vml is absent.
        let legacy = "application/swiftui+vml; target=macos; color-scheme=dark"
        let parsedLegacy = try #require(FyreAcceptHeader.parse(legacy))
        #expect(parsedLegacy.mediaType == "application/swiftui+vml")
        #expect(parsedLegacy.profile.target == .macos)
        #expect(parsedLegacy.profile.colorScheme == .dark)

        // Non-VML Accept headers return nil.
        #expect(FyreAcceptHeader.parse("text/html, application/json; q=0.9") == nil)
        #expect(FyreAcceptHeader.parse("text/swiftui+vml; q=0") == nil)
    }

    @Test("LocalVMLMockHost negotiates dynamic routes from live Accept header and updates on runtime profile changes")
    func localMockHostNegotiatesByAcceptHeader() async throws {
        let host = LocalVMLMockHost()
        try await host.start()

        host.registerDynamicRoute("fyre://test/device") { _, acceptHeader, parsed in
            let target = parsed.profile.target.rawValue
            let scheme = parsed.profile.colorScheme.rawValue
            let orient = parsed.profile.orientation.rawValue
            return """
            <VStack id="root" target="\(target)" scheme="\(scheme)" orient="\(orient)">
              <Text id="hdr">\(acceptHeader)</Text>
            </VStack>
            """
        }

        await host.setClientProfile(
            FyreClientProfile(
                target: .visionos,
                osVersion: "27.0",
                spatial: .immersive,
                orientation: .landscape,
                colorScheme: .dark,
                locale: "en-US",
                timeZone: "America/New_York"
            )
        )

        let tabID = try await host.createTab(initialURL: URL(string: "fyre://test/device"), geometry: GeometrySnapshot())
        let root1 = try #require(host.currentRoot(for: tabID)?.children.first)
        #expect(root1.attributes["target"] == "visionos")
        #expect(root1.attributes["scheme"] == "dark")
        #expect(root1.attributes["orient"] == "landscape")
        #expect(host.lastRequestAcceptHeader(for: tabID)?.contains("spatial=immersive") == true)

        // Runtime profile update (e.g. rotating device & switching light mode) takes effect on next request.
        await host.setClientProfile(
            FyreClientProfile(
                target: .ios,
                osVersion: "27.0",
                orientation: .portrait,
                colorScheme: .light
            )
        )
        await host.reload(tabID: tabID)

        let root2 = try #require(host.currentRoot(for: tabID)?.children.first)
        #expect(root2.attributes["target"] == "ios")
        #expect(root2.attributes["scheme"] == "light")
        #expect(root2.attributes["orient"] == "portrait")

        await host.shutdown()
    }
}
