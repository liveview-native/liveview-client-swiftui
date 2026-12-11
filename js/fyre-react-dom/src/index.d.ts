// Canonical TypeScript definitions for fyre-react-dom (zero external @types/react dependency).

export const VML_NS: 'https://fyre.dev/vml';
export const VML_MEDIA_TYPE: 'text/swiftui+vml';

export const VML_ELEMENT_TYPE: unique symbol;
export const VML_TRANSITIONAL_ELEMENT_TYPE: unique symbol;
export const VML_PORTAL_TYPE: unique symbol;
export const VML_TAG_SYMBOL: unique symbol;
export const Fragment: unique symbol;

export type VMLKey = string | number;

export type VMLRefObject<T = VMLElementNode> = {
  current: T | null;
};

export type VMLRefCallback<T = VMLElementNode> = (instance: T | null) => void;
export type VMLRef<T = VMLElementNode> = VMLRefObject<T> | VMLRefCallback<T> | null | undefined;

export type VMLModifierInput =
  | string
  | false
  | null
  | undefined
  | readonly VMLModifierInput[];

export type VMLStyleProp = string | readonly VMLModifierInput[] | false | null | undefined;

export interface VMLEvent<T = VMLElementNode> {
  readonly type: string;
  readonly target: T;
  readonly currentTarget?: T;
  readonly detail?: unknown;
  preventDefault?: () => void;
  stopPropagation?: () => void;
}

export type VMLEventHandler<T = VMLElementNode> = (event: VMLEvent<T>) => void;

export interface VMLElementNode {
  readonly nodeType: number;
  readonly tagName: string;
  readonly localName?: string;
  readonly namespaceURI?: string | null;
  readonly ownerDocument: VMLDocumentNode | null;
  readonly parentNode: VMLDomNode | null;
  readonly childNodes: readonly VMLDomNode[];
  readonly firstChild: VMLDomNode | null;
  value?: string;
  checked?: boolean;
  setAttribute(name: string, value: string): void;
  getAttribute(name: string): string | null;
  removeAttribute(name: string): void;
  hasAttribute(name: string): boolean;
  addEventListener(type: string, listener: VMLEventHandler, capture?: boolean): void;
  removeEventListener(type: string, listener: VMLEventHandler, capture?: boolean): void;
  appendChild<N extends VMLDomNode>(child: N): N;
  insertBefore<N extends VMLDomNode>(child: N, beforeChild: VMLDomNode | null): N;
  removeChild<N extends VMLDomNode>(child: N): N;
  focus?: () => void;
}

export interface VMLTextNode {
  readonly nodeType: 3;
  nodeValue: string;
  readonly ownerDocument: VMLDocumentNode | null;
  readonly parentNode: VMLDomNode | null;
}

export type VMLDomNode = VMLElementNode | VMLTextNode | VMLDocumentNode;

export interface VMLDocumentNode {
  readonly nodeType: 9;
  createElement(tagName: string): VMLElementNode;
  createElementNS?(namespaceURI: string | null, qualifiedName: string): VMLElementNode;
  createTextNode(text: string): VMLTextNode;
}

export interface VMLElement<
  T extends string | VMLFunctionComponent<any> | typeof Fragment = any,
  P = Record<string, any>,
> {
  readonly $$typeof: symbol;
  readonly type: T;
  readonly key: string | null;
  readonly ref: VMLRef;
  readonly props: P;
}

export interface VMLPortal {
  readonly $$typeof: symbol;
  readonly key: string | null;
  readonly children: VMLNode;
  readonly containerInfo: VMLElementNode;
}

export type VMLNode =
  | VMLElement
  | VMLPortal
  | string
  | number
  | boolean
  | null
  | undefined
  | readonly VMLNode[];

export type VMLFunctionComponent<P = Record<string, any>> = (props: P) => VMLNode;

