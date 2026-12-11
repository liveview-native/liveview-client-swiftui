import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';

import {
  VML_NS,
  VML_MEDIA_TYPE,
  VML_TAGS,
  Fragment,
  createRoot,
  flushSync,
  createFyreHostConfig,
  createReactReconciler,
  createStandaloneRoot,
  flushStandaloneSync,
  vml,
  vmlTag,
  modifiers,
  renderToVML,
  serializeDOMToVML,
  VStack,
  HStack,
  ZStack,
  Text,
  Button,
  TextField,
  Toggle,
  Slider,
  List,
  NavigationStack,
  ScrollView,
  Image,
  AsyncImage,
  FontFace,
  GlassEffectContainer,
  TabView,
  Tab,
  TabSection,
  RealityView,
  RoundedRectangle,
} from '../src/index.js';
import { jsx, jsxs, createVMLPortal } from '../src/jsx-runtime.js';
import { useState, useRef, useEffect } from '../src/standalone.js';

/**
 * Dual-behavior XML/HTML DOM harness:
 * - `createElement` intentionally lowercases tags (simulating HTML DOM)
 * - `createElementNS(VML_NS, tagName)` preserves exact PascalCase (simulating Crane / XML DOM)
 */
class MockDOMNode {
  constructor(nodeType, ownerDocument) {
    this.nodeType = nodeType;
    this.ownerDocument = ownerDocument;
    this.parentNode = null;
    this.childNodes = [];
  }

  get firstChild() {
    return this.childNodes[0] || null;
  }

  get nextSibling() {
    if (!this.parentNode) return null;
    const idx = this.parentNode.childNodes.indexOf(this);
    return idx >= 0 && idx + 1 < this.parentNode.childNodes.length
      ? this.parentNode.childNodes[idx + 1]
      : null;
  }

  appendChild(child) {
    if (child.parentNode) {
      child.parentNode.removeChild(child);
    }
    child.parentNode = this;
    this.childNodes.push(child);
    return child;
  }

  insertBefore(child, beforeChild) {
    if (!beforeChild) {
      return this.appendChild(child);
    }
    if (child.parentNode) {
      child.parentNode.removeChild(child);
    }
    const idx = this.childNodes.indexOf(beforeChild);
    if (idx === -1) {
      throw new Error('insertBefore reference child not found');
    }
    child.parentNode = this;
    this.childNodes.splice(idx, 0, child);
    return child;
  }

  removeChild(child) {
    const idx = this.childNodes.indexOf(child);
    if (idx === -1) {
      throw new Error('removeChild target not found');
    }
    child.parentNode = null;
    this.childNodes.splice(idx, 1);
    return child;
  }
}

class MockTextNode extends MockDOMNode {
  constructor(text, ownerDocument) {
    super(3, ownerDocument);
    this.nodeValue = String(text);
  }
}

class MockElement extends MockDOMNode {
  constructor(tagName, namespaceURI, ownerDocument) {
    super(1, ownerDocument);
    this.tagName = tagName;
    this.localName = tagName;
    this.namespaceURI = namespaceURI;
    this.attributes = new Map();
    this._listeners = new Map();
    this.value = '';
    this.checked = false;
    this.focused = false;
  }

  get textContent() {
    return this.childNodes
      .map((n) => (n.nodeType === 3 ? n.nodeValue : n.textContent || ''))
      .join('');
  }

  set textContent(val) {
    for (const child of [...this.childNodes]) {
      this.removeChild(child);
    }
    if (val !== '') {
      this.appendChild(this.ownerDocument.createTextNode(String(val)));
    }
  }

  setAttribute(name, value) {
    this.attributes.set(name, String(value));
  }

  getAttribute(name) {
    return this.attributes.has(name) ? this.attributes.get(name) : null;
  }

  removeAttribute(name) {
    this.attributes.delete(name);
  }

  hasAttribute(name) {
    return this.attributes.has(name);
  }

