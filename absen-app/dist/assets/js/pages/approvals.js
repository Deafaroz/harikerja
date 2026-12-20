/* Persetujuan HR. */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function minutesText(mins) {
    var n = Number(mins || 0);
    if (n < 60) return n + " menit";
    var h = Math.floor(n / 60), m = n % 60;
    return m ? (h + " jam " + m + " menit") : (h + " jam");
  }

  var profile = null, companyId = null;
  var nameById = {}, leaveTypeById = {};
  var approvalItems = [];
  var approvalPage = 1;
  var APPROVAL_PAGE_SIZE = 4;

  async function loadOptions() {
    var eRes = await Rpc.select("employees", function (q) { return q.eq("company_id", companyId).select("id,full_name"); });
    if (eRes.ok) (eRes.data || []).forEach(function (e) { nameById[e.id] = e.full_name; });
    var tRes = await Rpc.select("leave_types", function (q) { return q.eq("company_id", companyId).select("id,name"); });
    if (tRes.ok) (tRes.data || []).forEach(function (t) { leaveTypeById[t.id] = t.name; });
  }

  function approvalPagerHtml(total) {
    if (total <= 1) return "";
    var chunkSize = 5;
    var chunkIndex = Math.floor((approvalPage - 1) / chunkSize);
    var chunkStart = chunkIndex * chunkSize + 1;
    var chunkEnd = Math.min(chunkStart + chunkSize - 1, total);
    var out = '<div class="pager">';
    if (chunkIndex > 0) out += '<button type="button" class="pager-btn pager-arrow" data-pager="approvals" data-page="' + (chunkStart - 1) + '" aria-label="Sebelumnya">‹</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Sebelumnya">‹</button>';
    for (var i = chunkStart; i <= chunkEnd; i++) {
      out += '<button type="button" class="pager-btn' + (i === approvalPage ? " is-active" : "") + '" data-pager="approvals" data-page="' + i + '">' + i + '</button>';
    }
    if (chunkEnd < total) out += '<button type="button" class="pager-btn pager-arrow" data-pager="approvals" data-page="' + (chunkEnd + 1) + '" aria-label="Berikutnya">›</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Berikutnya">›</button>';
    out += '</div>';
    return out;
  }

  function bindApprovalButtons() {
    document.querySelectorAll("[data-decide]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var type = btn.dataset.decide;
        var id = btn.dataset.id;
        var approve = btn.dataset.approve === "1";
        btn.disabled = true;
        var res;
        if (type === "leave") res = await Rpc.call("rpc_decide_leave", { p_request_id: id, p_approve: approve });
        else res = await Rpc.call("rpc_decide_overtime", { p_request_id: id, p_approve: approve });
        if (res.ok) { Ui.toast(approve ? "Permintaan disetujui." : "Permintaan ditolak."); loadList(); }
        else { Ui.toast(res.message || "Gagal memproses.", "error"); btn.disabled = false; }
      });
    });
  }

  function renderApprovals() {
    var list = document.getElementById("approval-list");
    if (!list) return;
    if (!approvalItems.length) {
      list.innerHTML = "<p class='muted small'>Tidak ada permintaan.</p>";
      return;
    }
    var totalPages = Math.max(1, Math.ceil(approvalItems.length / APPROVAL_PAGE_SIZE));
    if (approvalPage > totalPages) approvalPage = totalPages;
    if (approvalPage < 1) approvalPage = 1;
    var start = (approvalPage - 1) * APPROVAL_PAGE_SIZE;
    var pageItems = approvalItems.slice(start, start + APPROVAL_PAGE_SIZE);
    list.innerHTML = pageItems.map(function (it) {
      if (it.kind === "leave") {
        var r = it.row;
        var name = nameById[r.employee_id] || "Karyawan";
        var type = leaveTypeById[r.leave_type_id] || "Cuti";
        var days = r.working_days ? (Number(r.working_days) + " hari") : "";
        var pending = r.status === "pending";
        return "<div class='pending-item'>" +
          "<div class='pending-meta'>" +
            "<strong>" + esc(name) + "</strong>" +
            "<span>" + esc(type) + " · " + esc(Ui.date(r.start_date)) + " – " + esc(Ui.date(r.end_date)) + (days ? " · " + esc(days) : "") + " · " + esc(r.status) + "</span>" +
            (r.reason ? "<span>" + esc(r.reason) + "</span>" : "") +
          "</div>" +
          (pending ? "<div class='pending-actions'>" +
            "<button class='btn btn--primary' type='button' data-decide='leave' data-id='" + esc(r.id) + "' data-approve='1'>Setujui</button>" +
            "<button class='btn btn--ghost' type='button' data-decide='leave' data-id='" + esc(r.id) + "' data-approve='0'>Tolak</button>" +
          "</div>" : "") +
        "</div>";
      }
      var r = it.row;
      var name = nameById[r.employee_id] || "Karyawan";
      var pending = r.status === "pending";
      return "<div class='pending-item'>" +
        "<div class='pending-meta'>" +
          "<strong>" + esc(name) + "</strong>" +
          "<span>Lembur · " + esc(Ui.date(r.work_date)) + " · " + esc(minutesText(r.planned_minutes)) + " · " + esc(r.status) + "</span>" +
          (r.reason ? "<span>" + esc(r.reason) + "</span>" : "") +
        "</div>" +
        (pending ? "<div class='pending-actions'>" +
          "<button class='btn btn--primary' type='button' data-decide='overtime' data-id='" + esc(r.id) + "' data-approve='1'>Setujui</button>" +
          "<button class='btn btn--ghost' type='button' data-decide='overtime' data-id='" + esc(r.id) + "' data-approve='0'>Tolak</button>" +
        "</div>" : "") +
      "</div>";
    }).join("") + approvalPagerHtml(totalPages);

    list.querySelectorAll('.pager-btn[data-pager="approvals"][data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        approvalPage = Number(btn.getAttribute('data-page')) || 1;
        renderApprovals();
      });
    });
    bindApprovalButtons();
  }

  async function loadList() {
    var statusEl = document.getElementById("list-status");
    if (statusEl) statusEl.textContent = "Memuat…";
    var type = document.getElementById("type-filter").value;
    var status = document.getElementById("status-filter").value;

    var items = [];
    if (type === "all" || type === "leave") {
      var lq = function (q) { q = q.eq("company_id", companyId); if (status !== "all") q = q.eq("status", status); return q.order("submitted_at", { ascending: false }); };
      var lRes = await Rpc.select("leave_requests", lq);
      if (lRes.ok) (lRes.data || []).forEach(function (r) {
        items.push({ kind: "leave", row: r, at: r.submitted_at || r.created_at });
      });
    }
    if (type === "all" || type === "overtime") {
      var oq = function (q) { q = q.eq("company_id", companyId); if (status !== "all") q = q.eq("status", status); return q.order("created_at", { ascending: false }); };
      var oRes = await Rpc.select("overtime_requests", oq);
      if (oRes.ok) (oRes.data || []).forEach(function (r) {
        items.push({ kind: "overtime", row: r, at: r.created_at });
      });
    }
    items.sort(function (a, b) { return String(b.at || "").localeCompare(String(a.at || "")); });

    if (!items.length) {
      document.getElementById("approval-list").innerHTML = "<p class='muted small'>Tidak ada permintaan.</p>";
      if (statusEl) statusEl.textContent = "";
      return;
    }
    approvalItems = items;
    if (statusEl) statusEl.textContent = items.length + " permintaan.";
    renderApprovals();
  }

  Guard.requireAuth({ roles: ["supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/hr/approvals.html" });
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
  });
})();