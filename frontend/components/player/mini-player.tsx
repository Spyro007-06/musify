'use client';

import * as React from 'react';
import { Maximize2, ListMusic, ListPlus, Heart, Disc3, Play, Pause, Loader2, MicVocal } from 'lucide-react';
import { usePlayerStore } from '@/stores/player-store';
import { useUiStore } from '@/stores/ui-store';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { AddToPlaylistModal } from '@/components/playlist/add-to-playlist-modal';
import { Track } from '@/types/track';
import { PlayerControls } from './player-controls';
import { PlayerProgress } from './player-progress';
import { PlayerVolume } from './player-volume';
import { PlayerWindow } from './player-window';
import { useLikeTrack } from '@/hooks/use-music';
import { DownloadIcon, useDownloadTrack, useIsDownloaded } from '@/hooks/use-download-track';
import { useCoverTint } from '@/hooks/use-cover-tint';
import { toast } from '@/stores/toast-store';
import { cn } from '@/lib/utils/cn';

// Its own component so the per-tick time update re-renders only this bar.
function MobileProgressFill() {
  const percent = usePlayerStore((s) =>
    s.duration > 0 ? Math.min(100, Math.max(0, (s.currentTime / s.duration) * 100)) : 0
  );
  return <div className="h-full bg-tint-accent transition-[width]" style={{ width: `${percent}%` }} />;
}