/** Common props shared by all SwiftUI VML elements. */
export interface VMLBaseProps {
  key?: VMLKey;
  ref?: VMLRef;
  id?: string;
  className?: string;
  htmlFor?: string;
  /** SwiftUI modifier chain string (e.g. `style="padding(16).foregroundStyle(.blue)"`) or array of modifier strings. */
  style?: VMLStyleProp;
  /** Named SwiftUI view slot (e.g. `template="label"`, `template="header"`, `template="destination"`). */
  template?: string;
  disabled?: boolean;
  hidden?: boolean;
  navigationTitle?: string;
  scrollDisabled?: boolean;
  children?: VMLNode;

  // Standard DOM & VML events
  onClick?: VMLEventHandler;
  onClickCapture?: VMLEventHandler;
  onPress?: VMLEventHandler;
  onDoubleClick?: VMLEventHandler;
  onChange?: VMLEventHandler;
  onInput?: VMLEventHandler;
  onSubmit?: VMLEventHandler;
  onReset?: VMLEventHandler;
  onFocus?: VMLEventHandler;
  onBlur?: VMLEventHandler;
  onRefresh?: VMLEventHandler;
  onLoad?: VMLEventHandler;
  onError?: VMLEventHandler;
  onAppear?: VMLEventHandler;
  onDisappear?: VMLEventHandler;
  onKeyDown?: VMLEventHandler;
  onKeyUp?: VMLEventHandler;
  onScroll?: VMLEventHandler;

  // Arbitrary camelCase VML attributes, ARIA attributes, and custom NodeBinding events (`onShowSheetChanged`).
  [attribute: string]: unknown;
}

export interface VMLStackProps extends VMLBaseProps {
  alignment?: string;
  spacing?: number | string;
}

export interface VMLScrollViewProps extends VMLBaseProps {
  axes?: 'vertical' | 'horizontal' | string;
  showsIndicators?: boolean;
}

export interface VMLTextProps extends VMLBaseProps {
  dateStyle?: 'time' | 'date' | 'relative' | 'offset' | 'timer' | string;
  format?: string;
  verbatim?: string;
}

export interface VMLButtonProps extends VMLBaseProps {
  role?: 'destructive' | 'cancel' | string;
}

export interface VMLTextFieldProps extends VMLBaseProps {
  value?: string;
  text?: string;
  prompt?: string;
  placeholder?: string;
  axis?: 'horizontal' | 'vertical' | string;
  autocorrectionDisabled?: boolean;
  autoFocus?: boolean;
}

export interface VMLToggleProps extends VMLBaseProps {
  isOn?: boolean;
  checked?: boolean;
}

export interface VMLSliderProps extends VMLBaseProps {
  value?: number | string;
  min?: number | string;
  max?: number | string;
  lowerBound?: number | string;
  upperBound?: number | string;
  step?: number | string;
}

export interface VMLImageProps extends VMLBaseProps {
  systemName?: string;
  name?: string;
  src?: string;
  variableValue?: number | string;
}

export interface VMLAsyncImageProps extends VMLBaseProps {
  url?: string;
  src?: string;
  scale?: number | string;
}

export interface VMLFontFaceProps extends VMLBaseProps {
  family: string;
  src: string;
  weight?: number | string;
  fontStyle?: 'normal' | 'italic' | 'oblique' | string;
  display?: 'auto' | 'block' | 'swap' | 'fallback' | 'optional' | string;
}

export interface VMLRoundedRectangleProps extends VMLBaseProps {
  cornerRadius?: number | string;
}

export interface VMLNavigationLinkProps extends VMLBaseProps {
  destination?: string;
  href?: string;
}

export interface VMLTabViewProps extends VMLBaseProps {
  selection?: string;
}

export interface VMLTabProps extends VMLBaseProps {
  value?: string;
  role?: 'search' | string;
  systemImage?: string;
}

export interface VMLTabSectionProps extends VMLBaseProps {
  header?: string;
}