  addEventListener(type, fn, capture = false) {
    const key = `${type}:${Boolean(capture)}`;
    if (!this._listeners.has(key)) {
      this._listeners.set(key, new Set());
    }
    this._listeners.get(key).add(fn);
  }

  removeEventListener(type, fn, capture = false) {
    const key = `${type}:${Boolean(capture)}`;
    this._listeners.get(key)?.delete(fn);
  }

  listenerCount(type, capture = false) {
    return this._listeners.get(`${type}:${Boolean(capture)}`)?.size || 0;
  }

  totalListenerCount() {
    let total = 0;
    for (const set of this._listeners.values()) {
      total += set.size;
    }
    return total;
  }

  dispatchEvent(event) {
    const evt = { ...event, target: event.target || this, currentTarget: this };
    for (const capture of [true, false]) {
      const set = this._listeners.get(`${evt.type}:${capture}`);
      if (!set) continue;
      for (const fn of [...set]) {
        fn(evt);
      }
    }
    return true;
  }

  focus() {
    this.focused = true;
    this.ownerDocument.activeElement = this;
  }
}

class MockXMLDocument extends MockDOMNode {
  constructor() {
    super(9, null);
    this.ownerDocument = this;
    this.activeElement = null;
    this.createElementNSCalls = [];
  }

  // Simulates HTML lowercasing if called instead of createElementNS.
  createElement(tagName) {
    return new MockElement(String(tagName).toLowerCase(), 'http://www.w3.org/1999/xhtml', this);
  }

  // Simulates Crane / XML DOM preserving exact PascalCase tag names in VML_NS.
  createElementNS(namespaceURI, qualifiedName) {
    this.createElementNSCalls.push({ namespaceURI, qualifiedName });
    return new MockElement(qualifiedName, namespaceURI, this);
  }

  createTextNode(text) {
    return new MockTextNode(text, this);
  }
}

test('real React reconciler preserves exact PascalCase SwiftUI 26 tags via createElementNS(VML_NS, tagName)', () => {
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const root = createRoot(container);
  const CustomCard = vmlTag('SparkleCard');

  assert.equal(VML_MEDIA_TYPE, 'text/swiftui+vml');
  assert.equal(VML_TAGS.FontFace, 'FontFace');
  assert.equal(VML_TAGS.GlassEffectContainer, 'GlassEffectContainer');
  assert.equal(VML_TAGS.TabSection, 'TabSection');
  assert.equal(VML_TAGS.RealityView, 'RealityView');

  flushSync(() => {
    root.render(
      jsxs(NavigationStack, {
        navigationTitle: 'Home',
        children: [
          jsx(FontFace, {
            family: 'StarterDisplay',
            src: 'https://fonts.example.com/Inter-Bold.ttf',
            weight: 'bold',
            fontStyle: 'normal',
          }),
          jsxs(GlassEffectContainer, {
            spacing: 12,
            children: [
              vml(
                VStack,
                { spacing: 8, style: modifiers('padding(16)', '.background(.thinMaterial)') },
                vml(HStack, null, vml(Text, null, 'Hello'), vml(Image, { systemName: 'sparkles' })),
                vml(ZStack, null, vml(AsyncImage, { url: 'https://example.com/hero.png' })),
                vml(
                  TabView,
                  { selection: 'inbox' },
                  vml(
                    TabSection,
                    { header: 'Mail' },
                    vml(Tab, { value: 'inbox', systemImage: 'tray' }, vml(List, null, vml(Text, null, 'Message')))
                  )
                ),
                vml(RealityView, { src: 'scene.usdz' }),
                vml(CustomCard, { id: 'custom-1' }, 'Custom')
              ),
            ],
          }),
        ],
      })
    );
  });

  const navStack = container.firstChild;
  assert.equal(navStack.tagName, 'NavigationStack');
  assert.equal(navStack.namespaceURI, VML_NS);

  const [fontFaceEl, glassEl] = navStack.childNodes;
  assert.equal(fontFaceEl.tagName, 'FontFace');
  assert.equal(fontFaceEl.getAttribute('fontStyle'), 'normal');
  assert.equal(glassEl.tagName, 'GlassEffectContainer');

  const vstack = glassEl.firstChild;
  assert.equal(vstack.tagName, 'VStack');
  assert.equal(vstack.getAttribute('style'), 'padding(16).background(.thinMaterial)');
  assert.equal(vstack.childNodes[2].tagName, 'TabView');
  assert.equal(vstack.childNodes[2].firstChild.tagName, 'TabSection');
  assert.equal(vstack.childNodes[2].firstChild.firstChild.tagName, 'Tab');
  assert.equal(vstack.childNodes[3].tagName, 'RealityView');
  assert.equal(vstack.childNodes[4].tagName, 'SparkleCard');

  assert.ok(doc.createElementNSCalls.length >= 12);
  for (const call of doc.createElementNSCalls) {
    assert.equal(call.namespaceURI, VML_NS);
  }

  flushSync(() => root.unmount());
  assert.equal(container.childNodes.length, 0);
});

