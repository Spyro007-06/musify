'use client';

import * as React from 'react';
import { X, CheckCircle2, Users, Music } from 'lucide-react';
import { Artist } from '@/types/artist';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { Dialog } from '@/components/ui/dialog';

interface ArtistAboutModalProps {
  isOpen: boolean;
  onClose: () => void;
  artist: Artist;
}

export function ArtistAboutModal({
  isOpen,
  onClose,
  artist,
}: ArtistAboutModalProps) {
  const imageUrl = artist.image;
  const followers = artist.followers ?? 0;
  const formattedFollowers = new Intl.NumberFormat('en-US').format(followers);

  return (
    <Dialog
      isOpen={isOpen}
      onClose={onClose}
      labelledBy="about-modal-title"
      maxWidth="max-w-lg"
      className="flex flex-col overflow-hidden p-0"
    >
      {/* Banner image or gradient */}
      <div className="relative h-48 short:h-28 w-full shrink-0 bg-gradient-to-b from-neutral-800 to-neutral-900 overflow-hidden">
        {imageUrl && (
          <ImageWithFallback
            src={imageUrl}
            alt={artist.name}
            fill
            className="object-cover opacity-30 blur-sm scale-110"
          />
        )}
        <div className="absolute inset-0 bg-gradient-to-t from-neutral-900 via-neutral-900/40 to-transparent" />

        {/* Close button */}
        <button
          type="button"
          onClick={onClose}
          aria-label="Close modal"
          className="absolute top-3 right-3 z-10 flex h-10 w-10 items-center justify-center rounded-full bg-black/60 text-neutral-400 hover:text-white hover:bg-black/80 transition-colors"
        >
          <X className="h-4 w-4" />
        </button>

        {/* Artist identity */}
        <div className="absolute bottom-4 left-6 right-6 flex items-center gap-4">
          <div className="relative h-16 w-16 overflow-hidden rounded-full ring-2 ring-brand-500/30 shadow-lg shrink-0">
            <ImageWithFallback
              src={imageUrl}
              alt={artist.name}
              fill
              className="object-cover"
            />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <h2 id="about-modal-title" className="text-xl font-bold text-white truncate">
                {artist.name}
              </h2>
              {artist.isVerified && (
                <CheckCircle2 className="h-4 w-4 text-brand-400 shrink-0" />
              )}
            </div>
            <p className="text-xs text-neutral-400">
              {artist.isVerified ? 'Verified Musify Artist' : 'Artist Profile'}
            </p>
          </div>
        </div>
      </div>

      {/* Content */}
      <div className="min-h-0 space-y-6 overflow-y-auto overscroll-contain p-6">
        {/* Stats Bar */}
        <div className="grid grid-cols-2 gap-3">
          <div className="rounded-xl bg-neutral-800/60 p-3 border border-white/5 flex flex-col gap-2 sm:flex-row sm:items-center sm:gap-3">
            <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-brand-500/10 text-brand-400">
              <Users className="h-5 w-5" />
            </div>
            <div className="min-w-0">
              <p className="text-sm font-semibold text-white">{formattedFollowers}</p>
              <p className="text-xs text-neutral-400">Followers</p>
            </div>
          </div>

          <div className="rounded-xl bg-neutral-800/60 p-3 border border-white/5 flex flex-col gap-2 sm:flex-row sm:items-center sm:gap-3">
            <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-blue-500/10 text-blue-400">
              <Music className="h-5 w-5" />
            </div>
            <div className="min-w-0">
              <p className="text-sm font-semibold text-white truncate">
                {artist.genres && artist.genres.length > 0 ? artist.genres[0] : 'Music'}
              </p>
              <p className="text-xs text-neutral-400">Primary Genre</p>
            </div>
          </div>
        </div>

        {/* Biography */}
        <div>
          <h3 className="text-xs font-semibold uppercase tracking-wider text-neutral-400 mb-2">
            Biography
          </h3>
          <div className="text-sm text-neutral-300 leading-relaxed whitespace-pre-line space-y-2">
            {artist.bio || `Official artist profile of ${artist.name} on Musify. Listen to top tracks, latest releases, and albums.`}
          </div>
        </div>

        {/* Genres */}
        {artist.genres && artist.genres.length > 0 && (
          <div>
            <h3 className="text-xs font-semibold uppercase tracking-wider text-neutral-400 mb-2">
              Genres & Styles
            </h3>
            <div className="flex flex-wrap gap-2">
              {artist.genres.map((genre) => (
                <span
                  key={genre}
                  className="inline-flex items-center rounded-full bg-white/5 px-3 py-1 text-xs font-medium text-neutral-300 border border-white/10"
                >
                  {genre}
                </span>
              ))}
            </div>
          </div>
        )}
      </div>
    </Dialog>
  );
}
