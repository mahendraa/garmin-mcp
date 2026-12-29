'use client';

import { useEffect, useState } from 'react';
import { createClient } from '@/lib/supabase/client';

type AuthorizationDetails = {
  client: { name: string; description?: string | null };
  scope: string;
  redirect_uri: string;
};

export default function ConsentPage() {
  const [authorizationId, setAuthorizationId] = useState('');
  const [details, setDetails] = useState<AuthorizationDetails | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const id = new URLSearchParams(window.location.search).get('authorization_id');
    if (!id) {
      setError('Authorization request is missing. Start connecting from ChatGPT or Claude again.');
      return;
    }
    setAuthorizationId(id);
    let active = true;
    const supabase = createClient();
    void supabase.auth.getSession().then(async ({ data: { session } }) => {
      if (!active) return;
      if (!session) {
        const next = `/oauth/consent?authorization_id=${encodeURIComponent(id)}`;
        window.location.replace(`/login?next=${encodeURIComponent(next)}`);
        return;
      }
      const { data, error: detailsError } = await supabase.auth.oauth.getAuthorizationDetails(id);
      if (!active) return;
      if (detailsError) setError(detailsError.message);
      else if ('redirect_url' in data) window.location.replace(data.redirect_url);
      else setDetails(data);
    });
    return () => { active = false; };
  }, []);

  async function decide(allow: boolean) {
    if (!authorizationId || busy) return;
    setBusy(true);
    setError('');
    const supabase = createClient();
    const result = allow
      ? await supabase.auth.oauth.approveAuthorization(authorizationId, { skipBrowserRedirect: true })
      : await supabase.auth.oauth.denyAuthorization(authorizationId, { skipBrowserRedirect: true });
    if (result.error) {
      setError(result.error.message);
      setBusy(false);
      return;
    }
    if (result.data?.redirect_url) window.location.assign(result.data.redirect_url);
    else {
      setError('Could not finish the authorization. Please try connecting again.');
      setBusy(false);
    }
  }

  return (
    <main className="auth-wrap">
      <section className="auth" aria-labelledby="consent-title">
        <h1 id="consent-title">Connect your run data</h1>
        {!details && !error && <p className="muted">Loading authorization request…</p>}
        {details && (
          <>
            <p><strong>{details.client.name || 'An AI client'}</strong> is requesting access to your Garmin run data.</p>
            {details.client.description && <p className="muted">{details.client.description}</p>}
            <p>The Garmin MCP can read your run summaries, heart rate, splits, detailed sensor and training data, and available GPS coordinates. Only connect a client you trust. Supabase permissions may allow additional access until database restrictions are configured.</p>
            <p><strong>Requested scopes:</strong> {details.scope || 'account access'}</p>
            <p className="muted" style={{ overflowWrap: 'anywhere' }}>Return address: {details.redirect_uri}</p>
            <div style={{ display: 'flex', gap: 10, marginTop: 18 }}>
              <button type="button" disabled={busy} onClick={() => void decide(true)}>{busy ? 'Working…' : 'Approve'}</button>
              <button className="secondary" type="button" disabled={busy} onClick={() => void decide(false)}>Deny</button>
            </div>
          </>
        )}
        {error && <p className="error" role="alert">{error}</p>}
      </section>
    </main>
  );
}
