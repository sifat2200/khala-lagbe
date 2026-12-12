// POST { booking_id? }   (Authorization: Bearer <login token>)
//
// Customer: right after booking, the page calls this with no booking_id. We then start the phone calls for
//           that customer's own pending bookings that nobody has been called for yet (so it cannot be abused
//           to make repeated calls).
// Admin:    sends a booking_id to call (or call again) the khalas of that booking from the admin panel.
import { waitUntil } from '@vercel/functions';
import { json, db, userFromToken } from '../lib/payments.js';
import { callsConfigured, dispatchBooking } from '../lib/dispatch.js';

export default {
  async fetch(request) {
    if (request.method !== 'POST') return json(405, { error: 'Method not allowed' });
    if (!callsConfigured()) return json(503, { error: 'ফোন কল সেবা এখনো চালু হয়নি (Twilio সেটআপ বাকি)।' });
    try {
      const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
      const user = token && (await userFromToken(token));
      if (!user) return json(401, { error: 'লগইন করুন' });
      const prof = ((await db('/rest/v1/profiles?id=eq.' + user.id + '&select=role,status')) || [])[0];
      if (!prof || prof.status !== 'active') return json(403, { error: 'অনুমতি নেই' });

      const body = await request.json().catch(() => ({}));

      if (prof.role === 'admin') {
        const id = Number(body.booking_id);
        if (!id) return json(400, { error: 'booking_id দিন' });
        const r = await dispatchBooking(id);   // admin waits, so the panel can show the result
        return json(200, r);
      }
      if (prof.role !== 'customer') return json(403, { error: 'অনুমতি নেই' });

      const mine = (await db('/rest/v1/bookings?customer_id=eq.' + user.id + '&status=eq.pending&khala_id=is.null&select=id&order=id.desc&limit=5')) || [];
      if (!mine.length) return json(200, { queued: 0 });
      const ids = mine.map((b) => b.id);
      const used = (await db('/rest/v1/job_offers?booking_id=in.(' + ids.join(',') + ')&select=booking_id')) || [];
      const fresh = ids.filter((id) => !used.some((o) => o.booking_id === id));
      // answer the browser straight away; the calls carry on in the background
      waitUntil(Promise.all(fresh.map((id) => dispatchBooking(id).catch((e) => console.error('dispatch', id, e && e.message)))));
      return json(200, { queued: fresh.length });
    } catch (e) {
      console.error('dispatch-call', e && e.message);
      return json(502, { error: 'কল শুরু করা যায়নি। একটু পরে আবার চেষ্টা করুন।' });
    }
  }
};
