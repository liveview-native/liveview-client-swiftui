/**
 * Zero-dependency core VML host config, attribute/style normalization, event bridge,
 * controlled input synchronization, and iterative subtree listener cleanup.
 *
 * Compatible with both React 18 / `react-reconciler` 0.29 and React 19 / `react-reconciler` 0.31+.
 */

export const VML_NS = 'https://fyre.dev/vml';
export const VML_MEDIA_TYPE = 'text/swiftui+vml';

export const STANDARD_DOM_EVENTS = new Map([
  ['onClick', 'click'],
  ['onPress', 'click'],
  ['onDoubleClick', 'dblclick'],
  ['onChange', 'change'],
  ['onInput', 'input'],
  ['onSubmit', 'submit'],
  ['onReset', 'reset'],
  ['onFocus', 'focus'],
  ['onBlur', 'blur'],
  ['onRefresh', 'refresh'],
  ['onLoad', 'load'],
  ['onError', 'error'],
  ['onAppear', 'appear'],
  ['onDisappear', 'disappear'],
  ['onKeyDown', 'keydown'],
  ['onKeyUp', 'keyup'],
  ['onKeyPress', 'keypress'],
  ['onPointerDown', 'pointerdown'],
  ['onPointerUp', 'pointerup'],
  ['onPointerMove', 'pointermove'],
  ['onPointerCancel', 'pointercancel'],
  ['onPointerEnter', 'pointerenter'],
  ['onPointerLeave', 'pointerleave'],
  ['onMouseDown', 'mousedown'],
  ['onMouseUp', 'mouseup'],
  ['onMouseEnter', 'mouseenter'],
  ['onMouseLeave', 'mouseleave'],
  ['onTouchStart', 'touchstart'],
  ['onTouchMove', 'touchmove'],
  ['onTouchEnd', 'touchend'],
  ['onTouchCancel', 'touchcancel'],
  ['onScroll', 'scroll'],
  ['onWheel', 'wheel'],
  ['onCompositionStart', 'compositionstart'],
  ['onCompositionUpdate', 'compositionupdate'],
  ['onCompositionEnd', 'compositionend'],
]);

/**
 * Boolean attributes whose explicit `"false"` value carries distinct VML semantics
 * (as opposed to HTML presence booleans like `disabled` or `scrollDisabled`).
 */
export const EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES = new Set([
  'isOn',
  'isExpanded',
  'showsIndicators',
  'checked',
  'selected',
  'autocorrectionDisabled',
  'supportsOpacity',
  'showsLabels',
]);

export const CONTROLLED_VALUE_TAGS = new Set([
  'TextField',
  'SecureField',
  'TextEditor',
  'Slider',
  'Stepper',
]);

export const CONTROLLED_TOGGLE_TAGS = new Set([
  'Toggle',
  'DisclosureGroup',
]);

const DEFAULT_EVENT_PRIORITY = 16; // Matches React's DefaultEventPriority.

const listenerRegistry = new WeakMap();
const controlledRegistry = new WeakMap();

function getListenerMap(instance) {
  let map = listenerRegistry.get(instance);
  if (!map) {
    map = new Map();
    listenerRegistry.set(instance, map);
  }
  return map;
}

function getControlledState(instance) {
  let state = controlledRegistry.get(instance);
  if (!state) {
    state = {};
    controlledRegistry.set(instance, state);
  }
  return state;
}

/**
 * Parses a React/JSX event prop name into its DOM event name and capture phase flag.
 *
 * Examples:
 * - `onClick` / `onPress` -> `{ eventName: 'click', capture: false }`
 * - `onRefresh` -> `{ eventName: 'refresh', capture: false }`
 * - `onClickCapture` -> `{ eventName: 'click', capture: true }`
 * - `onShowSheetChanged` -> `{ eventName: 'showSheetChanged', capture: false }`
 */
export function parseEventProp(propKey) {
  if (typeof propKey !== 'string' || !propKey.startsWith('on') || propKey.length <= 2) {
    return null;
  }
  const thirdCode = propKey.charCodeAt(2);
  if (thirdCode < 65 || thirdCode > 90) {
    return null;
  }

  let capture = false;
  let baseKey = propKey;
  if (propKey.endsWith('Capture') && propKey.length > 9) {
    capture = true;
    baseKey = propKey.slice(0, -7);
  }

  const standard = STANDARD_DOM_EVENTS.get(baseKey);
  if (standard) {
    return { eventName: standard, capture };
  }

  // Preserve camelCase for custom Fyre NodeBinding / modifier events (e.g. onShowSheetChanged -> showSheetChanged).
  const eventName = baseKey[2].toLowerCase() + baseKey.slice(3);
  return { eventName, capture };
}

