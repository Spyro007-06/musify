import { toast } from '@/stores/toast-store';

/**
 * Makes a story card (app/wrapped-card) and opens the phone's share sheet
 * with it (Instagram, WhatsApp…); browsers that can't share files save the
 * image instead. Throws if the card can't be made; closing the sheet is an
 * AbortError.
 */
export async function shareCard(payload: Record<string, unknown>, fileName: string, title: string): Promise<void> {
  const res = await fetch('/wrapped-card', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) throw new Error(`card ${res.status}`);
  const file = new File([await res.blob()], fileName, { type: 'image/png' });
  if (navigator.canShare?.({ files: [file] })) {
    const share = () => navigator.share({ files: [file], title });
    try {
      await share();
    } catch (err) {
      // Phones open the share sheet only within 5 s of a tap: when making the card took longer, ask for another one.
      if ((err as Error)?.name !== 'NotAllowedError') throw err;
      toast.success('Your card is ready.', 0, { label: 'Share', onClick: () => void share().catch(() => {}) });
    }
  } else {
    const url = URL.createObjectURL(file);
    Object.assign(document.createElement('a'), { href: url, download: file.name }).click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
}
