/* Dashboard supervisor.
 * - supervisor di divisi HR : ringkasan seluruh perusahaan.
 * - supervisor di divisi lain              : ringkasan divisinya sendiri,
 *   berisi kehadiran, persetujuan anggota divisi, dan jadwal divisi.
 * Filter cabang (pill bar) menyaring ringkasan, grafik per cabang,
 * persetujuan, dan jadwal tanpa memuat ulang data dari server. */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function setText(id, text) {
    var el = document.getElementById(id);
    if (el) el.textContent = text;
  }

  function stat(label, value) {
    return (
      '<div class="stat">' +
        '<p class="stat-label">' + esc(label) + "</p>" +
        '<p class="stat-value">' + esc(value) + "</p>" +
      "</div>"
    );
  }

  function pad(n) {
    return n < 10 ? "0" + n : String(n);
  }

  function isoDate(d) {
    return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
  }

  function todayStr() {
    return isoDate(new Date());
  }

  function dateLabel(iso) {
    var p = String(iso || "").split("-");
    if (p.length !== 3) return iso || "-";
    return Ui.date(new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2])));
  }

  /* Senin pada minggu berjalan. */
  function weekStart() {
    var d = new Date();
    d.setHours(0, 0, 0, 0);
    d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
    return d;
  }

  function minutesText(mins) {
    var n = Number(mins || 0);
    if (n < 60) return n + " menit";
    var h = Math.floor(n / 60);
    var m = n % 60;
    return m ? (h + " jam " + m + " menit") : (h + " jam");
  }

  function daysBack(count) {
    var d = new Date();
    d.setHours(0, 0, 0, 0);
    d.setDate(d.getDate() - count);
    return d;
  }

  function addDays(iso, n) {
    var p = String(iso).split("-");
    return isoDate(new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]) + n));
  }

  /* Nomor WhatsApp: 08xx dan +628xx menjadi 628xx. */
  function reminderPhone(phone) {
    var digits = String(phone || "").replace(/\D/g, "");
    if (!digits) return "";
    if (digits.charAt(0) === "0") return "62" + digits.slice(1);
    if (digits.indexOf("62") === 0) return digits;
    return digits;
  }

  /* Divisi HR dikenali dari nama atau kodenya: HR, HRD, SDM,
   * "Human Resource", atau "Sumber Daya". */
  function isHrDepartment(dept) {
    if (!dept) return false;
    var text = String(dept.name || "") + " " + String(dept.code || "");
    return /(^|[^a-z])(hr|hrd|sdm)([^a-z]|$)|human\s*resource|sumber\s*daya/i.test(text);
  }

  var NONE_BRANCH = "__none";

  var profile = null;
  var companyId = null;
  var employees = [];
  var nameById = {};
  var branchById = {};
  var branches = [];
  var attendance = [];
  var leavePending = [];
  var otPending = [];
  var leaveTypeById = {};
  var division = null;
  var isHrView = true;
  var selectedBranch = "all";
  var monthAttendance = [];
  var attendanceRate = 0;
  var historyAttendance = [];
  var todayEvents = [];
  var approvedLeaves = [];
  var holidayDates = {};
  var shiftById = {};
  var scheduleByKey = {};

  var MISS_DAYS_LIMIT = 3;
  var LATE_LIMIT = 3;
  var PAGE_SIZE = 4;
  var anomalyPage = 1;
  var pendingPage = 1;

  function branchName(id) {
    if (id === "all") return "";
    if (id === NONE_BRANCH) return "Tanpa cabang";
    return branchById[id] || "Cabang";
  }

  function employeeBranchId(emp) {
    return emp && emp.branch_id ? emp.branch_id : NONE_BRANCH;
  }

  function inSelectedBranch(emp) {
    return selectedBranch === "all" || employeeBranchId(emp) === selectedBranch;
  }

  async function loadScope() {
    var res = await Rpc.select("departments", function (q) {
      return q.eq("company_id", companyId);
    });
    var deptById = {};
    if (res.ok) {
      (res.data || []).forEach(function (d) { deptById[d.id] = d; });
    }

    division = profile.departmentId
      ? (deptById[profile.departmentId] || { id: profile.departmentId, name: "Divisi Anda" })
      : null;
    isHrView = isHrDepartment(division);

    var firstName = String(profile.fullName || "").trim().split(/\s+/)[0] || "";
    setText("page-title", firstName ? "Halo, " + firstName : "Halo");

    var bRes = await Rpc.select("branches", function (q) {
      return q.eq("company_id", companyId)
        .select("id,name,code,is_active")
        .order("name", { ascending: true });
    });
    branches = bRes.ok ? (bRes.data || []).filter(function (b) { return b.is_active !== false; }) : [];
    branchById = {};
    branches.forEach(function (b) { branchById[b.id] = b.name; });
  }

  function scopeText() {
    var base = isHrView
      ? "Lingkup: seluruh perusahaan."
      : "Lingkup: divisi " + (division ? division.name : "belum diatur") + ". Data divisi lain tidak ditampilkan.";
    if (selectedBranch !== "all") base += " Saringan: " + branchName(selectedBranch) + ".";
    return base;
  }

  /* Daftar cabang yang punya karyawan aktif di lingkup ini. */
  function scopeBranches() {
    var ids = {};
    var hasNone = false;
    employees.forEach(function (e) {
      if (!e.is_active) return;
      if (e.branch_id) ids[e.branch_id] = true;
      else hasNone = true;
    });
    var list = branches.filter(function (b) { return ids[b.id]; }).map(function (b) {
      return { id: b.id, name: b.name };
    });
    if (hasNone) list.push({ id: NONE_BRANCH, name: "Tanpa cabang" });
    return list;
  }

  function renderPills() {
    var nav = document.getElementById("branch-pills");
    var reset = document.getElementById("btn-reset-branch");
    if (!nav) return;

    var list = scopeBranches();
    if (selectedBranch !== "all" && !list.some(function (b) { return b.id === selectedBranch; })) {
      selectedBranch = "all";
    }

    nav.innerHTML =
      '<button type="button" class="bpill' + (selectedBranch === "all" ? " is-active" : "") +
        '" data-branch="all">Semua Cabang (' + list.length + ")</button>" +
      list.map(function (b) {
        return '<button type="button" class="bpill' + (selectedBranch === b.id ? " is-active" : "") +
          '" data-branch="' + esc(b.id) + '">' + esc(b.name) + "</button>";
      }).join("");

    if (reset) reset.hidden = selectedBranch === "all";
  }

  function renderBranchChart() {
    var box = document.getElementById("branch-chart");
    if (!box) return;

    var list = scopeBranches();
    if (!list.length) {
      box.innerHTML = '<p class="muted small">Belum ada cabang dengan karyawan aktif.</p>';
      return;
    }

    var dayByEmp = {};
    attendance.forEach(function (r) {
      if (!dayByEmp[r.employee_id]) dayByEmp[r.employee_id] = r;
    });

    /* Rekap bulan berjalan per karyawan: hari hadir (untuk nominal tarif)
     * dan menit lembur. Angka ini bertambah setiap hari absen baru masuk. */
    var monthByEmp = {};
    monthAttendance.forEach(function (r) {
      var m = monthByEmp[r.employee_id] || (monthByEmp[r.employee_id] = { days: 0, ot: 0 });
      if (r.day_status === "present" || r.day_status === "late") m.days++;
      m.ot += Number(r.overtime_minutes || 0);
    });

    var rows = [];
    list.forEach(function (b) {
      var counts = { ok: 0, late: 0, leave: 0, miss: 0, off: 0 };
      var paidDays = 0;
      var overtime = 0;
      employees.forEach(function (e) {
        if (!e.is_active || employeeBranchId(e) !== b.id) return;
        if (!e.is_attendee && e.role !== "supervisor") return;
        var day = dayByEmp[e.id];
        var s = day ? day.day_status : null;
        if (s === "present") counts.ok++;
        else if (s === "late") counts.late++;
        else if (s === "on_leave" || s === "sick" || s === "permit") counts.leave++;
        else if (s === "day_off" || s === "holiday") counts.off++;
        else counts.miss++;
        var m = monthByEmp[e.id];
        if (m) { paidDays += m.days; overtime += m.ot; }
      });
      var total = counts.ok + counts.late + counts.leave + counts.miss;
      if (!total) return;
      rows.push({
        id: b.id, name: b.name, counts: counts, total: total,
        paidDays: paidDays, overtime: overtime
      });
    });

    if (!rows.length) {
      box.innerHTML = '<p class="muted small">Belum ada peserta absen hari ini.</p>';
      return;
    }

    function rowHtml(r, isTotal) {
      function seg(key, cls) {
        var v = r.counts[key];
        if (!v) return "";
        return '<i class="' + cls + '" style="width:' + ((v / r.total) * 100).toFixed(2) + '%"></i>';
      }
      var present = r.counts.ok + r.counts.late;
      var sum = present + "/" + r.total + " hadir" +
        (r.counts.off ? " · " + r.counts.off + " libur" : "");
      var meta = "Total attendance " +
        (attendanceRate > 0 ? Ui.rupiah(r.paidDays * attendanceRate) : "tarif belum diatur") +
        " · Lembur " + (r.overtime ? minutesText(r.overtime) : "0 menit");
      var active = selectedBranch === r.id;
      return '<button type="button" class="bchart-row' + (active ? " is-active" : "") +
          (isTotal ? " is-total" : "") +
          '" data-branch="' + esc(r.id) + '" role="listitem" aria-pressed="' + active + '">' +
          '<span class="bchart-row__top">' +
            '<span class="bchart-row__name">' + esc(r.name) + "</span>" +
            '<span class="bchart-row__sum">' + esc(sum) + "</span>" +
          "</span>" +
          '<span class="bchart-row__bar">' +
            seg("ok", "is-ok") + seg("late", "is-late") + seg("leave", "is-leave") + seg("miss", "is-miss") +
          "</span>" +
          '<span class="bchart-row__meta">' + esc(meta) + "</span>" +
        "</button>";
    }

    /* Baris konsolidasi: jumlah semua cabang. Aktif saat pilihan "all". */
    var totalRow = null;
    if (rows.length > 1) {
      totalRow = {
        id: "all",
        name: "Konsolidasi semua cabang",
        counts: { ok: 0, late: 0, leave: 0, miss: 0, off: 0 },
        total: 0,
        paidDays: 0,
        overtime: 0
      };
      rows.forEach(function (r) {
        Object.keys(totalRow.counts).forEach(function (k) { totalRow.counts[k] += r.counts[k]; });
        totalRow.total += r.total;
        totalRow.paidDays += r.paidDays;
        totalRow.overtime += r.overtime;
      });
    }

    box.innerHTML = rows.map(function (r) { return rowHtml(r, false); }).join("") +
      (totalRow ? rowHtml(totalRow, true) : "");
  }

  /* Dua karyawan paling sering telat bulan ini, mengikuti saringan cabang. */
  function renderLateCard() {
    var card = document.getElementById("late-card");
    var list = document.getElementById("late-list");
    var line = document.getElementById("late-line");
    if (!card || !list) return;

    var lateByEmp = {};
    monthAttendance.forEach(function (r) {
      if (r.day_status !== "late") return;
      var m = lateByEmp[r.employee_id] || (lateByEmp[r.employee_id] = { count: 0, minutes: 0 });
      m.count++;
      m.minutes += Number(r.late_minutes || 0);
    });

    var ranked = employees
      .filter(function (e) {
        return e.is_active && inSelectedBranch(e) && (e.is_attendee || e.role === "supervisor");
      })
      .map(function (e) {
        var m = lateByEmp[e.id] || { count: 0, minutes: 0 };
        return { employee: e, count: m.count, minutes: m.minutes };
      })
      .filter(function (x) { return x.count > 0; })
      .sort(function (a, b) {
        return b.count - a.count || b.minutes - a.minutes ||
          String(a.employee.full_name).localeCompare(String(b.employee.full_name));
      })
      .slice(0, 2);

    if (!ranked.length) {
      card.hidden = true;
      list.innerHTML = "";
      return;
    }

    card.hidden = false;
    if (line) {
      line.textContent = "Bulan ini · 2 teratas" +
        (selectedBranch === "all" ? "" : " · " + branchName(selectedBranch));
    }
    list.innerHTML = ranked.map(function (x, i) {
      var branch = branchName(employeeBranchId(x.employee));
      return '<div class="late-item">' +
          '<span class="late-item__rank">' + (i + 1) + "</span>" +
          "<div>" +
            '<div class="late-item__name">' + esc(x.employee.full_name || "Karyawan") + "</div>" +
            '<div class="late-item__sub">' + esc(branch) + "</div>" +
          "</div>" +
          '<div class="late-item__meta"><b>' + x.count + "×</b> telat · " +
            esc(x.minutes ? minutesText(x.minutes) : "0 menit") + "</div>" +
        "</div>";
    }).join("");
  }

  function pagerHtml(target, current, total) {
    if (total <= 1) return "";
    var chunkSize = 5;
    var chunkIndex = Math.floor((current - 1) / chunkSize);
    var chunkStart = chunkIndex * chunkSize + 1;
    var chunkEnd = Math.min(chunkStart + chunkSize - 1, total);
    var out = '<div class="pager">';
    if (chunkIndex > 0) out += '<button type="button" class="pager-btn pager-arrow" data-pager="' + esc(target) + '" data-page="' + (chunkStart - 1) + '" aria-label="Sebelumnya">‹</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Sebelumnya">‹</button>';
    for (var i = chunkStart; i <= chunkEnd; i++) {
      out += '<button type="button" class="pager-btn' + (i === current ? " is-active" : "") +
        '" data-pager="' + esc(target) + '" data-page="' + i + '">' + i + "</button>";
    }
    if (chunkEnd < total) out += '<button type="button" class="pager-btn pager-arrow" data-pager="' + esc(target) + '" data-page="' + (chunkEnd + 1) + '" aria-label="Berikutnya">›</button>';
    else out += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Berikutnya">›</button>';
    out += "</div>";
    return out;
  }

  /* Radar anomali: belum absen beberapa hari kerja, absen di luar radius,
   * atau sering terlambat. Daftar mengikuti saringan cabang. */
  function renderAnomalyCard() {
    var card = document.getElementById("anomaly-card");
    var list = document.getElementById("anomaly-list");
    var line = document.getElementById("anomaly-line");
    if (!card || !list) return;

    var today = todayStr();
    var startIso = isoDate(daysBack(13));

    var statusByKey = {};
    historyAttendance.forEach(function (r) {
      statusByKey[r.employee_id + "|" + r.work_date] = r.day_status;
    });

    var lateByEmp = {};
    monthAttendance.forEach(function (r) {
      if (r.day_status !== "late") return;
      var m = lateByEmp[r.employee_id] || (lateByEmp[r.employee_id] = { count: 0, minutes: 0 });
      m.count++;
      m.minutes += Number(r.late_minutes || 0);
    });

    var lateTodayByEmp = {};
    attendance.forEach(function (r) {
      if (r.day_status === "late") lateTodayByEmp[r.employee_id] = Number(r.late_minutes || 0);
    });

    var locationByEmp = {};
    todayEvents.forEach(function (ev) {
      var flags = ev.location_flags || [];
      var outside = ev.is_inside_geofence === false;
      if (!outside && !flags.length) return;
      var m = locationByEmp[ev.employee_id] ||
        (locationByEmp[ev.employee_id] = { outside: false, distance: 0, flags: [] });
      if (outside) {
        m.outside = true;
        m.distance = Math.max(m.distance, Number(ev.distance_m || 0));
      }
      flags.forEach(function (f) { if (m.flags.indexOf(f) === -1) m.flags.push(f); });
    });

    var leavesByEmp = {};
    approvedLeaves.forEach(function (r) {
      if (!leavesByEmp[r.employee_id]) leavesByEmp[r.employee_id] = [];
      leavesByEmp[r.employee_id].push(r);
    });

    function onLeave(empId, day) {
      return (leavesByEmp[empId] || []).some(function (r) {
        return day >= r.start_date && day <= r.end_date;
      });
    }

    /* Hari kerja menurut jadwal karyawan: penugasan tanggal (shift atau libur)
     * didahulukan, lalu hari kerja shift default. Tanpa shift, Senin–Jumat. */
    function isWorkDay(empId, emp, day) {
      var sched = scheduleByKey[empId + "|" + day];
      if (sched) return !sched.is_day_off;
      var shift = shiftById[emp.default_shift_id];
      var days = shift && shift.work_days;
      if (!days || !days.length) {
        var d = new Date(day + "T00:00:00").getDay();
        return d !== 0 && d !== 6;
      }
      var iso = new Date(day + "T00:00:00").getDay();
      iso = iso === 0 ? 7 : iso;
      return days.map(Number).indexOf(iso) !== -1;
    }

    /* Hari kerja tanpa baris absen yang sah: hadir, terlambat, atau izin. */
    function missedDays(empId, emp) {
      var n = 0;
      for (var day = startIso; day <= today; day = addDays(day, 1)) {
        if (!isWorkDay(empId, emp, day)) continue;
        if (holidayDates[day]) continue;
        if (onLeave(empId, day)) continue;
        var s = statusByKey[empId + "|" + day];
        if (s === "present" || s === "late" || s === "on_leave" || s === "sick" ||
            s === "permit" || s === "day_off" || s === "holiday") continue;
        n++;
      }
      return n;
    }

    var rows = employees.filter(function (e) {
      return e.is_active && inSelectedBranch(e) && (e.is_attendee || e.role === "supervisor");
    }).map(function (e) {
      var tags = [];
      var reasons = [];
      var severity = 0;

      var miss = missedDays(e.id, e);
      if (miss >= MISS_DAYS_LIMIT) {
        tags.push({ cls: "", text: "Belum absen " + miss + " hari" });
        reasons.push("belum absen " + miss + " hari kerja");
        severity = 3;
      }

      var loc = locationByEmp[e.id];
      if (loc) {
        if (loc.outside) {
          tags.push({ cls: "", text: "Di luar radius" + (loc.distance ? " (" + Math.round(loc.distance) + " m)" : "") });
          reasons.push("absen di luar radius kantor");
          severity = Math.max(severity, 2);
        }
        if (loc.flags.length) {
          tags.push({ cls: "", text: "Lokasi perlu dicek" });
          reasons.push("lokasi absen perlu dicek");
          severity = Math.max(severity, 2);
        }
      }

      var late = lateByEmp[e.id];
      var lateToday = lateTodayByEmp[e.id];
      if (lateToday) {
        tags.push({ cls: "is-late", text: "Telat " + minutesText(lateToday) + " hari ini" });
        reasons.push("terlambat " + minutesText(lateToday) + " hari ini");
        severity = Math.max(severity, 1);
      }
      if (late && late.count >= LATE_LIMIT) {
        tags.push({ cls: "is-late", text: "Telat " + late.count + "× bulan ini" });
        reasons.push("terlambat " + late.count + " kali bulan ini");
        severity = Math.max(severity, 1);
      }

      return { employee: e, tags: tags, reasons: reasons, severity: severity };
    }).filter(function (x) { return x.tags.length; })
      .sort(function (a, b) {
        return b.severity - a.severity ||
          String(a.employee.full_name).localeCompare(String(b.employee.full_name));
      });

    if (!rows.length) {
      card.hidden = true;
      list.innerHTML = "";
      return;
    }

    card.hidden = false;
    if (line) {
      line.textContent = rows.length + " karyawan perlu perhatian · 14 hari terakhir · sesuai jadwal" +
        (selectedBranch === "all" ? "" : " · " + branchName(selectedBranch));
    }

    var totalPages = Math.max(1, Math.ceil(rows.length / PAGE_SIZE));
    if (anomalyPage > totalPages) anomalyPage = totalPages;
    if (anomalyPage < 1) anomalyPage = 1;
    var start = (anomalyPage - 1) * PAGE_SIZE;
    var pageRows = rows.slice(start, start + PAGE_SIZE);

    list.innerHTML = pageRows.map(function (x) {
      var tags = x.tags.map(function (t) {
        return '<span class="anom-tag' + (t.cls ? " " + t.cls : "") + '">' + esc(t.text) + "</span>";
      }).join("");
      return '<div class="anom-item">' +
          '<div class="anom-item__main">' +
            '<div class="anom-item__name">' + esc(x.employee.full_name || "Karyawan") + "</div>" +
            '<div class="anom-item__sub">' + esc(branchName(employeeBranchId(x.employee))) + "</div>" +
            '<div class="anom-tags">' + tags + "</div>" +
          "</div>" +
          '<button class="btn btn--ghost btn--sm anom-item__btn" type="button" data-remind="' +
            esc(x.employee.id) + '">Ingatkan</button>' +
        "</div>";
    }).join("") + pagerHtml("anomaly", anomalyPage, totalPages);

    list.querySelectorAll("[data-remind]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = btn.getAttribute("data-remind");
        var row = rows.filter(function (x) { return x.employee.id === id; })[0];
        if (!row) return;
        var phone = reminderPhone(row.employee.phone);
        if (!phone) {
          Ui.toast("Nomor HP karyawan belum diisi.", "error");
          return;
        }
        var text = "Halo " + (row.employee.full_name || "Karyawan") +
          ", ini pengingat dari " + (profile.fullName || "supervisor") +
          ". Catatan absensi Anda: " + row.reasons.join(", ") +
          ". Mohon segera absen atau hubungi atasan bila ada kendala.";
        window.open("https://wa.me/" + phone + "?text=" + encodeURIComponent(text), "_blank");
      });
    });

    list.querySelectorAll(".pager-btn[data-pager='anomaly'][data-page]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        anomalyPage = Number(btn.getAttribute("data-page")) || 1;
        renderAnomalyCard();
      });
    });
  }

  function renderPendingCard() {
    var list = document.getElementById("pending-list");
    if (!list) return;

    var nameless = {};
    employees.forEach(function (e) {
      if (e.is_active && inSelectedBranch(e)) nameless[e.id] = true;
    });

    var scopedLeave = leavePending.filter(function (r) { return nameless[r.employee_id]; });
    var scopedOt = otPending.filter(function (r) { return nameless[r.employee_id]; });
    var totalPending = scopedLeave.length + scopedOt.length;
    var scopeLabel = isHrView ? "" : "anggota divisi ";
    setText("pending-line", totalPending
      ? (scopedLeave.length + " cuti dan " + scopedOt.length + " lembur " + scopeLabel + "menunggu persetujuan.")
      : "Tidak ada permintaan menunggu.");

    var items = [];
    scopedLeave.forEach(function (r) {
      items.push(pendingHtml("leave", r, isHrView || r.approver_id === profile.employeeId));
    });
    scopedOt.forEach(function (r) {
      items.push(pendingHtml("overtime", r, isHrView || r.approver_id === profile.employeeId));
    });

    var totalPages = Math.max(1, Math.ceil(items.length / PAGE_SIZE));
    if (pendingPage > totalPages) pendingPage = totalPages;
    if (pendingPage < 1) pendingPage = 1;
    var start = (pendingPage - 1) * PAGE_SIZE;
    var pageItems = items.slice(start, start + PAGE_SIZE);

    list.innerHTML = pageItems.join("") + pagerHtml("pending", pendingPage, totalPages);

    list.querySelectorAll(".pager-btn[data-pager='pending'][data-page]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        pendingPage = Number(btn.getAttribute("data-page")) || 1;
        renderPendingCard();
      });
    });
  }

  function pendingHtml(type, r, canDecide) {
    var name = nameById[r.employee_id] || "Karyawan";
    var actions;
    if (canDecide) {
      actions =
        '<div class="pending-actions">' +
          '<button class="btn btn--primary" data-decide="' + esc(type) + '" data-id="' + esc(r.id) + '" data-approve="1" type="button">Setujui</button>' +
          '<button class="btn btn--ghost" data-decide="' + esc(type) + '" data-id="' + esc(r.id) + '" data-approve="0" type="button">Tolak</button>' +
        "</div>";
    } else {
      actions = '<div class="pending-actions"><span class="hint">Menunggu atasan langsung</span></div>';
    }

    var line;
    if (type === "leave") {
      var leaveType = leaveTypeById[r.leave_type_id] || "Cuti";
      var days = r.working_days ? (Number(r.working_days) + " hari") : "";
      line = esc(leaveType) + " · " + esc(Ui.date(r.start_date)) + " – " + esc(Ui.date(r.end_date)) + (days ? " · " + esc(days) : "");
    } else {
      line = "Lembur · " + esc(Ui.date(r.work_date)) + " · " + esc(minutesText(r.planned_minutes));
    }

    return (
      '<div class="pending-item">' +
        '<div class="pending-meta">' +
          "<strong>" + esc(name) + "</strong>" +
          "<span>" + line + "</span>" +
          (r.reason ? "<span>" + esc(r.reason) + "</span>" : "") +
        "</div>" +
        actions +
      "</div>"
    );
  }

  async function loadSchedule(empIds) {
    var card = document.getElementById("schedule-card");
    var line = document.getElementById("schedule-line");
    var list = document.getElementById("schedule-list");
    if (!card || !line || !list) return;

    card.hidden = false;

    if (!empIds.length) {
      line.textContent = "Belum ada karyawan di saringan ini.";
      list.innerHTML = "";
      return;
    }

    var start = weekStart();
    var end = new Date(start);
    end.setDate(start.getDate() + 6);

    var res = await Rpc.select("shift_assignments", function (q) {
      return q.eq("company_id", companyId)
        .gte("work_date", isoDate(start))
        .lte("work_date", isoDate(end))
        .in("employee_id", empIds);
    });
    if (!res.ok) {
      line.textContent = res.message;
      list.innerHTML = "";
      return;
    }
    var rows = res.data || [];

    var shiftById = {};
    var sRes = await Rpc.select("shifts", function (q) {
      return q.eq("company_id", companyId);
    });
    if (sRes.ok) {
      (sRes.data || []).forEach(function (s) { shiftById[s.id] = s; });
    }

    var byDate = {};
    rows.forEach(function (r) {
      if (!byDate[r.work_date]) byDate[r.work_date] = [];
      byDate[r.work_date].push(r);
    });
    var days = Object.keys(byDate).sort();

    line.textContent = rows.length
      ? rows.length + " jadwal untuk " + empIds.length + " karyawan minggu ini."
      : "Belum ada jadwal minggu ini.";

    list.innerHTML = days.map(function (day) {
      var items = byDate[day].slice().sort(function (a, b) {
        return String(nameById[a.employee_id] || "").localeCompare(String(nameById[b.employee_id] || ""));
      }).map(function (r) {
        var s = shiftById[r.shift_id];
        var label;
        if (r.is_day_off) {
          label = "Libur";
        } else if (s) {
          label = s.name + " · " + String(s.start_time || "").slice(0, 5) + "–" + String(s.end_time || "").slice(0, 5);
        } else {
          label = "Shift tidak ditemukan";
        }
        return '<div class="week-item"><span>' + esc(nameById[r.employee_id] || "Karyawan") +
          "</span><b>" + esc(label) + "</b></div>";
      }).join("");
      return '<div class="week-day"><p class="week-day__head">' + esc(dateLabel(day)) + "</p>" + items + "</div>";
    }).join("");
  }

  /* Gambar ulang semua bagian sesuai saringan cabang. */
  async function render() {
    renderPills();
    setText("scope-line", scopeText());

    var scopedEmployees = employees.filter(function (e) { return e.is_active && inSelectedBranch(e); });
    var nameless = {};
    var empById = {};
    employees.forEach(function (e) {
      empById[e.id] = e;
      if (inSelectedBranch(e)) nameless[e.id] = true;
    });

    /* Cabang absen diambil dari cabang karyawan, bukan dari baris absen. */
    var scopedAttendance = attendance.filter(function (d) {
      var e = empById[d.employee_id];
      return Boolean(e) && inSelectedBranch(e);
    });

    /* Ringkasan hari ini */
    var counts = { present: 0, late: 0, on_leave: 0, sick: 0, permit: 0, absent: 0, scheduled: 0, day_off: 0, holiday: 0, other: 0 };
    scopedAttendance.forEach(function (d) {
      if (counts[d.day_status] !== undefined) counts[d.day_status]++;
      else counts.other++;
    });
    var leaveCount = counts.on_leave + counts.sick + counts.permit;
    var libur = counts.day_off + counts.holiday;

    var statsBox = document.getElementById("today-stats");
    if (statsBox) {
      statsBox.innerHTML =
        stat("Hadir tepat", counts.present) +
        stat("Terlambat", counts.late) +
        stat("Izin / cuti", leaveCount) +
        stat("Alpha", counts.absent) +
        stat("Belum absen", counts.scheduled) +
        stat("Libur", libur);
    }

    /* Supervisor non-HR: fokus performa divisi; sembunyikan grafik per cabang
     * dan radar anomali, tampilkan ringkasan, terlambat, persetujuan, jadwal. */
    if (isHrView) {
      renderBranchChart();
      renderAnomalyCard();
    } else {
      var branchCard = document.getElementById("branch-compare-card");
      if (branchCard) branchCard.hidden = true;
      var anomalyCard = document.getElementById("anomaly-card");
      if (anomalyCard) anomalyCard.hidden = true;
    }
    renderLateCard();
    renderPendingCard();

    /* Jadwal divisi hanya untuk supervisor non-HR. */
    var card = document.getElementById("schedule-card");
    if (isHrView) {
      if (card) card.hidden = true;
    } else {
      await loadSchedule(scopedEmployees.map(function (e) { return e.id; }));
    }

    /* Bind aksi persetujuan */
    document.querySelectorAll("[data-decide]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var type = btn.dataset.decide;
        var id = btn.dataset.id;
        var approve = btn.dataset.approve === "1";
        btn.disabled = true;
        var res;
        if (type === "leave") {
          res = await Rpc.call("rpc_decide_leave", { p_request_id: id, p_approve: approve });
        } else {
          res = await Rpc.call("rpc_decide_overtime", { p_request_id: id, p_approve: approve });
        }
        if (res.ok) {
          Ui.toast(approve ? "Permintaan disetujui." : "Permintaan ditolak.");
          await load();
        } else {
          Ui.toast(res.message || "Gagal memproses.", "error");
          btn.disabled = false;
        }
      });
    });
  }

  /* Satu pemuatan data, lalu semua saringan dikerjakan di render(). */
  async function load() {
    var errBox = document.getElementById("load-error");
    if (errBox) { errBox.hidden = true; errBox.textContent = ""; }

    var today = todayStr();
    setText("today-line", "Tanggal " + dateLabel(today));

    /* Divisi tanpa data: tidak ada yang bisa ditampilkan. */
    if (!isHrView && !profile.departmentId) {
      Ui.alert("load-error", "error", "Akun Anda belum terhubung ke divisi. Hubungi admin perusahaan.");
      return;
    }

    var empRes = await Rpc.select("employees", function (q) {
      q = q.eq("company_id", companyId).select("id,full_name,branch_id,is_active,is_attendee,role,department_id,phone,default_shift_id");
      if (!isHrView) q = q.eq("department_id", profile.departmentId);
      return q;
    });
    if (!empRes.ok) { Ui.alert("load-error", "error", empRes.message); return; }
    employees = empRes.data || [];
    nameById = {};
    employees.forEach(function (e) { nameById[e.id] = e.full_name; });

    var empIds = employees.map(function (e) { return e.id; });

    /* Absensi hari ini. Divisi tanpa karyawan tidak perlu bertanya ke server. */
    attendance = [];
    if (isHrView || empIds.length) {
      var attRes = await Rpc.select("attendance_days", function (q) {
        q = q.eq("company_id", companyId).eq("work_date", today);
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (!attRes.ok) { Ui.alert("load-error", "error", attRes.message); return; }
      attendance = attRes.data || [];
    }

    /* Absensi bulan berjalan, untuk nominal attendance per cabang. */
    monthAttendance = [];
    var monthStart = isoDate(new Date(new Date().getFullYear(), new Date().getMonth(), 1));
    if (isHrView || empIds.length) {
      var monthRes = await Rpc.select("attendance_days", function (q) {
        q = q.eq("company_id", companyId)
          .gte("work_date", monthStart)
          .lte("work_date", today)
          .select("employee_id,day_status,overtime_minutes,late_minutes");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (monthRes.ok) monthAttendance = monthRes.data || [];
    }

    /* Riwayat 14 hari, cuti disetujui, hari libur, dan tanda lokasi hari ini
     * dipakai radar anomali. */
    historyAttendance = [];
    todayEvents = [];
    approvedLeaves = [];
    holidayDates = {};
    shiftById = {};
    scheduleByKey = {};
    var startIso = isoDate(daysBack(13));
    if (isHrView || empIds.length) {
      var histRes = await Rpc.select("attendance_days", function (q) {
        q = q.eq("company_id", companyId)
          .gte("work_date", startIso)
          .lte("work_date", today)
          .select("employee_id,work_date,day_status");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (histRes.ok) historyAttendance = histRes.data || [];

      var shiftRes = await Rpc.select("shifts", function (q) {
        return q.eq("company_id", companyId).select("id,work_days,is_active");
      });
      if (shiftRes.ok) {
        (shiftRes.data || []).forEach(function (s) { shiftById[s.id] = s; });
      }

      var schedRes = await Rpc.select("shift_assignments", function (q) {
        q = q.eq("company_id", companyId)
          .gte("work_date", startIso)
          .lte("work_date", today)
          .select("employee_id,work_date,shift_id,is_day_off");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (schedRes.ok) {
        (schedRes.data || []).forEach(function (r) {
          scheduleByKey[r.employee_id + "|" + r.work_date] = r;
        });
      }

      var dayIds = attendance.map(function (r) { return r.id; });
      if (dayIds.length) {
        var evRes = await Rpc.select("attendance_events", function (q) {
          return q.eq("company_id", companyId)
            .in("attendance_day_id", dayIds)
            .select("employee_id,is_inside_geofence,distance_m,location_flags");
        });
        if (evRes.ok) todayEvents = evRes.data || [];
      }

      var approvedRes = await Rpc.select("leave_requests", function (q) {
        q = q.eq("company_id", companyId).eq("status", "approved")
          .lte("start_date", today)
          .gte("end_date", startIso)
          .select("employee_id,start_date,end_date");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (approvedRes.ok) approvedLeaves = approvedRes.data || [];

      var holRes = await Rpc.select("holidays", function (q) {
        return q.eq("company_id", companyId)
          .gte("holiday_date", startIso)
          .lte("holiday_date", today)
          .select("holiday_date");
      });
      if (holRes.ok) {
        (holRes.data || []).forEach(function (h) { holidayDates[h.holiday_date] = true; });
      }
    }

    /* Tarif attendance per hari hadir dari kebijakan yang berlaku hari ini. */
    attendanceRate = 0;
    var polRes = await Rpc.select("attendance_policies", function (q) {
      return q.eq("company_id", companyId)
        .lte("effective_from", today)
        .select("extra_rules,effective_from")
        .order("effective_from", { ascending: false })
        .limit(1);
    });
    if (polRes.ok && polRes.data && polRes.data.length) {
      var extra = polRes.data[0].extra_rules || {};
      var rateValue = extra.attendance_rate_amount != null ? extra.attendance_rate_amount : extra.rate_kehadiran;
      attendanceRate = Number(rateValue || 0);
    }

    leavePending = [];
    otPending = [];
    if (isHrView || empIds.length) {
      var leaveRes = await Rpc.select("leave_requests", function (q) {
        q = q.eq("company_id", companyId).eq("status", "pending");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (!leaveRes.ok) { Ui.alert("load-error", "error", leaveRes.message); return; }
      leavePending = leaveRes.data || [];

      var otRes = await Rpc.select("overtime_requests", function (q) {
        q = q.eq("company_id", companyId).eq("status", "pending");
        if (!isHrView) q = q.in("employee_id", empIds);
        return q;
      });
      if (!otRes.ok) { Ui.alert("load-error", "error", otRes.message); return; }
      otPending = otRes.data || [];
    }

    var ltRes = await Rpc.select("leave_types", function (q) {
      return q.eq("company_id", companyId);
    });
    if (ltRes.ok) {
      leaveTypeById = {};
      (ltRes.data || []).forEach(function (t) { leaveTypeById[t.id] = t.name; });
    }

    await render();
  }

  /* Pill bar dan grafik per cabang memakai satu handler. */
  function onBranchClick(ev) {
    var btn = ev.target.closest("[data-branch]");
    if (!btn) return;
    var id = btn.getAttribute("data-branch");
    selectedBranch = selectedBranch === id && id !== "all" ? "all" : id;
    render();
  }

  Guard.requireAuth({ roles: ["supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/hr/dashboard.html" });
    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }
    companyId = profile.companyId;
    if (!companyId) {
      Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan.");
      return;
    }
    setText("company-line", profile.company ? profile.company.name : "Perusahaan");

    var pills = document.getElementById("branch-pills");
    if (pills) pills.addEventListener("click", onBranchClick);
    var chart = document.getElementById("branch-chart");
    if (chart) chart.addEventListener("click", onBranchClick);
    var reset = document.getElementById("btn-reset-branch");
    if (reset) {
      reset.addEventListener("click", function () {
        selectedBranch = "all";
        render();
      });
    }

    await loadScope();
    await load();
  });
})();
