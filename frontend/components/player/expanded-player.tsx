'use client';

import * as React from 'react';
import { ChevronDown, ListMusic, ListPlus, Heart, Disc3, MicVocal, Users } from 'lucide-react';
import { usePlayerStore } from '@/stores/player-store';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { PlayerProgress } from './player-progress';
import { PlayerControls } from './player-controls';
import { PlayerVolume } from './player-volume';
import { LyricsPanel } from './lyrics-panel';
import { useUiStore } from '@/stores/ui-store';
import { shareInvite, startSession, useTogetherStore } from '@/stores/together-store';
import { useLikeTrack } from '@/hooks/use-music';
import { DownloadIcon, useDownloadTrack, useIsDownloaded } from '@/hooks/use-download-track';
import { useFocusTrap } from '@/hooks/use-focus-trap';
import { useBackToClose } from '@/hooks/use-back-to-close';
import { useSwipeDown } from '@/hooks/use-swipe-down';
import { AddToPlaylistModal } from '@/components/playlist/add-to-playlist-modal';
import { cn } from '@/lib/utils/cn';

export function ExpandedPlayer() {
  const isExpanded = usePlayerStore((s) => s.isExpanded);
  const closeExpanded = usePlayerStore((s) => s.closeExpanded);
  const currentTrack = usePlayerStore((s) => s.currentTrack);
  const toggleQueue = usePlayerStore((s) => s.toggleQueue);
  const isPlaying = usePlayerStore((s) => s.isPlaying);
  const queueSource = usePlayerStore((s) => s.queueSource);
  const lyricsOpen = useUiStore((s) => s.lyricsOpen);
  const toggleLyrics = useUiStore((s) => s.toggleLyrics);
  const togetherRole = useTogetherStore((s) => s.role);

  const [isLiked, setIsLiked] = React.useState(Boolean(currentTrack?.isLiked));
  const [isAddToPlaylistOpen, setIsAddToPlaylistOpen] = React.useState(false);
  const likeMutation = useLikeTrack();
  const downloadTrack = useDownloadTrack();
  const isDownloaded = useIsDownloaded(currentTrack?.id);

  React.useEffect(() => {
    setIsLiked(Boolean(currentTrack?.isLiked));
  }, [currentTrack]);

  // Handle Escape key to dismiss and body scroll lock
  React.useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && isExpanded && !isAddToPlaylistOpen && !usePlayerStore.getState().isQueueOpen) {
        closeExpanded();
      }
    };
    if (isExpanded) {
      window.addEventListener('keydown', handleKeyDown);
      document.body.style.overflow = 'hidden';
    }
    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      document.body.style.overflow = '';
    };
  }, [isExpanded, closeExpanded, isAddToPlaylistOpen]);

  const dialogRef = useFocusTrap<HTMLDivElement>(isExpanded && !!currentTrack);
  // Phones: Back and a downward swipe both close the player, like a native app.
  useBackToClose(isExpanded && !!currentTrack, closeExpanded);
  const swipe = useSwipeDown(closeExpanded);

  if (!isExpanded || !currentTrack) return null;

  const artwork = currentTrack.artwork;
  const artists = currentTrack.artists?.map((a) => a.name).join(', ') || 'Unknown Artist';

  const handleLikeToggle = () => {
    if (likeMutation.isPending) return;
    const nextState = !isLiked;
    setIsLiked(nextState);
    likeMutation.mutate({ trackId: currentTrack.id, isLiked: !nextState });
  };

  return (
    <div
      ref={dialogRef}
      role="dialog"
      aria-label="Expanded Music Player"
      aria-modal="true"
      style={swipe.style}
      className="fixed inset-0 z-50 flex flex-col bg-gradient-to-b from-neutral-900/90 via-neutral-950 to-black px-4 pt-[calc(1rem+env(safe-area-inset-top,0px))] pb-[calc(1rem+env(safe-area-inset-bottom,0px))] sm:p-8 short:pl-[calc(1rem+env(safe-area-inset-left,0px))] short:pr-[calc(1rem+env(safe-area-inset-right,0px))] short:pt-[calc(0.5rem+env(safe-area-inset-top,0px))] short:pb-[calc(0.5rem+env(safe-area-inset-bottom,0px))] backdrop-blur-2xl animate-in fade-in zoom-in-95 duration-200 transition-transform ease-out"
    >
      {/* Background ambient artwork glow */}
      <div className="pointer-events-none absolute inset-0 overflow-hidden opacity-30 blur-3xl">
        <div
          className="absolute -top-1/4 left-1/2 h-[600px] w-[600px] -translate-x-1/2 rounded-full bg-brand-600/30"
          style={{
            backgroundImage: artwork ? `url(${artwork})` : undefined,
            backgroundSize: 'cover',
            backgroundPosition: 'center',
          }}
        />
      </div>

      {/* Top Header (also a drag handle: swipe down to close) */}
      <div {...swipe.handlers} className="relative z-10 flex touch-none items-center justify-between">
        <button
          type="button"
          onClick={closeExpanded}
          aria-label="Minimize player"
          className="flex h-11 w-11 items-center justify-center rounded-full text-neutral-300 hover:text-white hover:bg-white/10 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
        >
          <ChevronDown className="h-6 w-6" />
        </button>

        <div className="flex flex-col items-center text-center">
          <span className="text-[10px] uppercase tracking-widest text-neutral-400 font-semibold">
            {queueSource ? 'Playing from' : currentTrack.album?.title ? 'Playing from album' : 'Now playing'}
          </span>
          <span className="text-xs font-medium text-white truncate max-w-[200px] sm:max-w-xs">
            {queueSource || currentTrack.album?.title || currentTrack.title}
          </span>
        </div>

        <div className="flex items-center gap-1">
          {/* Listen Together: start hosting (or invite more friends); a guest is already in someone's session. */}
          {togetherRole !== 'guest' && (
            <button
              type="button"
              onClick={() => shareInvite(startSession())}
              aria-label={togetherRole === 'host' ? 'Invite friends to listen together' : 'Listen together'}
              className={cn(
                'flex h-11 w-11 items-center justify-center rounded-full transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
                togetherRole === 'host' ? 'text-brand-400 bg-brand-500/10' : 'text-neutral-300 hover:text-white hover:bg-white/10'
              )}
            >
              <Users className="h-5 w-5" />
            </button>
          )}
          <button
            type="button"
            onClick={toggleLyrics}
            aria-label={lyricsOpen ? 'Show artwork' : 'Show lyrics'}
            aria-pressed={lyricsOpen}
            className={cn(
              'flex h-11 w-11 items-center justify-center rounded-full transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
              lyricsOpen ? 'text-brand-400 bg-brand-500/10' : 'text-neutral-300 hover:text-white hover:bg-white/10'
            )}
          >
            <MicVocal className="h-5 w-5" />
          </button>
          <button
            type="button"
            onClick={toggleQueue}
            aria-label="Toggle Queue"
            className="flex h-11 w-11 items-center justify-center rounded-full text-neutral-300 hover:text-white hover:bg-white/10 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
          >
            <ListMusic className="h-5 w-5" />
          </button>
        </div>
      </div>

      {/* Main Center Area (a phone held sideways: artwork or lyrics on the left, controls on the right) */}
      <div className="relative z-10 flex min-h-0 flex-1 flex-col items-center justify-center py-6 max-w-lg mx-auto w-full short:max-w-4xl short:flex-row short:gap-6 short:py-2">
        {/* Lyrics in place of the artwork when toggled on */}
        {lyricsOpen ? (
          <LyricsPanel className="max-h-[420px] min-h-0 w-full max-w-[420px] flex-1 short:h-full" />
        ) : (
          <div
            {...swipe.handlers}
            className="relative aspect-square w-full max-w-[min(420px,calc(100dvh-24rem))] short:h-full short:w-auto short:max-w-[45%] short:shrink-0 touch-none overflow-hidden rounded-2xl bg-neutral-900 shadow-2xl border border-white/10"
          >
            <ImageWithFallback
              src={artwork}
              alt={currentTrack.title}
              fallbackIcon={<Disc3 className={cn('h-1/3 w-1/3 text-neutral-600', isPlaying && 'animate-spin-slow')} />}
              fill
              priority
              sizes="420px"
              className="object-cover"
            />
          </div>
        )}

        <div className="w-full shrink-0 short:w-auto short:min-w-0 short:flex-1">
          {/* Track Title, Artist, and Like button */}
          <div className="mt-8 short:mt-0 flex items-center justify-between w-full px-2">
            <div className="min-w-0 pr-4">
              <h2 className="text-xl sm:text-2xl font-bold tracking-tight text-white truncate">
                {currentTrack.title}
              </h2>
              <p className="text-sm sm:text-base text-neutral-400 truncate mt-1">
                {artists}
              </p>
            </div>

            <div className="flex items-center gap-1 shrink-0">
              <button
                type="button"
                onClick={() => setIsAddToPlaylistOpen(true)}
                aria-label="Add to playlist"
                className="flex h-11 w-11 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
              >
                <ListPlus className="h-5 w-5" />
              </button>

              <button
                type="button"
                onClick={() => downloadTrack(currentTrack)}
                aria-label={isDownloaded ? 'Download (saved in Musify)' : 'Download'}
                className="flex h-11 w-11 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
              >
                <DownloadIcon trackId={currentTrack?.id} className="h-5 w-5" />
              </button>

              <button
                type="button"
                onClick={handleLikeToggle}
                aria-label={isLiked ? 'Unlike' : 'Like'}
                className={cn(
                  'flex h-11 w-11 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/5 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
                  isLiked && 'text-brand-400 hover:text-brand-300'
                )}
              >
                <Heart className={cn('h-6 w-6', isLiked && 'fill-current')} />
              </button>
            </div>
          </div>

          {/* Progress Slider */}
          <div className="mt-4 sm:mt-6 w-full px-2">
            <PlayerProgress />
          </div>

          {/* Big Controls */}
          <div className="mt-4 sm:mt-6 flex items-center justify-center w-full">
            <PlayerControls size="lg" />
          </div>

          {/* Volume Slider in bottom bar */}
          <div className="mt-8 hidden sm:flex short:hidden items-center justify-center w-full max-w-xs mx-auto">
            <PlayerVolume sliderWidth="w-48" />
          </div>
        </div>
      </div>

      <AddToPlaylistModal
        isOpen={isAddToPlaylistOpen}
        onClose={() => setIsAddToPlaylistOpen(false)}
        track={currentTrack}
      />
    </div>
  );
}
