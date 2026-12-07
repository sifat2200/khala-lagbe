// POST { payment_id }   (Authorization: Bearer <customer's login token>)
// -> { url }  the SSLCommerz payment page (cards, bKash, Nagad, Rocket, banking)
import { json, configured, siteUrl, db, userFromToken, startPayment } from '../lib/payments.js';

export default {
  async fetch(request) {
    if (request.method !== 'POST') return json(405, { error: 'Method not allowed' });
    if (!configured()) return json(503, { error: 'অনলাইন পেমেন্ট এখনো চালু হয়নি। অন্য মাধ্যমে পেমেন্ট করুন।' });
    try {
      const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
      const user = token && (await userFromToken(token));
      if (!user) return json(401, { error: 'লগইন করুন' });

      const { payment_id } = await request.json();
      const rows = await db('/rest/v1/payments?id=eq.' + Number(payment_id) + '&customer_id=eq.' + user.id + '&status=eq.due&select=id,amount,booking_id');
      const pay = rows && rows[0];
      if (!pay) return json(404, { error: 'পেমেন্টটি পাওয়া যায়নি বা আগেই পরিশোধিত।' });
      const pr = (await db('/rest/v1/profiles?id=eq.' + user.id + '&select=full_name,phone,address,area'))[0] || {};

      const tran = 'KL' + pay.id + '-' + Date.now();
      await db('/rest/v1/payments?id=eq.' + pay.id, { method: 'PATCH', body: JSON.stringify({ gateway_ref: tran }) });

      const base = siteUrl();
      const url = await startPayment({
        total_amount: String(pay.amount), currency: 'BDT', tran_id: tran,
        success_url: base + '/api/pay-return?s=success', fail_url: base + '/api/pay-return?s=fail',
        cancel_url: base + '/api/pay-return?s=cancel', ipn_url: base + '/api/pay-ipn',
        cus_name: pr.full_name || 'Customer', cus_email: 'noreply@khalalagbe.local',
        cus_add1: pr.address || 'Dhaka', cus_city: pr.area || 'Dhaka', cus_country: 'Bangladesh',
        cus_phone: '0' + String(pr.phone || '').replace(/^\+?880/, ''),
        shipping_method: 'NO', product_name: 'Khala Lagbe booking #' + (pay.booking_id || pay.id),
        product_category: 'Service', product_profile: 'non-physical-goods'
      });
      return json(200, { url });
    } catch (e) {
      console.error('pay-init', e && e.message);
      return json(502, { error: 'পেমেন্ট পেজ খোলা যায়নি। একটু পরে আবার চেষ্টা করুন।' });
    }
  }
};
