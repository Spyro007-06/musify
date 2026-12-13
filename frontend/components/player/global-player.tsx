'use client';

import * as React from 'react';
import { MiniPlayer } from './mini-player';
import { ExpandedPlayer } from './expanded-player';
import { QueuePanel } from './queue-panel';

export function GlobalPlayer() {
  return (
    <>
      <MiniPlayer />
      <ExpandedPlayer />
      <QueuePanel />
    </>
  );
}
