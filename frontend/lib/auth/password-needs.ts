/**
 * What a new password still needs. Mirrors Supabase Auth's configured password
 * policy — surfaced here so a weak password is caught while typing instead of
 * round-tripping to the server only to fail with "Password should contain at
 * least one character of each: a-z, A-Z, 0-9, symbols."
 */
export const passwordNeeds = (password: string): string[] =>
  [
    { met: password.length >= 8, label: '8+ characters' },
    { met: /[a-z]/.test(password), label: 'a lowercase letter' },
    { met: /[A-Z]/.test(password), label: 'an uppercase letter' },
    { met: /[0-9]/.test(password), label: 'a number' },
    { met: /[^A-Za-z0-9]/.test(password), label: 'a symbol' },
  ]
    .filter((r) => !r.met)
    .map((r) => r.label);
