import Foundation
import FyreBridge

extension ShowcaseFixtures {
    // MARK: - Animations & Motion Showcase (/animations)

    public static let animationRaceCurves: [(id: String, label: String, color: String, animExpr: String)] = [
        ("linear", "Linear (0.9s)", "blue", ".linear(duration: 0.9)"),
        ("bezier", "Cubic Bezier", "purple", ".timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.9)"),
        ("smooth", "Smooth Spring", "teal", ".smooth(duration: 0.85)"),
        ("bouncy", "Bouncy Spring", "orange", ".bouncy(duration: 0.85, extraBounce: 0.34)"),
        ("underdamped", "Interpolating Spring", "pink", ".interpolatingSpring(mass: 1.0, stiffness: 125, damping: 7.5)"),
    ]

    public static let animationTabSpecs: [(id: String, title: String, symbol: String, color: String, detail: String)] = [
        ("springs", "Springs", "waveform.path.ecg", "blue", "Physical spring equations preserve velocity across mid-flight interruptions."),
        ("keyframes", "Keyframes", "slider.horizontal.below.square.and.square.filled", "purple", "Independent KeyframeTracks animate offset, squash/stretch scale, and 3D rotation in parallel."),
        ("phases", "Phases", "sparkles", "mint", "PhaseAnimator cycles multi-step continuous choreography on-device at 120Hz with zero server traffic."),
        ("spatial", "3D &amp; Scroll", "cube.transparent", "orange", "Perspective rotation3DEffect, interactive scrollTransition, and matchedGeometryEffect morphing."),
    ]

    public static func animationRaceOrbStyle(curveExpr: String, finished: Bool, travelDistance: CGFloat = 180) -> String {
        let offset = finished ? Int(travelDistance) : 0
        let scale = finished ? "1.18" : "1.0"
        return "frame(width: 24, height: 24).scaleEffect(\(scale)).offset(x: \(offset), y: 0).animation(\(curveExpr), value: raceTick)"
    }

    public static func animationWaveDotStyle(index: Int, lifted: Bool) -> String {
        let delay = String(format: "%.2f", Double(index) * 0.07)
        let yOffset = lifted ? -18 : 0
        let scale = lifted ? "1.24" : "0.92"
        return "frame(width: 18, height: 18).scaleEffect(\(scale)).offset(x: 0, y: \(yOffset)).animation(.spring(duration: 0.55, bounce: 0.45).delay(\(delay)), value: waveTick)"
    }

    public static func animationFlipFaceStyle(isFront: Bool, flipped: Bool) -> String {
        let angle = isFront ? (flipped ? 180 : 0) : (flipped ? 0 : -180)
        let opacity = isFront ? (flipped ? "0.0" : "1.0") : (flipped ? "1.0" : "0.0")
        return "rotation3DEffect(.degrees(\(angle)), axis: (x: 0, y: 1, z: 0), perspective: 0.45).opacity(\(opacity)).animation(.spring(duration: 0.65, bounce: 0.24), value: flipped)"
    }

    /// Builds a fresh `<RoundedRectangle>` subtree for the `matchedGeometryEffect` segmented tab pill.
    public static func makeMatchedTabPillSubtree(nodeID: FyreNodeID, color: String) -> FyreSubtreeNode {
        FyreSubtreeNode(
            id: nodeID,
            kind: .element,
            tagName: "RoundedRectangle",
            attributes: [
                "id": "anim-tab-pill",
                "cornerRadius": "10",
                "cornerStyle": "continuous",
                "style": "fill(.\(color).opacity(0.22)).matchedGeometryEffect(id: \"activePill\", in: animHero)",
            ]
        )
    }