test('modifiers() helper, style diffing, CSS object rejection, camelCase attrs, and boolean semantics', () => {
  assert.equal(
    modifiers('padding(16)', true && 'bold()', false && 'italic()', null, undefined, '.foregroundStyle(.blue)'),
    'padding(16).bold().foregroundStyle(.blue)'
  );
  assert.equal(modifiers(['padding(8)', ['.background(.thinMaterial)', '']]), 'padding(8).background(.thinMaterial)');
  assert.equal(modifiers(false, null, undefined, ''), '');

  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const root = createStandaloneRoot(container);

  root.render(
    vml(
      ScrollView,
      {
        navigationTitle: 'Settings',
        scrollDisabled: true,
        showsIndicators: false,
        style: modifiers('padding(16)', 'foregroundStyle(.blue)'),
      },
      vml(RoundedRectangle, { cornerRadius: 16 }),
      vml(Text, { dateStyle: 'relative' }, '2026-12-11T00:00:00Z'),
      vml(Button, { disabled: true }, 'Locked'),
      vml(Toggle, { isOn: false, 'aria-expanded': false }, 'Alerts')
    )
  );

  const scrollEl = container.firstChild;
  assert.equal(scrollEl.getAttribute('navigationTitle'), 'Settings');
  assert.equal(scrollEl.getAttribute('scrollDisabled'), 'true');
  assert.equal(scrollEl.getAttribute('showsIndicators'), 'false');
  assert.equal(scrollEl.getAttribute('style'), 'padding(16).foregroundStyle(.blue)');
  assert.equal(scrollEl.childNodes[0].getAttribute('cornerRadius'), '16');
  assert.equal(scrollEl.childNodes[1].getAttribute('dateStyle'), 'relative');
  assert.equal(scrollEl.childNodes[2].getAttribute('disabled'), 'true');
  assert.equal(scrollEl.childNodes[3].getAttribute('isOn'), 'false');
  assert.equal(scrollEl.childNodes[3].getAttribute('aria-expanded'), 'false');

  // Toggle presence booleans off -> cleanly removed; explicit-false updates cleanly.
  root.render(
    vml(
      ScrollView,
      { navigationTitle: null, scrollDisabled: false, showsIndicators: true, style: null },
      vml(RoundedRectangle, { cornerRadius: 20 }),
      vml(Text, { dateStyle: undefined }, 'Plain'),
      vml(Button, { disabled: false }, 'Unlocked'),
      vml(Toggle, { isOn: true }, 'Alerts')
    )
  );
  assert.equal(scrollEl.hasAttribute('navigationTitle'), false);
  assert.equal(scrollEl.hasAttribute('scrollDisabled'), false);
  assert.equal(scrollEl.hasAttribute('style'), false);
  assert.equal(scrollEl.getAttribute('showsIndicators'), 'true');
  assert.equal(scrollEl.childNodes[2].hasAttribute('disabled'), false);
  assert.equal(scrollEl.childNodes[3].getAttribute('isOn'), 'true');

  // Plain CSS style objects throw a descriptive TypeError instead of writing `[object Object]`.
  assert.throws(
    () => root.render(vml(Text, { style: { color: 'red' } }, 'Invalid')),
    /SwiftUI modifier chain string/
  );

  root.unmount();
});

