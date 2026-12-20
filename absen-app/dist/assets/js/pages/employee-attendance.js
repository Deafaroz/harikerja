/* Absensi karyawan: status hari ini, tombol masuk/pulang, riwayat 14 hari. */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  var LABEL = {
    scheduled: "Belum absen",
    present: "Hadir",
    late: "Terlambat",
    absent: "Alpha",
    on_leave: "Cuti",
    sick: "Sakit",
    permit: "Izin",
    day_off: "Libur",
    holiday: "Libur nasional"
  };

  var profile = null;
  var day = null;
  var events = [];
  var canAttend = false;
  var credentials = [];
  var visits = [];
  var officeSkip = null;

  function todayStr() {
    return new Date().toISOString().slice(0, 10);
  }

  function timeText(value) {
    if (!value) return "-";
    var d = new Date(value);
    if (isNaN(d.getTime())) return "-";
    return d.toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
  }

  function timeShort(value) {
    if (!value) return "-";
    return String(value).slice(0, 5).replace(":", ".");
  }

  function pillClass(status) {
    if (status === "present" || status === "on_leave" || status === "sick" || status === "permit") return "pill pill--ok";
    if (status === "late") return "pill pill--warn";
    if (status === "absent") return "pill pill--bad";
    return "pill";
  }

  function setMsg(text) {
    var el = document.getElementById("punch-msg");
    if (el) el.textContent = text || "";
  }

  /* Sensor yang sedang berjalan: tampilkan tombol masuk, tombol pulang,
   * atau kartu status bila tidak ada aksi yang bisa dikerjakan. */
  function showIdle(title, descHtml) {
    var idle = document.getElementById("bio-idle-state");
    var idleTitle = document.getElementById("bio-idle-title");
    var idleDesc = document.getElementById("bio-idle-desc");
    if (idleTitle) idleTitle.textContent = title;
    if (idleDesc) idleDesc.innerHTML = descHtml;
    if (idle) idle.hidden = false;
  }

  function setBusy(button, busy, subText) {
    if (!button) return;
    var sub = button.querySelector(".bio-btn__sub");
    if (busy) {
      if (sub) {
        button.dataset.sub = sub.textContent;
        sub.textContent = subText || "Memproses…";
      }
      button.classList.add("is-busy");
      button.disabled = true;
    } else {
      if (sub && button.dataset.sub) sub.textContent = button.dataset.sub;
      button.classList.remove("is-busy");
    }
  }

  function render() {
    var title = document.getElementById("today-title");
    var hint = document.getElementById("today-hint");
    var btnIn = document.getElementById("btn-in");
    var btnOut = document.getElementById("btn-out");
    var idle = document.getElementById("bio-idle-state");
    var dateEl = document.getElementById("page-date");
    if (dateEl) dateEl.textContent = new Date().toLocaleDateString("id-ID", { weekday: "long", day: "numeric", month: "long", year: "numeric" });

    var checkIn = day ? day.first_check_in_at : null;
    var checkOut = day ? day.last_check_out_at : null;

    if (checkIn && checkOut) {
      title.textContent = "Absen selesai";
      hint.textContent = "Masuk " + timeText(checkIn) + " · Pulang " + timeText(checkOut);
    } else if (checkIn) {
      title.textContent = "Sudah masuk " + timeText(checkIn);
      hint.textContent = "Jangan lupa absen pulang sebelum pergi.";
    } else {
      title.textContent = "Belum absen hari ini";
      hint.textContent = "Absen memakai lokasi cabang tempat kamu bertugas.";
    }

    /* Absen wajib sidik jari: tanpa sidik jari terdaftar, sensor dimatikan. */
    var noBio = canAttend && !credentials.length;
    var showIn = canAttend && !noBio && !checkIn;
    var showOut = canAttend && !noBio && Boolean(checkIn) && !checkOut;

    if (btnIn) { btnIn.hidden = !showIn; btnIn.disabled = !showIn; }
    if (btnOut) { btnOut.hidden = !showOut; btnOut.disabled = !showOut; }

    if (showIn || showOut) {
      if (idle) idle.hidden = true;
      return;
    }

    if (noBio) {
      showIdle("Sidik jari belum terdaftar",
        'Absen wajib sidik jari. <a class="link" href="/pages/employee/profile.html">Daftarkan sidik jari di Profil</a> dulu.');
    } else if (!canAttend) {
      showIdle("Kamu bukan peserta absen",
        "Hubungi HR untuk mengaktifkan absensi untuk akun ini.");
    } else if (checkIn && checkOut) {
      showIdle("Absen hari ini selesai",
        "Masuk " + esc(timeText(checkIn)) + " · Pulang " + esc(timeText(checkOut)) + ". Sampai jumpa besok.");
    } else {
      showIdle("Tidak ada aksi absensi aktif",
        "Status kehadiran hari ini sudah tercatat atau sedang memuat data.");
    }
  }

  async function loadStatus() {
    var d = todayStr();
    var dayRes = await Rpc.select("attendance_days", function (q) {
      return q.eq("employee_id", profile.employeeId).eq("work_date", d)
        .select("id, day_status, first_check_in_at, last_check_out_at, late_minutes");
    });
    day = dayRes.ok ? ((dayRes.data || [])[0] || null) : null;

    var evRes = await Rpc.select("attendance_events", function (q) {
      return q.eq("employee_id", profile.employeeId)
        .gte("occurred_at", d + "T00:00:00")
        .order("occurred_at", { ascending: true })
        .select("id, event_type, occurred_at");
    });
    events = evRes.ok ? (evRes.data || []) : [];

    var skipRes = await Rpc.select("office_skip_log", function (q) {
      return q.eq("employee_id", profile.employeeId).eq("work_date", d);
    });
    officeSkip = skipRes.ok ? ((skipRes.data || [])[0] || null) : null;
    render();
  }

  async function loadVisits() {
    if (!profile || !profile.employeeId) return;
    var today = todayStr();
    var res = await window.sb.from('visit_schedules')
      .select('id, client_name, client_address, latitude, longitude, radius_m, purpose, status, visit_date, scheduled_time')
      .eq('employee_id', profile.employeeId)
      .eq('visit_date', today)
      .order('created_at', { ascending: true });
    visits = res.data || [];
    /* Urut jam jadwal; kunjungan tanpa jam tetap di belakang. */
    visits.sort(function (a, b) {
      if (a.scheduled_time && b.scheduled_time) return a.scheduled_time < b.scheduled_time ? -1 : a.scheduled_time > b.scheduled_time ? 1 : 0;
      if (a.scheduled_time) return -1;
      if (b.scheduled_time) return 1;
      return 0;
    });
    // load attendance per visit
    var vaRes = { data: [] };
    if (visits.length) {
      vaRes = await window.sb.from('visit_attendance')
        .select('visit_schedule_id, check_in_at, check_out_at, activity_notes')
        .in('visit_schedule_id', visits.map(function (v) { return v.id; }));
    }
    var vaMap = {};
    (vaRes.data || []).forEach(function (r) { vaMap[r.visit_schedule_id] = r; });
    visits.forEach(function (v) { v.attendance = vaMap[v.id] || null; });

    function bioBtnMarkup(label, variant, cls, visitId) {
      var clsName = variant === 'in' ? 'bio-btn--in' : 'bio-btn--out';
      return '<button class="bio-btn ' + clsName + ' ' + cls + '" data-visit="' + esc(visitId) + '" type="button">' +
        '<span class="bio-btn__ring">' +
          '<span class="bio-btn__scanline"></span>' +
          '<svg class="bio-btn__icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
            '<path d="M12 10a2 2 0 0 0-2 2c0 1.02-.1 2.51-.26 4"/>' +
            '<path d="M14 13.12c0 2.38 0 6.38-1 8.88"/>' +
            '<path d="M17.29 21.02c.12-.6.43-2.3.5-3.02"/>' +
            '<path d="M2 12a10 10 0 0 1 18-6"/>' +
            '<path d="M2 16h.01"/>' +
            '<path d="M21.8 16c.2-2 .131-5.354 0-6"/>' +
            '<path d="M5 19.5C5.5 18 6 15 6 12a6 6 0 0 1 .34-2"/>' +
            '<path d="M8.65 22c.21-.66.45-1.32.57-2"/>' +
            '<path d="M9 6.8a6 6 0 0 1 9 5.2v2"/>' +
          '</svg>' +
        '</span>' +
        '<span class="bio-btn__label">' + esc(label) + '</span>' +
        '<span class="bio-btn__sub">Sentuh sensor sidik jari</span>' +
      '</button>';
    }
    var sec = document.getElementById('visit-section');
    var box = document.getElementById('visit-list');
    var badge = document.getElementById('visit-badge');
    if (!visits.length) { if (sec) sec.hidden = true; return; }
    if (sec) sec.hidden = false;

    var now = new Date();
    function minutesBetween(from, to) {
      if (!from) return null;
      var a = new Date(from);
      var b = to ? new Date(to) : now;
      if (isNaN(a.getTime()) || isNaN(b.getTime())) return null;
      return Math.max(0, Math.round((b - a) / 60000));
    }
    function durText(min) {
      if (min == null) return "–";
      if (min < 60) return min + " mnt";
      var h = Math.floor(min / 60);
      var m = min % 60;
      return h + " j" + (m ? " " + m + " mnt" : "");
    }
    function durShort(min) {
      if (min == null) return "–";
      if (min < 60) return min + " mnt";
      var h = Math.floor(min / 60);
      var m = min % 60;
      return h + "j" + (m ? " " + m + "m" : "");
    }

    var doneCount = 0;
    var totalVisitMin = 0;
    visits.forEach(function (v) {
      var a = v.attendance || {};
      if (a.check_out_at) doneCount += 1;
      var m = minutesBetween(a.check_in_at, a.check_out_at);
      if (m != null) totalVisitMin += m;
    });

    var dayIn = day ? day.first_check_in_at : null;
    var dayOut = day ? day.last_check_out_at : null;
    var anyActive = visits.some(function (v) {
      var a = v.attendance || {};
      return a.check_in_at && !a.check_out_at;
    });
    var allDone = doneCount === visits.length;
    if (badge) {
      badge.className = "vbadge " + (allDone ? "vbadge--done" : ((dayIn || officeSkip) ? "vbadge--live" : "vbadge--idle"));
      badge.textContent = allDone ? "Selesai"
        : (dayIn ? (anyActive ? "Berlangsung" : "Siap jalan")
        : (officeSkip ? "Di jalan" : "Belum mulai"));
    }

    var firstVisitTime = null;
    visits.forEach(function (v) {
      if (!firstVisitTime && v.scheduled_time) firstVisitTime = v.scheduled_time;
    });

    var stats =
      '<div class="vstats">' +
        '<div class="vstat"><span class="vstat__val">' + visits.length + '</span><span class="vstat__lbl">Tempat</span></div>' +
        '<div class="vstat"><span class="vstat__val">' + doneCount + '<span class="vstat__of">/' + visits.length + '</span></span><span class="vstat__lbl">Selesai</span></div>' +
        '<div class="vstat"><span class="vstat__val">' + esc(durShort(totalVisitMin)) + '</span><span class="vstat__lbl">Di lokasi</span></div>' +
      '</div>' +
      (day && day.late_minutes
        ? '<p class="vnote vnote--warn">Telat ' + day.late_minutes + ' menit' +
          (officeSkip && firstVisitTime ? ' · patokan kunjungan 1 pukul ' + esc(timeShort(firstVisitTime)) : '') + '.</p>'
        : '');

    var startChip = dayIn ? '<span class="vchip vchip--ok">Absen masuk</span>'
      : (officeSkip ? '<span class="vchip vchip--live">Kantor dilewati</span>'
      : '<span class="vchip vchip--ghost">Belum absen</span>');

    var startBody;
    if (dayIn) {
      startBody = '<p class="vstep__time">' + esc(timeText(dayIn)) + '</p>';
    } else if (officeSkip) {
      startBody = '<p class="vstep__time vstep__time--muted">Tanpa absen kantor</p>' +
        '<p class="vstep__meta">Alasan: ' + esc(officeSkip.reason) + '</p>' +
        (firstVisitTime ? '<p class="vstep__meta">Patokan masuk: kunjungan 1 pukul ' + esc(timeShort(firstVisitTime)) + '.</p>' : '');
    } else {
      startBody = '<p class="vstep__time vstep__time--muted">Belum absen</p>' +
        (firstVisitTime
          ? '<p class="vstep__meta">Langsung ke kunjungan 1? Lewati kantor. Patokan masuk jadi pukul ' + esc(timeShort(firstVisitTime)) + '.</p>'
          : '') +
        '<div class="skip-form">' +
          '<textarea class="visit-notes skip-form__input" id="skip-reason" rows="2" placeholder="Alasan langsung ke kunjungan..."></textarea>' +
          '<div class="skip-form__actions">' +
            '<button type="button" class="skip-form__btn skip-form__btn--primary" id="btn-office-in">Absen di kantor</button>' +
            '<button type="button" class="skip-form__btn" id="btn-skip-office">Lewati kantor</button>' +
          '</div>' +
        '</div>';
    }

    var startStep =
      '<li class="vstep vstep--start">' +
        '<span class="vstep__rail">' +
          '<span class="vstep__dot vstep__dot--start" aria-hidden="true">' +
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/></svg>' +
          '</span><span class="vstep__line"></span>' +
        '</span>' +
        '<div class="vstep__body">' +
          '<div class="vstep__card">' +
            '<div class="vstep__row">' +
              '<span class="vstep__label">Kantor</span>' + startChip +
            '</div>' +
            startBody +
          '</div>' +
        '</div>' +
      '</li>';

    var visitSteps = visits.map(function (v, i) {
      var a = v.attendance || {};
      var inTime = a.check_in_at ? timeText(a.check_in_at) : null;
      var outTime = a.check_out_at ? timeText(a.check_out_at) : null;
      var checkedIn = Boolean(a.check_in_at);
      var checkedOut = Boolean(a.check_out_at);
      var notes = a.activity_notes || "";
      var duration = durText(minutesBetween(a.check_in_at, a.check_out_at));
      var dotClass = checkedOut ? "vstep__dot--done" : (checkedIn ? "vstep__dot--active" : "");
      var chip = checkedOut
        ? '<span class="vchip vchip--ok">Selesai</span>'
        : (checkedIn ? '<span class="vchip vchip--live">Sedang di sini</span>' : '<span class="vchip vchip--ghost">Belum absen</span>');
      var timeText2 = checkedIn
        ? '<div class="vstep__times"><span>' + esc(inTime) + '</span><span class="vstep__dash">–</span><span>' + esc(outTime || "sekarang") + '</span><span class="vchip vchip--ghost">' + esc(duration) + '</span></div>'
        : '';
      return '<li class="vstep">' +
        '<span class="vstep__rail">' +
          '<span class="vstep__dot vstep__dot--num ' + dotClass + '" aria-hidden="true">' + (i + 1) + '</span>' +
          '<span class="vstep__line"></span>' +
        '</span>' +
        '<div class="vstep__body">' +
          '<div class="vstep__card">' +
            '<div class="vstep__row">' +
              '<span class="vstep__label">' + esc(v.client_name) + '</span>' +
              (i === 0 && day && day.late_minutes ? '<span class="vchip vchip--late">Telat ' + day.late_minutes + ' mnt</span>' : '') +
              chip +
            '</div>' +
            (v.scheduled_time ? '<p class="vstep__meta">Jadwal pukul ' + esc(timeShort(v.scheduled_time)) + '</p>' : '') +
            (v.client_address || v.purpose
              ? '<p class="vstep__meta">' + (v.client_address ? (function () {
                  var mUrl = (v.latitude != null && v.longitude != null)
                    ? 'https://www.google.com/maps?q=' + encodeURIComponent(v.latitude + ',' + v.longitude)
                    : 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(v.client_address);
                  return '<a class="link" href="' + esc(mUrl) + '" target="_blank" rel="noopener noreferrer" style="display:inline-flex;align-items:center;gap:4px"><svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0 1 18 0z"/><circle cx="12" cy="10" r="3"/></svg>' + esc(v.client_address) + '</a>';
                })() : '') + (v.purpose ? (v.client_address ? ' · ' : '') + esc(v.purpose) : '') + '</p>'
              : '') +
            timeText2 +
            (checkedOut
              ? (notes ? '<p class="vstep__note">Catatan: ' + esc(notes) + '</p>' : '')
              : '<textarea class="bio-notes visit-notes" data-visit="' + esc(v.id) + '" placeholder="Tulis catatan kunjungan..." rows="2">' + esc(notes) + '</textarea>') +
            (checkedIn
              ? (checkedOut ? '' : '<div class="vstep__action">' + bioBtnMarkup('Absen Pulang', 'out', 'visit-out', v.id) + '</div>')
              : '<div class="vstep__action">' + bioBtnMarkup('Absen Masuk', 'in', 'visit-in', v.id) + '</div>') +
          '</div>' +
        '</div>' +
      '</li>';
    }).join('');

    var endStep =
      '<li class="vstep vstep--end">' +
        '<span class="vstep__rail">' +
          '<span class="vstep__dot vstep__dot--end" aria-hidden="true">' +
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 21V4h11l-2 4 2 4H5"/></svg>' +
          '</span>' +
        '</span>' +
        '<div class="vstep__body">' +
          '<div class="vstep__card">' +
            '<div class="vstep__row">' +
              '<span class="vstep__label">Pulang</span>' +
              '<span class="vchip ' + (dayOut ? "vchip--ok" : "vchip--ghost") + '">' + (dayOut ? "Tercatat" : "Belum absen") + '</span>' +
            '</div>' +
            '<p class="vstep__time">' + esc(dayOut ? timeText(dayOut) : "-") + '</p>' +
            (dayOut ? '' : '<p class="vstep__meta">Absen pulang kantor lewat sensor di atas.</p>') +
          '</div>' +
        '</div>' +
      '</li>';

    box.innerHTML = stats + '<ol class="vsteps">' + startStep + visitSteps + endStep + '</ol>';

    box.querySelectorAll('.visit-in').forEach(function (btn) {
      btn.addEventListener('click', function () { punchVisit(btn.dataset.visit, 'check_in', btn); });
    });
    box.querySelectorAll('.visit-out').forEach(function (btn) {
      btn.addEventListener('click', function () { punchVisit(btn.dataset.visit, 'check_out', btn); });
    });
    var skipBtn = document.getElementById('btn-skip-office');
    if (skipBtn) skipBtn.addEventListener('click', function () { skipOffice(skipBtn); });
    var officeInBtn = document.getElementById('btn-office-in');
    if (officeInBtn) {
      if (!canAttend || !credentials.length) {
        officeInBtn.hidden = true;
      } else {
        officeInBtn.addEventListener('click', function () {
          var mainBtn = document.getElementById('btn-in');
          if (mainBtn) mainBtn.click();
        });
      }
    }
  }

  async function skipOffice(button) {
    var input = document.getElementById('skip-reason');
    var reason = input ? input.value.trim() : '';
    if (reason.length < 5) {
      setMsg('Isi alasan dulu, minimal 5 huruf.');
      if (input) input.focus();
      return;
    }
    setMsg('');
    button.disabled = true;
    button.textContent = 'Menyimpan…';
    var res = await Rpc.call('rpc_skip_office', { p_reason: reason });
    button.disabled = false;
    button.textContent = 'Lewati kantor';
    if (!res.ok) { setMsg(res.message || 'Gagal melewati kantor.'); return; }
    setMsg('Kantor dilewati. Patokan masuk memakai jam kunjungan pertama.');
    await loadStatus();
    await loadVisits();
  }

  async function punchVisit(visitId, type, button) {
    if (!canAttend) { setMsg('Kamu tidak terdaftar sebagai peserta absen.'); return; }
    if (!credentials.length) { setMsg('Sidik jari belum terdaftar.'); return; }
    if (!window.Biometrik || !window.Biometrik.assertFingerprint) { setMsg('Modul sidik jari belum tersedia.'); return; }
    setMsg('');
    setBusy(button, true, 'Memeriksa sidik jari…');
    var bio = await window.Biometrik.assertFingerprint();
    if (!bio.ok) { setBusy(button, false); setMsg(bio.message || 'Sidik jari gagal.'); render(); return; }
    setBusy(button, true, 'Mengirim…');
    var coords = await position();
    var notesEl = document.querySelector('textarea[data-visit="' + visitId + '"]');
    var params = {
      p_visit_schedule_id: visitId,
      p_event_type: type,
      p_client_event_id: uuid(),
      p_credential_id: bio.credentialId,
      p_activity_notes: notesEl ? notesEl.value.trim() : null
    };
    if (coords) { params.p_latitude = coords.latitude; params.p_longitude = coords.longitude; params.p_accuracy_m = coords.accuracy; }
    var res = await Rpc.call('rpc_visit_punch', params);
    setBusy(button, false);
    if (!res.ok) { setMsg(res.message || 'Absen kunjungan gagal.'); render(); return; }
    var data = res.data || {};
    setMsg(type === 'check_in' ? 'Absen masuk kunjungan tercatat.' : 'Absen pulang kunjungan tercatat.');
    await loadStatus();
    await loadHistory();
    await loadVisits();
  }

  async function loadHistory() {
    var box = document.getElementById("history");
    var from = new Date();
    from.setDate(from.getDate() - 13);
    var res = await Rpc.select("attendance_days", function (q) {
      return q.eq("employee_id", profile.employeeId)
        .gte("work_date", from.toISOString().slice(0, 10))
        .order("work_date", { ascending: false })
        .select("id, work_date, day_status, first_check_in_at, last_check_out_at, late_minutes");
    });
    if (!res.ok) {
      box.innerHTML = '<p class="hint">' + esc(res.message) + "</p>";
      return;
    }
    var rows = res.data || [];
    if (!rows.length) {
      box.innerHTML = '<p class="hint">Belum ada data kehadiran.</p>';
      return;
    }
    box.innerHTML = rows.map(function (r) {
      var times = r.first_check_in_at
        ? (timeText(r.first_check_in_at) + " – " + (r.last_check_out_at ? timeText(r.last_check_out_at) : "…"))
        : "Tidak ada jam";
      var late = r.late_minutes ? " · telat " + r.late_minutes + " mnt" : "";
      return '<div class="row">' +
        "<div><b>" + esc(Ui.date(r.work_date)) + "</b><small>" + esc(times) + esc(late) + "</small></div>" +
        '<span class="' + pillClass(r.day_status) + '">' + esc(LABEL[r.day_status] || r.day_status || "-") + "</span>" +
        "</div>";
    }).join("");
  }

  function position() {
    return new Promise(function (resolve) {
      if (!navigator.geolocation) return resolve(null);
      var done = false;
      var timer = setTimeout(function () {
        if (!done) { done = true; resolve(null); }
      }, 8000);
      navigator.geolocation.getCurrentPosition(function (pos) {
        if (done) return;
        done = true;
        clearTimeout(timer);
        resolve(pos.coords);
      }, function () {
        if (done) return;
        done = true;
        clearTimeout(timer);
        resolve(null);
      }, { enableHighAccuracy: true, timeout: 8000, maximumAge: 0 });
    });
  }

  function uuid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, function (c) {
      var r = Math.random() * 16 | 0;
      var v = c === "x" ? r : (r & 0x3 | 0x8);
      return v.toString(16);
    });
  }

  async function loadCredentials() {
    var res = await window.sb.from("webauthn_credentials")
      .select("id, credential_id, device_label")
      .eq("employee_id", profile.employeeId)
      .is("revoked_at", null);
    credentials = res.error ? [] : (res.data || []);
  }

  async function punch(type, button) {
    if (!canAttend) {
      setMsg("Kamu tidak terdaftar sebagai peserta absen. Hubungi HR untuk mengaktifkan.");
      return;
    }
    if (!credentials.length) {
      setMsg("Sidik jari belum terdaftar. Daftarkan dulu di halaman Profil.");
      return;
    }
    if (!window.Biometrik || !window.Biometrik.assertFingerprint) {
      setMsg("Modul sidik jari belum tersedia.");
      return;
    }
    setMsg("");
    setBusy(button, true, "Memeriksa sidik jari…");
    var bio = await window.Biometrik.assertFingerprint();
    if (!bio.ok) {
      setBusy(button, false);
      setMsg(bio.message || "Sidik jari gagal diverifikasi.");
      render();
      return;
    }
    setBusy(button, true, "Mengirim…");
    var coords = await position();
    var params = {
      p_client_event_id: uuid(),
      p_event_type: type,
      p_source: "mobile",
      p_credential_id: bio.credentialId
    };
    if (coords) {
      params.p_latitude = coords.latitude;
      params.p_longitude = coords.longitude;
      params.p_accuracy_m = coords.accuracy;
    }
    var res = await Rpc.call("rpc_punch", params);
    setBusy(button, false);
    if (!res.ok) {
      setMsg(res.message || "Absen gagal. Coba lagi.");
      render();
      return;
    }
    var data = res.data || {};
    if (data.status === "duplicate") {
      setMsg("Absen ini sudah tercatat sebelumnya.");
    } else {
      setMsg(type === "check_in" ? "Absen masuk tercatat." : "Absen pulang tercatat.");
    }
    await loadStatus();
    await loadHistory();
    await loadVisits();
  }

  Guard.requireAuth({ roles: ["employee", "supervisor"] }).then(async function (p) {
    if (!p) return;
    profile = p;
    Nav.mount(profile, { active: "/pages/employee/attendance.html" });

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
    canAttend = Guard.canAttend(profile);
    await loadCredentials();
    if (!canAttend) {
      Ui.alert("load-error", "info", "Kamu tidak terdaftar sebagai peserta absen. Hubungi HR untuk mengaktifkan.");
    }

    await loadStatus();
    await loadHistory();
    await loadVisits();

    document.getElementById("btn-in").addEventListener("click", function () { punch("check_in", this); });
    document.getElementById("btn-out").addEventListener("click", function () { punch("check_out", this); });
  });
})();
