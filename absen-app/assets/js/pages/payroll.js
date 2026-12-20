/* Payroll HR. */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }

  var profile = null, companyId = null, companyName = "";
  var nameById = {}, selectedPeriodId = null;
  var periodRows = [];
  var periodPage = { page: 1 };
  var itemRows = [];
  var itemPage = { page: 1 };

  function escHtml(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); }

  function currentPeriod() {
    return periodRows.filter(function (p) { return p.id === selectedPeriodId; })[0] || null;
  }

  function periodRangeText() {
    var p = currentPeriod();
    return p ? Ui.date(p.period_start) + " – " + Ui.date(p.period_end) : "-";
  }

  function previewCss() {
    return "@page{size:A4;margin:14mm}" +
      "*{box-sizing:border-box}" +
      "body{font-family:Inter,Arial,sans-serif;color:#1E3B34;font-size:12px;margin:0;background:#fff}" +
      "h1{font-size:18px;margin:0 0 2px}" +
      "h2{font-size:14px;margin:18px 0 8px}" +
      ".muted{color:#5B7D73}" +
      ".slip-head{display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #1E3B34;padding-bottom:10px;margin-bottom:14px;gap:12px}" +
      ".slip-meta td{padding:3px 8px 3px 0;vertical-align:top}" +
      "table.data{width:100%;border-collapse:collapse;font-size:11px}" +
      "table.data th,table.data td{border:1px solid #B9CBC5;padding:5px 6px}" +
      "table.data th{background:#EFFCF8;text-align:left}" +
      "table.data td.num,table.data th.num{text-align:right;white-space:nowrap}" +
      "table.slip{width:100%;border-collapse:collapse;font-size:12px}" +
      "table.slip th,table.slip td{padding:6px 4px;border-bottom:1px solid #D6E5E0;text-align:left}" +
      "table.slip td.num,table.slip th.num{text-align:right;white-space:nowrap}" +
      ".total-row td{font-weight:700;border-top:2px solid #1E3B34}" +
      ".sign{margin-top:34px;display:flex;justify-content:space-between;gap:24px}" +
      ".sign div{width:45%;text-align:center}" +
      ".sign .line{margin-top:52px;border-top:1px solid #1E3B34;padding-top:4px}" +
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
    var doc = "<!DOCTYPE html><html lang='id'><head><meta charset='utf-8'><title>" + escHtml(title) +
      "</title><style>" + previewCss() + "</style></head><body>" + bodyHtml + "</body></html>";
    var overlay = document.createElement("div");
    overlay.id = "doc-preview";
    overlay.className = "doc-preview";
    overlay.innerHTML =
      '<div class="doc-preview__box" role="dialog" aria-modal="true" aria-label="Pratinjau dokumen">' +
        '<div class="doc-preview__head"><b>' + escHtml(title) + '</b>' +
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

  function slipHtml(r) {
    var name = nameById[r.employee_id] || "Karyawan";
    function row(label, val) {
      return "<tr><td>" + escHtml(label) + "</td><td class='num'>" + escHtml(Ui.rupiah(val)) + "</td></tr>";
    }
    return "<div class='slip-head'>" +
        "<div><h1>" + escHtml(companyName || "Perusahaan") + "</h1><div class='muted'>Slip Gaji Karyawan</div></div>" +
        "<div class='muted'>Dicetak " + escHtml(Ui.date(new Date().toISOString())) + "</div>" +
      "</div>" +
      "<table class='slip-meta'>" +
        "<tr><td><b>Nama</b></td><td>" + escHtml(name) + "</td></tr>" +
        "<tr><td><b>Periode</b></td><td>" + escHtml(periodRangeText()) + "</td></tr>" +
      "</table>" +
      "<h2>Rincian</h2>" +
      "<table class='slip'>" +
        "<tr><th>Komponen</th><th class='num'>Nominal</th></tr>" +
        row("Gaji pokok", r.base_salary) +
        row("Tunjangan tetap", r.fixed_allowance) +
        row("Lembur", r.overtime_amount) +
        "<tr class='total-row'><td>Bruto</td><td class='num'>" + escHtml(Ui.rupiah(r.gross_amount)) + "</td></tr>" +
        row("Potongan hadir", r.attendance_deduction) +
        row("Potongan cuti", r.leave_deduction) +
        row("BPJS Kesehatan (1%)", r.bpjs_kesehatan_employee) +
        row("BPJS JHT (2%)", r.bpjs_jht_employee) +
        row("BPJS JP (1%)", r.bpjs_jp_employee) +
        "<tr class='total-row'><td>Potongan BPJS</td><td class='num'>" + escHtml(Ui.rupiah(r.bpjs_employee_deduction)) + "</td></tr>" +
        "<tr class='total-row'><td>Bersih</td><td class='num'>" + escHtml(Ui.rupiah(r.net_amount)) + "</td></tr>" +
      "</table>" +
      "<h2>Iuran BPJS Perusahaan (informasi)</h2>" +
      "<table class='slip'>" +
        row("BPJS Kesehatan (4%)", r.bpjs_kesehatan_employer) +
        row("BPJS JHT (3,7%)", r.bpjs_jht_employer) +
        row("BPJS JP (2%)", r.bpjs_jp_employer) +
        row("JKK (0,54%)", r.bpjs_jkk_employer) +
        row("JKM (0,3%)", r.bpjs_jkm_employer) +
        "<tr class='total-row'><td>Total iuran perusahaan</td><td class='num'>" + escHtml(Ui.rupiah(r.bpjs_employer_contribution)) + "</td></tr>" +
      "</table>" +
      "<p class='muted' style='margin-top:10px;font-size:10px;line-height:1.5'>" +
        "Dasar upah BPJS: gaji pokok + tunjangan tetap (tanpa lembur dan uang hadir). Batas upah BPJS Kesehatan Rp12.000.000 dan JP Rp11.086.300. " +
        "Dasar hukum: UU No. 24 Tahun 2011; Perpres No. 82 Tahun 2018 jo. Perpres No. 59 Tahun 2024; PP No. 44 Tahun 2015; PP No. 45 Tahun 2015." +
      "</p>" +
      "<div class='sign'>" +
        "<div>Diterima oleh,<div class='line'>" + escHtml(name) + "</div></div>" +
        "<div>Dibayarkan oleh,<div class='line'>HR / " + escHtml(companyName || "Perusahaan") + "</div></div>" +
      "</div>";
  }

  function exportPdf() {
    if (!itemRows.length) return;
    var totalGross = 0, totalNet = 0, totalBpjs = 0;
    var rows = itemRows.map(function (r) {
      totalGross += Number(r.gross_amount || 0);
      totalNet += Number(r.net_amount || 0);
      totalBpjs += Number(r.bpjs_employee_deduction || 0);
      return "<tr>" +
        "<td>" + escHtml(nameById[r.employee_id] || "Karyawan") + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.base_salary)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.fixed_allowance)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.overtime_amount)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.attendance_deduction)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.leave_deduction)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.bpjs_employee_deduction)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(r.gross_amount)) + "</td>" +
        "<td class='num'><b>" + escHtml(Ui.rupiah(r.net_amount)) + "</b></td>" +
      "</tr>";
    }).join("");
    var body = "<div class='slip-head'>" +
        "<div><h1>" + escHtml(companyName || "Perusahaan") + "</h1><div class='muted'>Rekap Gaji Karyawan</div></div>" +
        "<div class='muted'>Periode " + escHtml(periodRangeText()) + "<br>Dicetak " + escHtml(Ui.date(new Date().toISOString())) + "</div>" +
      "</div>" +
      "<table class='data'><thead><tr>" +
        "<th>Karyawan</th><th class='num'>Gaji pokok</th><th class='num'>Tunjangan</th><th class='num'>Lembur</th>" +
        "<th class='num'>Pot. hadir</th><th class='num'>Pot. cuti</th><th class='num'>Pot. BPJS</th><th class='num'>Bruto</th><th class='num'>Bersih</th>" +
      "</tr></thead><tbody>" + rows + "</tbody>" +
      "<tfoot><tr class='total-row'><td>Total</td><td class='num' colspan='6'>Potongan BPJS " + escHtml(Ui.rupiah(totalBpjs)) + "</td>" +
        "<td class='num'>" + escHtml(Ui.rupiah(totalGross)) + "</td><td class='num'>" + escHtml(Ui.rupiah(totalNet)) + "</td></tr></tfoot></table>" +
      "<p class='muted' style='margin-top:10px;font-size:10px'>Dasar hukum: UU No. 24 Tahun 2011; Perpres No. 82 Tahun 2018 jo. Perpres No. 59 Tahun 2024; PP No. 44 Tahun 2015; PP No. 45 Tahun 2015.</p>";
    printHtml("Rekap Gaji " + periodRangeText(), body);
  }

  function exportExcel() {
    if (!itemRows.length) return;
    var p = currentPeriod();
    var baseName = "Payroll_" + (p ? p.period_start + "_" + p.period_end : "periode");
    var data = [["Karyawan", "Gaji pokok", "Tunjangan", "Lembur", "Potongan hadir", "Potongan cuti", "Potongan BPJS", "Bruto", "Bersih"]];
    var totalGross = 0, totalNet = 0, totalBpjs = 0;
    itemRows.forEach(function (r) {
      totalGross += Number(r.gross_amount || 0);
      totalNet += Number(r.net_amount || 0);
      totalBpjs += Number(r.bpjs_employee_deduction || 0);
      data.push([
        nameById[r.employee_id] || "Karyawan",
        Number(r.base_salary || 0),
        Number(r.fixed_allowance || 0),
        Number(r.overtime_amount || 0),
        Number(r.attendance_deduction || 0),
        Number(r.leave_deduction || 0),
        Number(r.bpjs_employee_deduction || 0),
        Number(r.gross_amount || 0),
        Number(r.net_amount || 0)
      ]);
    });
    data.push(["Total", "", "", "", "", "", totalBpjs, totalGross, totalNet]);
    var saved = false;
    if (window.XLSX) {
      var ws = XLSX.utils.aoa_to_sheet(data);
      ws["!cols"] = [{ wch: 26 }, { wch: 14 }, { wch: 14 }, { wch: 14 }, { wch: 15 }, { wch: 15 }, { wch: 15 }, { wch: 14 }, { wch: 14 }];
      var wb = XLSX.utils.book_new();
      XLSX.utils.book_append_sheet(wb, ws, "Payroll");
      if (window.NativeIO && NativeIO.isNative()) {
        try {
          saved = NativeIO.saveBase64(baseName + ".xlsx", XLSX.write(wb, { bookType: "xlsx", type: "base64" }), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        } catch (e) { saved = false; }
      }
      if (!saved) XLSX.writeFile(wb, baseName + ".xlsx");
    } else {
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
    Ui.toast(saved ? "File payroll disimpan di perangkat." : "File payroll diunduh.");
  }

  async function loadEmployees() {
    var eRes = await Rpc.select("employees", function (q) { return q.eq("company_id", companyId).select("id,full_name"); });
    if (eRes.ok) (eRes.data || []).forEach(function (e) { nameById[e.id] = e.full_name; });
  }

  async function loadPeriods() {
    var statusEl = document.getElementById("period-status");
    if (statusEl) statusEl.textContent = "Memuat…";
    var res = await Rpc.select("payroll_periods", function (q) { return q.eq("company_id", companyId).order("period_start", { ascending: false }); });
    if (!res.ok) { Ui.alert("load-error", "error", res.message); if (statusEl) statusEl.textContent = ""; return; }
    var rows = res.data || [];
    if (!rows.length) {
      document.getElementById("period-list").innerHTML = "<p class='muted small'>Belum ada periode gaji.</p>";
      if (statusEl) statusEl.textContent = "";
      return;
    }
    if (statusEl) statusEl.textContent = rows.length + " periode.";
    periodRows = rows;
    periodPage.page = 1;
    renderPeriods();
  }

  function renderPeriods() {
    var box = document.getElementById("period-list");
    if (!periodRows.length) {
      if (box) box.innerHTML = "<p class='muted small'>Belum ada periode gaji.</p>";
      return;
    }
    Ui.paginate(box, periodRows, 4, periodPage, function (p) {
      var actions = "<button class='btn btn--ghost' type='button' data-view='" + esc(p.id) + "'>Rincian</button>";
      if (p.status === "draft") {
        actions += " <button class='btn btn--primary' type='button' data-lock='" + esc(p.id) + "'>Kunci</button>";
        actions += " <button class='btn btn--ghost' type='button' data-delete='" + esc(p.id) + "'>Hapus</button>";
      } else if (p.status === "locked") {
        actions += " <button class='btn btn--primary' type='button' data-pay='" + esc(p.id) + "'>Tandai dibayar</button>";
      }
      return "<div class='row' style='align-items:flex-start;margin-bottom:8px'>" +
        "<div style='min-width:0'>" +
          "<b>" + esc(Ui.date(p.period_start)) + " – " + esc(Ui.date(p.period_end)) + "</b> " +
          "<span class='pill'>" + esc(p.status) + "</span>" +
          (p.locked_at ? "<small>Dikunci " + esc(Ui.date(p.locked_at)) + "</small>" : "") +
        "</div>" +
        "<div style='display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end'>" + actions + "</div>" +
      "</div>";
    }, function (el, pageRows) {
      el.querySelectorAll("[data-view]").forEach(function (btn) { btn.addEventListener("click", function () { loadItems(btn.getAttribute("data-view")); }); });
      el.querySelectorAll("[data-lock]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          btn.disabled = true;
          var res = await Rpc.call("rpc_set_payroll_period_status", { p_period_id: btn.getAttribute("data-lock"), p_status: "locked" });
          btn.disabled = false;
          if (res.ok) { Ui.toast("Periode dikunci."); loadPeriods(); }
          else Ui.toast(res.message || "Gagal mengunci.", "error");
        });
      });
      el.querySelectorAll("[data-pay]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          btn.disabled = true;
          var res = await Rpc.call("rpc_set_payroll_period_status", { p_period_id: btn.getAttribute("data-pay"), p_status: "paid" });
          btn.disabled = false;
          if (res.ok) { Ui.toast("Periode ditandai dibayar."); loadPeriods(); }
          else Ui.toast(res.message || "Gagal menandai.", "error");
        });
      });
      el.querySelectorAll("[data-delete]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          if (!confirm("Hapus periode gaji ini?")) return;
          btn.disabled = true;
          var res = await Rpc.delete("payroll_periods", function (q) { return q.eq("id", btn.getAttribute("data-delete")).eq("company_id", companyId); });
          btn.disabled = false;
          if (res.ok) { Ui.toast("Periode dihapus."); loadPeriods(); }
          else Ui.toast(res.message || "Gagal menghapus.", "error");
        });
      });
    }, renderPeriods);
  }

  async function loadItems(periodId) {
    selectedPeriodId = periodId;
    var statusEl = document.getElementById("item-status");
    if (statusEl) statusEl.textContent = "Memuat…";
    var res = await Rpc.select("payroll_items", function (q) { return q.eq("period_id", periodId).order("created_at"); });
    if (!res.ok) { Ui.alert("load-error", "error", res.message); if (statusEl) statusEl.textContent = ""; return; }
    var rows = res.data || [];
    if (!rows.length) {
      document.getElementById("item-list").innerHTML = "<p class='muted small'>Belum ada rincian.</p>";
      if (statusEl) statusEl.textContent = "";
      return;
    }
    if (statusEl) statusEl.textContent = rows.length + " karyawan.";
    itemRows = rows;
    itemPage.page = 1;
    renderItemTable();
  }

  function renderItemTable() {
    var box = document.getElementById("item-list");
    if (!itemRows.length) {
      if (box) box.innerHTML = "<p class='muted small'>Belum ada rincian.</p>";
      return;
    }
    var totalGross = 0, totalNet = 0, totalBpjs = 0;
    itemRows.forEach(function (r) { totalGross += Number(r.gross_amount || 0); totalNet += Number(r.net_amount || 0); totalBpjs += Number(r.bpjs_employee_deduction || 0); });
    var totalPages = Math.max(1, Math.ceil(itemRows.length / 4));
    if (itemPage.page > totalPages) itemPage.page = totalPages;
    if (itemPage.page < 1) itemPage.page = 1;
    var start = (itemPage.page - 1) * 4;
    var pageRows = itemRows.slice(start, start + 4);
    var html = "<div style='overflow-x:auto'><table style='width:100%;border-collapse:collapse;font-size:0.9rem'>" +
      "<thead><tr>" +
        "<th style='text-align:left;padding:6px;border-bottom:1px solid var(--c-border)'>Karyawan</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Gaji pokok</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Tunjangan</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Lembur</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Pot. hadir</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Pot. cuti</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>BPJS</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Bersih</th>" +
        "<th style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>Aksi</th>" +
      "</tr></thead><tbody>";
    pageRows.forEach(function (r) {
      html += "<tr>" +
        "<td style='padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(nameById[r.employee_id] || "Karyawan") + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.base_salary)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.fixed_allowance)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.overtime_amount)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.attendance_deduction)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.leave_deduction)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'>" + esc(Ui.rupiah(r.bpjs_employee_deduction)) + "</td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'><b>" + esc(Ui.rupiah(r.net_amount)) + "</b></td>" +
        "<td style='text-align:right;padding:6px;border-bottom:1px solid var(--c-border)'><button class='btn btn--ghost btn--sm' type='button' data-slip='" + esc(r.id) + "'>Cetak slip</button></td>" +
      "</tr>";
    });
    html += "</tbody><tfoot><tr>" +
      "<td style='padding:6px;font-weight:700'>Total</td>" +
      "<td colspan='5' style='padding:6px;text-align:right;font-weight:700'>" + esc(Ui.rupiah(totalGross)) + " bruto · " + esc(Ui.rupiah(totalBpjs)) + " BPJS</td>" +
      "<td style='padding:6px;text-align:right;font-weight:700'>" + esc(Ui.rupiah(totalBpjs)) + "</td>" +
      "<td style='padding:6px;text-align:right;font-weight:700'>" + esc(Ui.rupiah(totalNet)) + "</td>" +
      "<td></td>" +
    "</tr></tfoot></table></div>";
    if (totalPages > 1) {
      var chunkSize = 5;
      var chunkIndex = Math.floor((itemPage.page - 1) / chunkSize);
      var chunkStart = chunkIndex * chunkSize + 1;
      var chunkEnd = Math.min(chunkStart + chunkSize - 1, totalPages);
      html += '<div class="pager">';
      if (chunkIndex > 0) html += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkStart - 1) + '" aria-label="Sebelumnya">‹</button>';
      else html += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Sebelumnya">‹</button>';
      for (var i = chunkStart; i <= chunkEnd; i++) html += '<button type="button" class="pager-btn' + (i === itemPage.page ? " is-active" : "") + '" data-page="' + i + '">' + i + '</button>';
      if (chunkEnd < totalPages) html += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkEnd + 1) + '" aria-label="Berikutnya">›</button>';
      else html += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Berikutnya">›</button>';
      html += '</div>';
    }
    html += "<div class='row' style='margin-top:12px;gap:8px;flex-wrap:wrap'>" +
      "<button class='btn btn--primary btn--sm' type='button' data-export='pdf'>Export PDF</button>" +
      "<button class='btn btn--ghost btn--sm' type='button' data-export='excel'>Export Excel</button>" +
    "</div>";
    if (box) box.innerHTML = html;
    if (box) box.querySelectorAll('.pager-btn[data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        itemPage.page = Number(btn.getAttribute('data-page')) || 1;
        renderItemTable();
      });
    });
    if (box) box.querySelectorAll('[data-slip]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-slip');
        var row = itemRows.filter(function (r) { return r.id === id; })[0];
        if (!row) return;
        var name = nameById[row.employee_id] || "Karyawan";
        printHtml("Slip Gaji " + name, slipHtml(row));
      });
    });
    if (box) box.querySelectorAll('[data-export]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        if (btn.getAttribute('data-export') === 'pdf') exportPdf();
        else exportExcel();
      });
    });
  }

  Guard.requireAuth({ roles: ["supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/hr/payroll.html" });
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
    await loadEmployees();
    await loadPeriods();

    var today = new Date();
    var y = today.getFullYear(), m = today.getMonth();
    var start = new Date(y, m, 1).toISOString().slice(0, 10);
    var end = new Date(y, m + 1, 0).toISOString().slice(0, 10);
    document.getElementById("period-start").value = start;
    document.getElementById("period-end").value = end;

    document.getElementById("generate-btn").addEventListener("click", async function () {
      var btn = document.getElementById("generate-btn");
      var s = document.getElementById("period-start").value;
      var e = document.getElementById("period-end").value;
      Ui.busy(btn, true, "Menghitung…");
      var res = await Rpc.call("rpc_generate_payroll", { p_period_start: s, p_period_end: e });
      Ui.busy(btn, false);
      if (res.ok) {
        var d = res.data || {};
        Ui.toast("Gaji dihitung: " + (d.items || 0) + " karyawan.");
        Ui.alert("msg", "ok", "Periode " + Ui.date(d.period_start) + " – " + Ui.date(d.period_end) + ": " + (d.items || 0) + " karyawan, bruto " + Ui.rupiah(d.total_gross) + ", BPJS karyawan " + Ui.rupiah(d.total_bpjs_employee || 0) + ", bersih " + Ui.rupiah(d.total_net) + (d.employees_without_compensation ? " (" + d.employees_without_compensation + " tanpa kompensasi)." : "."));
        loadPeriods();
      } else {
        Ui.alert("msg", "error", res.message || "Gagal menghitung.");
      }
    });
  });
})();