export interface VMLGlassEffectContainerProps extends VMLBaseProps {
  spacing?: number | string;
}

export interface VMLRealityViewProps extends VMLBaseProps {
  src?: string;
}

/**
 * Typed PascalCase VML intrinsic tag token: assignable to its exact tag string literal
 * (for `React.createElement(VStack, ...)` and `vml(VStack, ...)`) AND usable directly
 * as a JSX component tag (`<VStack spacing={12} style="padding(16)" />`).
 */
export type VMLIntrinsicTag<Tag extends string, Props extends VMLBaseProps = VMLBaseProps> =
  Tag & ((props: Props) => VMLElement<Tag, Props>);

// Layout & Containers
export const VStack: VMLIntrinsicTag<'VStack', VMLStackProps>;
export const HStack: VMLIntrinsicTag<'HStack', VMLStackProps>;
export const ZStack: VMLIntrinsicTag<'ZStack', VMLStackProps>;
export const LazyVStack: VMLIntrinsicTag<'LazyVStack', VMLStackProps>;
export const LazyHStack: VMLIntrinsicTag<'LazyHStack', VMLStackProps>;
export const LazyVGrid: VMLIntrinsicTag<'LazyVGrid', VMLBaseProps>;
export const LazyHGrid: VMLIntrinsicTag<'LazyHGrid', VMLBaseProps>;
export const Grid: VMLIntrinsicTag<'Grid', VMLBaseProps>;
export const GridRow: VMLIntrinsicTag<'GridRow', VMLBaseProps>;
export const ScrollView: VMLIntrinsicTag<'ScrollView', VMLScrollViewProps>;
export const List: VMLIntrinsicTag<'List', VMLBaseProps>;
export const Form: VMLIntrinsicTag<'Form', VMLBaseProps>;
export const Section: VMLIntrinsicTag<'Section', VMLBaseProps>;
export const Group: VMLIntrinsicTag<'Group', VMLBaseProps>;
export const GroupBox: VMLIntrinsicTag<'GroupBox', VMLBaseProps>;
export const ControlGroup: VMLIntrinsicTag<'ControlGroup', VMLBaseProps>;
export const DisclosureGroup: VMLIntrinsicTag<'DisclosureGroup', VMLBaseProps>;
export const LabeledContent: VMLIntrinsicTag<'LabeledContent', VMLBaseProps>;
export const Spacer: VMLIntrinsicTag<'Spacer', VMLBaseProps>;
export const Divider: VMLIntrinsicTag<'Divider', VMLBaseProps>;
export const ViewThatFits: VMLIntrinsicTag<'ViewThatFits', VMLBaseProps>;
export const Table: VMLIntrinsicTag<'Table', VMLBaseProps>;
export const TableRow: VMLIntrinsicTag<'TableRow', VMLBaseProps>;
export const TableColumn: VMLIntrinsicTag<'TableColumn', VMLBaseProps>;
export const HSplitView: VMLIntrinsicTag<'HSplitView', VMLBaseProps>;
export const VSplitView: VMLIntrinsicTag<'VSplitView', VMLBaseProps>;
export const NamespaceContext: VMLIntrinsicTag<'NamespaceContext', VMLBaseProps>;
export const GlassEffectContainer: VMLIntrinsicTag<'GlassEffectContainer', VMLGlassEffectContainerProps>;

// Navigation, Tabs & Toolbars
export const NavigationStack: VMLIntrinsicTag<'NavigationStack', VMLBaseProps>;
export const NavigationSplitView: VMLIntrinsicTag<'NavigationSplitView', VMLBaseProps>;
export const NavigationLink: VMLIntrinsicTag<'NavigationLink', VMLNavigationLinkProps>;
export const TabView: VMLIntrinsicTag<'TabView', VMLTabViewProps>;
export const Tab: VMLIntrinsicTag<'Tab', VMLTabProps>;
export const TabSection: VMLIntrinsicTag<'TabSection', VMLTabSectionProps>;
export const ToolbarItem: VMLIntrinsicTag<'ToolbarItem', VMLBaseProps>;
export const ToolbarItemGroup: VMLIntrinsicTag<'ToolbarItemGroup', VMLBaseProps>;
export const ToolbarTitleMenu: VMLIntrinsicTag<'ToolbarTitleMenu', VMLBaseProps>;
export const ContentUnavailableView: VMLIntrinsicTag<'ContentUnavailableView', VMLBaseProps>;

