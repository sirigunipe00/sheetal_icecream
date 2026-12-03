// Initiates a Razorpay refund for a cancelled paid order.
// Idempotent: safe to call multiple times for the same order.
//
// Deploy:
//   supabase functions deploy refund-razorpay-payment
//
// Secrets: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET
// Optional: REFUND_HOOK_SECRET (for DB/cron callers without a user JWT)
//
// Body:
//   { "order_id": "<uuid>" }
//   { "process_pending": true, "limit": 20 }   // service / hook only

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-sheetal-refund-key",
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
      return json(
        { error: "RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET secrets missing" },
        500,
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const hookSecret = Deno.env.get("REFUND_HOOK_SECRET") ?? "";

    const authHeader = req.headers.get("Authorization") ?? "";
    const hookHeader = req.headers.get("x-sheetal-refund-key") ?? "";
    const isServiceAuth = authHeader === `Bearer ${serviceKey}`;
    const isHookAuth = hookSecret.length > 0 && hookHeader === hookSecret;

    const body = await req.json().catch(() => ({}));
    const processPending = body.process_pending === true;
    const orderId = String(body.order_id ?? "").trim();
    const limit = Math.min(Math.max(Number(body.limit) || 20, 1), 100);

    const admin = createClient(supabaseUrl, serviceKey);
    const authBasic = btoa(`${keyId}:${keySecret}`);

    let callerUserId: string | null = null;
    if (!isServiceAuth && !isHookAuth) {
      const userClient = createClient(supabaseUrl, anonKey, {
        global: { headers: { Authorization: authHeader } },
      });
      const {
        data: { user },
        error: authErr,
      } = await userClient.auth.getUser();
      if (authErr || !user) return json({ error: "Unauthorized" }, 401);
      callerUserId = user.id;
    }

    if (processPending) {
      if (!isServiceAuth && !isHookAuth) {
        return json({ error: "process_pending requires service/hook auth" }, 403);
      }
      const { data: rows, error } = await admin.rpc("list_orders_needing_refund", {
        p_limit: limit,
      });
      if (error) return json({ error: error.message }, 500);
      const list = Array.isArray(rows) ? rows : [];
      const results = [];
      for (const row of list) {
        results.push(await refundOne(admin, authBasic, row));
      }
      return json({ ok: true, processed: results.length, results });
    }

    if (!orderId) return json({ error: "order_id required" }, 400);

    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select(
        "id, user_id, status, payment_status, payment_method, total, razorpay_payment_id, razorpay_refund_id, refunded_at, refund_error",
      )
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ error: orderErr.message }, 500);
    if (!order) return json({ error: "Order not found" }, 404);

    if (callerUserId && String(order.user_id) !== callerUserId) {
      return json({ error: "Not your order" }, 403);
    }

    const result = await refundOne(admin, authBasic, order);
    return json(result, result.ok ? 200 : 400);
  } catch (e) {
    console.error("refund-razorpay-payment", e);
    return json({ error: String(e) }, 500);
  }
});

type OrderRow = Record<string, unknown>;

