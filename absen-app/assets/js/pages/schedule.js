/* Penjadwalan divisi (supervisor non-HR). */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }

  var profile = null, companyId = null, allowedEmpIds = {};
  var scheduleRows = [];
  var schedulePage = { page: 1 };

  Guard.requireAuth({ roles: ["supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/setup/schedule.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var listEl = document.getElementById("emp-list");
    var listStatus = document.getElementById("list-status");

    // Load shifts
    var sRes = await Rpc.select("shifts", function (q) {
      return q.eq("company_id", companyId).eq("is_active", true).select("id, name, start_time, end_time").order("name");
    });
    var shifts = sRes.ok ? (sRes.data || []) : [];
    var shiftOptions = shifts.map(function (s) {
      return "<option value='" + esc(s.id) + "'>" + esc(s.name) + " (" + esc((s.start_time||"").slice(0,5)) + "-" + esc((s.end_time||"").slice(0,5)) + ")</option>";
    }).join("");

    // Supervisor wajib terhubung ke divisi. Tanpa itu, tidak boleh menjadwalkan.
    if (!profile.departmentId) {
      if (listEl) listEl.innerHTML = "<p class='muted small'>Akun Anda belum terhubung ke divisi. Hubungi admin perusahaan untuk mengatur divisi, lalu coba lagi.</p>";
      if (listStatus) listStatus.textContent = "";
      return;
    }

    // Load employees only in this supervisor's department
    var eRes = await Rpc.select("employees", function (q) {
      return q.eq("company_id", companyId).eq("is_active", true)
        .eq("department_id", profile.departmentId)
        .select("id, full_name, default_shift_id, department_id, branch_id")
        .order("full_name");
    });
    if (!eRes.ok) { Ui.alert("load-error", "error", eRes.message); if (listStatus) listStatus.textContent = ""; return; }
    var rows = eRes.data || [];
    if (!rows.length) {
      if (listEl) listEl.innerHTML = "<p class='muted small'>Tidak ada karyawan di divisi Anda.</p>";
      if (listStatus) listStatus.textContent = "";
      return;
    }
    if (listStatus) listStatus.textContent = rows.length + " karyawan di divisi Anda.";

    rows.forEach(function (e) { allowedEmpIds[e.id] = true; });
    scheduleRows = rows;
    schedulePage.page = 1;
    function renderSchedule() {
    if (!scheduleRows.length) {
      if (listEl) listEl.innerHTML = "<p class='muted small'>Tidak ada karyawan di divisi Anda.</p>";
      return;
    }
    Ui.paginate(listEl, scheduleRows, 4, schedulePage, function (e) {
      return "<div class='row' style='align-items:center;margin-bottom:8px'>" +
        "<div style='min-width:0;flex:1'>" +
          "<b>" + esc(e.full_name) + "</b>" +
        "</div>" +
        "<select class='input' data-emp='" + esc(e.id) + "' style='max-width:220px'>" +
          "<option value=''>Pilih otomatis</option>" + shiftOptions +
        "</select>" +
        "<button class='btn btn--primary btn-sm' type='button' data-save='" + esc(e.id) + "'>Simpan</button>" +
      "</div>";
    }, function (el, pageRows) {
      pageRows.forEach(function (e) {
        var sel = el.querySelector("select[data-emp='" + e.id + "']");
        if (sel) sel.value = e.default_shift_id || "";
      });
      el.querySelectorAll("[data-save]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          var id = btn.getAttribute("data-save");
          if (!allowedEmpIds[id]) {
            Ui.alert("msg", "error", "Karyawan ini tidak termasuk divisi Anda.");
            return;
          }
          var sel = el.querySelector("select[data-emp='" + id + "']");
          var shiftId = sel ? sel.value : "";
          Ui.busy(btn, true, "Menyimpan…");
          var res = await Rpc.call("rpc_set_employee_shift", {
            p_employee_id: id,
            p_shift_id: shiftId || null
          });
          Ui.busy(btn, false);
          if (!res.ok) { Ui.alert("msg", "error", res.message || "Gagal menyimpan."); return; }
          Ui.toast("Shift karyawan diperbarui.", "ok");
        });
      });
    }, renderSchedule);
    }
    renderSchedule();
  });
})();