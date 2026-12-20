/* Rekap Absensi HR. */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function val(id) { var el = document.getElementById(id); return el ? el.value : ""; }

  var profile = null, companyId = null;
  var employees = [], branches = [], nameById = {}, branchById = {};
  var recapRows = [];
  var recapFlags = {};
  var recapPage = 1;
  var RECAP_PAGE_SIZE = 4;
  var companyName = "";
  var attendanceRate = 0;

  function statusLabel(s) {
    return { scheduled:"Belum absen", present:"Hadir tepat", late:"Terlambat", absent:"Alpha", on_leave:"Cuti", sick:"Sakit", permit:"Izin", day_off:"Libur", holiday:"Hari libur" }[s] || s;
  }

  async function loadOptions() {
    var bRes = await Rpc.select("branches", function (q) { return q.eq("company_id", companyId).select("id,name").order("name"); });
    branches = bRes.ok ? (bRes.data || []) : [];
    branchById = {};
    branches.forEach(function (b) { branchById[b.id] = b.name; });

    var eRes = await Rpc.select("employees", function (q) { return q.eq("company_id", companyId).select("id,full_name,branch_id").order("full_name"); });
    employees = eRes.ok ? (eRes.data || []) : [];
    nameById = {};
    employees.forEach(function (e) { nameById[e.id] = e.full_name; });

    var bSel = document.getElementById("branch-filter");
    if (bSel) bSel.innerHTML = "<option value=''>Semua cabang</option>" + branches.map(function (b) { return "<option value='" + esc(b.id) + "'>" + esc(b.name) + "</option>"; }).join("");
    var eSel = document.getElementById("employee-filter");
    if (eSel) eSel.innerHTML = "<option value=''>Semua karyawan</option>" + employees.map(function (e) { return "<option value='" + esc(e.id) + "'>" + esc(e.full_name) + "</option>"; }).join("");
  }

  var FLAG_LABEL = {
    akurasi_tidak_wajar: "akurasi GPS tidak wajar",
    loncatan_lokasi: "loncatan lokasi"
  };

  /* Ambil tanda lokasi mencurigakan per hari absen. */
  async function loadFlags(rows) {
    var map = {};
    if (!rows.length) return map;
    var res = await Rpc.select("attendance_events", function (q) {
      return q.in("attendance_day_id", rows.map(function (r) { return r.id; }))
        .order("occurred_at", { ascending: true })
        .select("attendance_day_id, event_type, location_flags");
    });
    if (!res.ok) return map;
    (res.data || []).forEach(function (e) {
      var flags = e.location_flags || [];
      if (!flags.length) return;
      if (!map[e.attendance_day_id]) map[e.attendance_day_id] = [];
      flags.forEach(function (f) {
        var text = (e.event_type === "check_out" ? "Pulang: " : "Masuk: ") + (FLAG_LABEL[f] || f);
        map[e.attendance_day_id].push(text);
      });
    });
    return map;
  }

  function fmtTime(ts) {
    if (!ts) return "-";
    var d = new Date(ts);
    if (isNaN(d.getTime())) return "-";
    return d.toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
  }

  async function loadAttendanceRate() {
    attendanceRate = 0;
    if (!companyId) return;
    var res = await Rpc.select("attendance_policies", function (q) {
      return q.eq("company_id", companyId)
        .lte("effective_from", new Date().toISOString().slice(0, 10))
        .select("extra_rules,effective_from")
        .order("effective_from", { ascending: false })
        .limit(1);
    });
    if (res.ok && res.data && res.data.length) {
      var extra = res.data[0].extra_rules || {};
      var rv = (extra.attendance_rate_amount != null) ? extra.attendance_rate_amount : extra.rate_kehadiran;
      attendanceRate = Number(rv || 0);
    }
  }

  async function loadList() {
    var statusEl = document.getElementById("list-status");
    if (statusEl) statusEl.textContent = "Memuat…";
    var from = val("from-date");
    var to = val("to-date");
    var branch = val("branch-filter");
    var emp = val("employee-filter");
    if (profile && profile.role !== "supervisor" && profile.employeeId) emp = profile.employeeId;
    var status = val("status-filter");

    var res = await Rpc.select("attendance_days", function (q) {
      q = q.eq("company_id", companyId);
      if (from) q = q.gte("work_date", from);
      if (to) q = q.lte("work_date", to);
      if (branch) q = q.eq("branch_id", branch);
      if (emp) q = q.eq("employee_id", emp);
      if (status) q = q.eq("day_status", status);
      return q.order("work_date", { ascending: false }).order("created_at", { ascending: false });
    });
    if (!res.ok) { Ui.alert("load-error", "error", res.message); if (statusEl) statusEl.textContent = ""; return; }
    var rows = res.data || [];
    if (!rows.length) {
      document.getElementById("recap-list").innerHTML = "<p class='muted small'>Tidak ada data untuk filter ini. Coba ubah cabang, karyawan, status, atau rentang tanggal.</p>";
      if (statusEl) statusEl.textContent = "";
      return;
    }
    if (statusEl) statusEl.textContent = rows.length + " baris.";

    recapRows = rows;
    recapFlags = await loadFlags(rows);
    renderRecap();
  }

  /* Tampilkan 6 nomor halaman sekaligus, sisanya via panah kiri/kanan. */
  function recapPagerHtml(total) {
    if (total <= 1) return "";
    var chunkSize = 5;
    var chunkIndex = Math.floor((recapPage - 1) / chunkSize);
    var chunkStart = chunkIndex * chunkSize + 1;
    var chunkEnd = Math.min(chunkStart + chunkSize - 1, total);
    var prevPage = chunkStart - 1;
    var nextPage = chunkEnd + 1;
    var out = '<div class="pager">';
    if (chunkIndex > 0) {
      out += '<button type="button" class="pager-btn pager-arrow" data-pager="recap" data-page="' + prevPage + '" aria-label="Halaman sebelumnya">‹</button>';
    } else {
      out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Halaman sebelumnya">‹</button>';
    }
    for (var i = chunkStart; i <= chunkEnd; i++) {
      out += '<button type="button" class="pager-btn' + (i === recapPage ? " is-active" : "") + '" data-pager="recap" data-page="' + i + '">' + i + '</button>';
    }
    if (chunkEnd < total) {
      out += '<button type="button" class="pager-btn pager-arrow" data-pager="recap" data-page="' + nextPage + '" aria-label="Halaman berikutnya">›</button>';
    } else {
      out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Halaman berikutnya">›</button>';
    }
    out += '</div>';
    return out;
  }

  function renderRecap() {
    var box = document.getElementById("recap-list");
    if (!box) return;
    if (!recapRows.length) {
      box.innerHTML = "<p class='muted small'>Tidak ada data untuk filter ini. Coba ubah cabang, karyawan, status, atau rentang tanggal.</p>";
      return;
    }
    var totalPages = Math.max(1, Math.ceil(recapRows.length / RECAP_PAGE_SIZE));
    if (recapPage > totalPages) recapPage = totalPages;
    if (recapPage < 1) recapPage = 1;
    var start = (recapPage - 1) * RECAP_PAGE_SIZE;
    var pageRows = recapRows.slice(start, start + RECAP_PAGE_SIZE);
    box.innerHTML = pageRows.map(function (r) {
      var marks = recapFlags[r.id] || [];
      var markHtml = marks.length
        ? "<span class='pill' style='background:#3A2226;color:#F4A28E'>Lokasi perlu dicek</span>" +
          "<small style='color:#c96a3a'>" + esc(marks.join(" · ")) + "</small>"
        : "";
      return "<div class='row' style='align-items:flex-start;margin-bottom:8px;font-size:0.85rem'>" +
        "<div style='min-width:0'>" +
          "<b>" + esc(nameById[r.employee_id] || "Karyawan") + "</b> " +
          "<span class='pill'>" + esc(statusLabel(r.day_status)) + "</span>" +
          "<small>" + esc(Ui.date(r.work_date)) + " · Cabang: " + esc(branchById[r.branch_id] || "-") + "</small>" +
          "<small>Masuk: " + esc(fmtTime(r.first_check_in_at)) + " · Pulang: " + esc(fmtTime(r.last_check_out_at)) + "</small>" +
          "<small>Terlambat: " + esc(r.late_minutes || 0) + " mnt · Lembur: " + esc(r.overtime_minutes || 0) + " mnt · Kerja: " + esc(r.worked_minutes || 0) + " mnt</small>" +
          markHtml +
        "</div>" +
        (profile && profile.role === "supervisor" ? "<button class='btn btn--ghost' type='button' data-correct='" + esc(r.id) + "'>Koreksi</button>" : "") +
      "</div>";
    }).join("") + recapPagerHtml(totalPages);

    box.querySelectorAll('.pager-btn[data-pager="recap"][data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        recapPage = Number(btn.getAttribute('data-page')) || 1;
        renderRecap();
      });
    });

    box.querySelectorAll("[data-correct]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = btn.getAttribute("data-correct");
        var row = recapRows.filter(function (r) { return r.id === id; })[0];
        if (row) openCorrect(row);
      });
    });
  }

  function openCorrect(row) {
    var overlay = document.createElement("div");
    overlay.style.cssText = "position:fixed;inset:0;background:rgba(15,23,42,.45);z-index:60;display:flex;align-items:center;justify-content:center;padding:16px;";
    var card = document.createElement("div");
    card.style.cssText = "background:#0D2732;border-radius:12px;max-width:520px;width:100%;max-height:90vh;overflow:auto;padding:20px;box-shadow:0 10px 40px rgba(0,0,0,.2)";
    card.innerHTML =
      "<h2 style='margin:0 0 12px'>Koreksi rekap</h2>" +
      "<div id='c-msg' hidden></div>" +
      "<div class='field'><label class='field__label'>Status hari</label><select class='input' id='c-status'>" +
        ["scheduled","present","late","absent","on_leave","sick","permit","day_off","holiday"].map(function (s) { return "<option value='" + s + "'" + (row.day_status === s ? " selected" : "") + ">" + statusLabel(s) + "</option>"; }).join("") +
      "</select></div>" +
      "<div class='grid-2'>" +
        "<div class='field'><label class='field__label'>Terlambat (mnt)</label><input class='input' id='c-late' type='number' min='0' value='" + esc(row.late_minutes || 0) + "' /></div>" +
        "<div class='field'><label class='field__label'>Pulang cepat (mnt)</label><input class='input' id='c-early' type='number' min='0' value='" + esc(row.early_leave_minutes || 0) + "' /></div>" +
      "</div>" +
      "<div class='field'><label class='field__label'>Lembur (mnt)</label><input class='input' id='c-ot' type='number' min='0' value='" + esc(row.overtime_minutes || 0) + "' /></div>" +
      "<div class='field'><label class='field__label'>Catatan</label><textarea class='input' id='c-note' rows='2'></textarea></div>" +
      "<div style='display:flex;gap:8px;justify-content:flex-end;margin-top:12px'>" +
        "<button class='btn btn--ghost' type='button' id='c-cancel'>Batal</button>" +
        "<button class='btn btn--primary' type='button' id='c-save'>Simpan</button>" +
      "</div>";
    overlay.appendChild(card);
    document.body.appendChild(overlay);
    function close() { overlay.remove(); }
    card.querySelector("#c-cancel").addEventListener("click", close);
    overlay.addEventListener("click", function (ev) { if (ev.target === overlay) close(); });

    card.querySelector("#c-save").addEventListener("click", async function () {
      var btn = card.querySelector("#c-save");
      var msg = card.querySelector("#c-msg");
      function show(t, k) { msg.textContent = t; msg.className = "alert alert-" + (k === "ok" ? "ok" : "error"); msg.hidden = false; }
      Ui.busy(btn, true, "Menyimpan…");
      var res = await Rpc.call("rpc_correct_attendance_day", {
        p_attendance_day_id: row.id,
        p_day_status: card.querySelector("#c-status").value,
        p_late_minutes: Number(card.querySelector("#c-late").value || 0),
        p_early_leave_minutes: Number(card.querySelector("#c-early").value || 0),
        p_overtime_minutes: Number(card.querySelector("#c-ot").value || 0),
        p_note: card.querySelector("#c-note").value.trim() || null
      });
      Ui.busy(btn, false);
      if (!res.ok) { show(res.message || "Gagal menyimpan.", "error"); return; }
      Ui.toast("Rekap diperbarui.", "ok");
      close();
      loadList();
    });
  }

  function previewCss() {
    return "@page{size:A4;margin:14mm}" +
      "*{box-sizing:border-box}" +
      "body{font-family:Inter,Arial,sans-serif;color:#1E3B34;font-size:10.5px;margin:0;background:#fff}" +
      "h1{font-size:18px;margin:0 0 2px}" +
      "h2{font-size:14px;margin:18px 0 8px}" +
      ".muted{color:#5B7D73}" +
      ".slip-head{display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #1E3B34;padding-bottom:10px;margin-bottom:14px;gap:12px}" +
      "table.data{width:100%;border-collapse:collapse;font-size:9.5px}" +
      "table.data th,table.data td{border:1px solid #B9CBC5;padding:5px 6px}" +
      "table.data th{background:#EFFCF8;text-align:left}" +
      "table.data td.num,table.data th.num{text-align:right;white-space:nowrap}" +
      "table.summary td{padding:3px 8px 3px 0;vertical-align:top}" +
      "@media print{body{-webkit-print-color-adjust:exact;print-color-adjust:exact}}" +
      "@media screen{body{padding:24px}}";
  }

  function closePreview() {
    var old = document.getElementById("doc-preview");
    if (old) old.remove();
    document.removeEventListener("keydown", onPreviewKey);
    document.documentElement.style.overflow = "";
  }

  function onPreviewKey(e) {
    if (e.key === "Escape") closePreview();
  }

  function printHtml(title, bodyHtml) {
    closePreview();
    var doc = "<!DOCTYPE html><html lang='id'><head><meta charset='utf-8'><title>" + esc(title) +
      "</title><style>" + previewCss() + "</style></head><body>" + bodyHtml + "</body></html>";
    var overlay = document.createElement("div");
    overlay.id = "doc-preview";
    overlay.className = "doc-preview";
    overlay.innerHTML =
      '<div class="doc-preview__box" role="dialog" aria-modal="true" aria-label="Pratinjau dokumen">' +
        '<div class="doc-preview__head"><b>' + esc(title) + '</b>' +
          '<div class="doc-preview__acts">' +
            '<button type="button" class="btn btn--ghost btn--sm" data-pv="close">Tutup</button>' +
            '<button type="button" class="btn btn--primary btn--sm" data-pv="print">Cetak / Unduh PDF</button>' +
          '</div>' +
        '</div>' +
        '<div class="doc-preview__body"><iframe class="doc-preview__frame" title="Pratinjau"></iframe></div>' +
        '<div class="doc-preview__hint">Cek tampilan dulu. Saat dialog cetak terbuka, pilih tujuan "Simpan sebagai PDF" untuk mengunduh.</div>' +
      '</div>';
    document.body.appendChild(overlay);
    document.documentElement.style.overflow = "hidden";
    document.addEventListener("keydown", onPreviewKey);
    var frame = overlay.querySelector(".doc-preview__frame");
    frame.srcdoc = doc;
    overlay.addEventListener("click", function (e) {
      if (e.target === overlay) { closePreview(); return; }
      var btn = e.target.closest ? e.target.closest("[data-pv]") : null;
      if (!btn) return;
      if (btn.getAttribute("data-pv") === "close") { closePreview(); return; }
      if (window.NativeIO && NativeIO.printHtml(doc, title)) return;
      var win = frame.contentWindow;
      if (!win) { Ui.toast("Pratinjau belum siap. Coba lagi.", "error"); return; }
      try { win.focus(); win.print(); }
      catch (err) { Ui.toast("Tidak bisa membuka dialog cetak. Coba lagi.", "error"); }
    });
  }

  function fmtDateInput(v) {
    if (!v) return "-";
    var d = new Date(v);
    if (isNaN(d.getTime())) return v;
    return Ui.date(v);
  }

  function groupRows() {
    var groups = {};
    var order = [];
    recapRows.forEach(function (r) {
      if (!groups[r.employee_id]) { groups[r.employee_id] = []; order.push(r.employee_id); }
      groups[r.employee_id].push(r);
    });
    order.forEach(function (id) {
      groups[id].sort(function (a, b) { return String(a.work_date).localeCompare(String(b.work_date)); });
    });
    return { groups: groups, order: order };
  }

  function isPresent(r) { return r.day_status === "present"; }
  function isLate(r) { return r.day_status === "late"; }
  function isAttended(r) { return r.day_status === "present" || r.day_status === "late"; }

  function exportPdf() {
    if (!recapRows.length) { Ui.toast("Tidak ada data untuk diekspor.", "error"); return; }
    var g = groupRows();
    var from = val("from-date");
    var to = val("to-date");
    var totalPresent = recapRows.filter(isPresent).length;
    var totalAttended = recapRows.filter(isAttended).length;
    var totalLate = recapRows.filter(isLate).length;
    var totalAllowance = attendanceRate * totalPresent;

    var body = "<div class='slip-head'>" +
      "<div><h1>" + esc(companyName || "Perusahaan") + "</h1><div class='muted'>Rekap Absensi Karyawan</div></div>" +
      "<div class='muted'>Periode " + esc(fmtDateInput(from)) + " – " + esc(fmtDateInput(to)) + "<br>Dicetak " + esc(Ui.date(new Date().toISOString())) + "</div>" +
    "</div>" +
    "<table class='summary'>" +
      "<tr><td><b>Total baris rekap</b></td><td>" + esc(recapRows.length) + "</td></tr>" +
      "<tr><td><b>Total kehadiran</b></td><td>" + esc(totalAttended) + " hari</td></tr>" +
      "<tr><td><b>Hadir tepat waktu</b></td><td>" + esc(totalPresent) + " hari</td></tr>" +
      "<tr><td><b>Terlambat</b></td><td>" + esc(totalLate) + " hari</td></tr>" +
      "<tr><td><b>Tarif uang hadir</b></td><td>" + esc(Ui.rupiah(attendanceRate)) + "/hari</td></tr>" +
      "<tr><td><b>Total uang hadir</b></td><td>" + esc(Ui.rupiah(totalAllowance)) + "</td></tr>" +
    "</table>";

    g.order.forEach(function (id) {
      var rows = g.groups[id];
      var present = rows.filter(isPresent).length;
      var late = rows.filter(isLate).length;
      var attended = rows.filter(isAttended).length;
      var allowance = attendanceRate * present;
      body += "<h2>" + esc(nameById[id] || "Karyawan") + "</h2>" +
        "<table class='summary'>" +
          "<tr><td><b>Total kehadiran</b></td><td>" + esc(attended) + " hari</td></tr>" +
          "<tr><td><b>Hadir tepat waktu</b></td><td>" + esc(present) + " hari</td></tr>" +
          "<tr><td><b>Terlambat</b></td><td>" + esc(late) + " hari</td></tr>" +
          "<tr><td><b>Uang hadir</b></td><td>" + esc(Ui.rupiah(allowance)) + " (" + esc(Ui.rupiah(attendanceRate)) + " × " + esc(present) + ")</td></tr>" +
        "</table>" +
        "<table class='data'><thead><tr>" +
          "<th>Tanggal</th><th>Jam masuk</th><th>Jam pulang</th><th>Status</th><th class='num'>Terlambat (mnt)</th><th class='num'>Lembur (mnt)</th>" +
        "</tr></thead><tbody>";
      rows.forEach(function (r) {
        body += "<tr>" +
          "<td>" + esc(Ui.date(r.work_date)) + "</td>" +
          "<td>" + esc(fmtTime(r.first_check_in_at)) + "</td>" +
          "<td>" + esc(fmtTime(r.last_check_out_at)) + "</td>" +
          "<td>" + esc(statusLabel(r.day_status)) + "</td>" +
          "<td class='num'>" + esc(r.late_minutes || 0) + "</td>" +
          "<td class='num'>" + esc(r.overtime_minutes || 0) + "</td>" +
        "</tr>";
      });
      body += "</tbody></table>";
    });

    printHtml("Rekap Absensi " + fmtDateInput(from) + " – " + fmtDateInput(to), body);
  }

  function exportExcel() {
    if (!recapRows.length) { Ui.toast("Tidak ada data untuk diekspor.", "error"); return; }
    var g = groupRows();
    var from = val("from-date");
    var to = val("to-date");
    var baseName = "Rekap_Absensi_" + (from || "") + "_" + (to || "");

    var totalPresent = recapRows.filter(isPresent).length;
    var totalAttended = recapRows.filter(isAttended).length;
    var totalLate = recapRows.filter(isLate).length;

    var saved = false;
    if (window.XLSX) {
      var summaryData = [["Karyawan", "Total kehadiran (hari)", "Hadir tepat (hari)", "Terlambat (hari)", "Tarif/hari (Rp)", "Uang hadir (Rp)"]];
      g.order.forEach(function (id) {
        var rows = g.groups[id];
        var present = rows.filter(isPresent).length;
        var late = rows.filter(isLate).length;
        var attended = rows.filter(isAttended).length;
        summaryData.push([
          nameById[id] || "Karyawan",
          attended,
          present,
          late,
          Number(attendanceRate || 0),
          Number(attendanceRate * present)
        ]);
      });
      summaryData.push(["Total", totalAttended, totalPresent, totalLate, Number(attendanceRate || 0), Number(attendanceRate * totalPresent)]);

      var detailData = [["Karyawan", "Tanggal", "Jam masuk", "Jam pulang", "Status", "Terlambat (mnt)", "Lembur (mnt)", "Kerja (mnt)"]];
      var sorted = recapRows.slice().sort(function (a, b) {
        var na = nameById[a.employee_id] || "";
        var nb = nameById[b.employee_id] || "";
        if (na !== nb) return String(na).localeCompare(String(nb));
        return String(a.work_date).localeCompare(String(b.work_date));
      });
      sorted.forEach(function (r) {
        detailData.push([
          nameById[r.employee_id] || "Karyawan",
          Ui.date(r.work_date),
          fmtTime(r.first_check_in_at),
          fmtTime(r.last_check_out_at),
          statusLabel(r.day_status),
          Number(r.late_minutes || 0),
          Number(r.overtime_minutes || 0),
          Number(r.worked_minutes || 0)
        ]);
      });

      var ws1 = XLSX.utils.aoa_to_sheet(summaryData);
      ws1["!cols"] = [{ wch: 26 }, { wch: 18 }, { wch: 14 }, { wch: 14 }, { wch: 14 }, { wch: 16 }];
      var ws2 = XLSX.utils.aoa_to_sheet(detailData);
      ws2["!cols"] = [{ wch: 22 }, { wch: 14 }, { wch: 10 }, { wch: 10 }, { wch: 14 }, { wch: 14 }, { wch: 12 }, { wch: 12 }];
      var wb = XLSX.utils.book_new();
      XLSX.utils.book_append_sheet(wb, ws1, "Ringkasan");
      XLSX.utils.book_append_sheet(wb, ws2, "Rincian");
      if (window.NativeIO && NativeIO.isNative()) {
        try {
          saved = NativeIO.saveBase64(baseName + ".xlsx", XLSX.write(wb, { bookType: "xlsx", type: "base64" }), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        } catch (e) { saved = false; }
      }
      if (!saved) XLSX.writeFile(wb, baseName + ".xlsx");
    } else {
      var data = [["Karyawan", "Tanggal", "Jam masuk", "Jam pulang", "Status", "Terlambat (mnt)", "Lembur (mnt)"]];
      sortedRows = recapRows.slice().sort(function (a, b) {
        var na = nameById[a.employee_id] || "";
        var nb = nameById[b.employee_id] || "";
        if (na !== nb) return String(na).localeCompare(String(nb));
        return String(a.work_date).localeCompare(String(b.work_date));
      });
      sortedRows.forEach(function (r) {
        data.push([
          nameById[r.employee_id] || "Karyawan",
          Ui.date(r.work_date),
          fmtTime(r.first_check_in_at),
          fmtTime(r.last_check_out_at),
          statusLabel(r.day_status),
          Number(r.late_minutes || 0),
          Number(r.overtime_minutes || 0)
        ]);
      });
      var csv = data.map(function (row) {
        return row.map(function (c) { return '"' + String(c == null ? "" : c).replace(/"/g, '""') + '"'; }).join(";");
      }).join("\r\n");
      if (window.NativeIO && NativeIO.isNative()) {
        saved = NativeIO.saveText(baseName + ".csv", "\uFEFF" + csv, "text/csv;charset=utf-8");
      } else {
        var blob = new Blob(["\uFEFF" + csv], { type: "text/csv;charset=utf-8" });
        var a = document.createElement("a");
        a.href = URL.createObjectURL(blob);
        a.download = baseName + ".csv";
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
      }
    }
    Ui.toast(saved ? "File rekap disimpan di perangkat." : "File rekap diunduh.");
  }

  Guard.requireAuth({ roles: ["employee", "supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/hr/attendance-recap.html" });
    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }
    var companyLine = document.getElementById("company-line");
    companyName = profile.company ? profile.company.name : "Perusahaan";
    if (companyLine) companyLine.textContent = companyName;
    companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }
    var logo = document.querySelector(".logo");
    if (logo) logo.href = (profile.role === "supervisor") ? "/pages/hr/dashboard.html" : "/pages/employee/dashboard.html";

    var isEmployee = profile.role !== "supervisor";
    if (isEmployee) {
      var bf = document.getElementById("branch-filter");
      var ef = document.getElementById("employee-filter");
      if (bf && bf.parentNode) bf.parentNode.style.display = "none";
      if (ef && ef.parentNode) ef.parentNode.style.display = "none";
      // kunci filter karyawan ke diri sendiri
      if (ef) ef.value = profile.employeeId || "";
    }

    var today = new Date().toISOString().slice(0, 10);
    var from = new Date(); from.setDate(from.getDate() - 7);
    document.getElementById("from-date").value = from.toISOString().slice(0, 10);
    document.getElementById("to-date").value = today;

    await loadOptions();
    await loadAttendanceRate();
    await loadList();

    document.getElementById("apply-filter").addEventListener("click", loadList);
    var pdfBtn = document.getElementById("export-recap-pdf");
    if (pdfBtn) pdfBtn.addEventListener("click", exportPdf);
    var xlsBtn = document.getElementById("export-recap-excel");
    if (xlsBtn) xlsBtn.addEventListener("click", exportExcel);
  });
})();