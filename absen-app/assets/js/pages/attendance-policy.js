/* Gaji & Tarif (peran supervisor (HR)). */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function val(id) { var el = document.getElementById(id); return el ? el.value.trim() : ""; }
  function fieldError(id, msg) {
    var hint = document.getElementById(id + "-error");
    if (hint) { hint.textContent = msg || ""; hint.hidden = !msg; }
    var input = document.getElementById(id);
    if (input) input.classList.toggle("is-invalid", Boolean(msg));
    return !msg;
  }

  if (!window.sb) {
    var le = document.getElementById("load-error");
    if (le) { le.textContent = window.SB_ERROR || "Supabase belum siap."; le.hidden = false; }
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/attendance-policy.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    var companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var today = new Date().toISOString().slice(0, 10);
    var pFrom = document.getElementById("p-from");
    if (pFrom && !pFrom.value) pFrom.value = today;
    var cFrom = document.getElementById("c-from");
    if (cFrom && !cFrom.value) cFrom.value = today;

    var employees = [];
    var policyRows = [];
    var policyPage = { page: 1 };
    var compRows = [];
    var compPage = { page: 1 };

    async function loadEmployees() {
      var res = await Rpc.select("employees", function (q) {
        return q.eq("company_id", companyId).eq("is_active", true).select("id, full_name").order("full_name", { ascending: true });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message || "Gagal memuat karyawan."); }
      employees = res.ok ? (res.data || []) : [];
      var sel = document.getElementById("c-emp");
      if (sel) {
        sel.innerHTML = "<option value=''>Pilih karyawan</option>" + employees.map(function (e) {
          return "<option value='" + esc(e.id) + "'>" + esc(e.full_name) + "</option>";
        }).join("");
      }
    }

    async function loadPolicies() {
      var status = document.getElementById("policy-status");
      var list = document.getElementById("policy-list");
      if (status) status.textContent = "Memuat…";
      var res = await Rpc.select("attendance_policies", function (q) {
        return q.eq("company_id", companyId).select("id, name, effective_from, effective_to, late_grace_minutes, late_penalty_per_minute, late_penalty_cap_percent, early_leave_penalty_per_minute, absent_penalty_daily_multiplier, missing_punch_counts_as_absent, require_geofence, extra_rules").order("effective_from", { ascending: false });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message); if (status) status.textContent = ""; return; }
      var rows = res.data || [];
      if (status) status.textContent = rows.length + " kebijakan.";
      policyRows = rows;
      policyPage.page = 1;
      renderPolicies();
    }

    function renderPolicies() {
      var list = document.getElementById("policy-list");
      if (!policyRows.length) { if (list) list.innerHTML = "<p class='muted small'>Belum ada tarif absensi.</p>"; return; }
      Ui.paginate(list, policyRows, 4, policyPage, function (p) {
        var er = p.extra_rules || {};
        var rateAmount = (er.attendance_rate_amount != null) ? er.attendance_rate_amount : (er.rate_kehadiran != null ? er.rate_kehadiran : 0);
        var workingDays = (er.working_days_per_month != null) ? er.working_days_per_month : (er.attendance_rate_days != null ? er.attendance_rate_days : 22);
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<b>" + esc(p.name) + "</b>" +
          "<div class='muted small'>Berlaku: " + esc(p.effective_from) + (p.effective_to ? " - " + esc(p.effective_to) : "") + "</div>" +
          "<div class='muted small'>Toleransi " + esc(p.late_grace_minutes) + " m · potongan terlambat " + esc(p.late_penalty_per_minute) + "/m (maks " + esc(p.late_penalty_cap_percent) + "%) · pulang cepat " + esc(p.early_leave_penalty_per_minute) + "/m · absen " + esc(p.absent_penalty_daily_multiplier) + " hari</div>" +
          "<div class='muted small'>Rate kehadiran: Rp " + esc(rateAmount) + "/hari · Hari kerja: " + esc(workingDays) + " hari/bulan · Absen tidak lengkap: " + (p.missing_punch_counts_as_absent ? "ya" : "tidak") + " · wajib area: " + (p.require_geofence ? "ya" : "tidak") + "</div>" +
        "</div>";
      }, null, renderPolicies);
    }

    /* Terjemahan galat tabel gaji ke kalimat yang bisa ditindaklanjuti. */
    function compError(r) {
      if (r.code === "23505") return "Gaji karyawan untuk tanggal mulai ini sudah ada. Ubah tanggal mulai, atau muat ulang halaman lalu simpan lagi.";
      if (r.code === "23503") return "Karyawan tidak ditemukan. Pilih karyawan lagi.";
      if (r.code === "42501") return "Anda tidak punya hak untuk mengubah gaji.";
      return r.message || "Gagal menyimpan gaji.";
    }

    async function findComp(empId, from) {
      var res = await Rpc.select("employee_compensations", function (q) {
        return q.eq("company_id", companyId).eq("employee_id", empId).eq("effective_from", from)
          .select("id, base_salary, fixed_allowance").limit(1);
      });
      if (!res.ok) return { ok: false, code: res.code, message: res.message, row: null };
      return { ok: true, row: (res.data && res.data.length) ? res.data[0] : null };
    }

    async function loadComps() {
      var status = document.getElementById("comp-status");
      var list = document.getElementById("comp-list");
      if (status) status.textContent = "Memuat…";
      var res = await Rpc.select("employee_compensations", function (q) {
        return q.eq("company_id", companyId).select("id, employee_id, base_salary, fixed_allowance, effective_from, effective_to").order("effective_from", { ascending: false });
      });
      if (!res.ok) { Ui.alert("load-error", "error", res.message); if (status) status.textContent = ""; return; }
      var rows = res.data || [];
      var empMap = {};
      employees.forEach(function (e) { empMap[e.id] = e.full_name; });
      if (status) status.textContent = rows.length + " data gaji.";
      compRows = rows;
      compPage.page = 1;
      renderComps();
    }

    function renderComps() {
      var list = document.getElementById("comp-list");
      if (!compRows.length) { if (list) list.innerHTML = "<p class='muted small'>Belum ada gaji karyawan.</p>"; return; }
      var empMap = {};
      employees.forEach(function (e) { empMap[e.id] = e.full_name; });
      Ui.paginate(list, compRows, 4, compPage, function (c) {
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<b>" + esc(empMap[c.employee_id] || c.employee_id) + "</b>" +
          "<div class='muted small'>Gaji pokok " + Ui.rupiah(c.base_salary) + " · tunjangan " + Ui.rupiah(c.fixed_allowance) + "</div>" +
          "<div class='muted small'>Berlaku: " + esc(c.effective_from) + (c.effective_to ? " - " + esc(c.effective_to) : "") + "</div>" +
        "</div>";
      }, null, renderComps);
    }

    async function maybeFinish() {
      var setup = await Guard.computeSetup(companyId);
      if (setup.ok && setup.complete) {
        Nav.setSetupDone(companyId, true);
        var msgEl = document.getElementById("msg");
        if (msgEl) {
          msgEl.innerHTML = '<a class="btn btn--primary btn--block" href="/pages/hr/dashboard.html">Selesai</a>';
          msgEl.hidden = false;
        }
        setTimeout(function () { window.location.replace("/pages/hr/dashboard.html"); }, 1500);
      }
    }

    document.getElementById("policy-form").addEventListener("submit", async function (e) {
      e.preventDefault();
      Ui.clear("msg");
      var name = val("p-name");
      var from = val("p-from");
      var to = val("p-to");
      var grace = val("p-grace");
      var late = val("p-late");
      var cap = val("p-cap");
      var early = val("p-early");
      var absent = val("p-absent");
      if (name.length < 2) { Ui.alert("msg", "error", "Nama kebijakan minimal 2 huruf."); return; }
      if (!from) { Ui.alert("msg", "error", "Tanggal mulai wajib diisi."); return; }

      Ui.busy(document.getElementById("p-submit"), true, "Menyimpan…");
      var policyPayload = {
        company_id: companyId,
        name: name,
        effective_from: from,
        effective_to: to || null,
        late_grace_minutes: grace === "" ? 0 : Number(grace),
        late_penalty_per_minute: late === "" ? 0 : Number(late),
        late_penalty_cap_percent: cap === "" ? 100 : Number(cap),
        early_leave_penalty_per_minute: early === "" ? 0 : Number(early),
        absent_penalty_daily_multiplier: absent === "" ? 1 : Number(absent),
        missing_punch_counts_as_absent: document.getElementById("p-missing").checked,
        require_geofence: document.getElementById("p-geofence").checked,
        allow_outside_geofence_with_approval: false,
        require_biometric: false,
        extra_rules: {
          working_days_per_month: (document.getElementById("p-working-days") && document.getElementById("p-working-days").value !== "") ? Number(document.getElementById("p-working-days").value) : 22,
          attendance_rate_amount: (document.getElementById("p-attendance-rate") && document.getElementById("p-attendance-rate").value !== "") ? Number(document.getElementById("p-attendance-rate").value) : 0
        }
      };

      // Cek apakah sudah ada kebijakan dengan tanggal mulai yang sama.
      var existing = await Rpc.select("attendance_policies", function (q) {
        return q.eq("company_id", companyId).eq("effective_from", from).select("id").limit(1);
      });
      var existingId = (existing.ok && existing.data && existing.data.length) ? existing.data[0].id : null;

      var r;
      if (existingId) {
        r = await Rpc.update("attendance_policies", policyPayload, function (q) {
          return q.eq("id", existingId).eq("company_id", companyId);
        });
        r = r.ok ? { ok: true, data: [{ id: existingId }] } : { ok: false, error: { message: r.message } };
      } else {
        var ins = await window.sb.from("attendance_policies").insert(policyPayload).select("id").maybeSingle();
        r = ins.error ? { ok: false, error: ins.error } : { ok: true, data: ins.data ? [ins.data] : [] };
      }
      Ui.busy(document.getElementById("p-submit"), false);
      if (!r.ok || !r.data || !r.data.length) { Ui.alert("msg", "error", (r.error && r.error.message) || "Gagal menyimpan."); return; }
      Ui.toast(existingId ? "Tarif absensi diperbarui." : "Tarif absensi tersimpan.", "ok");
      Ui.alert("msg", "ok", existingId ? "Kebijakan untuk tanggal ini sudah ada, jadi datanya diperbarui." : "Kebijakan berhasil disimpan.");
      loadPolicies();
      maybeFinish();
    });

    var compForm = document.getElementById("comp-form");
    if (compForm) compForm.addEventListener("submit", async function (e) {
      e.preventDefault();
      Ui.clear("msg");
      var empId = val("c-emp");
      var base = val("c-base");
      var allow = val("c-allow");
      var from = val("c-from");
      var to = val("c-to");
      if (!empId) { Ui.alert("msg", "error", "Pilih karyawan."); return; }
      if (!base || Number(base) < 0) { Ui.alert("msg", "error", "Gaji pokok wajib diisi."); return; }
      if (!from) { Ui.alert("msg", "error", "Tanggal mulai wajib diisi."); return; }

      Ui.busy(document.getElementById("c-submit"), true, "Menyimpan…");
      var payload = {
        base_salary: Number(base),
        fixed_allowance: allow === "" ? 0 : Number(allow),
        currency: "IDR",
        effective_to: to || null
      };
      var found = await findComp(empId, from);
      var existingId = found.row ? found.row.id : null;
      var r;
      if (existingId) {
        r = await Rpc.update("employee_compensations", payload, function (q) {
          return q.eq("id", existingId).eq("company_id", companyId);
        });
      } else {
        var ins = await window.sb.from("employee_compensations").insert(Object.assign({
          company_id: companyId,
          employee_id: empId,
          effective_from: from
        }, payload)).select("id");
        /* Tabel ini bisa tidak mengembalikan baris walau simpan berhasil, jadi
           hasil akhirnya dicek ulang dengan membaca barisnya. */
        r = ins.error ? { ok: false, code: ins.error.code || null, message: ins.error.message } : { ok: true, data: ins.data || [] };
      }
      if (r.ok) {
        var check = await findComp(empId, from);
        var saved = check.row && Number(check.row.base_salary) === payload.base_salary && Number(check.row.fixed_allowance) === payload.fixed_allowance;
        if (!saved) {
          r = check.ok
            ? { ok: false, code: "42501", message: "Gaji tidak tersimpan. Anda mungkin tidak punya hak mengubah gaji." }
            : { ok: false, code: check.code, message: check.message };
        }
      }
      Ui.busy(document.getElementById("c-submit"), false);
      if (!r.ok) { Ui.alert("msg", "error", compError(r)); return; }
      Ui.toast(existingId ? "Gaji diperbarui." : "Gaji tersimpan.", "ok");
      Ui.alert("msg", "ok", existingId
        ? "Gaji karyawan untuk tanggal ini sudah ada, jadi datanya diperbarui."
        : "Gaji karyawan berhasil disimpan.");
      var baseInput = document.getElementById("c-base");
      if (baseInput) baseInput.value = "";
      var allowInput = document.getElementById("c-allow");
      if (allowInput) allowInput.value = "0";
      loadComps();
      maybeFinish();
    });

    // --- Saldo cuti ---
    var balanceEmployees = [];
    var balanceTypes = [];

    async function loadBalanceEmployees() {
      var res = await Rpc.select("employees", function (q) {
        return q.eq("company_id", companyId).eq("is_active", true).select("id, full_name").order("full_name", { ascending: true });
      });
      balanceEmployees = res.ok ? (res.data || []) : [];
      var sel = document.getElementById("b-emp");
      if (sel) sel.innerHTML = "<option value=''>Pilih karyawan</option>" + balanceEmployees.map(function (e) {
        return "<option value='" + esc(e.id) + "'>" + esc(e.full_name) + "</option>";
      }).join("");
    }

    async function loadBalanceTypes() {
      var res = await Rpc.select("leave_types", function (q) {
        return q.eq("company_id", companyId).select("id, name").order("name", { ascending: true });
      });
      balanceTypes = res.ok ? (res.data || []) : [];
      var sel = document.getElementById("b-type");
      if (sel) sel.innerHTML = "<option value=''>Pilih jenis cuti</option>" + balanceTypes.map(function (t) {
        return "<option value='" + esc(t.id) + "'>" + esc(t.name) + "</option>";
      }).join("");
    }

    async function loadBalances() {
      var status = document.getElementById("balance-status");
      var list = document.getElementById("balance-list");
      if (status) status.textContent = "Memuat…";
      var res = await Rpc.select("leave_balances", function (q) {
        return q.eq("company_id", companyId).select("id, employee_id, leave_type_id, balance_year, remaining_days, entitled_days").order("balance_year", { ascending: false });
      });
      if (!res.ok) { if (status) status.textContent = ""; return; }
      var rows = res.data || [];
      var empMap = {}; balanceEmployees.forEach(function (e) { empMap[e.id] = e.full_name; });
      var typeMap = {}; balanceTypes.forEach(function (t) { typeMap[t.id] = t.name; });
      if (status) status.textContent = rows.length + " saldo.";
      if (!rows.length) { if (list) list.innerHTML = "<p class='muted small'>Belum ada saldo cuti.</p>"; return; }
      if (list) list.innerHTML = rows.map(function (b) {
        return "<div class='card' style='margin-bottom:var(--space-3);padding:var(--space-3)'>" +
          "<b>" + esc(empMap[b.employee_id] || b.employee_id) + "</b> · " + esc(typeMap[b.leave_type_id] || b.leave_type_id) +
          "<div class='muted small'>Tahun " + esc(b.balance_year) + " · Saldo " + esc(b.remaining_days) + " hari (hak " + esc(b.entitled_days) + ")</div>" +
        "</div>";
      }).join("");
    }

    var bf = document.getElementById("balance-form");
    if (bf) bf.addEventListener("submit", async function (e) {
      e.preventDefault();
      var empId = (document.getElementById("b-emp") || {}).value || "";
      var typeId = (document.getElementById("b-type") || {}).value || "";
      var year = Number((document.getElementById("b-year") || {}).value || 0);
      var days = Number((document.getElementById("b-days") || {}).value || 0);
      if (!empId || !typeId || !year) { Ui.alert("msg", "error", "Lengkapi data saldo cuti."); return; }
      Ui.busy(document.getElementById("b-submit"), true, "Menyimpan…");
      var payload = {
        company_id: companyId,
        employee_id: empId,
        leave_type_id: typeId,
        balance_year: year,
        entitled_days: days,
        used_days: 0,
        pending_days: 0
      };
      // upsert manual: cek existing
      var existing = await Rpc.select("leave_balances", function (q) {
        return q.eq("company_id", companyId).eq("employee_id", empId).eq("leave_type_id", typeId).eq("balance_year", year).select("id").limit(1);
      });
      var existingId = (existing.ok && existing.data && existing.data.length) ? existing.data[0].id : null;
      var r;
      if (existingId) {
        r = await Rpc.update("leave_balances", { entitled_days: days }, function (q) {
          return q.eq("id", existingId).eq("company_id", companyId);
        });
      } else {
        var ins = await window.sb.from("leave_balances").insert(payload).select("id");
        r = ins.error ? { ok: false, message: ins.error.message } : { ok: true };
      }
      Ui.busy(document.getElementById("b-submit"), false);
      if (!r.ok) { Ui.alert("msg", "error", r.message || "Gagal menyimpan saldo."); return; }
      Ui.toast("Saldo cuti tersimpan.", "ok");
      loadBalances();
    });

    var by = document.getElementById("b-year");
    if (by && !by.value) by.value = new Date().getFullYear();

    await loadPolicies();
    await loadBalanceEmployees();
    await loadBalanceTypes();
    await loadBalances();
  });
})();
