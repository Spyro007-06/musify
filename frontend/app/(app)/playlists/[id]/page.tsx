'use client';

import * as React from 'react';
import Link from 'next/link';
import { useGoBack } from '@/hooks/use-go-back';
import {
  Play,
  Pause,
  ListMusic,
  Trash2,
  Lock,
  Globe2,
  Sparkles,
  ArrowLeft,
  Music2,
  Pencil,
  Share2,
  ArrowUpDown,
  Check,
  Menu,
  ListPlus,
  Download,
  CircleCheck,
  Loader2,
} from 'lucide-react';
import { saveAllOffline, useOfflineStore } from '@/stores/offline-store';
import { usePlaylist, useRemoveTrackFromPlaylist, useReorderPlaylistTracks } from '@/hooks/use-playlists';
import { useDragReorder } from '@/hooks/use-drag-reorder';
import { useAuthStore } from '@/stores/auth-store';
import { usePlayerStore } from '@/stores/player-store';
import { TrackRow } from '@/components/music/track-row';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { Skeleton } from '@/components/ui/skeleton';
import { DeletePlaylistModal } from '@/components/playlist/delete-playlist-modal';
import { EditPlaylistModal } from '@/components/playlist/edit-playlist-modal';
import { CreatePlaylistModal } from '@/components/playlist/create-playlist-modal';
import { ErrorState } from '@/components/ui/error-state';
import { Alert } from '@/components/ui/alert';
import { Track } from '@/types/track';
import { pluralize } from '@/lib/utils/pluralize';
import { toast } from '@/stores/toast-store';
import { cn } from '@/lib/utils/cn';

// Round icon buttons in one tidy row on phones (labels stay for screen readers), labeled pills from sm up.
const actionButtonBase =
  'inline-flex h-10 w-10 shrink-0 items-center justify-center gap-2 rounded-full border text-xs font-semibold transition-colors sm:h-auto sm:w-auto sm:px-4 sm:py-2';
const secondaryButtonClass = cn(actionButtonBase, 'border-white/10 bg-white/5 text-white hover:bg-white/10');
const actionIconClass = 'h-4 w-4 sm:h-3.5 sm:w-3.5';
const actionLabelClass = 'sr-only sm:not-sr-only';

interface PlaylistPageProps {
  params: Promise<{ id: string }>;
}

