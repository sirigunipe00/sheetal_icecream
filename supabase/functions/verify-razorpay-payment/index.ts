// Verifies Razorpay payment and updates orders.payment_status.
// On ambiguous Android "Something went wrong" callbacks, reconciles with
// Razorpay API before cancelling (payment may already be captured).
//
// Deploy:
//   supabase functions deploy verify-razorpay-payment
//
// Secrets: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (req.method !== "POST") {
    return json({ error: "POST only" }, 405);
  }

  try {
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    if (!keyId || !keySecret) {
      return json({ error: "RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET secrets missing" }, 500);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    const authHeader = req.headers.get("Authorization") ?? "";
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: authErr,
    } = await userClient.auth.getUser();
    if (authErr || !user) return json({ error: "Unauthorized" }, 401);

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.order_id ?? "").trim();
    const success = body.success === true;
    const reconcile = body.reconcile === true;
    let razorpayOrderId = String(body.razorpay_order_id ?? "").trim();
    let razorpayPaymentId = String(body.razorpay_payment_id ?? "").trim();
    const razorpaySignature = String(body.razorpay_signature ?? "").trim();
    const failReason = String(body.fail_reason ?? "payment_failed").trim();

    if (!orderId) return json({ error: "order_id required" }, 400);

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select(
        "id, user_id, payment_method, payment_status, status, razorpay_order_id, total",
      )
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ error: orderErr.message }, 500);
    if (!order) return json({ error: "Order not found" }, 404);
    if (String(order.user_id) !== user.id) {
      return json({ error: "Not your order" }, 403);
    }

    if (String(order.payment_status) === "paid") {
      return json({ ok: true, payment_status: "paid", already: true });
    }

    if (!razorpayOrderId) {
      razorpayOrderId = String(order.razorpay_order_id ?? "").trim();
    }

    const authBasic = btoa(`${keyId}:${keySecret}`);

    // ---- Client reported failure: reconcile with Razorpay before cancel ----
    if (!success) {
      // UPI capture can lag a few seconds after the SDK error dialog.
      let captured = razorpayOrderId
        ? await findCapturedPayment(authBasic, razorpayOrderId)
        : null;
      if (!captured && razorpayOrderId) {
        await sleep(1500);
        captured = await findCapturedPayment(authBasic, razorpayOrderId);
      }
      if (!captured && razorpayPaymentId) {
        const payment = await fetchPayment(authBasic, razorpayPaymentId);
        const status = String(payment?.status ?? "");
        if (status === "captured" || status === "authorized") {
          captured = {
            id: razorpayPaymentId,
            order_id: String(payment?.order_id ?? razorpayOrderId),
            status,
          };
        }
      }

      if (captured) {
        await markOrderPaid(admin, supabaseUrl, serviceKey, {
          orderId,
          razorpayOrderId: captured.order_id || razorpayOrderId,
          razorpayPaymentId: captured.id,
          razorpaySignature: razorpaySignature || null,
        });
        return json({
          ok: true,
          payment_status: "paid",
          status: "placed",
          reconciled: true,
          razorpay_payment_id: captured.id,
        });
      }

      // Soft reconcile: keep order awaiting payment so client can retry.
      // Hard cancel only when client explicitly gives up (reconcile=false).
      if (reconcile) {
        return json({
          ok: false,
          payment_status: "pending",
          needs_retry: true,
          status: order.status,
        });
      }

      await admin
        .from("orders")
        .update({
          payment_status: "failed",
          status: "cancelled",
          cancel_reason: failReason.slice(0, 120),
          updated_at: new Date().toISOString(),
        })
        .eq("id", orderId)
        .neq("payment_status", "paid");

      await admin
        .from("driver_order_alerts")
        .update({ status: "expired", responded_at: new Date().toISOString() })
        .eq("order_id", orderId)
        .eq("status", "pending");

      return json({
        ok: true,
        payment_status: "failed",
        status: "cancelled",
      });
    }

    // ---- Success path ----
    if (!razorpayOrderId || !razorpayPaymentId) {
      const captured = razorpayOrderId
        ? await findCapturedPayment(authBasic, razorpayOrderId)
        : null;
      if (captured) {
        await markOrderPaid(admin, supabaseUrl, serviceKey, {
          orderId,
          razorpayOrderId: captured.order_id || razorpayOrderId,
          razorpayPaymentId: captured.id,
          razorpaySignature: null,
        });
        return json({
          ok: true,
          payment_status: "paid",
          status: "placed",
          reconciled: true,
          razorpay_payment_id: captured.id,
        });
      }
      return json({
        ok: false,
        error: "Missing Razorpay payment fields",
        payment_status: "pending",
        needs_retry: true,
      }, 400);
    }

    const expected = order.razorpay_order_id
      ? String(order.razorpay_order_id)
      : razorpayOrderId;
    if (expected && expected !== razorpayOrderId) {
      return json({ error: "Razorpay order mismatch" }, 400);
    }

    let signatureOk = false;
    if (razorpaySignature) {
      const payload = `${razorpayOrderId}|${razorpayPaymentId}`;
      signatureOk = await verifyHmacSha256(payload, keySecret, razorpaySignature);
    }

    if (!signatureOk) {
      // Fallback: confirm capture directly from Razorpay (handles empty/missing SDK signature).
      let payment = await fetchPayment(authBasic, razorpayPaymentId);
      let status = String(payment?.status ?? "");
      let payOrderId = String(payment?.order_id ?? "");
      let captured =
        (status === "captured" || status === "authorized") &&
        (!expected || payOrderId === expected || payOrderId === razorpayOrderId);

      if (!captured) {
        await sleep(1500);
        payment = await fetchPayment(authBasic, razorpayPaymentId);
        status = String(payment?.status ?? "");
        payOrderId = String(payment?.order_id ?? "");
        captured =
          (status === "captured" || status === "authorized") &&
          (!expected || payOrderId === expected || payOrderId === razorpayOrderId);
      }

      if (!captured) {
        const listed = await findCapturedPayment(authBasic, razorpayOrderId);
        if (listed) {
          await markOrderPaid(admin, supabaseUrl, serviceKey, {
            orderId,
            razorpayOrderId: listed.order_id || razorpayOrderId,
            razorpayPaymentId: listed.id,
            razorpaySignature: razorpaySignature || null,
          });
          return json({
            ok: true,
            payment_status: "paid",
            status: "placed",
            reconciled: true,
            razorpay_payment_id: listed.id,
          });
        }

        // Do NOT cancel — money may still settle; client retries.
        return json(
          {
            ok: false,
            error: "Payment not captured yet",
            payment_status: "pending",
            needs_retry: true,
          },
          409,
        );
      }
    }

    await markOrderPaid(admin, supabaseUrl, serviceKey, {
      orderId,
      razorpayOrderId,
      razorpayPaymentId,
      razorpaySignature: razorpaySignature || null,
    });

    return json({
      ok: true,
      payment_status: "paid",
      status: "placed",
      razorpay_payment_id: razorpayPaymentId,
    });
  } catch (e) {
    console.error(e);
    return json({ error: String(e) }, 500);
  }
});

