import Foundation

extension ShowcaseFixtures {

    // MARK: - Screen 6: Layout, Stacks, Grids & Adaptive

    /// Showcases SwiftUI stack alignment, layered `ZStack` composition, `ViewThatFits`
    /// adaptive switching, 2D `Grid` with spanning rows, adaptive `LazyVGrid`, and a
    /// horizontal `LazyHStack` card carousel.
    public static let layoutAndGridsVML: String = """
    <ScrollView id="layout-scroll">
      <VStack alignment="leading" spacing="20" style="padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)">
        <VStack alignment="leading" spacing="6">
          <Text style="font(.title2).bold().foregroundStyle(.primary)">Stacks, Grids &amp; Adaptive Layout</Text>
          <Text style="font(.subheadline).foregroundStyle(.secondary)">Compose responsive interfaces across iPhone, iPad, and macOS using native SwiftUI layout containers.</Text>
        </VStack>

        <VStack alignment="leading" spacing="14" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack spacing="8">
            <Label systemImage="square.stack.3d.up.fill" style="font(.headline).foregroundStyle(.blue)">
              <Text>HStack, VStack &amp; ZStack</Text>
            </Label>
            <Spacer />
            <Text style="font(.caption2).bold().foregroundStyle(.blue).padding(.horizontal, 8).padding(.vertical, 4).background(.blue.opacity(0.14), in: .capsule)">Layered</Text>
          </HStack>

          <HStack alignment="center" spacing="12">
            <ZStack alignment="bottomTrailing">
              <RoundedRectangle cornerRadius="14" cornerStyle="continuous" style="fill(.linearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 56, height: 56)" />
              <Image systemName="sparkles" style="font(.title3).foregroundStyle(.white).frame(width: 56, height: 56)" />
              <Circle style="fill(.green).frame(width: 14, height: 14)" />
            </ZStack>
            <VStack alignment="leading" spacing="3">
              <Text style="font(.headline)">Fyre Layout Engine</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">ZStack badge overlay paired with HStack &amp; Spacer alignment.</Text>
            </VStack>
            <Spacer />
            <Text style="font(.caption).bold().foregroundStyle(.green).padding(.horizontal, 10).padding(.vertical, 5).background(.green.opacity(0.14), in: .capsule)">Live</Text>
          </HStack>

          <Divider />

          <HStack spacing="8">
            <VStack alignment="leading" spacing="2" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.10), in: .rect(cornerRadius: 10))">
              <Text style="font(.caption2).bold().foregroundStyle(.blue)">Leading</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Aligned start</Text>
            </VStack>
            <VStack alignment="center" spacing="2" style="padding(10).frame(maxWidth: .infinity).background(.mint.opacity(0.12), in: .rect(cornerRadius: 10))">
              <Text style="font(.caption2).bold().foregroundStyle(.mint)">Center</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Balanced axis</Text>
            </VStack>
            <VStack alignment="trailing" spacing="2" style="padding(10).frame(maxWidth: .infinity, alignment: .trailing).background(.purple.opacity(0.12), in: .rect(cornerRadius: 10))">
              <Text style="font(.caption2).bold().foregroundStyle(.purple)">Trailing</Text>
              <Text style="font(.caption2).foregroundStyle(.secondary)">Aligned end</Text>
            </VStack>
          </HStack>
        </VStack>

        <VStack id="layout-view-that-fits" alignment="leading" spacing="12" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <VStack alignment="leading" spacing="3">
            <Label systemImage="arrow.left.and.right.square.fill" style="font(.headline).foregroundStyle(.indigo)">
              <Text>ViewThatFits Adaptive Banner</Text>
            </Label>
            <Text style="font(.caption).foregroundStyle(.secondary)">Renders 3 horizontal status pills on wide viewports and switches to a stacked layout on compact screens.</Text>
          </VStack>

          <ViewThatFits axes="horizontal">
            <HStack spacing="10" style="fixedSize(horizontal: true, vertical: false)">
              <Label systemImage="checkmark.seal.fill" style="font(.caption).bold().foregroundStyle(.green).padding(.horizontal, 12).padding(.vertical, 8).background(.green.opacity(0.14), in: .capsule)">
                <Text>Layout Engine Ready</Text>
              </Label>
              <Label systemImage="rectangle.split.3x1.fill" style="font(.caption).bold().foregroundStyle(.blue).padding(.horizontal, 12).padding(.vertical, 8).background(.blue.opacity(0.14), in: .capsule)">
                <Text>Wide Horizontal Mode</Text>
              </Label>
              <Label systemImage="sparkles" style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 12).padding(.vertical, 8).background(.purple.opacity(0.14), in: .capsule)">
                <Text>Adaptive Fit Active</Text>
              </Label>
            </HStack>

            <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
              <HStack spacing="8" style="padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.14), in: .rect(cornerRadius: 10))">
                <Image systemName="checkmark.seal.fill" style="foregroundStyle(.green)" />
                <Text style="font(.caption).bold().foregroundStyle(.green)">Layout Engine Ready</Text>
                <Spacer />
                <Text style="font(.caption2).foregroundStyle(.secondary)">Compact</Text>
              </HStack>
              <HStack spacing="8" style="padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.14), in: .rect(cornerRadius: 10))">
                <Image systemName="rectangle.split.1x2.fill" style="foregroundStyle(.blue)" />
                <Text style="font(.caption).bold().foregroundStyle(.blue)">Stacked Fallback Mode</Text>
              </HStack>
              <HStack spacing="8" style="padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).background(.purple.opacity(0.14), in: .rect(cornerRadius: 10))">
                <Image systemName="sparkles" style="foregroundStyle(.purple)" />
                <Text style="font(.caption).bold().foregroundStyle(.purple)">Adaptive Fit Active</Text>
              </HStack>
            </VStack>
          </ViewThatFits>
        </VStack>

        <VStack id="layout-grid" alignment="leading" spacing="12" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <Label systemImage="tablecells.fill" style="font(.headline).foregroundStyle(.teal)">
            <Text>2D Grid &amp; Spanning Cells</Text>
          </Label>

          <Grid alignment="leading" horizontalSpacing="14" verticalSpacing="10">
            <GridRow>
              <HStack spacing="8" style="padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(.teal.opacity(0.14), in: .rect(cornerRadius: 8)).gridCellColumns(2)">
                <Image systemName="cpu.fill" style="font(.caption).foregroundStyle(.teal)" />
                <Text style="font(.caption).bold().foregroundStyle(.teal)">Render Pipeline Stages (Spans 2 Columns)</Text>
              </HStack>
            </GridRow>
            <GridRow>
              <Text style="font(.subheadline).bold()">Parse</Text>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">Strict XML to FyreNode tree</Text>
            </GridRow>
            <Divider />
            <GridRow>
              <Text style="font(.subheadline).bold()">Resolve</Text>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">O(1) LRU ModifierParser cache</Text>
            </GridRow>
            <Divider />
            <GridRow>
              <Text style="font(.subheadline).bold()">Commit</Text>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">Atomic @Observable node diffs</Text>
            </GridRow>
            <GridRow>
              <Text style="font(.caption).foregroundStyle(.secondary).padding(.top, 4).gridCellColumns(2)">Footer row spanning both grid columns via gridCellColumns(2).</Text>
            </GridRow>
          </Grid>
        </VStack>

        <VStack id="layout-lazy-vgrid" alignment="leading" spacing="12">
          <VStack alignment="leading" spacing="3">
            <Label systemImage="square.grid.2x2.fill" style="font(.headline).foregroundStyle(.mint)">
              <Text>Adaptive LazyVGrid</Text>
            </Label>
            <Text style="font(.caption).foregroundStyle(.secondary)">columns="adaptive(120)" automatically reflows across 2 to 5 tracks.</Text>
          </VStack>

          <LazyVGrid columns="adaptive(120)" spacing="12">
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.14), in: .rect(cornerRadius: 14))">
              <Image systemName="square.stack.3d.up.fill" style="font(.title2).foregroundStyle(.blue)" />
              <Text style="font(.subheadline).bold()">Stacks</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">H, V &amp; Z axes</Text>
            </VStack>
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.mint.opacity(0.16), in: .rect(cornerRadius: 14))">
              <Image systemName="square.grid.2x2.fill" style="font(.title2).foregroundStyle(.mint)" />
              <Text style="font(.subheadline).bold()">Grids</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">2D &amp; lazy tracks</Text>
            </VStack>
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.14), in: .rect(cornerRadius: 14))">
              <Image systemName="arrow.left.and.right.square.fill" style="font(.title2).foregroundStyle(.indigo)" />
              <Text style="font(.subheadline).bold()">Adaptive</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">ViewThatFits</Text>
            </VStack>
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.14), in: .rect(cornerRadius: 14))">
              <Image systemName="scroll.fill" style="font(.title2).foregroundStyle(.orange)" />
              <Text style="font(.subheadline).bold()">Scroll</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">Live geometry</Text>
            </VStack>
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.purple.opacity(0.14), in: .rect(cornerRadius: 14))">
              <Image systemName="sparkles.rectangle.stack.fill" style="font(.title2).foregroundStyle(.purple)" />
              <Text style="font(.subheadline).bold()">Materials</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">System vibrancy</Text>
            </VStack>
            <VStack alignment="leading" spacing="8" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.pink.opacity(0.14), in: .rect(cornerRadius: 14))">
              <Image systemName="star.square.on.square.fill" style="font(.title2).foregroundStyle(.pink)" />
              <Text style="font(.subheadline).bold()">Symbols</Text>
              <Text style="font(.caption).foregroundStyle(.secondary)">SF vector icons</Text>
            </VStack>
          </LazyVGrid>
        </VStack>

        <VStack id="layout-carousel" alignment="leading" spacing="10">
          <Label systemImage="rectangle.trailinghalf.inset.filled.arrow.trailing" style="font(.headline).foregroundStyle(.orange)">
            <Text>Horizontal LazyHStack Carousel</Text>
          </Label>

          <ScrollView axes="horizontal" showsIndicators="false">
            <LazyHStack spacing="12">
              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="1.circle.fill" style="font(.title3).foregroundStyle(.blue)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 1</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">VStack</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Vertical column with configurable spacing.</Text>
              </VStack>

              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="2.circle.fill" style="font(.title3).foregroundStyle(.mint)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 2</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">HStack</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Horizontal row with baseline alignment.</Text>
              </VStack>

              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="3.circle.fill" style="font(.title3).foregroundStyle(.indigo)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 3</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">ZStack</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Depth-layered cards and badge overlays.</Text>
              </VStack>

              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="4.circle.fill" style="font(.title3).foregroundStyle(.teal)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 4</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">Grid</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Synchronized rows and column spans.</Text>
              </VStack>

              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="5.circle.fill" style="font(.title3).foregroundStyle(.orange)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 5</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">LazyVGrid</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">On-demand tiles with adaptive tracks.</Text>
              </VStack>

              <VStack alignment="leading" spacing="8" style="padding(14).frame(width: 156, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
                <HStack>
                  <Image systemName="6.circle.fill" style="font(.title3).foregroundStyle(.pink)" />
                  <Spacer />
                  <Text style="font(.caption2).foregroundStyle(.secondary)">Card 6</Text>
                </HStack>
                <Text style="font(.subheadline).bold()">ViewThatFits</Text>
                <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Automatic breakpoint layout switching.</Text>
              </VStack>
            </LazyHStack>
          </ScrollView>
        </VStack>
      </VStack>
    </ScrollView>
    """

