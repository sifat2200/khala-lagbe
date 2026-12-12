// খালা লাগবে — small interactions (no libraries)
(function () {
  // mobile menu
  var toggle = document.querySelector('.menu-toggle');
  var menu = document.querySelector('.menu');
  if (toggle && menu) {
    toggle.addEventListener('click', function () {
      var open = menu.classList.toggle('open');
      toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
    menu.querySelectorAll('a').forEach(function (a) {
      a.addEventListener('click', function () { menu.classList.remove('open'); toggle.setAttribute('aria-expanded', 'false'); });
    });
  }

  // quick booking: pick ONE OR MANY services (tap again to remove)
  var qb = document.getElementById('quick-book');
  var plan = 'day';
  function selectedServices() {
    return Array.prototype.map.call(document.querySelectorAll('.choice.active'), function (b) { return b.getAttribute('data-service'); });
  }
  function priceOf(name) {
    var card = Array.prototype.find.call(document.querySelectorAll('.svc'), function (c) { return c.querySelector('h3').textContent.trim() === name; });
    var el = card && card.querySelector('.price');
    var raw = el ? el.getAttribute(plan === 'month' ? 'data-month' : 'data-day') : '';
    var n = Number(String(raw).replace(/[০-৯]/g, function (d) { return '০১২৩৪৫৬৭৮৯'.indexOf(d); }).replace(/[^0-9.]/g, ''));
    return n > 0 ? n : null;
  }
  function bn(n) { return String(n).replace(/[0-9]/g, function (d) { return '০১২৩৪৫৬৭৮৯'[d]; }); }
  function updateBooking() {
    if (!qb) return;
    var list = selectedServices();
    var picked = document.getElementById('picked');
    picked.innerHTML = list.length ? '<b>' + bn(list.length) + 'টি সার্ভিস বাছাই করা হয়েছে:</b> ' + list.join(', ') : 'এখনো কোনো সার্ভিস বাছাই করা হয়নি';
    var prices = list.map(priceOf);
    var est = document.getElementById('estimate');
    if (!list.length) est.textContent = '৳ [দাম]';
    else if (prices.every(function (p) { return p !== null; })) est.textContent = '৳ ' + bn(prices.reduce(function (a, b) { return a + b; }, 0).toLocaleString('en-IN')) + (plan === 'month' ? ' / মাস' : '');
    else est.textContent = '৳ [দাম] × ' + bn(list.length);
    document.querySelectorAll('[data-add-service]').forEach(function (b) {
      var on = list.indexOf(b.getAttribute('data-add-service')) > -1;
      b.classList.toggle('added', on);
      b.textContent = on ? '✓ বুকিংয়ে যোগ হয়েছে' : '+ বুকিংয়ে যোগ করুন';
    });
    if (list.length) document.getElementById('book-error').hidden = true;
  }
  function setService(name, on) {
    var b = document.querySelector('.choice[data-service="' + name + '"]');
    if (!b) return;
    b.classList.toggle('active', on);
    b.setAttribute('aria-pressed', on ? 'true' : 'false');
  }
  document.querySelectorAll('.choice-grid').forEach(function (grid) {
    grid.addEventListener('click', function (e) {
      var b = e.target.closest('.choice'); if (!b) return;
      setService(b.getAttribute('data-service'), !b.classList.contains('active'));
      updateBooking();
    });
  });
  document.querySelectorAll('[data-add-service]').forEach(function (b) {
    b.addEventListener('click', function () {
      var name = b.getAttribute('data-add-service');
      var on = selectedServices().indexOf(name) === -1;
      setService(name, on);
      updateBooking();
      if (on && qb) qb.scrollIntoView({ behavior: 'smooth', block: 'center' });
    });
  });
  if (qb) {
    qb.addEventListener('submit', async function (e) {
      e.preventDefault();
      var list = selectedServices();
      if (!list.length) { document.getElementById('book-error').hidden = false; return; }
      var data = { services: list, plan: plan, when: qb.elements.when.value, area: qb.elements.area.value };
      // already logged in as an active customer → book straight away
      if (window.sb) {
        var btn = qb.querySelector('[type=submit]'); btn.disabled = true;
        try {
          var u = (await sb.auth.getUser()).data.user;
          if (u) {
            var prof = (await sb.from('profiles').select('role,status').eq('id', u.id).maybeSingle()).data;
            if (prof && prof.role === 'customer' && prof.status === 'active') {
              var r = await sb.from('bookings').insert({ customer_id: u.id, services: list, plan: plan,
                scheduled_at: data.when ? new Date(data.when).toISOString() : null, area: data.area || null });
              if (!r.error) { await KL.dispatch(); try { sessionStorage.setItem('kl_booked', '1'); } catch (x) {} location.href = 'account.html'; return; }
            }
          }
        } catch (err) {}
        btn.disabled = false;
      }
      try { sessionStorage.setItem('kl_booking', JSON.stringify(data)); } catch (err) {}
      location.href = 'login.html';
    });
  }

  // live prices from the database (set in the admin panel)
  if (window.sb && document.querySelector('.svc')) {
    sb.from('services').select('name,day_price,month_price,active').then(function (r) {
      if (r.error || !r.data) return;
      r.data.forEach(function (s) {
        document.querySelectorAll('.svc').forEach(function (card) {
          var nm = function (t) { return String(t).normalize('NFC').replace(/\s+/g, ' ').trim(); };
          if (nm(card.querySelector('h3').textContent) !== nm(s.name)) return;
          var p = card.querySelector('.price');
          if (s.day_price > 0) p.setAttribute('data-day', s.day_price);
          if (s.month_price > 0) p.setAttribute('data-month', s.month_price);
          var amt = p.getAttribute(plan === 'month' ? 'data-month' : 'data-day');
          p.querySelector('strong').innerHTML = '৳ ' + (/^\d+$/.test(amt) ? bn(Number(amt).toLocaleString('en-IN')) : amt) + '<small>' + (plan === 'month' ? ' / মাস' : ' / কাজ') + '</small>';
        });
      });
      updateBooking();
    });
  }
  // plan cards: "from" price set in admin (Settings), otherwise the cheapest service price
  if (window.sb && document.querySelector('[data-plan-amt]')) {
    Promise.all([sb.from('services').select('day_price,month_price,active'), sb.from('settings').select('key,value').in('key', ['plan_day_price', 'plan_month_price'])]).then(function (r) {
      var sv = (r[0].data || []).filter(function (s) { return s.active !== false; }), st = {};
      (r[1].data || []).forEach(function (s) { st[s.key] = s.value; });
      function lowest(k) { var v = sv.map(function (s) { return s[k]; }).filter(function (x) { return x > 0; }); return v.length ? Math.min.apply(null, v) : 0; }
      [['day', 'plan_day_price', 'day_price'], ['month', 'plan_month_price', 'month_price']].forEach(function (c) {
        var val = parseInt(st[c[1]], 10) || lowest(c[2]); if (!val) return;
        var el = document.querySelector('[data-plan-amt="' + c[0] + '"]'), small = el.querySelector('small');
        el.innerHTML = '৳ ' + bn(Number(val).toLocaleString('en-IN')) + ' ' + (small ? small.outerHTML : '');
      });
    });
  }
  // show "আমার অ্যাকাউন্ট" instead of "লগইন" when logged in
  if (window.sb && document.getElementById('nav-account')) {
    sb.auth.getSession().then(function (r) {
      if (r.data.session) { var a = document.getElementById('nav-account'); a.textContent = 'আমার অ্যাকাউন্ট'; a.href = 'account.html'; }
    });
  }

  // one-day / monthly price toggle
  var planBtns = document.querySelectorAll('[data-plan]');
  planBtns.forEach(function (btn) {
    btn.addEventListener('click', function () {
      plan = btn.getAttribute('data-plan');
      planBtns.forEach(function (b) { var on = b === btn; b.classList.toggle('active', on); b.setAttribute('aria-pressed', on ? 'true' : 'false'); });
      document.querySelectorAll('.price').forEach(function (p) {
        p.querySelector('span').textContent = plan === 'month' ? 'মাসিক সাবস্ক্রিপশন' : 'একদিনের দাম';
        var amount = p.getAttribute(plan === 'month' ? 'data-month' : 'data-day') || '[দাম]';
        if (/^\d+$/.test(amount)) amount = bn(Number(amount).toLocaleString('en-IN'));
        p.querySelector('strong').innerHTML = '৳ ' + amount + '<small>' + (plan === 'month' ? ' / মাস' : ' / কাজ') + '</small>';
      });
      updateBooking();
    });
  });

  // login: customer / khala
  var roleBtns = document.querySelectorAll('[data-role]');
  roleBtns.forEach(function (btn) {
    btn.addEventListener('click', function () {
      var role = btn.getAttribute('data-role');
      roleBtns.forEach(function (b) { var on = b === btn; b.classList.toggle('active', on); b.setAttribute('aria-pressed', on ? 'true' : 'false'); });
      document.querySelectorAll('[data-show]').forEach(function (el) { el.hidden = el.getAttribute('data-show') !== role; });
    });
  });

  // file inputs: show chosen file name
  document.querySelectorAll('.upload input[type=file]').forEach(function (inp) {
    inp.addEventListener('change', function () {
      var label = inp.closest('.upload').querySelector('.file-name');
      if (label) label.textContent = inp.files.length ? '✓ ' + inp.files[0].name : '';
    });
  });

  // admin: menu + approve / reject
  document.querySelectorAll('.adm-menu button').forEach(function (b) {
    b.addEventListener('click', function () {
      document.querySelectorAll('.adm-menu button').forEach(function (x) { x.classList.remove('active'); });
      b.classList.add('active');
      var t = document.getElementById('adm-title'); if (t) t.textContent = b.textContent;
    });
  });
  document.querySelectorAll('[data-decide]').forEach(function (b) {
    b.addEventListener('click', function () {
      var box = b.closest('.applicant');
      var ok = b.getAttribute('data-decide') === 'ok';
      box.querySelector('.actions').innerHTML = '<p class="result ' + (ok ? 'ok' : 'no') + '">' + (ok ? '✓ অনুমোদিত' : '✕ বাতিল করা হয়েছে') + '</p>';
    });
  });

  // reveal on scroll
  var items = document.querySelectorAll('.reveal');
  if ('IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) { if (en.isIntersecting) { en.target.classList.add('show'); io.unobserve(en.target); } });
    }, { threshold: 0.12 });
    items.forEach(function (el) { io.observe(el); });
  } else { items.forEach(function (el) { el.classList.add('show'); }); }

  var y = document.getElementById('year'); if (y) y.textContent = new Date().getFullYear();
})();

// open khala tab when arriving with ?role=khala
(function () {
  if (/[?&]role=khala/.test(location.search)) {
    var b = document.querySelector('[data-role="khala"]'); if (b) b.click();
  }
})();

// login page: show the services the visitor picked on the homepage
(function () {
  var box = document.querySelector('.auth-box');
  var raw = null; try { raw = sessionStorage.getItem('kl_booking'); } catch (e) {}
  if (!box || !raw) return;
  var d; try { d = JSON.parse(raw); } catch (e) { return; }
  if (!d.services || !d.services.length) return;
  var el = document.createElement('div');
  el.className = 'booking-summary';
  el.innerHTML = '<b>আপনার বাছাই করা সার্ভিস (' + String(d.services.length).replace(/[0-9]/g, function (x) { return '০১২৩৪৫৬৭৮৯'[x]; }) + 'টি):</b> ' +
    d.services.map(function (s) { return '<span class="tag ok">' + s.replace(/</g, '&lt;') + '</span>'; }).join(' ') +
    '<br><small>অ্যাকাউন্ট খোলার পর বুকিং কনফার্ম হবে।</small>';
  box.insertBefore(el, box.children[1]);
})();
