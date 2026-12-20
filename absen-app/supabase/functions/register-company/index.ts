// Pendaftaran perusahaan baru (tenant) beserta akun Admin Perusahaan.
// rpc_register_company menolak panggilan dari browser, jadi fungsi ini memakai
// service_role.
//
// Deploy: npx supabase functions deploy register-company

import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders, fail, isEmail, isPhone, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Metode tidak didukung.", 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail("Isi permintaan tidak valid.", 400);
  }

  const company = (body.company ?? {}) as Record<string, unknown>;
  const adminData = (body.admin ?? {}) as Record<string, unknown>;
  const password = String(body.password ?? "");
  const planCode = String(body.plan_code ?? "standard");
  const billingCycle = String(body.billing_cycle ?? "monthly");

  const email = String(adminData.email ?? "").trim().toLowerCase();

  if (!isEmail(email)) return fail("Email admin belum benar.", 400, "22023");
  if (password.length < 6) return fail("Kata sandi minimal 6 huruf.", 400);
  if (!/^[0-9]+$/.test(String(body.company ? (company.headcount ?? 0) : 0))) {
    return fail("Jumlah karyawan belum benar.", 400, "22023");
  }
  if (company.phone && !isPhone(company.phone)) return fail("Nomor WhatsApp belum benar.", 400, "22023");
  if (adminData.phone && !isPhone(adminData.phone)) return fail("Nomor WhatsApp belum benar.", 400, "22023");

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );

  // 1. Buat akun login. Email langsung dikonfirmasi; pendaftaran memakai email ini.
  const created = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: adminData.name ?? null },
  });

  if (created.error || !created.data.user) {
    if (/already registered|already exists/i.test(created.error?.message ?? "")) {
      return fail("Email ini sudah punya akun. Masuk, atau pakai email lain.", 409, "45009");
    }
    console.error("createUser", created.error);
    return fail("Akun tidak bisa dibuat. Coba lagi.", 500);
  }

  const userId = created.data.user.id;

  // 2. Buat perusahaan, karyawan admin, langganan trial, dan data awal.
  const reg = await admin.rpc("rpc_register_company", {
    p_company: {
      name: String(company.name ?? "").trim(),
      industry: String(company.industry ?? "").trim(),
      city: String(company.city ?? "").trim(),
      headcount: Number(company.headcount ?? 0),
    },
    p_admin: {
      name: String(adminData.name ?? "").trim(),
      email,
      phone: String(adminData.phone ?? "").trim(),
    },
    p_user_id: userId,
    p_plan_code: planCode,
    p_billing_cycle: billingCycle,
  });

  if (reg.error) {
    await admin.auth.admin.deleteUser(userId);
    console.error("rpc_register_company", reg.error);
    return fail(reg.error.message || "Pendaftaran gagal.", 400, String(reg.error.code ?? ""));
  }

  return json({ status: "ok", data: reg.data });
});
