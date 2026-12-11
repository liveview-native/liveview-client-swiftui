/**
 * Zero-dependency lightweight VML virtual-DOM reconciler and hooks backed
 * directly by `createFyreHostConfig`. Useful for lightweight/embedded runtimes
 * or testing without importing `react` / `react-reconciler`.
 */

import { createFyreHostConfig } from './vmlProps.js';
import {
  Fragment,
  isVMLElement,
  isVMLPortal,
  resolveVMLTag,
  createVMLPortal,
} from './jsx-runtime.js';

let activeComponentFiber = null;
let batchDepth = 0;
const dirtyRoots = new Set();

function depsEqual(prevDeps, nextDeps) {
  if (!prevDeps || !nextDeps || prevDeps.length !== nextDeps.length) {
    return false;
  }
  for (let i = 0; i < prevDeps.length; i++) {
    if (!Object.is(prevDeps[i], nextDeps[i])) {
      return false;
    }
  }
  return true;
}

function scheduleRootUpdate(root) {
  if (!root || root.unmounted) return;
  root.dirty = true;
  if (root.isRendering || batchDepth > 0) {
    dirtyRoots.add(root);
    return;
  }
  root._flush();
}

export function flushStandaloneSync(fn) {
  batchDepth += 1;
  let result;
  try {
    result = fn();
  } finally {
    batchDepth -= 1;
    if (batchDepth === 0) {
      flushDirtyRoots();
    }
  }
  return result;
}

function flushDirtyRoots() {
  let guard = 0;
  while (dirtyRoots.size > 0) {
    guard += 1;
    if (guard > 100) {
      dirtyRoots.clear();
      throw new Error('fyre-react-dom: Maximum synchronous update depth exceeded.');
    }
    const pending = [...dirtyRoots];
    dirtyRoots.clear();
    for (const root of pending) {
      if (!root.unmounted && root.dirty) {
        root._flush();
      }
    }
  }
}

function nextHookSlot(initFn) {
  const fiber = activeComponentFiber;
  if (!fiber) return null;
  const index = fiber.hookIndex++;
  if (index >= fiber.hooks.length) {
    fiber.hooks.push(initFn(fiber));
  }
  return fiber.hooks[index];
}

export function useState(initialState) {
  const slot = nextHookSlot((fiber) => {
    const value = typeof initialState === 'function' ? initialState() : initialState;
    const stateSlot = {
      value,
      setState(next) {
        const computed = typeof next === 'function' ? next(stateSlot.value) : next;
        if (!Object.is(stateSlot.value, computed)) {
          stateSlot.value = computed;
          scheduleRootUpdate(fiber.root);
        }
      },
    };
    return stateSlot;
  });

  if (!slot) {
    const value = typeof initialState === 'function' ? initialState() : initialState;
    return [value, () => {}];
  }
  return [slot.value, slot.setState];
}

export function useReducer(reducer, initialArg, init) {
  const slot = nextHookSlot((fiber) => {
    const value = typeof init === 'function' ? init(initialArg) : initialArg;
    const reducerSlot = {
      value,
      reducer,
      dispatch(action) {
        const nextValue = reducerSlot.reducer(reducerSlot.value, action);
        if (!Object.is(reducerSlot.value, nextValue)) {
          reducerSlot.value = nextValue;
          scheduleRootUpdate(fiber.root);
        }
      },
    };
    return reducerSlot;
  });

  if (!slot) {
    const value = typeof init === 'function' ? init(initialArg) : initialArg;
    return [value, () => {}];
  }
  slot.reducer = reducer;
  return [slot.value, slot.dispatch];
}

export function useRef(initialValue) {
  const slot = nextHookSlot(() => ({ current: initialValue }));
  return slot || { current: initialValue };
}

export function useEffect(create, deps) {
  const fiber = activeComponentFiber;
  if (!fiber) return;
  const index = fiber.hookIndex++;
  const existing = fiber.hooks[index];
  if (!existing) {
    const effectSlot = { kind: 'effect', deps, cleanup: null };
    fiber.hooks.push(effectSlot);
    fiber.root.pendingEffects.push({ slot: effectSlot, create });
    return;
  }
  const shouldRun = deps === undefined || !depsEqual(existing.deps, deps);
  existing.deps = deps;
  if (shouldRun) {
    fiber.root.pendingEffects.push({ slot: existing, create });
  }
}

