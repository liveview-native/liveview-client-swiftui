/**
 * Strict, XML-injection-safe VML SSR & DOM serializer (`text/swiftui+vml`).
 *
 * Produces well-formed XML 1.0 documents compatible with FyreSwiftUI's
 * strict case-sensitive `LocalVMLParser` (Foundation `XMLParser`).
 */

import {
  EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES,
  mapAttributeName,
  normalizeStyleValue,
  parseEventProp,
} from './vmlProps.js';
import {
  Fragment,
  isVMLElement,
  isVMLPortal,
  resolveVMLTag,
} from './jsx-runtime.js';

// Strict XML 1.0 Name (ASCII subset used by SwiftUI/VML tags and attributes).
const VALID_XML_NAME = /^[A-Za-z_][A-Za-z0-9._:-]*$/;

// XML 1.0 forbids NUL and C0 controls other than TAB (0x09), LF (0x0A), CR (0x0D), plus U+FFFE/U+FFFF.
const ILLEGAL_XML_CHARS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g;

/**
 * Validates that a tag or attribute name is a safe XML Name with no whitespace,
 * quotes, angle brackets, or injection payloads.
 */
export function assertValidXMLName(name, kind = 'tag') {
  if (typeof name !== 'string' || !VALID_XML_NAME.test(name)) {
    throw new Error(
      `fyre-react-dom: Invalid VML ${kind} name ${JSON.stringify(name)}. ` +
      'Names must start with a letter or underscore and contain only letters, digits, ".", "_", ":", or "-".'
    );
  }
}

function stripIllegalXMLChars(str) {
  return str.replace(ILLEGAL_XML_CHARS, '');
}

/**
 * Escapes arbitrary text for safe XML 1.0 element body content.
 * Neutralizes `<`, `>`, `&`, `]]>`, and `<!DOCTYPE` payloads.
 */
