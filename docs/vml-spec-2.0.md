# View Markup Language (VML) Specification

**Version:** 2.0 (Draft)  
**Status:** Proposed Authoritative Specification (supersedes VML 1.0 of 2025-09-05)  
**Media Types:** `text/<dialect>+vml` (SwiftUI dialect: `text/swiftui+vml`; Jetpack dialect: `text/jetpack+vml`)  
**Namespace URI:** `https://fyre.dev/vml`

---

## Abstract

View Markup Language (VML) is a case-sensitive, XML-based markup language for describing **live native user interface hierarchies** (SwiftUI on Apple platforms, Jetpack Compose on Android, and future native toolkits) driven by standard web engines (such as Crane) and standard web frameworks (Phoenix LiveView, htmx, Livewire, Rails/Hotwire, React, Svelte).

Unlike VML 1.0 — which modeled VML as a static, snapshot-only serialization of SwiftUI — **VML 2.0** splits the specification into two clean layers:

1. **Part I — VML Core (Engine / Crane Layer):** Dialect-agnostic rules for parsing VML into a live, scriptable DOM tree, HTTP content negotiation, `<head>` metadata and lifecycle templates, PWA Service Worker / Cache API integration, DOM events, form control truth semantics, navigation/history, accessibility, and browser-grade error recovery.
2. **Part II — SwiftUI Dialect Profile (`text/swiftui+vml`):** The SwiftUI-specific view catalog (covering Apple OS 18–26 across iOS, iPadOS, macOS, tvOS, watchOS, and visionOS), the canonical `style="..."` modifier grammar, template slots, context-specific modifiers, and platform/OS degradation rules.

---

## Table of Contents