export function MiniPlayer() {
  const currentTrack = usePlayerStore((s) => s.currentTrack);
  const isPlaying = usePlayerStore((s) => s.isPlaying);
  const isLoading = usePlayerStore((s) => s.isLoading);
  const error = usePlayerStore((s) => s.error);
  const isQueueOpen = usePlayerStore((s) => s.isQueueOpen);
  // Songs still to come: your queued ones plus the rest of the context.
  const upNext = usePlayerStore((s) => s.userQueue.length + Math.max(0, s.queue.length - s.currentIndex - 1));
  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const openExpanded = usePlayerStore((s) => s.openExpanded);
  const toggleQueue = usePlayerStore((s) => s.toggleQueue);
  const setLyricsOpen = useUiStore((s) => s.setLyricsOpen);
  const setError = usePlayerStore((s) => s.setError);

  const [isLiked, setIsLiked] = React.useState(Boolean(currentTrack?.isLiked));
  // The song the playlist picker was opened for — kept even if playback moves
  // on while it's open, so it adds what you tapped on.
  const [playlistTrack, setPlaylistTrack] = React.useState<Track | null>(null);
  const likeMutation = useLikeTrack();
  const downloadTrack = useDownloadTrack();
  const isDownloaded = useIsDownloaded(currentTrack?.id);

  React.useEffect(() => {
    setIsLiked(Boolean(currentTrack?.isLiked));
  }, [currentTrack]);

  // Route playback failures through the shared toast stack instead of a
  // bespoke floating banner — gets auto-dismiss and stacking for free, and
  // can't get stuck on screen if the store's error is never cleared.
  React.useEffect(() => {
    if (!error) return;
    toast.error(error);
    setError(null);
  }, [error, setError]);

  const handleLike = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!currentTrack || likeMutation.isPending) return;
    const nextState = !isLiked;
    setIsLiked(nextState);
    likeMutation.mutate({ trackId: currentTrack.id, isLiked: !nextState });
  };

  const artwork = currentTrack?.artwork;
  const tint = useCoverTint(artwork);
  const artists = currentTrack?.artists?.map((a) => a.name).join(', ') || 'Unknown Artist';

  return (
    <>
      {/* 1. Mobile Mini Player (< md screen) */}
      {currentTrack && (
        <div
          style={tint}
          className={cn(
            'tinted fixed bottom-[calc(4rem+env(safe-area-inset-bottom,0px))] left-2 right-2 z-30 md:hidden',
            'h-14 rounded-2xl bg-tint-back px-3 flex items-center justify-between overflow-hidden shadow-lg shadow-black/50',
            // Phone held sideways: one row at the bottom, menu on the left half, player on the right.
            'short:left-1/2 short:right-0 short:bottom-0 short:rounded-none short:h-[calc(3.5rem+env(safe-area-inset-bottom,0px))] short:pb-[env(safe-area-inset-bottom,0px)] short:pr-[calc(0.75rem+env(safe-area-inset-right,0px))]'
          )}
        >
        {/* Thin progress indicator — a bare bar, not the full
            PlayerProgress (its thumb + hit-area need more than 4px of
            height and were getting clipped to invisible here). Tapping
            the row already opens the expanded player's full seek bar, so taps
            go through this one: Safari gave them to the song behind it. */}
        <div className="pointer-events-none absolute bottom-0 short:bottom-auto short:top-0 left-0 right-0 h-[3px] bg-white/15">
          <MobileProgressFill />
        </div>

        {/* Track info (Click opens expanded player) */}
        <button
          type="button"
          onClick={openExpanded}
          className="flex h-full items-center gap-2.5 flex-1 min-w-0 pr-2 text-left"
        >
          <span className="sr-only">Open player:</span>
          <div className="relative h-10 w-10 shrink-0 overflow-hidden rounded-md bg-neutral-800 shadow-sm">
            <ImageWithFallback
              src={artwork}
              alt={currentTrack?.title || 'No track'}
              fallbackIcon={<Disc3 className="h-5 w-5 text-neutral-600" />}
              fill
              sizes="40px"
              className="object-cover"
            />
          </div>

          <div className="overflow-hidden">
            <p className="truncate text-xs font-semibold text-white">
              {currentTrack?.title || 'MUSIFY Player'}
            </p>
            <p className="truncate text-[11px] text-neutral-400">
              {currentTrack ? artists : 'Select a track to play'}
            </p>
          </div>
        </button>

        {/* Mobile Actions: Add to playlist + Like + Play/Pause */}
        <div className="flex items-center gap-1 shrink-0">
          <button
            type="button"
            onClick={() => setPlaylistTrack(currentTrack)}
            aria-label="Add to playlist"
            className="flex h-11 w-11 items-center justify-center rounded-full text-white/80 hover:text-white"
          >
            <ListPlus className="h-5 w-5" />
          </button>

          {currentTrack && (
            <button
              type="button"
              onClick={handleLike}
              aria-label={isLiked ? 'Unlike' : 'Like'}
              className={cn(
                'flex h-11 w-11 items-center justify-center rounded-full text-white/80 hover:text-white',
                isLiked && 'text-tint-accent'
              )}
            >
              <Heart className={cn('h-5 w-5', isLiked && 'fill-current')} />
            </button>
          )}

          <button
            type="button"
            onClick={togglePlay}
            disabled={!currentTrack && !isLoading}
            aria-label={isPlaying ? 'Pause' : 'Play'}
            className="flex h-11 w-11 items-center justify-center rounded-full bg-tint-accent text-black shadow-md hover:scale-105 active:scale-95 transition-all disabled:opacity-40"
          >
            {isLoading ? (
              <Loader2 className="h-5 w-5 animate-spin text-black" />
            ) : isPlaying ? (
              <Pause className="h-5 w-5 fill-current" />
            ) : (
              <Play className="h-5 w-5 fill-current ml-0.5" />
            )}
          </button>
        </div>
      </div>
      )}

      {/* 2. Desktop Mini Player (>= md screen) */}
      <div
        role="region"
        aria-label="Audio Player"
        style={tint}
        className="tinted hidden md:flex h-[calc(5rem+env(safe-area-inset-bottom,0px))] pb-[env(safe-area-inset-bottom,0px)] w-full shrink-0 border-t border-white/10 bg-tint-deep bg-gradient-to-r from-tint-back to-tint-deep px-4 lg:px-6 items-center justify-between select-none z-30"
      >
        {/* Left column: Track Info & Like Button */}
        <div className="flex items-center gap-3.5 w-1/3 lg:w-1/4 max-w-xs">
          {currentTrack ? (
            <>
              <div
                onClick={openExpanded}
                className="group relative h-12 w-12 shrink-0 overflow-hidden rounded-lg bg-neutral-900 shadow-md cursor-pointer border border-white/5"
              >
                <ImageWithFallback
                  src={artwork}
                  alt={currentTrack.title}
                  fallbackIcon={<Disc3 className="h-6 w-6 text-neutral-600" />}
                  fill
                  sizes="48px"
                  className="object-cover transition-transform group-hover:scale-105"
                />
                <div className="absolute inset-0 bg-black/40 opacity-0 group-hover:opacity-100 flex items-center justify-center transition-opacity">
                  <Maximize2 className="h-4 w-4 text-white" />
                </div>
              </div>

              <div className="overflow-hidden pr-1">
                <p
                  onClick={openExpanded}
                  className="truncate text-sm font-semibold text-white hover:underline cursor-pointer"
                >
                  {currentTrack.title}
                </p>
                <p className="truncate text-xs text-neutral-400 hover:text-neutral-300">
                  {artists}
                </p>
              </div>

              <button
                type="button"
                onClick={handleLike}
                aria-label={isLiked ? 'Unlike' : 'Like'}
                className={cn(
                  'flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 transition-colors',
                  isLiked && 'text-tint-accent hover:text-tint-accent'
                )}
              >
                <Heart className={cn('h-4 w-4', isLiked && 'fill-current')} />
              </button>

              <button
                type="button"
                onClick={() => setPlaylistTrack(currentTrack)}
                aria-label="Add to playlist"
                title="Add to playlist"
                className="hidden lg:flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 transition-colors"
              >
                <ListPlus className="h-4 w-4" />
              </button>
            </>
          ) : (
            <div className="flex items-center gap-3 text-neutral-500">
              <div className="h-12 w-12 rounded-lg bg-neutral-900 border border-neutral-800 flex items-center justify-center">
                <Disc3 className="h-6 w-6 text-neutral-700" />
              </div>
              <div>
                <p className="text-xs font-medium text-neutral-400">MUSIFY Player</p>
                <p className="text-[11px] text-neutral-500">Choose a track to play</p>
              </div>
            </div>
          )}
        </div>

        {/* Center column: Player Controls & Seekable Progress Bar */}
        <div className="flex flex-col items-center gap-1.5 flex-1 max-w-xl px-4">
          <PlayerControls size="md" />
          <PlayerProgress className="max-w-md" />
        </div>

        {/* Right column: Queue Toggle, Volume Slider, Small Window, Expand Button */}
        <div className="flex shrink-0 items-center justify-end gap-2 lg:min-w-[300px]">
          {/* Lyrics: opens the full player on its lyrics view */}
          <button
            type="button"
            onClick={() => {
              setLyricsOpen(true);
              openExpanded();
            }}
            disabled={!currentTrack}
            aria-label="Show lyrics"
            className="flex h-8 w-8 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 disabled:opacity-30 disabled:cursor-not-allowed transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
          >
            <MicVocal className="h-4 w-4" />
          </button>

          {/* Download Button */}
          <button
            type="button"
            onClick={() => currentTrack && downloadTrack(currentTrack)}
            disabled={!currentTrack}
            aria-label={isDownloaded ? 'Download current track (saved in Musify)' : 'Download current track'}
            className="flex h-8 w-8 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 disabled:opacity-30 disabled:cursor-not-allowed transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
          >
            <DownloadIcon trackId={currentTrack?.id} className="h-4 w-4" />
          </button>

          {/* Queue Button */}
          <button
            type="button"
            onClick={toggleQueue}
            aria-label="Toggle Play Queue"
            aria-expanded={isQueueOpen}
            className={cn(
              'relative flex h-8 w-8 items-center justify-center rounded-full transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
              isQueueOpen
                ? 'text-tint-accent bg-white/10'
                : 'text-neutral-400 hover:text-white hover:bg-white/5'
            )}
          >
            <ListMusic className="h-4 w-4" />
            {upNext > 0 && (
              <span className="absolute -top-0.5 -right-0.5 flex h-3.5 w-3.5 items-center justify-center rounded-full bg-tint-accent text-[9px] font-bold text-black">
                {upNext > 99 ? '99+' : upNext}
              </span>
            )}
          </button>

          {/* Volume Control */}
          <PlayerVolume sliderWidth="hidden lg:flex w-24" />

          <PlayerWindow />

          {/* Expand Fullscreen Button */}
          <button
            type="button"
            onClick={openExpanded}
            disabled={!currentTrack}
            aria-label="Expand Player View"
            className="flex h-8 w-8 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 disabled:opacity-30 disabled:cursor-not-allowed transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
          >
            <Maximize2 className="h-4 w-4" />
          </button>
        </div>
      </div>

      <AddToPlaylistModal
        isOpen={playlistTrack !== null}
        onClose={() => setPlaylistTrack(null)}
        track={playlistTrack}
      />
    </>
  );
}
