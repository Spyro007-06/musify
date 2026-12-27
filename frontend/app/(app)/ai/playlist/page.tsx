'use client';

import * as React from 'react';
import { useGoBack } from '@/hooks/use-go-back';
import { ArrowLeft, Wand2 } from 'lucide-react';
import { AiPlaylistGenerator } from '@/components/ai/ai-playlist-generator';

export default function AiPlaylistPage() {
  const goBack = useGoBack('/ai');
  return (
    <div className="space-y-8 pb-16">
      {/* Navigation Breadcrumb */}
      <div>
        <button
          type="button"
          onClick={goBack}
          className="relative before:absolute before:-inset-3.5 before:content-[''] inline-flex items-center gap-2 text-xs font-semibold text-neutral-400 hover:text-white transition-colors"
        >
          <ArrowLeft className="h-4 w-4" />
          Back
        </button>
      </div>

      {/* Page Title */}
      <div className="space-y-2">
        <div className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wider text-accent-400">
          <Wand2 className="h-4 w-4" />
          AI Creator
        </div>
        <h1 className="text-3xl sm:text-4xl font-black tracking-tight text-white">
          AI Playlist Generator
        </h1>
        <p className="text-sm text-neutral-400 max-w-xl">
          Craft custom playlists on the fly from natural descriptions, themes, or musical memories.
        </p>
      </div>

      {/* Generator Component */}
      <AiPlaylistGenerator />
    </div>
  );
}
