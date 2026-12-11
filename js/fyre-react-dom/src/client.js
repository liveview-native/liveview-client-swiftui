import { ConcurrentRoot } from 'react-reconciler/constants.js';
import { fyreReconciler } from './hostConfig.js';

/**
 * Creates a React root targeting a Fyre/Crane VML DOM container element.
 * Drop-in replacement for `react-dom/client`'s `createRoot`.
 *
 * Uses the bundled React 18 `fyreReconciler` by default, or accepts a custom
 * `options.reconciler` (e.g. `createReactReconciler(Reconciler)` for React 19).
 */
export function createRoot(container, options = {}) {
  if (!container || typeof container.appendChild !== 'function') {
    throw new TypeError('fyre-react-dom: createRoot(container) requires a valid DOM container element.');
  }

  const reconciler = options.reconciler || fyreReconciler;

  const onRecoverableError =
    typeof options.onRecoverableError === 'function'
      ? options.onRecoverableError
      : (error) => {
          console.error(error);
        };

  const fiberRoot = reconciler.createContainer(
    container,
    ConcurrentRoot,
    null,
    false,
    null,
    options.identifierPrefix || '',
    onRecoverableError,
    null
  );

  let isUnmounted = false;

  return {
    render(element) {
      if (isUnmounted) {
        throw new Error('fyre-react-dom: cannot render into an unmounted root.');
      }
      reconciler.updateContainer(element, fiberRoot, null, null);
    },

    unmount() {
      if (isUnmounted) return;
      isUnmounted = true;
      reconciler.updateContainer(null, fiberRoot, null, null);
    },
  };
}

/**
 * Renders `children` into a different VML DOM subtree container (e.g. sheets or overlays).
 */
export function createPortal(children, container, key = null) {
  if (!container || typeof container.appendChild !== 'function') {
    throw new TypeError('fyre-react-dom: createPortal requires a valid DOM container element.');
  }
  return fyreReconciler.createPortal(children, container, null, key);
}

/**
 * Forces React to flush updates synchronously so VML DOM mutations apply immediately.
 */
export function flushSync(fn) {
  return fyreReconciler.flushSync(fn);
}

export default {
  createRoot,
  createPortal,
  flushSync,
};
