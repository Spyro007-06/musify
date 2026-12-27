import * as React from 'react';

/** Ignores the click of the tap in progress. */
function ignoreTap() {
  const ignore = (e: Event) => {
    e.preventDefault();
    e.stopPropagation();
  };
  window.addEventListener('click', ignore, { capture: true, once: true });
  // A swipe sends no click: don't ignore the next tap's instead.
  window.addEventListener('pointerdown', () => window.removeEventListener('click', ignore, true), { capture: true, once: true });
}

/** While `active`, calls `onPress` when you press outside the element the returned ref is on (closes dropdowns). */
export function useOutsidePress<T extends HTMLElement>(active: boolean, onPress: () => void) {
  const ref = React.useRef<T>(null);
  React.useEffect(() => {
    if (!active) return;
    // Not mousedown: iPhones don't send it for a tap on something that isn't clickable.
    const handlePointerDown = (e: PointerEvent) => {
      if (ref.current?.contains(e.target as Node)) return;
      onPress();
      // On a touchscreen that tap only closes the menu: in a song list it would also start the song it lands on.
      if (e.pointerType !== 'mouse') ignoreTap();
    };
    document.addEventListener('pointerdown', handlePointerDown);
    return () => document.removeEventListener('pointerdown', handlePointerDown);
  }, [active, onPress]);
  return ref;
}
