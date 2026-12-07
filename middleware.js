// OPTIONAL extra password in front of the admin panel (a second lock on
// top of the admin phone login).
// Only people whose username:password is in the ADMIN_USERS environment
// variable (set in Vercel → Settings → Environment Variables) can open it.
// Example value:  rafi:StrongPass123,sumaiya:AnotherPass456
import { next } from '@vercel/functions';

export const config = {
  matcher: ['/admin', '/admin.html', '/admin/:path*'],
};

function allowed(user, pass) {
  const list = (process.env.ADMIN_USERS || '').split(',');
  return list.some((entry) => {
    const i = entry.indexOf(':');
    if (i < 1) return false;
    return entry.slice(0, i).trim() === user && entry.slice(i + 1).trim() === pass;
  });
}

export default function middleware(request) {
  // Optional extra lock. If ADMIN_USERS is not set, the page itself still
  // requires an admin phone login, and the database only answers admins.
  if (!process.env.ADMIN_USERS) return next();
  const header = request.headers.get('authorization') || '';
  if (header.startsWith('Basic ')) {
    try {
      const decoded = atob(header.slice(6));
      const i = decoded.indexOf(':');
      const user = decoded.slice(0, i);
      const pass = decoded.slice(i + 1);
      if (i > 0 && allowed(user, pass)) {
        return next({ headers: { 'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex, nofollow' } });
      }
    } catch (e) { /* bad header → ask again */ }
  }
  return new Response('অ্যাডমিন প্যানেলে ঢুকতে সঠিক ইউজারনেম ও পাসওয়ার্ড লাগবে।', {
    status: 401,
    headers: {
      'WWW-Authenticate': 'Basic realm="Khala Lagbe Admin", charset="UTF-8"',
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}
