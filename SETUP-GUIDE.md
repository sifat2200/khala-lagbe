# খালা লাগবে — Backend Setup Guide

Follow the parts in order. Total time: about 30–45 minutes.

## What's in this folder

| File / folder | What it is |
|---|---|
| `index.html`, `safety.html` | Public website pages |
| `login.html` | Phone OTP login + new account (customer or khala) with NID upload |
| `account.html` | "My account": customers see bookings, khalas see their jobs |
| `admin.html` | Admin panel connected to the real database |
| `config.js` | **You edit this**: your Supabase URL and public key |
| `supabase/schema.sql` | The whole database: run once in Supabase |
| `api/send-sms.js` | Sends OTP SMS through sms.net.bd (Alpha SMS) |
| `middleware.js` | Optional extra password in front of /admin |
| `package.json` | Tells Vercel which packages the server code needs |

---

## Part 1: Create the database (Supabase)

1. Go to **supabase.com** → Sign up (use GitHub) → **New project**.
   - Name: `khala-lagbe`
   - Database password: make a strong one and save it somewhere safe
   - Region: **Southeast Asia (Singapore)** (closest to Bangladesh)
2. Wait ~2 minutes for it to finish.
3. Left menu → **SQL Editor** → **New query**.
4. Open `supabase/schema.sql` in VS Code, select all (Ctrl+A), copy, paste into Supabase, click **Run**.
   You should see "Success. No rows returned".
5. Check: left menu → **Table Editor**. You should see `profiles`, `services`, `bookings`, `subscriptions`, `payments`, `reports`, `settings`, `nid_access_log`.
   Left menu → **Storage**: you should see a private bucket called `kyc`.

## Part 2: Connect the website to the database

1. Supabase → **Project Settings** (gear icon) → **API** (or **API Keys**).
2. Copy the **Project URL** and the **anon / publishable** key.
   ⚠️ Never copy the `service_role` / `secret` key into the website.
3. In VS Code open `config.js` and replace:
   ```js
   SUPABASE_URL: 'https://YOUR-PROJECT-ID.supabase.co',
   SUPABASE_ANON_KEY: 'YOUR-ANON-OR-PUBLISHABLE-KEY'
   ```
   with your two values. Save.

## Part 3: Put it online (GitHub → Vercel)

1. In the VS Code terminal, inside the project folder, run once:
   ```
   npm install
   ```
2. **Source Control** → message "Add backend" → **Commit** → **Sync Changes**.
3. Vercel deploys automatically (if this project is already connected).
   New project? Vercel → Add New → Project → Import your repo → Framework: **Other** → Deploy.
4. Note your site address, e.g. `https://khala-lagbe.vercel.app`.

## Part 4: SMS for OTP (sms.net.bd / Alpha SMS)

1. Create an account at **sms.net.bd**, recharge a small amount.
2. In their panel open the **API** page and copy your **API key**.
3. (Optional) Apply for a masking **Sender ID** like `KhalaLagbe`.
4. Supabase → **Authentication** → **Hooks** (Auth Hooks) → **Add hook** → **Send SMS hook**
   - Hook type: **HTTPS**
   - URL: `https://YOUR-SITE.vercel.app/api/send-sms`
   - Click **Generate secret** and copy it (starts with `v1,whsec_`)
   - **Create / Save**
5. Vercel → your project → **Settings → Environment Variables** → add:

   | Key | Value |
   |---|---|
   | `SEND_SMS_HOOK_SECRET` | the secret from step 4 (`v1,whsec_...`) |
   | `SMS_API_KEY` | your sms.net.bd API key |
   | `SMS_SENDER_ID` | (optional) your approved sender ID |
   | `ADMIN_USERS` | (optional) `name:password,name2:password2` for the extra /admin lock |

6. Vercel → **Deployments** → latest → **⋯ → Redeploy** (env variables only apply after a redeploy).

## Part 5: Turn on phone login

1. Supabase → **Authentication** → **Sign In / Providers** → **Phone** → **Enable**. Save.
2. Same page (or Auth settings): set **SMS OTP expiry** to `300` seconds (5 minutes; the default is too short for slow SMS).
3. **For free testing without SMS:** add test numbers with fixed codes, e.g. `8801700000000=123456`.
   Logging in with that number and code `123456` works without sending any SMS.

## Part 6: Make yourself the first admin

1. Open your website → **লগইন** → enter YOUR phone → OTP → fill the form as a customer.
2. Supabase → **SQL Editor** → run (use your number, starting with 880):
   ```sql
   update public.profiles
      set role = 'admin', verify_status = 'verified', status = 'active'
    where phone = '8801XXXXXXXXX';
   ```