// Text, Fonts & Input Controls
export const Text: VMLIntrinsicTag<'Text', VMLTextProps>;
export const Label: VMLIntrinsicTag<'Label', VMLBaseProps>;
export const FontFace: VMLIntrinsicTag<'FontFace', VMLFontFaceProps>;
export const TextField: VMLIntrinsicTag<'TextField', VMLTextFieldProps>;
export const SecureField: VMLIntrinsicTag<'SecureField', VMLTextFieldProps>;
export const TextEditor: VMLIntrinsicTag<'TextEditor', VMLTextFieldProps>;
export const TextFieldLink: VMLIntrinsicTag<'TextFieldLink', VMLBaseProps>;
export const Button: VMLIntrinsicTag<'Button', VMLButtonProps>;
export const EditButton: VMLIntrinsicTag<'EditButton', VMLBaseProps>;
export const PasteButton: VMLIntrinsicTag<'PasteButton', VMLBaseProps>;
export const Toggle: VMLIntrinsicTag<'Toggle', VMLToggleProps>;
export const Slider: VMLIntrinsicTag<'Slider', VMLSliderProps>;
export const Stepper: VMLIntrinsicTag<'Stepper', VMLSliderProps>;
export const Picker: VMLIntrinsicTag<'Picker', VMLBaseProps>;
export const DatePicker: VMLIntrinsicTag<'DatePicker', VMLBaseProps>;
export const MultiDatePicker: VMLIntrinsicTag<'MultiDatePicker', VMLBaseProps>;
export const ColorPicker: VMLIntrinsicTag<'ColorPicker', VMLBaseProps>;
export const Menu: VMLIntrinsicTag<'Menu', VMLBaseProps>;
export const Link: VMLIntrinsicTag<'Link', VMLBaseProps>;
export const ShareLink: VMLIntrinsicTag<'ShareLink', VMLBaseProps>;
export const SharePreview: VMLIntrinsicTag<'SharePreview', VMLBaseProps>;
export const ProgressView: VMLIntrinsicTag<'ProgressView', VMLBaseProps>;
export const Gauge: VMLIntrinsicTag<'Gauge', VMLBaseProps>;

// Images, Shapes & Graphics
export const Image: VMLIntrinsicTag<'Image', VMLImageProps>;
export const AsyncImage: VMLIntrinsicTag<'AsyncImage', VMLAsyncImageProps>;
export const Color: VMLIntrinsicTag<'Color', VMLBaseProps>;
export const Rectangle: VMLIntrinsicTag<'Rectangle', VMLBaseProps>;
export const RoundedRectangle: VMLIntrinsicTag<'RoundedRectangle', VMLRoundedRectangleProps>;
export const UnevenRoundedRectangle: VMLIntrinsicTag<'UnevenRoundedRectangle', VMLBaseProps>;
export const Circle: VMLIntrinsicTag<'Circle', VMLBaseProps>;
export const Ellipse: VMLIntrinsicTag<'Ellipse', VMLBaseProps>;
export const Capsule: VMLIntrinsicTag<'Capsule', VMLBaseProps>;
export const LinearGradient: VMLIntrinsicTag<'LinearGradient', VMLBaseProps>;
export const RadialGradient: VMLIntrinsicTag<'RadialGradient', VMLBaseProps>;
export const AngularGradient: VMLIntrinsicTag<'AngularGradient', VMLBaseProps>;
export const EllipticalGradient: VMLIntrinsicTag<'EllipticalGradient', VMLBaseProps>;