    // MARK: - Screen 7: Lists, Disclosures, GroupBox & Multi-Column Table

    private struct CollectionCatalogItem {
        let id: String
        let component: String
        let platform: String
        let status: String
        let filterKey: String
        let symbol: String
        let badge: String
        let statusColor: String
    }

    private static let collectionCatalog: [CollectionCatalogItem] = [
        CollectionCatalogItem(
            id: "row-layout",
            component: "Stacks & Grids",
            platform: "iOS / macOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "square.grid.2x2.fill",
            badge: "Ready",
            statusColor: "green"
        ),
        CollectionCatalogItem(
            id: "row-collections",
            component: "List & Disclosure",
            platform: "iOS / macOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "list.bullet.indent",
            badge: "Live",
            statusColor: "green"
        ),
        CollectionCatalogItem(
            id: "row-table",
            component: "Multi-Column Table",
            platform: "iOS / macOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "tablecells.fill",
            badge: "3 cols",
            statusColor: "green"
        ),
        CollectionCatalogItem(
            id: "row-symbols",
            component: "Shapes & SF Symbols",
            platform: "iOS / macOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "sparkles",
            badge: "6 shapes",
            statusColor: "green"
        ),
        CollectionCatalogItem(
            id: "row-charts",
            component: "Swift Charts Bridge",
            platform: "iOS / macOS",
            status: "Up Next",
            filterKey: "next",
            symbol: "chart.xyaxis.line",
            badge: "Next",
            statusColor: "orange"
        ),
        CollectionCatalogItem(
            id: "row-shaders",
            component: "Metal Shader Effects",
            platform: "iOS / macOS",
            status: "Up Next",
            filterKey: "next",
            symbol: "wand.and.stars",
            badge: "Planned",
            statusColor: "orange"
        ),
    ]

