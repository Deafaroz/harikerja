// Aktivasi akun karyawan dengan kode 6 angka.
// rpc_verify_invite dan rpc_activate_invite menolak panggilan dari browser,
// jadi fungsi ini memakai service_role.
//
// Dua tindakan:
// - { code } atau { action: "lookup", code }: periksa kode dan kembalikan email
//   karyawan dari data HR, supaya form email bisa terisi otomatis.
// - { code, email, password }: buat akun login dan hubungkan ke karyawan.
//
// Deploy: npx supabase functions deploy activate-account
// Rahasia otomatis tersedia: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.

import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders, fail, isEmail, json } from "../_shared/http.ts";

async function hashIp(req: Request): Promise<string | null> {
  const forwarded = req.headers.get("x-forwarded-for") ?? "";
  const ip = forwarded.split(",")[0].trim();
  if (!ip) return null;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(ip));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail("Isi permintaan tidak valid.", 400);
  }

  const action = String(body.action ?? "activate");
  const code = String(body.code ?? "").trim();
  const email = String(body.email ?? "").trim().toLowerCase();
  const password = String(body.password ?? "");
  const ipHash = typeof body.ip_hash === "string" ? body.ip_hash : await hashIp(req);

  if (!/^[0-9]{6}$/.test(code)) return fail("Kode aktivasi terdiri dari 6 angka.", 400, "45006");

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );

  // Tindakan "lookup": hanya memeriksa kode, lalu kirim email karyawan
  // yang diisi HR. Dipakai untuk mengisi form email otomatis.
  if (action === "lookup") {
    const check = await admin.rpc("rpc_verify_invite", {
      p_code: code,
      p_ip_hash: ipHash,
    });
    if (check.error) {
      console.error("rpc_verify_invite (lookup)", check.error);
      return fail("Pemeriksaan kode gagal. Coba lagi.", 500);
    }
    const found = check.data as Record<string, unknown> | null;
    if (!found || found.status !== "ok") {
      return fail(String(found?.message ?? "Kode aktivasi tidak cocok atau sudah dipakai."), 400,
        String(found?.code ?? "45006"));
    }
    return json({
      status: "ok",
      company_name: found.company_name ?? null,
      full_name: found.full_name ?? null,
      email: found.email ?? null,
      role: found.role ?? null,
      expires_at: found.expires_at ?? null,
    });
  }

  if (!isEmail(email)) return fail("Email belum benar.", 400);
  if (password.length < 6) return fail("Kata sandi minimal 6 huruf.", 400);

  // 1. Periksa kode dan batas percobaan.
  const verify = await admin.rpc("rpc_verify_invite", {
    p_code: code,
    p_email: email,
    p_ip_hash: ipHash,
  });
  if (verify.error) {
    console.error("rpc_verify_invite", verify.error);
    return fail("Pemeriksaan kode gagal. Coba lagi.", 500);
  }

  const info = verify.data as Record<string, unknown> | null;
  if (!info || info.status !== "ok") {
    return fail(String(info?.message ?? "Kode aktivasi tidak cocok atau sudah dipakai."), 400,
      String(info?.code ?? "45006"));
  }

  // 2. Buat akun login.
  const created = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: info.full_name ?? null, company_id: info.company_id ?? null },
  });

  if (created.error || !created.data.user) {
    if (/already registered|already exists/i.test(created.error?.message ?? "")) {
      return fail("Email ini sudah punya akun. Masuk lewat halaman Masuk.", 409, "45009");
    }
    console.error("createUser", created.error);
    return fail("Akun tidak bisa dibuat. Coba lagi.", 500);
  }

  const userId = created.data.user.id;

  // 3. Hubungkan akun ke data karyawan.
  const activate = await admin.rpc("rpc_activate_invite", {
    p_code: code,
    p_user_id: userId,
    p_email: email,
  });

  if (activate.error) {
    await admin.auth.admin.deleteUser(userId);
    console.error("rpc_activate_invite", activate.error);
    return fail(activate.error.message || "Aktivasi gagal.", 400, String(activate.error.code ?? ""));
  }

  return json({
    status: "ok",
    company_name: info.company_name,
    full_name: info.full_name,
    role: info.role,
  });
});
