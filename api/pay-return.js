// The gateway sends the customer's browser back here (success / fail / cancel).
import { redirect, siteUrl, configured, settle } from '../lib/payments.js';

export default {
  async fetch(request) {
    const base = siteUrl() || '';
    const s = new URL(request.url).searchParams.get('s');
    if (s !== 'success' || !configured()) return redirect(base + '/account?pay=' + (s === 'cancel' ? 'cancel' : 'fail'));
    try {
      const f = await request.formData();
      const result = await settle(f.get('tran_id'), f.get('val_id'));
      return redirect(base + '/account?pay=' + (result === 'rejected' ? 'fail' : 'success'));
    } catch (e) {
      console.error('pay-return', e && e.message);
      return redirect(base + '/account?pay=check');
    }
  }
};
