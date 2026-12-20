/* Profil pengguna yang sedang masuk: karyawan, perusahaan, dan status superadmin. */
(function () {
  var ROLE_LABEL = {
    employee: "Karyawan",
    supervisor: "Supervisor"
  };

  window.Profile = {
    roleLabel: function (role) { return ROLE_LABEL[role] || role || "-"; },

    /* Balik null bila tidak ada sesi atau akun belum terhubung ke karyawan. */
    load: async function () {
      if (!window.sb) return null;

      var userRes = await window.sb.auth.getUser();
      var user = userRes && userRes.data ? userRes.data.user : null;
      if (!user) return null;

      var results = await Promise.all([
        window.sb.from("employees")
          .select("id, company_id, full_name, email, phone, role, position, is_active, employment_status, is_field_worker, is_attendee, branch_id, department_id")
          .eq("user_id", user.id)
          .maybeSingle(),
        window.sb.from("platform_admins")
          .select("user_id, is_active")
          .eq("user_id", user.id)
          .maybeSingle()
      ]);

      var emp = results[0] && results[0].data ? results[0].data : null;
      var admin = results[1] && results[1].data ? results[1].data : null;
      var isSuperadmin = Boolean(admin && admin.is_active);

      if (!emp && !isSuperadmin) return null;

      var company = null;
      if (emp && emp.company_id) {
        var c = await window.sb.from("companies")
          .select("id, name, slug, status, timezone, currency")
          .eq("id", emp.company_id)
          .maybeSingle();
        company = c && c.data ? c.data : null;
      }

      // Ambil nama departemen untuk deteksi divisi HR.
      var departmentName = null;
      if (emp && emp.department_id) {
        try {
          var d = await window.sb.from("departments")
            .select("id, name")
            .eq("id", emp.department_id)
            .maybeSingle();
          departmentName = (d && d.data && d.data.name) ? d.data.name : null;
        } catch (e) { departmentName = null; }
      }

      function isHrDivisionName(name) {
        var n = String(name == null ? "" : name).trim().toLowerCase();
        return n === "hr" || n === "human resources" || n.indexOf("human resources") !== -1 ||
          n.indexOf("human resource") !== -1 || n.indexOf("sumber daya") !== -1 ||
          n === "hrd" || n === "sdm";
      }
      var divisionCode = (emp && isHrDivisionName(departmentName)) ? "HR" : null;

      return {
        userId: user.id,
        authEmail: user.email,
        employeeId: emp ? emp.id : null,
        companyId: emp ? emp.company_id : null,
        fullName: emp ? emp.full_name : (user.email || ""),
        role: emp ? (emp.role === "hr_admin" ? "supervisor" : emp.role) : null,
        position: emp ? emp.position : null,
        isActive: emp ? Boolean(emp.is_active) : false,
        employmentStatus: emp ? emp.employment_status : null,
        isFieldWorker: emp ? Boolean(emp.is_field_worker) : false,
        isAttendee: emp ? Boolean(emp.is_attendee) : false,
        departmentId: emp ? emp.department_id : null,
        departmentName: departmentName,
        division_code: divisionCode,
        company: company,
        isSuperadmin: isSuperadmin
      };
    }
  };
})();
