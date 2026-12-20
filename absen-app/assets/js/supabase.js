/* Satu client Supabase untuk semua halaman. */
(function () {
  if (!window.supabase || !window.supabase.createClient) {
    window.SB_ERROR = "Berkas supabase-js tidak termuat. Periksa assets/vendor/supabase-js.js.";
    window.sb = null;
    return;
  }

  if (!window.APP_READY) {
    window.SB_ERROR = "Kunci Supabase belum diisi di assets/js/config.js.";
    window.sb = null;
    return;
  }

  window.sb = window.supabase.createClient(
    window.APP_CONFIG.SUPABASE_URL,
    window.APP_CONFIG.SUPABASE_KEY,
    {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: false,
        storageKey: "absen-auth"
      },
      global: { headers: { "x-client-info": "absen-web/" + window.APP_CONFIG.VERSION } }
    }
  );

  window.SB_ERROR = null;
})();
