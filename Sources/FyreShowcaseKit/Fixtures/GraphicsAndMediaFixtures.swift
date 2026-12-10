import Foundation

extension ShowcaseFixtures {

    // MARK: - Screen 8: Shapes, Colors, Materials & Visual Effects

    /// Showcases all 6 built-in SwiftUI `Shape` primitives, an interactive trim progress ring,
    /// a live visual effects playground (rotation, opacity, blur + reset), `Color` swatches
    /// across named/hex/RGB/HSB formats, and layered system materials.
    public static let graphicsAndEffectsVML: String = """
    <ScrollView id="graphics-scroll">
      <VStack alignment="leading" spacing="20" style="padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)">
        <VStack alignment="leading" spacing="6">
          <Text style="font(.title2).bold().foregroundStyle(.primary)">Shapes, Colors &amp; Effects</Text>
          <Text style="font(.subheadline).foregroundStyle(.secondary)">Vector shape primitives, live trim &amp; transform pipelines, multi-space colors, and frosted system materials.</Text>
        </VStack>

        <VStack alignment="leading" spacing="12">
          <Label systemImage="square.on.circle.fill" style="font(.headline).foregroundStyle(.pink)">
            <Text>Built-in Shape Primitives</Text>
          </Label>

          <LazyVGrid columns="adaptive(96)" spacing="12">
            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <Circle style="fill(.blue).frame(width: 48, height: 48)" />
              </ZStack>
              <Text style="font(.caption).bold()">Circle</Text>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <Capsule cornerStyle="continuous" style="fill(.mint).frame(width: 64, height: 32)" />
              </ZStack>
              <Text style="font(.caption).bold()">Capsule</Text>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <Ellipse style="stroke(.purple, lineWidth: 4).frame(width: 64, height: 40)" />
              </ZStack>
              <Text style="font(.caption).bold()">Ellipse</Text>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <Rectangle style="fill(.orange).frame(width: 48, height: 48)" />
              </ZStack>
              <Text style="font(.caption).bold()">Rectangle</Text>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <RoundedRectangle cornerRadius="14" cornerStyle="continuous" style="fill(.linearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 54, height: 48)" />
              </ZStack>
              <Text style="font(.caption).bold()">RoundedRect</Text>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity, minHeight: 104).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <ZStack style="frame(height: 54)">
                <UnevenRoundedRectangle topLeadingRadius="20" bottomTrailingRadius="20" topTrailingRadius="4" bottomLeadingRadius="4" cornerStyle="continuous" style="stroke(.indigo, lineWidth: 4).frame(width: 54, height: 48)" />
              </ZStack>
              <Text style="font(.caption).bold()">UnevenRect</Text>
            </VStack>
          </LazyVGrid>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack spacing="8">
            <Label systemImage="circle.dashed" style="font(.headline).foregroundStyle(.blue)">
              <Text>Interactive Trim Progress Ring</Text>
            </Label>
            <Spacer />
            <Text style="font(.caption2).foregroundStyle(.secondary)">trim + stroke</Text>
          </HStack>

          <VStack spacing="12" style="frame(maxWidth: .infinity)">
            <ZStack>
              <Circle style="stroke(.gray.opacity(0.22), lineWidth: 10).frame(width: 110, height: 110)" />
              <Circle id="gfx-trim-ring" style="trim(from: 0, to: 0.72).stroke(.blue, lineWidth: 10).rotationEffect(.degrees(-90)).frame(width: 110, height: 110)" />
              <Text id="gfx-trim-label" style="font(.title3).bold().monospacedDigit()">72%</Text>
            </ZStack>

            <Slider id="gfx-trim-slider" value="72" lowerBound="0" upperBound="100">
              <Text>Trim Progress</Text>
            </Slider>
          </VStack>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack spacing="8">
            <Label systemImage="wand.and.stars" style="font(.headline).foregroundStyle(.purple)">
              <Text>Visual Effects Playground</Text>
            </Label>
            <Spacer />
            <Button id="btn-gfx-reset" style="buttonStyle(.bordered).controlSize(.small)">
              <Label systemImage="arrow.counterclockwise">
                <Text>Reset</Text>
              </Label>
            </Button>
          </HStack>

          <ZStack style="frame(maxWidth: .infinity, minHeight: 152).padding(.vertical, 8)">
            <VStack id="gfx-fx-card" spacing="6" style="padding(18).frame(maxWidth: 240).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).foregroundStyle(.white).shadow(radius: 8, y: 4).rotationEffect(.degrees(0)).opacity(1.0).blur(radius: 0)">
              <Image systemName="sparkles" style="font(.title2).foregroundStyle(.white)" />
              <Text style="font(.headline).foregroundStyle(.white)">Live Effect Preview</Text>
              <Text style="font(.caption).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)">Adjust rotation, opacity &amp; blur below.</Text>
            </VStack>
          </ZStack>

          <VStack alignment="leading" spacing="10">
            <VStack alignment="leading" spacing="4">
              <HStack>
                <Text style="font(.caption).bold()">Rotation</Text>
                <Spacer />
                <Text id="gfx-rotation-val" style="font(.caption).monospacedDigit().foregroundStyle(.secondary)">0°</Text>
              </HStack>
              <Slider id="gfx-rotation-slider" value="0" lowerBound="-180" upperBound="180">
                <Text>Rotation</Text>
              </Slider>
            </VStack>

            <VStack alignment="leading" spacing="4">
              <HStack>
                <Text style="font(.caption).bold()">Opacity</Text>
                <Spacer />
                <Text id="gfx-opacity-val" style="font(.caption).monospacedDigit().foregroundStyle(.secondary)">100%</Text>
              </HStack>
              <Slider id="gfx-opacity-slider" value="100" lowerBound="10" upperBound="100">
                <Text>Opacity</Text>
              </Slider>
            </VStack>

            <VStack alignment="leading" spacing="4">
              <HStack>
                <Text style="font(.caption).bold()">Blur Radius</Text>
                <Spacer />
                <Text id="gfx-blur-val" style="font(.caption).monospacedDigit().foregroundStyle(.secondary)">0.0 pt</Text>
              </HStack>
              <Slider id="gfx-blur-slider" value="0" lowerBound="0" upperBound="12">
                <Text>Blur Radius</Text>
              </Slider>
            </VStack>
          </VStack>
        </VStack>

        <VStack alignment="leading" spacing="12">
          <Label systemImage="paintpalette.fill" style="font(.headline).foregroundStyle(.orange)">
            <Text>Color Swatches</Text>
          </Label>

          <LazyVGrid columns="adaptive(96)" spacing="10">
            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color name="blue" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">System Blue</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Named</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color name="mint" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">System Mint</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Named</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color name="#FF6B6B" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">#FF6B6B</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">CSS Hex</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color red="0.18" green="0.62" blue="0.96" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">0.18, 0.62, 0.96</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">RGB sRGB</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color hue="0.78" saturation="0.72" brightness="0.92" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">H 0.78 S 0.72</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">HSB Model</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))">
              <Color red="0.98" green="0.45" blue="0.15" colorSpace="displayP3" style="frame(height: 40).clipShape(.rect(cornerRadius: 8))" />
              <Text style="font(.caption).bold()">Display P3</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Wide Gamut</Text>
            </VStack>
          </LazyVGrid>
        </VStack>

        <VStack alignment="leading" spacing="12">
          <Label systemImage="sparkles.rectangle.stack.fill" style="font(.headline).foregroundStyle(.cyan)">
            <Text>System Materials</Text>
          </Label>

          <ZStack style="clipShape(.rect(cornerRadius: 18))">
            <RoundedRectangle cornerRadius="18" cornerStyle="continuous" style="fill(.linearGradient(colors: [.blue, .purple, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))" />
            <HStack spacing="24">
              <Circle style="fill(.cyan.opacity(0.75)).frame(width: 72, height: 72)" />
              <Circle style="fill(.yellow.opacity(0.8)).frame(width: 84, height: 84)" />
              <Circle style="fill(.mint.opacity(0.75)).frame(width: 68, height: 68)" />
            </HStack>
            <LazyVGrid columns="adaptive(120)" spacing="10" style="padding(14)">
              <VStack spacing="4" style="padding(12).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 12))">
                <Text style="font(.subheadline).bold()">Ultra Thin</Text>
                <Text style="font(.caption2).foregroundStyle(.secondary)">.ultraThinMaterial</Text>
              </VStack>
              <VStack spacing="4" style="padding(12).frame(maxWidth: .infinity).background(.thinMaterial, in: .rect(cornerRadius: 12))">
                <Text style="font(.subheadline).bold()">Thin</Text>
                <Text style="font(.caption2).foregroundStyle(.secondary)">.thinMaterial</Text>
              </VStack>
              <VStack spacing="4" style="padding(12).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 12))">
                <Text style="font(.subheadline).bold()">Regular</Text>
                <Text style="font(.caption2).foregroundStyle(.secondary)">.regularMaterial</Text>
              </VStack>
              <VStack spacing="4" style="padding(12).frame(maxWidth: .infinity).background(.thickMaterial, in: .rect(cornerRadius: 12))">
                <Text style="font(.subheadline).bold()">Thick</Text>
                <Text style="font(.caption2).foregroundStyle(.secondary)">.thickMaterial</Text>
              </VStack>
            </LazyVGrid>
          </ZStack>
        </VStack>
      </VStack>
    </ScrollView>
    """

