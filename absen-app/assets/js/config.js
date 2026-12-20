/* Konfigurasi aplikasi.
 * Hanya kunci anon/publishable yang boleh ada di sini. Jangan taruh service_role.
 * Ambil kunci di Supabase Dashboard > Project Settings > API Keys.
 */
window.APP_CONFIG = {
  SUPABASE_URL: "https://cwlajuygbeuduqxzgkmx.supabase.co",
  // Kunci publishable (aman di browser, dilindungi RLS).
  SUPABASE_KEY: "sb_publishable_2laruQEzPuqoKLyMnIICEA_Hm821WxN",
  APP_NAME: "HariKerja",
  VERSION: "0.1.0",

  // Halaman tujuan setelah masuk, per peran.
  HOME: {
    employee: "/pages/employee/attendance.html",
    supervisor: "/pages/hr/dashboard.html",
    superadmin: "/pages/platform/overview.html"
  }
};

window.APP_READY = Boolean(
  window.APP_CONFIG.SUPABASE_URL &&
  window.APP_CONFIG.SUPABASE_KEY &&
  window.APP_CONFIG.SUPABASE_KEY.indexOf("ISI_") !== 0
);
