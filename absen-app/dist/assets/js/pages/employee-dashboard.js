/* Beranda karyawan: estimasi attendance & uang lembur, timeline hari ini, info cuti & kunjungan. */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function timeText(value) {
    if (!value) return "";
    var d = new Date(value);
    if (isNaN(d.getTime())) return "";
    return d.toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
  }

  function minutesText(mins) {
    var n = Number(mins || 0);
    if (n < 60) return n + " menit";
    var h = Math.floor(n / 60), m = n % 60;
    return m ? (h + " jam " + m + " menit") : (h + " jam");
  }

  function chip(text) { return '<span class="chip">' + esc(text) + "</span>"; }

  function rupiah(n) {
    var x = Number(n || 0);
    return "Rp " + x.toLocaleString("id-ID");
  }

  function mondayOf(d) { var x = new Date(d); var day = (x.getDay() + 6) % 7; x.setDate(x.getDate() - day); x.setHours(0,0,0,0); return x; }
  function addDays(d, n) { var x = new Date(d); x.setDate(x.getDate() + n); return x; }
  function dayKey(d) { return d.getFullYear() + "-" + String(d.getMonth()+1).padStart(2,"0") + "-" + String(d.getDate()).padStart(2,"0"); }

  Guard.requireAuth({ roles: ["employee", "supervisor"] }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/employee/dashboard.html" });

    var firstName = String(profile.fullName || "").trim().split(/\s+/)[0] || "Kamu";
    document.getElementById("hello").textContent = "Halo, " + firstName;

    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = profile.company ? profile.company.name : "Perusahaan";

    var chips = document.getElementById("today-chips");
    var workedEl = document.getElementById("worked-minutes");
    var otMinEl = document.getElementById("ot-minutes");
    var otMoneyEl = document.getElementById("ot-money");

    if (!profile.employeeId) {
      if (workedEl) workedEl.textContent = "0 menit";
      if (otMinEl) otMinEl.textContent = "0 menit";
      if (otMoneyEl) otMoneyEl.textContent = "Hubungi HR untuk menautkan akun.";
      return;
    }

    var day = new Date().toISOString().slice(0, 10);
    var dayRes = await Rpc.select("attendance_days", function (q) {
      return q.eq("employee_id", profile.employeeId).eq("work_date", day)
        .select("first_check_in_at, last_check_out_at, day_status, late_minutes, overtime_minutes, worked_minutes");
    });
    var today = dayRes.ok ? ((dayRes.data || [])[0] || null) : null;

    // Attendance rate from policy (for overtime money estimate)
    var rateAmount = 0;
    var workingDays = 22;
    try {
      var polRes = await Rpc.select("attendance_policies", function (q) {
        return q.eq("company_id", profile.companyId).select("effective_from, effective_to, extra_rules").order("effective_from", { ascending: false });
      });
      if (polRes.ok) {
        var now = new Date().toISOString().slice(0, 10);
        var pol = (polRes.data || []).find(function (p) {
          return p.effective_from <= now && (!p.effective_to || p.effective_to >= now);
        }) || (polRes.data || [])[0];
        if (pol && pol.extra_rules) {
          var er = pol.extra_rules;
          rateAmount = (er.attendance_rate_amount != null) ? Number(er.attendance_rate_amount) : (er.rate_kehadiran != null ? Number(er.rate_kehadiran) : 0);
          workingDays = (er.working_days_per_month != null) ? Number(er.working_days_per_month) : (er.attendance_rate_days != null ? Number(er.attendance_rate_days) : 22);
        }
      }
    } catch (e) { rateAmount = 0; }

    // Worked minutes today
    var worked = 0;
    if (today && today.worked_minutes != null) worked = Number(today.worked_minutes || 0);
    else if (today && today.first_check_in_at) {
      var start = new Date(today.first_check_in_at);
      var end = today.last_check_out_at ? new Date(today.last_check_out_at) : new Date();
      worked = Math.max(0, Math.round((end - start) / 60000));
    }
    var overtimeMin = today ? Number(today.overtime_minutes || 0) : 0;

    // Estimated overtime money
    var otMoney = 0;
    if (rateAmount > 0 && workingDays > 0 && overtimeMin > 0) {
      var hourly = rateAmount / workingDays / 8;
      otMoney = (overtimeMin / 60) * hourly * 1.5;
    }

    if (workedEl) workedEl.textContent = esc(minutesText(worked));
    if (otMinEl) otMinEl.textContent = esc(minutesText(overtimeMin));
    if (otMoneyEl) otMoneyEl.textContent = otMoney > 0 ? esc(rupiah(otMoney)) : (rateAmount > 0 ? "Estimasi lembur" : "tarif belum diatur");
    chips.innerHTML = chip((profile.isAttendee || profile.role === "supervisor") ? "Peserta absen" : "Bukan peserta absen");

    // Timeline hari ini
    var timeline = document.getElementById("today-timeline");
    if (timeline) {
      var items = [];
      if (today && today.first_check_in_at) {
        items.push('<li><span class="dot"></span><div><b>Masuk</b><br><span class="muted">' + esc(timeText(today.first_check_in_at)) + (today.day_status === "late" ? " · Terlambat " + esc(today.late_minutes || 0) + " menit" : "") + '</span></div></li>');
      } else {
        items.push('<li><span class="dot" style="background:#555"></span><div><b>Masuk</b><br><span class="muted">Belum</span></div></li>');
      }
      var leaveRes = await Rpc.select("leave_requests", function (q) {
        return q.eq("employee_id", profile.employeeId)
          .lte("start_date", day).gte("end_date", day)
          .select("status");
      });
      var leaves = leaveRes.ok ? (leaveRes.data || []) : [];
      leaves.forEach(function (r) {
        var st = r.status === "approved" ? "Disetujui" : (r.status === "pending" ? "Menunggu" : (r.status || "-"));
        items.push('<li><span class="dot" style="background:#f5a623"></span><div><b>Cuti / izin</b><br><span class="muted">' + esc(st) + '</span></div></li>');
      });
      if (today && today.last_check_out_at) {
        items.push('<li><span class="dot"></span><div><b>Pulang</b><br><span class="muted">' + esc(timeText(today.last_check_out_at)) + '</span></div></li>');
      } else {
        items.push('<li><span class="dot" style="background:#555"></span><div><b>Pulang</b><br><span class="muted">Belum</span></div></li>');
      }
      timeline.innerHTML = items.join("");
    }

    // Info terbaru: status pengajuan cuti terbaru
    var infoLeave = document.getElementById("info-leave");
    if (infoLeave) {
      var reqRes = await Rpc.select("leave_requests", function (q) {
        return q.eq("employee_id", profile.employeeId)
          .order("submitted_at", { ascending: false })
          .limit(3)
          .select("id, leave_type_id, start_date, end_date, status, decision_note");
      });
      var reqs = reqRes.ok ? (reqRes.data || []) : [];
      var STATUS = { draft: "Draf", pending: "Menunggu HR", approved: "Disetujui", rejected: "Ditolak", cancelled: "Dibatalkan" };
      if (!reqs.length) {
        infoLeave.innerHTML = '<p class="hint" style="margin:0">Belum ada pengajuan cuti.</p>';
      } else {
        infoLeave.innerHTML = '<p class="muted small" style="margin:0 0 6px;font-weight:600">Status pengajuan cuti</p>' +
          reqs.map(function (r) {
            var st = STATUS[r.status] || (r.status || "-");
            var range = r.start_date === r.end_date ? esc(r.start_date) : (esc(r.start_date) + " – " + esc(r.end_date));
            return '<div class="req-item" style="margin-bottom:6px"><div class="req-item__top">' +
              '<div><div class="req-item__type">Cuti</div><div class="req-item__dates"><span>' + range + '</span></div></div>' +
              '<span class="status-badge status-badge--' + (r.status === "approved" ? "approved" : (r.status === "rejected" ? "rejected" : "pending")) + '">' + esc(st) + '</span>' +
              '</div>' + (r.decision_note ? '<div class="req-item__reason">' + esc(r.decision_note) + '</div>' : '') + '</div>';
          }).join("");
      }
    }

    // Info terbaru: jadwal kunjungan minggu ini
    var infoVisits = document.getElementById("info-visits");
    if (infoVisits) {
      var weekStart = mondayOf(new Date());
      var weekEnd = addDays(weekStart, 6);
      var vs = [];
      try {
        var vRes = await window.sb.from("visit_schedules").select("id, visit_date, scheduled_time, client_name, status")
          .eq("employee_id", profile.employeeId)
          .gte("visit_date", dayKey(weekStart))
          .lte("visit_date", dayKey(weekEnd))
          .order("visit_date", { ascending: true })
          .order("scheduled_time", { ascending: true, nullsFirst: false });
        vs = (vRes && vRes.data) ? vRes.data : [];
      } catch (e) { vs = []; }
      if (!vs.length) {
        infoVisits.innerHTML = '<p class="hint" style="margin:0">Tidak ada jadwal kunjungan minggu ini.</p>';
      } else {
        infoVisits.innerHTML = '<p class="muted small" style="margin:0 0 6px;font-weight:600">Jadwal kunjungan minggu ini</p>' +
          vs.map(function (v) {
            var t = v.scheduled_time ? String(v.scheduled_time).slice(0, 5) : "-";
            return '<div class="req-item" style="margin-bottom:6px"><div class="req-item__top">' +
              '<div><div class="req-item__type">' + esc(v.client_name || "Kunjungan") + '</div><div class="req-item__dates"><span>' + esc(v.visit_date) + ' · ' + esc(t) + '</span></div></div>' +
              '<span class="status-badge status-badge--pending">' + esc(v.status || "-") + '</span>' +
              '</div></div>';
          }).join("");
      }
    }
  });
})();