export function escapeXMLText(value) {
  return stripIllegalXMLChars(String(value))
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

/**
 * Escapes arbitrary text for safe double-quoted XML 1.0 attribute values.
 */
export function escapeXMLAttribute(value) {
  return stripIllegalXMLChars(String(value))
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
    .replace(/\t/g, '&#9;')
    .replace(/\n/g, '&#10;')
    .replace(/\r/g, '&#13;');
}

function serializeAttributes(props) {
  if (!props || typeof props !== 'object') {
    return '';
  }

  let out = '';
  for (const [propKey, value] of Object.entries(props)) {
    if (propKey === 'children' || propKey === 'key' || propKey === 'ref') {
      continue;
    }
    if (value === undefined || value === null) {
      continue;
    }
    if (parseEventProp(propKey) !== null) {
      continue;
    }

    if (propKey === 'style') {
      const normalized = normalizeStyleValue(value);
      if (normalized != null) {
        out += ` style="${escapeXMLAttribute(normalized)}"`;
      }
      continue;
    }

    const attrName = mapAttributeName(propKey);
    assertValidXMLName(attrName, 'attribute');

    if (typeof value === 'boolean') {
      if (value) {
        out += ` ${attrName}="true"`;
      } else if (EXPLICIT_FALSE_BOOLEAN_ATTRIBUTES.has(attrName) || attrName.startsWith('aria-')) {
        out += ` ${attrName}="false"`;
      }
      continue;
    }

    if (typeof value === 'function') {
      continue;
    }

    out += ` ${attrName}="${escapeXMLAttribute(String(value))}"`;
  }

  return out;
}

function serializeNode(node, options, depth) {
  if (depth > options.maxDepth) {
    throw new Error(`fyre-react-dom: renderToVML exceeded maxDepth (${options.maxDepth}).`);
  }

  if (node === null || node === undefined || typeof node === 'boolean') {
    return '';
  }

  if (typeof node === 'string' || typeof node === 'number') {
    return escapeXMLText(node);
  }

  if (Array.isArray(node)) {
    let acc = '';
    for (let i = 0; i < node.length; i++) {
      acc += serializeNode(node[i], options, depth);
    }
    return acc;
  }

  if (isVMLPortal(node)) {
    return options.includePortals ? serializeNode(node.children, options, depth + 1) : '';
  }

  if (!isVMLElement(node)) {
    return '';
  }

  const resolvedType = resolveVMLTag(node.type);

  if (resolvedType === Fragment) {
    return serializeNode(node.props?.children, options, depth);
  }

  if (typeof resolvedType === 'function') {
    const rendered = resolvedType(node.props || {});
    return serializeNode(rendered, options, depth + 1);
  }

  if (typeof resolvedType !== 'string') {
    throw new Error(`fyre-react-dom: Unsupported VML element type: ${String(resolvedType)}`);
  }

  assertValidXMLName(resolvedType, 'tag');
  const attrs = serializeAttributes(node.props);
  const children = node.props ? node.props.children : undefined;

  const hasChildren = children !== undefined && children !== null && children !== false && children !== true;
  if (!hasChildren) {
    return `<${resolvedType}${attrs} />`;
  }

  const inner = serializeNode(children, options, depth + 1);
  if (inner.length === 0) {
    return `<${resolvedType}${attrs} />`;
  }

  if (options.pretty) {
    const indent = options.indent.repeat(depth);
    const childIndent = options.indent.repeat(depth + 1);
    const hasNestedElement = inner.includes('<');
    if (hasNestedElement) {
      const formattedInner = inner
        .split('\n')
        .map((line) => (line.length > 0 ? `${childIndent}${line}` : line))
        .join('\n');
      return `<${resolvedType}${attrs}>\n${formattedInner}\n${indent}</${resolvedType}>`;
    }
  }

  return `<${resolvedType}${attrs}>${inner}</${resolvedType}>`;
}

/**
 * Serializes any React/VML element tree into strict, properly XML-escaped VML markup
 * (`text/swiftui+vml`) for SSR or snapshot testing.
 */
export function renderToVML(element, options = {}) {
  const resolvedOptions = {
    xmlDeclaration: Boolean(options.xmlDeclaration),
    pretty: Boolean(options.pretty),
    indent: typeof options.indent === 'string' ? options.indent : '  ',
    maxDepth: typeof options.maxDepth === 'number' && options.maxDepth > 0 ? options.maxDepth : 256,
    includePortals: Boolean(options.includePortals),
  };

  const body = serializeNode(element, resolvedOptions, 0);
  if (resolvedOptions.xmlDeclaration) {
    return `<?xml version="1.0" encoding="UTF-8"?>${resolvedOptions.pretty ? '\n' : ''}${body}`;
  }
  return body;
}

/**
 * Serializes a live VML DOM node tree (element, text, or document fragment) into
 * strict, XML-escaped VML markup.
 */
export function serializeDOMToVML(domNode, options = {}) {
  const maxDepth = typeof options.maxDepth === 'number' && options.maxDepth > 0 ? options.maxDepth : 256;

  function walk(node, depth) {
    if (!node) return '';
    if (depth > maxDepth) {
      throw new Error(`fyre-react-dom: serializeDOMToVML exceeded maxDepth (${maxDepth}).`);
    }

    if (node.nodeType === 3) {
      return escapeXMLText(node.nodeValue ?? '');
    }

    if (node.nodeType === 9 || node.nodeType === 11) {
      let out = '';
      const children = node.childNodes || [];
      for (let i = 0; i < children.length; i++) {
        out += walk(children[i], depth);
      }
      return out;
    }

    if (node.nodeType === 1) {
      const tagName = node.tagName || node.localName;
      assertValidXMLName(tagName, 'tag');

      let attrs = '';
      if (node.attributes instanceof Map) {
        for (const [k, v] of node.attributes.entries()) {
          assertValidXMLName(k, 'attribute');
          attrs += ` ${k}="${escapeXMLAttribute(v)}"`;
        }
      } else if (node.attributes && typeof node.attributes.length === 'number') {
        for (let i = 0; i < node.attributes.length; i++) {
          const attr = node.attributes[i];
          assertValidXMLName(attr.name, 'attribute');
          attrs += ` ${attr.name}="${escapeXMLAttribute(attr.value)}"`;
        }
      }

      const children = node.childNodes || [];
      if (children.length === 0) {
        return `<${tagName}${attrs} />`;
      }

      let inner = '';
      for (let i = 0; i < children.length; i++) {
        inner += walk(children[i], depth + 1);
      }
      return `<${tagName}${attrs}>${inner}</${tagName}>`;
    }

    return '';
  }

  return walk(domNode, 0);
}
