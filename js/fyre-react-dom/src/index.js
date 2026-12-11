export { createRoot, createPortal, flushSync } from './client.js';
export {
  fyreReconciler,
  fyreHostConfig,
  createFyreHostConfig,
  createReactReconciler,
  VML_NS,
  VML_MEDIA_TYPE,
  STANDARD_DOM_EVENTS,
  EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES,
  CONTROLLED_VALUE_TAGS,
  CONTROLLED_TOGGLE_TAGS,
  parseEventProp,
  normalizeStyleValue,
  modifiers,
  mapAttributeName,
  applyProp,
  diffProps,
  syncControlledElement,
  detachAllListeners,
  detachSubtreeListeners,
} from './hostConfig.js';
export {
  VML_ELEMENT_TYPE,
  VML_TRANSITIONAL_ELEMENT_TYPE,
  VML_PORTAL_TYPE,
  VML_TAG_SYMBOL,
  Fragment,
  isVMLElement,
  isVMLPortal,
  resolveVMLTag,
  jsx,
  jsxs,
  jsxDEV,
  vml,
  createVMLPortal,
} from './jsx-runtime.js';
export {
  escapeXMLText,
  escapeXMLAttribute,
  assertValidXMLName,
  renderToVML,
  serializeDOMToVML,
} from './vmlSerializer.js';
export { createStandaloneRoot, flushStandaloneSync } from './standalone.js';
export * as Elements from './elements.js';
export * from './elements.js';
export { default } from './client.js';