test('bridges onPress/onRefresh/onLoad/onError/custom events and iteratively cleans nested subtree listeners', () => {
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const root = createRoot(container);
  const log = [];

  function EventView({ version, includeRefresh }) {
    return vml(
      VStack,
      {
        onClickCapture: () => log.push(`capture:${version}`),
        onRefresh: includeRefresh ? () => log.push(`refresh:${version}`) : undefined,
        onShowSheetChanged: (e) => log.push(`sheet:${e.detail?.open}`),
      },
      vml(
        HStack,
        null,
        vml(
          Button,
          {
            id: 'press-btn',
            onPress: () => log.push(`press:${version}`),
            onFocus: () => log.push('focus'),
            onBlur: () => log.push('blur'),
            onSubmit: () => log.push('submit'),
          },
          vml(Text, { template: 'label' }, 'Tap')
        ),
        vml(FontFace, {
          family: 'Custom',
          src: 'https://cdn.example.com/font.ttf',
          onLoad: () => log.push('font:load'),
          onError: () => log.push('font:error'),
        })
      )
    );
  }

  flushSync(() => root.render(React.createElement(EventView, { version: 1, includeRefresh: true })));
  const vstack = container.firstChild;
  const hstack = vstack.firstChild;
  const [btnEl, fontEl] = hstack.childNodes;

  assert.equal(btnEl.firstChild.getAttribute('template'), 'label');

  btnEl.dispatchEvent({ type: 'click' });
  btnEl.dispatchEvent({ type: 'focus' });
  btnEl.dispatchEvent({ type: 'blur' });
  btnEl.dispatchEvent({ type: 'submit' });
  vstack.dispatchEvent({ type: 'click' });
  vstack.dispatchEvent({ type: 'refresh' });
  vstack.dispatchEvent({ type: 'showSheetChanged', detail: { open: true } });
  fontEl.dispatchEvent({ type: 'load' });
  fontEl.dispatchEvent({ type: 'error' });

  assert.deepEqual(log, [
    'press:1',
    'focus',
    'blur',
    'submit',
    'capture:1',
    'refresh:1',
    'sheet:true',
    'font:load',
    'font:error',
  ]);

  // Update handler props -> old listener removed, listener count stays strictly 1.
  log.length = 0;
  flushSync(() => root.render(React.createElement(EventView, { version: 2, includeRefresh: false })));
  assert.equal(btnEl.listenerCount('click'), 1);
  assert.equal(vstack.listenerCount('refresh'), 0);

  btnEl.dispatchEvent({ type: 'click' });
  vstack.dispatchEvent({ type: 'refresh' });
  assert.deepEqual(log, ['press:2']);

  // Unmount detaches listeners across the entire nested subtree.
  flushSync(() => root.unmount());
  assert.equal(vstack.totalListenerCount(), 0);
  assert.equal(btnEl.totalListenerCount(), 0);
  assert.equal(fontEl.totalListenerCount(), 0);
});

