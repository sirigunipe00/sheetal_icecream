# Razorpay (Blinkit-style prepaid) setup

**Never put Razorpay secrets in Flutter / `.env`.**  
Only Edge Function secrets hold `RAZORPAY_KEY_ID` + `RAZORPAY_KEY_SECRET`.

## 1) SQL

Run in Supabase SQL editor:

- `supabase/razorpay_payments.sql`

## 2) Secrets

```bash
supabase secrets set RAZORPAY_KEY_ID=rzp_test_YOUR_KEY_ID
supabase secrets set RAZORPAY_KEY_SECRET=YOUR_KEY_SECRET
```

(Dashboard → Project Settings → Edge Functions → Secrets also works.)

## 3) Deploy functions

```bash
supabase functions deploy create-razorpay-order
supabase functions deploy verify-razorpay-payment
supabase functions deploy refund-razorpay-payment
```

## 4) Refunds (cancel before delivered)

Run in SQL editor (in order):

1. `supabase/order_refunds.sql`
2. `supabase/order_refunds_cancel_hooks.sql`

Then deploy `refund-razorpay-payment`.

**Rule:** once an order is `cancelled`, cancel is a no-op (never cancel twice).  
If `payment_status` was `paid`, it becomes `refund_pending` and the Edge Function refunds the original Razorpay payment (same UPI/card).

Optional cron / manual sweeper (service role or `REFUND_HOOK_SECRET`):

```bash
curl -X POST "$SUPABASE_URL/functions/v1/refund-razorpay-payment" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H "Content-Type: application/json" \
  -d '{"process_pending":true,"limit":20}'
```

## 5) App flow

1. Customer chooses **Pay online**
2. App creates DB order with `payment_status=pending` (drivers **not** notified yet)
3. Edge `create-razorpay-order` returns `key_id` + Razorpay `order_id` (secret stays server-side)
4. Razorpay checkout opens
5. Success → `verify-razorpay-payment` → `payment_status=paid` + notify drivers  
   Failure / dismiss → `payment_status=failed` + order `cancelled` (customer can reorder)
6. Any pre-delivery cancel → `finalize_order_cancellation` → `refund-razorpay-payment` → money back to original method
