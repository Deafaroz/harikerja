/* Kalender (peran supervisor (HR)). */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function val(id) { var el = document.getElementById(id); return el ? el.value.trim() : ""; }
  function fieldError(id, msg) {
    var hint = document.getElementById(id + "-error");
    if (hint) { hint.textContent = msg || ""; hint.hidden = !msg; }
    var input = document.getElementById(id);
    if (input) input.classList.toggle("is-invalid", Boolean(msg));
    return !msg;
  }

  var form = document.getElementById("hol-form");
  if (!form) return;

  if (!window.sb) {
    var le = document.getElementById("load-error");
    if (le) { le.textContent = window.SB_ERROR || "Supabase belum siap."; le.hidden = false; }
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/calendar.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    var companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var listEl = document.getElementById("hol-list");
    var listStatus = document.getElementById("list-status");
    var holidayRows = [];
    var holidayPage = { page: 1 };
    var importYear = document.getElementById("import-year");
    if (importYear && !importYear.value) importYear.value = new Date().getFullYear();

    async function loadList() {
      if (listStatus) listStatus.textContent = "Memuat…";
      var res = await Rpc.select("holidays", function (q) {
        return q.eq("company_id", companyId).select("id, holiday_date, name, is_joint_leave, reduces_annual_leave").order("holiday_date", { ascending: true });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message); if (listStatus) listStatus.textContent = ""; return; }
      var rows = res.data || [];
      if (!rows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada hari libur.</p>";
        if (listStatus) listStatus.textContent = "";
        return;
      }
      if (listStatus) listStatus.textContent = rows.length + " hari libur.";
      holidayRows = rows;
      holidayPage.page = 1;
      renderHolidays();
    }

    function renderHolidays() {
      if (!holidayRows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada hari libur.</p>";
        return;
      }
      Ui.paginate(listEl, holidayRows, 4, holidayPage, function (h) {
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<div style='display:flex;justify-content:space-between;gap:var(--space-2);align-items:center'>" +
            "<div>" +
              "<b>" + esc(h.name) + "</b>" +
              "<div class='muted small'>" + esc(h.holiday_date) + (h.is_joint_leave ? " · cuti bersama" : "") + (h.reduces_annual_leave ? " · mengurangi cuti" : "") + "</div>" +
            "</div>" +
            "<button class='btn btn-ghost btn-sm' type='button' data-del='" + esc(h.id) + "'>Hapus</button>" +
          "</div>" +
        "</div>";
      }, function (el, pageRows) {
        el.querySelectorAll("[data-del]").forEach(function (btn) {
          btn.addEventListener("click", async function () {
            var id = btn.getAttribute("data-del");
            var r = await window.sb.from("holidays").delete().eq("id", id);
            if (r.error) { Ui.alert("msg", "error", r.error.message); return; }
            Ui.toast("Hari libur dihapus.", "ok");
            loadList();
          });
        });
      }, renderHolidays);
    }

    var importBtn = document.getElementById("import-btn");
    if (importBtn) {
      importBtn.addEventListener("click", async function () {
        Ui.clear("msg");
        var year = (importYear && importYear.value) ? Number(importYear.value) : new Date().getFullYear();
        if (!year || year < 2020 || year > 2035) { Ui.alert("msg", "error", "Tahun tidak valid."); return; }
        var status = document.getElementById("import-status");
        if (status) status.textContent = "Mengambil data…";
        Ui.busy(importBtn, true, "Mengimpor…");
        try {
          var types = ["holiday", "leave"];
          var imported = 0;
          var skipped = 0;
          for (var t = 0; t < types.length; t++) {
            var type = types[t];
            var res = await fetch("https://tanggalmerah.upset.dev/api/holidays?year=" + year + "&type=" + type);
            if (!res.ok) throw new Error("Gagal mengambil data (" + res.status + ").");
            var json = await res.json();
            var items = (json && json.data) ? json.data : [];
            for (var i = 0; i < items.length; i++) {
              var it = items[i];
              if (!it.date || !it.name) continue;
              var exists = await window.sb.from("holidays").select("id").eq("company_id", companyId).eq("holiday_date", it.date).limit(1);
              if (exists.data && exists.data.length) { skipped++; continue; }
              var ins = await window.sb.from("holidays").insert({
                company_id: companyId,
                holiday_date: it.date,
                name: it.name,
                is_joint_leave: type === "leave",
                reduces_annual_leave: true
              });
              if (ins.error) { console.warn("[calendar import]", ins.error.message); }
              else imported++;
            }
          }
          if (status) status.textContent = imported + " hari libur ditambahkan, " + skipped + " sudah ada.";
          Ui.toast("Impor selesai.", "ok");
          loadList();
        } catch (e) {
          Ui.alert("msg", "error", (e && e.message) || "Gagal mengimpor.");
          if (status) status.textContent = "";
        } finally {
          Ui.busy(importBtn, false);
        }
      });
    }

    form.addEventListener("submit", async function (e) {
      e.preventDefault();
      Ui.clear("msg");
      var date = val("date");
      var name = val("name");
      var ok = true;
      if (!date) { fieldError("date", "Tanggal wajib diisi."); ok = false; } else fieldError("date", "");
      if (name.length < 2) { fieldError("name", "Nama minimal 2 huruf."); ok = false; } else fieldError("name", "");
      if (!ok) return;

      Ui.busy(document.getElementById("submit"), true, "Menyimpan…");
      var r = await window.sb.from("holidays").insert({
        company_id: companyId,
        holiday_date: date,
        name: name,
        is_joint_leave: document.getElementById("joint").checked,
        reduces_annual_leave: document.getElementById("reduces").checked
      }).select("id").maybeSingle();
      Ui.busy(document.getElementById("submit"), false);
      if (r.error || !r.data) { Ui.alert("msg", "error", (r.error && r.error.message) || "Gagal menyimpan."); return; }
      Ui.toast("Hari libur tersimpan.", "ok");
      Ui.alert("msg", "ok", "Hari libur berhasil ditambahkan.");
      form.reset();
      document.getElementById("reduces").checked = true;
      loadList();
    });

    await loadList();
  });
})();
