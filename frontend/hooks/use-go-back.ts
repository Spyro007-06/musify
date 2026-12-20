'use client';

import * as React from 'react';
import { usePathname, useRouter } from 'next/navigation';

// Whether this tab has moved between pages inside the app, so history.back() stays in Musify.
let lastPath: string | null = null;
let hasInAppHistory = false;

/** Mounted once (AppShell): notes every page change. */
export function useTrackNavigation() {
  const pathname = usePathname();
  React.useEffect(() => {
    if (lastPath !== null && lastPath !== pathname) hasInAppHistory = true;
    lastPath = pathname;
  }, [pathname]);
}

/** Back to the page the user came from; `fallback` when they landed here directly (new tab, shared link). */
export function useGoBack(fallback: string) {
  const router = useRouter();
  return React.useCallback(() => (hasInAppHistory ? router.back() : router.push(fallback)), [router, fallback]);
}
