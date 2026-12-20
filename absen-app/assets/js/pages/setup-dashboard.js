/* Dashboard setup perusahaan (peran supervisor (HR)) — gaya app.css, sama dengan login.
 * Hanya membaca data. Penulisan data ada di masing-masing halaman setup.
 */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function text(id, value) {
    var el = document.getElementById(id);
    if (el) el.textContent = value;
  }

  function firstName(name) {
    return String(name || "").trim().split(/\s+/)[0] || "Kamu";
  }

  function initials(name) {
    var parts = String(name || "").trim().split(/\s+/).filter(Boolean);
    if (!parts.length) return "?";
    var first = parts[0].charAt(0);
    var last = parts.length > 1 ? parts[parts.length - 1].charAt(0) : "";
    return (first + last).toUpperCase();
  }

  var PREV = {
    "Data perusahaan": "Nama legal, NPWP, alamat",
    "Cabang": "Lokasi kantor",
    "Karyawan": "Akun tim",
    "Shift": "Jam kerja",
    "Kalender": "Hari libur",
    "Tarif absensi": "Potongan telat",
    "Gaji karyawan": "Gaji per orang",
    "Peserta absen": "Yang absen"
  };

  var CHECK = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" ' +
    'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
    '<polyline points="5 12.5 10 17.5 19 7"></polyline></svg>';

  function stepCard(step, index) {
    return (
      '<a class="step-card' + (step.done ? " is-done" : "") + '" href="' + esc(step.href) + '">' +
        '<span class="step-check" aria-hidden="true">' + CHECK + "</span>" +
        '<span class="step-body">' +
          '<span class="step-title">' + esc(step.label) + "</span>" +
          '<span class="step-sub">' + esc(step.done ? "Selesai" : (PREV[step.label] || step.hint)) + "</span>" +
        "</span>" +
        '<span class="step-badge">' + (step.done ? "Selesai" : "Langkah " + (index + 1)) + "</span>" +
      "</a>"
    );
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;

    /* Tabbar + panel menu dipasang Nav (satu sumber untuk semua peran). */
    Nav.mount(profile, { active: "/pages/setup/dashboard.html" });

    text("hello", "Halo, " + firstName(profile.fullName));
    var avatar = document.getElementById("btn-account");
    if (avatar) avatar.textContent = initials(profile.fullName);

    var companyId = profile.companyId;
    if (!companyId) {
      Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan.");
      return;
    }

    var setup = await Guard.computeSetup(companyId);
    if (!setup.ok) {
      Ui.alert("load-error", "error", setup.message);
      return;
    }
    /* Simpan hasil supaya tab Beranda langsung pindah ke Dashboard HR
     * begitu setup 8/8. */
    Nav.setSetupDone(companyId, setup.complete);

    var company = setup.company;
    text("company-line", company.name || profile.company.name || "Perusahaan");

    var steps = [
      { label: "Data perusahaan", hint: "Nama legal, NPWP, email tagihan, dan alamat.", href: "/pages/setup/company.html" },
      { label: "Cabang", hint: "Minimal satu cabang aktif dengan titik lokasi.", href: "/pages/setup/branches.html" },
      { label: "Karyawan", hint: "Minimal satu karyawan aktif.", href: "/pages/setup/employees.html" },
      { label: "Shift", hint: "Jam kerja minimal satu shift aktif.", href: "/pages/setup/shifts.html" },
      { label: "Kalender", hint: "Minimal satu hari libur tahun ini.", href: "/pages/setup/calendar.html" },
      { label: "Tarif absensi", hint: "Aturan potongan terlambat dan pulang cepat.", href: "/pages/setup/attendance-policy.html" },
      { label: "Gaji karyawan", hint: "Semua karyawan aktif punya gaji berlaku.", href: "/pages/setup/salary.html" },
      { label: "Peserta absen", hint: "Tandai karyawan yang ikut absensi.", href: "/pages/setup/employees.html" }
    ];
    setup.steps.forEach(function (s, i) {
      if (steps[i]) steps[i].done = Boolean(s.done);
    });

    var doneCount = steps.filter(function (s) { return s.done; }).length;
    var percent = Math.round((doneCount / steps.length) * 100);

    text("percent-badge", percent + "%");

    document.getElementById("checklist").innerHTML = steps.map(stepCard).join("");
    text("done-count", doneCount + "/" + steps.length);
    text("progress-label", doneCount + " dari " + steps.length + " langkah selesai");
    var bar = document.getElementById("progress-bar");
    if (bar) bar.style.width = percent + "%";

    var nextIndex = -1;
    steps.forEach(function (s, i) { if (nextIndex === -1 && !s.done) nextIndex = i; });
    var action = document.getElementById("next-action");

    if (nextIndex === -1) {
      text("next-title", "Semua langkah selesai");
      text("next-hint", "Data dasar perusahaan sudah lengkap. Klik Selesai untuk ke dashboard.");
      if (action) {
        action.href = "/pages/hr/dashboard.html";
        action.textContent = "Selesai";
        action.hidden = false;
      }
    } else {
      var next = steps[nextIndex];
      text("next-title", next.label);
      text("next-hint", next.hint);
      if (action) {
        action.href = next.href;
        action.textContent = "Buka " + next.label.toLowerCase();
        action.hidden = false;
      }
    }

    document.getElementById("stat-chips").innerHTML =
      '<span class="chip"><strong>' + setup.activeEmployees.length + "</strong> karyawan aktif</span>" +
      '<span class="chip"><strong>' + setup.branches.length + "</strong> cabang aktif</span>" +
      '<span class="chip"><strong>' + setup.shifts.length + "</strong> shift aktif</span>" +
      '<span class="chip"><strong>' + setup.holidays.length + "</strong> hari libur " + new Date().getFullYear() + "</span>";

    var sub = setup.subscription;
    var seatText = sub && sub.seats ? sub.seats : "-";
    var endText = sub && sub.current_period_end ? Ui.date(sub.current_period_end) : "-";
    document.getElementById("sub-info").innerHTML =
      '<span class="sub-top"><span class="sub-name">Status langganan</span>' +
        '<span class="sub-badge">' + esc(sub ? sub.status : "Tidak ada data") + "</span></span>" +
      '<span class="sub-desc">Seat terpakai: ' + setup.activeEmployees.length + " / " + esc(seatText) + "</span>" +
      '<span class="sub-desc">Periode berakhir: ' + esc(endText) + "</span>";
  });
})();
