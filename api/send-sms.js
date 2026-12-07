// =============================================================
//  খালা লাগবে — sends the login OTP by SMS through a Bangladeshi
//  gateway (Alpha SMS / sms.net.bd). Supabase calls this URL every
//  time someone taps "OTP পাঠান".
//
//  Vercel → Settings → Environment Variables needs:
//    SEND_SMS_HOOK_SECRET  = the secret Supabase shows when you create
//                            the "Send SMS" hook (starts with v1,whsec_)
//    SMS_API_KEY           = your API key from the sms.net.bd panel
//    SMS_SENDER_ID         = (optional) your approved masking sender ID
// =============================================================
import { Webhook } from 'standardwebhooks';

function reply(status, body) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

export default {
  async fetch(request) {
    if (request.method !== 'POST') return reply(405, { error: { http_code: 405, message: 'Method not allowed' } });

    const secret = (process.env.SEND_SMS_HOOK_SECRET || '').replace('v1,whsec_', '');
    if (!secret || !process.env.SMS_API_KEY) {
      return reply(500, { error: { http_code: 500, message: 'SMS hook is not configured on the server' } });
    }

    // 1) Make sure the request really comes from YOUR Supabase project
    const payload = await request.text();
    let data;
    try {
      data = new Webhook(secret).verify(payload, Object.fromEntries(request.headers));
    } catch (e) {
      return reply(401, { error: { http_code: 401, message: 'Invalid signature' } });
    }

    const phone = String((data.user && data.user.phone) || '').replace(/\D/g, ''); // 8801XXXXXXXXX
    const otp = data.sms && data.sms.otp;
    if (!/^8801[3-9]\d{8}$/.test(phone) || !/^\d{6}$/.test(String(otp))) {
      return reply(400, { error: { http_code: 400, message: 'Only Bangladeshi mobile numbers are supported' } });
    }

    // 2) Send the SMS (English text = 1 SMS part = cheaper than Bangla)
    const body = new URLSearchParams({
      api_key: process.env.SMS_API_KEY,
      msg: `Khala Lagbe OTP: ${otp}. Do not share this code with anyone.`,
      to: phone
    });
    if (process.env.SMS_SENDER_ID) body.set('sender_id', process.env.SMS_SENDER_ID);

    try {
      const res = await fetch('https://api.sms.net.bd/sendsms', { method: 'POST', body });
      const json = await res.json().catch(() => ({}));
      if (String(json.error) !== '0') {
        console.error('SMS gateway error', json);
        return reply(502, { error: { http_code: 502, message: 'SMS gateway: ' + (json.msg || res.status) } });
      }
    } catch (e) {
      console.error('SMS gateway unreachable', e);
      return reply(502, { error: { http_code: 502, message: 'SMS gateway unreachable' } });
    }

    return reply(200, {});
  }
};