function collectModifiers(input, out) {
  if (input == null || input === false || input === true) {
    return;
  }
  if (Array.isArray(input)) {
    for (let i = 0; i < input.length; i++) {
      collectModifiers(input[i], out);
    }
    return;
  }
  if (typeof input === 'string') {
    const trimmed = input.trim();
    if (trimmed.length === 0) return;
    const cleaned = trimmed.replace(/^\.+/, '').replace(/\.+$/, '');
    if (cleaned.length > 0) {
      out.push(cleaned);
    }
    return;
  }
  if (typeof input === 'object') {
    throw new TypeError(
      'fyre-react-dom: VML expects `style` to be a SwiftUI modifier chain string ' +
      '(e.g. style="padding(16).bold()") or an array of modifier strings, not a CSS style object.'
    );
  }
  const coerced = String(input).trim().replace(/^\.+/, '').replace(/\.+$/, '');
  if (coerced.length > 0) {
    out.push(coerced);
  }
}

/**
 * Ergonomic SwiftUI VML modifier chain builder:
 * `modifiers('padding(16)', isActive && 'bold()', '.foregroundStyle(.blue)')`
 * -> `'padding(16).bold().foregroundStyle(.blue)'`
 */
export function modifiers(...parts) {
  const collected = [];
  for (let i = 0; i < parts.length; i++) {
    collectModifiers(parts[i], collected);
  }
  return collected.join('.');
}

/**
 * Normalizes a VML `style` prop (string or nested array of modifier strings) into
 * either a non-empty VML modifier chain string or `null` (omit/remove `style`).
 * Rejects plain CSS style objects with a descriptive `TypeError`.
 */
export function normalizeStyleValue(value) {
  if (value == null || value === false || value === true) {
    return null;
  }
  if (typeof value === 'string') {
    const trimmed = value.trim();
    return trimmed.length > 0 ? trimmed : null;
  }
  if (Array.isArray(value)) {
    const joined = modifiers(...value);
    return joined.length > 0 ? joined : null;
  }
  if (typeof value === 'object') {
    throw new TypeError(
      'fyre-react-dom: VML expects `style` to be a SwiftUI modifier chain string ' +
      '(e.g. style="padding(16).bold()") or an array of modifier strings, not a CSS style object.'
    );
  }
  const str = String(value).trim();
  return str.length > 0 ? str : null;
}

export function mapAttributeName(propKey) {
  if (propKey === 'className') return 'class';
  if (propKey === 'htmlFor') return 'for';
  return propKey;
}

function setDOMPropertySafe(instance, prop, value) {
  if (prop in instance && instance[prop] !== value) {
    try {
      instance[prop] = value;
    } catch {
      // Ignore read-only properties on custom/mock elements.
    }
  }
}

/**
 * Synchronizes a controlled VML input/toggle element's live DOM properties and
 * attributes back to the authoritative JS-controlled prop value.
 */
export function syncControlledElement(instance) {
  const controlled = controlledRegistry.get(instance);
  if (!controlled) return;

  if (controlled.hasValue) {
    const expected = controlled.value;
    if (instance.getAttribute('value') !== expected) {
      instance.setAttribute('value', expected);
    }
    setDOMPropertySafe(instance, 'value', expected);
  }

  if (controlled.hasIsOn) {
    const expectedBool = controlled.isOn;
    const expectedAttr = expectedBool ? 'true' : 'false';
    if (instance.getAttribute('isOn') !== expectedAttr) {
      instance.setAttribute('isOn', expectedAttr);
    }
    setDOMPropertySafe(instance, 'checked', expectedBool);
  }

  if (controlled.hasChecked) {
    const expectedBool = controlled.checked;
    const expectedAttr = expectedBool ? 'true' : 'false';
    if (instance.getAttribute('checked') !== expectedAttr) {
      instance.setAttribute('checked', expectedAttr);
    }
    setDOMPropertySafe(instance, 'checked', expectedBool);
  }
}