// Spatial (visionOS)
export const RealityView: VMLIntrinsicTag<'RealityView', VMLRealityViewProps>;
export const Model3D: VMLIntrinsicTag<'Model3D', VMLBaseProps>;
export const Box: VMLIntrinsicTag<'Box', VMLBaseProps>;
export const Sphere: VMLIntrinsicTag<'Sphere', VMLBaseProps>;
export const Cylinder: VMLIntrinsicTag<'Cylinder', VMLBaseProps>;
export const Cone: VMLIntrinsicTag<'Cone', VMLBaseProps>;
export const Text3D: VMLIntrinsicTag<'Text3D', VMLBaseProps>;

export const VML_TAGS: Readonly<Record<string, string>>;

export declare const Elements: {
  readonly VStack: typeof VStack;
  readonly HStack: typeof HStack;
  readonly ZStack: typeof ZStack;
  readonly LazyVStack: typeof LazyVStack;
  readonly LazyHStack: typeof LazyHStack;
  readonly LazyVGrid: typeof LazyVGrid;
  readonly LazyHGrid: typeof LazyHGrid;
  readonly Grid: typeof Grid;
  readonly GridRow: typeof GridRow;
  readonly ScrollView: typeof ScrollView;
  readonly List: typeof List;
  readonly Form: typeof Form;
  readonly Section: typeof Section;
  readonly Group: typeof Group;
  readonly GroupBox: typeof GroupBox;
  readonly ControlGroup: typeof ControlGroup;
  readonly DisclosureGroup: typeof DisclosureGroup;
  readonly LabeledContent: typeof LabeledContent;
  readonly Spacer: typeof Spacer;
  readonly Divider: typeof Divider;
  readonly ViewThatFits: typeof ViewThatFits;
  readonly Table: typeof Table;
  readonly TableRow: typeof TableRow;
  readonly TableColumn: typeof TableColumn;
  readonly HSplitView: typeof HSplitView;
  readonly VSplitView: typeof VSplitView;
  readonly NamespaceContext: typeof NamespaceContext;
  readonly GlassEffectContainer: typeof GlassEffectContainer;
  readonly NavigationStack: typeof NavigationStack;
  readonly NavigationSplitView: typeof NavigationSplitView;
  readonly NavigationLink: typeof NavigationLink;
  readonly TabView: typeof TabView;
  readonly Tab: typeof Tab;
  readonly TabSection: typeof TabSection;
  readonly ToolbarItem: typeof ToolbarItem;
  readonly ToolbarItemGroup: typeof ToolbarItemGroup;
  readonly ToolbarTitleMenu: typeof ToolbarTitleMenu;
  readonly ContentUnavailableView: typeof ContentUnavailableView;
  readonly Text: typeof Text;
  readonly Label: typeof Label;
  readonly FontFace: typeof FontFace;
  readonly TextField: typeof TextField;
  readonly SecureField: typeof SecureField;
  readonly TextEditor: typeof TextEditor;
  readonly TextFieldLink: typeof TextFieldLink;
  readonly Button: typeof Button;
  readonly EditButton: typeof EditButton;
  readonly PasteButton: typeof PasteButton;
  readonly Toggle: typeof Toggle;
  readonly Slider: typeof Slider;
  readonly Stepper: typeof Stepper;
  readonly Picker: typeof Picker;
  readonly DatePicker: typeof DatePicker;
  readonly MultiDatePicker: typeof MultiDatePicker;
  readonly ColorPicker: typeof ColorPicker;
  readonly Menu: typeof Menu;
  readonly Link: typeof Link;
  readonly ShareLink: typeof ShareLink;
  readonly SharePreview: typeof SharePreview;
  readonly ProgressView: typeof ProgressView;
  readonly Gauge: typeof Gauge;
  readonly Image: typeof Image;
  readonly AsyncImage: typeof AsyncImage;
  readonly Color: typeof Color;
  readonly Rectangle: typeof Rectangle;
  readonly RoundedRectangle: typeof RoundedRectangle;
  readonly UnevenRoundedRectangle: typeof UnevenRoundedRectangle;
  readonly Circle: typeof Circle;
  readonly Ellipse: typeof Ellipse;
  readonly Capsule: typeof Capsule;
  readonly LinearGradient: typeof LinearGradient;
  readonly RadialGradient: typeof RadialGradient;
  readonly AngularGradient: typeof AngularGradient;
  readonly EllipticalGradient: typeof EllipticalGradient;
  readonly RealityView: typeof RealityView;
  readonly Model3D: typeof Model3D;
  readonly Box: typeof Box;
  readonly Sphere: typeof Sphere;
  readonly Cylinder: typeof Cylinder;
  readonly Cone: typeof Cone;
  readonly Text3D: typeof Text3D;
  readonly VML_TAGS: typeof VML_TAGS;
  readonly vmlTag: typeof vmlTag;
};

