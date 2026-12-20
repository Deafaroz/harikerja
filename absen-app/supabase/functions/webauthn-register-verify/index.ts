import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyRegistrationResponse } from "npm:@simplewebauthn/server@14";
import { corsHeaders, fail, json } from "../_shared/http.ts";

function toHex(buf: Uint8Array): string {
  return "\\x" + Array.from(buf).map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return fail("Isi permintaan tidak valid.", 400); }

  const response = body.response as Record<string, unknown> | undefined;
  if (!response) return fail("Respons pendaftaran tidak ada.", 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) return fail("Belum masuk.", 401);

  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) return fail("Sesi tidak valid.", 401);
  const user = userData.user;

  const { data: emp, error: empErr } = await admin
    .from("employees")
    .select("id, company_id, is_active")
    .eq("user_id", user.id)
    .maybeSingle();
  if (empErr || !emp) return fail("Data karyawan tidak ditemukan.", 404);
  if (!emp.is_active) return fail("Akun karyawan tidak aktif.", 403);

  // Find latest unused, unexpired challenge
  const now = new Date().toISOString();
  const { data: challenges, error: chErr } = await admin
    .from("webauthn_challenges")
    .select("id, challenge, origin, rp_id, expires_at")
    .eq("employee_id", emp.id)
    .is("used_at", null)
    .gt("expires_at", now)
    .order("created_at", { ascending: false })
    .limit(1);
  if (chErr) { console.error("challenge read", chErr); return fail("Gagal membaca tantangan.", 500); }
  if (!challenges || challenges.length === 0) return fail("Tantangan tidak ditemukan atau sudah kedaluwarsa.", 400, "45006");
  const ch = challenges[0];

  const rpID = ch.rp_id;

  // Android WebView (WEB_AUTHENTICATION_SUPPORT_FOR_APP) menandai origin sebagai
  // android:apk-key-hash:<base64url SHA-256 sertifikat penandatangan>, bukan origin web.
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
    verification = await verifyRegistrationResponse({
      response: response as any,
      expectedChallenge: ch.challenge,
      expectedOrigin: origin,
      expectedRPID: rpID,
    });
  } catch (e) {
    console.error("verifyRegistrationResponse", e);
    return fail("Verifikasi sidik jari gagal. Coba lagi. (" + ((e && e.message) || "") + ")", 400);
  }

  if (!verification.verified || !verification.registrationInfo) {
    return fail("Sidik jari tidak terverifikasi.", 400);
  }

  const info = verification.registrationInfo;
  const credential = (info as any).credential ?? {};
  const credentialID: string = credential.id ?? (info as any).credentialID;
  const credentialPublicKey: Uint8Array = credential.publicKey ?? (info as any).credentialPublicKey;
  const counter: number = credential.counter ?? (info as any).counter ?? 0;
  const aaguid: string | undefined = (info as any).aaguid;

  // transports from response
  const transports = Array.isArray((response as any).response?.transports)
    ? (response as any).response.transports
    : null;

  // Mark challenge used
  await admin.from("webauthn_challenges").update({ used_at: new Date().toISOString() }).eq("id", ch.id);

  const { error: insErr } = await admin.from("webauthn_credentials").insert({
    company_id: emp.company_id,
    employee_id: emp.id,
    credential_id: credentialID,
    public_key: toHex(credentialPublicKey),
    sign_count: counter,
    transports: transports,
    aaguid: aaguid || null,
    device_label: null,
  });
  if (insErr) {
    console.error("credential insert", insErr);
    return fail("Gagal menyimpan sidik jari.", 500);
  }

  return json({ status: "ok" });
});