    /// Default initial state for the Collections & Table showcase screen.
    public static let collectionsVML: String = collectionsVML(filter: "all", selectedRow: nil)

    /// Returns the catalog item identifiers visible under `filter` (`"all"`, `"shipped"`, or `"next"`).
    public static func collectionItemIDs(forFilter filter: String) -> Set<String> {
        switch filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "shipped":
            return Set(collectionCatalog.filter { $0.filterKey == "shipped" }.map(\.id))
        case "next", "up next", "upnext":
            return Set(collectionCatalog.filter { $0.filterKey == "next" }.map(\.id))
        default:
            return Set(collectionCatalog.map(\.id))
        }
    }

    /// Builds the Collections & Table showcase VML filtered by `"all"`, `"shipped"`, or `"next"`
    /// and reflecting the active `selectedRow` identifier.
    public static func collectionsVML(filter: String, selectedRow: String?) -> String {
        let normalizedFilter: String
        switch filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "shipped":
            normalizedFilter = "shipped"
        case "next", "up next", "upnext":
            normalizedFilter = "next"
        default:
            normalizedFilter = "all"
        }

        let filteredItems: [CollectionCatalogItem]
        if normalizedFilter == "all" {
            filteredItems = collectionCatalog
        } else {
            filteredItems = collectionCatalog.filter { $0.filterKey == normalizedFilter }
        }

        let allStyle = normalizedFilter == "all"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"
        let shippedStyle = normalizedFilter == "shipped"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"
        let nextStyle = normalizedFilter == "next"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"

        let sectionHeader: String
        switch normalizedFilter {
        case "shipped":
            sectionHeader = "Shipped Components (\(filteredItems.count))"
        case "next":
            sectionHeader = "Up Next Roadmap (\(filteredItems.count))"
        default:
            sectionHeader = "All Components (\(filteredItems.count))"
        }

        let cleanSelectedRow = selectedRow?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSelection = (cleanSelectedRow?.isEmpty == false) ? cleanSelectedRow : nil
        let escapedSelectionAttr = xmlEscape(activeSelection ?? "")
        let selectionReadout = activeSelection.map { "Selected: \(xmlEscape($0))" } ?? "Selected: None"

        let listRowsXML = filteredItems.map { item in
            let title = xmlEscape(item.component)
            let badge = xmlEscape(item.badge)
            return """
                    <Label id="col-list-\(item.id)" systemImage="\(item.symbol)" style='badge("\(badge)")'>
                      <Text>\(title)</Text>
                    </Label>
            """
        }.joined(separator: "\n")

        let tableRowsXML = filteredItems.map { item in
            let title = xmlEscape(item.component)
            let platform = xmlEscape(item.platform)
            let status = xmlEscape(item.status)
            return """
                    <TableRow id="\(item.id)">
                      <Label systemImage="\(item.symbol)" style="font(.callout)">
                        <Text>\(title)</Text>
                      </Label>
                      <Text style="font(.caption).foregroundStyle(.secondary)">\(platform)</Text>
                      <Text style="font(.caption).bold().foregroundStyle(.\(item.statusColor))">\(status)</Text>
                    </TableRow>
            """
        }.joined(separator: "\n")

        return """
        <ScrollView id="collections-scroll">
          <VStack alignment="leading" spacing="20" style="padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6">
              <Text style="font(.title2).bold().foregroundStyle(.primary)">Lists, Disclosures &amp; Table</Text>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">Structured collections with live filtering, expandable hierarchies, GroupBox metadata, and selectable tables.</Text>
            </VStack>

            <HStack spacing="8">
              <Button id="btn-col-filter-all" style="\(allStyle)">
                <Text>All</Text>
              </Button>
              <Button id="btn-col-filter-shipped" style="\(shippedStyle)">
                <Text>Shipped</Text>
              </Button>
              <Button id="btn-col-filter-next" style="\(nextStyle)">
                <Text>Up Next</Text>
              </Button>
              <Spacer />
              <Text id="col-filter-count" style="font(.caption).monospacedDigit().foregroundStyle(.secondary)">\(filteredItems.count) shown</Text>
            </HStack>

            <GroupBox title="Architecture Layers">
              <VStack alignment="leading" spacing="8" style="padding(.top, 4)">
                <LabeledContent>
                  <Label template="label" systemImage="arrow.triangle.branch">
                    <Text>Diff Transport</Text>
                  </Label>
                  <Text style="font(.callout).foregroundStyle(.secondary)">FyreBridge RenderOp</Text>
                </LabeledContent>
                <Divider />
                <LabeledContent>
                  <Label template="label" systemImage="shippingbox.fill">
                    <Text>View Registry</Text>
                  </Label>
                  <Text style="font(.callout).foregroundStyle(.secondary)">FyreElementRegistry</Text>
                </LabeledContent>
                <Divider />
                <LabeledContent>
                  <Label template="label" systemImage="bolt.shield.fill">
                    <Text>Style Pipeline</Text>
                  </Label>
                  <Text style="font(.callout).foregroundStyle(.secondary)">LRU ModifierParser</Text>
                </LabeledContent>
              </VStack>
            </GroupBox>

            <VStack alignment="leading" spacing="8" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))">
              <DisclosureGroup id="col-tree-root" isExpanded="true">
                <Label template="label" systemImage="folder.fill" style="font(.headline)">
                  <Text>FyreSwiftUI Modules</Text>
                </Label>
                <VStack alignment="leading" spacing="8" style="padding(.top, 6)">
                  <DisclosureGroup id="col-tree-views" isExpanded="true">
                    <Label template="label" systemImage="rectangle.3.group.fill" style="font(.subheadline).bold()">
                      <Text>Built-in Views</Text>
                    </Label>
                    <VStack alignment="leading" spacing="6" style="padding(.leading, 8).padding(.top, 4)">
                      <Label systemImage="square.stack.3d.up" style="font(.callout).foregroundStyle(.secondary)">
                        <Text>Stacks, Grids &amp; ViewThatFits</Text>
                      </Label>
                      <Label systemImage="list.bullet.rectangle" style="font(.callout).foregroundStyle(.secondary)">
                        <Text>List, Section, GroupBox &amp; Table</Text>
                      </Label>
                      <Label systemImage="sparkles.rectangle.stack" style="font(.callout).foregroundStyle(.secondary)">
                        <Text>Shapes, Color &amp; AsyncImage</Text>
                      </Label>
                    </VStack>
                  </DisclosureGroup>
                  <Divider />
                  <DisclosureGroup id="col-tree-modifiers" isExpanded="false">
                    <Label template="label" systemImage="slider.horizontal.3" style="font(.subheadline).bold()">
                      <Text>Modifier Domains</Text>
                    </Label>
                    <VStack alignment="leading" spacing="6" style="padding(.leading, 8).padding(.top, 4)">
                      <Label systemImage="textformat" style="font(.callout).foregroundStyle(.secondary)">
                        <Text>Text &amp; Image Context Modifiers</Text>
                      </Label>
                      <Label systemImage="circle.dashed" style="font(.callout).foregroundStyle(.secondary)">
                        <Text>Shape Trim, Fill &amp; Stroke Pipeline</Text>
                      </Label>
                    </VStack>
                  </DisclosureGroup>
                </VStack>
              </DisclosureGroup>
            </VStack>

            <VStack alignment="leading" spacing="8">
              <Label systemImage="list.bullet.rectangle.portrait.fill" style="font(.headline).foregroundStyle(.brown)">
                <Text>Grouped List with Badges</Text>
              </Label>
              <List id="col-list" style="listStyle(.insetGrouped).frame(height: 240).clipShape(.rect(cornerRadius: 14))">
                <Section>
                  <Text template="header" style="font(.caption).foregroundStyle(.secondary)">\(sectionHeader)</Text>
        \(listRowsXML)
                </Section>
              </List>
            </VStack>

            <VStack alignment="leading" spacing="10" style="padding(14).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
              <HStack spacing="8">
                <Label systemImage="tablecells.fill" style="font(.headline)">
                  <Text>Component Table</Text>
                </Label>
                <Spacer />
                <Text id="col-table-selection" style="font(.caption).monospacedDigit().foregroundStyle(.blue).padding(.horizontal, 10).padding(.vertical, 4).background(.blue.opacity(0.12), in: .capsule)">\(selectionReadout)</Text>
              </HStack>
              <Text style="font(.caption).foregroundStyle(.secondary)">Select a row to synchronize Table selection state across iOS and macOS.</Text>
              <Table id="col-table" selection="\(escapedSelectionAttr)" style="frame(minHeight: 200, idealHeight: 230).clipShape(.rect(cornerRadius: 10))">
                <TableColumn title="Component" />
                <TableColumn title="Platform" />
                <TableColumn title="Status" />
        \(tableRowsXML)
              </Table>
            </VStack>
          </VStack>
        </ScrollView>
        """
    }

    private static func xmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
