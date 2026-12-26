import { useSyncExternalStore } from 'react';

const neverChanges = () => () => {};

/** Whether this is an Android phone, the only place the app can be installed. The server can't know, so it says no. */
export function useIsAndroid(): boolean {
  return useSyncExternalStore(
    neverChanges,
    () => /Android/i.test(navigator.userAgent),
    () => false,
  );
}
