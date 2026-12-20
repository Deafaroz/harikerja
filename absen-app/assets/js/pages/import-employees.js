/* Import karyawan massal (peran supervisor (HR)). */
(function () {
  function esc(v) { return String(v == null ? "" : v).replace(/[&<>\"']/g, function (c) { return { "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]; }); }
  function val(id) { var el = document.getElementById(id); return el ? el.value.trim() : ""; }

  var form = document.getElementById("file");
  if (!form) return;

  if (!window.sb) {
    var le = document.getElementById("load-error");
    if (le) { le.textContent = window.SB_ERROR || "Supabase belum siap."; le.hidden = false; }
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/import-employees.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Perusahaan";
    var companyId = profile.companyId;
    if (!companyId) { Ui.alert("load-error", "error", "Akun ini belum terhubung ke perusahaan."); return; }

    var branches = [];
    var shifts = [];
    var branchMap = {}; // lower name -> id
    var shiftMap = {};  // lower name -> id

    async function loadOptions() {
      var bRes = await Rpc.select("branches", function (q) {
        return q.eq("company_id", companyId).select("id, name, is_active").order("created_at", { ascending: true });
      });
      var sRes = await Rpc.select("shifts", function (q) {
        return q.eq("company_id", companyId).select("id, name, is_active").order("created_at", { ascending: true });
      });
      branches = (bRes.ok ? (bRes.data || []) : []);
      shifts = (sRes.ok ? (sRes.data || []) : []);
      branches.forEach(function (b) { if (b.is_active) branchMap[String(b.name || "").toLowerCase().trim()] = b.id; });
      shifts.forEach(function (s) { if (s.is_active) shiftMap[String(s.name || "").toLowerCase().trim()] = s.id; });
    }

    var HEADER_ALIASES = {
      "nama": "nama", "name": "nama", "full_name": "nama", "fullname": "nama",
      "email": "email", "e_mail": "email",
      "whatsapp": "whatsapp", "wa": "whatsapp", "phone": "whatsapp", "no_hp": "whatsapp", "telepon": "whatsapp", "no_telepon": "whatsapp",
      "jabatan": "jabatan", "position": "jabatan", "posisi": "jabatan",
      "peran": "peran", "role": "peran",
      "cabang": "cabang", "branch": "cabang", "branch_name": "cabang", "nama_cabang": "cabang",
      "shift": "shift", "shift_name": "shift", "nama_shift": "shift", "jam_kerja": "shift",
      "divisi": "divisi", "department": "divisi", "department_name": "divisi", "divisi_name": "divisi",
      "ikut_absensi": "ikut_absensi", "is_attendee": "ikut_absensi", "absensi": "ikut_absensi", "ikut": "ikut_absensi"
    };

    function normalizeHeader(h) {
      var key = String(h == null ? "" : h).trim().toLowerCase().replace(/\s+/g, "_");
      return HEADER_ALIASES[key] || null;
    }

    function parseCsv(text) {
      var rows = [];
      var row = [];
      var field = "";
      var inQuotes = false;
      var i = 0;
      var len = text.length;
      while (i < len) {
        var c = text.charAt(i);
        if (inQuotes) {
          if (c === '"') {
            if (text.charAt(i + 1) === '"') { field += '"'; i++; }
            else inQuotes = false;
          } else {
            field += c;
          }
        } else {
          if (c === '"') {
            inQuotes = true;
          } else if (c === ',') {
            row.push(field);
            field = "";
          } else if (c === '\n') {
            row.push(field);
            field = "";
            rows.push(row);
            row = [];
          } else if (c === '\r') {
            // skip
          } else {
            field += c;
          }
        }
        i++;
      }
      if (field !== "" || row.length > 0) {
        row.push(field);
        rows.push(row);
      }
      return rows;
    }

    var state = {
      headers: [],
      rawRows: [],
      parsed: [] // array of { rowNo, data, errors:[], valid, imported:null }
    };

    function parseAttendee(v) {
      var s = String(v == null ? "" : v).trim().toLowerCase();
      if (s === "") return { value: true, ok: true };
      if (["ya","yes","true","1","y","ikut"].indexOf(s) !== -1) return { value: true, ok: true };
      if (["tidak","no","false","0","n","tidak ikut"].indexOf(s) !== -1) return { value: false, ok: true };
      return { value: true, ok: false };
    }

    function validateRow(data) {
      var errors = [];
      var nama = (data.nama || "").trim();
      if (nama.length < 2) errors.push("Nama minimal 2 huruf.");
      var email = (data.email || "").trim().toLowerCase();
      if (!email) errors.push("Email wajib diisi.");
      else if (!/^[^@\s]+@[^@\s]+\.[^@\s]{2,}$/.test(email)) errors.push("Email belum benar.");
      var phone = (data.phone || "").trim();
      if (phone && !/^(\+?62|0)8[0-9]{7,13}$/.test(phone)) errors.push("Nomor WA belum benar.");
      var role = (data.role || "employee").trim().toLowerCase();
      if (role === "") role = "employee";
      if (["employee","supervisor"].indexOf(role) === -1) errors.push("Peran tidak dikenal.");
      var branchName = (data.cabang || "").trim();
      var branchId = null;
      if (branchName) {
        branchId = branchMap[branchName.toLowerCase()];
        if (!branchId) errors.push("Cabang tidak ditemukan: " + branchName);
      }
      var shiftName = (data.shift || "").trim();
      var shiftId = null;
      if (shiftName) {
        shiftId = shiftMap[shiftName.toLowerCase()];
        if (!shiftId) errors.push("Shift tidak ditemukan: " + shiftName);
      }
      var attendeeRes = parseAttendee(data.ikut_absensi);
      if (!attendeeRes.ok) errors.push("Nilai ikut_absensi tidak dikenal.");
      var dept = (data.divisi || "").trim();
      if (dept && dept.length < 2) errors.push("Divisi terlalu pendek.");

      return {
        ok: errors.length === 0,
        errors: errors,
        normalized: {
          full_name: nama,
          email: email,
          phone: phone,
          position: (data.jabatan || "").trim(),
          role: role || "employee",
          branch_id: branchId,
          shift_id: shiftId,
          department_name: dept,
          is_attendee: attendeeRes.value
        }
      };
    }

    function renderPreview() {
      var wrap = document.getElementById("preview-wrap");
      var status = document.getElementById("preview-status");
      if (!state.parsed.length) {
        if (wrap) wrap.innerHTML = "";
        if (status) status.textContent = "Belum ada berkas.";
        return;
      }
      var validCount = state.parsed.filter(function (r) { return r.valid; }).length;
      if (status) status.textContent = state.parsed.length + " baris, " + validCount + " valid.";

      var html = "<table style='width:100%;border-collapse:collapse;font-size:0.85rem'>";
      html += "<thead><tr style='background:var(--c-bg)'>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>No</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Nama</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Email</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Peran</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Cabang</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Shift</th>";
      html += "<th style='padding:8px;border:1px solid var(--c-border);text-align:left'>Status</th>";
      html += "</tr></thead><tbody>";
      state.parsed.forEach(function (r) {
        var d = r.normalized || {};
        var statusText = r.valid ? "Valid" : r.errors.join("; ");
        if (r.imported) {
          statusText = r.imported.ok ? "Berhasil" : ("Gagal: " + (r.imported.message || ""));
        }
        var badgeClass = r.imported ? (r.imported.ok ? "badge-ok" : "badge-danger") : (r.valid ? "badge-ok" : "badge-danger");
        html += "<tr>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + r.rowNo + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + esc(d.full_name || r.data.nama || "") + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + esc(d.email || "") + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + esc(d.role || "") + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + esc((r.data.cabang || "").trim() || "(auto)") + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'>" + esc((r.data.shift || "").trim() || "(auto)") + "</td>";
        html += "<td style='padding:8px;border:1px solid var(--c-border)'><span class='badge " + badgeClass + "'>" + esc(statusText) + "</span></td>";
        html += "</tr>";
      });
      html += "</tbody></table>";
      wrap.innerHTML = html;

      var importBtn = document.getElementById("import-btn");
      if (importBtn) importBtn.disabled = (validCount === 0);
    }

    function parseFile(file) {
      var name = (file.name || "").toLowerCase();
      if (name.endsWith(".csv")) {
        var reader = new FileReader();
        reader.onload = function (e) {
          var text = String(e.target.result || "");
          var rows = parseCsv(text);
          processRows(rows);
        };
        reader.readAsText(file, "utf-8");
      } else {
        if (!window.XLSX) { Ui.alert("msg", "error", "Pustaka Excel belum termuat."); return; }
        var reader2 = new FileReader();
        reader2.onload = function (e) {
          try {
            var wb = XLSX.read(e.target.result, { type: "array" });
            var ws = wb.Sheets[wb.SheetNames[0]];
            var json = XLSX.utils.sheet_to_json(ws, { defval: "" });
            // convert to array-of-arrays with header
            if (!json.length) { processRows([]); return; }
            var headers = Object.keys(json[0]);
            var rows = [headers];
            json.forEach(function (obj) {
              rows.push(headers.map(function (h) { return obj[h]; }));
            });
            processRows(rows);
          } catch (err) {
            Ui.alert("msg", "error", "Gagal membaca berkas Excel.");
          }
        };
        reader2.readAsArrayBuffer(file);
      }
    }

    function processRows(rows) {
      if (!rows || !rows.length) {
        Ui.alert("msg", "error", "Berkas kosong.");
        state.parsed = [];
        renderPreview();
        return;
      }
      // remove empty trailing rows
      var filtered = rows.filter(function (r) {
        return r && r.some(function (c) { return String(c == null ? "" : c).trim() !== ""; });
      });
      if (!filtered.length) {
        Ui.alert("msg", "error", "Berkas kosong.");
        state.parsed = [];
        renderPreview();
        return;
      }
      var headerRow = filtered[0];
      var fieldMap = headerRow.map(normalizeHeader);
      var hasName = fieldMap.indexOf("nama") !== -1;
      if (!hasName) {
        Ui.alert("msg", "error", "Kolom 'nama' wajib ada di baris pertama.");
        return;
      }
      var parsed = [];
      for (var i = 1; i < filtered.length; i++) {
        var raw = filtered[i];
        var data = {};
        fieldMap.forEach(function (field, idx) {
          if (!field) return;
          data[field] = raw[idx];
        });
        var v = validateRow(data);
        parsed.push({
          rowNo: i,
          data: data,
          errors: v.errors,
          valid: v.ok,
          normalized: v.normalized,
          imported: null
        });
      }
      state.parsed = parsed;
      Ui.clear("msg");
      renderPreview();
    }

    async function doImport() {
      var validRows = state.parsed.filter(function (r) { return r.valid && !r.imported; });
      if (!validRows.length) { Ui.toast("Tidak ada baris valid untuk diimport.", "info"); return; }
      var btn = document.getElementById("import-btn");
      Ui.busy(btn, true, "Mengimport…");
      var done = 0;
      var okCount = 0;
      var failCount = 0;
      for (var i = 0; i < validRows.length; i++) {
        var r = validRows[i];
        var n = r.normalized;
        var res = await Rpc.call("rpc_create_employee", {
          p_employee: {
            full_name: n.full_name,
            email: n.email || undefined,
            phone: n.phone || undefined,
            position: n.position || undefined,
            role: n.role,
            branch_id: n.branch_id || undefined,
            shift_id: n.shift_id || undefined,
            department_name: n.department_name || undefined
          }
        });
        if (res.ok) {
          var empId = res.data && res.data.employee_id;
          if (empId) {
            await Rpc.call("rpc_set_employee_attendee", { p_employee_id: empId, p_is_attendee: n.is_attendee });
          }
          r.imported = { ok: true, message: null };
          okCount++;
        } else {
          r.imported = { ok: false, message: res.message };
          failCount++;
        }
        done++;
        Ui.toast("Import " + done + "/" + validRows.length, "info");
        renderPreview();
      }
      Ui.busy(btn, false);
      var msg = "Import selesai: " + okCount + " berhasil, " + failCount + " gagal.";
      Ui.alert("msg", failCount ? "warn" : "ok", msg);
      Ui.toast(msg, failCount ? "warn" : "ok");
    }

    function downloadText(filename, text) {
      if (window.NativeIO && NativeIO.saveText(filename, text, "text/csv;charset=utf-8")) return;
      var blob = new Blob([text], { type: "text/csv;charset=utf-8;" });
      var url = URL.createObjectURL(blob);
      var a = document.createElement("a");
      a.href = url;
      a.download = filename;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
    }

    var templateHeader = "nama,email,whatsapp,jabatan,peran,cabang,shift,divisi,ikut_absensi";
    var exampleCsv = templateHeader + "\n" +
      "Budi Santoso,budi.santoso@contoh.id,081234567890,Staff Produksi,employee,,,Produksi,ya\n" +
      "Siti Aminah,siti.aminah@contoh.id,081298765432,Supervisor Lapangan,supervisor,,,Produksi,ya\n" +
      "Ahmad Fauzi,ahmad.fauzi@contoh.id,081355566677,HR Staff,supervisor,,,Human Resource,tidak\n";

    await loadOptions();

    document.getElementById("file").addEventListener("change", function (e) {
      var f = e.target.files && e.target.files[0];
      if (!f) return;
      Ui.clear("msg");
      document.getElementById("file-error").hidden = true;
      parseFile(f);
    });

    document.getElementById("validate-btn").addEventListener("click", function () {
      var f = document.getElementById("file").files && document.getElementById("file").files[0];
      if (!f) { Ui.alert("msg", "warn", "Pilih berkas dulu."); return; }
      parseFile(f);
    });

    document.getElementById("import-btn").addEventListener("click", doImport);

    document.getElementById("download-template").addEventListener("click", function () {
      downloadText("template-import-karyawan.csv", templateHeader + "\n");
    });

    document.getElementById("download-example").addEventListener("click", function () {
      downloadText("contoh-import-karyawan.csv", exampleCsv);
    });
  });
})();