export function useMemo(factory, deps) {
  const fiber = activeComponentFiber;
  if (!fiber) return factory();
  const index = fiber.hookIndex++;
  const existing = fiber.hooks[index];
  if (!existing || deps === undefined || !depsEqual(existing.deps, deps)) {
    const value = factory();
    fiber.hooks[index] = { value, deps };
    return value;
  }
  return existing.value;
}

export function useCallback(fn, deps) {
  return useMemo(() => fn, deps);
}

function setRefValue(ref, value) {
  if (!ref) return;
  if (typeof ref === 'function') {
    ref(value);
  } else if (typeof ref === 'object' && 'current' in ref) {
    ref.current = value;
  }
}

function flattenChildren(rawChildren, out = []) {
  if (rawChildren === null || rawChildren === undefined || typeof rawChildren === 'boolean') {
    return out;
  }
  if (Array.isArray(rawChildren)) {
    for (let i = 0; i < rawChildren.length; i++) {
      flattenChildren(rawChildren[i], out);
    }
    return out;
  }
  if (typeof rawChildren === 'string' || typeof rawChildren === 'number') {
    out.push({ kind: 'text', key: null, text: String(rawChildren) });
    return out;
  }
  if (isVMLPortal(rawChildren)) {
    out.push({
      kind: 'portal',
      key: rawChildren.key ?? null,
      container: rawChildren.containerInfo,
      children: rawChildren.children,
    });
    return out;
  }
  if (isVMLElement(rawChildren)) {
    const resolvedType = resolveVMLTag(rawChildren.type);
    if (resolvedType === Fragment) {
      out.push({
        kind: 'fragment',
        key: rawChildren.key ?? null,
        children: rawChildren.props?.children,
      });
    } else if (typeof resolvedType === 'function') {
      out.push({
        kind: 'component',
        type: resolvedType,
        key: rawChildren.key ?? null,
        props: rawChildren.props || {},
      });
    } else if (typeof resolvedType === 'string') {
      out.push({
        kind: 'host',
        type: resolvedType,
        key: rawChildren.key ?? null,
        ref: rawChildren.ref ?? null,
        props: rawChildren.props || {},
      });
    }
  }
  return out;
}

function canReuseFiber(oldFiber, nextDesc) {
  if (!oldFiber || oldFiber.kind !== nextDesc.kind) return false;
  if (oldFiber.key !== nextDesc.key) return false;
  switch (nextDesc.kind) {
    case 'host':
    case 'component':
      return oldFiber.type === nextDesc.type;
    case 'portal':
      return oldFiber.container === nextDesc.container;
    case 'text':
    case 'fragment':
      return true;
    default:
      return false;
  }
}

function collectHostNodes(fiber, out = []) {
  if (!fiber) return out;
  switch (fiber.kind) {
    case 'host':
    case 'text':
      if (fiber.dom) out.push(fiber.dom);
      break;
    case 'component':
      collectHostNodes(fiber.child, out);
      break;
    case 'fragment':
      for (let i = 0; i < fiber.children.length; i++) {
        collectHostNodes(fiber.children[i], out);
      }
      break;
    case 'portal':
      break;
  }
  return out;
}

function getNextSibling(parentDOM, childDOM) {
  if (childDOM && 'nextSibling' in childDOM && childDOM.nextSibling !== undefined) {
    return childDOM.nextSibling;
  }
  const list = parentDOM && parentDOM.childNodes;
  if (!list) return null;
  const idx = list.indexOf(childDOM);
  return idx >= 0 && idx + 1 < list.length ? list[idx + 1] : null;
}

function insertDOMNode(hostConfig, parentDOM, isContainer, childDOM, anchorDOM) {
  if (anchorDOM) {
    if (isContainer) {
      hostConfig.insertInContainerBefore(parentDOM, childDOM, anchorDOM);
    } else {
      hostConfig.insertBefore(parentDOM, childDOM, anchorDOM);
    }
  } else if (isContainer) {
    hostConfig.appendChildToContainer(parentDOM, childDOM);
  } else {
    hostConfig.appendChild(parentDOM, childDOM);
  }
}

function removeDOMNode(hostConfig, parentDOM, isContainer, childDOM) {
  if (isContainer) {
    hostConfig.removeChildFromContainer(parentDOM, childDOM);
  } else {
    hostConfig.removeChild(parentDOM, childDOM);
  }
}

