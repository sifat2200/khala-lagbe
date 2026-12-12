// Shared helpers for the "call the nearby khalas" feature (Twilio voice).
//
// Vercel environment variables (on top of the SUPABASE_* and SITE_URL ones the payments already use):
//   TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN   from the Twilio console
//   TWILIO_FROM                              the Twilio phone number the calls come from, e.g. +1415...
//   TWILIO_VOICE                             (optional) text-to-speech voice for <Say>, e.g. Google.bn-IN-Standard-A
//   DISPATCH_MAX_CALLS                       (optional) how many khalas are called per round (default 5)
import { createHmac, timingSafeEqual } from 'node:crypto';
import { db, siteUrl } from './payments.js';

export const ACCEPT_DIGIT = '0';   // press this to take the job
export const DECLINE_DIGIT = '1';  // press this to say no

export function callsConfigured() {
  const e = process.env;
  return !!(e.SUPABASE_URL && e.SUPABASE_SERVICE_ROLE_KEY && e.SITE_URL && e.TWILIO_ACCOUNT_SID && e.TWILIO_AUTH_TOKEN && e.TWILIO_FROM);
}

// ---------- Twilio ----------
export function xmlEscape(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[c]));
}

// <Say> with the Bangla voice. If TWILIO_VOICE is set it is used as-is.
export function say(text) {
  const voice = process.env.TWILIO_VOICE ? ' voice="' + xmlEscape(process.env.TWILIO_VOICE) + '"' : '';
  return '<Say language="bn-IN"' + voice + '>' + xmlEscape(text) + '</Say>';
}

// Twilio signs every webhook it sends us. We rebuild the signature and compare, so nobody else
// can pretend to be Twilio and mark a job as accepted.
export function validTwilioSignature(request, params) {
  const sig = request.headers.get('x-twilio-signature') || '';
  const token = process.env.TWILIO_AUTH_TOKEN || '';
  if (!sig || !token) return false;
  const u = new URL(request.url);
  let data = siteUrl() + u.pathname + u.search;
  [...params.keys()].sort().forEach((k) => { data += k + params.get(k); });
  const want = createHmac('sha1', token).update(data).digest('base64');
  const a = Buffer.from(sig), b = Buffer.from(want);
  return a.length === b.length && timingSafeEqual(a, b);
}

export async function placeCall(offerId, phone) {
  const sid = process.env.TWILIO_ACCOUNT_SID;
  const base = siteUrl();
  const body = new URLSearchParams({
    To: '+' + String(phone).replace(/\D/g, ''),
    From: process.env.TWILIO_FROM,
    Url: base + '/api/voice?a=call&o=' + offerId,
    Method: 'POST',
    StatusCallback: base + '/api/voice?a=status&o=' + offerId,
    StatusCallbackMethod: 'POST',
    StatusCallbackEvent: 'completed',
    Timeout: '25'
  });
  const res = await fetch('https://api.twilio.com/2010-04-01/Accounts/' + sid + '/Calls.json', {
    method: 'POST',
    headers: { Authorization: 'Basic ' + Buffer.from(sid + ':' + process.env.TWILIO_AUTH_TOKEN).toString('base64') },
    body
  });
  const out = await res.json().catch(() => ({}));
  if (!res.ok || !out.sid) throw new Error('twilio ' + res.status + ': ' + (out.message || 'call failed'));
  return out.sid;
}