    // MARK: - Screen 9: Images, SF Symbols & AsyncImage

    /// Showcases SF Symbol rendering modes, variants, image scales, live variable-value
    /// symbol modulation, and `AsyncImage` phase templates (`phase.empty`, `phase.success`, `phase.failure`).
    public static let imagesAndSymbolsVML: String = """
    <ScrollView id="media-scroll">
      <VStack alignment="leading" spacing="20" style="padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)">
        <VStack alignment="leading" spacing="6">
          <Text style="font(.title2).bold().foregroundStyle(.primary)">Images &amp; SF Symbols</Text>
          <Text style="font(.subheadline).foregroundStyle(.secondary)">Rendering modes, symbol variants, scale tokens, live variable-value modulation, and AsyncImage phase templates.</Text>
        </VStack>

        <VStack alignment="leading" spacing="12">
          <Label systemImage="paintpalette.fill" style="font(.headline).foregroundStyle(.orange)">
            <Text>SF Symbol Rendering Modes</Text>
          </Label>

          <LazyVGrid columns="adaptive(130)" spacing="12">
            <VStack spacing="8" style="padding(14).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Image systemName="cloud.sun.rain.fill" style="font(.largeTitle).symbolRenderingMode(.monochrome).foregroundStyle(.blue)" />
              <Text style="font(.subheadline).bold()">Monochrome</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">.monochrome</Text>
            </VStack>

            <VStack spacing="8" style="padding(14).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Image systemName="cloud.sun.rain.fill" style="font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(.indigo)" />
              <Text style="font(.subheadline).bold()">Hierarchical</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">.hierarchical</Text>
            </VStack>

            <VStack spacing="8" style="padding(14).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Image systemName="cloud.sun.rain.fill" style="font(.largeTitle).symbolRenderingMode(.palette).foregroundStyle(.blue, .orange, .cyan)" />
              <Text style="font(.subheadline).bold()">Palette</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">.palette</Text>
            </VStack>

            <VStack spacing="8" style="padding(14).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Image systemName="cloud.sun.rain.fill" style="font(.largeTitle).symbolRenderingMode(.multicolor)" />
              <Text style="font(.subheadline).bold()">Multicolor</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">.multicolor</Text>
            </VStack>
          </LazyVGrid>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <Label systemImage="star.square.on.square" style="font(.headline).foregroundStyle(.blue)">
            <Text>Symbol Variants &amp; Image Scales</Text>
          </Label>

          <VStack alignment="leading" spacing="8">
            <Text style="font(.caption).bold().foregroundStyle(.secondary)">symbolVariant(...)</Text>
            <HStack spacing="8">
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))">
                <Image systemName="star" style="font(.title2).symbolVariant(.fill).foregroundStyle(.orange)" />
                <Text style="font(.caption2).bold()">.fill</Text>
              </VStack>
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.blue.opacity(0.12), in: .rect(cornerRadius: 10))">
                <Image systemName="star" style="font(.title2).symbolVariant(.circle).foregroundStyle(.blue)" />
                <Text style="font(.caption2).bold()">.circle</Text>
              </VStack>
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.purple.opacity(0.12), in: .rect(cornerRadius: 10))">
                <Image systemName="star" style="font(.title2).symbolVariant(.square).foregroundStyle(.purple)" />
                <Text style="font(.caption2).bold()">.square</Text>
              </VStack>
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.pink.opacity(0.12), in: .rect(cornerRadius: 10))">
                <Image systemName="bell" style="font(.title2).symbolVariant(.slash).foregroundStyle(.pink)" />
                <Text style="font(.caption2).bold()">.slash</Text>
              </VStack>
            </HStack>
          </VStack>

          <Divider />

          <VStack alignment="leading" spacing="8">
            <Text style="font(.caption).bold().foregroundStyle(.secondary)">imageScale(...)</Text>
            <HStack spacing="10">
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))">
                <Image systemName="sparkles" style="font(.title3).imageScale(.small).foregroundStyle(.teal)" />
                <Text style="font(.caption2).bold()">.small</Text>
              </VStack>
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))">
                <Image systemName="sparkles" style="font(.title3).imageScale(.medium).foregroundStyle(.teal)" />
                <Text style="font(.caption2).bold()">.medium</Text>
              </VStack>
              <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))">
                <Image systemName="sparkles" style="font(.title3).imageScale(.large).foregroundStyle(.teal)" />
                <Text style="font(.caption2).bold()">.large</Text>
              </VStack>
            </HStack>
          </VStack>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack spacing="8">
            <Label systemImage="waveform" style="font(.headline).foregroundStyle(.green)">
              <Text>Interactive Variable-Value Symbols</Text>
            </Label>
            <Spacer />
            <Text id="media-var-label" style="font(.headline).monospacedDigit().foregroundStyle(.blue)">65%</Text>
          </HStack>

          <LazyVGrid columns="adaptive(74)" spacing="10">
            <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.blue.opacity(0.10), in: .rect(cornerRadius: 12))">
              <Image id="media-sym-wifi" systemName="wifi" variableValue="0.65" style="font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(.blue)" />
              <Text style="font(.caption2).foregroundStyle(.secondary)">Wi-Fi</Text>
            </VStack>

            <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.green.opacity(0.10), in: .rect(cornerRadius: 12))">
              <Image id="media-sym-speaker" systemName="speaker.wave.3.fill" variableValue="0.65" style="font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(.green)" />
              <Text style="font(.caption2).foregroundStyle(.secondary)">Audio</Text>
            </VStack>

            <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.orange.opacity(0.10), in: .rect(cornerRadius: 12))">
              <Image id="media-sym-chart" systemName="chart.bar.fill" variableValue="0.65" style="font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(.orange)" />
              <Text style="font(.caption2).foregroundStyle(.secondary)">Signal</Text>
            </VStack>

            <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.purple.opacity(0.10), in: .rect(cornerRadius: 12))">
              <Image id="media-sym-cellular" systemName="cellularbars" variableValue="0.65" style="font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(.purple)" />
              <Text style="font(.caption2).foregroundStyle(.secondary)">Cellular</Text>
            </VStack>
          </LazyVGrid>

          <Slider id="media-var-slider" value="65" lowerBound="0" upperBound="100">
            <Text>Variable Symbol Value</Text>
          </Slider>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack spacing="8">
            <Label systemImage="photo.on.rectangle.angled" style="font(.headline).foregroundStyle(.indigo)">
              <Text>AsyncImage Phase Templates</Text>
            </Label>
            <Spacer />
            <Button id="btn-media-load-async" style="buttonStyle(.bordered).controlSize(.small)">
              <Label systemImage="arrow.down.circle">
                <Text id="btn-media-load-async-label">Load Image</Text>
              </Label>
            </Button>
          </HStack>

          <Text style="font(.caption).foregroundStyle(.secondary)">Demonstrates declarative phase.empty, phase.success, and resilient phase.failure fallbacks safe for offline testing.</Text>

          <LazyVGrid columns="adaptive(150)" spacing="12">
            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Text style="font(.caption).bold().foregroundStyle(.secondary)">phase.empty &amp; phase.success</Text>
              <AsyncImage id="media-async-live" url="">
                <VStack template="phase.empty" spacing="6" style="frame(width: 120, height: 80).background(.blue.opacity(0.10), in: .rect(cornerRadius: 12))">
                  <ProgressView />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Waiting...</Text>
                </VStack>
                <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 120, height: 80).clipShape(.rect(cornerRadius: 12))" />
                <VStack template="phase.failure" spacing="6" style="padding(8).frame(width: 120, height: 80).background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))">
                  <Image systemName="wifi.exclamationmark" style="font(.title3).foregroundStyle(.orange)" />
                  <Text style="font(.caption2).bold().foregroundStyle(.orange)">Offline Fallback</Text>
                </VStack>
              </AsyncImage>
            </VStack>

            <VStack spacing="8" style="padding(12).frame(maxWidth: .infinity).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <Text style="font(.caption).bold().foregroundStyle(.secondary)">phase.failure Fallback</Text>
              <AsyncImage id="media-async-fallback" url="https://127.0.0.1:1/fyre-demo-fallback.png">
                <VStack template="phase.empty" spacing="6" style="frame(width: 120, height: 80).background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))">
                  <ProgressView />
                </VStack>
                <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 120, height: 80).clipShape(.rect(cornerRadius: 12))" />
                <VStack template="phase.failure" spacing="6" style="padding(8).frame(width: 120, height: 80).background(.red.opacity(0.10), in: .rect(cornerRadius: 12))">
                  <Image systemName="photo.badge.exclamationmark" style="font(.title3).foregroundStyle(.red)" />
                  <Text style="font(.caption2).bold().foregroundStyle(.red)">Graceful Fallback</Text>
                </VStack>
              </AsyncImage>
            </VStack>
          </LazyVGrid>
        </VStack>
      </VStack>
    </ScrollView>
    """
}
