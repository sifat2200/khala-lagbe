// Server-to-server notice from the gateway: marks the payment paid even if the
// customer closed the browser before coming back.
import { json, configured, settle } from '../lib/payments.js';

export default {
  async fetch(request) {
    if (request.method !== 'POST' || !configured()) return json(400, { ok: false });
    try {
      const f = await request.formData();
      const result = await settle(f.get('tran_id'), f.get('val_id'));
      return json(200, { ok: result !== 'rejected' });
    } catch (e) {
      console.error('pay-ipn', e && e.message);
      return json(500, { ok: false });
    }
  }
};