// Runtime & JSX helpers
export function vmlTag<Tag extends string, Props extends VMLBaseProps = VMLBaseProps>(
  tagName: Tag
): VMLIntrinsicTag<Tag, Props>;

export function vml<P extends VMLBaseProps = VMLBaseProps>(
  tagName: string | VMLFunctionComponent<P> | typeof Fragment,
  props?: P | null,
  ...children: VMLNode[]
): VMLElement;

export function jsx(type: unknown, props: Record<string, unknown> | null, key?: VMLKey): VMLElement;
export const jsxs: typeof jsx;
export const jsxDEV: typeof jsx;

export function isVMLElement(value: unknown): value is VMLElement;
export function isVMLPortal(value: unknown): value is VMLPortal;
export function resolveVMLTag<T>(type: T): T | string;

export function createPortal(children: VMLNode, container: VMLElementNode | Element, key?: VMLKey | null): VMLPortal;
export function createVMLPortal(children: VMLNode, container: VMLElementNode | Element, key?: VMLKey | null): VMLPortal;

// Style & event utilities
export const STANDARD_DOM_EVENTS: ReadonlyMap<string, string>;
export const EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES: ReadonlySet<string>;
export const CONTROLLED_VALUE_TAGS: ReadonlySet<string>;
export const CONTROLLED_TOGGLE_TAGS: ReadonlySet<string>;

export function modifiers(...parts: VMLModifierInput[]): string;
export function normalizeStyleValue(value: VMLStyleProp): string | null;
export function parseEventProp(propKey: string): { eventName: string; capture: boolean } | null;
export function mapAttributeName(propKey: string): string;
export function applyProp(instance: VMLElementNode, propKey: string, nextValue: unknown, prevValue?: unknown): void;
export function diffProps(
  instance: VMLElementNode | null,
  type: string,
  oldProps: Record<string, unknown>,
  newProps: Record<string, unknown>
): unknown[] | null;
export function syncControlledElement(instance: VMLElementNode): void;
export function detachAllListeners(instance: VMLElementNode): void;
export function detachSubtreeListeners(rootNode: VMLDomNode): void;

// HostConfig & Reconciler (React 18 / 0.29 + React 19 / 0.31+)
export interface FyreHostConfigOptions {
  namespace?: string | null;
  defaultEventPriority?: number;
}