export function applyProp(instance, propKey, nextValue, prevValue) {
  if (propKey === 'children' || propKey === 'key' || propKey === 'ref') {
    return;
  }

  const eventMeta = parseEventProp(propKey);
  if (eventMeta) {
    const listeners = getListenerMap(instance);
    const existing = listeners.get(propKey);
    if (existing) {
      instance.removeEventListener(existing.eventName, existing.wrapper, existing.capture);
      listeners.delete(propKey);
    }
    if (typeof nextValue === 'function') {
      const shouldRestoreControlled =
        eventMeta.eventName === 'change' ||
        eventMeta.eventName === 'input' ||
        eventMeta.eventName === 'click';

      const wrapper = shouldRestoreControlled
        ? function fyreEventBridge(event) {
            const result = nextValue(event);
            syncControlledElement(instance);
            return result;
          }
        : nextValue;

      instance.addEventListener(eventMeta.eventName, wrapper, eventMeta.capture);
      listeners.set(propKey, {
        eventName: eventMeta.eventName,
        capture: eventMeta.capture,
        fn: nextValue,
        wrapper,
      });
    }
    return;
  }

  if (propKey === 'style') {
    const normalized = normalizeStyleValue(nextValue);
    if (normalized == null) {
      instance.removeAttribute('style');
    } else {
      instance.setAttribute('style', normalized);
    }
    return;
  }

  const attrName = mapAttributeName(propKey);
  const tagName = instance.tagName || instance.localName || '';

  if (nextValue == null) {
    instance.removeAttribute(attrName);
    const controlled = controlledRegistry.get(instance);
    if (attrName === 'value') {
      if (controlled) {
        controlled.hasValue = false;
        controlled.value = undefined;
      }
      setDOMPropertySafe(instance, 'value', '');
    } else if (attrName === 'isOn' && controlled) {
      controlled.hasIsOn = false;
      controlled.isOn = undefined;
    } else if (attrName === 'checked') {
      if (controlled) {
        controlled.hasChecked = false;
        controlled.checked = undefined;
      }
      setDOMPropertySafe(instance, 'checked', false);
    }
    return;
  }

  if (typeof nextValue === 'boolean') {
    if (nextValue) {
      instance.setAttribute(attrName, 'true');
    } else if (EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES.has(attrName) || attrName.startsWith('aria-')) {
      instance.setAttribute(attrName, 'false');
    } else {
      instance.removeAttribute(attrName);
    }

    if (attrName === 'isOn' && CONTROLLED_TOGGLE_TAGS.has(tagName)) {
      const controlled = getControlledState(instance);
      controlled.hasIsOn = true;
      controlled.isOn = nextValue;
      setDOMPropertySafe(instance, 'checked', nextValue);
    } else if (attrName === 'checked') {
      const controlled = getControlledState(instance);
      controlled.hasChecked = true;
      controlled.checked = nextValue;
      setDOMPropertySafe(instance, 'checked', nextValue);
    }
    return;
  }

  const stringValue = String(nextValue);
  instance.setAttribute(attrName, stringValue);

  if (attrName === 'value') {
    if (CONTROLLED_VALUE_TAGS.has(tagName)) {
      const controlled = getControlledState(instance);
      controlled.hasValue = true;
      controlled.value = stringValue;
    }
    setDOMPropertySafe(instance, 'value', stringValue);
  }

  void prevValue;
}

/**
 * Computes a flat `[key, nextValue, prevValue, ...]` diff payload between `oldProps`
 * and `newProps`, including live DOM divergence checks for controlled form inputs.
 */
export function diffProps(instance, type, oldProps, newProps) {
  const prev = oldProps || {};
  const next = newProps || {};
  const updates = [];
  const emittedKeys = new Set();

  for (const key of Object.keys(prev)) {
    if (key === 'children' || key === 'key' || key === 'ref') continue;
    if (!(key in next) || next[key] === undefined) {
      updates.push(key, null, prev[key]);
      emittedKeys.add(key);
    }
  }

  for (const [key, nextValue] of Object.entries(next)) {
    if (key === 'children' || key === 'key' || key === 'ref') continue;
    const prevValue = prev[key];
    if (!Object.is(prevValue, nextValue)) {
      updates.push(key, nextValue, prevValue);
      emittedKeys.add(key);
    }
  }

  if (instance) {
    const tag = type || instance.tagName || '';
    if (
      CONTROLLED_VALUE_TAGS.has(tag) &&
      next.value !== undefined &&
      next.value !== null &&
      !emittedKeys.has('value')
    ) {
      const expected = String(next.value);
      const attrMismatch = typeof instance.getAttribute === 'function' && instance.getAttribute('value') !== expected;
      const propMismatch = 'value' in instance && String(instance.value) !== expected;
      if (attrMismatch || propMismatch) {
        updates.push('value', next.value, prev.value);
      }
    }
    if (CONTROLLED_TOGGLE_TAGS.has(tag) && typeof next.isOn === 'boolean' && !emittedKeys.has('isOn')) {
      const expectedAttr = next.isOn ? 'true' : 'false';
      const attrMismatch = typeof instance.getAttribute === 'function' && instance.getAttribute('isOn') !== expectedAttr;
      const propMismatch = 'checked' in instance && Boolean(instance.checked) !== next.isOn;
      if (attrMismatch || propMismatch) {
        updates.push('isOn', next.isOn, prev.isOn);
      }
    }
  }

  return updates.length > 0 ? updates : null;
}

