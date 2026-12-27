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
import { useCoverTint } from '@/hooks/use-cover-tint';
import { useFocusTrap } from '@/hooks/use-focus-trap';
import { useBackToClose } from '@/hooks/use-back-to-close';
import { useSwipeDown } from '@/hooks/use-swipe-down';
import { AddToPlaylistModal } from '@/components/playlist/add-to-playlist-modal';
import { cn } from '@/lib/utils/cn';

const ICON_BUTTON =
  'flex h-11 w-11 shrink-0 items-center justify-center rounded-full transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-tint-accent';
const ICON_OFF = 'text-white/80 hover:text-white hover:bg-white/10';
const ICON_ON = 'text-tint-accent bg-white/10';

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
  const tint = useCoverTint(currentTrack?.artwork);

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
      style={{ ...tint, ...swipe.style }}
      className={cn(
        'tinted fixed inset-0 z-50 flex flex-col overflow-hidden bg-tint-deep bg-gradient-to-b from-tint-back from-50% to-tint-deep',
        'animate-[player-in_300ms_cubic-bezier(0.2,0.8,0.2,1)] pt-[calc(0.5rem+env(safe-area-inset-top,0px))] pb-[calc(0.75rem+env(safe-area-inset-bottom,0px))] short:pb-[env(safe-area-inset-bottom,0px)]',
        // On a wide screen the cover fills the left side.
        '[--cover:min(58vw,100dvh)] wide:pl-[--cover] wide:pr-[env(safe-area-inset-right,0px)]'
      )}
    >
      {/* Top Header (also a drag handle: swipe down to close) */}
      <div {...swipe.handlers} className="relative z-10 flex shrink-0 touch-none items-center justify-between gap-2 px-2 sm:px-6 short:px-2">
        <button type="button" onClick={closeExpanded} aria-label="Minimize player" className={cn(ICON_BUTTON, ICON_OFF)}>
          <ChevronDown className="h-6 w-6" />
        </button>

        <div className="flex min-w-0 flex-col items-center text-center">
          <span className="text-[10px] uppercase tracking-widest text-white/80 font-semibold">
            {queueSource ? 'Playing from' : currentTrack.album?.title ? 'Playing from album' : 'Now playing'}
          </span>
          <span className="w-full text-xs font-medium text-white truncate">
            {queueSource || currentTrack.album?.title || currentTrack.title}
          </span>
        </div>

        {/* Listen Together: start hosting (or invite more friends); a guest is already in someone's session. */}
        {togetherRole === 'guest' ? (
          <span className="w-11 shrink-0" />
        ) : (
          <button
            type="button"
            onClick={() => shareInvite(startSession())}
            aria-label={togetherRole === 'host' ? 'Invite friends to listen together' : 'Listen together'}
            className={cn(ICON_BUTTON, togetherRole === 'host' ? ICON_ON : ICON_OFF)}
          >
            <Users className="h-5 w-5" />
          </button>
        )}
      </div>

      {/* The cover, or the lyrics in its place */}
      {lyricsOpen ? (
        <div className="flex min-h-0 flex-1 justify-center px-5 sm:px-8 wide:absolute wide:inset-y-0 wide:left-0 wide:w-[--cover] wide:py-6 short:pl-[calc(1.25rem+env(safe-area-inset-left,0px))] short:pr-0 short:py-2">
          <LyricsPanel className="min-h-0 w-full max-w-lg" />
        </div>
      ) : (
        <div {...swipe.handlers} className="relative min-h-0 flex-1 touch-none wide:absolute wide:inset-y-0 wide:left-0 wide:w-[--cover]">
          {/* Upright it reaches a little below the header and the title, where it has nearly melted away. */}
          <div
            key={artwork}
            className={cn(
              'melt-y wide:melt-right absolute inset-x-0 top-1/2 h-[calc(100%+4rem)] max-h-[100vw] -translate-y-1/2 animate-[cover-in_500ms_ease-out] transition-opacity duration-300',
              'wide:inset-0 wide:h-full wide:max-h-none wide:translate-y-0',
              !isPlaying && 'opacity-60'
            )}
          >
            <ImageWithFallback
              src={artwork}
              alt={currentTrack.title}
              fallbackIcon={<Disc3 className={cn('h-1/3 w-1/3 text-neutral-600', isPlaying && 'animate-spin-slow')} />}
              fill
              priority
              sizes="100vw"
              className="object-cover"
            />
          </div>
        </div>
      )}

      <div className="relative z-10 mx-auto flex w-full max-w-lg shrink-0 flex-col gap-3 px-6 2xl:max-w-2xl wide:flex-1 wide:justify-center wide:px-4 lg:gap-5 lg:wide:px-8 short:gap-0">
        {/* Track Title, Artist, and Like button */}
        <div className="flex items-center justify-between gap-3">
          <div className="min-w-0">
            <h2 className="line-clamp-2 font-display text-2xl font-bold leading-tight tracking-tight text-white lg:text-3xl lg:leading-tight 2xl:text-4xl 2xl:leading-tight short:line-clamp-1 short:text-xl">
              {currentTrack.title}
            </h2>
            <p className="mt-1 truncate text-sm text-white/80 sm:text-base short:mt-0 short:text-sm">{artists}</p>
          </div>

          <button
            type="button"
            onClick={handleLikeToggle}
            aria-label={isLiked ? 'Unlike' : 'Like'}
            className={cn(ICON_BUTTON, '-mr-2.5', isLiked ? 'text-tint-accent hover:bg-white/10' : ICON_OFF)}
          >
            <Heart className={cn('h-6 w-6', isLiked && 'fill-current')} />
          </button>
        </div>

        {/* Progress Slider */}
        <PlayerProgress wave />

        {/* Big Controls */}
        <PlayerControls size="lg" />

        <div className="flex items-center justify-between">
          <button type="button" onClick={() => setIsAddToPlaylistOpen(true)} aria-label="Add to playlist" className={cn(ICON_BUTTON, ICON_OFF)}>
            <ListPlus className="h-5 w-5" />
          </button>
          <button
            type="button"
            onClick={() => downloadTrack(currentTrack)}
            aria-label={isDownloaded ? 'Download (saved in Musify)' : 'Download'}
            className={cn(ICON_BUTTON, ICON_OFF)}
          >
            <DownloadIcon trackId={currentTrack.id} className="h-5 w-5" />
          </button>
          <PlayerVolume className="hidden sm:flex short:hidden" sliderWidth="w-24" />
          <button
            type="button"
            onClick={toggleLyrics}
            aria-label={lyricsOpen ? 'Show artwork' : 'Show lyrics'}
            aria-pressed={lyricsOpen}
            className={cn(ICON_BUTTON, lyricsOpen ? ICON_ON : ICON_OFF)}
          >
            <MicVocal className="h-5 w-5" />
          </button>
          <button type="button" onClick={toggleQueue} aria-label="Toggle Queue" className={cn(ICON_BUTTON, ICON_OFF)}>
            <ListMusic className="h-5 w-5" />
          </button>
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
