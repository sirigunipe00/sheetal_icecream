// Creates a Razorpay order for a Sheetal DB order.
// Keys live ONLY in Edge Function secrets — never in the Flutter app.
//
// Deploy:
//   supabase functions deploy create-razorpay-order
//
// Secrets:
//   supabase secrets set RAZORPAY_KEY_ID=rzp_test_xxx
//   supabase secrets set RAZORPAY_KEY_SECRET=xxx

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
      return json(
        { error: "RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET secrets missing" },
        500,
      );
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
    if (authErr || !user) {
      return json({ error: "Unauthorized" }, 401);
    }

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.order_id ?? "").trim();
    if (!orderId) return json({ error: "order_id required" }, 400);

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select(
        "id, order_number, user_id, total, payment_method, payment_status, customer_name, customer_phone, status",
      )
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ error: orderErr.message }, 500);
    if (!order) return json({ error: "Order not found" }, 404);
    if (String(order.user_id) !== user.id) {
      return json({ error: "Not your order" }, 403);
    }
    if (String(order.payment_method) !== "online") {
      return json({ error: "Order is not online payment" }, 400);
    }
    if (String(order.payment_status) === "paid") {
      return json({ error: "Already paid", already_paid: true }, 400);
    }
    if (String(order.status) === "cancelled") {
      return json({ error: "Order cancelled" }, 400);
    }

    const amountPaise = Math.round(Number(order.total) * 100);
    if (!Number.isFinite(amountPaise) || amountPaise < 100) {
      return json({ error: "Invalid amount (min ₹1)" }, 400);
    }

    const rpRes = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: {
        Authorization: `Basic ${btoa(`${keyId}:${keySecret}`)}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        amount: amountPaise,
        currency: "INR",
        receipt: String(order.order_number).slice(0, 40),
        notes: {
          sheetal_order_id: order.id,
          order_number: order.order_number,
          user_id: user.id,
        },
      }),
    });

    const rpBody = await rpRes.json().catch(() => ({}));
    if (!rpRes.ok) {
      console.error("Razorpay create order failed", rpBody);
      return json(
        { error: "Razorpay order create failed", details: rpBody },
        502,
      );
    }

    const razorpayOrderId = String(rpBody.id ?? "");
    await admin
      .from("orders")
      .update({
        razorpay_order_id: razorpayOrderId,
        payment_status: "pending",
        updated_at: new Date().toISOString(),
      })
      .eq("id", orderId);

    return json({
      ok: true,
      key_id: keyId,
      razorpay_order_id: razorpayOrderId,
      amount: amountPaise,
      currency: "INR",
      name: "Sheetal Ice Cream",
      description: `Order ${order.order_number}`,
      order_number: order.order_number,
      sheetal_order_id: order.id,
      prefill: {
        name: order.customer_name ?? "",
        contact: order.customer_phone ?? "",
      },
    });
  } catch (e) {
    console.error(e);
    return json({ error: String(e) }, 500);
  }
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
