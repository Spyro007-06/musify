'use client';

import * as React from 'react';
import { createPortal } from 'react-dom';
import { PictureInPicture2 } from 'lucide-react';
import { usePlayerStore } from '@/stores/player-store';
import { toast } from '@/stores/toast-store';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { useCoverTint } from '@/hooks/use-cover-tint';
import { cn } from '@/lib/utils/cn';
import { PlayerControls } from './player-controls';
import { PlayerProgress } from './player-progress';

// Safari and phones don't have it, and TypeScript doesn't know it yet.
type WithSmallWindow = Window & {
  documentPictureInPicture?: { requestWindow(size: { width: number; height: number }): Promise<Window> };
};
const neverChanges = () => () => {};

/** A button for a small player window that stays on top of other windows. Shows nothing where the browser has none. */
export function PlayerWindow() {
  const hasTrack = Boolean(usePlayerStore((s) => s.currentTrack));
  const canOpen = React.useSyncExternalStore(
    neverChanges,
    () => 'documentPictureInPicture' in window,
    () => false
  );
  const [opened, setOpened] = React.useState<Window | null>(null);

  // Logging out takes it along.
  React.useEffect(() => () => opened?.close(), [opened]);

  const open = async () => {
    try {
      const small = await (window as WithSmallWindow).documentPictureInPicture!.requestWindow({ width: 320, height: 420 });
      // It starts as an empty page, without the site's styles and fonts.
      document
        .querySelectorAll('link[rel="stylesheet"], style')
        .forEach((style) => small.document.head.append(style.cloneNode(true)));
      small.document.documentElement.lang = document.documentElement.lang;
      small.document.documentElement.className = document.documentElement.className;
      small.document.body.className = document.body.className;
      small.document.title = 'MUSIFY';
      small.addEventListener('pagehide', () => setOpened(null), { once: true });
      setOpened(small);
    } catch {
      toast.error('Couldn’t open the small player.');
    }
  };

  if (!canOpen) return null;

  return (
    <>
      <button
        type="button"
        onClick={() => (opened ? opened.close() : void open())}
        disabled={!hasTrack && !opened}
        aria-label="Small player on top of other windows"
        title="Small player on top of other windows"
        aria-pressed={opened !== null}
        className={cn(
          'flex h-8 w-8 items-center justify-center rounded-full disabled:opacity-30 disabled:cursor-not-allowed transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
          opened ? 'text-brand-400 bg-brand-500/10' : 'text-neutral-400 hover:text-white hover:bg-white/5'
        )}
      >
        <PictureInPicture2 className="h-4 w-4" />
      </button>
      {opened && createPortal(<SmallPlayer />, opened.document.body)}
    </>
  );
}

function SmallPlayer() {
  const track = usePlayerStore((s) => s.currentTrack);
  const tint = useCoverTint(track?.artwork);

  return (
    // Made flat, it keeps its buttons: the cover gives way first, then the title.
    <main style={tint} className="tinted flex h-dvh flex-col justify-end overflow-hidden bg-tint-back">
      <div className="relative min-h-0 flex-1 [mask-image:linear-gradient(#000_70%,transparent)]">
        <ImageWithFallback src={track?.artwork} alt="" fill sizes="320px" className="object-cover" />
      </div>
      <div className="flex shrink-0 flex-col items-center px-4 pb-2 pt-3">
        <p className="w-full truncate text-sm font-semibold text-white">{track?.title ?? 'MUSIFY Player'}</p>
        <p className="w-full truncate text-xs text-neutral-400">
          {track ? track.artists?.map((a) => a.name).join(', ') || 'Unknown Artist' : 'Choose a track to play'}
        </p>
        <PlayerProgress />
        <PlayerControls />
      </div>
    </main>
  );
}
