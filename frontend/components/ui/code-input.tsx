'use client';

import { useState } from 'react';
import { cn } from '@/lib/utils/cn';

/** As set in Supabase, see Backend/RUNBOOK.md. */
export const CODE_LENGTH = 6;

export interface CodeInputProps {
  id: string;
  value: string;
  onChange: (code: string) => void;
}

/**
 * One box per digit. The boxes are only a picture on top of a single field, so that pasting,
 * the phone's code suggestion and screen readers work as in any other field.
 */
export function CodeInput({ id, value, onChange }: CodeInputProps) {
  const [cursor, setCursor] = useState(0);
  const active = Math.min(cursor, value.length, CODE_LENGTH - 1);
  // Called for each kind of change: browsers don't report every one of them as a selection.
  const follow = (field: HTMLInputElement) => setCursor(field.selectionStart ?? 0);

  return (
    <div className="group relative">
      <input
        id={id}
        type="text"
        inputMode="numeric"
        autoComplete="one-time-code"
        autoFocus
        value={value}
        // No maxLength: it would cut off a pasted "123 456" before the space is gone.
        onChange={(e) => {
          follow(e.target);
          onChange(e.target.value.replace(/\D/g, '').slice(0, CODE_LENGTH));
        }}
        onSelect={(e) => follow(e.currentTarget)}
        // The digits in the field don't line up with the boxes, so a tap goes to the next empty one.
        onClick={(e) => {
          e.currentTarget.setSelectionRange(CODE_LENGTH, CODE_LENGTH);
          follow(e.currentTarget);
        }}
        className="absolute inset-0 h-full w-full bg-transparent caret-transparent focus:outline-none"
      />
      {/* As dark as the card, or the field would show between the boxes. */}
      <div aria-hidden className="pointer-events-none relative flex gap-2 bg-surface">
        {Array.from({ length: CODE_LENGTH }, (_, i) => (
          <span
            key={i}
            className={cn(
              'flex h-14 flex-1 items-center justify-center rounded-md border border-neutral-700 bg-neutral-900 text-2xl font-semibold text-white',
              i === active && 'group-focus-within:border-brand-400 group-focus-within:ring-1 group-focus-within:ring-brand-400'
            )}
          >
            {value[i]}
          </span>
        ))}
      </div>
    </div>
  );
}
