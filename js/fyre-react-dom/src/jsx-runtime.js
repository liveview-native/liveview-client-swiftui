/**
 * Case-preserving automatic JSX runtime and hyperscript `vml(...)` factory
 * for SwiftUI View Markup Language (VML).
 *
 * Compatible with TypeScript (`"jsx": "react-jsx"`, `"jsxImportSource": "fyre-react-dom"`),
 * esbuild, SWC, Babel, React 18, React 19, and the zero-dependency standalone reconciler.
 */

export const VML_ELEMENT_TYPE = Symbol.for('react.element');
export const VML_TRANSITIONAL_ELEMENT_TYPE = Symbol.for('react.transitional.element');
export const VML_PORTAL_TYPE = Symbol.for('react.portal');
export const VML_TAG_SYMBOL = Symbol.for('fyre.vml.tag');
export const Fragment = Symbol.for('react.fragment');

export function isVMLElement(value) {
  return (
    value !== null &&
    typeof value === 'object' &&
    (value.$$typeof === VML_ELEMENT_TYPE || value.$$typeof === VML_TRANSITIONAL_ELEMENT_TYPE)
  );
}

export function isVMLPortal(value) {
  return value !== null && typeof value === 'object' && value.$$typeof === VML_PORTAL_TYPE;
}

export function resolveVMLTag(type) {
  if (typeof type === 'function' && typeof type[VML_TAG_SYMBOL] === 'string') {
    return type[VML_TAG_SYMBOL];
  }
  return type;
}

/**
 * Automatic JSX transform factory (`jsx` / `jsxs` / `jsxDEV`).
 * Preserves exact PascalCase VML host tag names without HTML lowercasing.
 */
export function jsx(type, config, maybeKey) {
  const resolvedType = resolveVMLTag(type);
  const props = {};
  let key = null;
  let ref = null;

  if (maybeKey !== undefined) {
    key = String(maybeKey);
  }

  if (config != null) {
    if (config.key !== undefined && maybeKey === undefined) {
      key = String(config.key);
    }
    if (config.ref !== undefined) {
      ref = config.ref;
    }
    for (const propName of Object.keys(config)) {
      if (propName === 'key' || propName === 'ref') continue;
      props[propName] = config[propName];
    }
  }

  return {
    $$typeof: VML_ELEMENT_TYPE,
    type: resolvedType,
    key,
    ref,
    props,
  };
}

export const jsxs = jsx;
export const jsxDEV = jsx;

/**
 * Case-preserving VML element constructor:
 *
 * ```js
 * vml('VStack', { spacing: 12, style: 'padding(16)' },
 *   vml('Text', { style: 'font(.title).bold()' }, 'Hello Fyre')
 * )
 * ```
 */
export function vml(tagName, props, ...children) {
  const resolvedType = resolveVMLTag(tagName);
  const normalizedProps = {};
  let key = null;
  let ref = null;

  if (props != null) {
    if (props.key !== undefined) {
      key = String(props.key);
    }
    if (props.ref !== undefined) {
      ref = props.ref;
    }
    for (const propName of Object.keys(props)) {
      if (propName === 'key' || propName === 'ref') continue;
      normalizedProps[propName] = props[propName];
    }
  }

  if (children.length === 1) {
    normalizedProps.children = children[0];
  } else if (children.length > 1) {
    normalizedProps.children = children;
  }

  return {
    $$typeof: VML_ELEMENT_TYPE,
    type: resolvedType,
    key,
    ref,
    props: normalizedProps,
  };
}

/**
 * Lightweight portal descriptor compatible with both React portals and the standalone VML reconciler.
 */
export function createVMLPortal(children, container, key = null) {
  if (!container || typeof container !== 'object') {
    throw new TypeError('fyre-react-dom: createPortal requires a target DOM container element.');
  }
  return {
    $$typeof: VML_PORTAL_TYPE,
    key: key == null ? null : String(key),
    children,
    containerInfo: container,
  };
}
