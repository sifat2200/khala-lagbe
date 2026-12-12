// =============================================================
//  খালা লাগবে — connection to your Supabase project
//  Paste your values from: Supabase → Project Settings → API
//  (These two values are SAFE to be public. Never put the
//   "service_role" / "secret" key here.)
// =============================================================
window.KL_CONFIG = {
  SUPABASE_URL: 'https://wblyollaqfbhxhduqjfn.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_rVKxwgmgBncg0af3YUTJdw_GPfRP4vl'
};

// ---- shared helpers (no need to edit below) ----
(function () {
  var c = window.KL_CONFIG;
  var ready = window.supabase && c.SUPABASE_URL.indexOf('YOUR-') === -1 && c.SUPABASE_ANON_KEY.indexOf('YOUR-') === -1;
  window.sb = ready ? window.supabase.createClient(c.SUPABASE_URL, c.SUPABASE_ANON_KEY) : null;
  if (!ready) console.warn('খালা লাগবে: config.js-এ Supabase URL ও key বসানো হয়নি।');

  var SERVICE_INFO = {"রান্না করা": {"short": "দুপুর বা রাতের খাবার — আপনার পছন্দের রেসিপিতে ঘরোয়া রান্না।", "do": ["আপনার দেওয়া বাজার ও রেসিপি অনুযায়ী ভাত, ডাল, তরকারি, মাছ বা মাংস রান্না", "মশলা বাটা, সবজি কাটা ও বাছা", "রান্না শেষে চুলা ও রান্নার জায়গা মুছে রাখা"], "dont": ["বাজার করা", "রান্নাঘরের পুরো পরিষ্কার (ওটা আলাদা সার্ভিস)", "বাসন ধোয়া (ওটা আলাদা সার্ভিস)"]}, "রান্নাঘর পরিষ্কার": {"short": "চুলা, সিংক ও তাক — ঝকঝকে রান্নাঘর।", "do": ["গ্যাসের চুলা ও চুলার আশপাশ মোছা", "সিংক, ট্যাপ ও কাউন্টার পরিষ্কার", "তাক ও টেবিলের ওপরটা মোছা", "মেঝে ঝাড়ু ও মোছা, ময়লা ফেলা"], "dont": ["বাসন ধোয়া (ওটা আলাদা সার্ভিস)", "রান্না করা", "ফ্রিজ বা ওভেনের ভেতর ডিপ ক্লিন"]}, "বাসন ধোয়া": {"short": "শুধু বাসন ধোয়া — রান্নাঘরের অন্য কাজ নয়।", "do": ["ব্যবহৃত থালা, গ্লাস, হাঁড়ি-পাতিল ও চামচ ধোয়া", "ধোয়া বাসন র‍্যাকে বা তাকে সাজিয়ে রাখা", "কাজ শেষে সিংক পরিষ্কার করে রাখা"], "dont": ["রান্না করা", "রান্নাঘরের তাক, চুলা বা মেঝে পরিষ্কার", "কাপড় ধোয়া"]}, "ওয়াশরুম ক্লিন": {"short": "টাইলস, বেসিন, কমোড ও মেঝে জীবাণুমুক্ত পরিষ্কার।", "do": ["কমোড, বেসিন ও ট্যাপ ঘষে পরিষ্কার", "দেয়ালের টাইলস ও মেঝে ধোয়া", "আয়না মোছা, ময়লার ঝুড়ি খালি করা"], "dont": ["ড্রেন জ্যাম খোলা বা প্লাম্বিংয়ের কাজ", "পানির ট্যাংক পরিষ্কার", "কাপড় ধোয়া"]}, "রুম ক্লিন": {"short": "ঝাড়ু, মোছা, ধুলা পরিষ্কার ও বিছানা গোছানো।", "do": ["মেঝে ঝাড়ু ও মোছা", "আসবাব, ফ্যান ও তাকের ধুলা ঝাড়া", "বিছানার চাদর টানটান করে বিছানা গোছানো", "ময়লার ঝুড়ি খালি করা"], "dont": ["ভারী আসবাব সরানো", "জানালার বাইরের কাচ মোছা", "কাপড় ধোয়া"]}, "পুরো বাসা ক্লিন": {"short": "সব রুম, বারান্দা, রান্নাঘর ও ওয়াশরুম একসাথে পরিষ্কার।", "do": ["সব রুম ও বারান্দার ঝাড়ু-মোছা ও ধুলা ঝাড়া", "রান্নাঘর পরিষ্কার (চুলা, সিংক, তাক, মেঝে)", "সব ওয়াশরুম ক্লিন", "সব ঘরের ময়লা ফেলা"], "dont": ["বাসন ধোয়া ও রান্না করা", "কার্পেট বা সোফা ডিপ ক্লিন", "রং বা মেরামতের পরের ক্লিন"]}, "ঘর গোছানো": {"short": "আলমারি, কাপড়চোপড় ও জিনিসপত্র সুন্দর করে সাজানো।", "do": ["আলমারি ও ড্রয়ারে কাপড় ভাঁজ করে সাজানো", "ছড়ানো জিনিসপত্র জায়গামতো রাখা", "বইয়ের তাক ও টেবিল গুছিয়ে দেওয়া"], "dont": ["কাপড় ধোয়া বা ইস্ত্রি করা", "গয়না, টাকা বা দামি জিনিস নাড়াচাড়া", "ভারী আসবাব সরানো"]}};
  window.KL = {
    SERVICE_INFO: SERVICE_INFO,
    // 01712345678 / +8801712345678 / 8801712345678  →  +8801712345678
    toE164: function (raw) {
      var d = String(raw || '').replace(/[০-৯]/g, function (x) { return '০১২৩৪৫৬৭৮৯'.indexOf(x); }).replace(/\D/g, '');
      if (/^01[3-9]\d{8}$/.test(d)) return '+88' + d;
      if (/^8801[3-9]\d{8}$/.test(d)) return '+' + d;
      return null;
    },
    // Starts the automatic phone calls to nearby khalas after a booking (customer: no id; admin: booking id).
    // keepalive lets the request finish even if the page changes right after.
    dispatch: async function (bookingId) {
      try {
        var s = (await window.sb.auth.getSession()).data.session;
        if (!s) return null;
        var r = await fetch('/api/dispatch-call', {
          method: 'POST', keepalive: true,
          headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + s.access_token },
          body: JSON.stringify(bookingId ? { booking_id: bookingId } : {})
        });
        return await r.json();
      } catch (e) { return null; }
    },
    // 8801712345678 → 01712345678
    localPhone: function (p) { p = String(p || ''); return p.indexOf('880') === 0 ? p.slice(2) : p; },
    bn: function (v) { return String(v).replace(/[0-9]/g, function (d) { return '০১২৩৪৫৬৭৮৯'[d]; }); },
    esc: function (v) { return String(v == null ? '' : v).replace(/[&<>"']/g, function (ch) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]; }); },
    taka: function (n) { return n ? '৳ ' + KL.bn(Number(n).toLocaleString('en-IN')) : '৳ —'; },
    date: function (iso) {
      if (!iso) return '—';
      var d = new Date(iso);
      return KL.bn(d.toLocaleDateString('en-GB', { day: '2-digit', month: '2-digit', year: 'numeric' })) +
        (String(iso).length > 10 ? ' ' + KL.bn(d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })) : '');
    },
    STATUS: { pending: 'অপেক্ষমাণ', assigned: 'খালা ঠিক হয়েছে', onway: 'পথে আছেন', ongoing: 'কাজ চলছে', done: 'সম্পন্ন', cancelled: 'বাতিল' },
    STATUS_TAG: { pending: 'warn', assigned: 'blue', onway: 'blue', ongoing: '', done: 'ok', cancelled: 'red' },
    toast: function (msg) {
      var t = document.getElementById('toast');
      if (!t) { t = document.createElement('div'); t.id = 'toast'; t.className = 'toast'; t.setAttribute('role', 'status'); document.body.appendChild(t); }
      t.textContent = msg; t.classList.add('show');
      clearTimeout(KL._t); KL._t = setTimeout(function () { t.classList.remove('show'); }, 2600);
    },
    // Bangla error messages for the most common problems
    err: function (e) {
      var m = (e && (e.message || e.error_description)) || String(e);
      if (/rate limit|only request this after|security purposes/i.test(m)) return 'একটু পরে আবার চেষ্টা করুন (প্রতি ৬০ সেকেন্ডে একবার OTP পাঠানো যায়)।';
      if (/expired|invalid.*otp|token has expired|otp/i.test(m)) return 'OTP কোড ভুল বা মেয়াদ শেষ। আবার চেষ্টা করুন।';
      if (/row-level security|not allowed|permission/i.test(m)) return 'এই কাজের অনুমতি নেই।';
      if (/Failed to fetch|NetworkError/i.test(m)) return 'ইন্টারনেট সংযোগ দেখুন।';
      if (/sms|provider/i.test(m)) return 'SMS পাঠানো যায়নি। কিছুক্ষণ পরে চেষ্টা করুন।';
      return m;
    }
  };
})();
