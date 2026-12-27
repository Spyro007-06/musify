import type * as React from 'react';

/**
 * How far along an element (0 to 1) a pointer is. The seek and volume bars use this instead of a
 * range input's own dragging, which on iPhone and iPad only starts when you touch exactly the thumb.
 */
export function pointerFraction(e: React.PointerEvent): number {
  const { left, width } = e.currentTarget.getBoundingClientRect();
  return Math.min(1, Math.max(0, (e.clientX - left) / width));
}
