/* Karyawan (peran supervisor/HR). */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>\"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function val(id) { var el = document.getElementById(id); return el ? el.value.trim() : ""; }
  function fieldError(id, msg) {
    var hint = document.getElementById(id + "-error");
    if (hint) { hint.textContent = msg || ""; hint.classList.toggle("hidden", !msg); }
    var input = document.getElementById(id);
    if (input) input.classList.toggle("border-rose-500", Boolean(msg));
    return !msg;
  }
  function clearErrors() {
    ["full-name", "email", "phone"].forEach(function (id) {
      var input = document.getElementById(id);
      var err = document.getElementById(id + "-error");
      if (input) input.classList.remove("border-rose-500");
      if (err) { err.classList.add("hidden"); err.textContent = ""; }
    });
  }
  function setFieldError(id, msg) {
    var input = document.getElementById(id);
    var err = document.getElementById(id + "-error");
    if (input) input.classList.add("border-rose-500");
    if (err) { err.textContent = msg; err.classList.remove("hidden"); }
  }

  /* Divisi baku + kode singkat: "fin" -> Finance Accounting, "sa" -> Sales. */
  var DIVISIONS = [
    { name: "Finance Accounting", codes: ["fin", "fa", "finance", "akuntansi", "accounting", "acct"] },
    { name: "Sales", codes: ["sa", "sls", "sales", "penjualan"] },
    { name: "Human Resource", codes: ["hr", "hrm", "sdm", "personalia"] },
    { name: "Marketing", codes: ["mkt", "marketing", "pemasaran"] },
    { name: "Operasional", codes: ["ops", "operasional", "operation"] },
    { name: "Produksi", codes: ["prod", "produksi"] },
    { name: "Logistik", codes: ["log", "logistik", "gudang"] },
    { name: "Purchasing", codes: ["pur", "purchasing", "pembelian"] },
    { name: "Information Technology", codes: ["it", "ti", "teknologi"] },
    { name: "Customer Service", codes: ["cs", "customer", "layanan"] },
    { name: "Legal", codes: ["legal", "hukum"] },
    { name: "Administrasi", codes: ["adm", "admin", "administrasi"] }
  ];

  /* Saran nama divisi saat pengguna mengetik kode singkat. */
  function wireDepartmentSuggestions() {
    var input = document.getElementById("department");
    var box = document.getElementById("department-suggest");
    if (!input || !box) return;

    function find(q) {
      q = String(q || "").trim().toLowerCase();
      if (q.length < 2) return [];
      if (DIVISIONS.some(function (d) { return d.name.toLowerCase() === q; })) return [];
      return DIVISIONS.filter(function (d) {
        if (d.name.toLowerCase().indexOf(q) === 0) return true;
        return d.codes.some(function (code) { return code.indexOf(q) === 0; });
      }).slice(0, 4);
    }

    function paint() {
      var found = find(input.value);
      if (!found.length) { box.hidden = true; box.innerHTML = ""; return; }
      box.innerHTML = found.map(function (d) {
        return '<button type="button" data-dept="' + esc(d.name) + '" class="px-3 py-1.5 rounded-lg bg-brand-50 text-brand-700 text-xs font-semibold border border-brand-200/70 active:scale-95 transition-transform">' + esc(d.name) + "</button>";
      }).join("");
      box.hidden = false;
    }

    input.addEventListener("input", paint);
    input.addEventListener("focus", paint);
    box.addEventListener("click", function (e) {
      var btn = e.target.closest ? e.target.closest("[data-dept]") : null;
      if (!btn) return;
      input.value = btn.getAttribute("data-dept");
      box.hidden = true;
      box.innerHTML = "";
    });
  }

  wireDepartmentSuggestions();

  var form = document.getElementById("emp-form");
  if (!form) return;

  if (!window.sb) {
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/employees.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";

    var companyId = profile.companyId;
    if (!companyId) { showToast("Akun ini belum terhubung ke perusahaan.", "error"); return; }

    var branches = [];
    var shifts = [];
    var departments = [];
    var allBranches = [];
    var allShifts = [];
    var employeesData = [];
    var empPage = { page: 1 };

    var avatarColors = [
      "bg-indigo-100 text-indigo-700 border-indigo-200/80",
      "bg-emerald-100 text-emerald-700 border-emerald-200/80",
      "bg-sky-100 text-sky-700 border-sky-200/80",
      "bg-amber-100 text-amber-800 border-amber-200/80",
      "bg-violet-100 text-violet-700 border-violet-200/80",
      "bg-rose-100 text-rose-700 border-rose-200/80"
    ];

    function isHrDivisionName(name) {
      var n = String(name == null ? "" : name).trim().toLowerCase();
      return n === "hr" || n === "human resources" || n.indexOf("human resources") !== -1;
    }
    function isHrDepartmentId(id) {
      if (!id) return false;
      var name = "";
      (departments || []).forEach(function (d) { if (d.id === id) name = d.name; });
      return isHrDivisionName(name);
    }

    function getInitials(fullName) {
      return String(fullName || "?").trim().split(/\s+/).map(function (p) { return (p[0] || "").toUpperCase(); }).slice(0, 2).join("") || "?";
    }
    function getRoleBadge(role) {
      if (role === "supervisor") {
        return '<span class="inline-flex items-center px-2.5 py-0.5 rounded-md text-xs font-medium bg-amber-50 text-amber-700 border border-amber-200/70">Supervisor</span>';
      }
      return '<span class="inline-flex items-center px-2.5 py-0.5 rounded-md text-xs font-medium bg-slate-100 text-slate-600 border border-slate-200/70">Karyawan</span>';
    }

    function showToast(msg, kind) {
      var toast = document.getElementById("toast");
      var tmsg = document.getElementById("toast-message");
      if (!toast || !tmsg) { Ui.toast(msg, kind); return; }
      tmsg.textContent = msg;
      toast.classList.remove("opacity-0", "translate-y-3");
      toast.classList.add("opacity-100", "translate-y-0");
      clearTimeout(window.__toastTimer);
      window.__toastTimer = setTimeout(function () {
        toast.classList.remove("opacity-100", "translate-y-0");
        toast.classList.add("opacity-0", "translate-y-3");
      }, 3000);
    }

    async function loadOptions() {
      var bRes = await Rpc.select("branches", function (q) {
        return q.eq("company_id", companyId).eq("is_active", true).select("id, name, is_head_office").order("created_at", { ascending: true });
      });
      var sRes = await Rpc.select("shifts", function (q) {
        return q.eq("company_id", companyId).eq("is_active", true).select("id, name, is_default").order("created_at", { ascending: true });
      });
      var dRes = await Rpc.select("departments", function (q) {
        return q.eq("company_id", companyId).select("id, name").order("name");
      });
      branches = (bRes.ok ? (bRes.data || []) : []);
      shifts = (sRes.ok ? (sRes.data || []) : []);
      departments = (dRes.ok ? (dRes.data || []) : []);
      var dl = document.getElementById("department-list");
      if (dl) {
        var deptNames = departments.map(function (d) { return d.name; });
        DIVISIONS.forEach(function (d) {
          var exists = deptNames.some(function (n) { return String(n).toLowerCase() === d.name.toLowerCase(); });
          if (!exists) deptNames.push(d.name);
        });
        dl.innerHTML = deptNames.map(function (n) { return "<option value='" + esc(n) + "'></option>"; }).join("");
      }
      var bAllRes = await Rpc.select("branches", function (q) { return q.eq("company_id", companyId).select("id, name, is_active"); });
      var sAllRes = await Rpc.select("shifts", function (q) { return q.eq("company_id", companyId).select("id, name, is_active"); });
      allBranches = (bAllRes.ok ? (bAllRes.data || []) : branches.slice());
      allShifts = (sAllRes.ok ? (sAllRes.data || []) : shifts.slice());

      var bSel = document.getElementById("branch");
      if (bSel) {
        bSel.innerHTML = "<option value=''>Pilih otomatis</option>" + branches.map(function (b) {
          return "<option value='" + esc(b.id) + "'>" + esc(b.name) + (b.is_head_office ? " (pusat)" : "") + "</option>";
        }).join("");
      }
      var sSel = document.getElementById("shift");
      if (sSel) {
        sSel.innerHTML = "<option value=''>Pilih otomatis</option>" + shifts.map(function (s) {
          return "<option value='" + esc(s.id) + "'>" + esc(s.name) + (s.is_default ? " (default)" : "") + "</option>";
        }).join("");
      }

      // branch filter dropdown
      var fBranch = document.getElementById("filter-branch");
      if (fBranch) {
        var opts = "<option value=''>Semua Cabang</option>" + allBranches.map(function (b) {
          return "<option value='" + esc(b.name) + "'>" + esc(b.name) + "</option>";
        }).join("");
        fBranch.innerHTML = opts;
      }
    }

    function branchNameById(id) {
      var b = allBranches.concat(branches).filter(function (x) { return x.id === id; })[0];
      return b ? b.name : (id ? "(cabang lama)" : "-");
    }
    function shiftNameById(id) {
      var s = allShifts.concat(shifts).filter(function (x) { return x.id === id; })[0];
      return s ? s.name : (id ? "(shift lama)" : "-");
    }

    /* Supervisor selalu ikut absen, jadi dihitung sebagai peserta absen. */
    function attends(emp) {
      return Boolean(emp && (emp.is_attendee || emp.role === "supervisor"));
    }

    function updateQuickStats() {
      var total = employeesData.length;
      var attendee = employeesData.filter(attends).length;
      var nonAttendee = total - attendee;
      var st = document.getElementById("stat-total");
      var sa = document.getElementById("stat-attendee");
      var sn = document.getElementById("stat-non-attendee");
      if (st) st.textContent = total;
      if (sa) sa.textContent = attendee;
      if (sn) sn.textContent = nonAttendee;
    }

    function openEditDrawer(emp) {
      clearErrors();
      document.getElementById("emp-id").value = emp.id;
      document.getElementById("full-name").value = emp.full_name || "";
      document.getElementById("email").value = emp.email || "";
      document.getElementById("phone").value = emp.phone || "";
      document.getElementById("position").value = emp.position || "";
      document.getElementById("department").value = (function () {
        var d = departments.filter(function (x) { return x.id === emp.department_id; })[0];
        return d ? d.name : "";
      })();
      // branch select
      var bSel = document.getElementById("branch");
      if (bSel) {
        // ensure option exists
        if (emp.branch_id && !Array.prototype.some.call(bSel.options, function (o) { return o.value === emp.branch_id; })) {
          var opt = document.createElement("option");
          opt.value = emp.branch_id;
          opt.textContent = branchNameById(emp.branch_id);
          bSel.appendChild(opt);
        }
        bSel.value = emp.branch_id || "";
      }
      var sSel = document.getElementById("shift");
      if (sSel) {
        if (emp.default_shift_id && !Array.prototype.some.call(sSel.options, function (o) { return o.value === emp.default_shift_id; })) {
          var opt2 = document.createElement("option");
          opt2.value = emp.default_shift_id;
          opt2.textContent = shiftNameById(emp.default_shift_id);
          sSel.appendChild(opt2);
        }
        sSel.value = emp.default_shift_id || "";
      }
      document.getElementById("role").value = (emp.role === "hr_admin") ? "supervisor" : (emp.role || "employee");
      document.getElementById("attendee").checked = Boolean(emp.is_attendee);

      document.getElementById("drawer-title").textContent = "Edit data karyawan";
      document.getElementById("drawer-subtitle").textContent = "Perbarui informasi profil untuk " + (emp.full_name || "");
      document.getElementById("submit").textContent = "Simpan perubahan";
      showDrawer();
    }

    function showDrawer() {
      var drawer = document.getElementById("emp-drawer");
      var backdrop = document.getElementById("drawer-backdrop");
      if (drawer) drawer.classList.add("is-open");
      if (backdrop) backdrop.classList.add("is-open");
      if (drawer) drawer.setAttribute("aria-hidden", "false");
      document.body.style.overflow = "hidden";
      setTimeout(function () { var el = document.getElementById("full-name"); if (el) el.focus(); }, 200);
    }
    function closeDrawer() {
      var drawer = document.getElementById("emp-drawer");
      var backdrop = document.getElementById("drawer-backdrop");
      if (drawer) drawer.classList.remove("is-open");
      if (backdrop) backdrop.classList.remove("is-open");
      if (drawer) drawer.setAttribute("aria-hidden", "true");
      document.body.style.overflow = "";
    }

    function renderEmployeeTable(resetPage) {
      var container = document.getElementById("emp-list");
      if (!container) return;
      var query = (document.getElementById("search-input") ? document.getElementById("search-input").value : "").toLowerCase().trim();
      var branchFilter = document.getElementById("filter-branch") ? document.getElementById("filter-branch").value : "";
      var statusFilter = document.getElementById("filter-status") ? document.getElementById("filter-status").value : "";

      var filtered = employeesData.filter(function (emp) {
        var matchesQuery = !query ||
          String(emp.full_name || "").toLowerCase().indexOf(query) !== -1 ||
          (emp.email && String(emp.email).toLowerCase().indexOf(query) !== -1) ||
          (emp.position && String(emp.position).toLowerCase().indexOf(query) !== -1);
        var matchesBranch = !branchFilter || branchNameById(emp.branch_id) === branchFilter;
        var matchesStatus = !statusFilter ||
          (statusFilter === "attendee" && attends(emp)) ||
          (statusFilter === "non_attendee" && !attends(emp));
        return matchesQuery && matchesBranch && matchesStatus;
      });

      var badge = document.getElementById("badge-count");
      if (badge) badge.textContent = filtered.length;
      var ls = document.getElementById("list-status");
      if (ls) {
        ls.textContent = filtered.length === employeesData.length
          ? "Menampilkan semua " + employeesData.length + " karyawan"
          : "Menampilkan " + filtered.length + " dari " + employeesData.length + " karyawan";
      }

      if (resetPage) empPage.page = 1;
      var totalPages = Math.max(1, Math.ceil(filtered.length / 4));
      if (empPage.page > totalPages) empPage.page = totalPages;
      if (empPage.page < 1) empPage.page = 1;
      var pageRows = filtered.slice((empPage.page - 1) * 4, empPage.page * 4);

      if (filtered.length === 0) {
        container.innerHTML =
          '<div class="py-14 px-6 text-center">' +
            '<div class="w-12 h-12 rounded-2xl bg-slate-100 text-slate-400 flex items-center justify-center mx-auto mb-3">' +
              '<svg class="w-6 h-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>' +
            '</div>' +
            '<h3 class="font-display font-semibold text-slate-800 text-sm">Tidak ada karyawan yang sesuai</h3>' +
            '<p class="text-xs text-slate-500 mt-1 max-w-xs mx-auto">Coba ubah kata kunci pencarian atau pilih filter cabang/status lainnya.</p>' +
            '<button type="button" onclick="window.__resetFilters()" class="mt-4 px-4 py-2 rounded-xl bg-slate-100 text-slate-700 text-xs font-semibold hover:bg-slate-200 transition-colors">Reset Filter</button>' +
          '</div>';
        return;
      }

      var rowsHtml = pageRows.map(function (emp) {
        var initials = getInitials(emp.full_name);
        var colorClass = avatarColors[(emp.id ? String(emp.id).charCodeAt(0) : 0) % avatarColors.length];
        var subContact = [emp.email, emp.phone].filter(Boolean).join(" • ") || "-";
        var badgeBase = 'inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs ';
        var attendanceBadge = emp.role === "supervisor"
          ? '<span title="Supervisor selalu ikut absen" class="' + badgeBase + 'font-semibold bg-emerald-50 text-emerald-700 border border-emerald-200/80"><span class="w-1.5 h-1.5 rounded-full bg-emerald-500"></span>Ikut Absensi</span>'
          : emp.is_attendee
            ? '<button type="button" data-toggle-attendee="' + esc(emp.id) + '" title="Klik untuk ubah ke Non-Absensi" class="' + badgeBase + 'font-semibold bg-emerald-50 text-emerald-700 border border-emerald-200/80 hover:bg-emerald-100 transition-colors"><span class="w-1.5 h-1.5 rounded-full bg-emerald-500"></span>Ikut Absensi</button>'
            : '<button type="button" data-toggle-attendee="' + esc(emp.id) + '" title="Klik untuk ubah ke Ikut Absensi" class="' + badgeBase + 'font-medium bg-slate-100 text-slate-600 border border-slate-200/80 hover:bg-slate-200/70 transition-colors"><span class="w-1.5 h-1.5 rounded-full bg-slate-400"></span>Non-Absensi</button>';

        return '<tr class="hover:bg-slate-50/80 transition-colors">' +
          '<td class="py-3.5 pl-6 pr-4">' +
            '<div class="flex items-center gap-3">' +
              '<div class="emp-avatar w-9 h-9 rounded-full border font-display font-bold text-xs flex items-center justify-center shrink-0 ' + colorClass + '">' + esc(initials) + '</div>' +
              '<div class="min-w-0">' +
                '<div class="font-semibold text-slate-900 text-sm truncate">' + esc(emp.full_name) + (emp.is_active === false ? ' <span class="text-xs text-rose-600">(nonaktif)</span>' : '') + '</div>' +
                '<div class="text-xs text-slate-500 truncate mt-0.5">' + esc(subContact) + '</div>' +
              '</div>' +
            '</div>' +
            '<div class="emp-only-phone text-xs text-slate-500 mt-1.5">' +
              esc(emp.position || "-") + ' · ' +
              esc((function () { var d = departments.filter(function (x) { return x.id === emp.department_id; })[0]; return d ? d.name : (emp.department || "-"); })()) +
              '<br>' + esc(branchNameById(emp.branch_id)) + ' · ' + esc(shiftNameById(emp.default_shift_id)) +
              '<br>' + esc(emp.role === "supervisor" ? "Supervisor" : "Karyawan") +
            '</div>' +
          '</td>' +
          '<td class="emp-col-extra py-3.5 px-4">' +
            '<div class="font-medium text-slate-800 text-sm">' + esc(emp.position || "-") + '</div>' +
            '<div class="text-xs text-slate-500 mt-0.5">' + esc((function () { var d = departments.filter(function (x) { return x.id === emp.department_id; })[0]; return d ? d.name : (emp.department || "-"); })()) + '</div>' +
          '</td>' +
          '<td class="emp-col-extra py-3.5 px-4">' +
            '<span class="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-md text-xs font-medium bg-slate-100 text-slate-700 border border-slate-200/60">' +
              '<svg class="w-3 h-3 text-slate-400" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0 1 18 0z"/><circle cx="12" cy="10" r="3"/></svg>' +
              esc(branchNameById(emp.branch_id)) +
            '</span>' +
            '<div class="text-xs text-slate-500 mt-1">' + esc(shiftNameById(emp.default_shift_id)) + '</div>' +
          '</td>' +
          '<td class="emp-col-extra py-3.5 px-4 whitespace-nowrap">' + getRoleBadge(emp.role) + '</td>' +
          '<td class="emp-cell-status py-3.5 px-4 whitespace-nowrap">' +
            '<div class="flex flex-col items-start gap-1">' + attendanceBadge +
              '<button type="button" data-code="' + esc(emp.id) + '" class="inline-flex items-center gap-1 text-[11px] font-semibold text-brand-600 hover:text-brand-700 transition-colors">' +
                '<svg class="w-3 h-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 2l-2 2m-7.61 7.61a5.5 5.5 0 1 1-7.778 7.778 5.5 5.5 0 0 1 7.777-7.777zm0 0L15.5 7.5m0 0l3 3L22 7l-3-3m-3.5 3.5L19 4"/></svg>' +
                'Kode aktivasi' +
              '</button>' +
            '</div>' +
          '</td>' +
          '<td class="py-3.5 pl-4 pr-6 text-right whitespace-nowrap">' +
            '<div class="inline-flex items-center justify-end gap-1">' +
              '<button type="button" data-edit="' + esc(emp.id) + '" title="Edit karyawan" class="p-2 rounded-lg text-slate-500 hover:text-brand-600 hover:bg-brand-50 transition-colors">' +
                '<svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/><path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/></svg>' +
              '</button>' +
            '</div>' +
          '</td>' +
        '</tr>';
      }).join("");

      var pagerHtml = '';
      if (totalPages > 1) {
        var chunkSize = 5;
        var chunkIndex = Math.floor((empPage.page - 1) / chunkSize);
        var chunkStart = chunkIndex * chunkSize + 1;
        var chunkEnd = Math.min(chunkStart + chunkSize - 1, totalPages);
        pagerHtml = '<div class="pager" style="margin:12px 0">';
        if (chunkIndex > 0) pagerHtml += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkStart - 1) + '" aria-label="Sebelumnya">‹</button>';
        else pagerHtml += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Sebelumnya">‹</button>';
        for (var pi = chunkStart; pi <= chunkEnd; pi++) pagerHtml += '<button type="button" class="pager-btn' + (pi === empPage.page ? ' is-active' : '') + '" data-page="' + pi + '">' + pi + '</button>';
        if (chunkEnd < totalPages) pagerHtml += '<button type="button" class="pager-btn pager-arrow" data-page="' + (chunkEnd + 1) + '" aria-label="Berikutnya">›</button>';
        else pagerHtml += '<button type="button" class="pager-btn pager-arrow" disabled aria-label="Berikutnya">›</button>';
        pagerHtml += '</div>';
      }

      container.innerHTML =
        '<div class="w-full overflow-x-auto">' +
          '<table class="emp-table w-full border-collapse text-left">' +
            '<thead>' +
              '<tr class="bg-slate-50/80 border-b border-slate-200/80 text-[11px] font-semibold uppercase tracking-wider text-slate-500">' +
                '<th class="py-3.5 pl-6 pr-4 whitespace-nowrap">Karyawan</th>' +
                '<th class="emp-col-extra py-3.5 px-4 whitespace-nowrap">Jabatan & Divisi</th>' +
                '<th class="emp-col-extra py-3.5 px-4 whitespace-nowrap">Cabang & Shift</th>' +
                '<th class="emp-col-extra py-3.5 px-4 whitespace-nowrap">Peran</th>' +
                '<th class="py-3.5 px-4 whitespace-nowrap">Status Absensi</th>' +
                '<th class="py-3.5 pl-4 pr-6 text-right whitespace-nowrap">Aksi</th>' +
              '</tr>' +
            '</thead>' +
            '<tbody class="divide-y divide-slate-100">' + rowsHtml + '</tbody>' +
          '</table>' +
        '</div>' + pagerHtml;

      container.querySelectorAll("[data-toggle-attendee]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          var id = btn.getAttribute("data-toggle-attendee");
          var emp = employeesData.filter(function (e) { return String(e.id) === String(id); })[0];
          if (!emp) return;
          var res = await Rpc.call("rpc_set_employee_attendee", { p_employee_id: emp.id, p_is_attendee: !emp.is_attendee });
          if (!res.ok) { showToast(res.message || "Gagal.", "error"); return; }
          showToast(emp.full_name + ": " + (!emp.is_attendee ? "Ikut Absensi" : "Non-Absensi"), "ok");
          loadList();
        });
      });
      container.querySelectorAll("[data-edit]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var id = btn.getAttribute("data-edit");
          var emp = employeesData.filter(function (e) { return String(e.id) === String(id); })[0];
          if (emp) openEditDrawer(emp);
        });
      });
      container.querySelectorAll("[data-code]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var id = btn.getAttribute("data-code");
          var emp = employeesData.filter(function (e) { return String(e.id) === String(id); })[0];
          if (emp) openCodeModal(emp);
        });
      });
      container.querySelectorAll(".pager-btn[data-page]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          empPage.page = Number(btn.getAttribute("data-page")) || 1;
          renderEmployeeTable(false);
        });
      });
    }

    async function loadList() {
      var res = await Rpc.select("employees", function (q) {
        return q.eq("company_id", companyId).select("id, full_name, email, phone, position, role, branch_id, department_id, default_shift_id, is_active, is_attendee, employment_status").order("created_at", { ascending: true });
      });
      if (!res.ok) { showToast(res.message || "Gagal memuat.", "error"); return; }
      employeesData = res.data || [];
      updateQuickStats();
      renderEmployeeTable(true);
    }

    window.__resetFilters = function () {
      var s = document.getElementById("search-input"); if (s) s.value = "";
      var b = document.getElementById("filter-branch"); if (b) b.value = "";
      var st = document.getElementById("filter-status"); if (st) st.value = "";
      renderEmployeeTable(true);
    };

    // Drawer controls
    var drawer = document.getElementById("emp-drawer");
    var backdrop = document.getElementById("drawer-backdrop");
    function openAddDrawer() {
      clearErrors();
      form.reset();
      document.getElementById("emp-id").value = "";
      document.getElementById("attendee").checked = true;
      document.getElementById("drawer-title").textContent = "Tambah karyawan baru";
      document.getElementById("drawer-subtitle").textContent = "Isi detail profil, penempatan cabang, dan aturan absensi.";
      document.getElementById("submit").textContent = "Simpan karyawan";
      // reset selects
      var bSel = document.getElementById("branch"); if (bSel) bSel.value = "";
      var sSel = document.getElementById("shift"); if (sSel) sSel.value = "";
      showDrawer();
    }
    document.getElementById("btn-open-drawer").addEventListener("click", openAddDrawer);
    document.getElementById("btn-close-drawer").addEventListener("click", closeDrawer);
    document.getElementById("btn-cancel-drawer").addEventListener("click", closeDrawer);
    if (backdrop) backdrop.addEventListener("click", closeDrawer);
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && drawer && drawer.classList.contains("is-open")) closeDrawer();
    });

    /* ---- Kode aktivasi ---- */
    var codeModal = document.getElementById("code-modal");
    var codeValue = document.getElementById("code-value");
    var codeExpiry = document.getElementById("code-expiry");
    var codeErr = document.getElementById("code-error");
    var codeEmp = document.getElementById("code-emp");
    var btnCopy = document.getElementById("code-copy");
    var btnEmail = document.getElementById("code-email");
    var btnNew = document.getElementById("code-new");
    var codeState = { code: "", emp: null, expiresAt: null };

    function codeError(msg) {
      if (!codeErr) return;
      codeErr.textContent = msg || "";
      codeErr.classList.toggle("hidden", !msg);
    }

    function setCodeBusy(isBusy) {
      if (btnCopy) btnCopy.disabled = isBusy || !codeState.code;
      if (btnEmail) btnEmail.disabled = isBusy || !codeState.code;
      if (btnNew) btnNew.disabled = isBusy;
      if (codeValue && isBusy) codeValue.textContent = "······";
      if (codeExpiry && isBusy) codeExpiry.textContent = "Membuat kode…";
    }

    function openCodeModal(emp) {
      if (!codeModal) return;
      codeState = { code: "", emp: emp, expiresAt: null };
      if (codeEmp) codeEmp.textContent = emp.full_name || "";
      codeError("");
      codeModal.classList.remove("hidden");
      codeModal.classList.add("flex");
      document.body.style.overflow = "hidden";
      requestCode();
    }

    function closeCodeModal() {
      if (!codeModal) return;
      codeModal.classList.add("hidden");
      codeModal.classList.remove("flex");
      document.body.style.overflow = "";
    }

    async function requestCode() {
      var emp = codeState.emp;
      if (!emp) return;
      if (!String(emp.email || "").trim()) {
        setCodeBusy(false);
        if (codeValue) codeValue.textContent = "------";
        if (codeExpiry) codeExpiry.textContent = "";
        codeError("Email karyawan wajib diisi dulu. Buka Edit, isi email, lalu simpan.");
        return;
      }
      setCodeBusy(true);
      codeError("");
      var res = await Rpc.call("rpc_create_invite", { p_employee_id: emp.id });
      if (!res.ok) {
        setCodeBusy(false);
        if (codeValue) codeValue.textContent = "------";
        if (codeExpiry) codeExpiry.textContent = "";
        codeError(res.message || "Gagal membuat kode aktivasi.");
        return;
      }
      var data = res.data || {};
      codeState.code = String(data.code || "");
      codeState.expiresAt = data.expires_at || null;
      if (codeValue) codeValue.textContent = codeState.code || "------";
      if (codeExpiry) {
        codeExpiry.textContent = codeState.expiresAt
          ? "Berlaku sampai " + Ui.date(codeState.expiresAt) + "."
          : "Berlaku 7 hari.";
      }
      setCodeBusy(false);
    }

    if (btnCopy) {
      btnCopy.addEventListener("click", async function () {
        if (!codeState.code) return;
        try {
          await navigator.clipboard.writeText(codeState.code);
          showToast("Kode aktivasi disalin: " + codeState.code, "ok");
        } catch (e) {
          var tmp = document.createElement("textarea");
          tmp.value = codeState.code;
          document.body.appendChild(tmp);
          tmp.select();
          try { document.execCommand("copy"); showToast("Kode aktivasi disalin: " + codeState.code, "ok"); }
          catch (e2) { codeError("Tidak bisa menyalin. Salin manual: " + codeState.code); }
          tmp.remove();
        }
      });
    }

    if (btnEmail) {
      btnEmail.addEventListener("click", function () {
        var emp = codeState.emp;
        if (!codeState.code || !emp) return;
        var to = String(emp.email || "").trim();
        if (!to) {
          codeError("Email karyawan belum diisi. Isi dulu di menu Edit.");
          return;
        }
        codeError("");
        var companyName = (profile.company && profile.company.name) ? profile.company.name : "HariKerja";
        var subject = "Kode aktivasi akun HariKerja - " + companyName;
        var body = "Halo " + (emp.full_name || "") + ",\n\n" +
          "Kode aktivasi akun HariKerja Anda: " + codeState.code + "\n\n" +
          "Buka " + location.origin + "/daftar.html lalu masukkan kode tersebut.\n" +
          (codeState.expiresAt ? "Kode berlaku sampai " + Ui.date(codeState.expiresAt) + ".\n" : "") +
          "\nSalam,\n" + companyName;
        var url = "mailto:" + encodeURIComponent(to) +
          "?subject=" + encodeURIComponent(subject) +
          "&body=" + encodeURIComponent(body);
        window.location.href = url;
        showToast("Membuka aplikasi email…", "ok");
      });
    }

    if (btnNew) btnNew.addEventListener("click", requestCode);

    var codeClose = document.getElementById("code-close");
    if (codeClose) codeClose.addEventListener("click", closeCodeModal);
    if (codeModal) {
      codeModal.addEventListener("click", function (e) {
        if (e.target === codeModal) closeCodeModal();
      });
    }
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && codeModal && !codeModal.classList.contains("hidden")) closeCodeModal();
    });

    var searchInput = document.getElementById("search-input");
    if (searchInput) searchInput.addEventListener("input", function () { renderEmployeeTable(true); });
    var filterBranch = document.getElementById("filter-branch");
    if (filterBranch) filterBranch.addEventListener("change", function () { renderEmployeeTable(true); });
    var filterStatus = document.getElementById("filter-status");
    if (filterStatus) filterStatus.addEventListener("change", function () { renderEmployeeTable(true); });

    await loadOptions();
    await loadList();

    form.addEventListener("submit", async function (e) {
      e.preventDefault();
      clearErrors();
      var idVal = document.getElementById("emp-id").value;
      var fullName = val("full-name");
      var email = val("email").toLowerCase();
      var phone = val("phone");
      var position = val("position") || "Staf";
      var department = val("department");
      var branchId = val("branch");
      var shiftId = val("shift");
      var role = val("role");
      var isAttendee = document.getElementById("attendee").checked;

      var ok = true;
      if (fullName.length < 2) { setFieldError("full-name", "Nama lengkap wajib diisi (minimal 2 karakter)."); ok = false; }
      if (!email) { setFieldError("email", "Email wajib diisi. Email dipakai karyawan untuk aktivasi akun."); ok = false; }
      else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { setFieldError("email", "Format email tidak valid."); ok = false; }
      if (phone && !/^[0-9+\-\s]{8,16}$/.test(phone)) { setFieldError("phone", "Nomor WhatsApp harus berupa 8–16 digit angka."); ok = false; }
      if (!ok) return;

      // map department name -> id (or undefined for new via department_name)
      var deptObj = departments.filter(function (d) { return d.name === department; })[0];
      var finalRole = role;

      var btn = document.getElementById("submit");
      if (btn) { btn.disabled = true; btn.textContent = "Menyimpan…"; }

      if (idVal) {
        var emp = employeesData.filter(function (e) { return String(e.id) === String(idVal); })[0];
        var res = await Rpc.update("employees", {
          full_name: fullName,
          email: email || null,
          phone: phone || null,
          position: position,
          role: finalRole,
          branch_id: branchId || null,
          default_shift_id: shiftId || null,
          is_active: emp ? emp.is_active : true
        }, function (q) { return q.eq("id", idVal).eq("company_id", companyId); });
        if (btn) { btn.disabled = false; btn.textContent = "Simpan perubahan"; }
        if (!res.ok) { showToast(res.message || "Gagal menyimpan.", "error"); return; }
        await Rpc.call("rpc_set_employee_attendee", { p_employee_id: idVal, p_is_attendee: isAttendee });
        showToast('Data "' + fullName + '" berhasil diperbarui!', "ok");
      } else {
        var cRes = await Rpc.call("rpc_create_employee", {
          p_employee: {
            full_name: fullName,
            email: email || undefined,
            phone: phone || undefined,
            position: position,
            role: finalRole,
            branch_id: branchId || undefined,
            shift_id: shiftId || undefined,
            department_name: department || undefined
          }
        });
        if (btn) { btn.disabled = false; btn.textContent = "Simpan karyawan"; }
        if (!cRes.ok) { showToast(cRes.message || "Gagal menyimpan.", "error"); return; }
        var empId = cRes.data && cRes.data.employee_id;
        if (empId) {
          await Rpc.call("rpc_set_employee_attendee", { p_employee_id: empId, p_is_attendee: isAttendee });
        }
        showToast('Karyawan "' + fullName + '" berhasil ditambahkan!', "ok");
      }
      closeDrawer();
      await loadOptions();
      await loadList();
    });
  });
})();