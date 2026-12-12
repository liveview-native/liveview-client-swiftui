# View Style Sheets (VSS) Specification

**Version:** 1.0 (Draft)  
**Status:** Proposed Authoritative Specification  
**Media Types:** `text/<dialect>+vss` (e.g., `text/swiftui+vss`, `text/compose+vss`; generic `text/vss`)  
**Companion Specification:** View Markup Language (VML) 2.0

---

## Abstract

View Style Sheets (VSS) is a **UI-framework-agnostic stylesheet language** for styling live native user interface trees (such as VML documents rendered via SwiftUI, Jetpack Compose, UIKit, AppKit, WinUI, or other native toolkits) running inside a web engine (such as Crane).

VSS combines two proven ideas without forcing native UI toolkits into an HTML/CSS box model:

1. **A CSS-Standard Outer Layer (Framework-Agnostic):** Case-sensitive selectors, cascade layers (`@layer`), media queries (`@media`), capability queries (`@supports`), web font declarations (`@font-face`), nesting (`&`), interactive pseudo-classes (`:hover`, `:active`, `:focus`, `:disabled`), and inheritable design tokens (`--custom-properties` + `var()`).
2. **Ordered Native Modifier Bodies (Dialect-Defined):** Inside rule blocks, instead of CSS `property: value;` declarations, rules contain **ordered modifier statements** written directly in the target UI framework's native modifier syntax.

Because the outer layer is 100% framework-agnostic, a single browser engine (Crane) can fetch, PWA-cache, parse, match, cascade, resolve tokens, and expose DevTools inspection for **any** native UI framework — while each native client executes only its own real platform modifiers.

---

## Table of Contents

