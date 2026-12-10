/**
 * Case-sensitive SwiftUI VML intrinsic tag constants for idiomatic JSX:
 *
 * ```jsx
 * import { VStack, Text, Button } from 'fyre-react-dom/elements';
 * <VStack spacing="12" style="padding(16)">
 *   <Text style="font(.title).bold()">Hello Fyre</Text>
 * </VStack>
 * ```
 *
 * Because each export is a string literal, React compiles `<VStack />` directly into
 * a host element whose exact `tagName` is `"VStack"` — never lowercased to `"vstack"`.
 */

// Layout & Containers
export const VStack = 'VStack';
export const HStack = 'HStack';
export const ZStack = 'ZStack';
export const LazyVStack = 'LazyVStack';
export const LazyHStack = 'LazyHStack';
export const LazyVGrid = 'LazyVGrid';
export const LazyHGrid = 'LazyHGrid';
export const Grid = 'Grid';
export const GridRow = 'GridRow';
export const ScrollView = 'ScrollView';
export const List = 'List';
export const Form = 'Form';
export const Section = 'Section';
export const Group = 'Group';
export const GroupBox = 'GroupBox';
export const ControlGroup = 'ControlGroup';
export const DisclosureGroup = 'DisclosureGroup';
export const LabeledContent = 'LabeledContent';
export const Spacer = 'Spacer';
export const Divider = 'Divider';
export const ViewThatFits = 'ViewThatFits';
export const Table = 'Table';
export const TableRow = 'TableRow';
export const TableColumn = 'TableColumn';
export const NamespaceContext = 'NamespaceContext';

// Navigation & Toolbars
export const NavigationStack = 'NavigationStack';
export const NavigationSplitView = 'NavigationSplitView';
export const NavigationLink = 'NavigationLink';
export const TabView = 'TabView';
export const Tab = 'Tab';
export const ToolbarItem = 'ToolbarItem';
export const ToolbarItemGroup = 'ToolbarItemGroup';
export const ToolbarTitleMenu = 'ToolbarTitleMenu';
export const ContentUnavailableView = 'ContentUnavailableView';

// Text & Input Controls
export const Text = 'Text';
export const Label = 'Label';
export const TextField = 'TextField';
export const SecureField = 'SecureField';
export const TextEditor = 'TextEditor';
export const Button = 'Button';
export const Toggle = 'Toggle';
export const Slider = 'Slider';
export const Stepper = 'Stepper';
export const Picker = 'Picker';
export const DatePicker = 'DatePicker';
export const MultiDatePicker = 'MultiDatePicker';
export const ColorPicker = 'ColorPicker';
export const Menu = 'Menu';
export const Link = 'Link';
export const ShareLink = 'ShareLink';
export const SharePreview = 'SharePreview';
export const ProgressView = 'ProgressView';
export const Gauge = 'Gauge';

// Images, Shapes & Graphics
export const Image = 'Image';
export const AsyncImage = 'AsyncImage';
export const Color = 'Color';
export const Rectangle = 'Rectangle';
export const RoundedRectangle = 'RoundedRectangle';
export const UnevenRoundedRectangle = 'UnevenRoundedRectangle';
export const Circle = 'Circle';
export const Ellipse = 'Ellipse';
export const Capsule = 'Capsule';
export const LinearGradient = 'LinearGradient';
export const RadialGradient = 'RadialGradient';
export const AngularGradient = 'AngularGradient';
export const EllipticalGradient = 'EllipticalGradient';

/**
 * Helper for custom registered SwiftUI element tags (`engine.registry.registerView("MapCard")`).
 */
export function vmlTag(tagName) {
  if (typeof tagName !== 'string' || tagName.length === 0) {
    throw new TypeError('fyre-react-dom: vmlTag(tagName) requires a non-empty string.');
  }
  return tagName;
}