test('keeps DOM/JS single source of truth for controlled TextField, Toggle, and Slider (including rejected edits)', () => {
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const root = createStandaloneRoot(container);

  function ControlledForm() {
    const [code, setCode] = useState('AB12');
    const [enabled, setEnabled] = useState(true);
    const [lockedToggle] = useState(false);
    const [volume, setVolume] = useState(50);

    return vml(
      VStack,
      { spacing: 12 },
      vml(TextField, {
        id: 'code-input',
        value: code,
        onChange: (e) => {
          const upper = String(e.target.value).toUpperCase();
          if (/^[A-Z0-9]*$/.test(upper)) {
            setCode(upper);
          }
        },
      }),
      vml(Toggle, {
        id: 'toggle-live',
        isOn: enabled,
        onChange: (e) => setEnabled(Boolean(e.target.checked)),
      }),
      vml(Toggle, {
        id: 'toggle-locked',
        isOn: lockedToggle,
        onChange: () => {
          // Reject edit — controlled prop stays false.
        },
      }),
      vml(Slider, {
        id: 'volume-slider',
        value: volume,
        min: 0,
        max: 100,
        onChange: (e) => {
          const clamped = Math.min(100, Math.max(0, Number(e.target.value)));
          setVolume(clamped);
        },
      }),
      vml(Text, { id: 'summary' }, `${code}|${enabled}|${volume}`)
    );
  }

  root.render(vml(ControlledForm));
  const [inputEl, toggleLiveEl, toggleLockedEl, sliderEl, summaryEl] = container.firstChild.childNodes;

  // TextField transforms lowercase -> uppercase.
  inputEl.value = 'xy99';
  inputEl.dispatchEvent({ type: 'change', target: inputEl });
  assert.equal(inputEl.getAttribute('value'), 'XY99');
  assert.equal(inputEl.value, 'XY99');
  assert.equal(summaryEl.firstChild.nodeValue, 'XY99|true|50');

  // TextField rejects invalid characters -> DOM snaps back to authoritative value.
  inputEl.value = 'BAD!!!';
  inputEl.dispatchEvent({ type: 'change', target: inputEl });
  assert.equal(inputEl.getAttribute('value'), 'XY99');
  assert.equal(inputEl.value, 'XY99');

  // Controlled Toggle accepts edit.
  toggleLiveEl.checked = false;
  toggleLiveEl.dispatchEvent({ type: 'change', target: toggleLiveEl });
  assert.equal(toggleLiveEl.getAttribute('isOn'), 'false');
  assert.equal(toggleLiveEl.checked, false);

  // Locked Toggle rejects edit -> snaps back to false.
  toggleLockedEl.checked = true;
  toggleLockedEl.setAttribute('isOn', 'true');
  toggleLockedEl.dispatchEvent({ type: 'change', target: toggleLockedEl });
  assert.equal(toggleLockedEl.getAttribute('isOn'), 'false');
  assert.equal(toggleLockedEl.checked, false);

  // Controlled Slider clamps out-of-bounds value to 100.
  sliderEl.value = '150';
  sliderEl.dispatchEvent({ type: 'change', target: sliderEl });
  assert.equal(sliderEl.getAttribute('value'), '100');
  assert.equal(sliderEl.value, '100');
  assert.equal(summaryEl.firstChild.nodeValue, 'XY99|false|100');

  root.unmount();
});

