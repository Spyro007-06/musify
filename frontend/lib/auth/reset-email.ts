const STORAGE_KEY = 'musify_reset_email';

/**
 * The address a password reset is for. Kept in this tab, because a phone may reload the page while
 * you look up the code in your mail app. Not in the page's address, which ends up in histories and logs.
 */
export function savedResetEmail(): string {
  try {
    return sessionStorage.getItem(STORAGE_KEY) ?? '';
  } catch {
    // Storage is blocked, or this is the server.
    return '';
  }
}

export function saveResetEmail(email: string): void {
  try {
    sessionStorage.setItem(STORAGE_KEY, email);
  } catch {
    // Without it, a reload asks for the address again.
  }
}
