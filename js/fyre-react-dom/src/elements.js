/**
 * Case-sensitive SwiftUI VML intrinsic tag constants for idiomatic JSX & React:
 *
 * ```jsx
 * import { VStack, Text, Button, FontFace, GlassEffectContainer } from 'fyre-react-dom/elements';
 * <VStack spacing="12" style="padding(16)">
 *   <FontFace family="Display" src="https://fonts.example.com/Inter-Bold.ttf" weight="bold" />
 *   <Text style="font(.title).bold()">Hello Fyre</Text>
 * </VStack>
 * ```
 *
 * Because each export is an exact PascalCase string literal, React compiles `<VStack />`
 * directly into a host element whose `tagName` is `"VStack"` — never lowercased to
 * `"vstack"` — with zero wrapper-fiber overhead and direct DOM `ref` support.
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
export const HSplitView = 'HSplitView';
export const VSplitView = 'VSplitView';
export const NamespaceContext = 'NamespaceContext';
export const GlassEffectContainer = 'GlassEffectContainer';

// Navigation, Tabs & Toolbars
export const NavigationStack = 'NavigationStack';
export const NavigationSplitView = 'NavigationSplitView';
export const NavigationLink = 'NavigationLink';
export const TabView = 'TabView';
export const Tab = 'Tab';
export const TabSection = 'TabSection';
export const ToolbarItem = 'ToolbarItem';
export const ToolbarItemGroup = 'ToolbarItemGroup';
export const ToolbarTitleMenu = 'ToolbarTitleMenu';
export const ContentUnavailableView = 'ContentUnavailableView';

// Text, Fonts & Input Controls
export const Text = 'Text';
export const Label = 'Label';
export const FontFace = 'FontFace';
export const TextField = 'TextField';
export const SecureField = 'SecureField';
export const TextEditor = 'TextEditor';
export const TextFieldLink = 'TextFieldLink';
export const Button = 'Button';
export const EditButton = 'EditButton';
export const PasteButton = 'PasteButton';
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

// Spatial (visionOS)
export const RealityView = 'RealityView';
export const Model3D = 'Model3D';
export const Box = 'Box';
export const Sphere = 'Sphere';
export const Cylinder = 'Cylinder';
export const Cone = 'Cone';
export const Text3D = 'Text3D';

/** Frozen map of all built-in SwiftUI VML tag strings (`VML_TAGS.VStack === 'VStack'`). */
export const VML_TAGS = Object.freeze({
  VStack,
  HStack,
  ZStack,
  LazyVStack,
  LazyHStack,
  LazyVGrid,
  LazyHGrid,
  Grid,
  GridRow,
  ScrollView,
  List,
  Form,
  Section,
  Group,
  GroupBox,
  ControlGroup,
  DisclosureGroup,
  LabeledContent,
  Spacer,
  Divider,
  ViewThatFits,
  Table,
  TableRow,
  TableColumn,
  HSplitView,
  VSplitView,
  NamespaceContext,
  GlassEffectContainer,
  NavigationStack,
  NavigationSplitView,
  NavigationLink,
  TabView,
  Tab,
  TabSection,
  ToolbarItem,
  ToolbarItemGroup,
  ToolbarTitleMenu,
  ContentUnavailableView,
  Text,
  Label,
  FontFace,
  TextField,
  SecureField,
  TextEditor,
  TextFieldLink,
  Button,
  EditButton,
  PasteButton,
  Toggle,
  Slider,
  Stepper,
  Picker,
  DatePicker,
  MultiDatePicker,
  ColorPicker,
  Menu,
  Link,
  ShareLink,
  SharePreview,
  ProgressView,
  Gauge,
  Image,
  AsyncImage,
  Color,
  Rectangle,
  RoundedRectangle,
  UnevenRoundedRectangle,
  Circle,
  Ellipse,
  Capsule,
  LinearGradient,
  RadialGradient,
  AngularGradient,
  EllipticalGradient,
  RealityView,
  Model3D,
  Box,
  Sphere,
  Cylinder,
  Cone,
  Text3D,
});

/**
 * Helper for custom registered SwiftUI element tags (`engine.registry.registerView("MapCard")`).
 */
export function vmlTag(tagName) {
  if (typeof tagName !== 'string' || tagName.length === 0) {
    throw new TypeError('fyre-react-dom: vmlTag(tagName) requires a non-empty string.');
  }
  return tagName;
}