export function detachAllListeners(instance) {
  if (!instance || typeof instance !== 'object') return;
  const listeners = listenerRegistry.get(instance);
  if (listeners) {
    for (const entry of listeners.values()) {
      if (typeof instance.removeEventListener === 'function') {
        instance.removeEventListener(entry.eventName, entry.wrapper, entry.capture);
      }
    }
    listeners.clear();
    listenerRegistry.delete(instance);
  }
  controlledRegistry.delete(instance);
}

/**
 * Iteratively detaches all event listeners and controlled state records on `rootNode`
 * and every descendant element (prevents stack overflow on deeply nested trees).
 */
export function detachSubtreeListeners(rootNode) {
  if (!rootNode || typeof rootNode !== 'object') return;
  const stack = [rootNode];
  while (stack.length > 0) {
    const current = stack.pop();
    detachAllListeners(current);
    const children = current.childNodes;
    if (children && children.length > 0) {
      for (let i = children.length - 1; i >= 0; i--) {
        stack.push(children[i]);
      }
    }
  }
}

function ownerDocumentOf(container) {
  if (!container) return globalThis.document;
  if (container.ownerDocument) return container.ownerDocument;
  if (container.nodeType === 9) return container;
  return globalThis.document;
}

/**
 * Creates a complete `react-reconciler` host configuration targeting a case-sensitive
 * VML XML DOM (Crane DOM, browser XMLDocument, or any DOM-compatible host).
 *
 * Compatible with both `react-reconciler` v0.29 (React 18) and v0.31+ (React 19).
 */
