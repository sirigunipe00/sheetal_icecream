// Verifies login OTP, creates/finds the customer, issues a session,
// and assigns a unique 4-digit delivery_pin on first login.
//
// Deploy:
//   supabase functions deploy verify-otp --project-ref kmiuxdaaznmzdbhmrmmh

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const MAX_ATTEMPTS = 5;

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function normalizePhone(raw: string): string | null {
  const digits = raw.replace(/\D/g, "");
  let ten = digits;
  if (ten.length === 12 && ten.startsWith("91")) ten = ten.slice(2);
  if (ten.length === 11 && ten.startsWith("0")) ten = ten.slice(1);
  if (!/^[6-9]\d{9}$/.test(ten)) return null;
  return ten;
}

function syntheticEmail(phone10: string): string {
  return `${phone10}@phone.sheetal.app`;
}

async function sha256Hex(value: string): Promise<string> {
  const data = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function randomPin4(): string {
  const n = crypto.getRandomValues(new Uint32Array(1))[0] % 9000;
  return (1000 + n).toString();
}

async function allocateDeliveryPin(
  admin: ReturnType<typeof createClient>,
): Promise<string> {
  for (let i = 0; i < 40; i++) {
    const pin = randomPin4();
    const { data } = await admin
      .from("profiles")
      .select("id")
      .eq("delivery_pin", pin)
      .maybeSingle();
    if (!data) return pin;
  }
  throw new Error("Could not allocate a unique delivery code. Try again.");
}

async function findUserIdByPhone(
  admin: ReturnType<typeof createClient>,
  phone10: string,
  email: string,
): Promise<string | null> {
  const e164 = `+91${phone10}`;

  const { data: byProfile } = await admin
    .from("profiles")
    .select("id")
    .eq("phone", phone10)
    .maybeSingle();
  if (byProfile?.id) return String(byProfile.id);

  const { data: byE164 } = await admin
    .from("profiles")
    .select("id")
    .eq("phone", e164)
    .maybeSingle();
  if (byE164?.id) return String(byE164.id);

  for (let page = 1; page <= 10; page++) {
    const listed = await admin.auth.admin.listUsers({ page, perPage: 200 });
    const users = listed.data?.users ?? [];
    for (const u of users) {
      const metaPhone = String(u.user_metadata?.phone ?? "").replace(/\D/g, "");
      const tenMeta = metaPhone.length >= 10 ? metaPhone.slice(-10) : metaPhone;
      if ((u.email ?? "").toLowerCase() === email || tenMeta === phone10) {
        return u.id;
      }
    }
    if (users.length < 200) break;
  }
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey);
    const anon = createClient(supabaseUrl, anonKey);

    const body = await req.json().catch(() => ({}));
    const phone10 = normalizePhone(String(body.phone ?? ""));
    const otp = String(body.otp ?? "").replace(/\D/g, "");
    if (!phone10) {
      return json({ error: "Enter a valid 10-digit mobile number." }, 400);
    }
    if (!/^\d{4}$/.test(otp)) {
      return json({ error: "Enter the 4-digit OTP from SMS." }, 400);
    }

    const { data: rows, error: otpErr } = await admin
      .from("login_otps")
      .select("id, otp_hash, attempts, expires_at, consumed_at")
      .eq("phone", phone10)
      .is("consumed_at", null)
      .order("created_at", { ascending: false })
      .limit(1);
    if (otpErr) return json({ error: otpErr.message }, 500);
    const row = rows?.[0];
    if (!row) {
      return json({ error: "OTP expired. Please request a new one." }, 400);
    }
    if (new Date(row.expires_at).getTime() < Date.now()) {
      return json({ error: "OTP expired. Please request a new one." }, 400);
    }
    if ((row.attempts ?? 0) >= MAX_ATTEMPTS) {
      return json(
        { error: "Too many incorrect attempts. Request a new OTP." },
        400,
      );
    }

    const expected = await sha256Hex(`${phone10}:${otp}`);
    if (expected !== row.otp_hash) {
      await admin
        .from("login_otps")
        .update({ attempts: (row.attempts ?? 0) + 1 })
        .eq("id", row.id);
      return json({ error: "Incorrect OTP. Please try again." }, 400);
    }

    await admin
      .from("login_otps")
      .update({ consumed_at: new Date().toISOString() })
      .eq("id", row.id);

    const email = syntheticEmail(phone10);
    const e164 = `+91${phone10}`;
    let userId = await findUserIdByPhone(admin, phone10, email);
    let isNewUser = false;

    if (!userId) {
      isNewUser = true;
      const created = await admin.auth.admin.createUser({
        email,
        email_confirm: true,
        user_metadata: {
          phone: phone10,
          phone_e164: e164,
          role: "customer",
        },
      });
      if (created.error || !created.data.user?.id) {
        return json(
          { error: created.error?.message ?? "Could not create account." },
          400,
        );
      }
      userId = created.data.user.id;
    } else {
      await admin.auth.admin.updateUserById(userId, {
        email,
        email_confirm: true,
        user_metadata: {
          phone: phone10,
          phone_e164: e164,
          role: "customer",
        },
      });
    }

    const { data: profile } = await admin
      .from("profiles")
      .select("id, delivery_pin, phone, full_name")
      .eq("id", userId)
      .maybeSingle();

    let deliveryPin = profile?.delivery_pin
      ? String(profile.delivery_pin)
      : null;
    if (!deliveryPin) {
      deliveryPin = await allocateDeliveryPin(admin);
    }

    await admin.from("profiles").upsert(
      {
        id: userId,
        phone: phone10,
        email,
        delivery_pin: deliveryPin,
        updated_at: new Date().toISOString(),
      },
      { onConflict: "id" },
    );

    const link = await admin.auth.admin.generateLink({
      type: "magiclink",
      email,
    });
    if (link.error || !link.data?.properties?.hashed_token) {
      return json(
        { error: link.error?.message ?? "Could not start session." },
        500,
      );
    }

    const verified = await anon.auth.verifyOtp({
      type: "email",
      token_hash: link.data.properties.hashed_token,
    });
    if (verified.error || !verified.data.session) {
      return json(
        { error: verified.error?.message ?? "Could not create session." },
        500,
      );
    }

    const session = verified.data.session;
    return json({
      ok: true,
      is_new_user: isNewUser,
      delivery_pin: deliveryPin,
      phone: phone10,
      access_token: session.access_token,
      refresh_token: session.refresh_token,
      expires_in: session.expires_in,
      user_id: userId,
    });
  } catch (err) {
    return json({ error: String((err as Error)?.message ?? err) }, 500);
  }
});
