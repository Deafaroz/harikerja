/* Form cabang (peran supervisor (HR)). */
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
  function setVal(id, v) { var el = document.getElementById(id); if (el && v != null) el.value = v; }

  var form = document.getElementById("branch-form");
  if (!form) return;

  if (!window.sb) {
    var le = document.getElementById("load-error");
    if (le) { le.textContent = window.SB_ERROR || "Supabase belum siap."; le.hidden = false; }
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/branches.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    var companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var listEl = document.getElementById("branch-list");
    var listStatus = document.getElementById("list-status");
    var branchRows = [];
    var branchPage = { page: 1 };
    var branchMap = {};

    async function loadList() {
      if (listStatus) listStatus.textContent = "Memuat…";
      var res = await Rpc.select("branches", function (q) {
        return q.eq("company_id", companyId).select("id, name, code, address, latitude, longitude, geofence_radius_m, timezone, is_head_office, is_active").order("created_at", { ascending: true });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message); if (listStatus) listStatus.textContent = ""; return; }
      var rows = res.data || [];
      if (!rows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada cabang.</p>";
        if (listStatus) listStatus.textContent = "";
        return;
      }
      if (listStatus) listStatus.textContent = rows.length + " cabang.";
      branchRows = rows;
      branchPage.page = 1;
      renderBranches();
    }

    function renderBranches() {
      if (!branchRows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada cabang.</p>";
        return;
      }
      Ui.paginate(listEl, branchRows, 4, branchPage, function (b) {
        var point = (b.latitude != null && b.longitude != null) ? (b.latitude.toFixed(5) + ", " + b.longitude.toFixed(5)) : "Belum ada titik";
        var pointHtml = (b.latitude != null && b.longitude != null)
          ? "<a class='link' href='https://www.google.com/maps?q=" + encodeURIComponent(b.latitude + "," + b.longitude) + "' target='_blank' rel='noopener noreferrer' style='display:inline-flex;align-items:center;gap:4px'><svg width='12' height='12' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' aria-hidden='true'><path d='M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0 1 18 0z'/><circle cx='12' cy='10' r='3'/></svg>" + esc(point) + "</a>"
          : esc(point);
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<div style='display:flex;justify-content:space-between;gap:var(--space-2);align-items:start'>" +
            "<div><b>" + esc(b.name) + "</b> " + (b.is_head_office ? "<span class='badge badge-ok'>Kantor pusat</span>" : "") + (b.is_active ? "" : " <span class='badge badge-danger'>Nonaktif</span>") +
              "<div class='muted small'>" + esc(b.code || "") + (b.address ? " · " + esc(b.address) : "") + "</div>" +
              "<div class='muted small'>Lokasi: " + pointHtml + " · radius " + esc(b.geofence_radius_m) + " m · " + esc(b.timezone) + "</div>" +
            "</div>" +
            "<div style='display:flex;flex-direction:column;gap:6px'>" +
            "<button class='btn btn-ghost btn-sm' type='button' data-edit='" + esc(b.id) + "'>Ubah</button>" +
            "<button class='btn btn-ghost btn-sm' type='button' data-delete='" + esc(b.id) + "'>Hapus</button>" +
            "</div>" +
          "</div>" +
        "</div>";
      }, function (el, pageRows) {
        el.querySelectorAll("[data-edit]").forEach(function (btn) {
          btn.addEventListener("click", function () {
            var id = btn.getAttribute("data-edit");
            var row = branchRows.find(function (r) { return r.id === id; });
            if (row) fillForm(row);
          });
        });
        el.querySelectorAll("[data-delete]").forEach(function (btn) {
          btn.addEventListener("click", async function () {
            var id = btn.getAttribute("data-delete");
            if (!window.confirm("Hapus cabang ini? Jika sudah dipakai, akan dinonaktifkan saja.")) return;
            var res = await Rpc.delete("branches", function (q) { return q.eq("id", id).eq("company_id", companyId); });
            if (!res.ok) {
              var dres = await Rpc.update("branches", { is_active: false }, function (q) { return q.eq("id", id).eq("company_id", companyId); });
              if (dres.ok) { Ui.toast("Cabang dinonaktifkan (tidak bisa dihapus karena sudah dipakai).", "info"); loadList(); return; }
              Ui.alert("msg", "error", res.message); return;
            }
            Ui.toast("Cabang dihapus.", "ok");
            loadList();
          });
        });
      }, renderBranches);
    }

    function fillForm(b) {
      document.getElementById("branch-id").value = b.id || "";
      setVal("name", b.name);
      setVal("address", b.address);
      setVal("latitude", b.latitude);
      setVal("longitude", b.longitude);
      setVal("radius", b.geofence_radius_m);
      syncRadius();
      setVal("timezone", b.timezone);
      document.getElementById("head-office").checked = !!b.is_head_office;
      document.getElementById("active").checked = b.is_active !== false;
      document.getElementById("form-title").textContent = "Ubah cabang";
      document.getElementById("cancel-edit").hidden = false;
    }

    function resetForm() {
      document.getElementById("branch-id").value = "";
      form.reset();
      document.getElementById("radius").value = "100";
      syncRadius();
      document.getElementById("active").checked = true;
      document.getElementById("form-title").textContent = "Tambah cabang";
      document.getElementById("cancel-edit").hidden = true;
    }

    var radiusInput = document.getElementById("radius");
    var radiusValue = document.getElementById("radius-value");
    function syncRadius() {
      if (radiusValue && radiusInput) radiusValue.textContent = radiusInput.value + " m";
    }
    if (radiusInput) { radiusInput.addEventListener("input", syncRadius); syncRadius(); }

    document.getElementById("cancel-edit").addEventListener("click", resetForm);

    document.getElementById("locate-btn").addEventListener("click", function () {
      if (!navigator.geolocation) { Ui.toast("Perangkat tidak mendukung GPS.", "error"); return; }
      Ui.toast("Mengambil lokasi…", "info");
      navigator.geolocation.getCurrentPosition(function (pos) {
        setVal("latitude", pos.coords.latitude);
        setVal("longitude", pos.coords.longitude);
        Ui.toast("Lokasi terambil.", "ok");
      }, function () { Ui.toast("Gagal mengambil lokasi. Isi manual.", "error"); }, { enableHighAccuracy: true, timeout: 10000 });
    });

    form.addEventListener("submit", async function (e) {
      e.preventDefault();
      Ui.clear("msg");
      var name = val("name");
      var address = val("address");
      var latText = val("latitude");
      var lngText = val("longitude");
      var radiusText = val("radius");
      var timezone = val("timezone");
      var lat = latText === "" ? null : Number(latText);
      var lng = lngText === "" ? null : Number(lngText);
      var radius = radiusText === "" ? 100 : Number(radiusText);

      var ok = true;
      ok = fieldError("name", name.length >= 2 ? "" : "Nama cabang minimal 2 huruf.") && ok;
      if (latText !== "" && (isNaN(lat) || lat < -90 || lat > 90)) { fieldError("latitude", "Lintang tidak valid."); ok = false; } else fieldError("latitude", "");
      if (lngText !== "" && (isNaN(lng) || lng < -180 || lng > 180)) { fieldError("longitude", "Bujur tidak valid."); ok = false; } else fieldError("longitude", "");
      if ((lat === null) !== (lng === null)) { fieldError("latitude", "Lintang dan bujur harus diisi bersama."); fieldError("longitude", "Lintang dan bujur harus diisi bersama."); ok = false; }
      if (isNaN(radius) || radius < 10 || radius > 5000) { fieldError("radius", "Radius harus 10-5000 meter."); ok = false; } else fieldError("radius", "");
      if (["Asia/Jakarta","Asia/Makassar","Asia/Jayapura"].indexOf(timezone) === -1) { fieldError("timezone", "Zona waktu tidak dikenal."); ok = false; } else fieldError("timezone", "");
      if (!ok) return;

      Ui.busy(document.getElementById("submit"), true, "Menyimpan…");
      var payload = {
        id: document.getElementById("branch-id").value || undefined,
        name: name,
        address: address,
        latitude: lat,
        longitude: lng,
        geofence_radius_m: radius,
        timezone: timezone,
        is_head_office: document.getElementById("head-office").checked,
        is_active: document.getElementById("active").checked
      };
      if (!payload.id) delete payload.id;
      var res = await Rpc.call("rpc_save_branch", { p_branch: payload });
      Ui.busy(document.getElementById("submit"), false);
      if (!res.ok) { Ui.alert("msg", "error", res.message); return; }
      Ui.toast("Cabang tersimpan.", "ok");
      Ui.alert("msg", "ok", "Cabang berhasil disimpan.");
      resetForm();
      loadList();
    });

    loadList();
  });
})();
