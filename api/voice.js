// Twilio webhooks for the job-offer phone call. Only Twilio may call this (signature checked).
//   ?a=call    the khala picked up  -> read the job out and wait for a key press
//   ?a=answer  she pressed a key    -> 0 = accept (job becomes hers), 1 = decline
//   ?a=status  the call ended       -> if she never pressed anything, record "no answer"
import { db, siteUrl } from '../lib/payments.js';
import { ACCEPT_DIGIT, DECLINE_DIGIT, callsConfigured, validTwilioSignature, say, offerMessage } from '../lib/dispatch.js';

const twiml = (inner) => new Response('<?xml version="1.0" encoding="UTF-8"?><Response>' + inner + '</Response>',
  { status: 200, headers: { 'Content-Type': 'text/xml; charset=utf-8' } });
const bye = (text) => twiml((text ? say(text) : '') + '<Hangup/>');
const patchOffer = (id, body, extra = '') => db('/rest/v1/job_offers?id=eq.' + id + extra, { method: 'PATCH', body: JSON.stringify(body) });

async function loadOffer(id) {
  const rows = await db('/rest/v1/job_offers?id=eq.' + Number(id) +
    '&select=id,status,booking_id,khala_id,booking:bookings(id,status,khala_id,area,services,scheduled_at)');
  return rows && rows[0];
}

export default {
  async fetch(request) {
    if (request.method !== 'POST') return new Response('Method not allowed', { status: 405 });
    if (!callsConfigured()) return new Response('not configured', { status: 503 });

    const params = new URLSearchParams(await request.text());
    if (!validTwilioSignature(request, params)) return new Response('Invalid signature', { status: 403 });

    const q = new URL(request.url).searchParams;
    const action = q.get('a');
    try {
      const offer = await loadOffer(q.get('o'));
      if (!offer) return bye();
      const bk = offer.booking;
      const open = bk && bk.status === 'pending' && !bk.khala_id;
      const base = siteUrl() + '/api/voice';

      // ---- the khala picked up ----
      if (action === 'call') {
        if (offer.status === 'calling') await patchOffer(offer.id, { picked_up_at: new Date().toISOString() }, '&status=eq.calling');
        if (!open) {
          if (offer.status === 'calling') await patchOffer(offer.id, { status: 'taken' }, '&status=eq.calling');
          return bye('দুঃখিত, এই কাজটি আর খালি নেই। ধন্যবাদ।');
        }
        const msg = offerMessage(bk);
        return twiml('<Gather input="dtmf" numDigits="1" timeout="10" method="POST" action="' + base + '?a=answer&amp;o=' + offer.id + '">' +
          say(msg) + '<Pause length="1"/>' + say(msg) + '</Gather>' + say('কোনো উত্তর পাওয়া যায়নি। ধন্যবাদ।') + '<Hangup/>');
      }

      // ---- she pressed a key ----
      if (action === 'answer') {
        const digit = (params.get('Digits') || '').trim();
        if (digit === DECLINE_DIGIT) {
          await patchOffer(offer.id, { status: 'declined', answered_at: new Date().toISOString() }, '&status=eq.calling');
          return bye('ঠিক আছে, ধন্যবাদ।');
        }
        if (digit === ACCEPT_DIGIT) {
          if (!open) {
            await patchOffer(offer.id, { status: 'taken', answered_at: new Date().toISOString() }, '&status=eq.calling');
            return bye('দুঃখিত, কাজটি অন্য একজন আগেই নিয়ে নিয়েছেন। ধন্যবাদ।');
          }
          const still = await db('/rest/v1/profiles?id=eq.' + offer.khala_id + '&role=eq.khala&status=eq.active&verify_status=eq.verified&select=id');
          if (!still || !still.length) return bye('আপনার অ্যাকাউন্টটি এখন সক্রিয় নেই। অফিসে যোগাযোগ করুন।');
          // first one to press wins: the update only succeeds while the booking is still unassigned
          const won = await db('/rest/v1/bookings?id=eq.' + bk.id + '&status=eq.pending&khala_id=is.null',
            { method: 'PATCH', body: JSON.stringify({ khala_id: offer.khala_id, status: 'assigned' }) });
          const now = new Date().toISOString();
          if (won && won.length) {
            await patchOffer(offer.id, { status: 'accepted', answered_at: now });
            return bye('ধন্যবাদ। কাজটি আপনার নামে কনফার্ম হয়েছে। ঠিকানা ও বিস্তারিত খালা লাগবে অ্যাপে দেখুন।');
          }
          await patchOffer(offer.id, { status: 'taken', answered_at: now }, '&status=eq.calling');
          return bye('দুঃখিত, কাজটি অন্য একজন আগেই নিয়ে নিয়েছেন। ধন্যবাদ।');
        }
        // some other key: ask once more
        if (q.get('r') === '1') return bye('কোনো সঠিক উত্তর পাওয়া যায়নি। ধন্যবাদ।');
        if (!open) return bye('দুঃখিত, এই কাজটি আর খালি নেই। ধন্যবাদ।');
        return twiml(say('ভুল বোতাম চেপেছেন।') +
          '<Gather input="dtmf" numDigits="1" timeout="10" method="POST" action="' + base + '?a=answer&amp;r=1&amp;o=' + offer.id + '">' +
          say(offerMessage(bk)) + '</Gather>' + say('কোনো উত্তর পাওয়া যায়নি। ধন্যবাদ।') + '<Hangup/>');
      }

      // ---- the call ended ----
      if (action === 'status') {
        if (offer.status === 'calling') {
          const cs = params.get('CallStatus');
          const heard = cs === 'completed';   // she picked up but pressed nothing
          await patchOffer(offer.id, { status: heard ? 'no_response' : 'no_answer', note: cs }, '&status=eq.calling');
        }
        return new Response('ok', { status: 200 });
      }
      return bye();
    } catch (e) {
      console.error('voice', action, e && e.message);
      return bye('দুঃখিত, একটি সমস্যা হয়েছে। পরে আবার চেষ্টা করা হবে।');
    }
  }
};