export function createStandaloneRoot(container, options = {}) {
  if (!container || typeof container !== 'object') {
    throw new TypeError('fyre-react-dom: createStandaloneRoot(container) requires a valid DOM container element.');
  }

  const hostConfig = createFyreHostConfig(options);
  const rootHostContext = hostConfig.getRootHostContext(container);

  const root = {
    container,
    hostConfig,
    rootHostContext,
    currentElement: null,
    fibers: [],
    unmounted: false,
    dirty: false,
    isRendering: false,
    pendingEffects: [],
    pendingRefs: [],
    pendingMounts: [],

    _mountFiber(desc, parentDOM, isContainer, hostContext, attachImmediately) {
      switch (desc.kind) {
        case 'text': {
          const dom = hostConfig.createTextInstance(desc.text, container, hostContext);
          if (attachImmediately) {
            if (isContainer) {
              hostConfig.appendChildToContainer(parentDOM, dom);
            } else {
              hostConfig.appendInitialChild(parentDOM, dom);
            }
          }
          return { kind: 'text', key: null, text: desc.text, dom, parentDOM, isContainer };
        }

        case 'host': {
          const dom = hostConfig.createInstance(desc.type, desc.props, container, hostContext);
          const childHostContext = hostConfig.getChildHostContext(hostContext, desc.type, container);
          const childDescs = flattenChildren(desc.props.children);
          const childFibers = [];
          for (let i = 0; i < childDescs.length; i++) {
            childFibers.push(root._mountFiber(childDescs[i], dom, false, childHostContext, true));
          }
          if (hostConfig.finalizeInitialChildren(dom, desc.type, desc.props, container, hostContext)) {
            root.pendingMounts.push({ dom, type: desc.type, props: desc.props });
          }
          if (attachImmediately) {
            if (isContainer) {
              hostConfig.appendChildToContainer(parentDOM, dom);
            } else {
              hostConfig.appendInitialChild(parentDOM, dom);
            }
          }
          if (desc.ref) {
            root.pendingRefs.push({ ref: desc.ref, value: dom });
          }
          return {
            kind: 'host',
            type: desc.type,
            key: desc.key,
            props: desc.props,
            ref: desc.ref,
            dom,
            children: childFibers,
            parentDOM,
            isContainer,
            hostContext: childHostContext,
          };
        }

        case 'fragment': {
          const childDescs = flattenChildren(desc.children);
          const childFibers = [];
          for (let i = 0; i < childDescs.length; i++) {
            childFibers.push(
              root._mountFiber(childDescs[i], parentDOM, isContainer, hostContext, attachImmediately)
            );
          }
          return {
            kind: 'fragment',
            key: desc.key,
            children: childFibers,
            parentDOM,
            isContainer,
          };
        }

        case 'portal': {
          hostConfig.preparePortalMount(desc.container);
          const portalHostContext = hostConfig.getRootHostContext(desc.container);
          const childDescs = flattenChildren(desc.children);
          const childFibers = [];
          for (let i = 0; i < childDescs.length; i++) {
            childFibers.push(
              root._mountFiber(childDescs[i], desc.container, true, portalHostContext, true)
            );
          }
          return {
            kind: 'portal',
            key: desc.key,
            container: desc.container,
            hostContext: portalHostContext,
            children: childFibers,
            parentDOM,
            isContainer,
          };
        }

        case 'component': {
          const fiber = {
            kind: 'component',
            type: desc.type,
            key: desc.key,
            props: desc.props,
            hooks: [],
            hookIndex: 0,
            child: null,
            parentDOM,
            isContainer,
            root,
          };
          const rendered = root._invokeComponent(fiber, desc.props);
          const renderedDescs = flattenChildren(rendered);
          if (renderedDescs.length === 1) {
            fiber.child = root._mountFiber(
              renderedDescs[0],
              parentDOM,
              isContainer,
              hostContext,
              attachImmediately
            );
          } else if (renderedDescs.length > 1) {
            fiber.child = root._mountFiber(
              { kind: 'fragment', key: null, children: rendered },
              parentDOM,
              isContainer,
              hostContext,
              attachImmediately
            );
          }
          return fiber;
        }
      }
      return null;
    },

    _invokeComponent(fiber, props) {
      const prevFiber = activeComponentFiber;
      activeComponentFiber = fiber;
      fiber.hookIndex = 0;
      try {
        return fiber.type(props);
      } finally {
        activeComponentFiber = prevFiber;
      }
    },

    _updateFiber(oldFiber, desc, parentDOM, isContainer, hostContext) {
      switch (desc.kind) {
        case 'text': {
          if (oldFiber.text !== desc.text) {
            hostConfig.commitTextUpdate(oldFiber.dom, oldFiber.text, desc.text);
            oldFiber.text = desc.text;
          }
          oldFiber.parentDOM = parentDOM;
          oldFiber.isContainer = isContainer;
          return oldFiber;
        }

        case 'host': {
          const payload = hostConfig.prepareUpdate(
            oldFiber.dom,
            desc.type,
            oldFiber.props,
            desc.props,
            container,
            hostContext
          );
          if (payload) {
            hostConfig.commitUpdate(oldFiber.dom, payload, desc.type, oldFiber.props, desc.props);
          }
          if (oldFiber.ref !== desc.ref) {
            if (oldFiber.ref) {
              root.pendingRefs.push({ ref: oldFiber.ref, value: null });
            }
            if (desc.ref) {
              root.pendingRefs.push({ ref: desc.ref, value: oldFiber.dom });
            }
            oldFiber.ref = desc.ref;
          }
          const childDescs = flattenChildren(desc.props.children);
          oldFiber.children = root._reconcileChildren(
            oldFiber.dom,
            false,
            oldFiber.children,
            childDescs,
            oldFiber.hostContext
          );
          oldFiber.props = desc.props;
          oldFiber.parentDOM = parentDOM;
          oldFiber.isContainer = isContainer;
          return oldFiber;
        }

        case 'fragment': {
          const childDescs = flattenChildren(desc.children);
          oldFiber.children = root._reconcileChildren(
            parentDOM,
            isContainer,
            oldFiber.children,
            childDescs,
            hostContext
          );
          oldFiber.parentDOM = parentDOM;
          oldFiber.isContainer = isContainer;
          return oldFiber;
        }

        case 'portal': {
          const childDescs = flattenChildren(desc.children);
          oldFiber.children = root._reconcileChildren(
            oldFiber.container,
            true,
            oldFiber.children,
            childDescs,
            oldFiber.hostContext
          );
          oldFiber.parentDOM = parentDOM;
          oldFiber.isContainer = isContainer;
          return oldFiber;
        }

        case 'component': {
          oldFiber.props = desc.props;
          oldFiber.parentDOM = parentDOM;
          oldFiber.isContainer = isContainer;
          const rendered = root._invokeComponent(oldFiber, desc.props);
          const renderedDescs = flattenChildren(rendered);
          const prevChildren = oldFiber.child ? [oldFiber.child] : [];
          let nextChildDescs;
          if (renderedDescs.length === 0) {
            nextChildDescs = [];
          } else if (renderedDescs.length === 1) {
            nextChildDescs = renderedDescs;
          } else {
            nextChildDescs = [{ kind: 'fragment', key: null, children: rendered }];
          }
          const nextChildren = root._reconcileChildren(
            parentDOM,
            isContainer,
            prevChildren,
            nextChildDescs,
            hostContext
          );
          oldFiber.child = nextChildren[0] || null;
          return oldFiber;
        }
      }
      return oldFiber;
    },

    _unmountFiber(fiber, detachFromDOM) {
      if (!fiber) return;
      switch (fiber.kind) {
        case 'text': {
          if (detachFromDOM && fiber.dom && fiber.dom.parentNode === fiber.parentDOM) {
            removeDOMNode(hostConfig, fiber.parentDOM, fiber.isContainer, fiber.dom);
          }
          hostConfig.detachDeletedInstance(fiber.dom);
          break;
        }

        case 'host': {
          for (let i = 0; i < fiber.children.length; i++) {
            root._unmountFiber(fiber.children[i], false);
          }
          if (fiber.ref) {
            setRefValue(fiber.ref, null);
          }
          if (detachFromDOM && fiber.dom && fiber.dom.parentNode === fiber.parentDOM) {
            removeDOMNode(hostConfig, fiber.parentDOM, fiber.isContainer, fiber.dom);
          }
          hostConfig.detachDeletedInstance(fiber.dom);
          break;
        }

        case 'fragment': {
          for (let i = 0; i < fiber.children.length; i++) {
            root._unmountFiber(fiber.children[i], detachFromDOM);
          }
          break;
        }

        case 'portal': {
          for (let i = 0; i < fiber.children.length; i++) {
            root._unmountFiber(fiber.children[i], true);
          }
          break;
        }

        case 'component': {
          if (fiber.child) {
            root._unmountFiber(fiber.child, detachFromDOM);
            fiber.child = null;
          }
          for (let i = 0; i < fiber.hooks.length; i++) {
            const hook = fiber.hooks[i];
            if (hook && hook.kind === 'effect' && typeof hook.cleanup === 'function') {
              const fn = hook.cleanup;
              hook.cleanup = null;
              fn();
            }
          }
          break;
        }
      }
    },

    _reconcileChildren(parentDOM, isContainer, oldFibers, nextDescs, hostContext) {
      const keyedOld = new Map();
      const unkeyedOld = new Map();
      const usedOld = new Set();

      for (let i = 0; i < oldFibers.length; i++) {
        const old = oldFibers[i];
        if (old.key !== null && old.key !== undefined) {
          keyedOld.set(old.key, old);
        } else {
          unkeyedOld.set(i, old);
        }
      }

      const nextFibers = [];
      for (let i = 0; i < nextDescs.length; i++) {
        const desc = nextDescs[i];
        let matched = null;
        if (desc.key !== null && desc.key !== undefined) {
          const candidate = keyedOld.get(desc.key);
          if (candidate && canReuseFiber(candidate, desc)) {
            matched = candidate;
            keyedOld.delete(desc.key);
          }
        } else {
          const candidate = unkeyedOld.get(i);
          if (candidate && canReuseFiber(candidate, desc)) {
            matched = candidate;
            unkeyedOld.delete(i);
          }
        }

        if (matched) {
          usedOld.add(matched);
          nextFibers.push(root._updateFiber(matched, desc, parentDOM, isContainer, hostContext));
        } else {
          nextFibers.push(root._mountFiber(desc, parentDOM, isContainer, hostContext, false));
        }
      }

      for (let i = 0; i < oldFibers.length; i++) {
        const old = oldFibers[i];
        if (!usedOld.has(old)) {
          root._unmountFiber(old, true);
        }
      }

      let anchorDOM = null;
      for (let i = nextFibers.length - 1; i >= 0; i--) {
        const hostNodes = collectHostNodes(nextFibers[i]);
        for (let j = hostNodes.length - 1; j >= 0; j--) {
          const domNode = hostNodes[j];
          if (domNode.parentNode !== parentDOM || getNextSibling(parentDOM, domNode) !== anchorDOM) {
            insertDOMNode(hostConfig, parentDOM, isContainer, domNode, anchorDOM);
          }
          anchorDOM = domNode;
        }
      }

      return nextFibers;
    },

    _flush() {
      if (root.unmounted) return;
      root.dirty = false;
      root.isRendering = true;

      let commitEffects = [];
      let commitRefs = [];
      let commitMounts = [];

      hostConfig.prepareForCommit(container);
      try {
        const nextDescs = flattenChildren(root.currentElement);
        root.fibers = root._reconcileChildren(
          container,
          true,
          root.fibers,
          nextDescs,
          rootHostContext
        );
        commitRefs = root.pendingRefs;
        root.pendingRefs = [];
        commitMounts = root.pendingMounts;
        root.pendingMounts = [];
        commitEffects = root.pendingEffects;
        root.pendingEffects = [];
      } finally {
        root.isRendering = false;
        hostConfig.resetAfterCommit(container);
      }

      for (let i = 0; i < commitRefs.length; i++) {
        setRefValue(commitRefs[i].ref, commitRefs[i].value);
      }

      for (let i = 0; i < commitMounts.length; i++) {
        const entry = commitMounts[i];
        hostConfig.commitMount(entry.dom, entry.type, entry.props);
      }

      for (let i = 0; i < commitEffects.length; i++) {
        const { slot, create } = commitEffects[i];
        if (typeof slot.cleanup === 'function') {
          const prevCleanup = slot.cleanup;
          slot.cleanup = null;
          prevCleanup();
        }
        const nextCleanup = create();
        slot.cleanup = typeof nextCleanup === 'function' ? nextCleanup : null;
      }

      if (root.dirty && !root.unmounted && batchDepth === 0) {
        root._flush();
      }
    },

    render(element) {
      if (root.unmounted) {
        throw new Error('fyre-react-dom: cannot render into an unmounted root.');
      }
      root.currentElement = element;
      root.dirty = true;
      if (batchDepth > 0) {
        dirtyRoots.add(root);
        return;
      }
      root._flush();
    },

    unmount() {
      if (root.unmounted) return;
      root.unmounted = true;
      root.dirty = false;
      dirtyRoots.delete(root);
      root.currentElement = null;
      for (let i = 0; i < root.fibers.length; i++) {
        root._unmountFiber(root.fibers[i], true);
      }
      root.fibers = [];
      hostConfig.clearContainer(container);
    },
  };

  return root;
}

export { createVMLPortal as createPortal };