export interface FyreHostConfig {
  readonly supportsMutation: true;
  readonly supportsPersistence: false;
  readonly supportsHydration: false;
  readonly isPrimaryRenderer: true;
  readonly noTimeout: -1;
  getRootHostContext(rootContainer: VMLElementNode): { document: VMLDocumentNode; namespace: string | null };
  getChildHostContext(
    parentHostContext: { document: VMLDocumentNode; namespace: string | null },
    type?: string,
    rootContainer?: VMLElementNode
  ): { document: VMLDocumentNode; namespace: string | null };
  getPublicInstance(instance: VMLElementNode | VMLTextNode): VMLElementNode | VMLTextNode;
  prepareForCommit(containerInfo: VMLElementNode): null;
  resetAfterCommit(containerInfo: VMLElementNode): void;
  preparePortalMount(containerInfo: VMLElementNode): void;
  shouldSetTextContent(type: string, props: Record<string, unknown>): boolean;
  createInstance(
    type: string,
    props: Record<string, unknown>,
    rootContainer: VMLElementNode,
    hostContext?: { document: VMLDocumentNode; namespace: string | null }
  ): VMLElementNode;
  createTextInstance(
    text: string,
    rootContainer: VMLElementNode,
    hostContext?: { document: VMLDocumentNode; namespace: string | null }
  ): VMLTextNode;
  appendInitialChild(parentInstance: VMLElementNode, child: VMLDomNode): void;
  finalizeInitialChildren(
    instance: VMLElementNode,
    type: string,
    props: Record<string, unknown>,
    rootContainer?: VMLElementNode,
    hostContext?: unknown
  ): boolean;
  commitMount(instance: VMLElementNode, type: string, props: Record<string, unknown>): void;
  prepareUpdate(
    instance: VMLElementNode,
    type: string,
    oldProps: Record<string, unknown>,
    newProps: Record<string, unknown>,
    rootContainer?: VMLElementNode,
    hostContext?: unknown
  ): unknown[] | null;
  commitUpdate(
    instance: VMLElementNode,
    updatePayloadOrType: unknown[] | string,
    typeOrPrevProps?: string | Record<string, unknown>,
    prevPropsOrNextProps?: Record<string, unknown>,
    maybeNextProps?: Record<string, unknown>
  ): void;
  commitTextUpdate(textInstance: VMLTextNode, oldText: string, newText: string): void;
  resetTextContent(instance: VMLElementNode): void;
  appendChild(parentInstance: VMLElementNode, child: VMLDomNode): void;
  appendChildToContainer(container: VMLElementNode, child: VMLDomNode): void;
  insertBefore(parentInstance: VMLElementNode, child: VMLDomNode, beforeChild: VMLDomNode | null): void;
  insertInContainerBefore(container: VMLElementNode, child: VMLDomNode, beforeChild: VMLDomNode | null): void;
  removeChild(parentInstance: VMLElementNode, child: VMLDomNode): void;
  removeChildFromContainer(container: VMLElementNode, child: VMLDomNode): void;
  clearContainer(container: VMLElementNode): void;
  hideInstance(instance: VMLElementNode): void;
  hideTextInstance(textInstance: VMLTextNode): void;
  unhideInstance(instance: VMLElementNode, props: Record<string, unknown>): void;
  unhideTextInstance(textInstance: VMLTextNode, text: string): void;
  detachDeletedInstance(node: VMLDomNode): void;
  getCurrentEventPriority(): number;
  getInstanceFromNode(node: unknown): null;
  beforeActiveInstanceBlur(): void;
  afterActiveInstanceBlur(): void;
  prepareScopeUpdate(): void;
  getInstanceFromScope(): null;
  maySuspendCommit(): boolean;
  preloadInstance(): boolean;
  startSuspendingCommit(): void;
  suspendInstance(): void;
  waitForCommitToBeReady(): null;
  resolveUpdatePriority(): number;
  getCurrentUpdatePriority(): number;
  setCurrentUpdatePriority(priority: number): void;
  resetFormInstance(): void;
  scheduleTimeout: typeof setTimeout;
  cancelTimeout: typeof clearTimeout;
}

export const fyreHostConfig: FyreHostConfig;
export const fyreReconciler: unknown;

