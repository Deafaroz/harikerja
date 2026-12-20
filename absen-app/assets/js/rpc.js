/* Pembungkus panggilan database.
 * Semua panggilan selalu balik { ok, data, message, code }.
 * Kode error PostgreSQL diterjemahkan ke kalimat Indonesia di satu tempat.
 */
(function () {
  var TEXT = {
    "23505": "Data ini sudah ada. Periksa isian Anda.",
    "23503": "Data yang Anda pilih tidak ditemukan.",
    "23502": "Ada isian wajib yang masih kosong.",
    "23514": "Isian tidak sesuai aturan. Periksa lagi.",
    "42501": "Anda tidak punya hak untuk tindakan ini.",
    "22023": "Isian belum benar. Periksa lagi.",
    "22007": "Format tanggal atau jam belum benar.",
    "22P02": "Format data belum benar.",
    "45006": "Kode atau data tidak cocok.",
    "45009": "Data ini sudah dipakai atau tidak aktif.",
    "45011": "Langganan perusahaan tidak aktif. Hubungi admin platform.",
    P0001: "Permintaan ditolak server.",
    "08000": "Koneksi ke server terputus. Coba lagi.",
    "08006": "Koneksi ke server terputus. Coba lagi."
  };

  function readMessage(error) {
    if (!error) return "Terjadi kesalahan.";
    if (error.code && TEXT[error.code]) return TEXT[error.code];
    if (error.message && /Failed to fetch|NetworkError|Load failed/i.test(error.message)) {
      return "Tidak ada koneksi ke server. Periksa internet Anda.";
    }
    return error.message || "Terjadi kesalahan.";
  }

  function fail(error) {
    return { ok: false, data: null, message: readMessage(error), code: (error && error.code) || null };
  }

  window.Rpc = {
    read: function (name) {
      return {
        name: name,
        error: function (error) {
          console.error("[rpc] " + name, error);
          return fail(error);
        }
      };
    },

    /* Panggil fungsi RPC di schema public, mis. rpc_punch. */
    call: async function (name, params) {
      if (!window.sb) return { ok: false, data: null, message: window.SB_ERROR || "Supabase belum siap.", code: null };
      var res = await window.sb.rpc(name, params || {});
      if (res.error) {
        console.error("[rpc] " + name, res.error);
        return fail(res.error);
      }
      return { ok: true, data: res.data, message: null, code: null };
    },

    /* Ubah baris tabel. Selalu pakai ini, jangan supabase.from() di controller. */
    update: async function (table, values, build) {
      if (!window.sb) return { ok: false, data: null, message: window.SB_ERROR || "Supabase belum siap.", code: null };
      var q = window.sb.from(table).update(values || {});
      if (typeof build === "function") q = build(q);
      var res = await q.select();
      if (res.error) {
        console.error("[update] " + table, res.error);
        return fail(res.error);
      }
      return { ok: true, data: res.data, message: null, code: null };
    },

    /* Hapus baris tabel. Selalu pakai ini, jangan supabase.from() di controller. */
    delete: async function (table, build) {
      if (!window.sb) return { ok: false, data: null, message: window.SB_ERROR || "Supabase belum siap.", code: null };
      var q = window.sb.from(table).delete();
      if (typeof build === "function") q = build(q);
      var res = await q.select();
      if (res.error) {
        console.error("[delete] " + table, res.error);
        return fail(res.error);
      }
      return { ok: true, data: res.data, message: null, code: null };
    },

    /* Baca tabel/view. Selalu pakai ini, jangan supabase.from() di controller. */
    select: async function (table, build) {
      if (!window.sb) return { ok: false, data: null, message: window.SB_ERROR || "Supabase belum siap.", code: null };
      var q = window.sb.from(table).select("*");
      if (typeof build === "function") q = build(q);
      var res = await q;
      if (res.error) {
        console.error("[select] " + table, res.error);
        return fail(res.error);
      }
      return { ok: true, data: res.data, message: null, code: null };
    },

    /* Panggil Edge Function. a = { auth: false } untuk panggilan tanpa login. */
    edge: async function (name, body, options) {
      var opts = options || {};
      var cfg = window.APP_CONFIG;
      if (!window.APP_READY) return { ok: false, data: null, message: window.SB_ERROR || "Supabase belum siap.", code: null };

      var headers = { "Content-Type": "application/json", apikey: cfg.SUPABASE_KEY };

      if (opts.auth !== false && window.sb) {
        var sess = await window.sb.auth.getSession();
        var token = sess && sess.data && sess.data.session ? sess.data.session.access_token : null;
        if (token) headers.Authorization = "Bearer " + token;
      }

      var res;
      try {
        res = await fetch(cfg.SUPABASE_URL + "/functions/v1/" + name, {
          method: "POST",
          headers: headers,
          body: JSON.stringify(body || {})
        });
      } catch (e) {
        return { ok: false, data: null, message: "Tidak bisa menghubungi server. Periksa koneksi Anda.", code: "network" };
      }

      var json = null;
      try { json = await res.json(); } catch (e) { json = null; }

      if (!res.ok || !json || json.status === "error") {
        return {
          ok: false,
          data: json,
          message: (json && (json.message || json.error)) || "Permintaan gagal (" + res.status + ").",
          code: json && json.code ? String(json.code) : String(res.status)
        };
      }
      return { ok: true, data: json, message: null, code: null };
    }
  };
})();
