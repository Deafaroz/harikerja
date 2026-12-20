/* Penjaga halaman.
 * Dipanggil paling awal oleh setiap halaman yang butuh login.
 * Halaman disembunyikan lewat class "app-loading" di <body> sampai pemeriksaan selesai.
 */
(function () {
  function unlock() {
    document.body.classList.remove("app-loading");
  }

  function go(url) {
    window.location.replace(url);
  }

  function today() {
    return new Date().toISOString().slice(0, 10);
  }

  function isActivePeriod(row, date) {
    if (row.effective_from && row.effective_from > date) return false;
    if (row.effective_to && row.effective_to < date) return false;
    return true;
  }

  /* Hitung status 8 langkah setup untuk satu perusahaan. */
  async function computeSetup(companyId) {
    if (!companyId || !window.sb) {
      return { ok: false, message: "Perusahaan tidak ditemukan." };
    }

    var res = await Promise.all([
      window.sb.from("companies").select("id, name, legal_name, tax_id, billing_email, address, status").eq("id", companyId),
      window.sb.from("employees").select("id, full_name, role, is_active, is_attendee").eq("company_id", companyId),
      window.sb.from("branches").select("id, is_active").eq("company_id", companyId),
      window.sb.from("shifts").select("id, is_active").eq("company_id", companyId),
      window.sb.from("holidays").select("id, holiday_date").eq("company_id", companyId),
      window.sb.from("attendance_policies").select("id, name, effective_from, effective_to").eq("company_id", companyId),
      window.sb.from("employee_compensations").select("employee_id, effective_from, effective_to").eq("company_id", companyId),
      window.sb.from("subscriptions").select("plan_id, status, seats, current_period_end").eq("company_id", companyId)
    ]);

    var failed = res.slice(0, 7).filter(function (r) { return r.error; })[0];
    if (failed) {
      return { ok: false, message: (failed.error && failed.error.message) || "Gagal memuat data setup." };
    }

    var company = (res[0].data || [])[0] || {};
    var employees = res[1].data || [];
    var branches = (res[2].data || []).filter(function (b) { return b.is_active; });
    var shifts = (res[3].data || []).filter(function (s) { return s.is_active; });
    var holidays = (res[4].data || []).filter(function (h) {
      return h.holiday_date && h.holiday_date.slice(0, 4) === String(new Date().getFullYear());
    });
    var policies = (res[5].data || []).filter(function (p) { return isActivePeriod(p, today()); });
    var compensations = (res[6].data || []).filter(function (c) { return isActivePeriod(c, today()); });
    var subscription = (res[7].data || [])[0] || null;

    var activeEmployees = employees.filter(function (e) { return e.is_active; });
    /* Supervisor selalu ikut absen, jadi ikut dihitung sebagai peserta absen. */
    var attendees = activeEmployees.filter(function (e) { return e.is_attendee || e.role === "supervisor"; });
    var paidIds = {};
    compensations.forEach(function (c) { paidIds[c.employee_id] = true; });
    var paidCount = activeEmployees.filter(function (e) { return paidIds[e.id]; }).length;

    var steps = [
      { label: "Data perusahaan", done: Boolean(company.legal_name && company.tax_id && company.billing_email && company.address) },
      { label: "Cabang", done: branches.length > 0 },
      { label: "Karyawan", done: activeEmployees.length > 0 },
      { label: "Shift", done: shifts.length > 0 },
      { label: "Kalender", done: holidays.length > 0 },
      { label: "Tarif absensi", done: policies.length > 0 },
      { label: "Gaji karyawan", done: activeEmployees.length > 0 && paidCount === activeEmployees.length },
      { label: "Peserta absen", done: attendees.length > 0 }
    ];

    var complete = steps.every(function (s) { return s.done; });

    return {
      ok: true,
      company: company,
      employees: employees,
      branches: branches,
      shifts: shifts,
      holidays: holidays,
      policies: policies,
      compensations: compensations,
      subscription: subscription,
      activeEmployees: activeEmployees,
      attendees: attendees,
      paidCount: paidCount,
      steps: steps,
      complete: complete
    };
  }

  window.Guard = {
    homeFor: async function (profile) {
      if (!profile) return "/index.html";
      if (profile.isSuperadmin && !profile.role) return window.APP_CONFIG.HOME.superadmin;

      if (profile.role === "supervisor" && profile.companyId) {
        var setup = await computeSetup(profile.companyId);
        if (setup.ok && !setup.complete) return "/pages/setup/dashboard.html";
        return window.APP_CONFIG.HOME.supervisor || "/pages/hr/dashboard.html";
      }

      if (profile.role && window.APP_CONFIG.HOME[profile.role]) return window.APP_CONFIG.HOME[profile.role];
      return "/index.html";
    },

    /* o = { roles: ['supervisor'], allowSuperadmin: true } */
    requireAuth: async function (o) {
      var opts = o || {};
      var roles = opts.roles || null;
      var allowSuperadmin = opts.allowSuperadmin !== false;

      unlock();

      if (!window.sb) {
        go("/index.html?err=config");
        return null;
      }

      var sess = await window.sb.auth.getSession();
      var session = sess && sess.data ? sess.data.session : null;
      if (!session) {
        go("/index.html?next=" + encodeURIComponent(window.location.pathname));
        return null;
      }

      var profile = await window.Profile.load();
      if (!profile) {
        await window.sb.auth.signOut();
        go("/index.html?err=no-profile");
        return null;
      }

      var isSuper = profile.isSuperadmin && allowSuperadmin;
      var allowed = !roles || (profile.role && roles.indexOf(profile.role) !== -1) || isSuper;

      if (!allowed) {
        var home = await window.Guard.homeFor(profile);
        go(home + "?err=forbidden");
        return null;
      }

      /* Kunci navigasi selama setup belum 8/8: pengguna (supervisor) hanya
       * boleh membuka halaman setup dan self-service karyawan. Halaman lain
       * diarahkan ke Setup Dashboard sampai setup selesai. */
      var isHrSupervisor = profile.role === "supervisor" &&
        (window.Permissions && typeof window.Permissions.hasCapability === "function"
          ? window.Permissions.hasCapability(profile, 'hr.manage')
          : profile.division_code === "HR");
      if (isHrSupervisor && profile.companyId) {
        var currentPath = window.location.pathname;
        var isSetupPage = currentPath.indexOf("/pages/setup/") === 0;
        var isEmployeePage = currentPath.indexOf("/pages/employee/") === 0;
        if (!isSetupPage && !isEmployeePage) {
          var setupDone = await window.Guard.setupComplete(profile);
          if (!setupDone) {
            go("/pages/setup/dashboard.html");
            return null;
          }
        }
      }

      /* Proteksi halaman berbasis capability: mencegah akses URL langsung
       * ke halaman yang tidak berhak (mis. setup perusahaan oleh non-HR). */
      if (window.Permissions && typeof window.Permissions.hasCapability === "function") {
        var routeMap = window.Guard.ROUTE_CAPABILITY_MAP || {};
        var matchedRoute = Object.keys(routeMap).find(function (route) {
          return window.location.pathname.endsWith(route);
        });
        if (matchedRoute) {
          var requiredCap = routeMap[matchedRoute];
          if (!window.Permissions.hasCapability(profile, requiredCap)) {
            var fallback = (profile.role === "supervisor")
              ? "/pages/hr/dashboard.html"
              : "/pages/employee/dashboard.html";
            go(fallback);
            return null;
          }
        }
      }

      return profile;
    },

    /* Peran:
     * - supervisor (HR Supervisor) boleh setup + operasional (approve, cuti, jadwal divisi).
     *   Supervisor di divisi HR (Human Resource) mendapat kapabilitas tambahan:
     *   setup perusahaan, cabang, kalender, rekap, payroll, data karyawan.
     * - absensi hanya untuk karyawan dengan is_attendee = true.
     */
    roles: {
      setup: ["supervisor"],
      platform: ["superadmin"]
    },

    /* Peta rute -> capability. Rute sensitif hanya lolos jika punya capability. */
    ROUTE_CAPABILITY_MAP: {
      '/pages/employee/dashboard.html': 'attendance.self',
      '/pages/employee/attendance.html': 'attendance.self',
      '/pages/employee/leave.html': 'leave.self',
      '/pages/employee/profile.html': 'profile.self',

      '/pages/hr/dashboard.html': 'team.view',
      '/pages/hr/approvals.html': 'team.approve',
      '/pages/hr/attendance-recap.html': 'team.recap',
      '/pages/hr/employees.html': 'hr.manage',
      '/pages/hr/payroll.html': 'hr.manage',
      '/pages/setup/schedule.html': 'division.schedule',

      // Rute sensitif: hanya Supervisor HR
      '/pages/setup/company.html': 'company.setup.write',
      '/pages/setup/branches.html': 'branches.manage',
      '/pages/setup/calendar.html': 'calendar.manage',
      '/pages/setup/employees.html': 'hr.manage',
      '/pages/setup/import-employees.html': 'hr.manage',
      '/pages/setup/shifts.html': 'hr.manage',
      '/pages/setup/attendance-policy.html': 'hr.manage',
      '/pages/setup/salary.html': 'hr.manage'
    },

    computeSetup: computeSetup,

    setupComplete: async function (profile) {
      if (!profile || profile.role !== "supervisor" || !profile.companyId) return true;
      var setup = await computeSetup(profile.companyId);
      return Boolean(setup.ok && setup.complete);
    },

    /* Supervisor selalu bisa absen. Karyawan harus ditandai is_attendee. */
    canAttend: function (profile) {
      if (!profile) return false;
      if (profile.role === "supervisor") return true;
      return Boolean(profile.isAttendee);
    },

    /* True bila karyawan ini ikut absen (supervisor selalu ikut). */
    isAttendee: function (employee) {
      if (!employee) return false;
      return Boolean(employee.is_attendee) || employee.role === "supervisor";
    }
  };
})();