export function createFyreHostConfig(options?: FyreHostConfigOptions): FyreHostConfig;
export function createReactReconciler<R = unknown>(
  ReconcilerFactory: (hostConfig: FyreHostConfig) => R,
  options?: FyreHostConfigOptions
): R;

export interface FyreRootOptions extends FyreHostConfigOptions {
  identifierPrefix?: string;
  onRecoverableError?: (error: unknown) => void;
  reconciler?: {
    createContainer(...args: unknown[]): unknown;
    updateContainer(...args: unknown[]): void;
  };
}

export interface FyreRoot {
  render(children: VMLNode): void;
  unmount(): void;
  readonly hostConfig?: FyreHostConfig;
}

export function createRoot(container: VMLElementNode | Element, options?: FyreRootOptions): FyreRoot;
export function flushSync<R>(fn: () => R): R;

// Zero-dependency standalone VML reconciler & hooks (`fyre-react-dom/standalone`)
export function createStandaloneRoot(container: VMLElementNode | Element, options?: FyreHostConfigOptions): FyreRoot;
export function flushStandaloneSync<R>(fn: () => R): R;
export function useState<S>(initialState: S | (() => S)): [S, (next: S | ((prev: S) => S)) => void];
export function useReducer<S, A>(reducer: (state: S, action: A) => S, initialArg: S): [S, (action: A) => void];
export function useReducer<S, A, I>(reducer: (state: S, action: A) => S, initialArg: I, init: (arg: I) => S): [S, (action: A) => void];
export function useRef<T>(initialValue: T): VMLRefObject<T>;
export function useEffect(effect: () => void | (() => void), deps?: readonly unknown[]): void;
export function useMemo<T>(factory: () => T, deps?: readonly unknown[]): T;
export function useCallback<T extends (...args: any[]) => any>(callback: T, deps?: readonly unknown[]): T;

// Strict VML Serializer (`fyre-react-dom/serializer`)
export interface RenderToVMLOptions {
  xmlDeclaration?: boolean;
  pretty?: boolean;
  indent?: string;
  maxDepth?: number;
  includePortals?: boolean;
}

export function escapeXMLText(value: unknown): string;
export function escapeXMLAttribute(value: unknown): string;
export function assertValidXMLName(name: string, kind?: string): void;
export function renderToVML(element: VMLNode, options?: RenderToVMLOptions): string;
export function serializeDOMToVML(domNode: VMLDomNode, options?: { maxDepth?: number }): string;

// Automatic JSX namespace (`"jsxImportSource": "fyre-react-dom"`)
export namespace JSX {
  export type Element = VMLElement;
  export interface ElementChildrenAttribute {
    children: {};
  }
  export interface IntrinsicAttributes {
    key?: VMLKey;
  }
  export interface IntrinsicElements {
    VStack: VMLStackProps;
    HStack: VMLStackProps;
    ZStack: VMLStackProps;
    ScrollView: VMLScrollViewProps;
    Text: VMLTextProps;
    Button: VMLButtonProps;
    TextField: VMLTextFieldProps;
    SecureField: VMLTextFieldProps;
    TextEditor: VMLTextFieldProps;
    Toggle: VMLToggleProps;
    Slider: VMLSliderProps;
    Image: VMLImageProps;
    AsyncImage: VMLAsyncImageProps;
    FontFace: VMLFontFaceProps;
    RoundedRectangle: VMLRoundedRectangleProps;
    NavigationStack: VMLBaseProps;
    NavigationLink: VMLNavigationLinkProps;
    TabView: VMLTabViewProps;
    Tab: VMLTabProps;
    TabSection: VMLTabSectionProps;
    GlassEffectContainer: VMLGlassEffectContainerProps;
    RealityView: VMLRealityViewProps;
    [tagName: string]: VMLBaseProps;
  }
}

declare const fyreReactDOMClient: {
  createRoot: typeof createRoot;
  createPortal: typeof createPortal;
  flushSync: typeof flushSync;
};

export default fyreReactDOMClient;
