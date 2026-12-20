/* Data Karyawan HR. */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }

  var profile = null, companyId = null;
  var branches = [], departments = [], shifts = [];
  var branchById = {}, deptById = {}, shiftById = {};
  var empRows = [];
  var empPage = { page: 1 };

  async function loadOptions() {
    var bRes = await Rpc.select("branches", function (q) { return q.eq("company_id", companyId).select("id,name").order("name"); });
    branches = bRes.ok ? (bRes.data || []) : [];
    branchById = {}; branches.forEach(function (b) { branchById[b.id] = b.name; });
    var dRes = await Rpc.select("departments", function (q) { return q.eq("company_id", companyId).select("id,name").order("name"); });
    departments = dRes.ok ? (dRes.data || []) : [];
    deptById = {}; departments.forEach(function (d) { deptById[d.id] = d.name; });
    var sRes = await Rpc.select("shifts", function (q) { return q.eq("company_id", companyId).select("id,name").order("name"); });
    shifts = sRes.ok ? (sRes.data || []) : [];
    shiftById = {}; shifts.forEach(function (s) { shiftById[s.id] = s.name; });

    var bSel = document.getElementById("branch-filter");
    if (bSel) bSel.innerHTML = "<option value=''>Semua cabang</option>" + branches.map(function (b) { return "<option value='" + esc(b.id) + "'>" + esc(b.name) + "</option>"; }).join("");
    var dSel = document.getElementById("department-filter");
    if (dSel) dSel.innerHTML = "<option value=''>Semua divisi</option>" + departments.map(function (d) { return "<option value='" + esc(d.id) + "'>" + esc(d.name) + "</option>"; }).join("");
  }

  async function loadList() {
    var statusEl = document.getElementById("list-status");
    if (statusEl) statusEl.textContent = "Memuat…";
    var search = (document.getElementById("search").value || "").trim().toLowerCase();
    var branch = document.getElementById("branch-filter").value;
    var dept = document.getElementById("department-filter").value;
    var status = document.getElementById("status-filter").value;

    var res = await Rpc.select("employees", function (q) {
      q = q.eq("company_id", companyId).select("id,full_name,email,phone,position,role,branch_id,department_id,default_shift_id,is_active,is_attendee").order("full_name");
      if (branch) q = q.eq("branch_id", branch);
      if (dept) q = q.eq("department_id", dept);
      if (status === "active") q = q.eq("is_active", true);
      if (status === "inactive") q = q.eq("is_active", false);
      return q;
    });
    if (!res.ok) { Ui.alert("load-error", "error", res.message); if (statusEl) statusEl.textContent = ""; return; }
    var rows = res.data || [];
    if (search) rows = rows.filter(function (e) { return (e.full_name || "").toLowerCase().indexOf(search) !== -1; });
    if (!rows.length) {
      document.getElementById("emp-list").innerHTML = "<p class='muted small'>Tidak ada karyawan.</p>";
      if (statusEl) statusEl.textContent = "";
      return;
    }
    if (statusEl) statusEl.textContent = rows.length + " karyawan.";
    empRows = rows;
    empPage.page = 1;
    renderEmps();
  }

  function renderEmps() {
    var box = document.getElementById("emp-list");
    if (!empRows.length) {
      if (box) box.innerHTML = "<p class='muted small'>Tidak ada karyawan.</p>";
      return;
    }
    Ui.paginate(box, empRows, 4, empPage, function (e) {
      return "<div class='row' style='align-items:flex-start;margin-bottom:8px'>" +
        "<div style='min-width:0'>" +
          "<b>" + esc(e.full_name) + "</b> " +
          "<span class='pill'>" + esc(e.role) + "</span> " +
          (e.is_active ? "" : "<span class='pill'>Nonaktif</span>") +
          (e.position ? "<small>" + esc(e.position) + "</small>" : "") +
          "<small>Cabang: " + esc(branchById[e.branch_id] || "-") + " · Divisi: " + esc(deptById[e.department_id] || "-") + "</small>" +
          "<small>Shift: " + esc(shiftById[e.default_shift_id] || "-") + " · Absensi: " + (e.is_attendee ? "ikut" : "tidak ikut") + "</small>" +
          (e.email ? "<small>" + esc(e.email) + (e.phone ? " · " + esc(e.phone) : "") + "</small>" : "") +
        "</div>" +
      "</div>";
    }, null, renderEmps);
  }

  Guard.requireAuth({ roles: ["supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/hr/employees.html" });
    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = profile.company ? profile.company.name : "Perusahaan";
    companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }
    await loadOptions();
    await loadList();
    document.getElementById("apply-filter").addEventListener("click", loadList);
    document.getElementById("search").addEventListener("keydown", function (e) { if (e.key === "Enter") loadList(); });
  });
})();