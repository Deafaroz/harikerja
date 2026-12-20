/* Komponen kecil: pesan, tombol sibuk, toast, format angka dan tanggal. */
(function () {
  function el(id) { return typeof id === "string" ? document.getElementById(id) : id; }

  window.Ui = {
    /* kind: ok | warn | error | info */
    alert: function (target, kind, text) {
      var box = el(target);
      if (!box) return;
      box.className = "alert alert-" + (kind || "info");
      box.textContent = text;
      box.hidden = false;
    },

    clear: function (target) {
      var box = el(target);
      if (!box) return;
      box.hidden = true;
      box.textContent = "";
    },

    busy: function (button, isBusy, label) {
      var btn = el(button);
      if (!btn) return;
      if (isBusy) {
        btn.dataset.label = btn.textContent;
        btn.textContent = label || "Memproses…";
        btn.disabled = true;
      } else {
        btn.textContent = btn.dataset.label || btn.textContent;
        btn.disabled = false;
      }
    },

    fieldError: function (inputId, message) {
      var input = el(inputId);
      if (!input) return;
      var hint = document.getElementById(inputId + "-error");
      if (hint) {
        hint.textContent = message || "";
        hint.hidden = !message;
      }
      input.classList.toggle("is-invalid", Boolean(message));
    },

    toast: function (message, kind) {
      var box = document.createElement("div");
      box.className = "toast toast-" + (kind || "ok");
      box.textContent = message;
      document.body.appendChild(box);
      setTimeout(function () { box.remove(); }, 4000);
    },

    rupiah: function (value) {
      var n = Number(value || 0);
      return "Rp" + n.toLocaleString("id-ID", { maximumFractionDigits: 0 });
    },

    date: function (value) {
      if (!value) return "-";
      var d = new Date(value);
      if (isNaN(d.getTime())) return "-";
      return d.toLocaleDateString("id-ID", { day: "2-digit", month: "short", year: "numeric" });
    },

    /* Paginasi sederhana untuk daftar panjang. */
    paginate: function (container, items, pageSize, state, renderFn, bindFn, rerender) {
      var el = typeof container === "string" ? document.getElementById(container) : container;
      if (!el) return;
      var total = Math.max(1, Math.ceil((items || []).length / (pageSize || 4)));
      if (!state) state = { page: 1 };
      if (state.page > total) state.page = total;
      if (state.page < 1) state.page = 1;
      var start = (state.page - 1) * (pageSize || 4);
      var pageItems = (items || []).slice(start, start + (pageSize || 4));
      var html = pageItems.map(renderFn).join("");
      if (total > 1) {
        var chunkSize = 5;
        var chunkIndex = Math.floor((state.page - 1) / chunkSize);
        var chunkStart = chunkIndex * chunkSize + 1;
        var chunkEnd = Math.min(chunkStart + chunkSize - 1, total);
        html += '<div class="pager">';
        if (chunkIndex > 0) {
          html += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkStart - 1) + '" aria-label="Halaman sebelumnya">‹</button>';
        } else {
          html += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Halaman sebelumnya">‹</button>';
        }
        for (var i = chunkStart; i <= chunkEnd; i++) {
          html += '<button type="button" class="pager-btn' + (i === state.page ? " is-active" : "") + '" data-page="' + i + '">' + i + '</button>';
        }
        if (chunkEnd < total) {
          html += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkEnd + 1) + '" aria-label="Halaman berikutnya">›</button>';
        } else {
          html += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Halaman berikutnya">›</button>';
        }
        html += '</div>';
      }
      el.innerHTML = html;
      el.querySelectorAll('.pager-btn[data-page]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          state.page = Number(btn.getAttribute('data-page')) || 1;
          if (typeof rerender === 'function') rerender();
        });
      });
      if (typeof bindFn === 'function') bindFn(el, pageItems);
    },

    /* Terjemahan pesan auth Supabase yang umum. */
    authMessage: function (error) {
      var m = (error && error.message) || "";
      if (/Invalid login credentials/i.test(m)) return "Email atau kata sandi salah.";
      if (/Email not confirmed/i.test(m)) return "Email belum dikonfirmasi. Hubungi admin.";
      if (/User already registered/i.test(m)) return "Email ini sudah punya akun. Masuk saja.";
      if (/Password should be at least/i.test(m)) return "Kata sandi terlalu pendek (minimal 6 huruf).";
      if (/rate limit|too many requests/i.test(m)) return "Terlalu banyak percobaan. Tunggu sebentar.";
      if (/Failed to fetch|NetworkError/i.test(m)) return "Tidak ada koneksi ke server. Periksa internet Anda.";
      return m || "Permintaan gagal.";
    }
  };
})();
