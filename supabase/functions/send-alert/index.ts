// send-alert: a commander's push alert to every phone subscribed to the
// "alerts" topic. JWT verification stays on (the gateway rejects requests
// without a valid Supabase token). request_push, called here with the
// caller's own token, decides who may send and how often and writes the audit
// row; only when it succeeds is the message sent through FCM HTTP v1.
//
// Uses only the injected SUPABASE_URL / SUPABASE_ANON_KEY and the secret
// FCM_SERVICE_ACCOUNT_B64. The service-role key is never used.
import { createClient } from 'jsr:@supabase/supabase-js@2'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

function reply(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } })
}

function statusFor(message: string): number {
  if (/not authenticated|permission denied/i.test(message)) return 401
  if (/not an admin|only a commander/i.test(message)) return 403
  if (/^wait \d+ seconds/i.test(message)) return 429
  return 400
}

const b64url = (data: ArrayBuffer | string): string => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data)
  let s = ''
  for (const byte of bytes) s += String.fromCharCode(byte)
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

interface ServiceAccount {
  project_id: string
  client_email: string
  private_key: string
  token_uri?: string
}

/** An OAuth access token for the FCM API, from the service account's signed JWT. Null on any failure. */
async function fcmAccessToken(account: ServiceAccount): Promise<string | null> {
  const tokenUri = account.token_uri ?? 'https://oauth2.googleapis.com/token'
  const now = Math.floor(Date.now() / 1000)
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claims = b64url(
    JSON.stringify({
      iss: account.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: tokenUri,
      iat: now,
      exp: now + 3600,
    }),
  )
  const pem = account.private_key.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, '').replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`))
  const res = await fetch(tokenUri, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  })
  if (!res.ok) return null
  const json = await res.json()
  return typeof json.access_token === 'string' ? json.access_token : null
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return reply(405, { error: 'Use POST' })

  let payload: unknown
  try {
    payload = await req.json()
  } catch {
    return reply(400, { error: 'Body must be JSON' })
  }
  const keys = payload && typeof payload === 'object' && !Array.isArray(payload) ? Object.keys(payload) : []
  const { title, body } = (payload ?? {}) as Record<string, unknown>
  if (keys.length !== 2 || typeof title !== 'string' || typeof body !== 'string') {
    return reply(400, { error: 'Send exactly {"title": string, "body": string}' })
  }

  // As the caller: their token, so auth.uid() inside request_push is theirs.
  const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    auth: { persistSession: false, autoRefreshToken: false },
  })
  const { error } = await supabase.rpc('request_push', { p_title: title, p_body: body })
  if (error) return reply(statusFor(error.message), { error: error.message })

  // Allowed. Everything below is the send; failures say what failed, never why.
  let account: ServiceAccount
  try {
    account = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(Deno.env.get('FCM_SERVICE_ACCOUNT_B64') ?? ''), (c) => c.charCodeAt(0))))
  } catch {
    return reply(500, { error: 'Push service is not configured' })
  }
  let accessToken: string | null = null
  try {
    accessToken = await fcmAccessToken(account)
  } catch {
    accessToken = null
  }
  if (!accessToken) return reply(502, { error: 'Could not get an FCM access token' })

  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        topic: 'alerts',
        notification: { title: title.trim(), body: body.trim() },
        // ttl: a phone that was offline must not show a stale warning hours later.
        android: { priority: 'HIGH', ttl: '3600s', notification: { channel_id: 'alerts' } },
      },
    }),
  })
  await res.body?.cancel()
  return reply(res.ok ? 200 : 502, { fcm_status: res.status })
})
