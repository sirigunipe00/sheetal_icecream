// Admin-only Edge Function: creates (or resets) a Store App login in Supabase
// Auth and links it to a warehouse in public.store_accounts.
//
// Deploy:
//   supabase functions deploy create-store-login --project-ref kmiuxdaaznmzdbhmrmmh

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (req.method !== "POST") {
    return json({ error: "POST only" }, 405);
  }

  try {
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

    const admin = createClient(supabaseUrl, serviceKey);

    // Only Sheetal admins may provision store logins.
    const { data: profile, error: profErr } = await admin
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .maybeSingle();
    if (profErr) return json({ error: profErr.message }, 500);
    if (String(profile?.role ?? "").toLowerCase() !== "admin") {
      return json({ error: "Only admins can create store logins." }, 403);
    }

    const body = await req.json().catch(() => ({}));
    const warehouseId = String(body.warehouse_id ?? "").trim();
    const email = String(body.email ?? "").trim().toLowerCase();
    const password = String(body.password ?? "");
    const fullName = String(body.full_name ?? "").trim() || "Store Manager";
    const phone = String(body.phone ?? "").trim() || null;

    if (!warehouseId) return json({ error: "warehouse_id is required." }, 400);
    if (!email.includes("@")) {
      return json({ error: "Enter a valid store login email." }, 400);
    }
    if (password.length < 6) {
      return json(
        { error: "Store password must be at least 6 characters." },
        400,
      );
    }

    const { data: wh, error: whErr } = await admin
      .from("warehouses")
      .select("id, code, name")
      .eq("id", warehouseId)
      .maybeSingle();
    if (whErr) return json({ error: whErr.message }, 500);
    if (!wh) return json({ error: "Store not found." }, 404);

    // Create new auth user, or update password if email already exists.
    let storeUserId = "";
    const created = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: {
        role: "store",
        full_name: fullName,
        phone,
        warehouse_id: warehouseId,
      },
    });

    if (created.data?.user?.id) {
      storeUserId = created.data.user.id;
    } else {
      const msg = created.error?.message?.toLowerCase() ?? "";
      if (msg.includes("already") || msg.includes("exists")) {
        // Look up existing user by email in store_accounts or auth admin list.
        const { data: existingAcc } = await admin
          .from("store_accounts")
          .select("id")
          .ilike("email", email)
          .maybeSingle();
        if (existingAcc?.id) {
          storeUserId = String(existingAcc.id);
        } else {
          const listed = await admin.auth.admin.listUsers({
            page: 1,
            perPage: 1000,
          });
          const match = listed.data?.users?.find(
            (u) => (u.email ?? "").toLowerCase() === email,
          );
          if (match?.id) storeUserId = match.id;
        }
        if (!storeUserId) {
          return json(
            { error: created.error?.message ?? "Email already exists." },
            400,
          );
        }
        const updated = await admin.auth.admin.updateUserById(storeUserId, {
          password,
          email_confirm: true,
          user_metadata: {
            role: "store",
            full_name: fullName,
            phone,
            warehouse_id: warehouseId,
          },
        });
        if (updated.error) {
          return json({ error: updated.error.message }, 400);
        }
      } else {
        return json(
          { error: created.error?.message ?? "Could not create store login." },
          400,
        );
      }
    }

    const { error: accErr } = await admin.from("store_accounts").upsert(
      {
        id: storeUserId,
        warehouse_id: warehouseId,
        full_name: fullName,
        phone,
        email,
        is_active: true,
        updated_at: new Date().toISOString(),
      },
      { onConflict: "id" },
    );
    if (accErr) return json({ error: accErr.message }, 500);

    await admin
      .from("warehouses")
      .update({ email, updated_at: new Date().toISOString() })
      .eq("id", warehouseId);

    return json({
      ok: true,
      user_id: storeUserId,
      email,
      warehouse_id: warehouseId,
      warehouse_code: wh.code,
      warehouse_name: wh.name,
    });
  } catch (err) {
    return json({ error: String(err) }, 500);
  }
});
