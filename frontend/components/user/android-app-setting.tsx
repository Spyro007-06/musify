'use client';

import { Download, Smartphone } from 'lucide-react';
import { useIsAndroid } from '@/hooks/use-is-android';

/** The Android app's download (built from /mobile), on Android phones only. Hidden inside the installed website. */
export function AndroidAppSetting() {
  if (!useIsAndroid()) return null;

  return (
    <div className="rounded-2xl border border-white/10 bg-neutral-900/60 p-6 sm:p-8 space-y-2 [@media(display-mode:standalone)]:hidden">
      <div className="flex items-center justify-between gap-4">
        <h2 className="flex items-center gap-2 text-sm font-semibold text-white">
          <Smartphone className="h-4 w-4 text-brand-400" aria-hidden="true" />
          Android app
        </h2>
        <a
          href="/musify-beta.apk"
          className="inline-flex shrink-0 items-center gap-2 rounded-full bg-brand-500 px-5 py-2 text-sm font-semibold text-black hover:bg-brand-400"
        >
          <Download className="h-4 w-4" aria-hidden="true" /> Download APK
        </a>
      </div>
      <p className="text-xs text-neutral-400 leading-relaxed">
        Open the downloaded file and let your browser install apps when Android asks. Needs Android 8 or newer. Log in
        again in the app, and save the songs again that you want offline. It is a beta: some things, such as Listen
        Together, are still only here on the website.
      </p>
    </div>
  );
}