test('hostConfig supports both React 18 (v0.29) and React 19 (v0.31+) reconciler contracts', () => {
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Container');
  const hostConfig = createFyreHostConfig();

  const ctx = hostConfig.getRootHostContext(container);
  assert.equal(hostConfig.supportsMutation, true);
  assert.equal(hostConfig.maySuspendCommit(), false);
  assert.equal(hostConfig.preloadInstance(), true);
  assert.equal(typeof hostConfig.resolveUpdatePriority(), 'number');

  const stack = hostConfig.createInstance('VStack', { spacing: 10 }, container, ctx);
  const textNode = hostConfig.createTextInstance('Initial', container, ctx);
  hostConfig.appendInitialChild(stack, textNode);
  hostConfig.appendChildToContainer(container, stack);

  hostConfig.commitTextUpdate(textNode, 'Initial', 'Updated');
  assert.equal(textNode.nodeValue, 'Updated');

  // react-reconciler 0.29 payload signature
  const payload = hostConfig.prepareUpdate(stack, 'VStack', { spacing: 10 }, { spacing: 24, style: 'padding(8)' });
  assert.ok(Array.isArray(payload));
  hostConfig.commitUpdate(stack, payload, 'VStack', { spacing: 10 }, { spacing: 24, style: 'padding(8)' });
  assert.equal(stack.getAttribute('spacing'), '24');
  assert.equal(stack.getAttribute('style'), 'padding(8)');

  // react-reconciler 0.31 / React 19 4-arg signature (no payload)
  hostConfig.commitUpdate(stack, 'VStack', { spacing: 24, style: 'padding(8)' }, { spacing: 32 });
  assert.equal(stack.getAttribute('spacing'), '32');
  assert.equal(stack.hasAttribute('style'), false);

  // resetTextContent clears children & listeners
  hostConfig.resetTextContent(stack);
  assert.equal(stack.childNodes.length, 0);

  // Iterative subtree cleanup on removeChild
  const parent = hostConfig.createInstance('VStack', {}, container, ctx);
  const nestedBtn = hostConfig.createInstance('Button', { onClick: () => {} }, container, ctx);
  hostConfig.appendChild(parent, nestedBtn);
  hostConfig.appendChild(stack, parent);
  assert.equal(nestedBtn.listenerCount('click'), 1);
  hostConfig.removeChild(stack, parent);
  assert.equal(nestedBtn.listenerCount('click'), 0);

  // createReactReconciler wires cleanly into any reconciler factory
  let receivedConfig = null;
  const fakeReconciler = createReactReconciler((cfg) => {
    receivedConfig = cfg;
    return { isFake: true };
  });
  assert.equal(fakeReconciler.isFake, true);
  assert.equal(typeof receivedConfig.createInstance, 'function');
  assert.equal(typeof receivedConfig.resetTextContent, 'function');

  hostConfig.clearContainer(container);
  assert.equal(container.childNodes.length, 0);
});

test('renderToVML and serializeDOMToVML enforce strict XML 1.0 escaping and block XML injection', () => {
  function Card({ title, body }) {
    const [tag] = useState('Featured');
    return vml(
      Fragment,
      null,
      vml(FontFace, {
        family: 'Editorial',
        src: 'https://fonts.example.com/editorial.ttf?a=1&b=2',
        weight: 'bold',
      }),
      vml(
        VStack,
        {
          spacing: 12,
          style: 'font(.custom("Editorial", size: 22)).padding(16)',
          onClick: () => {},
          disabled: false,
          showsIndicators: false,
        },
        vml(Text, { template: 'header', 'data-tag': `${tag} "quoted" & <unsafe>\nline2` }, title),
        vml(Text, null, body),
        vml(Image, { systemName: 'star.fill' })
      )
    );
  }

  const xml = renderToVML(
    vml(Card, {
      title: 'Hello <VStack> & "Friends"',
      body: 'Safe ]]> <!DOCTYPE evil SYSTEM "http://evil">\u0000\u0007',
    })
  );

  assert.equal(
    xml,
    '<FontFace family="Editorial" src="https://fonts.example.com/editorial.ttf?a=1&amp;b=2" weight="bold" />' +
      '<VStack spacing="12" style="font(.custom(&quot;Editorial&quot;, size: 22)).padding(16)" showsIndicators="false">' +
      '<Text template="header" data-tag="Featured &quot;quoted&quot; &amp; &lt;unsafe&gt;&#10;line2">Hello &lt;VStack&gt; &amp; "Friends"</Text>' +
      '<Text>Safe ]]&gt; &lt;!DOCTYPE evil SYSTEM "http://evil"&gt;</Text>' +
      '<Image systemName="star.fill" />' +
      '</VStack>'
  );

  assert.equal(xml.includes('onClick'), false);
  assert.equal(xml.includes('disabled'), false);

  // Also serializes React.createElement trees directly!
  const fromReact = renderToVML(
    React.createElement(Text, { style: 'bold()' }, 'React <Element>'),
    { xmlDeclaration: true }
  );
  assert.equal(
    fromReact,
    '<?xml version="1.0" encoding="UTF-8"?><Text style="bold()">React &lt;Element&gt;</Text>'
  );

  // Blocks XML tag & attribute name injection
  assert.throws(() => renderToVML(vml('VStack><Injected', null, 'pwn')), /Invalid VML tag name/);
  assert.throws(() => renderToVML(vml(Text, { 'id" onclick="alert(1)': 'x' }, 'pwn')), /Invalid VML attribute name/);

  // Live DOM serialization matches strict escaping rules
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const root = createStandaloneRoot(container);
  root.render(vml(Text, { id: 'live', style: 'font(.custom("Inter", size: 14))' }, 'A < B & C'));
  assert.equal(
    serializeDOMToVML(container.firstChild),
    '<Text id="live" style="font(.custom(&quot;Inter&quot;, size: 14))">A &lt; B &amp; C</Text>'
  );
  root.unmount();
});

