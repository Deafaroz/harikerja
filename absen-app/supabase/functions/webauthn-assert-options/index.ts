import { createClient } from "npm:@supabase/supabase-js@2";
import { generateAuthenticationOptions } from "npm:@simplewebauthn/server@14";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function fail(message: string, status = 400, code?: string) {
  return json({ status: "error", message, code: code ?? String(status) }, status);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return fail("Belum masuk.", 401);

  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) return fail("Sesi tidak valid.", 401);

  const { data: emp, error: empErr } = await admin
    .from("employees")
    .select("id, company_id, is_active")
    .eq("user_id", userData.user.id)
    .maybeSingle();
  if (empErr || !emp) return fail("Data karyawan tidak ditemukan.", 404);
  if (!emp.is_active) return fail("Akun karyawan tidak aktif.", 403);

  const origin = req.headers.get("Origin") || req.headers.get("origin") || "";
  if (!origin) return fail("Origin tidak diketahui.", 400);
  let rpID: string;
  try { rpID = new URL(origin).hostname; } catch { return fail("Origin tidak valid.", 400); }

  const { data: creds, error: credErr } = await admin
    .from("webauthn_credentials")
    .select("credential_id, transports")
    .eq("employee_id", emp.id)
    .is("revoked_at", null);
  if (credErr) {
    console.error("credential read", credErr);
    return fail("Gagal membaca data perangkat.", 500);
  }
  if (!creds || creds.length === 0) {
    return fail("Sidik jari belum terdaftar. Daftarkan dulu di halaman Profil.", 400, "45004");
  }

  const options = await generateAuthenticationOptions({
    rpID,
    timeout: 60000,
    userVerification: "required",
    allowCredentials: creds.map((c) => ({
      id: c.credential_id,
      transports: c.transports ?? undefined,
    })),
  });

  const expiresAt = new Date(Date.now() + 5 * 60 * 1000).toISOString();
  const { error: insErr } = await admin.from("webauthn_challenges").insert({
    company_id: emp.company_id,
    employee_id: emp.id,
    challenge: options.challenge,
    origin,
    rp_id: rpID,
    expires_at: expiresAt,
  });
  if (insErr) {
    console.error("challenge insert", insErr);
    return fail("Gagal menyiapkan tantangan.", 500);
  }

  return json({ status: "ok", options });
});
