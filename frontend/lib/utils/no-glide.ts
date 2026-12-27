/**
 * Ref for a drag area (`touch-none`). After a quick drag Chrome glides on, although nothing scrolls
 * there, and the next tap only stops that glide. Cancelling the drag's touch events prevents it.
 */
export function noGlide(el: HTMLElement | null) {
  let [x, y] = [0, 0];
  el?.addEventListener('touchstart', (e) => ([x, y] = [e.touches[0].clientX, e.touches[0].clientY]), { passive: true });
  el?.addEventListener(
    'touchmove',
    (e) => {
      const { clientX, clientY } = e.touches[0];
      // Not for the small wobble of a tap: Safari might then drop the tap on a button in the area.
      if (e.cancelable && Math.hypot(clientX - x, clientY - y) > 10) e.preventDefault();
    },
    { passive: false }
  );
}
