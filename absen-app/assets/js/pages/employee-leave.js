/* Cuti & izin karyawan: sisa saldo, form pengajuan, riwayat pengajuan sendiri. */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>\"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  var STATUS = {
    draft: { text: "Draf", cls: "status-badge status-badge--pending" },
    pending: { text: "Menunggu HR", cls: "status-badge status-badge--pending" },
    approved: { text: "Disetujui", cls: "status-badge status-badge--approved" },
    rejected: { text: "Ditolak", cls: "status-badge status-badge--rejected" },
    cancelled: { text: "Dibatalkan", cls: "status-badge status-badge--pending" }
  };

  var profile = null;
  var typeName = {};
  var year = new Date().getFullYear();
  var requestRows = [];
  var requestPage = 1;
  var REQUEST_PAGE_SIZE = 4;
  var otRows = [];

  async function loadTypes() {
    var res = await Rpc.select("leave_types", function (q) {
      return q.eq("company_id", profile.companyId).eq("is_active", true)
        .order("name", { ascending: true }).select("id, name");
    });
    var types = res.ok ? (res.data || []) : [];
    types.forEach(function (t) { typeName[t.id] = t.name; });
    var select = document.getElementById("leave-type");
    if (select) {
      select.innerHTML = types.length
        ? types.map(function (t) { return '<option value="' + esc(t.id) + '">' + esc(t.name) + "</option>"; }).join("")
        : '<option value="">Belum ada jenis cuti</option>';
    }
    return types;
  }

  async function loadBalances() {
    var box = document.getElementById("balances");
    var yearEl = document.getElementById("balance-year");
    if (yearEl) yearEl.textContent = "Periode " + year;
    var res = await Rpc.select("leave_balances", function (q) {
      return q.eq("employee_id", profile.employeeId).eq("balance_year", year);
    });
    if (!res.ok) {
      if (box) box.innerHTML = '<p class="hint">' + esc(res.message) + "</p>";
      return 0;
    }
    var rows = res.data || [];
    if (!rows.length) {
      if (box) box.innerHTML = '<p class="hint">Belum ada saldo cuti tahun ini.</p>';
      return 0;
    }
    if (box) {
      box.innerHTML = rows.map(function (b) {
        var left = Number(b.remaining_days || 0);
        var total = Number(b.entitled_days || 0) || left;
        var pct = total > 0 ? Math.max(0, Math.min(100, Math.round((left / total) * 100))) : 0;
        var colorCls = "";
        if (String(typeName[b.leave_type_id] || "").toLowerCase().indexOf("sakit") >= 0) colorCls = "balance-progress__bar--emerald";
        else if (String(typeName[b.leave_type_id] || "").toLowerCase().indexOf("khusus") >= 0) colorCls = "balance-progress__bar--amber";
        return '<div class="balance-card">' +
          '<div class="balance-card__top">' +
            '<span class="balance-card__name">' + esc(typeName[b.leave_type_id] || "Cuti") + "</span>" +
            '<span class="balance-card__icon" aria-hidden="true">' +
              '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
                '<rect x="3" y="4" width="18" height="18" rx="2" ry="2"></rect>' +
                '<line x1="16" y1="2" x2="16" y2="6"></line>' +
                '<line x1="8" y1="2" x2="8" y2="6"></line>' +
                '<line x1="3" y1="10" x2="21" y2="10"></line>' +
              '</svg>' +
            '</span>' +
          '</div>' +
          '<div>' +
            '<div class="balance-card__numbers">' +
              '<span class="balance-card__remaining">' + esc(left) + '</span>' +
              '<span class="balance-card__total">/ ' + esc(total) + ' hari</span>' +
            '</div>' +
            '<div class="balance-progress" style="margin-top:8px;">' +
              '<div class="balance-progress__bar ' + colorCls + '" style="width:' + pct + '%;"></div>' +
            '</div>' +
          '</div>' +
        '</div>';
      }).join("");
    }

    // update select options with remaining
    var select = document.getElementById("leave-type");
    if (select) {
      var balMap = {};
      rows.forEach(function (b) { balMap[b.leave_type_id] = Number(b.remaining_days || 0); });
      var opts = select.querySelectorAll("option");
      // rebuild from types? keep simple: update text
    }
    // rebuild select with remaining info
    var typesRes = await Rpc.select("leave_types", function (q) {
      return q.eq("company_id", profile.companyId).eq("is_active", true)
        .order("name", { ascending: true }).select("id, name");
    });
    var types = typesRes.ok ? (typesRes.data || []) : [];
    if (select) {
      var balMap2 = {};
      rows.forEach(function (b) { balMap2[b.leave_type_id] = Number(b.remaining_days || 0); });
      select.innerHTML = types.length
        ? types.map(function (t) {
            var rem = balMap2[t.id];
            var suffix = (rem == null) ? "" : " (Sisa " + rem + " hari)";
            return '<option value="' + esc(t.id) + '">' + esc(t.name) + esc(suffix) + "</option>";
          }).join("")
        : '<option value="">Belum ada jenis cuti</option>';
    }

    return rows.reduce(function (sum, b) { return sum + Number(b.remaining_days || 0); }, 0);
  }

  function requestPagerHtml(total) {
    if (total <= 1) return "";
    var chunkSize = 5;
    var chunkIndex = Math.floor((requestPage - 1) / chunkSize);
    var chunkStart = chunkIndex * chunkSize + 1;
    var chunkEnd = Math.min(chunkStart + chunkSize - 1, total);
    var out = '<div class="pager">';
    if (chunkIndex > 0) out += '<button type="button" class="pager-btn pager-arrow" data-pager="requests" data-page="' + (chunkStart - 1) + '" aria-label="Sebelumnya">‹</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Sebelumnya">‹</button>';
    for (var i = chunkStart; i <= chunkEnd; i++) {
      out += '<button type="button" class="pager-btn' + (i === requestPage ? " is-active" : "") + '" data-pager="requests" data-page="' + i + '">' + i + '</button>';
    }
    if (chunkEnd < total) out += '<button type="button" class="pager-btn pager-arrow" data-pager="requests" data-page="' + (chunkEnd + 1) + '" aria-label="Berikutnya">›</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Berikutnya">›</button>';
    out += '</div>';
    return out;
  }

  function renderRequests() {
    var box = document.getElementById("requests");
    if (!box) return;
    if (!requestRows.length) {
      box.innerHTML = '<p class="hint">Belum ada pengajuan.</p>';
      return;
    }
    var totalPages = Math.max(1, Math.ceil(requestRows.length / REQUEST_PAGE_SIZE));
    if (requestPage > totalPages) requestPage = totalPages;
    if (requestPage < 1) requestPage = 1;
    var start = (requestPage - 1) * REQUEST_PAGE_SIZE;
    var pageRows = requestRows.slice(start, start + REQUEST_PAGE_SIZE);
    box.innerHTML = pageRows.map(function (r) {
      var st = STATUS[r.status] || { text: r.status || "-", cls: "status-badge status-badge--pending" };
      var days = r.working_days ? (Number(r.working_days) + " hari") : "";
      var dateRange = r.start_date === r.end_date
        ? esc(Ui.date(r.start_date))
        : esc(Ui.date(r.start_date)) + " – " + esc(Ui.date(r.end_date));
      return '<article class="req-item" data-status="' + esc(r.status || "pending") + '">' +
        '<div class="req-item__top">' +
          '<div>' +
            '<div class="req-item__type">' + esc(typeName[r.leave_type_id] || "Cuti") + '</div>' +
            '<div class="req-item__dates">' +
              '<span>' + dateRange + '</span>' +
              (days ? '<span class="req-item__days">' + esc(days) + '</span>' : '') +
            '</div>' +
          '</div>' +
          '<span class="' + st.cls + '">' + esc(st.text) + '</span>' +
        '</div>' +
        (r.decision_note ? '<div class="req-item__reason">' + esc(r.decision_note) + '</div>' : '') +
        '<div class="req-item__meta">' +
          '<span>Pengajuan cuti</span>' +
          '<span>Persetujuan HR</span>' +
        '</div>' +
      '</article>';
    }).join("") + requestPagerHtml(totalPages);

    box.querySelectorAll('.pager-btn[data-pager="requests"][data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        requestPage = Number(btn.getAttribute('data-page')) || 1;
        renderRequests();
      });
    });

    var activeBtn = document.querySelector('#request-filters .filter-tab.is-active');
    var activeFilter = activeBtn ? activeBtn.getAttribute('data-filter') : 'all';
    box.querySelectorAll('[data-status]').forEach(function (el) {
      var status = el.getAttribute('data-status');
      el.style.display = (activeFilter === 'all' || status === activeFilter) ? '' : 'none';
    });
  }

  async function loadRequests() {
    var box = document.getElementById("requests");
    var res = await Rpc.select("leave_requests", function (q) {
      return q.eq("employee_id", profile.employeeId)
        .order("submitted_at", { ascending: false })
        .limit(100)
        .select("id, leave_type_id, start_date, end_date, working_days, status, decision_note");
    });
    if (!res.ok) {
      if (box) box.innerHTML = '<p class="hint">' + esc(res.message) + "</p>";
      return;
    }
    requestRows = res.data || [];
    if (!requestRows.length) {
      if (box) box.innerHTML = '<p class="hint">Belum ada pengajuan.</p>';
      return;
    }
    renderRequests();
  }

  async function submitOvertime() {
    var btn = document.getElementById("btn-submit-ot");
    var msg = document.getElementById("ot-form-msg");
    function setMsg(text, kind) {
      if (!msg) return;
      msg.textContent = text || "";
      msg.classList.remove("is-error", "is-success");
      if (kind === "error") msg.classList.add("is-error");
      if (kind === "success") msg.classList.add("is-success");
    }
    setMsg("");
    var date = document.getElementById("ot-date").value;
    var minutes = Number(document.getElementById("ot-minutes").value);
    var reason = document.getElementById("ot-reason").value.trim();
    if (!date) return setMsg("Isi tanggal kerja.", "error");
    if (!minutes || minutes <= 0) return setMsg("Isi durasi lembur (menit).", "error");
    Ui.busy(btn, true, "Mengirim…");
    var res = await Rpc.call("rpc_submit_overtime", {
      p_work_date: date,
      p_planned_minutes: minutes,
      p_reason: reason || null
    });
    Ui.busy(btn, false);
    if (!res.ok) {
      setMsg(res.message || "Pengajuan gagal.", "error");
      return;
    }
    Ui.toast("Pengajuan lembur terkirim.");
    setMsg("Pengajuan lembur berhasil dikirim dan menunggu persetujuan HR.", "success");
    document.getElementById("ot-date").value = "";
    document.getElementById("ot-minutes").value = "";
    document.getElementById("ot-reason").value = "";
    await loadOvertimeRequests();
  }

  function renderOvertimeRequests() {
    var box = document.getElementById("ot-requests");
    var statusEl = document.getElementById("ot-requests-status");
    if (!box) return;
    if (!otRows.length) {
      box.innerHTML = '<p class="hint">Belum ada pengajuan lembur.</p>';
      if (statusEl) statusEl.textContent = "0 pengajuan";
      return;
    }
    if (statusEl) statusEl.textContent = otRows.length + " pengajuan";
    box.innerHTML = otRows.map(function (r) {
      var st = STATUS[r.status] || { text: r.status || "-", cls: "status-badge status-badge--pending" };
      return '<article class="req-item" data-status="' + esc(r.status || "pending") + '">' +
        '<div class="req-item__top">' +
          '<div>' +
            '<div class="req-item__type">Lembur</div>' +
            '<div class="req-item__dates">' +
              '<span>' + esc(Ui.date(r.work_date)) + '</span>' +
              '<span class="req-item__days">' + esc(r.planned_minutes) + ' menit</span>' +
            '</div>' +
          '</div>' +
          '<span class="' + st.cls + '">' + esc(st.text) + '</span>' +
        '</div>' +
        (r.decision_note ? '<div class="req-item__reason">' + esc(r.decision_note) + '</div>' : '') +
        '<div class="req-item__meta">' +
          '<span>Pengajuan lembur</span>' +
          '<span>Persetujuan HR</span>' +
        '</div>' +
      '</article>';
    }).join("");
  }

  async function loadOvertimeRequests() {
    var box = document.getElementById("ot-requests");
    var res = await Rpc.select("overtime_requests", function (q) {
      return q.eq("employee_id", profile.employeeId)
        .order("created_at", { ascending: false })
        .limit(50);
    });
    if (!res.ok) {
      if (box) box.innerHTML = '<p class="hint">' + esc(res.message) + "</p>";
      return;
    }
    otRows = res.data || [];
    if (!otRows.length) {
      if (box) box.innerHTML = '<p class="hint">Belum ada pengajuan lembur.</p>';
      var statusEl = document.getElementById("ot-requests-status");
      if (statusEl) statusEl.textContent = "0 pengajuan";
      return;
    }
    renderOvertimeRequests();
  }

  function setFormMsg(text, kind) {
    var box = document.getElementById("form-msg");
    if (!box) return;
    box.textContent = text || "";
    box.classList.remove("is-error", "is-success");
    if (kind === "error") box.classList.add("is-error");
    if (kind === "success") box.classList.add("is-success");
  }

  async function submit() {
    var btn = document.getElementById("btn-submit");
    setFormMsg("");
    var typeId = document.getElementById("leave-type").value;
    var start = document.getElementById("start-date").value;
    var end = document.getElementById("end-date").value;
    var reason = document.getElementById("reason").value.trim();

    if (!typeId) return setFormMsg("Pilih jenis cuti dulu.", "error");
    if (!start || !end) return setFormMsg("Isi tanggal mulai dan selesai.", "error");
    if (end < start) return setFormMsg("Tanggal selesai tidak boleh sebelum tanggal mulai.", "error");

    Ui.busy(btn, true, "Mengirim…");
    var res = await Rpc.call("rpc_submit_leave", {
      p_leave_type_id: typeId,
      p_start_date: start,
      p_end_date: end,
      p_reason: reason || null
    });
    Ui.busy(btn, false);
    if (!res.ok) {
      setFormMsg(res.message || "Pengajuan gagal.", "error");
      return;
    }
    Ui.toast("Pengajuan cuti terkirim.");
    setFormMsg("Pengajuan berhasil dikirim dan menunggu persetujuan HR.", "success");
    document.getElementById("reason").value = "";
    document.getElementById("start-date").value = "";
    document.getElementById("end-date").value = "";
    if (typeof window.updateDurationPreview === "function") window.updateDurationPreview();
    await loadBalances();
    await loadRequests();
  }

  Guard.requireAuth({ roles: ["employee", "supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/employee/leave.html" });

    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = profile.company ? profile.company.name : "Perusahaan";

    if (!profile.employeeId) {
      Ui.alert("load-error", "error", "Akun ini belum terhubung ke data karyawan.");
      return;
    }

    await loadTypes();
    await loadBalances();
    await loadRequests();
    await loadOvertimeRequests();
    var btn = document.getElementById("btn-submit");
    if (btn) btn.addEventListener("click", submit);
    var btnOt = document.getElementById("btn-submit-ot");
    if (btnOt) btnOt.addEventListener("click", submitOvertime);
  });
})();
