<div align="center">

# 🏠 খালা লাগবে · Khala Lagbe

**Book a verified house helper in Bangladesh, for one day or for the whole month.**

[![Live site](https://img.shields.io/badge/Live_site-khala--lagbe.vercel.app-0E6B53?style=for-the-badge)](https://khala-lagbe.vercel.app)

![HTML5](https://img.shields.io/badge/HTML5-E34F26?logo=html5&logoColor=white)
![CSS3](https://img.shields.io/badge/CSS3-1572B6?logo=css&logoColor=white)
![JavaScript](https://img.shields.io/badge/JavaScript-F7DF1E?logo=javascript&logoColor=black)
![Supabase](https://img.shields.io/badge/Supabase-3FCF8E?logo=supabase&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?logo=postgresql&logoColor=white)
![Vercel](https://img.shields.io/badge/Vercel-000000?logo=vercel&logoColor=white)

</div>

---

## 🎬 Demo

![Khala Lagbe demo: booking a service, signing up, tracking a helper and using the admin panel](docs/demo.gif)

<div align="center">

[▶️ Watch the full-quality video (MP4)](docs/demo.mp4) · <sub>Recorded with sample data</sub>

</div>

## 💡 About

When the house help doesn't show up, the whole day falls apart. **Khala Lagbe** ("I need a khala") connects households with identity-checked helpers for cooking and cleaning. The website is in Bangla and works on phones and desktops.

## ✨ Features

### 👩‍👩‍👦 Customers
- Pick one or more services and see the estimated cost instantly
- Book for a single day or subscribe monthly
- Follow the booking: **assigned → on the way → working → done**
- See the helper's photo, rating and live location during the job
- Pay online (cards, bKash, Nagad, Rocket) or submit a transaction ID
- Leave a review or file a complaint

### 🧹 Helpers (Khala)
- Register with NID photos, a live face photo and references
- See assigned jobs with the customer's address and phone number
- Update job status and share live location while working

### 🛠️ Admin panel
- Verify identities, with every NID view recorded in a log
- Assign helpers and manage bookings and subscriptions
- Change service prices, live on the website
- Verify payments and follow up on overdue ones
- Handle reviews and complaints, and freeze or block accounts

## 📸 Screenshots

| Home page | Live tracking |
|:---:|:---:|
| ![Home page with quick booking form](docs/screenshots/home.png) | ![Customer booking with progress steps and live map](docs/screenshots/customer.png) |
| **Admin dashboard** | **Mobile** |
| ![Admin dashboard](docs/screenshots/admin.png) | <img src="docs/screenshots/mobile.png" alt="Home page on a phone" width="240"> |

## 🧱 Tech stack

| Layer | Technology |
|---|---|
| Frontend | HTML, CSS, vanilla JavaScript (no build step) |
| Database | Supabase (PostgreSQL with Row Level Security) |
| Login | Supabase Auth with phone number, password and SMS OTP |
| File storage | Supabase Storage (private bucket for ID documents) |
| Server functions | Vercel Functions and Middleware |
| Payments | SSLCommerz |
| SMS | sms.net.bd |
| Maps | OpenStreetMap |

```mermaid
flowchart LR
    B["Browser<br/>HTML · CSS · JS"] -->|login, data, files| S[("Supabase<br/>Postgres · Auth · Storage")]
    B -->|start payment| V["Vercel Functions"]
    S -->|send OTP| V
    V -->|SMS| M["sms.net.bd"]
    V <-->|pay and verify| P["SSLCommerz"]
    V -->|mark as paid| S
```

## 🔒 Security

- **Row Level Security** on every table: people only see the data that belongs to them
- ID documents are stored privately and opened through short-lived links
- Users cannot make themselves admin or "verified"
- Prices are calculated in the database, not in the browser
- Online payments are confirmed with the gateway, and the amount must match
- Security headers block the site from being embedded in other pages

## 🚀 Getting started

### 1. Clone and install

```bash
git clone https://github.com/sifat2200/khala-lagbe.git
cd khala-lagbe
npm install
```

### 2. Set up the database

Create a project at [supabase.com](https://supabase.com), then run these files in the **SQL Editor**, in this order:

1. `supabase/schema.sql`
2. `supabase/migration-4-payments.sql`
3. `supabase/migration-5-security.sql`

### 3. Connect the website

Put your project URL and **publishable (anon)** key in `config.js`.

> ⚠️ Never put the `service_role` / secret key in `config.js` or anywhere else in the code.

### 4. Deploy to Vercel

Import the repository into [Vercel](https://vercel.com) and add these environment variables:

| Variable | Purpose |
|---|---|
| `SEND_SMS_HOOK_SECRET` | Secret of the Supabase "Send SMS" hook |
| `SMS_API_KEY` | sms.net.bd API key |
| `SMS_SENDER_ID` | Approved sender ID *(optional)* |
| `SUPABASE_URL` | Your Supabase project URL |
| `SUPABASE_SERVICE_ROLE_KEY` | Server-only key, used to confirm payments |
| `SSLC_STORE_ID` | SSLCommerz store ID |
| `SSLC_STORE_PASS` | SSLCommerz store password |
| `SSLC_LIVE` | `1` for real payments, empty for sandbox |
| `SITE_URL` | Public address of your site |
| `ADMIN_USERS` | Extra password for `/admin`, as `name:password` *(optional)* |

📖 The full walkthrough, including SMS setup and creating the first admin, is in the **[Setup Guide](SETUP-GUIDE.md)**.

## 📁 Project structure

```
khala-lagbe/
├── index.html          # Home page
├── login.html          # Login, sign-up and identity upload
├── account.html        # Customer and helper dashboards
├── admin.html          # Admin panel
├── safety.html         # Safety policy and terms
├── style.css           # Styles
├── main.js             # Home page interactions
├── config.js           # Supabase connection and shared helpers
├── middleware.js       # Optional password for /admin
├── api/                # Vercel functions (SMS and payments)
├── lib/                # Shared payment code
├── supabase/           # Database schema and migrations
└── docs/               # Demo video and screenshots
```

## 🗺️ Roadmap

- [ ] CAPTCHA on sign-up and OTP requests
- [ ] Android and iOS apps
- [ ] Background location tracking

## 📄 License

Released under the [MIT License](LICENSE).

## 👤 Author

**Md Shefatullah Bin Sadik** · [@sifat2200](https://github.com/sifat2200)

---

<div align="center">

If you like this project, give it a ⭐

</div>
