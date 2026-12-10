import type { ReactNode, ReactPortal } from 'react';

export interface FyreRootOptions {
  identifierPrefix?: string;
  onRecoverableError?: (error: unknown) => void;
}

export interface FyreRoot {
  render(children: ReactNode): void;
  unmount(): void;
}

export function createRoot(container: Element, options?: FyreRootOptions): FyreRoot;
export function createPortal(children: ReactNode, container: Element, key?: string | null): ReactPortal;
export function flushSync<R>(fn: () => R): R;
export function vmlTag(tagName: string): string;
