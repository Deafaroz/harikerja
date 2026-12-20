import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyAuthenticationResponse } from "npm:@simplewebauthn/server@14";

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

/* public_key disimpan sebagai teks hex "\x...." (bytea). */
function hexToBytes(value: string): Uint8Array {
  const hex = value.startsWith("\\x") ? value.slice(2) : value;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

  let body: Record<string, any>;
  try { body = await req.json(); } catch { return fail("Isi permintaan tidak valid.", 400); }

  const response = body.response;
  if (!response || !response.id) return fail("Respons sidik jari tidak ada.", 400);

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

  const { data: cred, error: credErr } = await admin
    .from("webauthn_credentials")
    .select("id, credential_id, public_key, sign_count, transports")
    .eq("employee_id", emp.id)
    .eq("credential_id", response.id)
    .is("revoked_at", null)
    .maybeSingle();
  if (credErr) {
    console.error("credential read", credErr);
    return fail("Gagal membaca data perangkat.", 500);
  }
  if (!cred) return fail("Perangkat ini belum terdaftar untuk akun ini.", 400, "45004");

  const now = new Date().toISOString();
  const { data: challenges, error: chErr } = await admin
    .from("webauthn_challenges")
    .select("id, challenge, origin, rp_id")
    .eq("employee_id", emp.id)
    .is("used_at", null)
    .gt("expires_at", now)
    .order("created_at", { ascending: false })
    .limit(1);
  if (chErr) {
    console.error("challenge read", chErr);
    return fail("Gagal membaca tantangan.", 500);
  }
  if (!challenges || challenges.length === 0) {
    return fail("Tantangan tidak ditemukan atau sudah kedaluwarsa.", 400, "45006");
  }
  const ch = challenges[0];

  const androidFacetOrigin = "android:apk-key-hash:4LLviR2u1JrtxhNOrFrF1JLD03oT0i4-PzDuAHxdrJ0";
  const allowedOrigins = Array.from(new Set([
    ch.origin,
    androidFacetOrigin,
    req.headers.get("Origin") || "",
    req.headers.get("origin") || "",
  ].filter(Boolean)));
  const origin = allowedOrigins;

  let verification;
  try {
    verification = await verifyAuthenticationResponse({
      response,
      expectedChallenge: ch.challenge,
      expectedOrigin: origin,
      expectedRPID: ch.rp_id,
      credential: {
        id: cred.credential_id,
        publicKey: hexToBytes(cred.public_key),
        counter: Number(cred.sign_count ?? 0),
        transports: cred.transports ?? undefined,
      },
    } as any);
  } catch (e) {
    console.error("verifyAuthenticationResponse", e);
    return fail("Verifikasi sidik jari gagal. Coba lagi. (" + ((e && e.message) || "") + ")", 400, "45004");
  }

  if (!verification.verified) return fail("Sidik jari tidak terverifikasi.", 400, "45004");

  const newCounter = Number((verification as any).authenticationInfo?.newCounter ?? cred.sign_count ?? 0);
  await admin.from("webauthn_challenges").update({ used_at: new Date().toISOString() }).eq("id", ch.id);
  await admin
    .from("webauthn_credentials")
    .update({
      sign_count: newCounter,
      last_used_at: new Date().toISOString(),
      /* Tanda bukti: rpc_punch hanya menerima sidik jari yang baru diverifikasi. */
      assertion_expires_at: new Date(Date.now() + 2 * 60 * 1000).toISOString(),
    })
    .eq("id", cred.id);

  return json({ status: "ok", credential_id: cred.id });
});
