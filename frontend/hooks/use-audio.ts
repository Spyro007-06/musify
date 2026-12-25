'use client';

import { useEffect, useRef } from 'react';
import { usePlayerStore } from '@/stores/player-store';
import { getAudioEngine } from '@/lib/audio/audio-engine';
import imageLoader, { isUsableImage } from '@/lib/image-loader';

/**
 * useAudio wires the singleton AudioEngine to the Zustand player store.
 * It is mounted once, by AudioEngineManager in AppProviders.
 */
export function useAudio() {
  const isInitialized = useRef(false);

  // Only the track re-renders this hook; time/duration are followed via
  // subscribe below so the 4×/sec timeupdate doesn't re-render the provider.
  const currentTrack = usePlayerStore((s) => s.currentTrack);

  // Keep the OS/lock-screen/hardware media widget (the screenshot's
  // "device player") in sync — without this it falls back to a generic
  // "MUSIFY - Music Streaming" title and a static, non-moving progress bar.
  useEffect(() => {
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator)) return;

    if (!currentTrack) {
      navigator.mediaSession.metadata = null;
      return;
    }

    navigator.mediaSession.metadata = new MediaMetadata({
      title: currentTrack.title,
      artist: currentTrack.artists?.map((a) => a.name).join(', ') || 'Unknown Artist',
      album: currentTrack.album?.title || '',
      // Only the 500px cover: the phone tries one and shows a blank if it fails, and JioSaavn lacks the 150px of some.
      artwork: isUsableImage(currentTrack.artwork)
        ? [{ src: imageLoader({ src: currentTrack.artwork, width: 500 }), sizes: '500x500' }]
        : [{ src: '/icons/icon-512.png', sizes: '512x512', type: 'image/png' }],
    });
  }, [currentTrack]);

  useEffect(() => {
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator)) return;
    return usePlayerStore.subscribe(({ duration, currentTime, isPlaying }, prev) => {
      // isPlaying too: on iOS a pause swaps in a silent clip, whose length and time must not show.
      if (duration === prev.duration && currentTime === prev.currentTime && isPlaying === prev.isPlaying) return;
      // Re-assert from the element actually playing: a play/pause event missed in the
      // background (or a gapless switch to the other element) left iOS showing "paused".
      navigator.mediaSession.playbackState = getAudioEngine().isPaused() ? 'paused' : 'playing';
      if (!duration || !isFinite(duration)) return;
      try {
        navigator.mediaSession.setPositionState({
          duration,
          playbackRate: 1,
          position: Math.min(currentTime, duration),
        });
      } catch {
        // Some browsers throw if position/duration are momentarily out of sync mid-track-change.
      }
    });
  }, []);

  useEffect(() => {
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator)) return;

    // Explicit play/pause, never toggle: with the screen off the store and
    // the OS can disagree, and a toggle then turns a "play" gesture into a pause.
    const { resume, pause, nextTrack: goNext, previousTrack, seek } = usePlayerStore.getState();
    navigator.mediaSession.setActionHandler('play', () => resume());
    navigator.mediaSession.setActionHandler('pause', () => {
      // On iOS a paused song still sounds (silently) to the phone, so a press on
      // the headphones arrives as "pause". A phone call sends it too: not that one.
      const { audioSession } = navigator as Navigator & { audioSession?: { state?: string } };
      if (getAudioEngine().isHolding() && audioSession?.state !== 'interrupted') resume();
      else pause();
    });
    // Some Bluetooth devices send "stop"; without a handler it ends the session.
    try {
      navigator.mediaSession.setActionHandler('stop', () => pause());
    } catch {
      // "stop" unsupported in this browser.
    }
    navigator.mediaSession.setActionHandler('previoustrack', () => previousTrack());
    navigator.mediaSession.setActionHandler('nexttrack', () => goNext());
    navigator.mediaSession.setActionHandler('seekto', (details) => {
      if (details.seekTime != null) seek(details.seekTime);
    });

    return () => {
      navigator.mediaSession.setActionHandler('play', null);
      navigator.mediaSession.setActionHandler('pause', null);
      navigator.mediaSession.setActionHandler('previoustrack', null);
      navigator.mediaSession.setActionHandler('nexttrack', null);
      navigator.mediaSession.setActionHandler('seekto', null);
      try {
        navigator.mediaSession.setActionHandler('stop', null);
      } catch {
        // "stop" unsupported in this browser.
      }
    };
  }, []);

  useEffect(() => {
    if (isInitialized.current) return;
    isInitialized.current = true;
    const { setCurrentTime, setDuration, setIsPlaying, setError, nextTrack } = usePlayerStore.getState();

    const engine = getAudioEngine({
      onTimeUpdate: (time) => {
        setCurrentTime(time);
      },
      onDurationChange: (dur) => {
        if (dur > 0 && isFinite(dur)) {
          setDuration(dur);
        }
      },
      onEnded: () => {
        nextTrack('ended');
      },
      // playbackState is set here, straight from the audio element, not from a
      // React effect: effects can lag with the screen off, leaving the OS
      // showing a stale state and sending the wrong action.
      onPlay: () => {
        setIsPlaying(true);
        if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing';
      },
      onPause: () => {
        setIsPlaying(false);
        if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused';
      },
      onError: (err) => {
        setError(err.message || 'Audio playback error occurred.');
      },
    });

    // Cleanup on unmount
    return () => {
      // Keep persistent audio engine across soft navigation, but release listeners if destroyed
    };
  }, []);
}