export function createFyreHostConfig(options = {}) {
  const namespace = options.namespace !== undefined ? options.namespace : VML_NS;
  const eventPriority = options.defaultEventPriority ?? DEFAULT_EVENT_PRIORITY;

  return {
    supportsMutation: true,
    supportsPersistence: false,
    supportsHydration: false,
    isPrimaryRenderer: true,
    noTimeout: -1,

    getRootHostContext(rootContainer) {
      return {
        document: ownerDocumentOf(rootContainer),
        namespace,
      };
    },

    getChildHostContext(parentHostContext) {
      return parentHostContext;
    },

    getPublicInstance(instance) {
      return instance;
    },

    prepareForCommit() {
      return null;
    },

    resetAfterCommit() {},

    preparePortalMount() {},

    shouldSetTextContent() {
      return false;
    },

    createInstance(type, props, rootContainer, hostContext) {
      const doc = (hostContext && hostContext.document) || ownerDocumentOf(rootContainer);
      const ns = (hostContext && hostContext.namespace !== undefined) ? hostContext.namespace : namespace;

      // Prefer createElementNS(VML_NS, type) so Crane/XML DOM preserves exact PascalCase tag names.
      const element = typeof doc.createElementNS === 'function'
        ? doc.createElementNS(ns, type)
        : doc.createElement(type);

      if (props) {
        for (const [key, value] of Object.entries(props)) {
          if (value !== undefined) {
            applyProp(element, key, value, undefined);
          }
        }
      }
      return element;
    },

    createTextInstance(text, rootContainer, hostContext) {
      const doc = (hostContext && hostContext.document) || ownerDocumentOf(rootContainer);
      return doc.createTextNode(String(text));
    },

    appendInitialChild(parentInstance, child) {
      parentInstance.appendChild(child);
    },

    finalizeInitialChildren(instance, type, props) {
      void type;
      if (props && props.autoFocus && typeof instance.focus === 'function') {
        return true;
      }
      return false;
    },

    commitMount(instance, type, props) {
      void type;
      if (props && props.autoFocus && typeof instance.focus === 'function') {
        instance.focus();
      }
    },

    prepareUpdate(instance, type, oldProps, newProps) {
      return diffProps(instance, type, oldProps, newProps);
    },

    /**
     * Supports both react-reconciler v0.29 (`(instance, updatePayload, type, prevProps, nextProps)`)
     * and v0.31+ / React 19 (`(instance, type, prevProps, nextProps)`).
     */
    commitUpdate(instance, updatePayloadOrType, typeOrPrevProps, prevPropsOrNextProps, maybeNextProps) {
      const updatePayload = Array.isArray(updatePayloadOrType)
        ? updatePayloadOrType
        : diffProps(instance, updatePayloadOrType, typeOrPrevProps, prevPropsOrNextProps);
      void maybeNextProps;
      if (!updatePayload) return;
      for (let i = 0; i < updatePayload.length; i += 3) {
        applyProp(instance, updatePayload[i], updatePayload[i + 1], updatePayload[i + 2]);
      }
    },

    commitTextUpdate(textInstance, oldText, newText) {
      const next = String(newText);
      if (String(oldText) !== next) {
        textInstance.nodeValue = next;
      }
    },

    resetTextContent(instance) {
      while (instance.firstChild) {
        const child = instance.firstChild;
        detachSubtreeListeners(child);
        instance.removeChild(child);
      }
      if ('textContent' in instance && instance.textContent !== '') {
        try {
          instance.textContent = '';
        } catch {
          // Ignore read-only textContent on minimal mock elements.
        }
      }
    },

    appendChild(parentInstance, child) {
      parentInstance.appendChild(child);
    },

    appendChildToContainer(container, child) {
      container.appendChild(child);
    },

    insertBefore(parentInstance, child, beforeChild) {
      parentInstance.insertBefore(child, beforeChild);
    },

    insertInContainerBefore(container, child, beforeChild) {
      container.insertBefore(child, beforeChild);
    },

    removeChild(parentInstance, child) {
      detachSubtreeListeners(child);
      parentInstance.removeChild(child);
    },

    removeChildFromContainer(container, child) {
      detachSubtreeListeners(child);
      container.removeChild(child);
    },

    clearContainer(container) {
      while (container.firstChild) {
        const child = container.firstChild;
        detachSubtreeListeners(child);
        container.removeChild(child);
      }
    },

    hideInstance(instance) {
      instance.setAttribute('aria-hidden', 'true');
    },

    hideTextInstance(textInstance) {
      textInstance.nodeValue = '';
    },

    unhideInstance(instance, props) {
      if (props && props['aria-hidden'] != null) {
        applyProp(instance, 'aria-hidden', props['aria-hidden'], undefined);
      } else {
        instance.removeAttribute('aria-hidden');
      }
    },

    unhideTextInstance(textInstance, text) {
      textInstance.nodeValue = String(text);
    },

    detachDeletedInstance(node) {
      detachSubtreeListeners(node);
    },

    getCurrentEventPriority() {
      return eventPriority;
    },

    getInstanceFromNode() {
      return null;
    },

    beforeActiveInstanceBlur() {},
    afterActiveInstanceBlur() {},
    prepareScopeUpdate() {},
    getInstanceFromScope() {
      return null;
    },

    // React 19 / react-reconciler 0.31 hooks (safe no-ops on 0.29).
    maySuspendCommit() {
      return false;
    },
    preloadInstance() {
      return true;
    },
    startSuspendingCommit() {},
    suspendInstance() {},
    waitForCommitToBeReady() {
      return null;
    },
    resolveUpdatePriority() {
      return eventPriority;
    },
    getCurrentUpdatePriority() {
      return eventPriority;
    },
    setCurrentUpdatePriority() {},
    resetFormInstance() {},

    scheduleTimeout: globalThis.setTimeout,
    cancelTimeout: globalThis.clearTimeout,
  };
}

/**
 * Convenience helper to plug `createFyreHostConfig` into any `react-reconciler`
 * version (0.29 for React 18 or 0.31+ for React 19).
 */
export function createReactReconciler(ReconcilerFactory, options = {}) {
  if (typeof ReconcilerFactory !== 'function') {
    throw new TypeError('fyre-react-dom: createReactReconciler expects the `react-reconciler` factory function.');
  }
  return ReconcilerFactory(createFyreHostConfig(options));
}