1. [Architecture & Design Principles](#1-architecture--design-principles)
2. [Conformance & Security](#2-conformance--security)
3. [Media Types, Loading & PWA Caching](#3-media-types-loading--pwa-caching)
4. [Lexical & Structural Overview](#4-lexical--structural-overview)
5. [Selectors & Case Sensitivity](#5-selectors--case-sensitivity)
6. [Rule Bodies: Tokens vs. Native Modifier Statements](#6-rule-bodies-tokens-vs-native-modifier-statements)
7. [Cascade, Ordering & Composition Semantics](#7-cascade-ordering--composition-semantics)
8. [Custom Properties (`--*`), `var()`, and `attr()` Substitution](#8-custom-properties---var-and-attr-substitution)
9. [At-Rules (`@layer`, `@media`, `@supports`, `@font-face`, `@import`)](#9-at-rules-layer-media-supports-font-face-import)
10. [CSS Nesting (`&`)](#10-css-nesting-)
11. [Dialect Post-Processing Contracts](#11-dialect-post-processing-contracts)
12. [Engine / Renderer Runtime Contract & DevTools](#12-engine--renderer-runtime-contract--devtools)
13. [Error Handling & Recovery](#13-error-handling--recovery)
14. [Formal Core Grammar (EBNF)](#14-formal-core-grammar-ebnf)
15. [Multi-Framework Examples (Non-Normative)](#15-multi-framework-examples-non-normative)

---

## 1. Architecture & Design Principles

### 1.1 Why Not Plain CSS?

Standard CSS models styling as an **unordered map of `property: value` pairs** targeting an HTML box layout engine (`display`, `margin`, `border`, `padding`, `flex`). That model breaks down on native UI frameworks:

- **Modifier order is semantic, not commutative.** In SwiftUI and Jetpack Compose, applying `padding(16)` *before* `background(blue)` paints a blue background including the 16pt inset; applying `background(blue)` *before* `padding(16)` paints blue only behind the content with 16pt empty margin outside. An unordered CSS property map cannot represent this without inventing synthetic abstractions.
- **Native frameworks have rich, typed, stateful modifiers.** Modifiers accept enums, shapes, materials, gradients, spring animations, platform styles, named slots, and reactive bindings that do not map cleanly onto flat CSS properties.
- **Native frameworks already ship first-class layout engines.** Wrapping SwiftUI or Compose in a CSS flexbox/grid re-implementation sacrifices native ergonomics, accessibility, Dynamic Type, haptics, and platform fidelity.

### 1.2 Why Keep CSS's Outer Shell?

While CSS's *property vocabulary* is HTML-specific, CSS's **stylesheet architecture** is battle-tested across the entire web ecosystem:

- Selectors (`#id`, `.class`, `[attr]`, combinators, `:hover`, `:focus`, `:disabled`, `:nth-child`, `:has`) decouple markup from presentation and work directly with every web framework (`class` / `className`, LiveView, htmx, Livewire, Hotwire, React, Svelte).
- `@layer` makes design systems and utility-class workflows deterministic.
- `@media` adapts cleanly to dark mode, reduced motion, dynamic type, orientation, and target device families.
- `@supports` enables clean feature detection across OS versions and platforms.
- `--custom-properties` (`var()`) provide inheritable, themeable, last-writer-wins design tokens.
- Standard HTTP caching, Service Workers, and Cache API cache stylesheets offline automatically.

### 1.3 Core Principles

1. **Framework-Agnostic Core:** The VSS parser, selector matcher, cascade engine, and `--var()` resolver MUST NOT hardcode SwiftUI, Jetpack Compose, or any other UI toolkit's modifier names.
2. **Ordered Functional Composition:** Modifier statements execute in deterministic order — never collapsed into an unordered property bag.
3. **Tokens Override, Modifiers Compose:** Values meant to be overridden across themes, breakpoints, or states use inheritable `--custom-properties`; modifier chains compose in cascade order.
4. **Zero Translation Tax:** Modifier calls inside VSS rule blocks use the exact same dialect grammar as inline `style="..."` attributes in the host markup language (e.g., VML 2.0).
5. **No Invented Web Paths:** Fetching, CORS, HTTP caching, Service Workers, `matchMedia`, pseudo-class state, and DevTools inspection flow through the browser engine's standard mechanisms.

### 1.4 Responsibility Boundary (VSS Engine vs. Native Dialect Renderer)

Everything not specific to a UI toolkit is owned by the browser engine (Crane); the native client owns only its own modifier syntax, execution, and platform capability answers:

| Layer | Owner |
|---|---|
| `<link rel="stylesheet">`, `<style>`, `@import`, CORS, HTTP/PWA cache, `Content-Type` dialect filtering | **VSS Engine (Crane)** |
| Outer lexing, `@layer`, `@media`, `@font-face`, CSS Nesting (`&`), brace disambiguation | **VSS Engine (Crane)** |
| Selector indexing, case-sensitive DOM matching, interactive pseudo-classes, incremental invalidation | **VSS Engine (Crane)** |
| Cascade sorting, `reset;`, `--*` inheritance, `var()` & `attr()` expansion, inline `style="..."` folding | **VSS Engine (Crane)** |
| Emitting pre-split / interned per-node modifier statements in `RenderCommit` + DevTools `CSS` domain | **VSS Engine (Crane)** |
| Parsing & applying dialect modifier statements + dialect ordering rules (e.g., SwiftUI `Text`/`Shape` partitioning) | **Native Dialect Renderer** |
| Publishing capability manifest & answering signature-level `@supports (...)` probes (memoized in engine) | **Native Dialect Renderer** |

---

## 2. Conformance & Security

### 2.1 Conformance Keywords

The key words `MUST`, `MUST NOT`, `REQUIRED`, `SHOULD`, `SHOULD NOT`, and `MAY` in this document are to be interpreted as described in RFC 2119.

### 2.2 Conformance Classes

- **VSS Engine (e.g., Crane):** Implements Sections 3–10 and 12–14: fetching, caching, parsing the outer VSS syntax, selector matching, `@layer`/`@media`/`@supports`/`@font-face`/`@import`, `--var()` inheritance & substitution, `attr()` DOM attribute substitution, inline `style="..."` folding, and producing a per-node ordered list of resolved modifier statements.
- **Dialect Renderer (e.g., SwiftUI client, Jetpack Compose client):** Parses and applies the resolved dialect modifier statements for its target UI framework, supplies its capability manifest / answers `@supports (...)` probes, and enforces any dialect post-processing rules (Section 11).

### 2.3 Security & Resource Bounds

Conformant VSS engines MUST enforce:

1. **Maximum `@import` depth:** MUST cap nested `@import` chains (RECOMMENDED: 8) and detect/break `@import` cycles.
2. **URL scheme sanitization:** `@import` and `@font-face` `src: url(...)` MUST reject unsafe schemes (`javascript:`, `vbscript:`, `file:` from remote origins) and enforce standard same-origin / CORS policies.
3. **Bounded parsing & expansion:** MUST enforce bounded nesting depth (RECOMMENDED: 64), bounded `var()` substitution depth/expansion size (preventing exponential "billion-laughs" `--a: var(--b) var(--b)` expansion!), and stylesheet byte budgets.
4. **Iterative evaluation:** Selector matching and stylesheet AST traversal MUST NOT risk call-stack overflow on deep DOM trees or deeply nested rules.

---

## 3. Media Types, Loading & PWA Caching

### 3.1 Media Types (RFC 6838 / RFC 6839)

VSS uses the `+vss` structured syntax suffix under `text/`:

| Media Type | Meaning |
|---|---|
| `text/swiftui+vss` | VSS stylesheet containing SwiftUI modifier statements |
| `text/compose+vss` | VSS stylesheet containing Jetpack Compose `Modifier` statements |
| `text/<dialect>+vss` | VSS stylesheet for any registered native UI dialect `<dialect>` |
| `text/vss` | Generic VSS stylesheet (dialect-agnostic token sheet such as `@font-face` + `:root { --* }`, or dialect inferred from the requesting document) |

Servers SHOULD serve `.vss` files with `charset=utf-8` (e.g., `Content-Type: text/swiftui+vss; charset=utf-8`).

### 3.2 Document Attachment

A host VML document loads external VSS stylesheets using the standard HTML/web `<link>` element (and MAY embed inline VSS using `<style>`):

```xml
<head>
  <!-- External VSS stylesheet (standard web <link> element) -->
  <link rel="stylesheet" type="text/swiftui+vss" href="/styles/app.vss"/>

  <!-- Inline VSS stylesheet -->
  <style type="text/swiftui+vss">
    .hero { font(.largeTitle); bold(); }
  </style>
</head>
```

> **Note:** VML 1.0's proprietary `<Style url="..."/>` element is dropped in favor of standard `<link rel="stylesheet" href="..."/>` and `<style>` so Crane, Service Workers, `<link rel="preload" as="style">`, and web framework asset helpers work natively with zero custom elements.

**Dialect Mismatch Rule:** If an external stylesheet declares a specific `Content-Type: text/<dialectA>+vss` that does not match the active renderer's dialect `<dialectB>` (and is not generic `text/vss`), the engine MUST skip applying its modifier rules (emitting an informational diagnostic) rather than feeding foreign modifiers into the wrong UI framework.

### 3.3 HTTP Caching & Progressive Web Apps (PWA)

External `.vss` resources are standard subresources fetched by the browser engine:

- They MUST participate in standard HTTP caching (`Cache-Control`, `ETag`, `Last-Modified`), Service Worker `fetch` interception, and Cache API offline storage.
- Stylesheet requests carry the engine's live `Accept` profile header (Section 4 of VML 2.0), enabling optional server-side negotiation when desired.
- Native clients MUST NOT build a separate ad-hoc `.vss` HTTP cache outside the browser engine.

---

## 4. Lexical & Structural Overview

- **Encoding:** UTF-8 (leading UTF-8 BOM ignored).
- **Comments:** Standard CSS block comments `/* ... */` are permitted anywhere whitespace is permitted and are stripped before rule parsing. Unclosed comments run to EOF. Line comments (`//`) are NOT part of VSS Core (preserving `https://...` unquoted URLs safely).
- **Whitespace:** ASCII spaces (`0x20`), tabs (`0x09`), and line breaks (`\n`, `\r`, `\f`) separate tokens. Whitespace inside modifier call arguments is permissive.
- **Case Sensitivity:**
  - **At-rule keywords** (`@media`, `@layer`, `@supports`, `@font-face`, `@import`), **pseudo-class names** (`:hover`, `:focus`), and **ASCII media feature names** (`prefers-color-scheme`, `target`) are ASCII case-insensitive (matching CSS).
  - **Type selectors** (`VStack`, `Button`, `LazyColumn`), **attribute names** (`systemName`, `isOn`), **class names** (`.CardPrimary`), **IDs** (`#MainNav`), **custom property names** (`--accentColor`), and **dialect modifier calls** (`foregroundStyle`, `fillMaxWidth`) are **strictly CASE-SENSITIVE**.

---

## 5. Selectors & Case Sensitivity

VSS adopts CSS Selectors Level 4 syntax with exact case-sensitive element and attribute matching:

### 5.1 Supported Selector Constructs

| Category | Syntax | Notes |
|---|---|---|
| **Type (Element)** | `VStack`, `Button`, `LazyColumn` | **Case-sensitive** exact match against DOM element tag name. |
| **Universal** | `*` | Matches any renderable element in `<body>`. |
| **Class** | `.card`, `.btn-primary` | Matches whitespace-separated tokens in the element's `class` attribute (case-sensitive). |
| **ID** | `#checkout-submit` | Matches element's `id` attribute (case-sensitive). |
| **Attribute** | `[disabled]`, `[role="destructive"]`, `[data-tier^="pro"]`, `[class~="active"]`, `[href$=".pdf"]`, `[title*="sale" i]` | Exact attribute-name match; supports `=`, `~=`, `|=`, `^=`, `$=`, `*=` and optional `i` / `s` value flags. |
| **Combinators** | `A B` (descendant), `A > B` (child), `A + B` (next-sibling), `A ~ B` (subsequent-sibling) | Standard CSS tree combinators over the live VML DOM. |
| **Logical** | `:is(...)`, `:where(...)`, `:not(...)`, `:has(...)` | Standard CSS specificity (`:where()` contributes `0`). |
| **Structural** | `:root`, `:first-child`, `:last-child`, `:only-child`, `:nth-child(An+B)`, `:nth-last-child(An+B)`, `:empty` | `:root` matches `<vml>` (or document root element in fragment mode). |
| **Interactive & State** | `:hover`, `:active`, `:focus`, `:focus-visible`, `:focus-within`, `:disabled`, `:enabled`, `:checked`, `:invalid`, `:placeholder-shown` | Driven by live DOM state and native input events (`:checked` matches boolean controls whose active state is on, e.g. `isOn="true"` or `checked`). |

### 5.2 Named Slot Pseudo-Element (`::slot(...)`) *(Optional Extension)*

Engines and dialects MAY support `::slot(slotName)` to target direct template-slot children of a host element without requiring extra wrapper classes:

```css
Section::slot(header) {
  /* Targets direct child(ren) with template="header" inside <Section> */
}
```

### 5.3 Specificity Calculation

Specificity follows CSS Selectors Level 4 identically as a 3-tuple `(A, B, C)`:

- `A`: count of ID selectors (`#id`)
- `B`: count of class selectors (`.foo`), attribute selectors (`[attr]`), and pseudo-classes (`:hover`, `:nth-child`)
- `C`: count of type selectors (`VStack`) and pseudo-elements (`::slot(...)`)
- `*`, combinators, and `:where(...)` contribute `(0, 0, 0)`.

---

## 6. Rule Bodies: Tokens vs. Native Modifier Statements

Inside any style rule block `{ ... }`, VSS allows exactly **four** constructs — with zero syntactic ambiguity:

1. **Custom Property Declaration** (begins with `--` followed by `:`):
   ```css
   --surface: #ffffff;
   --card-pad: 16;
   ```
2. **Modifier Statement** (one or more dialect modifier calls, terminated by `;` or closing `}`):
   ```css
   padding(var(--card-pad));
   background(var(--surface));
   /* Chained form is also valid as a single statement: */
   font(.headline).foregroundStyle(.primary);
   ```
3. **Reset Directive (`reset;`)** (clears modifier statements accumulated from lower-cascade rules before this rule; see Section 7.3):
   ```css
   .btn-unstyled {
     reset;
     buttonStyle(.plain);
   }
   ```
4. **Nested Rule or At-Rule** (starts with `&`, combinator, selector followed by `{`, or `@media`/`@supports`; see Section 10).

### 6.1 Unambiguous Tokenization Between Core and Dialect

The VSS Core parser does **not** need to understand SwiftUI or Jetpack Compose argument grammars to parse a `.vss` file:

- When inside a rule block and the next non-whitespace token is `--<ident>` followed by `:`, Core parses a **Custom Property Declaration** up to the balanced top-level `;` or `}`.
- When the next token is the standalone keyword `reset` followed by `;` or `}`, Core emits a **Reset Directive**.
- When scanning forward to the next balanced top-level `;` or `{` or `}`, if `{` is encountered first, Core parses a **Nested Rule**; otherwise Core captures the balanced token sequence up to `;` (or `}`) as an opaque **Dialect Modifier Statement** (recording any `var(...)` and `attr(...)` call spans inside it for Phase 2 substitution!).

**Brace Disambiguation Rule (`{ ... }`):** At statement level inside a rule body, `{` unconditionally opens a **Nested Rule** or nested at-rule block. Any dialect expression containing curly braces `{ ... }` (such as a dictionary literal or inline closure) MUST appear inside balanced parentheses `(...)` or brackets `[...]`; bare trailing-block syntax (e.g., `drawBehind { ... }`) is non-conforming inside VSS rule bodies so VSS Core never requires dialect-specific lookahead to distinguish a nested selector from a modifier call.

This design means **any new SwiftUI OS 27 modifier, Compose 2.0 modifier, or custom app modifier works in VSS with zero changes to Crane's VSS parser**.

---

## 7. Cascade, Ordering & Composition Semantics

This section defines the single most important behavioral difference between CSS and VSS.

### 7.1 Two-Phase Cascade Model

For each renderable element `E` in the DOM, the VSS engine computes its styles in two strictly ordered phases:

#### Phase 1 — Custom Properties (`--*`) (Last-Writer-Wins + Inheritance)

1. Start with the parent element's computed custom property map (for `:root`, start empty).
2. Collect all matching rules containing `--*` declarations and sort by standard CSS cascade precedence (lowest → highest):
   1. **Origin** (user-agent defaults < author stylesheets)
   2. **`@layer` order** (earlier declared layers < later declared layers < unlayered author rules)
   3. **Specificity** `(A, B, C)`
   4. **Source order** (earlier stylesheet/rule < later stylesheet/rule)
   5. **Inline custom properties** (`--*` declarations inside the element's inline `style="..."` attribute, if present)
3. Apply declarations in ascending order; **last declaration for the same `--name` wins**.

#### Phase 2 — Modifier Statements (Ordered Functional Composition)

1. Collect all matching rules containing modifier statements (or `reset;`) and sort by the **exact same ascending cascade order**:
   1. `@layer` order (earlier layers first → later layers → unlayered rules)
   2. Specificity `(A, B, C)` (lower specificity first → higher specificity)
   3. Source order (earlier rule first → later rule)
   4. **Inline `style="..."` attribute on the element** (always evaluated **last**, after all VSS rules)
2. Initialize an empty ordered list `M = []`.
3. For each matching rule in ascending cascade order:
   - For each statement in the rule in top-to-bottom source order:
     - If `reset;`: set `M = []` (clears prior accumulated modifiers from lower-cascade rules; does NOT clear `--*` custom properties).
     - Otherwise: perform `var(...)` and `attr(...)` substitution (Section 8) on the statement and **append** the resulting resolved modifier statement to `M`.
4. **Unified Inline `style="..."` Folding:** Process the element's inline `style="..."` attribute through the exact same Phase 2 pipeline (`reset;` handling, `var(...)` + `attr(...)` substitution, and statement splitting) and append its resolved modifier statements to `M` — **even when the document loads zero `<link rel="stylesheet">` or `<style>` blocks**. The native dialect renderer receives one unified resolved list `M` per node and MUST NOT have to merge external stylesheets with raw inline `style="..."` attributes separately.

### 7.2 Why Append + Tokens Beats Implicit Deduplication

Consider a reusable card class paired with a compact variant:

```css
/* Recommended pattern: parameterize overrideable values with --tokens */
.card {
  padding(var(--card-pad, 16));
  background(var(--card-bg, .background), in: .rect(cornerRadius: var(--card-radius, 14)));
}

.card.compact {
  --card-pad: 8;
  --card-radius: 10;
}
```

- Because `.card.compact` overrides `--card-pad` and `--card-radius` in **Phase 1**, `.card` emits **one** `padding(8)` and **one** `background(..., cornerRadius: 10)` — exact order preserved, zero duplicate padding stacked!
- Meanwhile, additive modifiers compose naturally:
  ```css
  .card.highlighted {
    overlay(.rect(cornerRadius: var(--card-radius, 14)).stroke(.blue, lineWidth: 2));
  }
  ```
  The highlight border wraps cleanly *outside* the card's padding and background.

### 7.3 Explicit `reset;` Escape Hatch

When a rule intentionally wants to discard modifiers from earlier layers or base classes (for example, an unstyled button variant overriding a base `Button` rule):

```css
@layer base {
  Button {
    padding(12);
    background(.gray.opacity(0.2));
  }
}

@layer utilities {
  .unstyled {
    reset;
    buttonStyle(.plain);
  }
}
```

`reset;` clears only `M` (modifiers accumulated before that point in cascade order). Inline `style="..."` still applies after all VSS rules.

---

## 8. Custom Properties (`--*`), `var()`, and `attr()` Substitution

### 8.1 Declaration & Naming

- Custom property names MUST begin with `--` followed by one or more XML/CSS identifier characters (`--accent`, `--spacing-md`, `--cardRadius`). Names are **case-sensitive**.
- Custom property values are arbitrary balanced token sequences (numbers, dimensions like `16.dp`, colors like `#2563eb`, dialect enums like `.ultraThinMaterial`, strings, or expressions referencing other `var()`s or `attr()`s).

### 8.2 `var()` Syntax & Resolution

```text
var( --custom-property-name )
var( --custom-property-name , <fallback-tokens> )
```

- Substitution occurs at **computed-value time** during Phase 2 inside the VSS engine (Crane), before the modifier statement is handed to the dialect renderer.
- If `--name` is defined on the element (or inherited from an ancestor) and is valid (not cyclic): substitute its resolved token sequence.
- If `--name` is undefined (or cyclic):
  - If `<fallback-tokens>` is provided, substitute `<fallback-tokens>` (recursively resolving any nested `var()` / `attr()` inside the fallback).
  - If no fallback is provided, the **containing modifier statement is marked invalid and skipped** (logging a diagnostic warning), while all other valid modifier statements in the rule still apply.
- **Cycle & Expansion Protection:** Engines MUST detect cyclic references (`--a: var(--b); --b: var(--a);`) and enforce a maximum substitution depth (RECOMMENDED: 32) and maximum expanded byte length per statement (RECOMMENDED: 4,096 bytes).

### 8.3 `attr()` DOM Attribute Substitution (VSS Core)

Following CSS Values and Units Level 5, VSS Core (Crane) resolves `attr(...)` expressions alongside `var(...)` against the matched element's live DOM attributes before delivering modifier statements to the native dialect renderer:

```text
attr( <attr-name> )
attr( <attr-name> type(<type-token>) )
attr( <attr-name> [ type(<type-token>) ]? , <fallback-tokens> )
```

Example:

```css
.badge {
  padding(attr(data-pad type(<number>), 8));
  background(attr(data-tint type(<color>), var(--brand-primary)));
}
```

Resolution rules:

1. **Exact Case Lookup:** `<attr-name>` matches the element's live DOM attribute using exact case-sensitive lookup (consistent with VML 2.0).
2. **Type Serialization:**
   - Default (omitted `type(...)`) or `type(<string>)`: substitutes a properly escaped quoted string literal (`"..."`).
   - `type(<number>)` / `type(<integer>)`: validates a finite numeric/integer attribute value and substitutes the raw numeric literal.
   - `type(<color>)` / `type(<angle>)` / `type(<url>)` / `type(<ident>)` / `type(*)`: validates/substitutes the token sequence for the target dialect.
3. **Missing or Invalid Attribute:** Substitutes `<fallback-tokens>` if provided (recursively resolving `var()`/`attr()` inside the fallback); otherwise marks only the containing modifier statement invalid and logs a diagnostic warning.
4. **Automatic Reactivity:** Because VSS Core owns `attr()` expansion, mutating any attribute referenced by `attr(...)` on element `E` MUST automatically mark `E` dirty for incremental style recomputation without requiring the native renderer to parse `attr()` syntax or track attribute dependencies.

---

## 9. At-Rules (`@layer`, `@media`, `@supports`, `@font-face`, `@import`)

### 9.1 `@layer` (Cascade Layers)

Follows CSS Cascading and Inheritance Level 5 identically:

```css
/* Declare explicit layer order upfront (lowest -> highest priority) */
@layer tokens, base, components, utilities;

@layer utilities {
  .hidden { opacity(0); }
}

@layer components {
  .card { opacity(1); }
}
```

Unlayered rules ALWAYS have higher cascade priority than layered rules.

### 9.2 `@media` (Responsive & Platform Queries)

VSS supports standard CSS Media Queries Level 4/5 syntax (`and`, `or`, `not`, range syntax `width >= 768px`) combining standard web features with native platform features aligned with VML 2.0's `Accept` profile:

| Media Feature | Standard / Native | Example Values |
|---|---|---|
| `prefers-color-scheme` | Standard CSS | `light`, `dark` |
| `prefers-reduced-motion` | Standard CSS | `no-preference`, `reduce` |
| `prefers-contrast` | Standard CSS | `no-preference`, `more`, `less` |
| `prefers-reduced-transparency` | Standard CSS | `no-preference`, `reduce` |
| `orientation` | Standard CSS | `portrait`, `landscape` |
| `width` / `min-width` / `max-width` / `height` | Standard CSS | Logical points/dp (`min-width: 768px`, `width >= 600px`) |
| `color-gamut` | Standard CSS | `srgb`, `p3`, `rec2020` |
| `hover` / `pointer` | Standard CSS | `hover: hover\|none`, `pointer: fine\|coarse\|none` |
| `target` | Native Platform | `ios`, `ipados`, `macos`, `tvos`, `watchos`, `visionos`, `android`, `wearos`, `androidtv` |
| `input` | Native Platform | `touch`, `pointer`, `focus`, `crown`, `gaze` |
| `h-size` / `v-size` | Native Platform | `compact`, `regular` |
| `spatial` | Native Platform | `none`, `window`, `volume`, `immersive` |
| `dir` | Native Platform | `ltr`, `rtl` |
| `os` | Native Platform | Numeric version comparison (`os >= 26.0`, `os >= 18.0`) |

### 9.3 `@supports` (Native Capability & Modifier Queries)

Unlike CSS `@supports (property: value)`, VSS `@supports` queries the active dialect renderer's **registered capabilities** — eliminating brittle OS-version checks:

```css
/* Check whether a modifier (or specific signature) is supported on the current OS & device */
@supports (glassEffect()) {
  .floating-bar {
    glassEffect(.regular.interactive(), in: .capsule);
  }
}

@supports not (glassEffect()) {
  .floating-bar {
    background(.regularMaterial, in: .capsule);
  }
}

/* Check whether a view element is registered in the active client */
@supports (element(GlassEffectContainer)) and (target: ios) {
  .glass-group { padding(8); }
}

/* Check whether a modifier supports a specific argument syntax */
@supports (tabViewStyle(.sidebarAdaptable)) {
  TabView.main { tabViewStyle(.sidebarAdaptable); }
}
```

Evaluation rules:
- `@supports (<modifier-call>)`: Returns `true` iff the active dialect renderer recognizes and supports executing that modifier call natively on the current platform & OS version (not merely as a no-op fallback!).
- `@supports (element(<ElementName>))`: Returns `true` iff `<ElementName>` is registered and supported on the current platform & OS version.
- Supports `not (...)`, `(...) and (...)`, and `(...) or (...)` combinators.
- Unknown or unparseable `@supports` conditions evaluate to `false` (never crash!).

**Capability Manifest & Memoization Contract:** To avoid synchronous bridge/FFI overhead during stylesheet parsing, the native dialect renderer SHOULD publish a flat capability manifest (supported element names and modifier names) to the VSS engine at session initialization for O(1) local lookup. For argument-specific signature probes (such as `@supports (tabViewStyle(.sidebarAdaptable))`), the VSS engine MAY query the dialect renderer's capability oracle and MUST memoize the boolean result per `(dialect, OS profile, normalized query)` for the lifetime of the session.

### 9.4 `@font-face` (Web Fonts)

Uses standard CSS Fonts Level 4 descriptors:

```css
@font-face {
  font-family: "BrandDisplay";
  src: url("/fonts/BrandDisplay-Bold.ttf") format("truetype"),
       url("/fonts/BrandDisplay-Bold.woff2") format("woff2");
  font-weight: 700;
  font-style: normal;
  font-display: swap;
}
```

Supported descriptors: `font-family` (REQUIRED), `src` (REQUIRED), `font-weight` (`100`–`900`, `normal`, `bold`, or range `100 900`), `font-style` (`normal`, `italic`, `oblique`), `font-display` (`auto`, `block`, `swap`, `fallback`, `optional`). Fonts declared via `@font-face` in VSS feed the exact same engine/platform font registry as `<FontFace>` elements in VML `<head>`.

### 9.5 `@import`

```css
@import url("./tokens.vss") layer(tokens);
@import url("./watch.vss") layer(overrides) (target: watchos);
```

`@import` rules MUST precede all other rules except `@charset` and empty `@layer` statements (matching CSS).

---

## 10. CSS Nesting (`&`)

VSS supports CSS Nesting Level 1 inside style rules, keeping state variants and responsive tweaks co-located with their component:

```css
.card {
  padding(var(--card-pad, 16));

  &:hover {
    scaleEffect(1.01);
  }

  & > Text.title {
    font(.headline);
    bold();
  }

  @media (prefers-color-scheme: dark) {
    --card-bg: #1e293b;
  }
}
```

Nesting desugars identically to CSS Nesting Level 1 (`&` represents the parent selector wrapped in `:is(...)` for specificity).

---

## 11. Dialect Post-Processing Contracts

While VSS Core guarantees deterministic left-to-right modifier ordering, some native UI frameworks impose **compile-time type constraints** on modifier ordering. Dialect profiles MAY define a deterministic post-processing step on the final composed modifier list `M`:

### Example: SwiftUI Context-Specific Modifier Partitioning (`text/swiftui+vss`)

In SwiftUI, `Text`, `Image`, `AsyncImage`, and `Shape` have specialized modifier overloads (`bold()`, `italic()`, `resizable()`, `renderingMode(...)`, `fill(...)`, `stroke(...)`, `trim(...)`) that return `Text`/`Image`/`Shape` rather than `some View`, and therefore MUST run before general `View` modifiers (`padding()`, `background()`, `frame()`).

When multiple **separate** VSS rules match a `<Text>`, `<Image>`, or `Shape` node (e.g., a base `.padded` rule adds `padding(8)` and a higher-specificity `.title` rule adds `bold()`):

- Within a **single** rule (or inline `style="..."`), modifiers retain strict author order (out-of-order context modifiers emit `FYRE-MOD-003`).
- Across **merged** rules, a SwiftUI renderer MAY partition strictly context-specific modifiers (`Text`/`Image`/`Shape` modifiers) ahead of general `View` modifiers — preserving relative order within each bucket — so utility classes compose cleanly without silently dropping `bold()` or `resizable()`.

Dialects whose modifier pipelines are uniformly typed (such as Jetpack Compose's `Modifier` chain) need no partitioning — `M` applies straight through in exact cascade order.

---

## 12. Engine / Renderer Runtime Contract & DevTools

### 12.1 Style Computation & Incremental Invalidation

In a Crane-backed runtime:

1. **Parsing & Indexing:** Crane parses each loaded `.vss` sheet into an indexed rule set (keyed by rightmost ID, class, tag, or universal selector) plus `@media` / `@supports` guards.
2. **Change Reactivity:** Re-computation triggers incrementally only for affected subtrees when:
   - DOM structure, `class`, `id`, inline `style`, or any attribute referenced by a selector or `attr(...)` mutates,
   - Interactive pseudo-classes (`:hover`, `:active`, `:focus`, `:disabled`, `:checked`) change,
   - Environment / `@media` inputs (color scheme, viewport size, orientation, dynamic type, spatial mode) change, or
   - A `<link rel="stylesheet">` or inline `<style>` element is added, removed, or reloaded.
3. **Pre-Split Statement Delivery & Interning:** For each node whose resolved modifier list `M` changed, Crane SHOULD transmit `M` in the atomic `RenderCommit` as an **ordered list of pre-split individual modifier statements** (e.g., `["padding(16)", "background(#ffffff)"]`), rather than concatenating all matched rules into a single opaque string. Engines MAY intern unique statement strings into a session- or commit-scoped string table and transmit compact integer statement IDs per node.
   - **Why:** In large virtualized lists (`List`, `LazyVStack`, `LazyColumn`), hundreds of sibling rows resolve to identical modifier statements. Statement-level delivery lets native renderers cache parsed modifier structs in O(1) per unique statement string/ID, preserves exact statement boundaries for single-statement error recovery, and avoids redundant re-tokenization on the native side.
   - Nodes whose resolved `M` is unchanged incur zero commit payload and zero renderer re-parsing.

### 12.2 DevTools Integration

Because VSS uses CSS's outer structure:

- Matched VSS rules, `@layer` names, selector specificity, resolved `--var()` token values, and `@media`/`@supports` evaluation state map cleanly onto Chrome DevTools' `CSS` domain (Styles inspector pane) for live debugging and hot editing.

---

## 13. Error Handling & Recovery

Following CSS's forward-compatible parsing principle ("ignore what you don't understand, never break what you do"):

1. **Invalid selector in a selector list:** Skip the invalid selector (or rule block up to matching `}`), emit a warning diagnostic, and continue parsing subsequent rules.
2. **Invalid or unsupported modifier statement:** Skip only that modifier statement (up to `;` or `}`), emit a diagnostic (`FYRE-MOD-001` / `FYRE-MOD-002` / `FYRE-MOD-004`), and apply all remaining valid modifier statements in the rule.
3. **Unresolved `var(--missing)` or missing/invalid `attr(...)` without fallback:** Skip only the affected modifier statement and log a warning.
4. **Unknown `@at-rule`:** Skip cleanly to the matching `;` or `{ ... }` block without aborting the stylesheet.
5. **Failed external `.vss` fetch (404/500/offline miss):** Log a network/style warning; the VML document MUST still render with its remaining loaded stylesheets and inline `style="..."` attributes.

---

## 14. Formal Core Grammar (EBNF)

```ebnf
Stylesheet      = [ BOM ] , { WS | Comment | AtRule | QualifiedRule } ;

AtRule          = ImportRule | LayerRule | MediaRule | SupportsRule | FontFaceRule | GenericAtRule ;

ImportRule      = "@import" , WS , ( String | UrlFunc ) ,
                  [ WS , "layer" , [ "(" , LayerName , ")" ] ] ,
                  [ WS , "supports(" , SupportsCond , ")" ] ,
                  [ WS , MediaQueryList ] , WS? , ";" ;

LayerRule       = "@layer" , WS? , LayerNameList , WS? , ";"
                | "@layer" , [ WS , LayerName ] , WS? , "{" , StylesheetBody , "}" ;
LayerNameList   = LayerName , { WS? , "," , WS? , LayerName } ;
LayerName       = IDENT , { "." , IDENT } ;

MediaRule       = "@media" , WS , MediaQueryList , WS? , "{" , StylesheetBody , "}" ;
SupportsRule    = "@supports" , WS , SupportsCond , WS? , "{" , StylesheetBody , "}" ;
FontFaceRule    = "@font-face" , WS? , "{" , { WS | Comment | CssDescriptor } , "}" ;
GenericAtRule   = "@" , IDENT , BalancedPrelude , ( ";" | "{" , BalancedBlock , "}" ) ;

StylesheetBody  = { WS | Comment | AtRule | QualifiedRule } ;
QualifiedRule   = SelectorList , WS? , "{" , RuleBody , "}" ;

RuleBody        = { WS | Comment | RuleItem } ;
RuleItem        = CustomPropDecl
                | ResetStmt
                | NestedAtRule
                | NestedRule
                | ModifierStmt ;

CustomPropDecl  = "--" , IDENT , WS? , ":" , BalancedValue , ( ";" | &("}") ) ;
ResetStmt       = "reset" , WS? , ( ";" | &("}") ) ;
NestedAtRule    = ( MediaRule | SupportsRule | LayerRule ) ;   (* Inside rules, bodies allow RuleBody *)
NestedRule      = NestedSelectorList , WS? , "{" , RuleBody , "}" ;

(* Opaque to VSS Core; balanced tokens handed to the Dialect Renderer after var()/attr() substitution.
   Curly braces { ... } are permitted inside (...) or [...], never bare at statement level. *)
ModifierStmt    = ModifierToken , { ModifierToken } , ( ";" | &("}") ) ;
ModifierToken   = VarFunc
                | AttrFunc
                | "(" , { BalancedToken } , ")"
                | "[" , { BalancedToken } , "]"
                | String
                | AnyTokenExceptSemicolonOrBrace ;

VarFunc         = "var(" , WS? , "--" , IDENT , [ WS? , "," , WS? , BalancedValue ] , WS? , ")" ;
AttrFunc        = "attr(" , WS? , IDENT , [ WS , "type(" , WS? , AttrType , WS? , ")" ] ,
                  [ WS? , "," , WS? , BalancedValue ] , WS? , ")" ;
AttrType        = "<string>" | "<number>" | "<integer>" | "<color>" | "<angle>" | "<url>" | "<ident>" | "*" ;

SupportsCond    = "not" , WS , SupportsInParens
                | SupportsInParens , { WS , ( "and" | "or" ) , WS , SupportsInParens } ;
SupportsInParens = "(" , WS? , ( SupportsCond | ElementQuery | ModifierQuery ) , WS? , ")" ;
ElementQuery    = "element(" , WS? , IDENT , WS? , ")" ;
ModifierQuery   = BalancedModifierCall ;

SelectorList    = ComplexSelector , { WS? , "," , WS? , ComplexSelector } ;
```

---

## 15. Multi-Framework Examples (Non-Normative)

### 15.1 Shared Framework-Agnostic Design Tokens (`tokens.vss` — `text/vss`)

Because `@font-face`, `@layer`, `@media`, and `--custom-properties` belong to **VSS Core**, one token stylesheet can be shared across Apple (SwiftUI) and Android (Jetpack Compose) apps unchanged:

```css
/* Content-Type: text/vss */
@layer tokens;

@font-face {
  font-family: "AcmeDisplay";
  src: url("/fonts/AcmeDisplay-Bold.ttf") format("truetype");
  font-weight: 700;
  font-display: swap;
}

@layer tokens {
  :root {
    --brand-primary: #2563eb;
    --surface-card: #ffffff;
    --text-muted: #64748b;
    --radius-card: 14;
    --pad-card: 16;
  }

  @media (prefers-color-scheme: dark) {
    :root {
      --brand-primary: #60a5fa;
      --surface-card: #111827;
      --text-muted: #94a3b8;
    }
  }

  @media (target: watchos), (target: wearos) {
    :root {
      --radius-card: 10;
      --pad-card: 8;
    }
  }
}
```

---

### 15.2 SwiftUI Dialect Stylesheet (`swiftui.vss` — `text/swiftui+vss`)

```css
/* Content-Type: text/swiftui+vss */
@import url("./tokens.vss") layer(tokens);
@layer tokens, base, components, utilities;

@layer components {
  .card {
    padding(var(--pad-card));
    background(var(--surface-card), in: .rect(cornerRadius: var(--radius-card), style: .continuous));
    shadow(color: .black.opacity(0.08), radius: 8, y: 2);
  }

  .card.compact {
    --pad-card: 10;
    --radius-card: 10;
  }

  Text.heading {
    font(.custom("AcmeDisplay", size: 24));
    foregroundStyle(.primary);
  }

  Text.caption {
    font(.caption);
    foregroundStyle(var(--text-muted));
  }

  Button.primary {
    buttonStyle(.borderedProminent);
    tint(var(--brand-primary));

    &:hover    { scaleEffect(1.02); }
    &:active   { scaleEffect(0.97); }
    &:disabled { opacity(0.45); }
  }

  @supports (glassEffect()) {
    .floating-pill {
      padding(.horizontal, 14);
      padding(.vertical, 8);
      glassEffect(.regular.interactive(), in: .capsule);
    }
  }

  @supports not (glassEffect()) {
    .floating-pill {
      padding(.horizontal, 14);
      padding(.vertical, 8);
      background(.regularMaterial, in: .capsule);
    }
  }
}

@layer utilities {
  .full-width { frame(maxWidth: .infinity); }
  .hidden     { opacity(0); }
}
```

**Matching SwiftUI VML markup:**

```xml
<VStack class="card" spacing="12">
  <Text class="heading">Quarterly Revenue</Text>
  <Text class="caption">Updated moments ago</Text>
  <Button class="primary full-width">View Report</Button>
</VStack>
```

---

### 15.3 Jetpack Compose Dialect Stylesheet (`compose.vss` — `text/compose+vss`)

The **exact same VSS Core engine**, `@layer`, `@media`, `:hover`/`:disabled`, and imported `tokens.vss`, paired with Jetpack Compose's native `Modifier` calls:

```css
/* Content-Type: text/compose+vss */
@import url("./tokens.vss") layer(tokens);
@layer tokens, base, components, utilities;

@layer components {
  .card {
    fillMaxWidth();
    shadow(elevation: 4.dp, shape: RoundedCornerShape(var(--radius-card).dp));
    clip(RoundedCornerShape(var(--radius-card).dp));
    background(var(--surface-card));
    padding(var(--pad-card).dp);
  }

  .card.compact {
    --pad-card: 10;
    --radius-card: 10;
  }

  Text.heading {
    fontFamily("AcmeDisplay");
    fontSize(24.sp);
    fontWeight(FontWeight.Bold);
  }

  Text.caption {
    fontSize(12.sp);
    color(var(--text-muted));
  }

  Button.primary {
    containerColor(var(--brand-primary));

    &:disabled { alpha(0.45f); }
  }

  @media (target: androidtv) {
    .card:focus {
      border(width: 3.dp, color: var(--brand-primary), shape: RoundedCornerShape(var(--radius-card).dp));
      scale(1.04f);
    }
  }
}

@layer utilities {
  .full-width { fillMaxWidth(); }
  .hidden     { alpha(0f); }
}
```

**Matching Jetpack Compose VML markup:**

```xml
<Column class="card" verticalArrangement="spacedBy(12.dp)">
  <Text class="heading">Quarterly Revenue</Text>
  <Text class="caption">Updated moments ago</Text>
  <Button class="primary full-width"><Text>View Report</Text></Button>
</Column>
```

---

### 15.4 Any Future Native Dialect (Example: Declarative Desktop / WinUI / GTK / Custom Toolkit)

Because VSS Core treats modifier statements as balanced dialect token streams after `var()` expansion, onboarding a new UI toolkit requires **zero changes to VSS Core**:

1. Register a media type `text/<toolkit>+vss`.
2. Provide a dialect parser for the toolkit's modifier statements.
3. Implement `@supports (...)` capability lookup against the toolkit's runtime registry.
4. Consume the per-node ordered modifier sequence emitted by Crane's VSS engine.

---

**End of Specification**
