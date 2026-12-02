#!/usr/bin/env node
// The scripted second person for Maestro flows. It signs in as a seeded user and calls the same RPCs the
// app does, so a flow can play "the partner" without a second phone.
//
//   node maestro/partner/partner.mjs <handle> <command> [args...]
//
// Commands (more arrive with the phases that need them):
//   whoami                       print the signed-in profile
//   invite <handle>              send a pairing request to <handle>
//   respond <accept|decline> [keep-color]   answer my pending invite (keep-color keeps mine on a color clash)
//   review <idea-id> <rating> [text]   write my review of a completed idea
//   reset                        cancel any pending invites I sent or received
//
// Environment: SUPABASE_URL (default http://127.0.0.1:54321), SUPABASE_ANON_KEY (default: read from
// `supabase status -o env`). Password for every seeded user is password123 (never use against prod).
import { execSync } from 'node:child_process'

const [handle, command, ...args] = process.argv.slice(2)
const url = process.env.SUPABASE_URL ?? 'http://127.0.0.1:54321'
if (/supabase\.co/.test(url)) { console.error('Refusing to run against a hosted project.'); process.exit(2) }

function anonKey() {
  if (process.env.SUPABASE_ANON_KEY) return process.env.SUPABASE_ANON_KEY
  const env = execSync('supabase status -o env', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })
  const line = env.split('\n').find((l) => l.startsWith('ANON_KEY='))
  return line.split('=')[1].replace(/"/g, '')
}

const key = anonKey()
let token = null

async function call(path, { method = 'GET', body, auth = true } = {}) {
  const res = await fetch(`${url}${path}`, {
    method,
    headers: { apikey: key, 'Content-Type': 'application/json', ...(auth && token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  })
  const text = await res.text()
  const json = text ? JSON.parse(text) : null
  if (!res.ok) throw new Error(`${method} ${path} -> ${res.status} ${text}`)
  return json
}

const rpc = (name, params = {}) => call(`/rest/v1/rpc/${name}`, { method: 'POST', body: params })
const rest = (path, opts) => call(`/rest/v1/${path}`, opts)

async function signIn(h) {
  const session = await call('/auth/v1/token?grant_type=password', {
    method: 'POST', auth: false, body: { email: `${h}@lovelog.test`, password: 'password123' },
  })
  token = session.access_token
  return session.user.id
}

const commands = {
  async whoami(userId) {
    const [me] = await rest(`profiles?auth_user_id=eq.${userId}&select=id,name,handle,color`)
    return me
  },
  async invite(_, [other]) {
    const [hit] = await rpc('search_profiles', { p_query: other })
    if (!hit) throw new Error(`no profile found for ${other}`)
    return rpc('send_pair_request', { p_to: hit.id })
  },
  async respond(userId, [answer, keep]) {
    const me = await commands.whoami(userId)
    const [pending] = await rest(`couples?status=eq.pending&invited_id=eq.${me.id}&select=id`)
    if (!pending) throw new Error('no pending invite for me')
    return rpc('respond_pair_request', { p_couple: pending.id, p_accept: answer === 'accept', p_keep_my_color: keep === 'keep-color' })
  },
  async review(userId, [idea, rating, ...text]) {
    const me = await commands.whoami(userId)
    return rest('reviews', {
      method: 'POST',
      body: { idea_id: idea, author_id: me.id, entered_by_id: me.id, rating: Number(rating), body: text.join(' ') || null },
    })
  },
  async reset(userId) {
    const pending = await rest('couples?status=eq.pending&select=id,inviter_id')
    const me = await commands.whoami(userId)
    for (const c of pending) {
      if (c.inviter_id === me.id) await rpc('cancel_pair_request', { p_couple: c.id })
      else await rpc('respond_pair_request', { p_couple: c.id, p_accept: false })
    }
    return { cancelled: pending.length }
  },
}

if (!handle || !commands[command]) {
  console.error('usage: partner.mjs <handle> <whoami|invite|respond|review|reset> [args...]')
  process.exit(1)
}
try {
  const userId = await signIn(handle)
  const out = await commands[command](userId, args)
  console.log(JSON.stringify(out ?? { ok: true }))
} catch (e) {
  console.error(e.message)
  process.exit(1)
}