- [Summary of Changes from VML 1.0 to 2.0](#summary-of-changes-from-vml-10-to-20)
- **Part I — VML Core (Dialect-Agnostic Engine Specification)**
  - [1. Architecture & Layering](#1-architecture--layering)
  - [2. Conformance & Security](#2-conformance--security)
  - [3. Document Structure & Lexical Rules](#3-document-structure--lexical-rules)
  - [4. HTTP Content Negotiation & Live Environment Sync](#4-http-content-negotiation--live-environment-sync)
  - [5. Head Section, Lifecycle Templates & PWA Architecture](#5-head-section-lifecycle-templates--pwa-architecture)
  - [6. Live DOM, Scripting, Controls & Events](#6-live-dom-scripting-controls--events)
  - [7. Navigation, History, Modals & Multi-Window](#7-navigation-history-modals--multi-window)
  - [8. Accessibility, Focus & Layout Geometry Backchannel](#8-accessibility-focus--layout-geometry-backchannel)
  - [9. VML Core Document Grammar (EBNF)](#9-vml-core-document-grammar-ebnf)
- **Part II — SwiftUI Dialect Profile (`text/swiftui+vml`)**
  - [10. Elements, Attributes & Value Types](#10-elements-attributes--value-types)
  - [11. The `style` Attribute & Modifier Grammar](#11-the-style-attribute--modifier-grammar)
  - [12. Templates & Named Slots](#12-templates--named-slots)
  - [13. SwiftUI View & Modifier Catalog (OS 18–26)](#13-swiftui-view--modifier-catalog-os-1826)
  - [14. Platform & OS-Version Degradation Rules](#14-platform--os-version-degradation-rules)
  - [15. Custom Extensions & Error Recovery](#15-custom-extensions--error-recovery)
  - [16. Complete Examples](#16-complete-examples)
- [Appendix A: Companion Dialect Profile — Jetpack (`text/jetpack+vml`)](#appendix-a-companion-dialect-profile--jetpack-textjetpackvml)
- [Appendix B: Current `FyreSwiftUI` Conformance Matrix](#appendix-b-current-fyreswiftui-conformance-matrix)

---

## Summary of Changes from VML 1.0 to 2.0

| Area | VML 1.0 | VML 2.0 |
|---|---|---|
| **Scope & Architecture** | Static-only SwiftUI serialization (§1.3 excluded scripts, events, bindings, state). | Two-layer live-DOM specification: **Part I (VML Core for Crane)** + **Part II (Dialect Profile)** supporting live JS frameworks and PWAs. |
| **Media Type (§3.2)** | `application/swiftui+vml; target=ios\|macos\|visionos` | `text/swiftui+vml` (RFC 6839 `+vml`, legacy alias `application/swiftui+vml` accepted) with 6 targets (`ios`, `ipados`, `macos`, `tvos`, `watchos`, `visionos`) and full RFC 9110 environment parameters. |
| **Document Grammar (§3, §13.3)** | Conflicted between SGML and XML; used proprietary `<Style url="..."/>` and forbade `<script>`, `<link>`, `<meta>`, `<FontFace>`. | Strict XML 1.0 element/attribute rules + single safe subset-free `<!doctype ...>` preamble; drops `<Style>` in favor of standard `<link rel="stylesheet">` / `<style>`, and permits `<script>`, `<link>`, `<meta>`, `<FontFace>`, and lifecycle templates in `<head>`. |
| **Lifecycle & Offline (§3.3)** | Listed 4 template names with no cold-start, override, PWA, or offline button rules. | Formal **4-tier cascade** (Live `<head>` → Persisted `<head>` → App-Bundled → Built-in), PWA Service Worker boundary, `presentation="automatic\|overlay\|replace"`, local `<Button action="retry\|reload\|back">`, and `<Text context="errorMessage\|statusCode\|failedURL">`. |
| **Modifier Separators (§6.2, §10, §14)** | Contradicted itself (`;` in §6.2/§13.2 vs. `,` in §7.7/§10/§14). Rejected harmless spaces. | Canonical **dot-chaining** (`.font(.title).bold()`) or **semicolons** (`font(.title); bold()`). Top-level commas `,` are non-conforming. Whitespace around punctuation is permissive. |
| **Bindings & Slots (§7, §8)** | Only `attr(...)` and `:slotName`. | Distinguishes **two-way native bindings** (`$attrName`), **one-way attribute reads** (`attr(name [type(<t>)][, fallback])`), and **named template slots** (`:slotName` canonical; bare identifier accepted for compatibility). |
| **Unknown Elements (§12.3.1 vs. B.1)** | Contradicted itself (`Group` + modifiers in §12.3.1 vs. `skip` in Appendix B.1). | Single rule: log warning, render children transparently inside a `Group` without distributing parent modifiers across unrelated children. |
| **SwiftUI Catalog (§10, §11)** | Pre-iOS 18 (deprecated `.tabItem`, missing Liquid Glass, `<TabSection>`, rich `TextEditor`, spatial views, declarative animations). | Updated through Apple OS 26 with explicit multi-platform degradation rules across all 6 Apple device targets. |
| **Accessibility & Navigation** | Accessibility punted to Appendix D; navigation only supported static inline destinations. | First-class WAI-ARIA mapping, focus sync, URL-driven navigation/history, presentation hints, deep links, and multi-window `window.open`. |

---

# Part I — VML Core (Dialect-Agnostic Engine Specification)

Part I defines everything a pluggable VML parser and runtime inside a browser engine (such as Crane) MUST implement, independent of whether the native renderer is SwiftUI, Jetpack Compose, or another UI toolkit.

---

## 1. Architecture & Layering

### 1.1 Separation of Concerns

VML operates across three strictly separated layers:

```text
Server / Web Framework (Phoenix LiveView, htmx, Livewire, Hotwire, React, Svelte)
        │  HTTP (Accept: text/<dialect>+vml; ...) + WebSocket / SSE / Fetch
        ▼
Browser Engine (Crane — Part I: VML Core)
  • Pluggable VML parser → live, case-sensitive DOM tree
  • JavaScript execution (<script>, ES modules, DOM APIs, custom events)
  • Networking, cookies, auth, Service Workers, Cache API, IndexedDB (PWA)
  • Emits atomic render commits + navigation/dialog/connection events
        │  Native Bridge / Render Commits + Input & Layout Backchannel
        ▼
Native Client Renderer (Part II: SwiftUI / Jetpack Compose Dialect)
  • Mirrors DOM into real native views & modifiers
  • Pre-boot / uncached <head> lifecycle template shell
  • Native controls, accessibility tree, geometry backchannel, platform services
```

### 1.2 Core Design Principles

1. **No Invented Engine Paths:** Scripting, networking, cookies, Service Workers, caching, history traversal, `navigator.onLine`, `matchMedia`, and DOM events MUST flow through standard web-engine mechanisms. VML replaces **HTML/CSS rendering**, not the web platform.
2. **Exact Case Preservation:** Unlike HTML (which ASCII-lowercases tag and attribute names), a VML DOM MUST preserve exact case for every element tag name (`<VStack>`, `<NavigationStack>`, `<LazyColumn>`) and attribute name (`systemName`, `isOn`, `cornerRadius`).
3. **Engine-Neutral Core, Dialect-Specific Vocabulary:** Crane's VML parser MUST NOT hardcode SwiftUI or Compose tag lists. It parses any well-formed VML element, distinguishes `<vml>`, `<head>`, `<body>`, `<script>`, `<style>`, `<link>`, `<meta>`, and `<FontFace>`, and delegates view/modifier semantics to the native renderer.
4. **JavaScript / DOM as Single Source of Truth:** Native form controls and interactive bindings reflect DOM state and dispatch standard DOM events on user interaction. Native clients MAY maintain transient editing buffers (such as IME composition or text cursor position) while reconciling against authoritative DOM commits.
5. **Browser-Grade Resiliency:** A malformed modifier, unknown tag, invalid numeric attribute, or unsupported OS feature MUST NEVER crash the native application. Clients MUST degrade gracefully and emit structured diagnostics.

---

## 2. Conformance & Security

### 2.1 Conformance Keywords

The key words `MUST`, `MUST NOT`, `REQUIRED`, `SHOULD`, `SHOULD NOT`, and `MAY` in this document are to be interpreted as described in RFC 2119.

### 2.2 Document Conformance

A conforming full VML 2.0 document:

- MUST be UTF-8 encoded.
- SHOULD begin with a safe VML doctype preamble (`<!doctype swiftui+vml>`, `<!doctype jetpack+vml>`, or `<!doctype vml>`).
- MUST have a single root `<vml>` element containing an optional `<head>` followed by `<body>` (Section 3.1).
- MUST follow XML 1.0 well-formedness rules for element nesting, self-closing tags, quoted attribute values (`"..."` or `'...'`), and entity encoding.
- MUST NOT contain XML DTD internal/external subsets (`[...]`, `SYSTEM`, `PUBLIC`), `<!ENTITY>`, `<!ATTLIST>`, `<!ELEMENT>`, or `<!NOTATION>` declarations.

**Fragment Conformance:** Incremental server updates (e.g., LiveView diffs, htmx swaps, Turbo Streams, client-side `innerHTML` / `DOMParser` fragments) MAY omit `<!doctype ...>`, `<vml>`, `<head>`, and `<body>` and provide a bare view element tree (e.g., `<VStack>...</VStack>`).

### 2.3 Parser Security Requirements

VML parsers MUST enforce the following security invariants before or during parsing:

1. **XXE / Billion-Laughs Prohibition:** Parsers MUST reject all DTD subsets (`[`), external DTD identifiers (`SYSTEM`, `PUBLIC`), and markup declarations (`<!ENTITY`, `<!ATTLIST`, `<!ELEMENT`, `<!NOTATION`). Only the five predefined XML entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;` plus `&#39;`) and valid numeric character references (`&#...;`, `&#x...;`) MAY be expanded.
2. **Safe Doctype Allowance:** Parsers MUST permit at most ONE leading case-insensitive `<!doctype <name>>` preamble (after optional UTF-8 BOM, whitespace, XML declaration `<?xml ...?>`, or comments), where `<name>` matches `[A-Za-z][A-Za-z0-9+_-]*` (specifically `vml` or `<dialect>+vml`) with no extra tokens or subsets.
3. **Bounded Recursion & Budgets:** Parsers, serializers, and renderers MUST traverse DOM trees iteratively (never risking stack overflow on deeply nested trees) and enforce bounded nesting depth and AST budgets on expression parsing.
4. **URL Scheme Sanitization:** Clients MUST reject dangerous schemes (`javascript:`, `vbscript:`, `data:`, `file:`) in navigation links, deep links, state restoration, `<AsyncImage>`, `<Link>`, and `<ShareLink>` unless an API explicitly permits a safe subset.

### 2.4 Client Conformance

A conforming VML client:

- MUST preserve exact tag and attribute casing in its mirrored node store.
- MUST recognize the `<vml>` / `<head>` / `<body>` envelope while remaining compatible with bare root VML fragments.
- MUST extract `<head>` lifecycle templates, `<FontFace>`, and metadata without rendering `<head>` inline.
- MUST implement its declared dialect's core views, modifier grammar, slot resolution, and graceful degradation rules.
- MUST isolate runtime errors per node/modifier and emit structured diagnostics rather than crashing.

---

## 3. Document Structure & Lexical Rules

### 3.1 Full Document Envelope

```xml
<!doctype swiftui+vml>
<vml>
  <head>
    <title>Dashboard</title>
    <meta name="viewport" content="width=device-width, initial-scale=1"/>
    <link rel="manifest" href="/manifest.webmanifest"/>
    <link rel="preload" href="/profile" as="document"/>
    <link rel="stylesheet" type="text/swiftui+vss" href="/styles/app.vss"/>
    <FontFace
      family="BrandDisplay"
      src="/fonts/BrandDisplay.ttf"
      weight="bold"
      fontStyle="normal"
      display="swap"
    />

    <!-- Optional lifecycle templates (Section 5) -->
    <VStack template="launch" presentation="replace" spacing="16">
      <Image systemName="flame.fill" style="font(.largeTitle).foregroundStyle(.orange)"/>
      <Text style="font(.headline)">Starting Up</Text>
    </VStack>

    <script type="module" src="/assets/app.js"></script>
  </head>
  <body>
    <NavigationStack>
      <VStack spacing="16" style="padding(24)">
        <Text style='font(.custom("BrandDisplay", size: 28))'>Dashboard</Text>
      </VStack>
    </NavigationStack>
  </body>
</vml>
```

### 3.2 Element & Attribute Naming

- **Namespace:** Elements created in a VML document belong to the VML XML namespace `https://fyre.dev/vml` (`document.createElementNS("https://fyre.dev/vml", tagName)`).
- **Case sensitivity:** `<Text>` and `<text>` are distinct element names; `systemName` and `systemname` are distinct attribute names.
- **Reserved Core Envelope Elements (lowercase):** `vml`, `head`, `body`, `title`, `meta`, `link`, `script`, `style`, `template`.
- **Dialect Elements:** Defined by the dialect profile (e.g., PascalCase SwiftUI types in Part II).

### 3.3 Entity Encoding & Whitespace

- Required XML escapes in attribute values and text content: `&` → `&amp;`, `<` → `&lt;`, `>` → `&gt;`, `"` → `&quot;` (inside double-quoted attributes), `'` → `&#39;` or `&apos;` (inside single-quoted attributes).
- Text content preserves meaningful whitespace inside text-bearing elements (`<Text>`, `<Label>`, `<Button>`, `<TextEditor>`). Whitespace-only formatting text nodes between structural container elements (`<VStack>`, `<HStack>`, `<List>`, `<head>`, `<vml>`) SHOULD NOT generate spurious visual spacers.
- Attribute values are NOT whitespace-normalized except where individual numeric/enum parsers explicitly trim leading/trailing ASCII whitespace.

### 3.4 Boolean Attribute Semantics

Because native toolkits distinguish presence flags from explicit boolean defaults (e.g., `showsIndicators` defaults to `true` in SwiftUI!), VML 2.0 defines two explicit boolean attribute categories:

1. **Presence Booleans** (e.g., `disabled`, `hidden`, `autofocus`, `decorative`, `rich`):
   - Absent or `"false"` / `"0"` → `false`.
   - Present with empty value (`disabled=""`), matching name (`disabled="disabled"`), `"true"`, or `"1"` → `true`.
2. **Explicit-Value Booleans** (e.g., `isOn`, `showsIndicators`, `isExpanded`, `aria-hidden`, `aria-disabled`, `aria-selected`, `aria-expanded`):
   - MUST serialize explicit `"true"` or `"false"` when overriding the view's default value (frameworks like React/VML reconcilers MUST set `setAttribute("showsIndicators", "false")` rather than removing the attribute!).

---

## 4. HTTP Content Negotiation & Live Environment Sync

### 4.1 Media Types (RFC 6838 / RFC 6839 / RFC 9110)

VML uses the RFC 6839 `+vml` structured syntax suffix under the `text/` top-level type for human-readable declarative markup:

- **Request `Accept` header (SwiftUI):** `text/swiftui+vml; target=...; ...`
- **Request `Accept` header (Jetpack):** `text/jetpack+vml; target=...; ...`
- **Response `Content-Type` header:** `text/swiftui+vml; charset=utf-8` (or `text/jetpack+vml; charset=utf-8`)
- **Legacy compatibility:** Servers and parsers SHOULD accept `application/swiftui+vml` (from VML 1.0) as an alias for `text/swiftui+vml`.

### 4.2 Standard `Accept` Client Profile Parameters

Clients SHOULD serialize their live device, layout, accessibility, and localization profile as RFC 9110 media-type parameters on `Accept`. Parameter values containing non-token characters (such as `/` in `America/New_York`) MUST be quoted per RFC 9110 §5.6.4 (`tz="America/New_York"`).

| Category | Parameter | Values / Format | Runtime Mutable? |
|---|---|---|---|
| **Platform** | `target` | `ios` \| `ipados` \| `macos` \| `tvos` \| `watchos` \| `visionos` \| `android` \| `wearos` \| `androidtv` | No |
| | `os` | `<major>.<minor>` (e.g., `26.0`, `18.4`) | No |
| | `input` | `touch` \| `pointer` \| `focus` \| `crown` \| `gaze` | Yes (e.g., iPad trackpad) |
| | `spatial` | `window` \| `volume` \| `immersive` (omitted on non-spatial targets) | Yes |
| **Layout & Display** | `orientation` | `portrait` \| `landscape` | Yes |
| | `h-size` | `compact` \| `regular` | Yes |
| | `v-size` | `compact` \| `regular` | Yes |
| | `scale` | Positive decimal scale factor (e.g., `2`, `3`) | Yes (external display) |
| | `gamut` | `srgb` \| `p3` | Yes |
| **Appearance & A11y** | `color-scheme` | `light` \| `dark` | Yes |
| | `contrast` | `standard` \| `increased` | Yes |
| | `reduced-motion` | `true` \| `false` | Yes |
| | `reduced-transparency` | `true` \| `false` | Yes |
| | `dynamic-type` | `xSmall`..`xxxLarge`, `accessibility1`..`accessibility5` | Yes |
| | `bold-text` | `true` \| `false` | Yes |
| **i18n & l10n** | `locale` | BCP 47 tag (e.g., `en-US`, `ar-SA`, `ja-JP`) | Yes |
| | `dir` | `ltr` \| `rtl` | Yes |
| | `tz` | IANA time zone (quoted, e.g., `"America/New_York"`) | Yes |
| | `calendar` | BCP 47 calendar ID (`gregorian`, `japanese`, `hebrew`, ...) | Yes |
| | `measure` | `metric` \| `us` \| `uk` | Yes |
| | `hour-cycle` | `h12` \| `h23` | Yes |

**Example:**

```http
Accept: text/swiftui+vml; target=visionos; os=26.0; input=gaze; spatial=window; orientation=landscape; h-size=regular; v-size=regular; scale=2; gamut=p3; color-scheme=dark; contrast=standard; reduced-motion=false; reduced-transparency=false; dynamic-type=large; bold-text=false; locale=en-US; dir=ltr; tz="America/New_York"; calendar=gregorian; measure=us; hour-cycle=h12
```

### 4.3 Runtime Environment Synchronization

When runtime-mutable properties change (rotation, Dark Mode toggle, Dynamic Type, Split View resize, spatial scene switch):

1. The native client MUST update the engine's active `Accept` header so all subsequent HTTP/XHR/fetch requests carry the new profile.
2. The engine MUST update standard CSS/DOM media queries (`prefers-color-scheme`, `prefers-reduced-motion`, `prefers-contrast`, `orientation`) and CSS environment variables (`safe-area-inset-*`, keyboard inset) so live JS/LiveView pages can react without a full reload.

---

## 5. Head Section, Lifecycle Templates & PWA Architecture

### 5.1 Permitted `<head>` Elements

`<head>` is metadata-only and MUST NEVER be rendered inline into the visual view tree. `<head>` MAY contain:

| Element | Purpose |
|---|---|
| `<title>...</title>` | Document title (used for window titles, history entries, state restoration). |
| `<meta name="..." content="..."/>` | Standard document metadata (charset, viewport, theme-color, CSRF token). |
| `<link rel="..." href="..."/>` | Standard web links: `rel="stylesheet"` (external View Style Sheet governed by the [VSS 1.0 Specification](https://gist.github.com/bcardarella/63441d4d051f586d9b0338a2e32b78c4)), `rel="manifest"` (PWA Web App Manifest), `rel="preload"` (route/asset prefetching), `rel="icon"`. |
| `<style type="text/<dialect>+vss">...</style>` | Inline View Style Sheet (VSS) block (replaces VML 1.0's dropped `<Style>` element). |
| `<FontFace family="..." src="..." weight="..." fontStyle="..." display="..."/>` | Declarative remote web font face (CSS Fonts Level 4 weight/style matching; `.ttf`/`.otf`/`.ttc` directly or WOFF/WOFF2 decoded by Crane). |
| `<script ...>` | Classic or ES module JavaScript (`src`, `type="module"`, `defer`, `async`, or inline script body). |
| **Lifecycle Template Element** | Any direct child element of `<head>` carrying `template="launch" \| "connecting" \| "disconnected" \| "error"`. |

### 5.2 Boundary Between Crane PWA Caching and Native Lifecycle Templates

VML 2.0 draws a strict boundary to prevent cache duplication and keep web standards authoritative:

- **Crane (Web Engine) owns offline application content & asset caching:** Service Workers, Cache API, HTTP Cache, Web App Manifest, IndexedDB, and OPFS cache VML routes, API responses, JS bundles, VSS stylesheets, and media assets. Native clients MUST NOT build a parallel general-purpose VML page cache in Swift or Kotlin.
- **Native Client owns ONLY the pre-boot / uncached `<head>` lifecycle shell:** Native clients extract and persist *only* the four tiny `<head>` lifecycle templates per origin (bounded, e.g., ≤ 128 KB per origin) because `launch`, `disconnected`, and `error` must render **before** the browser engine / Service Worker finishes booting or when a route misses cache with no network.

### 5.3 Lifecycle Template States & Strict `<head>` Scoping

Four lifecycle template names are reserved when placed on a **direct child element of `<head>`**:

| Template Name | Meaning |
|---|---|
| `launch` | Application or tab starting up before the first connection or render completes. |
| `connecting` | Initial connection in flight, reload in flight, or live transport (e.g., WebSocket/LiveView) actively reconnecting. |
| `disconnected` | No `<body>` could be loaded because the device is offline (Service Worker cache miss + no network), OR the live transport explicitly entered a disconnected state. |
| `error` | Non-offline load failure (HTTP 4xx/5xx, TLS failure, malformed VML, unrecoverable runtime load error). |

**Scoping Rule:** Elements carrying `template="launch"`, `template="connecting"`, `template="disconnected"`, or `template="error"` inside `<body>` (or nested below direct children of `<head>`) MUST NOT be treated as lifecycle templates; they are ordinary ViewBuilder slots.

### 5.4 Four-Tier Resolution Cascade

When the native client needs a lifecycle template for `(kind, origin)`, it MUST resolve in strict priority order:

1. **Tier 1 — Live Remote `<head>`:** Extracted from the most recent VML document committed for `origin`. Immediately overrides bundled templates upon first online connection.
2. **Tier 2 — Persisted Remote `<head>` Cache:** Per-origin disk snapshot of the last server-delivered `<head>` lifecycle templates. Survives app relaunch so cold `launch`/`disconnected`/`error` screens reflect the server's latest branding before network/Service Worker responds. Pages whose `<head>` omits lifecycle templates MUST NOT wipe previously cached templates for that origin.
3. **Tier 3 — App-Bundled VML:** Packed inside the native app bundle (`Bundle.main` / Android `assets`). Guarantees branded `launch`, `connecting`, `disconnected`, and `error` UI on a brand-new App Store / Play Store install opened with zero network.
4. **Tier 4 — Built-In Client Default:** Minimal native fallback used only when Tiers 1–3 do not define `kind`.

### 5.5 PWA-Aware Connectivity & Presentation Semantics

#### Reachability vs. Session Connection State

Device offline status (`NWPathMonitor` on Apple, `ConnectivityManager` on Android) MUST be separated from session connection state:

- Clients MUST forward OS reachability changes to the engine (`navigator.onLine`, `window` `online`/`offline` events) so Service Workers and application scripts react naturally.
- If a route is served successfully while offline from Crane's PWA cache (Service Worker / Cache API), the session state is **`connected`** (`hasRenderedBody == true`). Clients MUST NOT force a `disconnected` screen over a functioning offline PWA page, and MUST NOT blindly force-reload a healthy connected PWA page when connectivity returns (auto-retry on reconnect applies only to failed navigations or explicitly `disconnected`/`error` sessions unless opted in).

#### Cold-Start vs. Mid-Session Presentation (`presentation` attribute)

Lifecycle templates MAY declare `presentation="automatic" | "overlay" | "replace"`:

| Condition | `automatic` (default) | `overlay` | `replace` |
|---|---|---|---|
| **Cold start (`body` not yet rendered)** | Full-screen | Full-screen | Full-screen |
| **Live session (`body` already rendered)** | Non-blocking overlay (keeps `body` visible & interactive underneath) | Non-blocking overlay | Full-screen opaque cover while keeping the `body` DOM/state store alive underneath so scroll & drafts snap back on recovery |

### 5.6 Offline Local Actions & Dynamic Error Context

Because `disconnected` and `error` templates frequently render when no server or JavaScript runtime is reachable, VML 2.0 defines two zero-JS declarative hooks active **exclusively inside lifecycle templates**:

1. **Local `<Button action="...">`:**
   - `action="retry"` — Retries the last failed navigation URL (or reloads/re-opens the tab if no failed URL is recorded).
   - `action="reload"` — Reloads the active session.
   - `action="back"` — Dismisses an uncommitted navigation failure cover to reveal the intact `<body>` underneath, or traverses history backward when no `<body>` is rendered.
   - Outside lifecycle templates (in `<body>`), `<Button>` behaves normally and dispatches a standard DOM `click` event.
2. **Dynamic Context Text (`context="..."`):**
   - A `<Text>` element inside a lifecycle template MAY declare `context="errorMessage"`, `context="statusCode"`, or `context="failedURL"`.
   - When the corresponding runtime value is non-nil, the client substitutes that value as the `<Text>`'s rendered content; when `nil`, the element's static child text serves as the fallback. No string interpolation syntax is introduced into VML markup.

---

## 6. Live DOM, Scripting, Controls & Events

### 6.1 Live DOM Execution & Script Support

VML documents run inside a real browser engine (Crane) with a standard DOM tree:

- `<script>` elements in `<head>` or `<body>` execute with standard web semantics (classic scripts, `type="module"`, `defer`, `async`).
- Standard DOM mutation APIs (`createElementNS("https://fyre.dev/vml", tag)`, `appendChild`, `insertBefore`, `removeChild`, `setAttribute`, `removeAttribute`, `textContent`, `MutationObserver`) operate directly on VML nodes and emit atomic render commits to the native client.
- Client-side frameworks (React via `fyre-react-dom`, Svelte, Vue, Solid, htmx, Alpine, LiveView JS) mutate the VML DOM identically to an HTML DOM, except element creation uses `createElementNS("https://fyre.dev/vml", tag)` (or a VML document's case-preserving `createElement`) so exact tag casing is preserved.

### 6.2 Controlled Form Inputs & Single Source of Truth

Native form controls mirror DOM attributes/state and dispatch DOM events on user edits:

| Control Concept | Authoritative Attributes | Dispatched DOM Events |
|---|---|---|
| Text Input (`<TextField>`, `<SecureField>`, `<TextEditor>`) | `value` (or `text`), `prompt` / placeholder text | `input` (each edit), `change` (commit/blur), `submit` (return key), `focus`, `blur`, `compositionstart`/`update`/`end` |
| Boolean Toggle (`<Toggle>`) | `isOn="true\|false"` | `change`, `input` |
| Numeric Range (`<Slider>`, `<Stepper>`) | `value`, `in="min...max"` (or `min`/`max`), `step` | `input`, `change` |
| Selection (`<Picker>`, `<TabView>`, `<List>`, `<Table>`) | `selection` (single or JSON array for multi-select) | `change` |
| Date / Color (`<DatePicker>`, `<ColorPicker>`) | `value` (ISO-8601 date/time or CSS color) | `change` |
| Disclosure (`<DisclosureGroup>`) | `isExpanded="true\|false"` | `change` |
| Buttons & Activation (`<Button>`) | `disabled`, `role` | `click` |
| Pull-to-Refresh (`refreshable()`) | — | `refresh` (settles cleanly on next render commit) |

**Editing Stability Rule:** While a text input has focus, the native client MAY preserve local typing/IME state against stale in-flight echoes using monotonic edit revisions, while ALWAYS honoring explicit server rollbacks/rejections (such as server-side validation clearing or formatting a field).

### 6.3 Two-Way Native Presentation Bindings

When a native modifier binds presentation or interactive state to an element attribute (e.g., `sheet(isPresented: $showSheet, content: :details)`), dismissing the native sheet (e.g., user swipe-down) MUST:

1. Dispatch a custom DOM event named `<attributeName>Changed` (e.g., `showSheetChanged`) with `{ detail: { value: false } }`, AND/OR update the bound DOM state via the engine bridge so JavaScript remains the single source of truth.

---

## 7. Navigation, History, Modals & Multi-Window

### 7.1 URL-Driven Navigation

Links and navigation triggers (`<NavigationLink destination="/orders/42">`, `window.location`, `history.pushState`, LiveView `live_patch`/`live_redirect`) navigate through the browser engine's session history:

- **Same-document / History transitions** (`pushState`, `replaceState`, `popstate`) coordinate natively with the client's navigation stack (`NavigationStack` / Jetpack Navigation).
- **Interactive swipe-back / Back button** invokes `history.back()` in the engine; clients SHOULD snapshot outgoing views during interactive pop animations so transitions remain 60/120 fps without mutating the live DOM prematurely.

### 7.2 Presentation Hints

Navigation commits MAY carry optional presentation hints (via HTTP header, link attribute, or engine navigation event):

- `push` (default stack push)
- `replace` (replace top history entry without pushing)
- `popToRoot` (unwind navigation stack to root)
- `sheet` / `fullScreenCover` (present destination modally while syncing dismissal back to history)

### 7.3 Deep Links, Multi-Window & State Restoration

- **Deep Links / Universal Links:** Native clients validate incoming URLs (scheme/host allowlist, rejecting path traversal and dangerous schemes) before navigating the active tab.
- **Multi-Window (`window.open`):** On platforms supporting multi-window scenes (macOS, iPadOS, iOS, visionOS), `window.open(url, target, features)` SHOULD open a secondary scene/window; on single-window platforms (tvOS, watchOS), it MUST gracefully fall back to in-place navigation or a host callback.
- **State Restoration:** Native clients MAY persist a bounded (≤ 64 KB) snapshot of active URL, title, and scroll offsets in platform scene storage (`@SceneStorage` / `NSUserActivity`) with strict URL-scheme and schema-version validation on restore.

---

## 8. Accessibility, Focus & Layout Geometry Backchannel

### 8.1 WAI-ARIA Mapping

VML elements support standard WAI-ARIA attributes across all dialects:

| Attribute | Meaning |
|---|---|
| `role` | Semantic role (`button`, `link`, `heading`, `header`, `img`, `alert`, `status`, `search`, `tab`, `tablist`, `dialog`, `list`, `listitem`, `region`, `none`/`presentation`). |
| `aria-label` | Accessible label overriding or supplementing visual text. |
| `aria-description` / `aria-hint` | Accessible hint / help text. |
| `aria-hidden="true\|false"` | Hides subtree from assistive technology. |
| `aria-live="off\|polite\|assertive"` | Live-region announcement politeness (`role="alert"` implies `assertive`; `role="status"` implies `polite`). |
| `aria-level="1..6"` | Heading level when `role="heading"`. |
| `aria-checked`, `aria-selected`, `aria-expanded`, `aria-disabled` | Interactive state traits mirrored to VoiceOver / TalkBack. |
| `aria-valuenow`, `aria-valuemin`, `aria-valuemax`, `aria-valuetext` | Accessible range value reporting. |

### 8.2 Focus Management

- Programmatic DOM focus (`element.focus()`, `element.blur()`) and `autofocus` synchronize bidirectionally with native focus (`@FocusState` + `@AccessibilityFocusState` on SwiftUI).
- Clients MUST guard synchronous focus transfer between two inputs so an outgoing blur never clobbers an incoming focus target.

### 8.3 Renderer Geometry Backchannel

Because headless web engines like Crane do not perform native UI layout, native clients report measured layout geometry back to the engine through a lock-free snapshot:

- Per-node frame (`x`, `y`, `width`, `height`), visibility (`isRendered`), paint/z-order (for `elementFromPoint` hit testing), and flattened rendered text (for `innerText`).
- Scroll container metrics (`offsetX`, `offsetY`, `contentWidth`, `contentHeight`, `viewportWidth`, `viewportHeight`) plus programmatic `scrollTo` and `scrollIntoView` execution.
- Viewport dimensions, safe-area insets, scale factor, and keyboard insets (exposed to CSS `env()` and `ResizeObserver` / `IntersectionObserver`).

---

## 9. VML Core Document Grammar (EBNF)

```ebnf
Document        = [ BOM ] , { Misc } , [ DoctypeDecl , { Misc } ] , RootElement , { Misc } ;

DoctypeDecl     = "<!" , DoctypeKW , S , DoctypeName , [ S ] , ">" ;
DoctypeKW       = ("D"|"d") , ("O"|"o") , ("C"|"c") , ("T"|"t") , ("Y"|"y") , ("P"|"p") , ("E"|"e") ;
DoctypeName     = "vml" | ( DialectName , "+vml" ) ;
DialectName     = AsciiLower , { AsciiLower | Digit | "-" } ;

RootElement     = VMLElement | Element ;              (* Element alone permitted in Fragment mode *)
VMLElement      = "<vml" , Attributes , ">" , { Misc } , [ HeadElement , { Misc } ] ,
                  [ BodyElement , { Misc } ] , "</vml>" ;
HeadElement     = "<head" , Attributes , ( "/>" | ">" , { HeadChild } , "</head>" ) ;
BodyElement     = "<body" , Attributes , ( "/>" | ">" , { Node } , "</body>" ) ;

HeadChild       = Element | Comment | S ;             (* Title, meta, link, Style, FontFace, script, or lifecycle template *)
Node            = Element | Text | CDATA | Comment ;

Element         = "<" , Name , Attributes , ( "/>" | ">" , { Node } , "</" , Name , ">" ) ;
Attributes      = { S , Attribute } , [ S ] ;
Attribute       = Name , [ S ] , "=" , [ S ] , AttrValue ;
AttrValue       = '"' , { Char - ('<' | '&' | '"') | EntityRef } , '"'
                | "'" , { Char - ('<' | '&' | "'") | EntityRef } , "'" ;

Name            = NameStartChar , { NameChar } ;      (* Case-sensitive XML Name *)
EntityRef       = "&amp;" | "&lt;" | "&gt;" | "&quot;" | "&apos;"
                | "&#" , Digit , { Digit } , ";"
                | "&#x" , HexDigit , { HexDigit } , ";" ;

Comment         = "<!--" , { Char } , "-->" ;         (* Without "--" inside *)
CDATA           = "<![CDATA[" , { Char } , "]]>" ;
Misc            = Comment | PI | S ;
PI              = "<?" , Name , { Char } , "?>" ;     (* Must not contain DTD declarations *)
```

---

# Part II — SwiftUI Dialect Profile (`text/swiftui+vml`)

Part II defines the SwiftUI vocabulary, `style="..."` modifier language, slot resolution, and multi-platform availability rules layered on top of Part I.

---

## 10. Elements, Attributes & Value Types

### 10.1 Element Naming

Element names MUST match their exact PascalCase SwiftUI type names (e.g., `<Text>`, `<VStack>`, `<NavigationStack>`, `<RoundedRectangle>`, `<GlassEffectContainer>`, `<TabSection>`, `<RealityView>`).

### 10.2 Attribute Value Types

1. **Strings:** Quoted XML attribute values (`"..."` or `'...'`).
2. **Finite Numbers:** Decimal integers or floating-point numbers (`"12"`, `"0.5"`, `"-8.5"`). Non-finite values (`NaN`, `Infinity`, `-Infinity`) and hex floats MUST be rejected with a warning diagnostic and safe default fallback.
3. **Booleans:** Follow Section 3.4 (presence booleans vs. explicit `"true"` / `"false"`).
4. **Enums:** Clients MUST accept both dotless (`alignment="leading"`) and leading-dot (`alignment=".leading"`) forms, trimming surrounding ASCII whitespace.
5. **Ranges:** Numeric range controls (`<Slider>`, `<Gauge>`) MUST accept Swift range syntax (`in="0...1"`, `in="0..<100"`) as well as explicit bound attributes (`min`/`lowerBound`, `max`/`upperBound`). Inverted bounds MUST be normalized safely with a warning diagnostic.
6. **Reserved Dialect Attributes:**
   - `id` — Stable element identity (maps to SwiftUI `.id(...)` except on `<NavigationStack>` where `.id` must not tear down navigation state).
   - `tag` — Selection identity (`.tag(...)`) for `<Picker>`, `<TabView>`, `<List>`.
   - `template` — Declares the element as a named slot child (Section 12) or `<head>` lifecycle template (Section 5.3).
   - `style` — SwiftUI view modifier chain (Section 11).
   - `action` — Local offline lifecycle action (`retry`, `reload`, `back`) inside `<head>` lifecycle templates only (Section 5.6).
   - `context` — Dynamic lifecycle context binding (`errorMessage`, `statusCode`, `failedURL`) inside `<head>` lifecycle templates only (Section 5.6).

---

## 11. The `style` Attribute & Modifier Grammar

### 11.1 Canonical Modifier Separators (Resolving VML 1.0's Contradiction)

VML 2.0 standardizes on **two equivalent, unambiguous top-level separators** inside `style="..."`:

1. **Dot-Chaining (Swift-native, RECOMMENDED):**
   ```xml
   <Text style="font(.title).bold().foregroundStyle(.blue).padding(.horizontal, 12)">Hello</Text>
   <Text style=".font(.title).bold().padding(8)">Leading dot also valid</Text>
   ```
2. **Semicolon / Newline Separation (CSS-familiar):**
   ```xml
   <Text style="font(.title); bold(); foregroundStyle(.blue); padding(.horizontal, 12)">Hello</Text>
   ```

- **Top-level comma separation** (`style="font(.title), bold()"`, which appeared inconsistently in VML 1.0 examples) is **DEPRECATED and non-conforming** in VML 2.0 because commas separate modifier arguments.
- **Whitespace is permissive:** Spaces and newlines around `(`, `)`, `,`, `:`, `;`, and `.` are permitted (reversing VML 1.0 §6.2's brittle whitespace restrictions).

### 11.2 Modifier Application Order & Context-Specific Modifiers

Modifiers execute strictly left-to-right. On views with SwiftUI context-specific modifier overloads (`<Text>`, `<Image>`, `<AsyncImage>`, and `Shape` elements such as `<Circle>`, `<Rectangle>`, `<RoundedRectangle>`, `<Capsule>`, `<Ellipse>`, `<UnevenRoundedRectangle>`):

- Context-specific modifiers (e.g., `bold()`, `italic()`, `font(...)` on `<Text>`; `resizable()`, `renderingMode(...)` on `<Image>`; `fill(...)`, `stroke(...)`, `trim(...)` on shapes) MUST appear **before** general `View` modifiers (e.g., `padding(...)`, `background(...)`, `frame(...)`).
- If a context-specific modifier appears after a `View`-only modifier, the client MUST emit a diagnostic warning (`FYRE-MOD-003`) and skip or fall back safely without crashing.

### 11.3 Expressions Inside `style="..."`

1. **Literals:** Double-quoted strings (`"Hello"`), single-quoted strings (`'Hello'`, convenient inside double-quoted XML attributes), integers, finite floats, `true`, `false`, `nil`. Swift string interpolation (`"\(...)"`) is forbidden and rejected cleanly.
2. **Member Chains & Initializers:** `.blue.opacity(0.5)`, `Color.red`, `SwiftUI.Alignment.leading`, `EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)`, `.linearGradient(colors: [.blue, .purple], startPoint: .top, endPoint: .bottom)`, `.rect(cornerRadius: 12, style: .continuous)`.
3. **Arrays, Tuples & Ranges:** `[.red, .blue]`, `(x: 0, y: 1, z: 0)`, `0...100`, `1..<5`.
4. **Key Paths:** `\.colorScheme`, `\EnvironmentValues.locale`.
5. **CSS Color & Angle Shorthands:** `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb(r, g, b)`, `rgba(r, g, b, a)`, `hsl(h, s%, l%)`, and `45deg` (equivalent to `.degrees(45)`).
6. **Two-Way Native Bindings (`$attrName`):**
   - References a reactive attribute on the same element for SwiftUI `Binding<T>` parameters (e.g., `sheet(isPresented: $showSheet, content: :details)`, `searchable(text: $query)`).
   - Native state mutations update the attribute / dispatch `<attrName>Changed` to JS (Section 6.3).
7. **One-Way Attribute Reads (`attr(...)`):**
   - Syntax: `attr(name)`, `attr(name, fallback)`, `attr(name type(<type>))`, `attr(name type(<type>), fallback)`.
   - Supported types: `<string>`, `<number>`, `<integer>`, `<length>`, `<angle>`, `<color>`, `<url>`, `<boolean>`.
   - Reads an attribute on the **same element only** (never ancestors/siblings). If the attribute is missing, evaluates `fallback` (or logs a warning and returns `nil`).
   - Also permitted as a legacy alias for `$attrName` on `Binding<Bool>` parameters (`sheet(isPresented: attr(showSheet), ...)`).
8. **Template Slot References (`:slotName`):**
   - Canonical syntax: `:slotName` (e.g., `overlay(alignment: .topTrailing, content: :badge)`).
   - Clients SHOULD also accept bare identifier `slotName` (`content: badge`) for backward compatibility with existing Fyre templates.
9. **Disallowed Swift Constructs:** Declarations (`struct`, `func`, `let`, `var`), control flow (`if`, `for`, `switch`), `@attribute` annotations, and trailing closures (`padding(8) { ... }`) MUST be rejected cleanly with a syntax diagnostic (`FYRE-MOD-004`).

### 11.4 SwiftUI `style` Grammar (EBNF)

```ebnf
Style           = [ WS ] , [ Chain , { ChainSep , Chain } ] , [ ChainSep ] , [ WS ] ;
ChainSep        = WS? , ( ";" | NL ) , WS? ;
Chain           = [ "." ] , ModCall , { WS? , "." , WS? , ModCall } ;
ModCall         = IDENT , WS? , "(" , WS? , [ ArgList ] , WS? , ")" ;

ArgList         = Arg , { WS? , "," , WS? , Arg } , [ WS? , "," ] ;
Arg             = [ IDENT , WS? , ":" , WS? ] , Expr ;

Expr            = RangeExpr ;
RangeExpr       = PostfixExpr , [ WS? , ( "..." | "..<" ) , WS? , PostfixExpr ]
                | ( "..." | "..<" ) , WS? , PostfixExpr ;
PostfixExpr     = PrimaryExpr , { WS? , "." , WS? , IDENT , [ WS? , "(" , WS? , [ ArgList ] , WS? , ")" ] } ;

PrimaryExpr     = SlotRef
                | BindingRef
                | AttrCall
                | KeyPath
                | CssColor
                | AngleDeg
                | Number
                | StringLit
                | BoolLit
                | "nil"
                | ArrayLit
                | TupleOrGroup
                | MemberLead
                | FuncCall
                | IDENT ;

SlotRef         = ":" , IDENT ;
BindingRef      = "$" , IDENT ;
AttrCall        = "attr" , WS? , "(" , WS? , IDENT ,
                  [ WS , "type(" , "<" , AttrType , ">" , ")" ] ,
                  [ WS? , "," , WS? , Expr ] , WS? , ")" ;
AttrType        = "string" | "number" | "integer" | "length" | "angle" | "color" | "url" | "boolean" ;
KeyPath         = "\" , [ IDENT ] , "." , IDENT , { "." , IDENT } ;
CssColor        = "#" , HexDigits3to8
                | ("rgb" | "rgba" | "hsl" | "hsla") , "(" , ArgList , ")" ;
AngleDeg        = Number , "deg" ;
MemberLead      = "." , IDENT , [ WS? , "(" , WS? , [ ArgList ] , WS? , ")" ] ;
FuncCall        = IDENT , WS? , "(" , WS? , [ ArgList ] , WS? , ")" ;
ArrayLit        = "[" , WS? , [ Expr , { WS? , "," , WS? , Expr } ] , WS? , "]" ;
TupleOrGroup    = "(" , WS? , ArgList , WS? , ")" ;
StringLit       = '"' , { DQuotedChar } , '"' | "'" , { SQuotedChar } , "'" ;
Number          = [ "-" | "+" ] , ( Digits , [ "." , Digits ] | "." , Digits ) ;
BoolLit         = "true" | "false" ;
```

Parsers MUST enforce bounded nesting depth (RECOMMENDED: 64) and bounded AST node count (RECOMMENDED: 1,024 nodes per `style` attribute).

---

## 12. Templates & Named Slots

### 12.1 Direct-Child Scoping

- A child element with `template="slotName"` is **not** rendered as part of its parent's default child flow; instead it supplies `@ViewBuilder` content for the parent element or a modifier attached to the parent element.
- Resolution is strictly scoped to **direct children** of the enclosing element.
- Unreferenced templates are silently ignored (never rendered inline).
- Missing referenced slots MUST emit a warning diagnostic (`FYRE-TAG-003`) and render `EmptyView()`.

### 12.2 Standard View & Modifier Slots

| Host Element / Modifier | Standard Slot Names |
|---|---|
| `<Section>` | `header`, `footer`, default children (`content`) |
| `<NavigationLink>` | `label`, `destination` (for inline static links; URL links use `destination="/path"`) |
| `<DisclosureGroup>`, `<Menu>`, `<GroupBox>`, `<LabeledContent>` | `label`, default children (`content`) |
| `<Gauge>` | `label`, `currentValueLabel`, `minimumValueLabel`, `maximumValueLabel` |
| `<Slider>` | `label`, `minimumValueLabel`, `maximumValueLabel` |
| `<AsyncImage>` | `phase.empty`, `phase.success` (containing `<AsyncImage image .../>`), `phase.failure` |
| `<Tab>` | `label`, default children (`content`) |
| `<TabSection>` | `header`, `<Tab>` children |
| `overlay`, `background`, `safeAreaInset`, `sheet`, `fullScreenCover`, `popover`, `inspector`, `toolbar` | Referenced via `:slotName` (e.g., `overlay(alignment: .topTrailing, content: :badge)`). Multiple direct children sharing the same `template` name are collected in document order (multi-valued slots). |

---

## 13. SwiftUI View & Modifier Catalog (OS 18–26)

### 13.1 Core & Modern View Catalog

| Category | Standard Elements |
|---|---|
| **Text & Typography** | `<Text>`, `<Label>`, `<TextField>`, `<SecureField>`, `<TextEditor>` (supports `rich="true"` / `format="markdown"` on iOS/macOS/visionOS 26+) |
| **Images & Media** | `<Image>` (`systemName`, `name`, `variableValue`, `decorative`), `<AsyncImage>` (`url`/`src`, `scale`, phase templates) |
| **Layout Containers** | `<VStack>`, `<HStack>`, `<ZStack>`, `<LazyVStack>`, `<LazyHStack>`, `<Grid>`, `<GridRow>`, `<LazyVGrid>`, `<LazyHGrid>`, `<ViewThatFits>`, `<ScrollView>` (`axis` / `axes`, `showsIndicators`, `scrollPosition`), `<Group>`, `<Spacer>`, `<Divider>`, `<NamespaceContext>` |
| **Collections & Tables** | `<List>`, `<Form>`, `<Section>`, `<DisclosureGroup>`, `<GroupBox>`, `<LabeledContent>`, `<Table>`, `<TableColumn>`, `<TableRow>`, `<ControlGroup>`, `<OutlineGroup>` |
| **Navigation & Tabs** | `<NavigationStack>`, `<NavigationSplitView>`, `<NavigationLink>`, `<TabView>`, `<Tab>` (`title`, `value`, `systemImage`, `image`, `badge`, `role="search"`), `<TabSection>` (`header`), `<HSplitView>`, `<VSplitView>` |
| **Liquid Glass (OS 26+)** | `<GlassEffectContainer spacing="...">` (material/transparent fallback on pre-26 & visionOS) |
| **Controls & Pickers** | `<Button>`, `<Toggle>`, `<Slider>` (`in`, `min`/`lowerBound`, `max`/`upperBound`, `step`), `<Stepper>`, `<Picker>`, `<DatePicker>`, `<MultiDatePicker>`, `<ColorPicker>`, `<Menu>`, `<Link>`, `<ShareLink>`, `<PasteButton>`, `<EditButton>`, `<RenameButton>`, `<SignInWithAppleButton>`, `<TextFieldLink>` |
| **Indicators & States** | `<ProgressView>`, `<Gauge>`, `<ContentUnavailableView>` |
| **Shapes & Graphics** | `<Color>`, `<Circle>`, `<Rectangle>`, `<RoundedRectangle>`, `<UnevenRoundedRectangle>`, `<Capsule>`, `<Ellipse>`, `<LinearGradient>`, `<RadialGradient>`, `<AngularGradient>`, `<MeshGradient>`, `<Canvas>` |
| **Toolbars** | `<ToolbarItem>`, `<ToolbarItemGroup>`, `<ToolbarTitleMenu>` |
| **visionOS Spatial** | `<RealityView>`, `<Model3D>`, `<Box>`, `<Sphere>`, `<Cylinder>`, `<Cone>`, `<Text3D>` |

### 13.2 Key Modern Modifier Groups

- **Layout & Chrome:** `padding`, `frame`, `fixedSize`, `layoutPriority`, `offset`, `position`, `zIndex`, `ignoresSafeArea`, `safeAreaInset`, `containerRelativeFrame`, `navigationTitle`, `navigationSubtitle`, `toolbar`, `searchable`, `refreshable`, `badge`.
- **Appearance & Liquid Glass (OS 26+):** `foregroundStyle`, `background`, `overlay`, `clipShape`, `mask`, `opacity`, `blur`, `shadow`, `tint`, `glassEffect(...)`, `glassEffectID(_:in:)`, `glassEffectUnion(id:namespace:)` (gracefully degrading to `.regularMaterial` / passthrough on pre-26 and visionOS).
- **Tab & Control Styles:** `buttonStyle`, `textFieldStyle`, `toggleStyle`, `pickerStyle`, `listStyle`, `tabViewStyle(.automatic | .sidebarAdaptable | .page | .tabBarOnly | .verticalPage | .grouped)`, `gaugeStyle`, `progressViewStyle`.
- **Declarative Animations & Motion:** `animation`, `transition`, `contentTransition`, `matchedGeometryEffect`, `symbolEffect`, `keyframeAnimator(keyframes: [...])`, `phaseAnimator(phases: [...])`, `scrollTransition(...)` (all honoring `accessibilityReduceMotion` and finite numeric bounds).
- **Presentation & Environment:** `sheet`, `fullScreenCover`, `popover`, `inspector`, `alert`, `confirmationDialog`, `environment(\.colorScheme | \.layoutDirection | \.isEnabled | \.locale, ...)`.

---

## 14. Platform & OS-Version Degradation Rules

Clients MUST compile cleanly and degrade gracefully across all 6 Apple platforms (`ios`, `ipados`, `macos`, `tvos`, `watchos`, `visionos`) and minimum OS floors (iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, visionOS 2+):

| Feature | Availability | Required Fallback Behavior |
|---|---|---|
| **Liquid Glass** (`<GlassEffectContainer>`, `glassEffect`, `glassEffectID`, `glassEffectUnion`) | iOS 26+, macOS 26+, tvOS 26+, watchOS 26+; **unavailable on visionOS** | `<GlassEffectContainer>` renders children transparently; `glassEffect` degrades to `.background(.regularMaterial, in: shape)` (passthrough for `.identity`); `glassEffectID`/`glassEffectUnion` pass through cleanly. |
| **Rich `<TextEditor rich="true">`** | iOS 26+, macOS 26+, visionOS 26+; unavailable on tvOS/watchOS | Falls back to plain `TextEditor(text:)` on OS 18–25 and `EmptyView()` on tvOS/watchOS. |
| **`.tabViewStyle(.sidebarAdaptable)`** | iOS 18+, iPadOS 18+, macOS 15+, tvOS 18+, visionOS 2+; **unavailable on watchOS** | Degrades cleanly to `.automatic` on watchOS. |
| **`.badge(...)` on `<Tab>` / views** | iOS, iPadOS, macOS, visionOS; **unavailable on tvOS/watchOS** | Omitted cleanly without diagnostics on tvOS/watchOS. |
| **Multi-window `window.open`** | macOS, iOS/iPadOS, visionOS | Falls back to host callback or in-place navigation on tvOS/watchOS. |
| **Spatial 3D views (`<RealityView>`, `<Model3D>`, primitives)** | visionOS | Logs platform-unavailable warning or renders fallback children on non-visionOS targets; servers SHOULD negotiate tailored markup via `Accept: ...; target=visionos`. |
| **Deprecated APIs** (`.cornerRadius()`, `.tabItem()`) | Deprecated in SwiftUI | Clients MAY support for backwards compatibility, but VML 2.0 documents SHOULD use `clipShape(.rect(cornerRadius: ...))` and `<Tab>` / `<TabSection>`. |

---

## 15. Custom Extensions & Error Recovery

### 15.1 Custom Views & Modifiers

Native apps MAY register custom views (`<ProfileCard>`, `<MapView>`, `<Chart>`) and custom modifiers (`cardStyle()`) in the client registry. Add-on packages (e.g., Swift Charts, MapKit, PhotoKit) register into the same runtime registry without modifying VML Core.

### 15.2 Deterministic Error Recovery (Resolving VML 1.0's Contradiction)

| Fault | Required Client Behavior | Diagnostic Code |
|---|---|---|
| **Unknown element tag** (e.g., `<FooWidget>`) | Render child views transparently inside a `Group` (do **not** distribute parent `style="..."` across every unrelated child). If a case-insensitive match exists (`<vstack>` → `<VStack>`), include the exact casing suggestion. | `FYRE-TAG-001` (unknown) / `FYRE-TAG-002` (casing mismatch) |
| **Throwing custom view builder** | Isolate the fault, render children fallback, leave sibling views unaffected. | `FYRE-VIEW-001` |
| **Unknown or unsupported modifier** | Skip that modifier; continue applying all remaining valid modifiers in `style="..."`. | `FYRE-MOD-001` |
| **Invalid modifier arguments / syntax** | Skip the malformed modifier call; apply remaining valid modifiers. | `FYRE-MOD-002` / `FYRE-MOD-004` |
| **Context-specific modifier ordering violation** | Warn and skip/degrade cleanly without crashing. | `FYRE-MOD-003` |
| **Missing template slot reference** | Warn and render `EmptyView()` for that slot. | `FYRE-TAG-003` |
| **Invalid attribute (e.g., `NaN`, inverted range)** | Warn and apply finite default or normalized range. | `FYRE-ATTR-001` |

---

## 16. Complete Examples

### 16.1 Live Login Screen (VML 2.0 with `<head>`, Lifecycle Templates, `<FontFace>`, and `<script>`)

```xml
<!doctype swiftui+vml>
<vml>
  <head>
    <title>Sign In</title>
    <link rel="manifest" href="/manifest.webmanifest"/>
    <FontFace
      family="BrandSans"
      src="/fonts/BrandSans-Bold.ttf"
      weight="bold"
      display="swap"
    />

    <VStack template="disconnected" presentation="overlay" spacing="8"
            style="padding(12).background(.regularMaterial, in: .rect(cornerRadius: 12, style: .continuous))">
      <HStack spacing="8">
        <Image systemName="wifi.slash" style="foregroundStyle(.orange)"/>
        <Text style="font(.caption).bold()">Offline — check your connection</Text>
        <Spacer/>
        <Button action="retry" style="buttonStyle(.bordered)">Retry</Button>
      </HStack>
    </VStack>

    <VStack template="error" presentation="replace" spacing="12" style="padding(24)">
      <Image systemName="exclamationmark.triangle.fill" style="font(.largeTitle).foregroundStyle(.red)"/>
      <Text style="font(.headline)">Unable to Load Sign In</Text>
      <Text context="statusCode" style="font(.caption).monospaced().foregroundStyle(.secondary)">Error</Text>
      <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary)">Please try again.</Text>
      <HStack spacing="10">
        <Button action="retry" style="buttonStyle(.borderedProminent)">Try Again</Button>
        <Button action="back" style="buttonStyle(.bordered)">Back</Button>
      </HStack>
    </VStack>

    <script type="module" src="/assets/liveview.js"></script>
  </head>
  <body>
    <NavigationStack>
      <VStack id="login-root" spacing="20" showAlert="false"
              style='padding(.top, 40).navigationTitle("Sign In").alert("Error", isPresented: $showAlert, actions: :alertActions, message: :alertMessage)'>
        <Image systemName="lock.circle.fill"
               style="resizable().frame(width: 72, height: 72).foregroundStyle(.blue)"/>

        <VStack spacing="14" style="padding(.horizontal)">
          <TextField id="email" prompt="Email" value=""
                     style="textFieldStyle(.roundedBorder).keyboardType(.emailAddress).textContentType(.emailAddress)"/>
          <SecureField id="password" prompt="Password" value=""
                       style="textFieldStyle(.roundedBorder).textContentType(.password)"/>
          <Toggle id="remember" isOn="false">Remember me</Toggle>
        </VStack>

        <Button id="sign-in" style="buttonStyle(.borderedProminent).padding(.horizontal)">
          <Text style="frame(maxWidth: .infinity)">Sign In</Text>
        </Button>

        <HStack style="padding(.horizontal)">
          <NavigationLink destination="/forgot-password" style="font(.footnote)">Forgot Password?</NavigationLink>
          <Spacer/>
          <NavigationLink destination="/signup" style="font(.footnote)">Create Account</NavigationLink>
        </HStack>

        <Spacer/>

        <Group template="alertActions">
          <Button id="dismiss-alert">OK</Button>
        </Group>
        <Text template="alertMessage">Invalid email or password.</Text>
      </VStack>
    </NavigationStack>
  </body>
</vml>
```

### 16.2 Modern iOS 26 / macOS 26 Tabs & Liquid Glass

```xml
<!doctype swiftui+vml>
<vml>
  <head>
    <title>Workspace</title>
  </head>
  <body>
    <TabView selection="inbox" style="tabViewStyle(.sidebarAdaptable)">
      <Tab title="Inbox" value="inbox" systemImage="tray.fill" badge="3">
        <NavigationStack>
          <GlassEffectContainer spacing="16">
            <HStack spacing="12" style="padding(16)">
              <Button id="compose" style="padding(.horizontal, 16).padding(.vertical, 10).glassEffect(.regular.tint(.blue).interactive(), in: .capsule)">
                <Label systemImage="square.and.pencil"><Text>Compose</Text></Label>
              </Button>
              <Button id="filter" style="padding(.horizontal, 16).padding(.vertical, 10).glassEffect(.regular.interactive(), in: .capsule)">
                <Label systemImage="line.3.horizontal.decrease"><Text>Filter</Text></Label>
              </Button>
            </HStack>
          </GlassEffectContainer>
        </NavigationStack>
      </Tab>

      <TabSection header="Notes">
        <Tab title="Drafts" value="drafts" systemImage="doc.text">
          <TextEditor id="note-editor" rich="true" format="markdown" value="# Draft Note" style="padding(16)"/>
        </Tab>
      </TabSection>

      <Tab value="search" role="search">
        <Text>Search results</Text>
      </Tab>
    </TabView>
  </body>
</vml>
```

---

# Appendix A: Companion Dialect Profile — Jetpack (`text/jetpack+vml`)

Because Part I (VML Core) is dialect-agnostic, Crane parses Jetpack VML (rendered exclusively via Jetpack Compose) identically to SwiftUI VML:

- **Media Type:** `text/jetpack+vml; target=android|tablet|foldable|wearos|androidtv|xr; os=...; color-scheme=...; locale=...`
- **Doctype:** `<!doctype jetpack+vml>`
- **Elements:** Exact PascalCase Compose composable names (`<Column>`, `<Row>`, `<Box>`, `<Text>`, `<Button>`, `<OutlinedTextField>`, `<LazyColumn>`, `<Scaffold>`, `<ModalBottomSheet>`).
- **`style` Attribute:** Compose `Modifier` chain syntax (e.g., `style="fillMaxWidth().padding(16.dp).clip(RoundedCornerShape(12.dp))"`), parsed by the Jetpack client.
- **Shared Core Contracts:** Identical `<vml>`/`<head>`/`<body>` envelope, `<script>`, `<FontFace>`, `<link rel="manifest">`, 4-tier `<head>` lifecycle templates (`launch`, `connecting`, `disconnected`, `error`, `presentation="overlay|replace"`, `action="retry|reload|back"`, `context="errorMessage|statusCode"`), DOM events, WAI-ARIA attributes, and PWA Service Worker boundary.

---

# Appendix B: Current `FyreSwiftUI` Conformance Matrix

Exact alignment of `liveview-client-swiftui` against VML 2.0:

| VML 2.0 Requirement | Status | Notes |
|---|---|---|
| `<vml>` / `<head>` / `<body>` envelope + safe `<!doctype swiftui+vml>` | **Implemented** | `LocalVMLParser`, `NodeView`, `FyreTabSession` |
| RFC 9110 `Accept: text/swiftui+vml; ...` (all 21 params + live sync) | **Implemented** | `FyreClientProfile`, `FyreView` |
| 4-tier `<head>` lifecycle templates + disk cache + `overlay`/`replace` | **Implemented** | `FyreLifecycleTemplates`, `FyreView` |
| Offline `<Button action="retry\|reload\|back">` & `<Text context="...">` | **Implemented** | `Button.swift`, `FyreLifecycleTemplateView` |
| PWA-aware `FyreConnectionState` & `setNetworkReachability` forwarding | **Implemented** | Client-side ready; live Service Worker/SW cache awaits Crane (`#1585`) |
| `<FontFace>` in `<head>` + CSS Fonts Level 4 matching | **Implemented** | `FyreFontRegistry` (`.ttf`/`.otf`/`.ttc`; WOFF2 awaits Crane) |
| Dot-chaining & `;` style separators, `$binding`, `keyPath`, ranges | **Implemented** | `ModifierSyntaxParser` |
| WAI-ARIA bridge, focus sync, scroll & geometry backchannel | **Implemented** | `FyreAccessibilityBridge`, `GeometrySnapshot` |
| Modern OS 26 SwiftUI views (`GlassEffectContainer`, `TabSection`, rich `TextEditor`, declarative animations) | **Implemented** | Verified 0 warnings across all 5 Apple SDKs |
| `:slotName` symbol syntax in `style="..."` | **Implemented** | `ModifierSyntaxParser`, `ViewReference` (accepts both `:slotName` and bare `slotName`) |
| `attr(name [type(<t>)][, fallback])` in `style="..."` | **Implemented** | `ModifierParser.parse(_:resolvingAttributesOf:)` + `NodeBinding` legacy alias |
| Single-quoted strings, `#hex`/`rgb()`/`hsl()`, `45deg`, `.mix()` inside `style="..."` | **Implemented** | `ModifierSyntaxParser`, `Color`, `Angle` |
| `<Slider in="0...1">`, `<Gauge in="0...1">`, `<ScrollView axis="...">` | **Implemented** | `FyreNumberParsing.parseNumericRange`, `Slider`, `Gauge`, `ScrollView` |
| `environment(\.locale, ...)` | **Implemented** | `EnvironmentModifier` (`Locale(identifier:)`, `Locale(...)`, `.current`, `.autoupdatingCurrent`, string shorthand) |
| External `<link rel="stylesheet" href="..."/>` & inline `<style>` (VSS 1.0) | **Implemented (Local Harness + Bridge Contract)** | `LocalVSSParser`, `LocalVSSEngine`, `RenderCommit.styleTable`, `FyreDialectCapabilities`, SwiftUI §11 partitioning ([VSS 1.0](https://gist.github.com/bcardarella/63441d4d051f586d9b0338a2e32b78c4)); live engine transport awaits Crane |
| Live `<script>`, Service Workers, Cache API, CDP/in-process bridge | **Blocked on Crane** | Tracked in `#1585`–`#1589`, `#1592`, `#1593` |
