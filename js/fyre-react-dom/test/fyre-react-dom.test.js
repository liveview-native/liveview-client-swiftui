import test from 'node:test';
import assert from 'node:assert/strict';
import React, { useState, useRef, useEffect } from 'react';
import { createRoot, createPortal, flushSync } from '../src/client.js';
import {
  VStack,
  HStack,
  Text,
  Button,
  TextField,
  Toggle,
  ScrollView,
  vmlTag,
} from '../src/elements.js';

// Spec-faithful in-memory case-sensitive VML DOM harness (zero external browser dependency).
class MockVMLNode {
  constructor(nodeType, ownerDocument) {
    this.nodeType = nodeType;
    this.ownerDocument = ownerDocument;
    this.parentNode = null;
    this.childNodes = [];
  }

  get firstChild() {
    return this.childNodes[0] || null;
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

class MockVMLTextNode extends MockVMLNode {
  constructor(text, ownerDocument) {
    super(3, ownerDocument);
    this.nodeValue = String(text);
  }

  toVML() {
    return this.nodeValue;
  }
}

class MockVMLElement extends MockVMLNode {
  constructor(tagName, ownerDocument) {
    super(1, ownerDocument);
    // Strict case preservation — never lowercased!
    this.tagName = tagName;
    this.attributes = new Map();
    this._listeners = new Map();
    this.value = '';
    this.focused = false;
  }

  setAttribute(name, value) {
    this.attributes.set(name, String(value));
    if (name === 'value') {
      this.value = String(value);
    }
  }

  getAttribute(name) {
    return this.attributes.has(name) ? this.attributes.get(name) : null;
  }

  removeAttribute(name) {
    this.attributes.delete(name);
    if (name === 'value') {
      this.value = '';
    }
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

  dispatchEvent(event) {
    event.target = event.target || this;
    for (const capture of [true, false]) {
      const set = this._listeners.get(`${event.type}:${capture}`);
      if (!set) continue;
      for (const fn of [...set]) {
        fn(event);
      }
    }
    return true;
  }

  focus() {
    this.focused = true;
    this.ownerDocument.activeElement = this;
  }

  getBoundingClientRect() {
    return { x: 10, y: 20, width: 200, height: 44, top: 20, left: 10, right: 210, bottom: 64 };
  }

  toVML() {
    const attrs = [...this.attributes.entries()]
      .map(([k, v]) => ` ${k}="${v}"`)
      .join('');
    if (this.childNodes.length === 0) {
      return `<${this.tagName}${attrs} />`;
    }
    const inner = this.childNodes.map((c) => c.toVML()).join('');
    return `<${this.tagName}${attrs}>${inner}</${this.tagName}>`;
  }
}

class MockVMLDocument extends MockVMLNode {
  constructor() {
    super(9, null);
    this.ownerDocument = this;
    this.activeElement = null;
  }

  createElement(tagName) {
    return new MockVMLElement(tagName, this);
  }

  createTextNode(text) {
    return new MockVMLTextNode(text, this);
  }
}

test('preserves exact uppercase VML tags, camelCase attributes, and string/array style modifiers', () => {
  const doc = new MockVMLDocument();
  const container = doc.createElement('VStack');
  const root = createRoot(container);
  const CustomBadge = vmlTag('SparkleBadge');

  flushSync(() => {
    root.render(
      React.createElement(
        VStack,
        { spacing: 12, style: 'padding(16).background(.regularMaterial)' },
        React.createElement(Text, { style: ['font(.title)', 'bold()', false && 'italic()'] }, 'Fyre React'),
        React.createElement(Toggle, { isOn: false, disabled: false, 'aria-label': 'Dark Mode' }),
        React.createElement(CustomBadge, { template: 'accessory', systemName: 'sparkles' })
      )
    );
  });

  const vstack = container.firstChild;
  assert.equal(vstack.tagName, 'VStack');
  assert.equal(vstack.getAttribute('spacing'), '12');
  assert.equal(vstack.getAttribute('style'), 'padding(16).background(.regularMaterial)');

  const [textEl, toggleEl, badgeEl] = vstack.childNodes;
  assert.equal(textEl.tagName, 'Text');
  assert.equal(textEl.getAttribute('style'), 'font(.title).bold()');
  assert.equal(textEl.firstChild.nodeValue, 'Fyre React');

  assert.equal(toggleEl.tagName, 'Toggle');
  assert.equal(toggleEl.getAttribute('isOn'), 'false');
  assert.equal(toggleEl.hasAttribute('disabled'), false);
  assert.equal(toggleEl.getAttribute('aria-label'), 'Dark Mode');

  assert.equal(badgeEl.tagName, 'SparkleBadge');
  assert.equal(badgeEl.getAttribute('template'), 'accessory');
  assert.equal(badgeEl.getAttribute('systemName'), 'sparkles');

  flushSync(() => root.unmount());
  assert.equal(container.childNodes.length, 0);
});

test('supports controlled inputs, DOM + custom camelCase events, handler updates, and refs', () => {
  const doc = new MockVMLDocument();
  const container = doc.createElement('Group');
  const root = createRoot(container);

  let capturedRef = null;
  const customEvents = [];

  function FormApp() {
    const [name, setName] = useState('Ada');
    const [clicks, setClicks] = useState(0);
    const inputRef = useRef(null);

    useEffect(() => {
      capturedRef = inputRef.current;
      inputRef.current?.focus();
    }, []);

    return React.createElement(
      VStack,
      { spacing: 8 },
      React.createElement(TextField, {
        ref: inputRef,
        id: 'name-field',
        value: name,
        style: 'textFieldStyle(.roundedBorder)',
        onInput: (e) => setName(e.target.value),
        onShowSheetChanged: (e) => customEvents.push(e.detail),
      }),
      React.createElement(
        Button,
        {
          id: 'submit-btn',
          onClick: () => setClicks((c) => c + 1),
          style: clicks > 0 ? 'buttonStyle(.borderedProminent)' : 'buttonStyle(.bordered)',
        },
        `Count: ${clicks}`
      )
    );
  }

  flushSync(() => root.render(React.createElement(FormApp)));

  const vstack = container.firstChild;
  const [inputEl, buttonEl] = vstack.childNodes;

  // Ref points to the real DOM element with focus() & getBoundingClientRect().
  assert.equal(capturedRef, inputEl);
  assert.equal(inputEl.focused, true);
  assert.equal(doc.activeElement, inputEl);
  assert.equal(inputEl.getBoundingClientRect().height, 44);
  assert.equal(inputEl.getAttribute('value'), 'Ada');

  // Input event updates React state and reflects back into VML value attribute.
  flushSync(() => {
    inputEl.value = 'Grace';
    inputEl.dispatchEvent({ type: 'input', target: inputEl });
  });
  assert.equal(inputEl.getAttribute('value'), 'Grace');

  // Custom camelCase event preserves casing (showSheetChanged).
  inputEl.dispatchEvent({ type: 'showSheetChanged', detail: { open: true } });
  assert.deepEqual(customEvents, [{ open: true }]);

  // Repeated clicks update handler cleanly without leaking duplicate listeners.
  flushSync(() => buttonEl.dispatchEvent({ type: 'click' }));
  flushSync(() => buttonEl.dispatchEvent({ type: 'click' }));
  assert.equal(buttonEl.listenerCount('click'), 1);
  assert.equal(buttonEl.getAttribute('style'), 'buttonStyle(.borderedProminent)');
  assert.equal(buttonEl.firstChild.nodeValue, 'Count: 2');

  // Unmount detaches all listeners cleanly.
  flushSync(() => root.unmount());
  assert.equal(buttonEl.listenerCount('click'), 0);
  assert.equal(inputEl.listenerCount('input'), 0);
  assert.equal(inputEl.listenerCount('showSheetChanged'), 0);
});

test('handles keyed list reordering, conditional rendering, StrictMode, and portals', () => {
  const doc = new MockVMLDocument();
  const container = doc.createElement('ScrollView');
  const portalTarget = doc.createElement('ZStack');
  const root = createRoot(container);

  let setItemsExternal;
  let setShowPortalExternal;

  function ListAndPortalApp() {
    const [items, setItems] = useState(['a', 'b', 'c']);
    const [showPortal, setShowPortal] = useState(true);
    setItemsExternal = setItems;
    setShowPortalExternal = setShowPortal;

    return React.createElement(
      React.StrictMode,
      null,
      React.createElement(
        ScrollView,
        { showsIndicators: false },
        React.createElement(
          HStack,
          null,
          items.map((item) => React.createElement(Text, { key: item, id: `item-${item}` }, item))
        ),
        showPortal
          ? createPortal(
              React.createElement(Text, { style: 'font(.caption)' }, 'Portal Banner'),
              portalTarget
            )
          : null
      )
    );
  }

  flushSync(() => root.render(React.createElement(ListAndPortalApp)));

  const scrollEl = container.firstChild;
  assert.equal(scrollEl.getAttribute('showsIndicators'), 'false');
  const hstack = scrollEl.firstChild;
  assert.deepEqual(
    hstack.childNodes.map((n) => n.getAttribute('id')),
    ['item-a', 'item-b', 'item-c']
  );
  assert.equal(portalTarget.firstChild.tagName, 'Text');
  assert.equal(portalTarget.firstChild.firstChild.nodeValue, 'Portal Banner');

  // Reorder + insert + delete + remove portal
  flushSync(() => {
    setItemsExternal(['c', 'd', 'a']);
    setShowPortalExternal(false);
  });

  assert.deepEqual(
    hstack.childNodes.map((n) => n.getAttribute('id')),
    ['item-c', 'item-d', 'item-a']
  );
  assert.equal(portalTarget.childNodes.length, 0);

  flushSync(() => root.unmount());
  assert.equal(container.childNodes.length, 0);
});

test('supports capture events, className/htmlFor mapping, style removal, and react_test counter flow', () => {
  const doc = new MockVMLDocument();
  const container = doc.createElement('Group');
  const root = createRoot(container);
  const order = [];

  let pushCounter;
  let setConnected;

  function ServerCounterApp() {
    const [counter, setCounter] = useState(0);
    const [connected, setIsConnected] = useState(false);
    pushCounter = setCounter;
    setConnected = setIsConnected;

    return React.createElement(
      VStack,
      {
        className: 'container',
        htmlFor: 'counter',
        style: connected ? 'padding(16)' : null,
        onClickCapture: () => order.push('capture'),
        onClick: () => order.push('bubble'),
      },
      React.createElement(Text, { style: 'font(.title).bold()' }, 'Server-Pushed Counter'),
      React.createElement(Text, { id: 'counter-display' }, String(counter)),
      React.createElement(
        Text,
        { id: 'status', 'aria-live': 'polite' },
        connected ? 'Connected' : 'Disconnected'
      )
    );
  }

  flushSync(() => root.render(React.createElement(ServerCounterApp)));
  const vstack = container.firstChild;
  assert.equal(vstack.getAttribute('class'), 'container');
  assert.equal(vstack.getAttribute('for'), 'counter');
  assert.equal(vstack.hasAttribute('style'), false);

  vstack.dispatchEvent({ type: 'click' });
  assert.deepEqual(order, ['capture', 'bubble']);

  flushSync(() => {
    setConnected(true);
    pushCounter(42);
  });
  assert.equal(vstack.getAttribute('style'), 'padding(16)');
  assert.equal(
    vstack.toVML(),
    '<VStack class="container" for="counter" style="padding(16)"><Text style="font(.title).bold()">Server-Pushed Counter</Text><Text id="counter-display">42</Text><Text id="status" aria-live="polite">Connected</Text></VStack>'
  );

  // Removing style cleans attribute completely.
  flushSync(() => setConnected(false));
  assert.equal(vstack.hasAttribute('style'), false);

  // Double unmount is safe; rendering after unmount throws.
  flushSync(() => root.unmount());
  root.unmount();
  assert.throws(() => root.render(React.createElement(Text, null, 'Nope')));
});

