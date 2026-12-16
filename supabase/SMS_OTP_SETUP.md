# Mobile OTP login (SMS) — Supabase setup

The app logs customers in with **10-digit mobile → 4-digit SMS OTP** (Blinkit
style). No password, no email. Each customer also gets a unique 4-digit
**delivery PIN** (shown on Profile and Order tracking).

Pieces already in the repo:

| Piece | Path |
| --- | --- |
| SQL (tables, `delivery_pin`, `ensure_my_delivery_pin()`) | `supabase/phone_otp_login.sql` |
| Edge function: send OTP | `supabase/functions/request-otp/index.ts` |
| Edge function: verify OTP + create session | `supabase/functions/verify-otp/index.ts` |

No DLT **entity id** or **template id** is required — only the API URL, key,
sender id, type and message text below.

---

## 1. Run the SQL

1. Open **Supabase Dashboard → SQL Editor → New query**.
2. Paste the full contents of `supabase/phone_otp_login.sql`.
3. Click **Run**.

This creates `public.login_otps`, adds `profiles.delivery_pin` (unique index),
updates the profile guard/trigger functions, and creates
`public.ensure_my_delivery_pin()` (granted to `authenticated`).

Verify:

```sql
select to_regclass('public.login_otps');
select column_name from information_schema.columns
where table_schema = 'public' and table_name = 'profiles'
  and column_name = 'delivery_pin';
```

## 2. Set Edge Function secrets

**Dashboard:** Project Settings → **Edge Functions** → **Secrets** → add each
key below.

**CLI (alternative):**

```bash
supabase secrets set \
  SMS_API_URL="https://YOUR-SMS-PROVIDER/api/endpoint" \
  SMS_API_KEY="YOUR_API_KEY" \
  SMS_SENDER_ID="ESYCSS" \
  SMS_TYPE="TRANSACTIONAL" \
  SMS_MESSAGE_TEMPLATE="Your OTP is {#num#}. Please do not share it with anyone. Thank you, Easycloud Software Solutions." \
  --project-ref kmiuxdaaznmzdbhmrmmh
```

| Secret | Value |
| --- | --- |
| `SMS_API_URL` | SMS gateway endpoint (the "Working API URL" from your provider panel). |
| `SMS_API_KEY` | API key from the provider panel (sent as `apikey` header). |
| `SMS_SENDER_ID` | `ESYCSS` |
| `SMS_TYPE` | `TRANSACTIONAL` |
| `SMS_MESSAGE_TEMPLATE` | Approved SMS text. Use `{#num#}` **or** `{otp}` where the 4 digits go. |

Notes:

- `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are
  injected automatically — do **not** set them.
- The message text must match your approved template exactly, with the OTP
  placeholder replacing the variable.
- Phone numbers are sent to the gateway as `91XXXXXXXXXX`.
- If `SMS_API_URL` is a GET-style URL containing `to=`, `text=`,
  `message=` etc., those query params are filled in automatically; otherwise
  the function POSTs JSON `{ sender, to, text, type }` with the `apikey` header.

## 3. Deploy the functions

```bash
cd /path/to/sheetal_icecream

supabase login
supabase functions deploy request-otp --project-ref kmiuxdaaznmzdbhmrmmh
supabase functions deploy verify-otp  --project-ref kmiuxdaaznmzdbhmrmmh
```

Both are called from the app by a client with the anon key, so keep the default
JWT verification on (the Flutter app sends the anon key automatically).

## 4. Supabase Auth settings

- **Authentication → Providers → Email:** leave Email enabled. Accounts are
  created server-side as `<phone>@phone.sheetal.app` with the email already
  confirmed, so "Confirm email" does not block login.
- Password reset / recovery redirect URLs are no longer used by the app.

## 5. Test

1. Launch the app → Profile → **Login with mobile**.
2. Enter a 10-digit number → **Send OTP** → SMS with a 4-digit code arrives.
3. Enter the OTP → session opens. Profile now shows the **Delivery PIN**.
4. Place an order → Order tracking shows the PIN banner and card.

Limits (built into `request-otp` / `verify-otp`): OTP valid 5 minutes,
30 s resend cooldown, max 5 OTPs per hour per number, max 5 wrong attempts per
OTP.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| "SMS_API_URL secret is missing." | Secret not set / functions not redeployed after setting. |
| "SMS send failed (401/403)" | Wrong `SMS_API_KEY`. |
| SMS not delivered, API returns OK | Sender id / message text not matching the approved template. |
| "OTP expired" immediately | Device clock is fine; request a new OTP (5 min validity). |
| Delivery PIN missing | Re-run `phone_otp_login.sql`; confirm `ensure_my_delivery_pin()` exists. |

View function logs: Dashboard → Edge Functions → `request-otp` / `verify-otp` →
**Logs**.
