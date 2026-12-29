'use client';

import { useState } from 'react';
import { safeRedirect } from '@/lib/safe-redirect';
import { createClient } from '@/lib/supabase/client';

export default function LoginPage() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError('');
    setBusy(true);
    const { error: signInError } = await createClient().auth.signInWithPassword({ email, password });
    setBusy(false);
    if (signInError) {
      setError(signInError.message);
      return;
    }
    const next = new URLSearchParams(window.location.search).get('next');
    window.location.replace(safeRedirect(next, window.location.origin));
  }

  return (
    <main className="auth-wrap">
      <form className="auth" onSubmit={submit}>
        <h1>Sign in to Running Tracker</h1>
        <p className="muted">Sign in to approve the AI connection to your own run data.</p>
        <label htmlFor="email">Email</label>
        <input id="email" type="email" autoComplete="email" required value={email} onChange={(event) => setEmail(event.target.value)} />
        <label htmlFor="password">Password</label>
        <input id="password" type="password" autoComplete="current-password" required value={password} onChange={(event) => setPassword(event.target.value)} />
        {error && <p className="error" role="alert">{error}</p>}
        <button type="submit" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
      </form>
    </main>
  );
}