async function markOrderPaid(
  admin: ReturnType<typeof createClient>,
  supabaseUrl: string,
  serviceKey: string,
  args: {
    orderId: string;
    razorpayOrderId: string;
    razorpayPaymentId: string;
    razorpaySignature: string | null;
  },
) {
  const { error: updErr } = await admin
    .from("orders")
    .update({
      payment_status: "paid",
      razorpay_order_id: args.razorpayOrderId,
      razorpay_payment_id: args.razorpayPaymentId,
      razorpay_signature: args.razorpaySignature,
      status: "placed",
      cancel_reason: null,
      updated_at: new Date().toISOString(),
    })
    .eq("id", args.orderId)
    .neq("payment_status", "paid");

  if (updErr) throw new Error(updErr.message);

  try {
    await fetch(`${supabaseUrl}/functions/v1/notify-nearby-drivers`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${serviceKey}`,
        apikey: serviceKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ order_id: args.orderId }),
    });
  } catch (e) {
    console.error("notify-nearby-drivers after pay failed", e);
  }
}

async function findCapturedPayment(
  authBasic: string,
  razorpayOrderId: string,
): Promise<{ id: string; order_id?: string; status?: string } | null> {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/orders/${encodeURIComponent(razorpayOrderId)}/payments`,
      {
        headers: { Authorization: `Basic ${authBasic}` },
      },
    );
    const body = await res.json().catch(() => ({}));
    if (!res.ok) {
      console.error("list payments failed", body);
      return null;
    }
    const items = Array.isArray(body.items) ? body.items : [];
    for (const item of items) {
      const status = String(item?.status ?? "");
      if (status === "captured" || status === "authorized") {
        return {
          id: String(item.id),
          order_id: item.order_id ? String(item.order_id) : razorpayOrderId,
          status,
        };
      }
    }
  } catch (e) {
    console.error("findCapturedPayment", e);
  }
  return null;
}

async function fetchPayment(
  authBasic: string,
  paymentId: string,
): Promise<Record<string, unknown> | null> {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const body = await res.json().catch(() => ({}));
    if (!res.ok) {
      console.error("fetch payment failed", body);
      return null;
    }
    return body as Record<string, unknown>;
  } catch (e) {
    console.error("fetchPayment", e);
    return null;
  }
}

async function verifyHmacSha256(
  payload: string,
  secret: string,
  signatureHex: string,
): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(payload),
  );
  const expected = [...new Uint8Array(sig)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return timingSafeEqual(expected, signatureHex.toLowerCase());
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let out = 0;
  for (let i = 0; i < a.length; i++) {
    out |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return out === 0;
}

function sleep(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
