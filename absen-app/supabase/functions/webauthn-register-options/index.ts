import { createClient } from "npm:@supabase/supabase-js@2";
import { generateRegistrationOptions } from "npm:@simplewebauthn/server@14";
import { corsHeaders, fail, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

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
    .select("id, company_id, full_name, email, is_active")
    .eq("user_id", user.id)
    .maybeSingle();
  if (empErr || !emp) return fail("Data karyawan tidak ditemukan.", 404);
  if (!emp.is_active) return fail("Akun karyawan tidak aktif.", 403);

  const origin = req.headers.get("Origin") || req.headers.get("origin") || "";
  if (!origin) return fail("Origin tidak diketahui.", 400);
  let originUrl: URL;
  try { originUrl = new URL(origin); } catch { return fail("Origin tidak valid.", 400); }
  const rpID = originUrl.hostname;

  const challenge = crypto.randomUUID().replace(/-/g, "") + crypto.randomUUID().replace(/-/g, "");
  // Use library to generate proper options, then override challenge with our stored one? 
  // We'll let library generate challenge and store that.
  const options = await generateRegistrationOptions({
    rpName: "Absen",
    rpID,
    userID: new TextEncoder().encode(emp.id),
    userName: emp.email || user.email || emp.id,
    userDisplayName: emp.full_name || "Karyawan",
    timeout: 60000,
    attestationType: "none",
    authenticatorSelection: {
      authenticatorAttachment: "platform",
      residentKey: "preferred",
      userVerification: "required",
    },
    supportedAlgorithmIDs: [-7, -257],
  });

  // Store challenge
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
