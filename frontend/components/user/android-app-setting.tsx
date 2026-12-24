import { Download, Smartphone } from 'lucide-react';

/** The Android app's download (built from /android). Hidden inside the installed app. */
export function AndroidAppSetting() {
  return (
    <div className="rounded-2xl border border-white/10 bg-neutral-900/60 p-6 sm:p-8 space-y-2 [@media(display-mode:standalone)]:hidden">
      <div className="flex items-center justify-between gap-4">
        <h2 className="flex items-center gap-2 text-sm font-semibold text-white">
          <Smartphone className="h-4 w-4 text-brand-400" aria-hidden="true" />
          Android app
        </h2>
        <a
          href="/musify.apk"
          download
          className="inline-flex shrink-0 items-center gap-2 rounded-full bg-brand-500 px-5 py-2 text-sm font-semibold text-black hover:bg-brand-400"
        >
          <Download className="h-4 w-4" aria-hidden="true" /> Download APK
        </a>
      </div>
      <p className="text-xs text-neutral-400 leading-relaxed">
        On your phone, open the downloaded file and let your browser install apps when Android asks. Needs Android 8 or
        newer, with Chrome. New Musify features arrive by themselves. If you installed the app before version 1.1, install
        it again over the old one for icon shortcuts and music that keeps playing when you open a shared song.
      </p>
    </div>
  );
}
