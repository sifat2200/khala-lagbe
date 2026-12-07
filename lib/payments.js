// Shared helpers for the online-payment functions (SSLCommerz gateway).
// SSLCommerz is one integration that gives customers Visa, Mastercard, Amex,
// bKash, Nagad, Rocket and internet banking on a single payment page.
//
// Vercel environment variables:
//   SUPABASE_URL               https://xxxx.supabase.co
//   SUPABASE_SERVICE_ROLE_KEY  secret key (server only, NEVER in config.js)
//   SSLC_STORE_ID, SSLC_STORE_PASS   from your SSLCommerz panel
//   SSLC_LIVE                  "1" for real money, leave empty for the sandbox
//   SITE_URL                   https://khala-lagbe.vercel.app

export function json(status, body) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}
export function redirect(url) {
  return new Response(null, { status: 303, headers: { Location: url } });
}
export function siteUrl() {
  return (process.env.SITE_URL || '').replace(/\/+$/, '');
}
export function configured() {
  const e = process.env;
  return !!(e.SUPABASE_URL && e.SUPABASE_SERVICE_ROLE_KEY && e.SSLC_STORE_ID && e.SSLC_STORE_PASS && e.SITE_URL);
}
const gw = () => (process.env.SSLC_LIVE === '1' ? 'https://securepay.sslcommerz.com' : 'https://sandbox.sslcommerz.com');

// --- Supabase REST with the service key (bypasses RLS: only used here, on the server) ---
export async function db(path, init = {}) {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const res = await fetch(process.env.SUPABASE_URL.replace(/\/+$/, '') + path, {
    ...init,
    headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', Prefer: 'return=representation', ...(init.headers || {}) }
  });
  const text = await res.text();
  let data = null; try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!res.ok) throw new Error('db ' + res.status + ': ' + (typeof data === 'string' ? data : JSON.stringify(data)));
  return data;
}
export async function userFromToken(token) {
  const res = await fetch(process.env.SUPABASE_URL.replace(/\/+$/, '') + '/auth/v1/user', {
    headers: { apikey: process.env.SUPABASE_SERVICE_ROLE_KEY, Authorization: 'Bearer ' + token }
  });
  if (!res.ok) return null;
  const u = await res.json();
  return u && u.id ? u : null;
}

// --- SSLCommerz ---
export async function startPayment(form) {
  const body = new URLSearchParams({ store_id: process.env.SSLC_STORE_ID, store_passwd: process.env.SSLC_STORE_PASS, ...form });
  const res = await fetch(gw() + '/gwprocess/v4/api.php', { method: 'POST', body });
  const out = await res.json();
  if (!out || !out.GatewayPageURL) throw new Error('gateway: ' + (out && out.failedreason ? out.failedreason : 'no payment page'));
  return out.GatewayPageURL;
}
export async function validate(valId) {
  const q = new URLSearchParams({ val_id: valId, store_id: process.env.SSLC_STORE_ID, store_passwd: process.env.SSLC_STORE_PASS, format: 'json' });
  const res = await fetch(gw() + '/validator/api/validationserverAPI.php?' + q.toString());
  return res.json();
}

// Checks the gateway's answer against OUR record and marks the payment paid.
// Returns 'paid' | 'already' | 'rejected'. The amount must match exactly, so a
// customer can never pay ৳1 for a ৳500 job.
export async function settle(tranId, valId) {
  if (!tranId || !valId) return 'rejected';
  const v = await validate(valId);
  if (!v || (v.status !== 'VALID' && v.status !== 'VALIDATED') || v.tran_id !== tranId) return 'rejected';
  const rows = await db('/rest/v1/payments?gateway_ref=eq.' + encodeURIComponent(tranId) + '&select=id,amount,status');
  const p = rows && rows[0];
  if (!p) return 'rejected';
  if (p.status === 'paid') return 'already';
  if (Math.abs(Number(v.amount) - Number(p.amount)) > 0.009 || (v.currency_type && v.currency_type !== 'BDT')) return 'rejected';
  await db('/rest/v1/payments?id=eq.' + p.id + '&status=in.(due,submitted)', {
    method: 'PATCH',
    body: JSON.stringify({ status: 'paid', method: 'gateway', paid_at: new Date().toISOString(), note: 'অনলাইন পেমেন্ট — ' + (v.card_type || 'gateway') })
  });
  return 'paid';
}
