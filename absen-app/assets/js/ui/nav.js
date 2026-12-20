/* Navigasi bersama: tabbar bawah + kartu mengambang di atasnya + panel menu.
 * Susunan menu per peran ada di satu tempat ini.
 *   Karyawan : Beranda · Absensi · Cuti · Profil
 *   HR       : Beranda · Rekap · Persetujuan · Profil
 * Kartu "Absen" hanya muncul untuk karyawan yang ditandai peserta absen.
 * Kartu "Persetujuan" hanya muncul untuk HR dan hanya bila ada yang menunggu.
 */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function isHr(profile) {
    return profile.role === "supervisor";
  }

  /* Beranda supervisor/hr_admin: halaman setup selama 8 langkah belum selesai,
   * lalu pindah ke Dashboard HR setelah 8/8. Superadmin → ringkasan tenant. */
  function homeHref(profile, setupDone) {
    if (profile.isSuperadmin && !profile.role) return "/pages/platform/overview.html";
    if (profile.role === "supervisor") {
      if (isHrUser(profile) && !setupDone) return "/pages/setup/dashboard.html";
      return "/pages/hr/dashboard.html";
    }
    return "/pages/employee/dashboard.html";
  }

  /* Hasil cek setup disimpan sebentar (5 menit) supaya tiap halaman tidak
   * menghitung 8 langkah lagi. */
  var SETUP_KEY = "nav.setup.";
  var SETUP_TTL = 5 * 60 * 1000;

  function cachedSetup(companyId) {
    if (!companyId) return null;
    try {
      var raw = window.sessionStorage.getItem(SETUP_KEY + companyId);
      if (!raw) return null;
      var data = JSON.parse(raw);
      if (!data || typeof data.done !== "boolean") return null;
      if (Date.now() - data.at > SETUP_TTL) return null;
      return data.done;
    } catch (e) {
      return null;
    }
  }

  function saveSetup(companyId, done) {
    if (!companyId) return;
    try {
      window.sessionStorage.setItem(SETUP_KEY + companyId,
        JSON.stringify({ done: Boolean(done), at: Date.now() }));
    } catch (e) { /* mode privat: abaikan */ }
  }

  /* Tab "Setup" hanya muncul selama 8 langkah belum selesai, supaya pekerjaan
   * setup selalu satu ketukan dari mana saja. Setelah 8/8 tab ini hilang dan
   * ringkasan setup pindah ke panel menu. */
  function setupTab() {
    return {
      href: "/pages/setup/dashboard.html",
      match: "/pages/setup/",
      icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h9M18 7h2M4 17h5M13 17h7"/><circle cx="16" cy="7" r="2"/><circle cx="11" cy="17" r="2"/></svg>',
      label: "Setup"
    };
  }

  function baseTabs(profile, setupDone) {
    if (profile.isSuperadmin && !profile.role) {
      return [
        { href: "/pages/platform/overview.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18 14 14 0 0 1 0-18"/></svg>', label: "Ringkasan" }
      ];
    }
    if (profile.role === "supervisor") {
      var home = { href: homeHref(profile, setupDone), icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/></svg>', label: "Beranda" };
      var sup = [home];
      sup.push({ href: "/pages/employee/leave.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>', label: "Pengajuan" });
      /* Tab Absensi hanya untuk supervisor yang juga peserta absen. */
      if (window.Guard && Guard.canAttend(profile)) {
        sup.push({ href: "/pages/employee/attendance.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>', label: "Absensi" });
      }
      sup.push({ href: "/pages/hr/visits.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.5-7-12a7 7 0 1 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="9" r="2.5"/></svg>', label: "Kunjungan" });
      sup.push({ href: "/pages/hr/attendance-recap.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4h6v3H9z"/><path d="M9 11h6M9 15h6"/></svg>', label: "Rekap" });
      return sup;
    }
    return [
      { href: "/pages/employee/dashboard.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/></svg>', label: "Beranda" },
      { href: "/pages/employee/leave.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>', label: "Pengajuan" },
      { href: "/pages/employee/attendance.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>', label: "Absensi" },
      { href: "/pages/employee/visits.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.5-7-12a7 7 0 1 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="9" r="2.5"/></svg>', label: "Kunjungan" },
      { href: "/pages/hr/attendance-recap.html", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4h6v3H9z"/><path d="M9 11h6M9 15h6"/></svg>', label: "Rekap" }
    ];
  }

  /* Isi panel menu. Link yang sudah ada di tabbar tidak diulang di sini
   * supaya daftar tetap pendek. */
  function sheetGroups(profile, setupDone) {
    if (profile.isSuperadmin && !profile.role) {
      return [
        { label: "Platform", links: [
          { href: "/pages/platform/overview.html", text: "Ringkasan Tenant" },
          { href: "/pages/platform/billing.html", text: "Tagihan" }
        ]}
      ];
    }

    var setupLinks = [
      { href: "/pages/setup/company.html", text: "Data perusahaan", requiredCap: (window.Capabilities && window.Capabilities.COMPANY_SETUP_WRITE) || 'company.setup.write' },
      { href: "/pages/setup/branches.html", text: "Cabang", requiredCap: (window.Capabilities && window.Capabilities.BRANCHES_MANAGE) || 'branches.manage' },
      { href: "/pages/setup/employees.html", text: "Karyawan" },
      { href: "/pages/setup/import-employees.html", text: "Import karyawan" },
      { href: "/pages/setup/shifts.html", text: "Shift" },
      { href: "/pages/setup/calendar.html", text: "Kalender", requiredCap: (window.Capabilities && window.Capabilities.CALENDAR_MANAGE) || 'calendar.manage' },
      { href: "/pages/setup/attendance-policy.html", text: "Tarif absensi" },
      { href: "/pages/setup/salary.html", text: "Gaji karyawan" }
    ];
    // Saring link setup berdasarkan capability user.
    if (window.Permissions && typeof window.Permissions.hasCapability === "function") {
      setupLinks = setupLinks.filter(function (link) {
        return window.Permissions.hasCapability(profile, link.requiredCap);
      });
    }
    if (setupDone) {
      setupLinks.unshift({ href: "/pages/setup/dashboard.html", text: "Ringkasan setup" });
    }

    var mineLinks = [];
    if (window.Guard && Guard.canAttend(profile)) {
      mineLinks.push({ href: "/pages/employee/attendance.html", text: "Absensi & riwayat" });
    }
    mineLinks.push({ href: "/pages/employee/leave.html", text: "Cuti & izin" });
    var mine = { label: "Absensi saya", links: mineLinks };

    if (profile.role === "supervisor") {
      var isHr = window.Permissions && typeof window.Permissions.hasCapability === "function"
        ? window.Permissions.hasCapability(profile, 'hr.manage')
        : (profile.division_code === "HR");
      var groups = [];
      if (isHr) groups.push({ label: "Setup", links: setupLinks });
      if (setupDone) {
        var ops = [
          { href: "/pages/hr/dashboard.html", text: isHr ? "Dashboard HR" : "Dashboard" }
        ];
        if (setupDone) {
          ops.push({ href: "/pages/hr/attendance-recap.html", text: "Rekap absensi" });
        }
        ops.push({ href: "/pages/setup/schedule.html", text: "Jadwal harian" });
        ops.push({ href: "/pages/hr/visits.html", text: "Kunjungan" });
        if (isHr) {
          ops.splice(2, 0, { href: "/pages/hr/employees.html", text: "Data karyawan" });
          ops.push({ href: "/pages/hr/payroll.html", text: "Payroll" });
        }
        groups.push({ label: "Operasional", links: ops });
      }
      groups.push(mine);
      return groups;
    }

    return [{ label: "Absensi saya", links: [
      { href: "/pages/employee/visits.html", text: "Kunjungan" }
    ] }];
  }

  /* ===== Menu supervisor (HRD): bottom-sheet dengan pin "Sering Diakses",
   * pencarian instan, dan kategori akordeon. Pin disimpan di localStorage. ===== */
  var HKS_PIN_KEY = "harikerja_hris_pinned_menus_v1";
  var HKS_MAX_PINS = 5;
  var HKS_DEFAULT_PINS = ["dashboard", "rekap", "approvals", "employees"];

  var HKS_ICONS = {
    dashboard: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/></svg>',
    rekap: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M9 5H7a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2M9 5a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2M9 5a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2m-6 9 2 2 4-4"/></svg>',
    approvals: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M8 12l3 3 5-6"/></svg>',
    schedule: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>',
    visits: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.5-7-12a7 7 0 1 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="9" r="2.5"/></svg>',
    setup: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M9 12l2 2 4-4m5.618-4.016A11.955 11.955 0 0 1 12 2.944a11.955 11.955 0 0 1-8.618 3.04A12.02 12.02 0 0 0 3 9c0 5.591 3.824 10.29 9 11.622 5.176-1.332 9-6.03 9-11.622 0-1.042-.133-2.052-.382-3.016z"/></svg>',
    company: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M19 21V5a2 2 0 0 0-2-2H7a2 2 0 0 0-2 2v16m14 0h2m-2 0h-5m-9 0H3m2 0h5M9 7h1m-1 4h1m4-4h1m-1 4h1m-5 10v-5a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v5m-4 0h4"/></svg>',
    branches: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M17.657 16.657L13.414 20.9a1.998 1.998 0 0 1-2.827 0l-4.244-4.243a8 8 0 1 1 11.314 0z"/><circle cx="12" cy="11" r="3"/></svg>',
    employees: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M17 20h5v-2a3 3 0 0 0-5.356-1.857M17 20H7m10 0v-2c0-.656-.126-1.283-.356-1.857M7 20H2v-2a3 3 0 0 1 5.356-1.857M7 20v-2c0-.656.126-1.283.356-1.857m0 0a5.002 5.002 0 0 1 9.288 0M15 7a3 3 0 1 1-6 0 3 3 0 0 1 6 0z"/></svg>',
    hrEmployees: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="8" r="3"/><path d="M3 20c0-3 3-5 6-5s6 2 6 5"/><circle cx="17" cy="9" r="2.5"/><path d="M21 20c0-2.5-2-4-4-4"/></svg>',
    import: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4 16v1a3 3 0 0 0 3 3h10a3 3 0 0 0 3-3v-1m-4-8-4-4m0 0L8 8m4-4v12"/></svg>',
    shifts: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/></svg>',
    calendar: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/></svg>',
    policy: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 8c-1.657 0-3 .895-3 2s1.343 2 3 2 3 .895 3 2-1.343 2-3 2m0-8c1.11 0 2.08.402 2.599 1M12 8V7m0 1v8m0 0v1m0-1c-1.11 0-2.08-.402-2.599-1M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"/></svg>',
    salary: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="12" cy="12" r="2.5"/><path d="M6 12h.01M18 12h.01"/></svg>',
    payroll: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M6 3h12v18l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6M9 16h4"/></svg>',
    attendance: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>',
    leave: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/><path d="M9 15l2 2 4-4"/></svg>',
    pin: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M16 3H8v2h1v5l-2 2v2h4v7l1 1 1-1v-7h4v-2l-2-2V5h1V3z"/></svg>',
    pinOff: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M16 3H8v2h1v5l-2 2v2h4v7l1 1 1-1v-7h4v-2l-2-2V5h1V3z"/></svg>',
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><path d="M21 21l-4.35-4.35"/></svg>',
    chev: '<svg class="hksheet__chev" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M19 9l-7 7-7-7"/></svg>'
  };

  function hksCan(profile, cap) {
    if (!cap) return true;
    if (window.Permissions && typeof window.Permissions.hasCapability === "function") {
      return window.Permissions.hasCapability(profile, cap);
    }
    return profile.division_code === "HR";
  }

  /* Kategori menu supervisor. Hanya berisi halaman yang memang ada di aplikasi.
   * Item operasional disembunyikan selama setup 8 langkah belum selesai. */
  function hksCategories(profile, setupDone) {
    var caps = window.Capabilities || {};
    var isHr = hksCan(profile, caps.HR_MANAGE || "hr.manage");
    var canAttend = !!(window.Guard && Guard.canAttend(profile));
    var cats = [];

    if (setupDone) {
      cats.push({ id: "ops", title: "Operasional Harian", items: [
        { id: "dashboard", title: isHr ? "Dashboard HR" : "Dashboard", desc: "Ringkasan kehadiran, tim & analitik", href: "/pages/hr/dashboard.html", icon: "dashboard" },
        { id: "rekap", title: "Rekap Absensi", desc: "Log masuk, pulang & keterlambatan harian", href: "/pages/hr/attendance-recap.html", icon: "rekap" },
        { id: "approvals", title: "Persetujuan", desc: "Cuti, izin & lembur yang menunggu", href: "/pages/hr/approvals.html", icon: "approvals" },
        { id: "schedule", title: "Jadwal Harian", desc: "Atur jadwal kerja tim per tanggal", href: "/pages/setup/schedule.html", icon: "schedule" },
        { id: "visits", title: "Kunjungan", desc: "Pantau kunjungan & lokasi tim", href: "/pages/hr/visits.html", icon: "visits" }
      ] });
    }

    /* Organisasi & Karyawan serta Waktu & Penggajian hanya untuk supervisor
     * divisi HR. Supervisor non-HR tidak melihat kedua kategori ini. */
    if (isHr) {
      var org = [];
      if (setupDone) org.push({ id: "setup", title: "Ringkasan Setup", desc: "Checklist kelengkapan konfigurasi awal", href: "/pages/setup/dashboard.html", icon: "setup" });
      if (hksCan(profile, caps.COMPANY_SETUP_WRITE || "company.setup.write")) org.push({ id: "company", title: "Data Perusahaan", desc: "Profil legal, alamat pusat & NPWP", href: "/pages/setup/company.html", icon: "company" });
      if (hksCan(profile, caps.BRANCHES_MANAGE || "branches.manage")) org.push({ id: "branches", title: "Cabang", desc: "Titik lokasi kantor & radius GPS", href: "/pages/setup/branches.html", icon: "branches" });
      org.push({ id: "employees", title: "Karyawan", desc: "Direktori pegawai & peserta absen", href: "/pages/setup/employees.html", icon: "employees" });
      org.push({ id: "hrEmployees", title: "Data Karyawan", desc: "Kelola pegawai, divisi & status aktif", href: "/pages/hr/employees.html", icon: "hrEmployees" });
      org.push({ id: "import", title: "Import Karyawan", desc: "Unggah data karyawan massal Excel/CSV", href: "/pages/setup/import-employees.html", icon: "import" });
      if (org.length) cats.push({ id: "org", title: "Organisasi & Karyawan", items: org });

      var pay = [
        { id: "shifts", title: "Shift", desc: "Pola jam kerja & toleransi telat", href: "/pages/setup/shifts.html", icon: "shifts" }
      ];
      if (hksCan(profile, caps.CALENDAR_MANAGE || "calendar.manage")) pay.push({ id: "calendar", title: "Kalender", desc: "Hari libur nasional & cuti bersama", href: "/pages/setup/calendar.html", icon: "calendar" });
      pay.push({ id: "policy", title: "Tarif Absensi", desc: "Denda telat, uang makan & lembur", href: "/pages/setup/attendance-policy.html", icon: "policy" });
      pay.push({ id: "salary", title: "Gaji Karyawan", desc: "Gaji pokok, tunjangan & potongan", href: "/pages/setup/salary.html", icon: "salary" });
      if (setupDone) pay.push({ id: "payroll", title: "Payroll", desc: "Hitung & kunci gaji periode", href: "/pages/hr/payroll.html", icon: "payroll" });
      cats.push({ id: "pay", title: "Waktu & Penggajian", items: pay });
    }

    var mine = [];
    if (canAttend) mine.push({ id: "attendance", title: "Absensi & Riwayat", desc: "Absen masuk, pulang & riwayat", href: "/pages/employee/attendance.html", icon: "attendance" });
    mine.push({ id: "leave", title: "Cuti & Izin", desc: "Ajukan cuti & izin pribadi", href: "/pages/employee/leave.html", icon: "leave" });
    cats.push({ id: "mine", title: "Absensi Saya", items: mine });

    return cats;
  }

  function hksInitials(name) {
    var parts = String(name || "").trim().split(/\s+/).filter(Boolean);
    if (!parts.length) return "HK";
    return (parts[0].charAt(0) + (parts[1] ? parts[1].charAt(0) : "")).toUpperCase();
  }

  function hksSheetHtml(profile) {
    var caps = window.Capabilities || {};
    var isHr = hksCan(profile, caps.HR_MANAGE || "hr.manage");
    var roleLabel = isHr ? "HRD & Admin" : (window.Profile && window.Profile.roleLabel ? window.Profile.roleLabel(profile.role) : "Supervisor");
    var company = profile.company && profile.company.name ? profile.company.name : "";
    return '<div class="hksheet__head">' +
      '<button type="button" class="hksheet__grab" id="hks-grab" aria-label="Tutup menu"><span></span></button>' +
      '<div class="hksheet__top">' +
        '<div class="hksheet__user">' +
          '<div class="hksheet__avatar" aria-hidden="true">' + esc(hksInitials(profile.fullName)) + '</div>' +
          '<div class="hksheet__who">' +
            '<div class="hksheet__name">' + esc(profile.fullName || "Menu") + '</div>' +
            '<div class="hksheet__role"><span>' + esc(roleLabel) + '</span>' +
              (company ? '<span>&bull;</span><span>' + esc(company) + '</span>' : '') +
            '</div>' +
          '</div>' +
        '</div>' +
        '<button type="button" class="hksheet__close" id="nav-close">Tutup</button>' +
      '</div>' +
      '<div class="hksheet__search">' +
        HKS_ICONS.search +
        '<input id="hks-search" type="search" placeholder="Cari menu, fitur, atau pengaturan..." autocomplete="off" aria-label="Cari menu">' +
        '<button type="button" class="hksheet__clear" id="hks-clear" hidden aria-label="Hapus pencarian">&times;</button>' +
      '</div>' +
    '</div>' +
    '<div class="hksheet__body" id="hks-body"></div>' +
    '<div class="hksheet__toast" id="hks-toast" hidden></div>' +
    '<div class="hksheet__foot">' +
      '<button type="button" class="hksheet__footbtn" data-nav-reload>Muat ulang aplikasi</button>' +
      '<button type="button" class="hksheet__footbtn hksheet__footbtn--out" id="nav-logout">Keluar</button>' +
    '</div>';
  }

  function setupHrisSheet(sheet, profile, getState) {
    var body = sheet.querySelector("#hks-body");
    var input = sheet.querySelector("#hks-search");
    var clearBtn = sheet.querySelector("#hks-clear");
    var toastEl = sheet.querySelector("#hks-toast");
    var ui = { search: "", editPin: false, open: {}, pins: null };

    function allItems() {
      var out = [];
      hksCategories(profile, getState().setupDone).forEach(function (cat) {
        cat.items.forEach(function (it) { out.push(it); });
      });
      return out;
    }

    function currentPins(all) {
      if (ui.pins === null) {
        var saved = null;
        try { saved = JSON.parse(window.localStorage.getItem(HKS_PIN_KEY) || "null"); } catch (e) { saved = null; }
        ui.pins = Array.isArray(saved) ? saved : HKS_DEFAULT_PINS.slice();
      }
      var ids = all.map(function (it) { return it.id; });
      var out = [];
      ui.pins.forEach(function (id) {
        if (ids.indexOf(id) !== -1 && out.indexOf(id) === -1) out.push(id);
      });
      return out.slice(0, HKS_MAX_PINS);
    }

    function savePins(pins) {
      ui.pins = pins.slice();
      try { window.localStorage.setItem(HKS_PIN_KEY, JSON.stringify(ui.pins)); } catch (e) { /* mode privat */ }
    }

    var toastTimer = null;
    function toast(msg) {
      if (!toastEl) return;
      toastEl.textContent = msg;
      toastEl.hidden = false;
      clearTimeout(toastTimer);
      toastTimer = setTimeout(function () { toastEl.hidden = true; }, 1900);
    }

    function findItem(all, id) {
      for (var i = 0; i < all.length; i++) { if (all[i].id === id) return all[i]; }
      return null;
    }

    function render() {
      if (!body) return;
      var state = getState();
      var list = hksCategories(profile, state.setupDone);
      var all = [];
      list.forEach(function (cat) { cat.items.forEach(function (it) { all.push(it); }); });
      var pins = currentPins(all);
      var q = ui.search.trim().toLowerCase();
      var html = "";

      if (!q) {
        var pinnedHtml = pins.map(function (id) {
          var it = findItem(all, id);
          if (!it) return "";
          var on = it.href === state.active;
          return '<div class="hksheet__pin">' +
            '<a class="hksheet__pinlink' + (on ? " is-active" : "") + '" href="' + esc(it.href) + '"' + (on ? ' aria-current="page"' : "") + '>' +
              '<span class="hksheet__pinicon" aria-hidden="true">' + (HKS_ICONS[it.icon] || "") + '</span>' +
              '<span>' + esc(it.title) + '</span>' +
            '</a>' +
            (ui.editPin ? '<button type="button" class="hksheet__unpin" data-hks-unpin="' + esc(id) + '" title="Lepas pin ' + esc(it.title) + '" aria-label="Lepas pin ' + esc(it.title) + '">&times;</button>' : "") +
          '</div>';
        }).join("");
        html += '<div class="hksheet__pinned">' +
          '<div class="hksheet__pinhead">' +
            '<div class="hksheet__pinlabel">' + HKS_ICONS.pin + ' Sering Diakses <span class="hksheet__pincount">(' + pins.length + '/' + HKS_MAX_PINS + ')</span></div>' +
            '<button type="button" class="hksheet__editbtn' + (ui.editPin ? " is-on" : "") + '" data-hks-edit>' + (ui.editPin ? "Selesai" : "Atur Pin") + '</button>' +
          '</div>' +
          (pins.length
            ? '<div class="hksheet__pins">' + pinnedHtml + '</div>'
            : '<div class="hksheet__empty">Belum ada menu yang disematkan. Ketuk ikon pin di daftar bawah untuk menambahkan.</div>') +
        '</div>';
      }

      var total = 0;
      var accHtml = list.map(function (cat) {
        var items = cat.items.filter(function (it) {
          return !q || it.title.toLowerCase().indexOf(q) !== -1 || it.desc.toLowerCase().indexOf(q) !== -1;
        });
        if (!items.length) return "";
        total += items.length;
        var open = q ? true : (ui.open[cat.id] !== undefined ? ui.open[cat.id] : cat.id === "ops");
        var rows = items.map(function (it) {
          var on = it.href === state.active;
          var isPinned = pins.indexOf(it.id) !== -1;
          var badge = (it.id === "approvals" && state.pending > 0)
            ? '<span class="hksheet__badge">' + state.pending + ' Baru</span>' : "";
          return '<div class="hksheet__row">' +
            '<a class="hksheet__item' + (on ? " is-active" : "") + '" href="' + esc(it.href) + '"' + (on ? ' aria-current="page"' : "") + '>' +
              '<span class="hksheet__itemicon" aria-hidden="true">' + (HKS_ICONS[it.icon] || "") + '</span>' +
              '<span class="hksheet__itemtext">' +
                '<span class="hksheet__itemtitle"><span>' + esc(it.title) + '</span>' + badge + '</span>' +
                '<span class="hksheet__itemdesc">' + esc(it.desc) + '</span>' +
              '</span>' +
            '</a>' +
            '<button type="button" class="hksheet__pinbtn' + (isPinned ? " is-on" : "") + '" data-hks-pin="' + esc(it.id) + '" title="' +
              (isPinned ? "Lepas dari Sering Diakses" : "Sematkan ke Sering Diakses") + '" aria-label="' +
              (isPinned ? "Lepas pin " : "Sematkan pin ") + esc(it.title) + '">' +
              (isPinned ? HKS_ICONS.pin : HKS_ICONS.pinOff) + '</button>' +
          '</div>';
        }).join("");
        return '<div class="hksheet__cat' + (open ? " is-open" : "") + '">' +
          '<button type="button" class="hksheet__catbtn" data-hks-acc="' + esc(cat.id) + '" aria-expanded="' + (open ? "true" : "false") + '">' +
            '<span class="hksheet__cattitle">' + esc(cat.title) + '<span class="hksheet__count">' + items.length + '</span></span>' +
            HKS_ICONS.chev +
          '</button>' +
          '<div class="hksheet__acc"><div class="hksheet__accin"><div class="hksheet__items">' + rows + '</div></div></div>' +
        '</div>';
      }).join("");

      if (q && total === 0) {
        html += '<div class="hksheet__noresult">' +
          '<div class="hksheet__noresico">' + HKS_ICONS.search + '</div>' +
          '<b>Menu tidak ditemukan</b>' +
          '<p>Tidak ada modul yang cocok dengan kata kunci "' + esc(ui.search.trim()) + '".</p>' +
          '<button type="button" class="hksheet__reset" data-hks-reset>Reset Pencarian</button>' +
        '</div>';
      } else {
        html += accHtml;
      }

      body.innerHTML = html;
      if (clearBtn) clearBtn.hidden = !input || !input.value;
    }

    function togglePin(id) {
      var all = allItems();
      var it = findItem(all, id);
      if (!it) return;
      var pins = currentPins(all);
      var idx = pins.indexOf(id);
      if (idx > -1) {
        pins.splice(idx, 1);
        savePins(pins);
        toast("Dilepas: " + it.title);
      } else {
        if (pins.length >= HKS_MAX_PINS) {
          toast("Maksimal " + HKS_MAX_PINS + " menu dapat dipin");
          return;
        }
        pins.push(id);
        savePins(pins);
        toast("Disematkan: " + it.title);
      }
      render();
    }

    if (body) {
      body.addEventListener("click", function (ev) {
        var t = ev.target && ev.target.closest ? ev.target.closest("[data-hks-pin],[data-hks-unpin],[data-hks-acc],[data-hks-edit],[data-hks-reset]") : null;
        if (!t) return;
        if (t.hasAttribute("data-hks-pin")) {
          ev.preventDefault();
          togglePin(t.getAttribute("data-hks-pin"));
          return;
        }
        if (t.hasAttribute("data-hks-unpin")) {
          ev.preventDefault();
          ev.stopPropagation();
          togglePin(t.getAttribute("data-hks-unpin"));
          return;
        }
        if (t.hasAttribute("data-hks-acc")) {
          var id = t.getAttribute("data-hks-acc");
          var catEl = t.closest(".hksheet__cat");
          if (!catEl) return;
          var isOpen = catEl.classList.toggle("is-open");
          t.setAttribute("aria-expanded", isOpen ? "true" : "false");
          ui.open[id] = isOpen;
          return;
        }
        if (t.hasAttribute("data-hks-edit")) {
          ui.editPin = !ui.editPin;
          render();
          return;
        }
        if (t.hasAttribute("data-hks-reset")) {
          resetSearch();
        }
      });
    }

    function resetSearch() {
      ui.search = "";
      if (input) { input.value = ""; input.focus(); }
      if (clearBtn) clearBtn.hidden = true;
      render();
    }

    if (input) {
      input.addEventListener("input", function () {
        ui.search = input.value;
        if (clearBtn) clearBtn.hidden = !input.value;
        render();
      });
    }
    if (clearBtn) {
      clearBtn.addEventListener("click", function () {
        ui.search = "";
        if (input) { input.value = ""; input.focus(); }
        clearBtn.hidden = true;
        render();
      });
    }

    render();
    return {
      refresh: render,
      open: function () { resetSearch(); }
    };
  }

  var HOME_ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/></svg>';

  /* Susunan tab. Tab Setup tampil di halaman setup agar menu tidak hilang. */
  function tabs(profile, setupDone, active) {
    var list = baseTabs(profile, setupDone);
    var onSetupPage = !!(active && String(active).indexOf("/pages/setup/") === 0);
    if (profile.role === "supervisor" && onSetupPage && !setupDone) {
      /* Halaman setup harus selalu punya tab Beranda dan Setup. */
      if (!list.some(function (t) { return t.label === "Beranda"; })) {
        list.unshift({ href: "/pages/setup/dashboard.html", icon: HOME_ICON, label: "Beranda" });
      }
      if (!list.some(function (t) { return t.label === "Setup"; })) {
        var idx = -1;
        for (var i = 0; i < list.length; i++) { if (list[i].label === "Beranda") { idx = i; break; } }
        list.splice(idx >= 0 ? idx + 1 : 0, 0, setupTab());
      }
    }
    if (setupDone) return list;
    if (profile.role !== "supervisor" || !isHrUser(profile)) return list;

    /* Selama setup belum 8/8, bottom nav hanya Beranda (setup), Setup, Profil.
     * Halaman operasional tetap bisa dibuka lewat tautan, tapi akan diarahkan
     * kembali ke Setup Dashboard oleh guard. */
    var kept = list.filter(function (t) {
      return t.label === "Beranda" || t.label === "Profil";
    });
    kept.splice(1, 0, setupTab());
    return kept;
  }

  /* ===== Strip 8 langkah setup =====
   * Muncul di setiap halaman setup (kecuali ringkasan). Chip bisa diketuk dan
   * ada tombol Lanjut, jadi user tidak perlu membuka panel menu. */
  var SETUP_STEPS = [
    { label: "Perusahaan", href: "/pages/setup/company.html" },
    { label: "Cabang", href: "/pages/setup/branches.html" },
    { label: "Karyawan", href: "/pages/setup/employees.html" },
    { label: "Shift", href: "/pages/setup/shifts.html" },
    { label: "Kalender", href: "/pages/setup/calendar.html" },
    { label: "Tarif absensi", href: "/pages/setup/attendance-policy.html" },
    { label: "Gaji", href: "/pages/setup/salary.html" },
    { label: "Peserta absen", href: "/pages/setup/employees.html" }
  ];

  /* Dua langkah bisa berbagi satu halaman (Gaji & tarif, Peserta absen).
   * Chip yang disorot adalah langkah pertama untuk halaman itu. */
  function currentStep(active) {
    for (var i = 0; i < SETUP_STEPS.length; i++) {
      if (SETUP_STEPS[i].href === active) return i;
    }
    return -1;
  }

  function renderSetupSteps(profile, active) {
    /* Halaman setup memakai dua layout: .dash (app.css) dan <main> (Tailwind). */
    var anchor = document.querySelector(".dash__bar") || document.querySelector("main");
    if (!anchor || document.getElementById("setup-steps")) return;

    var stepsEl = document.createElement("div");
    stepsEl.className = "ssteps";
    stepsEl.id = "setup-steps";
    if (anchor.tagName === "MAIN") {
      anchor.insertBefore(stepsEl, anchor.firstChild);
    } else {
      anchor.parentNode.insertBefore(stepsEl, anchor.nextSibling);
    }

    Guard.computeSetup(profile.companyId).then(function (setup) {
      if (!setup.ok) { stepsEl.remove(); return; }
      var done = setup.steps.map(function (s) { return Boolean(s.done); });
      var current = currentStep(active);
      var doneCount = done.filter(Boolean).length;

      /* Setup sudah 8/8: strip progres tidak perlu muncul lagi. */
      if (setup.complete) { stepsEl.remove(); return; }

      var chips = SETUP_STEPS.map(function (step, i) {
        var cls = "ssteps__chip" + (done[i] ? " is-done" : "") + (i === current ? " is-current" : "");
        return '<a class="' + cls + '" href="' + esc(step.href) + '">' +
          '<span class="ssteps__num">' + (done[i] ? "✓" : (i + 1)) + "</span>" +
          '<span>' + esc(step.label) + "</span></a>";
      }).join("");

      var nextHref = "/pages/setup/dashboard.html";
      var nextLabel = "Ringkasan";
      if (setup.complete) {
        nextHref = "/pages/hr/dashboard.html";
        nextLabel = "Selesai";
      } else if (current > -1 && current + 1 < SETUP_STEPS.length) {
        nextHref = SETUP_STEPS[current + 1].href;
        nextLabel = SETUP_STEPS[current + 1].label;
      }
      var back = current > 0
        ? '<a class="btn btn--ghost btn--sm" href="' + esc(SETUP_STEPS[current - 1].href) + '">Kembali</a>'
        : "";

      stepsEl.innerHTML =
        '<p class="ssteps__head">' + doneCount + " dari " + SETUP_STEPS.length + " langkah selesai</p>" +
        '<div class="ssteps__track">' + chips + "</div>" +
        '<div class="ssteps__next">' + back +
          '<a class="btn btn--primary btn--sm" href="' + esc(nextHref) + '">Lanjut: ' + esc(nextLabel) + "</a>" +
        "</div>";

      var activeChip = stepsEl.querySelector(".ssteps__chip.is-current");
      if (activeChip && activeChip.scrollIntoView) {
        activeChip.scrollIntoView({ block: "nearest", inline: "center" });
      }
    });
  }

  /* Supervisor divisi hanya menghitung pengajuan yang menjadi tanggungannya.
   * HR (hr_admin) melihat seluruh perusahaan. */
  async function pendingCount(profile) {
    function scoped(q) {
      q = q.eq("company_id", profile.companyId).eq("status", "pending");
      var isHr = profile.division_code === "HR" || (window.Permissions && window.Permissions.hasCapability && window.Permissions.hasCapability(profile, 'hr.manage'));
      if (!isHr) q = q.eq("approver_id", profile.employeeId);
      return q.select("id");
    }
    var leave = await Rpc.select("leave_requests", scoped);
    var overtime = await Rpc.select("overtime_requests", scoped);
    if (!leave.ok && !overtime.ok) return 0;
    return (leave.data || []).length + (overtime.data || []).length;
  }

  /* Tab minimal untuk halaman setup. Dipakai bila Nav.mount belum sempat jalan. */
  function setupNavFallbackHtml(active) {
    var items = [
      { href: "/pages/setup/dashboard.html", icon: HOME_ICON, label: "Beranda" },
      setupTab()
    ];
    return items.map(function (t) {
      var on = t.href === active;
      return '<a class="tabbar__item' + (on ? " is-active" : "") + '" href="' + esc(t.href) + '"' +
        (on ? ' aria-current="page"' : "") + ">" +
        '<span aria-hidden="true">' + t.icon + "</span>" + esc(t.label) +
        "</a>";
    }).join("");
  }

  function tabbarHtml(profile, active, setupDone) {
    var list = tabs(profile, setupDone, active);
    if (!list.length) return setupNavFallbackHtml(active);
    return list.map(function (t) {
      var on = t.href === active || (t.match && active.indexOf(t.match) === 0);
      return '<a class="tabbar__item' + (on ? " is-active" : "") + '" href="' + esc(t.href) + '"' +
        (on ? ' aria-current="page"' : "") + ">" +
        '<span aria-hidden="true">' + t.icon + "</span>" + esc(t.label) +
        "</a>";
    }).join("");
  }

  function sheetHtml(profile, setupDone) {
    var html = '<div class="sheet__head"><h2>' + esc(profile.fullName || "Menu") + "</h2>" +
      '<button class="btn btn--text" id="nav-close" type="button">Tutup</button></div>';
    sheetGroups(profile, setupDone).forEach(function (group) {
      html += '<div class="sheet__group"><p class="sheet__label">' + esc(group.label) + "</p>";
      group.links.forEach(function (link) {
        html += '<a class="sheet__link" href="' + esc(link.href) + '">' + esc(link.text) + "</a>";
      });
      html += "</div>";
    });
    html += '<div class="sheet__group"><a class="sheet__link" href="#" data-nav-reload>Muat ulang aplikasi</a></div>';
    html += '<button class="btn btn--block btn--ghost" id="nav-logout" type="button">Keluar</button>';
    return html;
  }

  function isHrUser(profile) {
    return profile.division_code === "HR" || (window.Permissions && window.Permissions.hasCapability && window.Permissions.hasCapability(profile, 'hr.manage'));
  }

  function mountTopGear(profile) {
    var bar = document.querySelector(".dash__bar");
    if (!bar || document.getElementById("top-gear")) return;

    var gear = document.createElement("div");
    gear.id = "top-gear";
    gear.className = "top-gear";
    gear.innerHTML =
      '<button class="top-gear__btn" id="top-gear-btn" type="button" aria-label="Menu akun">' +
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>' +
      '</button>' +
      '<div class="top-gear__menu" id="top-gear-menu" hidden>' +
        '<a class="top-gear__link" href="/pages/employee/profile.html">Profil</a>' +
        '<a class="top-gear__link" id="top-gear-company" href="/pages/setup/company.html"' + (isHrUser(profile) ? '' : ' hidden') + '>Setup Perusahaan</a>' +
      '</div>';

    var actions = bar.querySelector(".dash__actions");
    var avatar = bar.querySelector(".dash__avatar");
    if (actions) actions.insertBefore(gear, actions.firstChild);
    else if (avatar && avatar.parentNode === bar) bar.insertBefore(gear, avatar);
    else if (avatar) avatar.parentNode.insertBefore(gear, avatar);
    else bar.appendChild(gear);

    var btn = document.getElementById("top-gear-btn");
    var menu = document.getElementById("top-gear-menu");
    function closeMenu() { if (menu) menu.hidden = true; }
    if (btn && menu) {
      btn.addEventListener("click", function (e) {
        e.stopPropagation();
        menu.hidden = !menu.hidden;
      });
    }
    document.addEventListener("click", function (e) {
      if (!gear.contains(e.target)) closeMenu();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") closeMenu();
    });
  }

  function mount(profile, options) {
    var opts = options || {};
    var active = opts.active || window.location.pathname;
    var isSup = profile.role === "supervisor";
    var hksState = { setupDone: false, pending: 0, active: active };
    var hksCtl = null;

    var bar = document.getElementById("app-tabbar");
    if (!bar) {
      bar = document.createElement("nav");
      bar.id = "app-tabbar";
      bar.className = "tabbar";
      bar.setAttribute("aria-label", "Navigasi utama");
      document.body.appendChild(bar);
    }
    document.body.classList.add("has-tabbar");
    var setupDone = cachedSetup(profile.companyId);
    hksState.setupDone = setupDone === true;
    function renderBar(done) {
      bar.innerHTML = tabbarHtml(profile, active, Boolean(done));
      hksState.setupDone = Boolean(done);
      if (hksCtl) hksCtl.refresh();
    }
    renderBar(setupDone === true);

    if (profile.role === "supervisor" && setupDone === null && window.Guard) {
      Guard.setupComplete(profile).then(function (complete) {
        saveSetup(profile.companyId, complete);
        renderBar(complete);
        if (complete) {
          var strip = document.getElementById("setup-steps");
          if (strip) strip.remove();
        }
      });
    }

    /* Strip langkah setup tampil di halaman setup mana pun, kecuali ringkasan. */
    if (profile.role === "supervisor" && window.Guard && setupDone !== true &&
        active.indexOf("/pages/setup/") === 0 && active !== "/pages/setup/dashboard.html") {
      renderSetupSteps(profile, active);
    }

    /* Panel menu dipasang di body, bukan di dalam kartu mengambang,
     * supaya menutup penuh layar termasuk tabbar. */
    var sheet = document.createElement("div");
    sheet.className = "sheet";
    sheet.id = "nav-sheet";
    sheet.hidden = true;
    sheet.innerHTML = '<div class="sheet__panel' + (isSup ? " sheet__panel--hks" : "") + '" role="dialog" aria-modal="true" aria-label="Menu">' +
      (isSup ? hksSheetHtml(profile) : sheetHtml(profile, setupDone === true)) + "</div>";
    document.body.appendChild(sheet);
    if (isSup) {
      hksCtl = setupHrisSheet(sheet, profile, function () { return hksState; });
      var grab = sheet.querySelector("#hks-grab");
      if (grab) grab.addEventListener("click", function () { sheet.hidden = true; });
    }
    mountTopGear(profile);
    function openSheet() {
      if (!sheet) return;
      sheet.hidden = false;
      if (hksCtl) hksCtl.open();
    }
    function closeSheet() { if (sheet) sheet.hidden = true; }

    var menuBtn = document.getElementById("nav-menu");
    if (menuBtn) menuBtn.addEventListener("click", openSheet);
    Array.prototype.forEach.call(document.querySelectorAll("[data-open-menu]"), function (btn) {
      btn.addEventListener("click", openSheet);
    });
    document.getElementById("nav-close").addEventListener("click", closeSheet);
    var reloadLink = sheet.querySelector("[data-nav-reload]");
    if (reloadLink) {
      reloadLink.addEventListener("click", function (event) {
        event.preventDefault();
        window.location.reload();
      });
    }
    sheet.addEventListener("click", function (event) {
      if (event.target === sheet) closeSheet();
    });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape") closeSheet();
    });

    var logout = document.getElementById("nav-logout");
    logout.addEventListener("click", async function () {
      logout.disabled = true;
      await window.sb.auth.signOut();
      window.location.replace("/index.html");
    });

    if (isHr(profile) && profile.companyId) {
      pendingCount(profile).then(function (n) {
        hksState.pending = n || 0;
        if (hksCtl) hksCtl.refresh();
      });
    }
  }

  /* Jaring pengaman: menu bawah di halaman setup tidak boleh hilang.
   * Bila Nav.mount belum jalan (mis. profil lambat atau galat), pasang
   * tabbar minimal Beranda + Setup. Nav.mount memakai ulang elemen ini. */
  function mountSetupFallback() {
    if (window.location.pathname.indexOf("/pages/setup/") !== 0) return;
    if (document.getElementById("app-tabbar")) return;
    if (!document.body) return;
    var bar = document.createElement("nav");
    bar.id = "app-tabbar";
    bar.className = "tabbar";
    bar.setAttribute("aria-label", "Navigasi utama");
    bar.innerHTML = setupNavFallbackHtml(window.location.pathname);
    document.body.appendChild(bar);
    document.body.classList.add("has-tabbar");
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () { setTimeout(mountSetupFallback, 1200); });
  } else {
    setTimeout(mountSetupFallback, 1200);
  }

  window.Nav = { mount: mount, homeHref: homeHref, setSetupDone: saveSetup };
})();