3. Open `https://YOUR-SITE.vercel.app/admin` → you're in.
4. To add more admins later: they create an account on the website, then you click
   **কাস্টমার → অ্যাডমিন বানান** in the admin panel. No SQL needed.

## Part 7: Test everything (5 minutes)

- [ ] Homepage → pick 2 services → **খালা কনফার্ম করুন** → OTP → fill form → you land on "আমার অ্যাকাউন্ট" with the booking
- [ ] Admin → **খালা** / **কাস্টমার** → **NID দেখুন** shows the uploaded photos
- [ ] Admin → **সার্ভিস ও দাম** → set prices → homepage shows them
- [ ] Register a second phone as a **খালা** → approve it in admin → assign it to a booking
- [ ] Log in as that khala → **আমার কাজ** shows the job → press "রওনা দিয়েছি"
- [ ] As the customer → **রিভিউ / অভিযোগ** → it appears in admin → **রিভিউ ও অভিযোগ**

## Where to find the data

- **Admin panel** (`/admin`) for daily work.
- **Supabase → Table Editor** shows every table like a spreadsheet (backup view).
- **Supabase → Storage → kyc** holds the NID/selfie/police files (one folder per user).
- **Supabase → Authentication → Users** lists every phone that has logged in.

## Security built in

- Every table has Row Level Security: customers see only their own data, khalas only their jobs, admins everything.
- Users can never make themselves admin or "verified"; only admins can.
- Prices are calculated on the server, so nobody can book at ৳0.
- NID files are in a **private** bucket; admins open them with 2-minute links, and each view is logged in `nid_access_log`.
- Customers see only the khala's name, rating and (during an active job) phone, never their NID.

## Security update

1. Push the latest code to GitHub and wait for Vercel to finish deploying.
2. Supabase → **SQL Editor** → paste all of `supabase/migration-5-security.sql` → **Run**.
   (Run `migration-4-payments.sql` first if you never have.)
3. If you ever run `schema.sql` or an older migration again, run `migration-5-security.sql` again after it.

## Running locally (optional)

Live Server in VS Code works for the pages (after you fill `config.js`).
The OTP SMS function (`/api/send-sms`) only runs on Vercel. Use the **test numbers** from Part 5 locally.

## Common problems

| Problem | Fix |
|---|---|
| "config.js-এ Supabase URL ও key বসানো হয়নি" | Part 2 not done, or not pushed to GitHub |
| OTP never arrives | Check Vercel → Logs for `/api/send-sms`; check SMS balance; check the 3 env vars and redeploy |
| "এই কাজের অনুমতি নেই" in admin | Your profile isn't admin yet (Part 6) |
| Admin page asks for a username/password popup | That's the optional `ADMIN_USERS` lock. Remove the variable if you don't want it |
| Prices show `[দাম]` | Set them in Admin → সার্ভিস ও দাম |

---

## আপডেট: ফোন + পাসওয়ার্ড লগইন, ফেস ভেরিফিকেশন

1. Supabase → SQL Editor-এ `supabase/migration-2-login.sql`-এর লেখা পেস্ট করে **Run** চাপুন (একবারই)। এটা না করলে সাইন আপ ফর্ম জমা হবে না।
2. Supabase → Authentication → Providers → **Phone**: Enable থাকতে হবে এবং **Enable phone confirmations** চালু রাখুন।
3. Authentication → Sign In / Providers-এর পাসওয়ার্ড সেটিংসে ন্যূনতম দৈর্ঘ্য ৬ বা তার কম রাখুন (ফর্মে ৬ অক্ষর চাওয়া হয়)।
4. আগে যারা OTP দিয়ে অ্যাকাউন্ট খুলেছিলেন (আপনার অ্যাডমিন অ্যাকাউন্টসহ) তাদের পাসওয়ার্ড নেই। লগইন পেজে নম্বর লিখে "পাসওয়ার্ড ভুলে গেছেন বা সেট করেননি?" চাপলে OTP দিয়ে নতুন পাসওয়ার্ড সেট করা যাবে।
5. ক্যামেরা শুধু `https://` সাইটে (Vercel) বা `localhost`-এ চলে।

---

## আপডেট ২: এক পাতার সাইন আপ, সার্ভিস বিবরণ, লাইভ ট্র্যাকিং

Supabase → SQL Editor-এ এই ফাইলগুলোর লেখা পরপর একবার করে **Run** করুন (আগেরটা করে থাকলে আবার লাগবে না):

