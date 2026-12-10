import Reconciler from 'react-reconciler';
import { DefaultEventPriority } from 'react-reconciler/constants.js';

const STANDARD_DOM_EVENTS = new Map([
  ['onClick', 'click'],
  ['onDoubleClick', 'dblclick'],
  ['onChange', 'change'],
  ['onInput', 'input'],
  ['onSubmit', 'submit'],
  ['onReset', 'reset'],
  ['onFocus', 'focus'],
  ['onBlur', 'blur'],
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
 * (as opposed to HTML presence booleans like `disabled`).
 */
const EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES = new Set([
  'isOn',
  'isExpanded',
  'showsIndicators',
  'checked',
  'selected',
  'autocorrectionDisabled',
]);

const listenerRegistry = new WeakMap();

function getListenerMap(instance) {
  let map = listenerRegistry.get(instance);
  if (!map) {
    map = new Map();
    listenerRegistry.set(instance, map);
  }
  return map;
}

function parseEventProp(propKey) {
  if (!propKey.startsWith('on') || propKey.length <= 2) {
    return null;
  }
  const thirdChar = propKey.charCodeAt(2);
  if (thirdChar < 65 || thirdChar > 90) {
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

  // Preserve camelCase for custom Fyre NodeBinding/VML events (e.g. onShowSheetChanged -> showSheetChanged).
  const eventName = baseKey[2].toLowerCase() + baseKey.slice(3);
  return { eventName, capture };
}

function normalizeStyleValue(value) {
  if (value == null || value === false) {
    return null;
  }
  if (typeof value === 'string') {
    const trimmed = value.trim();
    return trimmed.length > 0 ? trimmed : null;
  }
  if (Array.isArray(value)) {
    const joined = value
      .filter((entry) => typeof entry === 'string' && entry.trim().length > 0)
      .map((entry) => entry.trim())
      .join('.');
    return joined.length > 0 ? joined : null;
  }
  return String(value);
}

function mapAttributeName(propKey) {
  if (propKey === 'className') return 'class';
  if (propKey === 'htmlFor') return 'for';
  return propKey;
}

function applyProp(instance, propKey, nextValue, prevValue) {
  if (propKey === 'children' || propKey === 'key' || propKey === 'ref') {
    return;
  }

  const eventMeta = parseEventProp(propKey);
  if (eventMeta) {
    const listeners = getListenerMap(instance);
    const existing = listeners.get(propKey);
    if (existing) {
      instance.removeEventListener(existing.eventName, existing.fn, existing.capture);
      listeners.delete(propKey);
    }
    if (typeof nextValue === 'function') {
      instance.addEventListener(eventMeta.eventName, nextValue, eventMeta.capture);
      listeners.set(propKey, {
        eventName: eventMeta.eventName,
        capture: eventMeta.capture,
        fn: nextValue,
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

  if (nextValue == null) {
    instance.removeAttribute(attrName);
    if (attrName === 'value' && 'value' in instance) {
      try {
        instance.value = '';
      } catch {
        // Ignore read-only properties on non-input elements.
      }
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
    if (attrName === 'checked' && 'checked' in instance) {
      try {
        instance.checked = nextValue;
      } catch {
        // Ignore read-only properties.
      }
    }
    return;
  }

  const stringValue = String(nextValue);
  instance.setAttribute(attrName, stringValue);
  if (attrName === 'value' && 'value' in instance && instance.value !== stringValue) {
    try {
      instance.value = stringValue;
    } catch {
      // Ignore read-only properties on non-input elements.
    }
  }
  void prevValue;
}

function detachAllListeners(instance) {
  const listeners = listenerRegistry.get(instance);
  if (!listeners) return;
  for (const entry of listeners.values()) {
    instance.removeEventListener(entry.eventName, entry.fn, entry.capture);
  }
  listeners.clear();
  listenerRegistry.delete(instance);
}

function ownerDocumentOf(container) {
  return container.ownerDocument || (container.nodeType === 9 ? container : globalThis.document);
}

const hostConfig = {
  supportsMutation: true,
  supportsPersistence: false,
  supportsHydration: false,
  isPrimaryRenderer: true,
  noTimeout: -1,

  getRootHostContext(rootContainer) {
    return { document: ownerDocumentOf(rootContainer) };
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

  createInstance(type, props, rootContainer) {
    const doc = ownerDocumentOf(rootContainer);
    // Preserve exact case-sensitive VML tag name (e.g. "VStack", "TextField").
    const element = doc.createElement(type);
    for (const [key, value] of Object.entries(props)) {
      if (value !== undefined) {
        applyProp(element, key, value, undefined);
      }
    }
    return element;
  },

  createTextInstance(text, rootContainer) {
    const doc = ownerDocumentOf(rootContainer);
    return doc.createTextNode(text);
  },

  appendInitialChild(parentInstance, child) {
    parentInstance.appendChild(child);
  },

  finalizeInitialChildren() {
    return false;
  },

  prepareUpdate(instance, type, oldProps, newProps) {
    const updates = [];
    for (const key of Object.keys(oldProps)) {
      if (key === 'children' || key === 'key' || key === 'ref') continue;
      if (!(key in newProps) || newProps[key] === undefined) {
        updates.push(key, null, oldProps[key]);
      }
    }
    for (const [key, nextValue] of Object.entries(newProps)) {
      if (key === 'children' || key === 'key' || key === 'ref') continue;
      const prevValue = oldProps[key];
      if (!Object.is(prevValue, nextValue)) {
        updates.push(key, nextValue, prevValue);
      }
    }
    void instance;
    void type;
    return updates.length > 0 ? updates : null;
  },

  commitUpdate(instance, updatePayload) {
    for (let i = 0; i < updatePayload.length; i += 3) {
      applyProp(instance, updatePayload[i], updatePayload[i + 1], updatePayload[i + 2]);
    }
  },

  commitTextUpdate(textInstance, oldText, newText) {
    if (oldText !== newText) {
      textInstance.nodeValue = newText;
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
    detachAllListeners(child);
    parentInstance.removeChild(child);
  },

  removeChildFromContainer(container, child) {
    detachAllListeners(child);
    container.removeChild(child);
  },

  clearContainer(container) {
    while (container.firstChild) {
      const child = container.firstChild;
      detachAllListeners(child);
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
    textInstance.nodeValue = text;
  },

  detachDeletedInstance(node) {
    detachAllListeners(node);
  },

  getCurrentEventPriority() {
    return DefaultEventPriority;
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
  scheduleTimeout: setTimeout,
  cancelTimeout: clearTimeout,
};

export const fyreReconciler = Reconciler(hostConfig);
export { parseEventProp, normalizeStyleValue };
