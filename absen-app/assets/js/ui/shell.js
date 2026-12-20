/* Kerangka halaman: sidebar (desktop) + bottom nav (ponsel), topbar, tombol keluar.
 * Menu disusun per peran di satu tempat. Halaman hanya menyediakan
 * <div id="app-nav"></div> dan <header id="app-topbar"></header>.
 */
(function () {
  /* Menu mengikuti migrasi 0027. Ikon singkat untuk tampilan modern. */
  var MENU = [
    { section: "Absensi Saya", items: [
      { href: "/pages/employee/dashboard.html", label: "Beranda", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/></svg>', roles: ["employee", "supervisor"] },
      { href: "/pages/employee/attendance.html", label: "Absensi", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>', roles: ["employee", "supervisor"], attendeeOnly: true },
      { href: "/pages/employee/visits.html", label: "Kunjungan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.5-7-12a7 7 0 1 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="9" r="2.5"/></svg>', roles: ["employee"], attendeeOnly: true },
      { href: "/pages/employee/leave.html", label: "Cuti", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>', roles: ["employee", "supervisor"], attendeeOnly: true },
      { href: "/pages/employee/payslip.html", label: "Slip Gaji", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v10M9 9.5c0-1.2 1.3-2 3-2s3 .8 3 2-1.3 2-3 2-3 .8-3 2 1.3 2 3 2 3-.8 3-2"/></svg>', roles: ["employee", "supervisor"], attendeeOnly: true }
    ]},
    { section: "Operasional", items: [
      { href: "/pages/hr/dashboard.html", label: "Dashboard", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 20V10M10 20V4M16 20v-6M22 20H2"/></svg>', roles: ["supervisor"] },
      { href: "/pages/hr/attendance-recap.html", label: "Rekap Absensi", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4h6v3H9z"/><path d="M9 11h6M9 15h6"/></svg>', roles: ["supervisor"] },
      { href: "/pages/hr/visits.html", label: "Kunjungan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.5-7-12a7 7 0 1 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="9" r="2.5"/></svg>', roles: ["supervisor"] },
      { href: "/pages/hr/approvals.html", label: "Persetujuan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M8 12l3 3 5-6"/></svg>', roles: ["supervisor"] },
      { href: "/pages/hr/employees.html", label: "Data Karyawan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="8" r="3"/><path d="M3 20c0-3 3-5 6-5s6 2 6 5"/><circle cx="17" cy="9" r="2.5"/><path d="M21 20c0-2.5-2-4-4-4"/></svg>', roles: ["supervisor"], requiredCap: 'hr.manage' },
      { href: "/pages/hr/payroll.html", label: "Payroll", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v10M9 9.5c0-1.2 1.3-2 3-2s3 .8 3 2-1.3 2-3 2-3 .8-3 2 1.3 2 3 2 3-.8 3-2"/></svg>', roles: ["supervisor"], requiredCap: 'hr.manage' }
    ]},
    { section: "Pengaturan", items: [
      { href: "/pages/setup/dashboard.html", label: "Ringkasan Setup", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M15 9l-2 6-6 2 2-6 6-2z"/></svg>', roles: ["supervisor"] },
      { href: "/pages/setup/employees.html", label: "Karyawan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="8" r="3"/><path d="M3 20c0-3 3-5 6-5s6 2 6 5"/><circle cx="17" cy="9" r="2.5"/><path d="M21 20c0-2.5-2-4-4-4"/></svg>', roles: ["supervisor"] },
      { href: "/pages/setup/import-employees.html", label: "Import Karyawan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12M7 10l5 5 5-5M5 21h14"/></svg>', roles: ["supervisor"] },
      { href: "/pages/setup/branches.html", label: "Cabang", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="3" width="16" height="18" rx="1"/><path d="M9 7h2M13 7h2M9 11h2M13 11h2M9 15h2M13 15h2M11 21v-3h2v3"/></svg>', roles: ["supervisor"], requiredCap: 'branches.manage' },
      { href: "/pages/setup/shifts.html", label: "Shift", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>', roles: ["supervisor"] },
      { href: "/pages/setup/calendar.html", label: "Kalender", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>', roles: ["supervisor"], requiredCap: 'calendar.manage' },
      { href: "/pages/setup/salary.html", label: "Gaji & Tarif", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v10M9 9.5c0-1.2 1.3-2 3-2s3 .8 3 2-1.3 2-3 2-3 .8-3 2 1.3 2 3 2 3-.8 3-2"/></svg>', roles: ["supervisor"] }
    ]},
    { section: "Platform", items: [
      { href: "/pages/platform/overview.html", label: "Ringkasan Tenant", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18 14 14 0 0 1 0-18"/></svg>', roles: ["superadmin"] },
      { href: "/pages/platform/billing.html", label: "Tagihan", icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M6 3h12v18l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6M9 16h4"/></svg>', roles: ["superadmin"] }
    ]}
  ];

  function canSee(item, profile) {
    if (item.attendeeOnly && !(window.Guard && window.Guard.canAttend(profile))) return false;
    if (profile.isSuperadmin && item.roles.indexOf("superadmin") !== -1) return true;
    if (item.roles.indexOf(profile.role) === -1) return false;
    if (item.requiredCap && window.Permissions && typeof window.Permissions.hasCapability === "function") {
      return window.Permissions.hasCapability(profile, item.requiredCap);
    }
    return true;
  }

  function visibleItems(profile) {
    var out = [];
    MENU.forEach(function (group) {
      group.items.forEach(function (it) {
        if (canSee(it, profile)) out.push(it);
      });
    });
    return out;
  }

  function bottomHrefSet(profile) {
    var set = {};
    bottomPrimary(profile).forEach(function (it) { set[it.href] = true; });
    return set;
  }

  function navHtml(profile, active) {
    var bottomSet = bottomHrefSet(profile);
    var html = "";
    MENU.forEach(function (group) {
      var items = group.items.filter(function (it) {
        if (!canSee(it, profile)) return false;
        /* Sidebar hanya menampilkan item yang tidak ada di bottom nav. */
        if (bottomSet[it.href]) return false;
        return true;
      });
      if (!items.length) return;
      html += '<p class="nav-section">' + group.section + "</p>";
      items.forEach(function (it) {
        var isActive = it.href === active;
        html += '<a class="nav-link' + (isActive ? " is-active" : "") + '" href="' + it.href + '"' +
          (isActive ? ' aria-current="page"' : "") + '>' +
          '<span class="nav-icon" aria-hidden="true">' + it.icon + "</span>" +
          '<span class="nav-label">' + it.label + "</span>" +
          "</a>";
      });
    });
    return html;
  }

  function topbarHtml(profile) {
    var company = profile.company ? profile.company.name : "Platform";
    var role = profile.isSuperadmin && !profile.role ? "Superadmin" : window.Profile.roleLabel(profile.role);
    return (
      '<div class="topbar-company">' + company + "</div>" +
      
      '<div class="topbar-user">' +
        '<span class="topbar-name">' + profile.fullName + "</span>" +
        '<span class="badge badge-neutral">' + role + "</span>" +
        '<button class="btn btn-ghost btn-sm" id="logout" type="button">Keluar</button>' +
      "</div>"
    );
  }

  /* Menu bawah: maksimal 4 item, Absensi di tengah. */
  var BOTTOM_HR = [
    "/pages/hr/dashboard.html",
    "/pages/employee/leave.html",
    "/pages/employee/attendance.html",
    "/pages/hr/visits.html",
    "/pages/hr/attendance-recap.html"
  ];
  var BOTTOM_EMPLOYEE = [
    "/pages/employee/dashboard.html",
    "/pages/employee/leave.html",
    "/pages/employee/attendance.html",
    "/pages/employee/visits.html",
    "/pages/hr/attendance-recap.html"
  ];

  function bottomPrimary(profile) {
    var items = visibleItems(profile);
    var byHref = {};
    items.forEach(function (it) { byHref[it.href] = it; });
    var order = (profile.role === "supervisor") ? BOTTOM_HR : BOTTOM_EMPLOYEE;
    var picked = [];
    order.forEach(function (href) {
      if (byHref[href] && picked.indexOf(byHref[href]) === -1) picked.push(byHref[href]);
    });
    var target = 5;
    if (picked.length < target) {
      items.forEach(function (it) {
        if (picked.length < target && picked.indexOf(it) === -1) picked.push(it);
      });
    }
    return picked.slice(0, target);
  }

  function bottomNavHtml(profile, active) {
    var primary = bottomPrimary(profile);
    var html = "";
    primary.forEach(function (it) {
      var isActive = it.href === active;
      html += '<a class="bottom-nav-link' + (isActive ? " is-active" : "") + '" href="' + it.href + '"' +
        (isActive ? ' aria-current="page"' : "") + '>' +
        '<span class="bottom-nav-icon" aria-hidden="true">' + it.icon + "</span>" +
        '<span class="bottom-nav-label">' + it.label + "</span>" +
        "</a>";
    });
    return html;
  }

  window.Shell = {
    mount: function (profile) {
      var nav = document.getElementById("app-nav");
      var top = document.getElementById("app-topbar");

      if (nav) nav.innerHTML = navHtml(profile, window.location.pathname);
      if (top) top.innerHTML = topbarHtml(profile);

      /* Bottom nav untuk ponsel (hybrid). */
      var bottom = document.getElementById("app-bottom-nav");
      if (!bottom) {
        bottom = document.createElement("nav");
        bottom.id = "app-bottom-nav";
        bottom.className = "bottom-nav";
        bottom.setAttribute("aria-label", "Navigasi utama");
        document.body.appendChild(bottom);
      }
      bottom.innerHTML = bottomNavHtml(profile, window.location.pathname);

      var toggle = document.getElementById("nav-toggle");
      if (toggle && nav) {
        toggle.addEventListener("click", function () {
          document.body.classList.toggle("nav-open");
        });
      }

      var out = document.getElementById("logout");
      if (out) {
        out.addEventListener("click", async function () {
          out.disabled = true;
          await window.sb.auth.signOut();
          window.location.replace("/index.html");
        });
      }

      document.body.classList.remove("app-loading");
    }
  };
})();