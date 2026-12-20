'use client';

import * as React from 'react';
import Link from 'next/link';
import { Sparkles } from 'lucide-react';
import { cn } from '@/lib/utils/cn';

/** "Your <year> Wrapped", shown only in December (decided after mount: the server can't know the visitor's date). */
export function WrappedLink({ className }: { className?: string }) {
  const [year, setYear] = React.useState<number | null>(null);
  React.useEffect(() => {
    const now = new Date();
    if (now.getMonth() === 11) setYear(now.getFullYear());
  }, []);
  if (!year) return null;
  return (
    <Link
      href="/library/wrapped"
      className={cn(
        'inline-flex shrink-0 items-center gap-2 rounded-full border border-brand-500/30 bg-brand-500/10 px-5 py-2.5 text-sm font-semibold text-brand-300 transition-colors hover:bg-brand-500/20',
        className
      )}
    >
      <Sparkles className="h-4 w-4" />
      <span>Your {year} Wrapped</span>
    </Link>
  );
}