export default function PlaylistDetailPage({ params }: PlaylistPageProps) {
  const { id: playlistId } = React.use(params);

  const user = useAuthStore((s) => s.user);
  const isAuthenticated = useAuthStore((s) => s.isAuthenticated);
  const goBack = useGoBack(isAuthenticated ? '/library/playlists' : '/');
  const playFrom = usePlayerStore((s) => s.playFrom);
  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const currentTrack = usePlayerStore((s) => s.currentTrack);
  const isPlaying = usePlayerStore((s) => s.isPlaying);

  const { data: playlist, isLoading, isError, error, refetch } = usePlaylist(playlistId);
  const removeTrackMutation = useRemoveTrackFromPlaylist();
  const reorderMutation = useReorderPlaylistTracks(playlistId);

  const [isDeleteModalOpen, setIsDeleteModalOpen] = React.useState(false);
  const [isEditModalOpen, setIsEditModalOpen] = React.useState(false);
  const [isAddSongsOpen, setIsAddSongsOpen] = React.useState(false);
  const [isReordering, setIsReordering] = React.useState(false);
  const [actionError, setActionError] = React.useState<string | null>(null);

  // Check ownership
  // A playlist is editable if the logged-in user's username matches playlist.owner and it is not a movie soundtrack
  const isOwner = React.useMemo(() => {
    if (!user || !playlist) return false;
    if (playlist.id.startsWith('movie-') || playlist.owner === 'Movie Soundtrack') {
      return false;
    }
    return playlist.owner === user.username;
  }, [user, playlist]);

  const tracks = React.useMemo(() => playlist?.tracks || [], [playlist?.tracks]);
  const hasTracks = tracks.length > 0;

  const savedIds = useOfflineStore((s) => s.ids);
  const batch = useOfflineStore((s) => s.batch);
  const busy = Boolean(batch && !batch.finished); // some playlist is downloading
  const isDownloadingAll = busy && batch?.id === playlistId;
  const savedCount = tracks.filter((t) => savedIds.has(t.id)).length;
  const allSaved = hasTracks && savedCount === tracks.length;

  const handleDownloadAll = async () => {
    if (!playlist) return;
    const failed = await saveAllOffline(playlist.id, playlist.title, tracks);
    if (useOfflineStore.getState().batch?.full) toast.error('Not enough space on this device. Free some up and tap Download all again.');
    else if (failed === 0) toast.success(`"${playlist.title}" is saved in Musify (Library → Downloads).`);
    else toast.error(`${pluralize(failed, 'song')} couldn't be saved. Tap Download all to retry.`);
  };

  // Each drop is saved right away (shown immediately, rolled back on failure).
  const reorder = useDragReorder<'tracks'>(
    () => tracks.length,
    (_list, from, to) => {
      const next = [...tracks];
      const [moved] = next.splice(from, 1);
      next.splice(to, 0, moved);
      reorderMutation.mutate(next, {
        onError: (err) => toast.error(err instanceof Error ? err.message : "Couldn't save the new order."),
      });
    }
  );

  // Check if current playing track belongs to this playlist
  const isCollectionPlaying =
    isPlaying && currentTrack && tracks.some((t) => t.id === currentTrack.id);

  // Calculate total duration
  const totalDurationSeconds = React.useMemo(() => {
    return tracks.reduce(
      (acc, t) =>
        acc + (t.duration ?? t.durationSeconds ?? (t.durationMs ? t.durationMs / 1000 : 0)),
      0
    );
  }, [tracks]);

  const formattedTotalTime = React.useMemo(() => {
    const hours = Math.floor(totalDurationSeconds / 3600);
    const minutes = Math.floor((totalDurationSeconds % 3600) / 60);
    if (hours > 0) {
      return `${hours} hr ${minutes} min`;
    }
    return `${minutes} min`;
  }, [totalDurationSeconds]);

  const handlePlayAll = () => {
    if (!hasTracks) return;
    if (isCollectionPlaying) {
      togglePlay();
    } else {
      playFrom(playlist?.title || 'Playlist', tracks[0], tracks);
    }
  };

  const handlePlayTrack = (track: Track) => {
    playFrom(playlist?.title || 'Playlist', track, tracks);
  };

  const handleShare = async () => {
    if (!playlist) return;
    if (!playlist.isPublic) {
      toast.info('This playlist is private. Make it public in Edit details to share it.');
      return;
    }
    const url = `${window.location.origin}/playlists/${encodeURIComponent(playlist.id)}`;
    if (navigator.share) {
      try {
        await navigator.share({ title: playlist.title, text: `Listen to "${playlist.title}" on MUSIFY`, url });
        return;
      } catch (err) {
        if ((err as Error).name === 'AbortError') return; // closed the share sheet
      }
    }
    try {
      await navigator.clipboard.writeText(url);
      toast.success('Link copied. Anyone with it can listen.');
    } catch {
      toast.error("Couldn't copy the link.");
    }
  };

  const handleRemoveTrack = async (track: Track) => {
    if (!playlist) return;
    setActionError(null);
    try {
      await removeTrackMutation.mutateAsync({
        playlistId: playlist.id,
        trackId: track.id,
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Failed to remove track from playlist.';
      setActionError(message);
    }
  };

  // 1. Loading State
  if (isLoading) {
    return (
      <div className="space-y-8 pb-16">
        <div className="flex items-center gap-2">
          <Skeleton className="h-8 w-24 bg-neutral-800 rounded-full" />
        </div>
        <div className="flex flex-col sm:flex-row items-center sm:items-end gap-6 sm:gap-8 rounded-3xl bg-neutral-900/40 p-6 sm:p-8 border border-white/5">
          <Skeleton className="aspect-square w-40 sm:w-52 rounded-2xl bg-neutral-800 shrink-0" />
          <div className="space-y-4 flex-1 w-full">
            <Skeleton className="h-5 w-24 rounded-full bg-neutral-800" />
            <Skeleton className="h-10 w-3/4 max-w-md bg-neutral-800 rounded-lg" />
            <Skeleton className="h-4 w-1/2 max-w-sm bg-neutral-800 rounded" />
            <Skeleton className="h-4 w-32 bg-neutral-800 rounded" />
          </div>
        </div>
        <div className="space-y-2">
          {Array.from({ length: 6 }).map((_, i) => (
            <div
              key={`playlist-skel-${i}`}
              className="flex items-center justify-between rounded-xl px-3 py-2.5 bg-neutral-900/30 border border-white/5"
            >
              <div className="flex items-center gap-3">
                <Skeleton className="h-5 w-5 bg-neutral-800 rounded" />
                <Skeleton className="h-10 w-10 bg-neutral-800 rounded-md" />
                <div className="space-y-1.5">
                  <Skeleton className="h-4 w-44 bg-neutral-800 rounded" />
                  <Skeleton className="h-3 w-28 bg-neutral-800 rounded" />
                </div>
              </div>
              <Skeleton className="h-4 w-12 bg-neutral-800 rounded" />
            </div>
          ))}
        </div>
      </div>
    );
  }

  // 2. Error States (403 Forbidden / 404 Not Found / General Error)
  if (isError || !playlist) {
    const errorWithStatus = error as (Error & { status?: number; statusCode?: number }) | null;
    const errorStatus = errorWithStatus?.status || errorWithStatus?.statusCode;
    const isForbidden = errorStatus === 403 || error?.message?.toLowerCase().includes('denied');
    const isNotFound = errorStatus === 404 || error?.message?.toLowerCase().includes('not found');

    return (
      <div className="space-y-6 pb-16">
        <button
          type="button"
          onClick={goBack}
          className="inline-flex items-center gap-2 text-xs font-semibold text-neutral-400 hover:text-white transition-colors"
        >
          <ArrowLeft className="h-4 w-4" />
          <span>Back</span>
        </button>

        <div className="max-w-lg mx-auto">
          {isForbidden ? (
            <ErrorState
              variant="warning"
              size="full"
              title="Private Playlist"
              message="This playlist is private and can only be viewed by its owner."
            />
          ) : isNotFound ? (
            <ErrorState
              variant="neutral"
              size="full"
              title="Playlist Not Found"
              message="The playlist you are looking for does not exist or has been removed."
            />
          ) : (
            <ErrorState
              variant="danger"
              size="full"
              title="Failed to Load Playlist"
              message={error?.message || 'An unexpected error occurred while loading this playlist.'}
              onRetry={() => refetch()}
            />
          )}

          <div className="text-center">
            <Link
              href="/library/playlists"
              className="mt-6 inline-block rounded-full border border-neutral-700 bg-neutral-800 px-5 py-2 text-xs font-semibold text-white hover:bg-neutral-700 transition-colors"
            >
              Explore Your Playlists
            </Link>
          </div>
        </div>
      </div>
    );
  }

  const coverSrc = playlist.cover;
  const isSoundtrack = playlist.id.startsWith('movie-') || playlist.owner === 'Movie Soundtrack';
  // Auto-built album collections aren't all film soundtracks; don't label them as one.
  const ownerName = isSoundtrack ? 'From your listening' : playlist.owner || 'MUSIFY';

  return (
    <div className="space-y-8 pb-16">
      {/* Back button */}
      <div className="flex items-center justify-between">
        <button
          type="button"
          onClick={goBack}
          className="inline-flex items-center gap-2 text-xs font-semibold text-neutral-400 hover:text-white transition-colors"
        >
          <ArrowLeft className="h-4 w-4" />
          <span>Back</span>
        </button>
      </div>

      {/* Action error banner if remove fails */}
      {actionError && (
        <Alert variant="danger" onDismiss={() => setActionError(null)}>
          {actionError}
        </Alert>
      )}

      {/* 1. Header / Hero */}
      <div className="relative overflow-hidden rounded-3xl border border-white/10 bg-gradient-to-br from-neutral-850 via-neutral-900/90 to-black p-6 sm:p-8 backdrop-blur-xl shadow-2xl">
        <div className="pointer-events-none absolute -left-12 -top-12 h-64 w-64 rounded-full bg-brand-500/10 blur-3xl" />

        <div className="relative z-10 flex flex-col sm:flex-row items-center sm:items-end gap-6 sm:gap-8 text-center sm:text-left">
          {/* Cover image */}
          <div className="relative aspect-square w-40 sm:w-52 shrink-0 overflow-hidden rounded-2xl bg-neutral-900 shadow-2xl border border-white/10">
            <ImageWithFallback
              src={coverSrc}
              alt={playlist.title}
              fallbackIcon={<ListMusic className="h-1/3 w-1/3 text-neutral-600" />}
              fill
              sizes="(max-width: 640px) 160px, 208px"
              className="object-cover"
            />
          </div>

          {/* Metadata details */}
          <div className="space-y-3 flex-1 min-w-0">
            <div className="flex flex-wrap items-center justify-center sm:justify-start gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-full bg-white/10 px-3 py-1 text-[11px] font-semibold text-white">
                <Sparkles className="h-3 w-3 text-brand-400" />
                <span>{isSoundtrack ? 'Album' : 'Playlist'}</span>
              </span>

              {!isSoundtrack && (
                <span className="inline-flex items-center gap-1 rounded-full bg-white/5 px-2.5 py-0.5 text-[11px] text-neutral-400 border border-white/5">
                  {playlist.isPublic ? (
                    <>
                      <Globe2 className="h-3 w-3 text-brand-400" />
                      <span>Public</span>
                    </>
                  ) : (
                    <>
                      <Lock className="h-3 w-3 text-amber-400" />
                      <span>Private</span>
                    </>
                  )}
                </span>
              )}
            </div>

            <h1 className="text-3xl sm:text-5xl font-extrabold tracking-tight text-white break-words">
              {playlist.title}
            </h1>

            {playlist.description && (
              <p className="text-xs sm:text-sm text-neutral-400 max-w-2xl leading-relaxed">
                {playlist.description}
              </p>
            )}

            <div className="flex flex-wrap items-center justify-center sm:justify-start gap-2 text-xs text-neutral-300">
              <span className="font-semibold text-white">{ownerName}</span>
              <span>&bull;</span>
              <span>{pluralize(tracks.length, 'song')}</span>
              {hasTracks && (
                <>
                  <span>&bull;</span>
                  <span className="text-neutral-400">{formattedTotalTime}</span>
                </>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* 2. Action Controls Bar */}
      <div className="flex items-center justify-between gap-2 px-1">
        <div className="flex items-center gap-3 sm:gap-4">
          {hasTracks && !isReordering && (
            <button
              type="button"
              onClick={handlePlayAll}
              aria-label={isCollectionPlaying ? 'Pause playlist' : 'Play all playlist tracks'}
              className="flex h-12 w-12 shrink-0 sm:h-14 sm:w-14 items-center justify-center rounded-full bg-brand-500 text-black shadow-xl shadow-brand-950/60 hover:scale-105 active:scale-95 hover:bg-brand-400 transition-all duration-300"
            >
              {isCollectionPlaying ? (
                <Pause className="h-6 w-6 fill-current" />
              ) : (
                <Play className="h-6 w-6 fill-current ml-0.5" />
              )}
            </button>
          )}
          {hasTracks && !isReordering && (
            <button
              type="button"
              onClick={handleDownloadAll}
              disabled={busy || allSaved}
              aria-label="Download all songs in this playlist"
              className={cn(secondaryButtonClass, 'disabled:cursor-default disabled:opacity-80')}
            >
              {isDownloadingAll ? (
                <Loader2 className={cn(actionIconClass, 'animate-spin')} />
              ) : allSaved ? (
                <CircleCheck className={cn(actionIconClass, 'text-brand-400')} />
              ) : (
                <Download className={actionIconClass} />
              )}
              <span className={actionLabelClass}>
                {isDownloadingAll ? 'Downloading…' : allSaved ? 'Downloaded' : 'Download all'}
              </span>
            </button>
          )}
          {!isReordering && (
            <button type="button" onClick={handleShare} aria-label="Share playlist" className={secondaryButtonClass}>
              <Share2 className={actionIconClass} />
              <span className={actionLabelClass}>Share</span>
            </button>
          )}
        </div>

        {/* Owner controls */}
        {isOwner &&
          (isReordering ? (
            <button
              type="button"
              onClick={() => setIsReordering(false)}
              className="inline-flex items-center gap-2 rounded-full bg-brand-500 px-4 py-2 text-xs font-semibold text-black hover:bg-brand-400 transition-colors"
            >
              <Check className="h-3.5 w-3.5" />
              <span>Done</span>
            </button>
          ) : (
            <div className="flex items-center gap-2">
              <button type="button" onClick={() => setIsAddSongsOpen(true)} className={secondaryButtonClass}>
                <ListPlus className={actionIconClass} />
                <span className={actionLabelClass}>Add songs</span>
              </button>
              <button type="button" onClick={() => setIsEditModalOpen(true)} className={secondaryButtonClass}>
                <Pencil className={actionIconClass} />
                <span className={actionLabelClass}>Edit details</span>
              </button>
              {tracks.length > 1 && (
                <button type="button" onClick={() => setIsReordering(true)} className={secondaryButtonClass}>
                  <ArrowUpDown className={actionIconClass} />
                  <span className={actionLabelClass}>Reorder</span>
                </button>
              )}
              <button
                type="button"
                onClick={() => setIsDeleteModalOpen(true)}
                aria-label="Delete playlist"
                className={cn(
                  actionButtonBase,
                  'border-danger-500/20 bg-danger-950/20 text-danger-300 hover:bg-danger-950/40 hover:border-danger-500/40'
                )}
              >
                <Trash2 className={actionIconClass} />
                <span className={actionLabelClass}>Delete</span>
              </button>
            </div>
          ))}
      </div>

      {/* 3. Empty Playlist State */}
      {!hasTracks && (
        <div className="flex flex-col items-center justify-center rounded-2xl border border-dashed border-neutral-800 bg-neutral-900/20 p-12 text-center">
          <div className="flex h-14 w-14 items-center justify-center rounded-2xl bg-neutral-800 text-neutral-500 mb-3">
            <Music2 className="h-7 w-7 stroke-[1.5]" />
          </div>
          <h3 className="text-base font-bold text-white">This playlist is empty</h3>
          <p className="mt-1 text-xs text-neutral-400 max-w-sm">
            {isOwner
              ? 'Import songs from a Spotify playlist or screenshots, or tap Add to Playlist on any song across MUSIFY.'
              : 'The creator has not added any songs to this playlist yet.'}
          </p>
          <div className="mt-4 flex flex-wrap justify-center gap-2">
            {isOwner && (
              <button
                type="button"
                onClick={() => setIsAddSongsOpen(true)}
                className="inline-flex items-center gap-2 rounded-full bg-brand-500 px-4 py-2 text-xs font-semibold text-black hover:bg-brand-400 transition-colors"
              >
                <ListPlus className="h-3.5 w-3.5" />
                <span>Import songs</span>
              </button>
            )}
            <Link
              href="/discover"
              className="inline-flex items-center gap-2 rounded-full bg-white px-4 py-2 text-xs font-semibold text-black hover:bg-neutral-200 transition-colors"
            >
              <span>Discover Music</span>
            </Link>
          </div>
        </div>
      )}

      {/* 4. Track List (drag handles while reordering) */}
      {hasTracks && isReordering && (
        <div className="space-y-1">
          <p className="px-2 pb-1 text-xs text-neutral-400">Drag the handles, or focus one and use the arrow keys.</p>
          {tracks.map((track, index) => (
            <div
              key={`reorder-${track.id}`}
              data-reorder-row
              style={reorder.rowStyle('tracks', index)}
              className={cn(
                'flex items-center gap-3 rounded-lg px-2 py-2',
                reorder.isDragged('tracks', index) ? 'bg-neutral-800 shadow-2xl' : 'transition-transform duration-150'
              )}
            >
              <span className="w-6 shrink-0 text-center text-xs tabular-nums text-neutral-500">{index + 1}</span>
              <div className="relative h-10 w-10 shrink-0 overflow-hidden rounded bg-neutral-800">
                <ImageWithFallback src={track.artwork} alt="" fill sizes="40px" className="object-cover" />
              </div>
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-medium text-white">{track.title}</p>
                <p className="truncate text-xs text-neutral-400">
                  {track.artists?.map((a) => a.name).join(', ') || 'Unknown Artist'}
                </p>
              </div>
              <button
                type="button"
                aria-label={`Move ${track.title} (drag, or use arrow keys)`}
                {...reorder.handleProps('tracks', index)}
                className="flex h-10 w-10 shrink-0 touch-none cursor-grab items-center justify-center rounded-full text-neutral-400 hover:text-white active:cursor-grabbing focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
              >
                <Menu className="h-5 w-5" />
              </button>
            </div>
          ))}
        </div>
      )}

      {hasTracks && !isReordering && (
        <div className="space-y-1">
          {tracks.map((track, index) => (
            <TrackRow
              key={`playlist-track-${track.id}-${index}`}
              track={track}
              index={index}
              showAlbum={true}
              onPlay={handlePlayTrack}
              onRemove={isOwner ? handleRemoveTrack : undefined}
            />
          ))}
        </div>
      )}

      {isOwner && (
        <CreatePlaylistModal
          isOpen={isAddSongsOpen}
          onClose={() => setIsAddSongsOpen(false)}
          target={{ id: playlist.id, title: playlist.title }}
        />
      )}

      {isOwner && (
        <EditPlaylistModal isOpen={isEditModalOpen} onClose={() => setIsEditModalOpen(false)} playlist={playlist} />
      )}

      {/* Delete Confirmation Modal */}
      {isOwner && (
        <DeletePlaylistModal
          isOpen={isDeleteModalOpen}
          onClose={() => setIsDeleteModalOpen(false)}
          playlistId={playlist.id}
          playlistTitle={playlist.title}
        />
      )}
    </div>
  );
}
