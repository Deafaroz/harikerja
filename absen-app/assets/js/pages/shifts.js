/* Shift (peran supervisor (HR)). */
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

  var form = document.getElementById("shift-form");
  if (!form) return;

  if (!window.sb) {
    var le = document.getElementById("load-error");
    if (le) { le.textContent = window.SB_ERROR || "Supabase belum siap."; le.hidden = false; }
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/shifts.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    var companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var listEl = document.getElementById("shift-list");
    var listStatus = document.getElementById("list-status");
    var branches = [];
    var shiftRows = [];
    var shiftPage = { page: 1 };
    var branchMap = {};

    async function loadBranches() {
      var res = await Rpc.select("branches", function (q) {
        return q.eq("company_id", companyId).eq("is_active", true).select("id, name, is_head_office").order("created_at", { ascending: true });
      });
      branches = (res.ok ? (res.data || []) : []);
      var sel = document.getElementById("branch");
      if (sel) {
        sel.innerHTML = "<option value=''>Semua cabang</option>" + branches.map(function (b) {
          return "<option value='" + esc(b.id) + "'>" + esc(b.name) + (b.is_head_office ? " (pusat)" : "") + "</option>";
        }).join("");
      }
    }

    async function loadList() {
      if (listStatus) listStatus.textContent = "Memuat…";
      var res = await Rpc.select("shifts", function (q) {
        return q.eq("company_id", companyId).select("id, name, code, start_time, end_time, break_minutes, late_tolerance_minutes, work_days, branch_id, is_default, is_active").order("created_at", { ascending: true });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message); if (listStatus) listStatus.textContent = ""; return; }
      var rows = res.data || [];
      if (!rows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada shift.</p>";
        if (listStatus) listStatus.textContent = "";
        return;
      }
      if (listStatus) listStatus.textContent = rows.length + " shift.";
      branchMap = {};
      branches.forEach(function (b) { branchMap[b.id] = b.name; });
      var allB = await Rpc.select("branches", function (q) { return q.eq("company_id", companyId).select("id, name"); });
      if (allB.ok) (allB.data || []).forEach(function (b) { branchMap[b.id] = b.name; });
      shiftRows = rows;
      shiftPage.page = 1;
      renderShifts();
    }

    function renderShifts() {
      if (!shiftRows.length) {
        if (listEl) listEl.innerHTML = "<p class='muted small'>Belum ada shift.</p>";
        return;
      }
      Ui.paginate(listEl, shiftRows, 4, shiftPage, function (s) {
        var DAY_NAMES = {1:"Sen",2:"Sel",3:"Rab",4:"Kam",5:"Jum",6:"Sab",7:"Min"};
        var days = (s.work_days || []).map(function (d) { return DAY_NAMES[Number(d)] || d; }).join(" ");
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<div style='display:flex;justify-content:space-between;gap:var(--space-2);align-items:start'>" +
            "<div style='min-width:0'>" +
              "<b>" + esc(s.name) + "</b> " + (s.is_default ? "<span class='badge badge-ok'>Default</span>" : "") + (s.is_active ? "" : " <span class='badge badge-danger'>Nonaktif</span>") +
              "<div class='muted small'>" + esc(s.start_time) + " - " + esc(s.end_time) + " · istirahat " + esc(s.break_minutes) + " m · toleransi " + esc(s.late_tolerance_minutes) + " m</div>" +
              "<div class='muted small'>Hari: " + esc(days || "-") + (s.branch_id ? " · Cabang: " + esc(branchMap[s.branch_id] || "-") : "") + "</div>" +
            "</div>" +
            "<div style='display:flex;flex-direction:column;gap:6px'>" +
            "<button class='btn btn-ghost btn-sm' type='button' data-edit='" + esc(s.id) + "'>Ubah</button>" +
            "<button class='btn btn-ghost btn-sm' type='button' data-delete='" + esc(s.id) + "'>Hapus</button>" +
            "</div>" +
          "</div>" +
        "</div>";
      }, function (el, pageRows) {
        el.querySelectorAll("[data-edit]").forEach(function (btn) {
          btn.addEventListener("click", function () {
            var id = btn.getAttribute("data-edit");
            var row = shiftRows.find(function (r) { return r.id === id; });
            if (row) fillForm(row);
          });
        });
        el.querySelectorAll("[data-delete]").forEach(function (btn) {
          btn.addEventListener("click", async function () {
            var id = btn.getAttribute("data-delete");
            if (!window.confirm("Hapus shift ini? Jika sudah dipakai, akan dinonaktifkan saja.")) return;
            var res = await Rpc.delete("shifts", function (q) { return q.eq("id", id).eq("company_id", companyId); });
            if (!res.ok) {
              var dres = await Rpc.update("shifts", { is_active: false }, function (q) { return q.eq("id", id).eq("company_id", companyId); });
              if (dres.ok) { Ui.toast("Shift dinonaktifkan (tidak bisa dihapus karena sudah dipakai).", "info"); loadList(); return; }
              Ui.alert("msg", "error", res.message); return;
            }
            Ui.toast("Shift dihapus.", "ok");
            loadList();
          });
        });
      }, renderShifts);
    }

    function fillForm(s) {
      document.getElementById("shift-id").value = s.id || "";
      document.getElementById("name").value = s.name || "";
      document.getElementById("code").value = s.code || "";
      document.getElementById("start-time").value = (s.start_time || "").slice(0,5);
      document.getElementById("end-time").value = (s.end_time || "").slice(0,5);
      document.getElementById("break-minutes").value = s.break_minutes != null ? s.break_minutes : 60;
      document.getElementById("late-tolerance").value = s.late_tolerance_minutes != null ? s.late_tolerance_minutes : 10;
      document.querySelectorAll("input[name='work-day']").forEach(function (cb) {
        cb.checked = (s.work_days || []).indexOf(Number(cb.value)) !== -1;
      });
      document.getElementById("branch").value = s.branch_id || "";
      document.getElementById("default").checked = !!s.is_default;
      document.getElementById("active").checked = s.is_active !== false;
      document.getElementById("form-title").textContent = "Ubah shift";
      document.getElementById("cancel-edit").hidden = false;
    }

    function resetForm() {
      document.getElementById("shift-id").value = "";
      form.reset();
      document.getElementById("break-minutes").value = "60";
      document.getElementById("late-tolerance").value = "10";
      document.querySelectorAll("input[name='work-day']").forEach(function (cb) { cb.checked = [1,2,3,4,5].indexOf(Number(cb.value)) !== -1; });
      document.getElementById("active").checked = true;
      document.getElementById("form-title").textContent = "Tambah shift";
      document.getElementById("cancel-edit").hidden = true;
    }

    document.getElementById("cancel-edit").addEventListener("click", resetForm);

    document.getElementById("seed-btn").addEventListener("click", async function () {
      var res = await Rpc.call("rpc_seed_shift_templates", {});
      if (!res.ok) { Ui.alert("msg", "error", res.message); return; }
      Ui.toast("Template shift ditambahkan.", "ok");
      loadList();
    });

    form.addEventListener("submit", async function (e) {
      e.preventDefault();
      Ui.clear("msg");
      var name = val("name");
      var code = val("code");
      var start = val("start-time");
      var end = val("end-time");
      var breakM = val("break-minutes");
      var late = val("late-tolerance");
      var branchId = val("branch");
      var isDefault = document.getElementById("default").checked;
      var isActive = document.getElementById("active").checked;
      var workDays = [];
      document.querySelectorAll("input[name='work-day']:checked").forEach(function (cb) { workDays.push(Number(cb.value)); });

      var ok = true;
      ok = fieldError("name", name.length >= 2 ? "" : "Nama minimal 2 huruf.") && ok;
      if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(start)) { fieldError("start-time", "Jam belum benar."); ok = false; } else fieldError("start-time", "");
      if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(end)) { fieldError("end-time", "Jam belum benar."); ok = false; } else fieldError("end-time", "");
      if (start && end && start === end) { fieldError("end-time", "Jam mulai dan selesai tidak boleh sama."); ok = false; }
      if (!ok) return;

      Ui.busy(document.getElementById("submit"), true, "Menyimpan…");
      var payload = {
        id: document.getElementById("shift-id").value || undefined,
        name: name,
        code: code,
        start_time: start,
        end_time: end,
        break_minutes: breakM === "" ? 60 : Number(breakM),
        late_tolerance_minutes: late === "" ? 10 : Number(late),
        work_days: workDays,
        branch_id: branchId || undefined,
        is_default: isDefault,
        is_active: isActive
      };
      if (!payload.id) delete payload.id;
      var res = await Rpc.call("rpc_save_shift", { p_shift: payload });
      Ui.busy(document.getElementById("submit"), false);
      if (!res.ok) { Ui.alert("msg", "error", res.message); return; }
      Ui.toast("Shift tersimpan.", "ok");
      Ui.alert("msg", "ok", "Shift berhasil disimpan.");
      resetForm();
      loadList();
    });

    await loadBranches();
    await loadList();
  });
})();