test('standalone zero-dependency reconciler supports keyed reordering, portals, refs, autoFocus, and effects', () => {
  const doc = new MockXMLDocument();
  const container = doc.createElementNS(VML_NS, 'Root');
  const portalTarget = doc.createElementNS(VML_NS, 'Overlay');
  const root = createStandaloneRoot(container);

  let setItemsExternal;
  const lifecycle = [];
  let capturedInput = null;

  function StandaloneApp({ step, showPortal }) {
    const [items, setItems] = useState(['a', 'b', 'c']);
    const inputRef = useRef(null);
    setItemsExternal = setItems;

    useEffect(() => {
      capturedInput = inputRef.current;
      lifecycle.push(`effect:${step}`);
      return () => lifecycle.push(`cleanup:${step}`);
    }, [step]);

    return vml(
      VStack,
      null,
      vml(TextField, { ref: inputRef, autoFocus: true, value: `step-${step}`, onInput: () => {} }),
      vml(
        List,
        null,
        items.map((item) => vml(Button, { key: item, id: `row-${item}`, onClick: () => {} }, item))
      ),
      showPortal ? createVMLPortal(vml(Text, { id: 'toast' }, 'Portal OK'), portalTarget) : null
    );
  }

  root.render(vml(StandaloneApp, { step: 1, showPortal: true }));
  const [inputEl, listEl] = container.firstChild.childNodes;
  const [nodeA, nodeB, nodeC] = listEl.childNodes;

  assert.equal(capturedInput, inputEl);
  assert.equal(inputEl.focused, true);
  assert.equal(portalTarget.firstChild.getAttribute('id'), 'toast');
  assert.deepEqual(lifecycle, ['effect:1']);

  flushStandaloneSync(() => {
    setItemsExternal(['c', 'd', 'a']);
  });
  assert.deepEqual(listEl.childNodes.map((n) => n.getAttribute('id')), ['row-c', 'row-d', 'row-a']);
  assert.equal(listEl.childNodes[0], nodeC);
  assert.equal(listEl.childNodes[2], nodeA);
  assert.equal(nodeB.totalListenerCount(), 0);

  root.render(vml(StandaloneApp, { step: 2, showPortal: false }));
  assert.equal(portalTarget.childNodes.length, 0);
  assert.deepEqual(lifecycle, ['effect:1', 'cleanup:1', 'effect:2']);

  root.unmount();
  assert.deepEqual(lifecycle, ['effect:1', 'cleanup:1', 'effect:2', 'cleanup:2']);
  assert.equal(container.childNodes.length, 0);
  assert.equal(inputEl.totalListenerCount(), 0);
  root.unmount();
  assert.throws(() => root.render(vml(Text, null, 'Nope')), /unmounted root/);
});
