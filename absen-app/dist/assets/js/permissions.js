/* Peta capability (izin) aplikasi.
 * Memisahkan definisi izin dari nama divisi, lalu menghitung izin efektif
 * user berdasarkan role, division_code, dan override per-user (jika ada dari DB).
 * Tidak ada dependency tambahan.
 */
(function () {
  var CAPABILITIES = {
    // Self-service (Karyawan & Supervisor)
    ATTENDANCE_SELF: 'attendance.self',
    LEAVE_SELF: 'leave.self',
    PROFILE_SELF: 'profile.self',

    // Operasional Tim (Supervisor semua divisi)
    TEAM_VIEW: 'team.view',
    TEAM_APPROVE: 'team.approve',
    TEAM_RECAP: 'team.recap',
    DIVISION_SCHEDULE: 'division.schedule',

    // Pengaturan Perusahaan (Khusus Supervisor HR / yang diberi delegasi)
    COMPANY_SETUP_READ: 'company.setup.read',
    COMPANY_SETUP_WRITE: 'company.setup.write',
    BRANCHES_MANAGE: 'branches.manage',
    CALENDAR_MANAGE: 'calendar.manage',
    HR_MANAGE: 'hr.manage'
  };

  // Mapping default berdasarkan Role
  var ROLE_BASE_CAPS = {
    employee: [
      CAPABILITIES.ATTENDANCE_SELF,
      CAPABILITIES.LEAVE_SELF,
      CAPABILITIES.PROFILE_SELF
    ],
    supervisor: [
      CAPABILITIES.ATTENDANCE_SELF,
      CAPABILITIES.LEAVE_SELF,
      CAPABILITIES.PROFILE_SELF,
      CAPABILITIES.TEAM_VIEW,
      CAPABILITIES.TEAM_APPROVE,
      CAPABILITIES.TEAM_RECAP,
      CAPABILITIES.DIVISION_SCHEDULE
    ],
    // HR capability ditambahkan via divisi untuk supervisor di divisi HR.
  };

  // Tambahan capability otomatis jika Supervisor berada di divisi HR
  var SUPERVISOR_DIVISION_CAPS = {
    HR: [
      CAPABILITIES.COMPANY_SETUP_READ,
      CAPABILITIES.COMPANY_SETUP_WRITE,
      CAPABILITIES.BRANCHES_MANAGE,
      CAPABILITIES.CALENDAR_MANAGE,
      CAPABILITIES.HR_MANAGE
    ]
  };

  function resolveUserCapabilities(user) {
    user = user || {};
    var role = String(user.role || '').toLowerCase();
    var division = String(user.division_code || '').toUpperCase();
    var caps = new Set(ROLE_BASE_CAPS[role] || []);

    if (role === 'supervisor' && SUPERVISOR_DIVISION_CAPS[division]) {
      SUPERVISOR_DIVISION_CAPS[division].forEach(function (c) { caps.add(c); });
    }

    // Dukungan override granular (misal kolom jsonb permissions bila ada)
    if (Array.isArray(user.permissions)) {
      user.permissions.forEach(function (c) { caps.add(c); });
    }

    return caps;
  }

  function hasCapability(user, requiredCap) {
    if (!requiredCap) return true;
    var caps = resolveUserCapabilities(user);
    return caps.has(requiredCap);
  }

  function hasAnyCapability(user, requiredCaps) {
    requiredCaps = requiredCaps || [];
    if (!requiredCaps.length) return true;
    var caps = resolveUserCapabilities(user);
    return requiredCaps.some(function (c) { return caps.has(c); });
  }

  window.Capabilities = CAPABILITIES;
  window.Permissions = {
    CAPABILITIES: CAPABILITIES,
    resolveUserCapabilities: resolveUserCapabilities,
    hasCapability: hasCapability,
    hasAnyCapability: hasAnyCapability
  };
  // alias agar import-style mudah
  window.hasCapability = hasCapability;
  window.hasAnyCapability = hasAnyCapability;
})();
