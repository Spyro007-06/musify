'use client';

import * as React from 'react';
import { useRouter } from 'next/navigation';
import { Play, Pause, Heart, Volume2, ListPlus, ListEnd, Trash2, MoreVertical } from 'lucide-react';
import { Track } from '@/types/track';
import { formatDuration } from '@/lib/utils/format-duration';
import { cn } from '@/lib/utils/cn';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { useLikeTrack } from '@/hooks/use-music';
import { useOutsidePress } from '@/hooks/use-outside-press';
import { DownloadIcon, useDownloadTrack, useIsDownloaded } from '@/hooks/use-download-track';
import { usePlayerStore } from '@/stores/player-store';
import { useAuthStore } from '@/stores/auth-store';
import { AddToPlaylistModal } from '@/components/playlist/add-to-playlist-modal';
import { queueTrack } from '@/lib/player/queue-track';

export interface TrackRowProps {
  track: Track;
  index?: number;
  onPlay?: (track: Track) => void;
  onRemove?: (track: Track) => void;
  onAddToPlaylist?: (track: Track) => void;
  showAlbum?: boolean;
  className?: string;
}

export function TrackRow({
  track,
  index,
  onPlay,
  onRemove,
  onAddToPlaylist,
  showAlbum = false,
  className,
}: TrackRowProps) {
  const router = useRouter();
  const isAuthenticated = useAuthStore((s) => s.isAuthenticated);
  const isOffline = useAuthStore((s) => s.isOffline);
  // Not the whole currentTrack: every row on the page would redraw at each song change.
  const isCurrentTrack = usePlayerStore((s) => s.currentTrack?.id === track.id);
  const isTrackPlaying = usePlayerStore((s) => s.isPlaying && s.currentTrack?.id === track.id);
  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const playTrack = usePlayerStore((s) => s.playTrack);

  const [isAddModalOpen, setIsAddModalOpen] = React.useState(false);
  const [isMenuOpen, setIsMenuOpen] = React.useState(false);
  // In the lower half of the screen the menu opens upwards, or the player bar would cover it.
  const [menuOpensUp, setMenuOpensUp] = React.useState(false);
  const menuRef = useOutsidePress<HTMLDivElement>(isMenuOpen, () => setIsMenuOpen(false));

  const artwork = track.artwork;
  const artistNames = track.artists?.map((a) => a.name).join(', ') || 'Unknown Artist';
  const durationSecs =
    track.duration ?? (track.durationMs ? track.durationMs / 1000 : track.durationSeconds ?? 0);

  const [isLiked, setIsLiked] = React.useState(Boolean(track.isLiked));
  const likeMutation = useLikeTrack();
  const downloadTrack = useDownloadTrack();
  const isDownloaded = useIsDownloaded(track.id);

  React.useEffect(() => {
    setIsLiked(Boolean(track.isLiked));
  }, [track.isLiked]);

  const handleLikeToggle = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (likeMutation.isPending) return;
    const wasLiked = isLiked;
    setIsLiked(!wasLiked);
    likeMutation.mutate({ trackId: track.id, isLiked: wasLiked, track });
  };

  const handleAddToPlaylistClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!isAuthenticated && !isOffline) {
      router.push('/login');
      return;
    }
    if (onAddToPlaylist) {
      onAddToPlaylist(track);
    } else {
      setIsAddModalOpen(true);
    }
  };

  const handleAddToQueueClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    queueTrack(track);
  };

  const handleRemoveClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    onRemove?.(track);
  };

  const handleDownloadClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    downloadTrack(track);
  };

  const handleClick = () => {
    if (isCurrentTrack) {
      togglePlay();
    } else if (onPlay) {
      onPlay(track);
    } else {
      playTrack(track);
    }
  };

  return (
    <>
      <div
        data-plays
        onClick={handleClick}
        className={cn(
          'group flex items-center justify-between rounded-xl px-3 py-2 text-sm',
          'border cursor-pointer transition-all duration-200 select-none [container-type:inline-size]',
          // Off-screen rows skip layout/paint (a 192-song playlist is ~10k nodes).
          // Not in Safari (the browser with hanging-punctuation): it draws them only once on screen, so fast scrolling shows empty rows.
          // Not while the "..." menu is open: the containment would clip it.
          isMenuOpen ? 'relative z-20' : 'supports-[not_(hanging-punctuation:first)]:[content-visibility:auto] [contain-intrinsic-size:auto_58px]',
          isCurrentTrack
            ? 'bg-white/[0.08] border-brand-500/20'
            : 'hover:bg-white/[0.06] border-transparent hover:border-white/5',
          className
        )}
      >
        <div className="flex items-center gap-3 overflow-hidden flex-1 min-w-0 pr-3">
          {/* Index or Play/Pause button toggle */}
          {typeof index === 'number' && (
            <div className="flex h-5 w-5 shrink-0 items-center justify-center text-xs text-neutral-400">
              {isTrackPlaying ? (
                <Volume2 className="h-4 w-4 text-brand-400 animate-pulse group-hover:hidden" />
              ) : (
                <span className="group-hover:hidden">{index + 1}</span>
              )}
              <button
                type="button"
                aria-label={isTrackPlaying ? 'Pause' : 'Play'}
                className="hidden group-hover:block"
              >
                {isTrackPlaying ? (
                  <Pause className="h-3.5 w-3.5 fill-current text-white" />
                ) : (
                  <Play className="h-3.5 w-3.5 fill-current text-white" />
                )}
              </button>
            </div>
          )}

          {/* Thumbnail */}
          <div className="relative h-10 w-10 shrink-0 overflow-hidden rounded-md bg-neutral-800 shadow-sm">
            <ImageWithFallback
              src={artwork}
              alt={track.title}
              fill
              sizes="40px"
              className="object-cover"
            />
          </div>

          {/* Title & Artist */}
          <div className="overflow-hidden pr-2 min-w-0 flex-1">
            <div className="flex items-center gap-1.5">
              <p
                className={cn(
                  'truncate font-medium transition-colors',
                  isCurrentTrack
                    ? 'text-brand-400'
                    : 'text-white group-hover:text-brand-400'
                )}
              >
                {track.title}
              </p>
              {track.isExplicit && (
                <span className="shrink-0 rounded bg-neutral-700/80 px-1 py-0.2 text-[9px] font-bold text-neutral-300">
                  E
                </span>
              )}
            </div>
            <p className="truncate text-xs text-neutral-400 group-hover:text-neutral-300 transition-colors">
              {artistNames}
            </p>
          </div>

          {/* Album Title (optional, visible on larger screens) */}
          {showAlbum && track.album?.title && (
            <div className="hidden lg:block w-48 shrink-0 truncate text-xs text-neutral-400 group-hover:text-neutral-300">
              {track.album.title}
            </div>
          )}
        </div>

        {/* Right side: Actions + Duration */}
        <div className="flex items-center gap-1.5 wide-row:gap-2.5 shrink-0">
          {/* Add to queue / Add to playlist / Download / Remove — collapsed into the "..." menu in a narrow row
              (persistent icons there left almost no room for the title), shown inline with
              the existing hover-reveal behavior in a wide one. */}
          <button
            type="button"
            onClick={handleAddToQueueClick}
            aria-label={`Add ${track.title} to queue`}
            title="Add to queue"
            className="relative hidden h-8 w-8 items-center justify-center rounded-full text-neutral-400 wide-row:flex wide-row:opacity-0 wide-row:group-hover:opacity-100 wide-row:group-focus-within:opacity-100 wide-row:[@media(hover:none)]:opacity-100 hover:text-white hover:bg-white/10 transition-all before:absolute before:-inset-1.5 before:content-['']"
          >
            <ListEnd className="h-4 w-4" />
          </button>

          <button
            type="button"
            onClick={handleAddToPlaylistClick}
            aria-label={`Add ${track.title} to playlist`}
            className="relative hidden h-8 w-8 items-center justify-center rounded-full text-neutral-400 wide-row:flex wide-row:opacity-0 wide-row:group-hover:opacity-100 wide-row:group-focus-within:opacity-100 wide-row:[@media(hover:none)]:opacity-100 hover:text-white hover:bg-white/10 transition-all before:absolute before:-inset-1.5 before:content-['']"
          >
            <ListPlus className="h-4 w-4" />
          </button>

          <button
            type="button"
            onClick={handleDownloadClick}
            aria-label={isDownloaded ? `Download ${track.title} (saved in Musify)` : `Download ${track.title}`}
            className={cn(
              "relative hidden h-8 w-8 items-center justify-center rounded-full text-neutral-400 wide-row:flex wide-row:opacity-0 wide-row:group-hover:opacity-100 wide-row:group-focus-within:opacity-100 wide-row:[@media(hover:none)]:opacity-100 hover:text-white hover:bg-white/10 transition-all before:absolute before:-inset-1.5 before:content-['']",
              isDownloaded && 'wide-row:opacity-100' // a saved song shows its check without hovering
            )}
          >
            <DownloadIcon trackId={track.id} className="h-4 w-4" />
          </button>

          {onRemove && (
            <button
              type="button"
              onClick={handleRemoveClick}
              aria-label={`Remove ${track.title} from playlist`}
              className="relative hidden h-8 w-8 items-center justify-center rounded-full text-neutral-400 wide-row:flex wide-row:opacity-0 wide-row:group-hover:opacity-100 wide-row:group-focus-within:opacity-100 wide-row:[@media(hover:none)]:opacity-100 hover:text-danger-400 hover:bg-danger-950/30 transition-all before:absolute before:-inset-1.5 before:content-['']"
            >
              <Trash2 className="h-4 w-4" />
            </button>
          )}

          {/* Narrow rows: overflow menu carrying the same actions */}
          <div ref={menuRef} className="relative wide-row:hidden">
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation();
                setMenuOpensUp(e.currentTarget.getBoundingClientRect().top > window.innerHeight / 2);
                setIsMenuOpen((open) => !open);
              }}
              aria-label={`More options for ${track.title}`}
              aria-expanded={isMenuOpen}
              className="relative flex h-8 w-8 items-center justify-center rounded-full text-neutral-400 hover:text-white hover:bg-white/10 transition-colors before:absolute before:-inset-1.5 before:content-['']"
            >
              <MoreVertical className="h-4 w-4" />
            </button>

            {isMenuOpen && (
              <div
                role="menu"
                className={cn(
                  'absolute right-0 z-20 w-44 overflow-hidden rounded-xl border border-neutral-800 bg-neutral-900 py-1 shadow-2xl',
                  menuOpensUp ? 'bottom-full mb-1' : 'top-full mt-1'
                )}
              >
                <button
                  type="button"
                  role="menuitem"
                  onClick={(e) => {
                    setIsMenuOpen(false);
                    handleAddToQueueClick(e);
                  }}
                  className="flex w-full items-center gap-2.5 px-3 py-2.5 text-sm text-neutral-200 hover:bg-white/5"
                >
                  <ListEnd className="h-4 w-4" />
                  Add to queue
                </button>
                <button
                  type="button"
                  role="menuitem"
                  onClick={(e) => {
                    setIsMenuOpen(false);
                    handleAddToPlaylistClick(e);
                  }}
                  className="flex w-full items-center gap-2.5 px-3 py-2.5 text-sm text-neutral-200 hover:bg-white/5"
                >
                  <ListPlus className="h-4 w-4" />
                  Add to playlist
                </button>
                <button
                  type="button"
                  role="menuitem"
                  onClick={(e) => {
                    setIsMenuOpen(false);
                    handleDownloadClick(e);
                  }}
                  className="flex w-full items-center gap-2.5 px-3 py-2.5 text-sm text-neutral-200 hover:bg-white/5"
                >
                  <DownloadIcon trackId={track.id} className="h-4 w-4" />
                  Download
                </button>
                {onRemove && (
                  <button
                    type="button"
                    role="menuitem"
                    onClick={(e) => {
                      setIsMenuOpen(false);
                      handleRemoveClick(e);
                    }}
                    className="flex w-full items-center gap-2.5 px-3 py-2.5 text-sm text-danger-400 hover:bg-danger-950/30"
                  >
                    <Trash2 className="h-4 w-4" />
                    Remove from playlist
                  </button>
                )}
              </div>
            )}
          </div>

          {/* Like toggle */}
          <button
            type="button"
            onClick={handleLikeToggle}
            disabled={likeMutation.isPending}
            aria-label={isLiked ? 'Unlike' : 'Like'}
            className={cn(
              "relative flex h-8 w-8 items-center justify-center rounded-full text-neutral-400 hover:text-white transition-colors disabled:opacity-50 before:absolute before:-inset-1.5 before:content-['']",
              isLiked
                ? 'text-brand-500 hover:text-brand-400 opacity-100'
                : 'opacity-100 wide-row:opacity-0 wide-row:group-hover:opacity-100 wide-row:group-focus-within:opacity-100 wide-row:[@media(hover:none)]:opacity-100'
            )}
          >
            <Heart className={cn('h-4 w-4', isLiked && 'fill-current')} />
          </button>

          {/* Duration */}
          <span className="hidden wide-row:inline text-xs text-neutral-400 font-variant-numeric tabular-nums w-10 text-right">
            {formatDuration(durationSecs)}
          </span>
        </div>
      </div>

      {/* Embedded AddToPlaylistModal if triggered locally */}
      {isAddModalOpen && <AddToPlaylistModal isOpen onClose={() => setIsAddModalOpen(false)} track={track} />}
    </>
  );
}