1. `supabase/migration-2-login.sql` (ফেস ভেরিফিকেশনের কলাম + নতুন সার্ভিস "বাসন ধোয়া")
2. `supabase/migration-3-tracking.sql` (খালার লাইভ লোকেশন ও কাস্টমারের জন্য খালার ছবি)

তারপর অ্যাডমিন প্যানেল → সার্ভিস থেকে "বাসন ধোয়া"-র দাম বসান।

**ট্র্যাকিং কীভাবে চলে:** খালা নিজের ফোনে লগইন করে "রওনা দিয়েছি" চাপলে ব্রাউজার লোকেশনের অনুমতি চায় ("Allow" দিতে হবে)। এরপর প্রতি ১০ সেকেন্ডে অবস্থান যায়। কাস্টমার নিজের অ্যাকাউন্টে খালার ছবি, ধাপ (ঠিক হয়েছে → পথে → কাজ চলছে → সম্পন্ন) ও ম্যাপ দেখেন।
সীমাবদ্ধতা: ওয়েবসাইটে খালার ফোনের স্ক্রিনে এই পেজ খোলা রাখতে হয়। ব্যাকগ্রাউন্ডে ট্র্যাকিং বা আলাদা GPS ডিভাইসের জন্য অ্যাপ লাগবে (পরের ধাপ)।

---

## আপডেট ৩: খালাদের অটো ফোন কল (০ চাপলে কাজ কনফার্ম)

**কীভাবে চলে:** কাস্টমার বুকিং করলেই ওই **এলাকার** (বুকিংয়ের এলাকা = খালার প্রোফাইলের এলাকা) যাচাইকৃত ও সক্রিয় খালাদের (সর্বোচ্চ ৫ জন, রেটিং বেশি আগে) ফোন যায়। ভয়েসে কাজের বিবরণ শুনিয়ে বলা হয়: **০ চাপলে কাজ নিবেন, ১ চাপলে না।** যে আগে ০ চাপেন তিনিই কাজ পান (বুকিং "খালা ঠিক হয়েছে" হয়ে যায়), পরে যাঁরা ০ চাপেন তাঁরা শোনেন "কাজটি অন্যজন নিয়েছেন"। কেউ ০ না চাপলে বুকিং "অপেক্ষমাণ" থাকে।

**অ্যাডমিন প্যানেল → "কল ও ট্র্যাকিং":** কাকে ফোন গেছে, কে ধরেছেন/ধরেননি/১ চেপেছেন/০ চেপে কনফার্ম করেছেন সব দেখা যায় (১০ সেকেন্ডে নিজে আপডেট হয়)। কেউ কনফার্ম না করলে লাল চিহ্ন আসে — "ফোন করুন" চেপে নিজে জেনে নিন, বা "আবার অটো কল করুন" / হাতে অ্যাসাইন করুন। কাজ শুরু হলে খালার লাইভ অবস্থান (কত আগে আপডেট হয়েছে + ম্যাপ লিংক) এখানেই দেখা যায়।

**সেটআপ (একবার):**
1. Supabase → SQL Editor-এ `supabase/migration-6-calls.sql` **Run** করুন।
2. [twilio.com](https://www.twilio.com) এ অ্যাকাউন্ট খুলে একটি ফোন নম্বর নিন এবং Console → Voice → Geo permissions-এ **Bangladesh** চালু করুন।
3. Vercel → Settings → Environment Variables-এ দিন (আগের `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SITE_URL` থাকতে হবে):
   - `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN` — Twilio Console থেকে
   - `TWILIO_FROM` — আপনার Twilio নম্বর, যেমন `+14155550123`
   - `TWILIO_VOICE` — (ঐচ্ছিক) বাংলা ভয়েসের নাম, যেমন `Google.bn-IN-Standard-A`। ফোনে বাংলা ঠিকমতো না শোনা গেলে এটা বদলে দেখুন।
   - `DISPATCH_MAX_CALLS` — (ঐচ্ছিক) একবারে কতজনকে ফোন, ডিফল্ট ৫
4. Redeploy করুন, তারপর একটি টেস্ট বুকিং দিয়ে নিজের/পরিচিত খালার নম্বরে কল পরীক্ষা করুন।

**খেয়াল রাখুন:** খালার প্রোফাইলে ফোন নম্বর ও এলাকা থাকতে হবে, এলাকার বানান বুকিংয়ের এলাকার সাথে মিলতে হবে। কোনো বুকিংয়ে ঠিক ওই এলাকায় খালা না থাকলে অ্যাডমিন প্যানেলে সেটা দেখাবে এবং হাতে অ্যাসাইন করতে হবে।
