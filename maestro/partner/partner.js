// The scripted partner, as a Maestro `runScript` step, so a flow can have the second person act midway.
// (partner.mjs is the same idea for the command line.)
//
//   - runScript:
//       file: ../partner/partner.js
//       env: { WHO: casey, DO: invite, ARG: riley }
//
// DO: color <rose|teal> · invite <handle> · accept [keep-color] · assertSees <idea title> · assertCannotSee <idea title> · assertShareable <photo id>:<true|false>
// Needs `-e SUPABASE_ANON_KEY=...` on the `maestro test` command line. Local stack only.
var url = typeof SUPABASE_URL === 'undefined' ? 'http://127.0.0.1:54321' : SUPABASE_URL
if (url.indexOf('supabase.co') !== -1) throw new Error('Refusing to run against a hosted project.')
if (typeof SUPABASE_ANON_KEY === 'undefined') throw new Error('Pass -e SUPABASE_ANON_KEY=... to maestro test.')
var argument = typeof ARG === 'undefined' ? '' : ARG
var token = null

function request(method, path, body) {
  var headers = { apikey: SUPABASE_ANON_KEY, 'Content-Type': 'application/json' }
  if (token) headers.Authorization = 'Bearer ' + token
  var options = { headers: headers }
  var response
  if (method === 'GET') response = http.get(url + path, options)
  else {
    options.body = JSON.stringify(body || {})
    response = http.post(url + path, options)
  }
  if (!response.ok) throw new Error(method + ' ' + path + ' -> ' + response.status + ' ' + response.body)
  return response.body ? JSON.parse(response.body) : null
}

function rpc(name, params) { return request('POST', '/rest/v1/rpc/' + name, params) }

var session = request('POST', '/auth/v1/token?grant_type=password', { email: WHO + '@lovelog.test', password: 'password123' })
token = session.access_token
var me = request('GET', '/rest/v1/profiles?auth_user_id=eq.' + session.user.id + '&select=id')[0]

if (DO === 'color') {
  rpc('set_my_color', { p_color: argument })
} else if (DO === 'invite') {
  var hit = rpc('search_profiles', { p_query: argument })[0]
  if (!hit) throw new Error('no profile found for ' + argument)
  rpc('send_pair_request', { p_to: hit.id })
} else if (DO === 'accept') {
  var pending = request('GET', '/rest/v1/couples?status=eq.pending&invited_id=eq.' + me.id + '&select=id')[0]
  if (!pending) throw new Error('no pending invite for ' + WHO)
  rpc('respond_pair_request', { p_couple: pending.id, p_accept: true, p_keep_my_color: argument === 'keep-color' })
} else if (DO === 'assertSees' || DO === 'assertCannotSee') {
  var rows = request('GET', '/rest/v1/ideas?title=eq.' + encodeURIComponent(argument) + '&select=id')
  if ((rows.length > 0) !== (DO === 'assertSees')) throw new Error(WHO + ' ' + DO + ' "' + argument + '" failed')
} else if (DO === 'assertShareable') {
  var parts = argument.split(':')
  var photos = request('GET', '/rest/v1/review_photos?id=eq.' + parts[0] + '&select=shareable')
  if (photos.length !== 1 || String(photos[0].shareable) !== parts[1]) throw new Error('photo ' + parts[0] + ' shareable is not ' + parts[1])
} else {
  throw new Error('unknown command ' + DO)
}