    /// Builds either the compact or expanded hero card subtree sharing `matchedGeometryEffect` IDs
    /// inside `<NamespaceContext id="animHero">`.
    public static func makeHeroCardSubtree(
        expanded: Bool,
        allocateID: () throws -> FyreNodeID
    ) throws -> FyreSubtreeNode {
        func textNode(_ value: String) throws -> FyreSubtreeNode {
            try FyreSubtreeNode(id: allocateID(), kind: .text, textValue: value)
        }

        if expanded {
            return try FyreSubtreeNode(
                id: allocateID(),
                kind: .element,
                tagName: "VStack",
                attributes: [
                    "id": "anim-hero-card",
                    "alignment": "leading",
                    "spacing": "14",
                    "style": "padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.18), in: .rect(cornerRadius: 22)).matchedGeometryEffect(id: \"heroBackdrop\", in: animHero).transition(.blurReplace)",
                ],
                children: [
                    FyreSubtreeNode(
                        id: allocateID(),
                        kind: .element,
                        tagName: "HStack",
                        attributes: ["spacing": "14"],
                        children: [
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "ZStack",
                                attributes: [
                                    "style": "frame(width: 64, height: 64).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).matchedGeometryEffect(id: \"heroIcon\", in: animHero)",
                                ],
                                children: [
                                    FyreSubtreeNode(
                                        id: allocateID(),
                                        kind: .element,
                                        tagName: "Image",
                                        attributes: [
                                            "systemName": "wand.and.stars",
                                            "style": "font(.title).foregroundStyle(.white)",
                                        ]
                                    ),
                                ]
                            ),
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "VStack",
                                attributes: ["alignment": "leading", "spacing": "4"],
                                children: [
                                    FyreSubtreeNode(
                                        id: allocateID(),
                                        kind: .element,
                                        tagName: "Text",
                                        attributes: [
                                            "style": "font(.title3).bold().matchedGeometryEffect(id: \"heroTitle\", in: animHero)",
                                        ],
                                        children: [textNode("Matched Geometry Hero")]
                                    ),
                                    FyreSubtreeNode(
                                        id: allocateID(),
                                        kind: .element,
                                        tagName: "Text",
                                        attributes: ["style": "font(.caption).foregroundStyle(.secondary)"],
                                        children: [textNode("Expanded via atomic RenderOp removeNode + insertSubtree inside one live NamespaceContext.")]
                                    ),
                                ]
                            ),
                            FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Spacer"),
                        ]
                    ),
                    FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Divider"),
                    FyreSubtreeNode(
                        id: allocateID(),
                        kind: .element,
                        tagName: "HStack",
                        attributes: ["spacing": "10"],
                        children: [
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Label",
                                attributes: [
                                    "systemImage": "bolt.fill",
                                    "style": "font(.caption).bold().foregroundStyle(.indigo).padding(.horizontal, 10).padding(.vertical, 6).background(.indigo.opacity(0.14), in: .capsule)",
                                ],
                                children: [
                                    FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Text", children: [textNode("120Hz Native")]),
                                ]
                            ),
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Label",
                                attributes: [
                                    "systemImage": "arrow.triangle.2.circlepath",
                                    "style": "font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 6).background(.purple.opacity(0.14), in: .capsule)",
                                ],
                                children: [
                                    FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Text", children: [textNode("Shared Namespace")]),
                                ]
                            ),
                            FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Spacer"),
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Button",
                                attributes: [
                                    "id": "btn-anim-hero-toggle",
                                    "style": "buttonStyle(.borderedProminent).controlSize(.small)",
                                ],
                                children: [
                                    FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Text", children: [textNode("Collapse")]),
                                ]
                            ),
                        ]
                    ),
                ]
            )
        } else {
            return try FyreSubtreeNode(
                id: allocateID(),
                kind: .element,
                tagName: "HStack",
                attributes: [
                    "id": "anim-hero-card",
                    "spacing": "12",
                    "style": "padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.12), in: .rect(cornerRadius: 16)).matchedGeometryEffect(id: \"heroBackdrop\", in: animHero).transition(.blurReplace)",
                ],
                children: [
                    FyreSubtreeNode(
                        id: allocateID(),
                        kind: .element,
                        tagName: "ZStack",
                        attributes: [
                            "style": "frame(width: 42, height: 42).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 12)).matchedGeometryEffect(id: \"heroIcon\", in: animHero)",
                        ],
                        children: [
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Image",
                                attributes: [
                                    "systemName": "wand.and.stars",
                                    "style": "font(.headline).foregroundStyle(.white)",
                                ]
                            ),
                        ]
                    ),
                    FyreSubtreeNode(
                        id: allocateID(),
                        kind: .element,
                        tagName: "VStack",
                        attributes: ["alignment": "leading", "spacing": "2"],
                        children: [
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Text",
                                attributes: [
                                    "style": "font(.headline).matchedGeometryEffect(id: \"heroTitle\", in: animHero)",
                                ],
                                children: [textNode("Matched Geometry Hero")]
                            ),
                            FyreSubtreeNode(
                                id: allocateID(),
                                kind: .element,
                                tagName: "Text",
                                attributes: ["style": "font(.caption).foregroundStyle(.secondary)"],
                                children: [textNode("Tap Expand to morph backdrop, icon, and title seamlessly.")]
                            ),
                        ]
                    ),
                    FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Spacer"),
                    FyreSubtreeNode(
                        id: allocateID(),
                        kind: .element,
                        tagName: "Button",
                        attributes: [
                            "id": "btn-anim-hero-toggle",
                            "style": "buttonStyle(.borderedProminent).controlSize(.small)",
                        ],
                        children: [
                            FyreSubtreeNode(id: allocateID(), kind: .element, tagName: "Text", children: [textNode("Expand")]),
                        ]
                    ),
                ]
            )
        }
    }

    public static let animationsVML: String = {
        let tabsXML = animationTabSpecs.enumerated().map { idx, tab in
            let pillXML = idx == 0
                ? """
                    <RoundedRectangle id="anim-tab-pill" cornerRadius="10" cornerStyle="continuous" style='fill(.\(tab.color).opacity(0.22)).matchedGeometryEffect(id: "activePill", in: animHero)' />
                """
                : ""
            return """
                  <ZStack id="anim-tab-slot-\(tab.id)" style="frame(maxWidth: .infinity, minHeight: 36)">
            \(pillXML)
                    <Button id="btn-anim-tab-\(tab.id)" style="buttonStyle(.plain)">
                      <Label systemImage="\(tab.symbol)" style="font(.caption).bold().padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity)">
                        <Text>\(tab.title)</Text>
                      </Label>
                    </Button>
                  </ZStack>
            """
        }.joined(separator: "\n")

        let raceRowsXML = animationRaceCurves.map { curve in
            """
                <VStack alignment="leading" spacing="4">
                  <HStack>
                    <Text style="font(.caption).bold()">\(curve.label)</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">\(curve.animExpr)</Text>
                  </HStack>
                  <ZStack alignment="leading" style="padding(5).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .capsule)">
                    <Circle id="anim-race-orb-\(curve.id)" raceTick="0" style="fill(.\(curve.color)).\(animationRaceOrbStyle(curveExpr: curve.animExpr, finished: false))" />
                  </ZStack>
                </VStack>
            """
        }.joined(separator: "\n")

        let waveDotsXML = ["blue", "cyan", "mint", "purple", "pink"].enumerated().map { idx, color in
            """
                  <Circle id="anim-wave-dot-\(idx)" waveTick="0" style="fill(.\(color)).\(animationWaveDotStyle(index: idx, lifted: false))" />
            """
        }.joined(separator: "\n")

        let scrollCards: [(title: String, subtitle: String, symbol: String, c1: String, c2: String)] = [
            ("Spring Physics", "Velocity-preserving motion", "waveform.path.ecg", "blue", "indigo"),
            ("Keyframes", "Multi-track squash &amp; stretch", "sparkles", "purple", "pink"),
            ("Phase Loops", "Zero-traffic 120Hz cycles", "arrow.triangle.2.circlepath", "mint", "teal"),
            ("3D Perspective", "Y-axis card flip depth", "cube.fill", "orange", "red"),
            ("Matched Hero", "Shared Namespace morph", "wand.and.stars", "cyan", "blue"),
            ("SF Symbols", "iOS 18 wiggle &amp; breathe", "bell.badge.fill", "yellow", "orange"),
            ("Numeric Roll", "Odometer digit transitions", "number.circle.fill", "green", "mint"),
        ]

        let scrollCardsXML = scrollCards.enumerated().map { idx, card in
            """
                  <VStack id="anim-scroll-card-\(idx)" alignment="leading" spacing="10" style="padding(18).frame(width: 210, height: 132, alignment: .topLeading).background(.linearGradient(colors: [.\(card.c1), .\(card.c2)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 20)).scrollTransition(.interactive, axis: .horizontal)">
                    <Image systemName="\(card.symbol)" style="font(.title2).foregroundStyle(.white)" />
                    <Spacer />
                    <Text style="font(.headline).bold().foregroundStyle(.white)">\(card.title)</Text>
                    <Text style="font(.caption).foregroundStyle(.white.opacity(0.85))">\(card.subtitle)</Text>
                  </VStack>
            """
        }.joined(separator: "\n")

        return """
        <ScrollView id="animations-scroll">
          <VStack alignment="leading" spacing="22" style="padding(18).frame(maxWidth: 740).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6">
              <Text style="font(.title2).bold()">Animations &amp; Motion</Text>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">Matched geometry morphing, spring physics races, multi-track KeyframeAnimator, continuous PhaseAnimator loops, rolling numericText, 3D flips, iOS 18 symbol effects, and scroll transitions — all declarative VML.</Text>
            </VStack>

            <NamespaceContext id="animHero">
              <VStack alignment="leading" spacing="14" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
                <HStack>
                  <Label systemImage="wand.and.stars" style="font(.headline).foregroundStyle(.indigo)">
                    <Text>1. Matched Geometry &amp; Hero Morph</Text>
                  </Label>
                  <Spacer />
                  <Text style="font(.caption2).monospaced().foregroundStyle(.indigo).padding(.horizontal, 8).padding(.vertical, 4).background(.indigo.opacity(0.14), in: .capsule)">matchedGeometryEffect</Text>
                </HStack>

                <HStack id="anim-tab-bar" activeTab="springs" spacing="6" style="padding(4).background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 14)).animation(.spring(duration: 0.45, bounce: 0.28), value: activeTab)">
        \(tabsXML)
                </HStack>
                <Text id="anim-tab-detail" style="font(.caption).foregroundStyle(.secondary)">Physical spring equations preserve velocity across mid-flight interruptions.</Text>

                <VStack id="anim-hero-stage" heroExpanded="false" spacing="0" style="animation(.spring(duration: 0.52, bounce: 0.22), value: heroExpanded)">
                  <HStack id="anim-hero-card" spacing="12" style='padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.12), in: .rect(cornerRadius: 16)).matchedGeometryEffect(id: "heroBackdrop", in: animHero).transition(.blurReplace)'>
                    <ZStack style='frame(width: 42, height: 42).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 12)).matchedGeometryEffect(id: "heroIcon", in: animHero)'>
                      <Image systemName="wand.and.stars" style="font(.headline).foregroundStyle(.white)" />
                    </ZStack>
                    <VStack alignment="leading" spacing="2">
                      <Text style='font(.headline).matchedGeometryEffect(id: "heroTitle", in: animHero)'>Matched Geometry Hero</Text>
                      <Text style="font(.caption).foregroundStyle(.secondary)">Tap Expand to morph backdrop, icon, and title seamlessly.</Text>
                    </VStack>
                    <Spacer />
                    <Button id="btn-anim-hero-toggle" style="buttonStyle(.borderedProminent).controlSize(.small)">
                      <Text>Expand</Text>
                    </Button>
                  </HStack>
                </VStack>
              </VStack>
            </NamespaceContext>

            <VStack alignment="leading" spacing="14" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
              <HStack>
                <Label systemImage="flag.checkered" style="font(.headline).foregroundStyle(.blue)">
                  <Text>2. Spring Physics &amp; Timing Curve Race</Text>
                </Label>
                <Spacer />
                <Button id="btn-anim-race" style="buttonStyle(.borderedProminent).controlSize(.small)">
                  <Label systemImage="play.fill">
                    <Text id="btn-anim-race-label">Run Race</Text>
                  </Label>
                </Button>
              </HStack>

              <VStack alignment="leading" spacing="10">
        \(raceRowsXML)
              </VStack>

              <Divider />

              <HStack spacing="12">
                <VStack alignment="leading" spacing="2">
                  <Text style="font(.caption).bold()">Staggered Delay Wave (.delay)</Text>
                  <Text style="font(.caption2).foregroundStyle(.secondary)">5 orbs sharing one commit with 0.07s stagger offsets.</Text>
                </VStack>
                <Spacer />
                <HStack spacing="8" style="padding(.vertical, 12)">
        \(waveDotsXML)
                </HStack>
                <Button id="btn-anim-wave" style="buttonStyle(.bordered).controlSize(.small)">
                  <Text>Ripple</Text>
                </Button>
              </HStack>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
              <HStack>
                <Label systemImage="film.stack" style="font(.headline).foregroundStyle(.purple)">
                  <Text>3. Multi-Track KeyframeAnimator</Text>
                </Label>
                <Spacer />
                <Button id="btn-anim-kf-all" style="buttonStyle(.borderedProminent).controlSize(.small)">
                  <Label systemImage="sparkles">
                    <Text>Fire All 5</Text>
                  </Label>
                </Button>
              </HStack>
              <Text style="font(.caption).foregroundStyle(.secondary)">Independent SwiftUI KeyframeTracks animate offsetX/Y, squash-and-stretch scaleX/Y, rotation, 3D flip, and opacity in parallel.</Text>

              <LazyVGrid columns="adaptive(122)" spacing="12">
                <VStack spacing="10" style="padding(12).frame(maxWidth: .infinity).background(.blue.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <ZStack id="anim-kf-jelly" tick="0" style="frame(width: 52, height: 52).background(.linearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 14)).keyframeAnimator(.jellyBounce, trigger: tick)">
                    <Image systemName="drop.fill" style="font(.title2).foregroundStyle(.white)" />
                  </ZStack>
                  <Text style="font(.caption).bold()">Jelly Bounce</Text>
                  <Button id="btn-anim-kf-jelly" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Play</Text>
                  </Button>
                </VStack>

                <VStack spacing="10" style="padding(12).frame(maxWidth: .infinity).background(.red.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <ZStack id="anim-kf-shake" tick="0" style="frame(width: 52, height: 52).background(.linearGradient(colors: [.red, .orange], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 14)).keyframeAnimator(.shakeError, trigger: tick)">
                    <Image systemName="lock.fill" style="font(.title2).foregroundStyle(.white)" />
                  </ZStack>
                  <Text style="font(.caption).bold()">Error Shake</Text>
                  <Button id="btn-anim-kf-shake" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Play</Text>
                  </Button>
                </VStack>

                <VStack spacing="10" style="padding(12).frame(maxWidth: .infinity).background(.purple.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <ZStack id="anim-kf-flip" tick="0" style="frame(width: 52, height: 52).background(.linearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 14)).keyframeAnimator(.cardFlip3D, trigger: tick)">
                    <Image systemName="creditcard.fill" style="font(.title2).foregroundStyle(.white)" />
                  </ZStack>
                  <Text style="font(.caption).bold()">3D Spin Flip</Text>
                  <Button id="btn-anim-kf-flip" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Play</Text>
                  </Button>
                </VStack>

                <VStack spacing="10" style="padding(12).frame(maxWidth: .infinity).background(.pink.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <ZStack id="anim-kf-pop" tick="0" style="frame(width: 52, height: 52).background(.linearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 14)).keyframeAnimator(.elasticPop, trigger: tick)">
                    <Image systemName="star.fill" style="font(.title2).foregroundStyle(.white)" />
                  </ZStack>
                  <Text style="font(.caption).bold()">Elastic Pop</Text>
                  <Button id="btn-anim-kf-pop" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Play</Text>
                  </Button>
                </VStack>

                <VStack spacing="10" style="padding(12).frame(maxWidth: .infinity).background(.orange.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <ZStack id="anim-kf-rocket" tick="0" style="frame(width: 52, height: 52).background(.linearGradient(colors: [.orange, .yellow], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 14)).keyframeAnimator(.rocketLaunch, trigger: tick)">
                    <Image systemName="flame.fill" style="font(.title2).foregroundStyle(.white)" />
                  </ZStack>
                  <Text style="font(.caption).bold()">Rocket Lift</Text>
                  <Button id="btn-anim-kf-rocket" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Play</Text>
                  </Button>
                </VStack>
              </LazyVGrid>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
              <Label systemImage="infinity.circle.fill" style="font(.headline).foregroundStyle(.mint)">
                <Text>4. Continuous PhaseAnimator &amp; Rolling Odometer</Text>
              </Label>

              <LazyVGrid columns="adaptive(130)" spacing="12">
                <VStack spacing="10" style="padding(14).frame(maxWidth: .infinity).background(.cyan.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <Image systemName="paperplane.fill" style="font(.title).foregroundStyle(.cyan).phaseAnimator(.float)" />
                  <Text style="font(.caption).bold()">.float</Text>
                </VStack>
                <VStack spacing="10" style="padding(14).frame(maxWidth: .infinity).background(.red.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <Image systemName="heart.fill" style="font(.title).foregroundStyle(.red).phaseAnimator(.heartbeat)" />
                  <Text style="font(.caption).bold()">.heartbeat</Text>
                </VStack>
                <VStack spacing="10" style="padding(14).frame(maxWidth: .infinity).background(.purple.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <Image systemName="sparkles" style="font(.title).foregroundStyle(.purple).phaseAnimator(.breatheGlow)" />
                  <Text style="font(.caption).bold()">.breatheGlow</Text>
                </VStack>
                <VStack spacing="10" style="padding(14).frame(maxWidth: .infinity).background(.orange.opacity(0.10), in: .rect(cornerRadius: 14))">
                  <Image systemName="cube.fill" style="font(.title).foregroundStyle(.orange).phaseAnimator(.tilt3D)" />
                  <Text style="font(.caption).bold()">.tilt3D</Text>
                </VStack>
              </LazyVGrid>

              <Divider />

              <HStack spacing="12">
                <VStack alignment="leading" spacing="2">
                  <Text style="font(.caption2).bold().foregroundStyle(.secondary)">CONTENTTRANSITION(.NUMERICTEXT())</Text>
                  <Text id="anim-odometer" odometerTick="0" style="font(Font.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(.snappy(duration: 0.38), value: odometerTick)">1,024</Text>
                </VStack>
                <Spacer />
                <HStack spacing="8">
                  <Button id="btn-anim-odo-sub" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>-42</Text>
                  </Button>
                  <Button id="btn-anim-odo-add" style="buttonStyle(.borderedProminent).controlSize(.small)">
                    <Text>+137</Text>
                  </Button>
                  <Button id="btn-anim-odo-rand" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text>Jump</Text>
                  </Button>
                </HStack>
              </HStack>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
              <HStack>
                <Label systemImage="rectangle.portrait.rotate" style="font(.headline).foregroundStyle(.orange)">
                  <Text>5. 3D Perspective Card Flip &amp; iOS 18 SF Symbols</Text>
                </Label>
                <Spacer />
                <Button id="btn-anim-flip-card" style="buttonStyle(.borderedProminent).controlSize(.small)">
                  <Label systemImage="arrow.triangle.2.circlepath">
                    <Text>Flip Card</Text>
                  </Label>
                </Button>
              </HStack>

              <ZStack style="frame(maxWidth: .infinity, minHeight: 130)">
                <VStack id="anim-flip-front" flipped="false" alignment="leading" spacing="8" style="padding(18).frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading).background(.linearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).\(animationFlipFaceStyle(isFront: true, flipped: false))">
                  <HStack>
                    <Image systemName="flame.fill" style="font(.title2).foregroundStyle(.orange)" />
                    <Text style="font(.headline).bold().foregroundStyle(.white)">FYRE MOTION PASS</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.white.opacity(0.8))">FRONT · 0°</Text>
                  </HStack>
                  <Spacer />
                  <Text style="font(.caption).foregroundStyle(.white.opacity(0.9))">3D Y-axis perspective rotation with spring overshoot &amp; opacity crossfade.</Text>
                </VStack>

                <VStack id="anim-flip-back" flipped="false" alignment="leading" spacing="8" style="padding(18).frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading).background(.linearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).\(animationFlipFaceStyle(isFront: false, flipped: false))">
                  <HStack>
                    <Image systemName="cpu.fill" style="font(.title2).foregroundStyle(.yellow)" />
                    <Text style="font(.headline).bold().foregroundStyle(.white)">GPU COMPOSITED</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.white.opacity(0.8))">BACK · 180°</Text>
                  </HStack>
                  <Spacer />
                  <Text style="font(.caption).foregroundStyle(.white.opacity(0.9))">Single RenderOp attribute diff triggers smooth hardware-accelerated 3D flip.</Text>
                </VStack>
              </ZStack>

              <Divider />

              <HStack>
                <Text style="font(.caption).bold()">iOS 18+ Discrete Symbol Effects</Text>
                <Spacer />
                <Button id="btn-anim-sym-pulse" style="buttonStyle(.bordered).controlSize(.small)">
                  <Text>Trigger Symbols</Text>
                </Button>
              </HStack>

              <HStack spacing="12" style="frame(maxWidth: .infinity)">
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))">
                  <Image id="anim-sym-wiggle" symTick="0" systemName="bell.badge.fill" style="font(.title2).foregroundStyle(.orange).symbolEffect(.wiggle.clockwise, value: symTick)" />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">.wiggle</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))">
                  <Image id="anim-sym-breathe" symTick="0" systemName="lungs.fill" style="font(.title2).foregroundStyle(.pink).symbolEffect(.breathe.pulse, value: symTick)" />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">.breathe</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))">
                  <Image id="anim-sym-rotate" symTick="0" systemName="gearshape.2.fill" style="font(.title2).foregroundStyle(.blue).symbolEffect(.rotate.byLayer, value: symTick)" />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">.rotate</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))">
                  <Image id="anim-sym-varcolor" symTick="0" systemName="wifi" style="font(.title2).foregroundStyle(.green).symbolEffect(.variableColor.iterative.reversing, value: symTick)" />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">.variableColor</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))">
                  <Image id="anim-sym-bounce" symTick="0" systemName="arrow.down.circle.fill" style="font(.title2).foregroundStyle(.purple).symbolEffect(.bounce.down.byLayer, value: symTick)" />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">.bounce</Text>
                </VStack>
              </HStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(16).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))">
              <Label systemImage="rectangle.on.rectangle.angled" style="font(.headline).foregroundStyle(.teal)">
                <Text>6. Interactive Scroll Transitions</Text>
              </Label>
              <Text style="font(.caption).foregroundStyle(.secondary)">Scroll horizontally — each card uses scrollTransition(.interactive, axis: .horizontal) to scale, fade, and blur dynamically.</Text>
              <ScrollView axes="horizontal" showsIndicators="false">
                <HStack spacing="14" style="padding(.vertical, 8).padding(.horizontal, 4)">
        \(scrollCardsXML)
                </HStack>
              </ScrollView>
            </VStack>
          </VStack>
        </ScrollView>
        """
    }()

    // MARK: - watchOS Animations Fixture

    public static let watchAnimationsVML: String = """
    <ScrollView id="watch-animations-scroll">
      <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
        <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.indigo.opacity(0.20), in: .rect(cornerRadius: 14, style: .continuous))">
          <Text style="font(.caption2).bold().foregroundStyle(.indigo)">ODOMETER</Text>
          <Text id="anim-odometer" odometerTick="0" style="font(Font.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(.snappy(duration: 0.35), value: odometerTick)">1,024</Text>
          <HStack spacing="6">
            <Button id="btn-anim-odo-sub" style="buttonStyle(.bordered).controlSize(.mini)">
              <Text>-42</Text>
            </Button>
            <Button id="btn-anim-odo-add" style="buttonStyle(.borderedProminent).controlSize(.mini)">
              <Text>+137</Text>
            </Button>
          </HStack>
        </VStack>

        <VStack spacing="8" style="padding(10).frame(maxWidth: .infinity).background(.purple.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
          <Text style="font(.caption2).bold().foregroundStyle(.purple)">KEYFRAME</Text>
          <ZStack id="anim-kf-jelly" tick="0" style="frame(width: 44, height: 44).background(.linearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 12)).keyframeAnimator(.jellyBounce, trigger: tick)">
            <Image systemName="drop.fill" style="font(.headline).foregroundStyle(.white)" />
          </ZStack>
          <Button id="btn-anim-kf-jelly" style="buttonStyle(.borderedProminent).controlSize(.mini)">
            <Text>Jelly Bounce</Text>
          </Button>
        </VStack>

        <HStack spacing="8" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14, style: .continuous))">
          <Image systemName="heart.fill" style="font(.title3).foregroundStyle(.red).phaseAnimator(.heartbeat)" />
          <Image systemName="paperplane.fill" style="font(.title3).foregroundStyle(.cyan).phaseAnimator(.float)" />
          <Image id="anim-sym-wiggle" symTick="0" systemName="bell.badge.fill" style="font(.title3).foregroundStyle(.orange).symbolEffect(.wiggle.clockwise, value: symTick)" />
        </HStack>
        <Button id="btn-anim-sym-pulse" style="buttonStyle(.bordered).controlSize(.small)">
          <Text style="frame(maxWidth: .infinity)">Pulse Symbols</Text>
        </Button>
      </VStack>
    </ScrollView>
    """

    // MARK: - tvOS Animations Fixture

    public static let tvAnimationsVML: String = """
    <ScrollView id="tv-animations-scroll">
      <VStack alignment="leading" spacing="36" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
        <VStack alignment="leading" spacing="10">
          <Text style="font(.title2).bold()">Animations &amp; Motion</Text>
          <Text style="font(.callout).foregroundStyle(.secondary)">Real SwiftUI KeyframeAnimator, PhaseAnimator loops, numericText odometer, 3D card flips, and iOS 18 symbol effects driven by atomic VML diffs.</Text>
        </VStack>

        <HStack alignment="top" spacing="32">
          <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .topLeading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
            <Text style="font(.headline)">Rolling Numeric Odometer</Text>
            <Text id="anim-odometer" odometerTick="0" style="font(Font.system(size: 86, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(.snappy(duration: 0.4), value: odometerTick)">1,024</Text>
            <HStack spacing="20">
              <Button id="btn-anim-odo-sub" style="buttonStyle(.bordered)">
                <Text>-42</Text>
              </Button>
              <Button id="btn-anim-odo-add" style="buttonStyle(.borderedProminent)">
                <Text>+137</Text>
              </Button>
              <Button id="btn-anim-odo-rand" style="buttonStyle(.bordered)">
                <Text>Jump</Text>
              </Button>
            </HStack>
          </VStack>

          <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .topLeading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
            <Text style="font(.headline)">Multi-Track KeyframeAnimator</Text>
            <HStack spacing="28">
              <ZStack id="anim-kf-jelly" tick="0" style="frame(width: 76, height: 76).background(.linearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18)).keyframeAnimator(.jellyBounce, trigger: tick)">
                <Image systemName="drop.fill" style="font(.title).foregroundStyle(.white)" />
              </ZStack>
              <ZStack id="anim-kf-shake" tick="0" style="frame(width: 76, height: 76).background(.linearGradient(colors: [.red, .orange], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18)).keyframeAnimator(.shakeError, trigger: tick)">
                <Image systemName="lock.fill" style="font(.title).foregroundStyle(.white)" />
              </ZStack>
              <ZStack id="anim-kf-flip" tick="0" style="frame(width: 76, height: 76).background(.linearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18)).keyframeAnimator(.cardFlip3D, trigger: tick)">
                <Image systemName="creditcard.fill" style="font(.title).foregroundStyle(.white)" />
              </ZStack>
              <ZStack id="anim-kf-pop" tick="0" style="frame(width: 76, height: 76).background(.linearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18)).keyframeAnimator(.elasticPop, trigger: tick)">
                <Image systemName="star.fill" style="font(.title).foregroundStyle(.white)" />
              </ZStack>
            </HStack>
            <Button id="btn-anim-kf-all" style="buttonStyle(.borderedProminent)">
              <Label systemImage="sparkles">
                <Text>Fire Keyframes</Text>
              </Label>
            </Button>
          </VStack>
        </HStack>

        <HStack spacing="32" style="padding(32).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
          <VStack spacing="10" style="frame(maxWidth: .infinity)">
            <Image systemName="paperplane.fill" style="font(.largeTitle).foregroundStyle(.cyan).phaseAnimator(.float)" />
            <Text style="font(.caption).bold()">.float</Text>
          </VStack>
          <VStack spacing="10" style="frame(maxWidth: .infinity)">
            <Image systemName="heart.fill" style="font(.largeTitle).foregroundStyle(.red).phaseAnimator(.heartbeat)" />
            <Text style="font(.caption).bold()">.heartbeat</Text>
          </VStack>
          <VStack spacing="10" style="frame(maxWidth: .infinity)">
            <Image systemName="sparkles" style="font(.largeTitle).foregroundStyle(.purple).phaseAnimator(.breatheGlow)" />
            <Text style="font(.caption).bold()">.breatheGlow</Text>
          </VStack>
          <VStack spacing="10" style="frame(maxWidth: .infinity)">
            <Image systemName="cube.fill" style="font(.largeTitle).foregroundStyle(.orange).phaseAnimator(.tilt3D)" />
            <Text style="font(.caption).bold()">.tilt3D</Text>
          </VStack>
        </HStack>
      </VStack>
    </ScrollView>
    """
}
