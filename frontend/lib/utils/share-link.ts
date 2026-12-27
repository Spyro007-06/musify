import { toast } from '@/stores/toast-store';

/** Opens the phone's share sheet (WhatsApp, Messages…), or copies the link where there is none. */
export async function shareLink(link: { title: string; text: string; url: string }, copiedMessage: string) {
  try {
    if (navigator.share) {
      await navigator.share(link);
      return;
    }
  } catch (err) {
    if ((err as Error)?.name === 'AbortError') return; // closed the share sheet
  }
  try {
    await navigator.clipboard.writeText(link.url);
    toast.success(copiedMessage);
  } catch {
    toast.info(link.url); // can't copy either, so show it
  }
}