// ---------- what the khala hears ----------
export function offerMessage(booking) {
  let when = '';
  try {
    if (booking.scheduled_at) {
      const d = new Date(booking.scheduled_at);
      const day = new Intl.DateTimeFormat('bn-BD', { timeZone: 'Asia/Dhaka', day: 'numeric', month: 'long' }).format(d);
      const hm = new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Dhaka', hour: 'numeric', minute: 'numeric', hour12: false }).formatToParts(d);
      const h = Number(hm.find((p) => p.type === 'hour').value) % 24, m = Number(hm.find((p) => p.type === 'minute').value);
      const part = h < 4 ? 'রাত' : h < 12 ? 'সকাল' : h < 15 ? 'দুপুর' : h < 18 ? 'বিকাল' : h < 20 ? 'সন্ধ্যা' : 'রাত';
      const digits = (n) => String(n).replace(/\d/g, (c) => '০১২৩৪৫৬৭৮৯'[c]);
      when = day + ', ' + part + ' ' + digits(h % 12 || 12) + (m ? ' টা ' + digits(m) + ' মিনিট' : ' টা');
    }
  } catch (e) { /* fall back to no time */ }
  const bn = (d) => ({ [ACCEPT_DIGIT]: 'শূন্য', [DECLINE_DIGIT]: 'এক' }[d]);
  return 'আসসালামু আলাইকুম। খালা লাগবে থেকে বলছি। ' +
    (booking.area ? booking.area + ' এলাকায় ' : '') + (booking.services || []).join(', ') + ' কাজের একটি অনুরোধ আছে।' +
    (when ? ' সময়: ' + when + '।' : '') +
    ' কাজটি করতে চাইলে ' + bn(ACCEPT_DIGIT) + ' চাপুন। করতে না পারলে ' + bn(DECLINE_DIGIT) + ' চাপুন।';
}

// ---------- start the calls for one booking ----------
const norm = (s) => String(s || '').normalize('NFC').replace(/\s+/g, ' ').trim().toLowerCase();

// Calls active, verified khalas of the booking's area who have not been asked yet
// (and re-calls the ones who did not pick up / did not press anything).
// Returns { found, called } — found = khalas in that area, called = calls placed now.
export async function dispatchBooking(bookingId) {
  const rows = await db('/rest/v1/bookings?id=eq.' + Number(bookingId) + '&status=eq.pending&khala_id=is.null' +
    '&select=id,area,services,scheduled_at,customer:profiles!bookings_customer_id_fkey(area)');
  const bk = rows && rows[0];
  if (!bk) return { found: 0, called: 0, reason: 'not_pending' };
  const area = norm(bk.area || (bk.customer && bk.customer.area));
  if (!area) return { found: 0, called: 0, reason: 'no_area' };

  const khalas = await db('/rest/v1/profiles?role=eq.khala&status=eq.active&verify_status=eq.verified&phone=not.is.null&select=id,full_name,phone,area,rating&order=rating.desc');
  const local = (khalas || []).filter((k) => norm(k.area) === area);

  const offers = await db('/rest/v1/job_offers?booking_id=eq.' + bk.id + '&select=id,khala_id,status,attempts');
  const byKhala = new Map((offers || []).map((o) => [o.khala_id, o]));
  const retry = new Set(['no_answer', 'no_response', 'failed']);
  const max = Math.max(1, Number(process.env.DISPATCH_MAX_CALLS) || 5);
  const targets = local.filter((k) => { const o = byKhala.get(k.id); return !o || retry.has(o.status); }).slice(0, max);

  const results = await Promise.all(targets.map(async (k) => {
    let offer = byKhala.get(k.id);
    if (offer) {
      await db('/rest/v1/job_offers?id=eq.' + offer.id, { method: 'PATCH', body: JSON.stringify({ status: 'calling', attempts: offer.attempts + 1, picked_up_at: null, answered_at: null, note: null }) });
    } else {
      offer = (await db('/rest/v1/job_offers', { method: 'POST', body: JSON.stringify({ booking_id: bk.id, khala_id: k.id }) }))[0];
    }
    try {
      const sid = await placeCall(offer.id, k.phone);
      await db('/rest/v1/job_offers?id=eq.' + offer.id, { method: 'PATCH', body: JSON.stringify({ call_sid: sid }) });
      return true;
    } catch (e) {
      console.error('dispatch call', offer.id, e && e.message);
      await db('/rest/v1/job_offers?id=eq.' + offer.id, { method: 'PATCH', body: JSON.stringify({ status: 'failed', note: String(e && e.message).slice(0, 200) }) }).catch(() => {});
      return false;
    }
  }));
  return { found: local.length, called: results.filter(Boolean).length };
}