async function refundOne(
  admin: ReturnType<typeof createClient>,
  authBasic: string,
  order: OrderRow,
) {
  const orderId = String(order.id ?? "");
  const status = String(order.status ?? "").toLowerCase();
  let paymentStatus = String(order.payment_status ?? "").toLowerCase();
  const paymentId = String(order.razorpay_payment_id ?? "").trim();
  const existingRefundId = String(order.razorpay_refund_id ?? "").trim();
  const totalRupees = Number(order.total ?? 0);

  if (existingRefundId || paymentStatus === "refunded") {
    return {
      ok: true,
      already: true,
      order_id: orderId,
      payment_status: "refunded",
      razorpay_refund_id: existingRefundId || order.razorpay_refund_id,
    };
  }

  if (status !== "cancelled") {
    return {
      ok: false,
      order_id: orderId,
      error: "Order is not cancelled",
      payment_status: paymentStatus,
    };
  }

  if (!paymentId) {
    return {
      ok: false,
      order_id: orderId,
      error: "No razorpay_payment_id on order",
      payment_status: paymentStatus,
    };
  }

  // Queue unpaid/failed cancels are not refundable.
  if (!["paid", "refund_pending", "refund_failed"].includes(paymentStatus)) {
    return {
      ok: true,
      skipped: true,
      order_id: orderId,
      payment_status: paymentStatus,
      message: "Nothing to refund",
    };
  }

  // Ensure DB shows refund_pending while we talk to Razorpay.
  if (paymentStatus === "paid" || paymentStatus === "refund_failed") {
    await admin.rpc("mark_order_refund_result", {
      p_order_id: orderId,
      p_status: "refund_pending",
      p_razorpay_refund_id: null,
      p_error: null,
    });
    paymentStatus = "refund_pending";
  }

  // Reconcile: payment may already be fully refunded on Razorpay.
  const payment = await fetchPayment(authBasic, paymentId);
  if (payment) {
    const amount = Number(payment.amount ?? 0);
    const amountRefunded = Number(payment.amount_refunded ?? 0);
    const pStatus = String(payment.status ?? "");
    if (
      pStatus === "refunded" ||
      (amount > 0 && amountRefunded >= amount)
    ) {
      const refundId =
        String((payment as { id?: string }).id ?? "") ||
        (await latestRefundId(authBasic, paymentId)) ||
        `reconciled_${paymentId}`;
      await admin.rpc("mark_order_refund_result", {
        p_order_id: orderId,
        p_status: "refunded",
        p_razorpay_refund_id: refundId,
        p_error: null,
      });
      return {
        ok: true,
        reconciled: true,
        order_id: orderId,
        payment_status: "refunded",
        razorpay_refund_id: refundId,
      };
    }
  }

  const amountPaise = Math.round(totalRupees * 100);
  if (!Number.isFinite(amountPaise) || amountPaise <= 0) {
    await admin.rpc("mark_order_refund_result", {
      p_order_id: orderId,
      p_status: "refund_failed",
      p_error: "Invalid order total for refund",
    });
    return {
      ok: false,
      order_id: orderId,
      error: "Invalid order total",
      payment_status: "refund_failed",
    };
  }

  const refundRes = await fetch(
    `https://api.razorpay.com/v1/payments/${paymentId}/refund`,
    {
      method: "POST",
      headers: {
        Authorization: `Basic ${authBasic}`,
        "Content-Type": "application/json",
        "X-Razorpay-Idempotency-Key": `sheetal-refund-${orderId}`,
      },
      body: JSON.stringify({
        amount: amountPaise,
        notes: {
          sheetal_order_id: orderId,
          reason: "order_cancelled",
        },
      }),
    },
  );

  const refundBody = await refundRes.json().catch(() => ({}));
  if (!refundRes.ok) {
    const errMsg = String(
      refundBody?.error?.description ??
        refundBody?.error?.reason ??
        refundBody?.message ??
        `Razorpay refund failed (${refundRes.status})`,
    );
    // Idempotent: already refunded
    if (
      /already.*refund/i.test(errMsg) ||
      /fully refunded/i.test(errMsg) ||
      refundRes.status === 400 && /refunded/i.test(JSON.stringify(refundBody))
    ) {
      const refundId =
        (await latestRefundId(authBasic, paymentId)) ||
        `existing_${paymentId}`;
      await admin.rpc("mark_order_refund_result", {
        p_order_id: orderId,
        p_status: "refunded",
        p_razorpay_refund_id: refundId,
        p_error: null,
      });
      return {
        ok: true,
        already: true,
        order_id: orderId,
        payment_status: "refunded",
        razorpay_refund_id: refundId,
      };
    }

    console.error("razorpay refund failed", refundBody);
    await admin.rpc("mark_order_refund_result", {
      p_order_id: orderId,
      p_status: "refund_failed",
      p_error: errMsg,
    });
    return {
      ok: false,
      order_id: orderId,
      error: errMsg,
      payment_status: "refund_failed",
    };
  }

  const refundId = String(refundBody.id ?? "").trim();
  const refundStatus = String(refundBody.status ?? "").toLowerCase();
  // Razorpay may return processed | pending. Both mean refund initiated.
  const finalStatus =
    refundStatus === "failed" ? "refund_failed" : "refunded";

  await admin.rpc("mark_order_refund_result", {
    p_order_id: orderId,
    p_status: finalStatus,
    p_razorpay_refund_id: refundId || null,
    p_error: finalStatus === "refund_failed" ? "Razorpay refund failed" : null,
  });

  return {
    ok: finalStatus === "refunded",
    order_id: orderId,
    payment_status: finalStatus,
    razorpay_refund_id: refundId,
    razorpay_status: refundStatus,
  };
}

async function fetchPayment(authBasic: string, paymentId: string) {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/${paymentId}`,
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

async function latestRefundId(authBasic: string, paymentId: string) {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/${paymentId}/refunds?count=1`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const body = await res.json().catch(() => ({}));
    if (!res.ok) return null;
    const items = Array.isArray(body?.items) ? body.items : [];
    if (items.length === 0) return null;
    return String(items[0]?.id ?? "") || null;
  } catch {
    return null;
  }
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
