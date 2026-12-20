/* Form data perusahaan (peran supervisor (HR)).
 * Isi: nama, nama legal, NPWP, email tagihan, alamat, zona waktu.
 * Disimpan langsung ke tabel companies (RLS membatasi ke supervisor (HR)).
 * Tampilan: kartu dua kolom, pill status, skeleton, pratinjau jam lokal.
 */
(function () {
  function value(id) {
    var input = document.getElementById(id);
    return input ? input.value.trim() : "";
  }

  function fieldError(id, message) {
    var hint = document.getElementById(id + "-error");
    if (hint) {
      hint.textContent = message || "";
      hint.hidden = !message;
    }
    var input = document.getElementById(id);
    if (input) input.classList.toggle("is-invalid", Boolean(message));
    return !message;
  }

  function setVal(id, v) {
    var input = document.getElementById(id);
    if (input && v != null) input.value = v;
  }

  var form = document.getElementById("company-form");
  var submit = document.getElementById("submit");
  var msg = document.getElementById("msg");
  var loading = document.getElementById("loading");
  var TIMEZONES = ["Asia/Jakarta", "Asia/Makassar", "Asia/Jayapura"];
  var TZ_LABEL = { "Asia/Jakarta": "WIB", "Asia/Makassar": "WITA", "Asia/Jayapura": "WIT" };
  var STATUS_MAP = {
    active: ["Aktif", false],
    pending: ["Menunggu", true],
    suspended: ["Ditangguhkan", true],
    inactive: ["Nonaktif", true]
  };

  if (!form) return;

  /* Skeleton dimatikan saat data siap. */
  function stopLoading() {
    if (loading) loading.hidden = true;
  }

  /* Pill status di kanan judul. */
  function showStatus(status) {
    var textEl = document.getElementById("company-status");
    var dotEl = document.getElementById("status-dot");
    var key = String(status || "active").toLowerCase();
    var pair = STATUS_MAP[key];
    var label = pair ? pair[0] : key.charAt(0).toUpperCase() + key.slice(1);
    var warn = pair ? pair[1] : false;
    if (textEl) textEl.textContent = label;
    if (dotEl) dotEl.className = "cp-dot" + (warn ? " cp-dot--warn" : "");
  }

  /* Pratinjau jam lokal sesuai zona waktu terpilih. */
  var tzTimer = null;
  function updateClock() {
    var tzSelect = document.getElementById("timezone");
    var timeEl = document.getElementById("tz-time-preview");
    var dateEl = document.getElementById("tz-date-preview");
    if (!tzSelect || !timeEl || !dateEl) return;
    var tz = tzSelect.value;
    var now = new Date();
    try {
      timeEl.textContent = new Intl.DateTimeFormat("id-ID", {
        timeZone: tz, hour: "2-digit", minute: "2-digit", second: "2-digit", hour12: false
      }).format(now).replace(/\./g, ":") + " " + (TZ_LABEL[tz] || "");
      dateEl.textContent = new Intl.DateTimeFormat("id-ID", {
        timeZone: tz, weekday: "long", day: "numeric", month: "long", year: "numeric"
      }).format(now);
    } catch (e) {
      timeEl.textContent = now.toTimeString().slice(0, 8);
      dateEl.textContent = "";
    }
  }

  function startClock() {
    updateClock();
    if (tzTimer) clearInterval(tzTimer);
    tzTimer = setInterval(updateClock, 1000);
  }

  var tzSelectEl = document.getElementById("timezone");
  if (tzSelectEl) tzSelectEl.addEventListener("change", updateClock);

  /* NPWP: rapikan jadi 00.000.000.0-000.000 saat diketik. */
  function formatNpwp(raw) {
    var digits = String(raw || "").replace(/\D/g, "");
    if (!digits.length || digits.length > 15) return raw;
    var out = "";
    for (var i = 0; i < digits.length; i++) {
      if (i === 2 || i === 5 || i === 8 || i === 12) out += ".";
      if (i === 9) out += "-";
      out += digits[i];
    }
    return out;
  }

  var taxInput = document.getElementById("tax-id");
  if (taxInput) {
    taxInput.addEventListener("input", function () {
      var pos = taxInput.selectionStart;
      var before = taxInput.value.length;
      var formatted = formatNpwp(taxInput.value);
      if (formatted !== taxInput.value) {
        taxInput.value = formatted;
        var delta = formatted.length - before;
        if (typeof pos === "number") {
          try { taxInput.setSelectionRange(pos + delta, pos + delta); } catch (e) { /* abaikan */ }
        }
      }
    });
  }

  /* Nama perusahaan langsung tampil di topbar. */
  var nameInput = document.getElementById("name");
  var companyLine = document.getElementById("company-line");
  if (nameInput && companyLine) {
    nameInput.addEventListener("input", function () {
      companyLine.textContent = nameInput.value.trim() || "Data Perusahaan";
    });
  }

  if (!window.sb) {
    if (loading) loading.textContent = window.SB_ERROR || "Supabase belum siap.";
    if (submit) submit.disabled = true;
    return;
  }

  Guard.requireAuth({ roles: Guard.roles.setup }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/setup/company.html" });
    var avatar = document.getElementById("btn-account");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase() || "?";
    }
    if (companyLine) companyLine.textContent = (profile.company && profile.company.name) ? profile.company.name : "Data Perusahaan";

    var companyId = profile.companyId;
    if (!companyId) {
      Ui.alert(msg, "error", "Akun ini belum terhubung ke perusahaan.");
      showStatus("inactive");
      if (submit) submit.disabled = true;
      stopLoading();
      return;
    }

    /* Muat data perusahaan. */
    var res = await Rpc.select("companies", function (q) {
      return q.eq("id", companyId).select("id, name, legal_name, tax_id, billing_email, address, timezone, currency, status");
    });

    if (!res.ok || !res.data || !res.data.length) {
      Ui.alert(msg, "error", res.message || "Data perusahaan tidak bisa dimuat.");
      showStatus("inactive");
      if (submit) submit.disabled = true;
      stopLoading();
      return;
    }

    var company = res.data[0];
    setVal("name", company.name);
    setVal("legal-name", company.legal_name);
    setVal("tax-id", company.tax_id);
    setVal("billing-email", company.billing_email);
    setVal("address", company.address);
    setVal("timezone", company.timezone || "Asia/Jakarta");

    if (company.name && companyLine) companyLine.textContent = company.name;
    showStatus(company.status);
    startClock();

    stopLoading();
    form.hidden = false;

    form.addEventListener("submit", async function (event) {
      event.preventDefault();
      Ui.clear(msg);
      try {
        var name = value("name");
        var legalName = value("legal-name");
        var taxId = value("tax-id");
        var billingEmail = value("billing-email").toLowerCase();
        var address = value("address");
        var timezone = value("timezone");
        var taxDigits = taxId.replace(/\D/g, "");

        var ok = true;
        ok = fieldError("name", name.length >= 2 ? "" : "Nama perusahaan minimal 2 huruf.") && ok;
        ok = fieldError("legal-name", legalName.length >= 2 ? "" : "Nama legal minimal 2 huruf.") && ok;
        ok = fieldError("tax-id", taxDigits.length >= 15 ? "" : "NPWP harus 15 atau 16 digit angka.") && ok;
        ok = fieldError("billing-email", /^[^@\s]+@[^@\s]+\.[^@\s]{2,}$/.test(billingEmail) ? "" : "Email tagihan belum benar.") && ok;
        ok = fieldError("address", address.length >= 10 ? "" : "Alamat minimal 10 karakter.") && ok;
        ok = fieldError("timezone", TIMEZONES.indexOf(timezone) !== -1 ? "" : "Zona waktu tidak dikenal.") && ok;

        if (!ok) {
          showStatus("pending");
          Ui.toast("Periksa kembali kolom yang belum benar.", "error");
          return;
        }

        Ui.busy(submit, true, "Menyimpan…");

        var update = await window.sb
          .from("companies")
          .update({
            name: name,
            legal_name: legalName,
            tax_id: taxId,
            billing_email: billingEmail,
            address: address,
            timezone: timezone,
            updated_at: new Date().toISOString()
          })
          .eq("id", companyId)
          .select("id, name, legal_name, tax_id, billing_email, address, timezone, status")
          .maybeSingle();

        Ui.busy(submit, false);

        if (update.error || !update.data) {
          var err = update.error || { message: "Data tidak tersimpan." };
          Ui.alert(msg, "error", err.message || "Data tidak tersimpan.");
          return;
        }

        if (companyLine) companyLine.textContent = update.data.name || name;
        showStatus(update.data.status || "active");
        Ui.toast("Data perusahaan berhasil disimpan.", "ok");
        Ui.alert(msg, "ok", "Data perusahaan berhasil disimpan.");
      } catch (e) {
        console.error("[company] submit error", e);
        Ui.busy(submit, false);
        Ui.alert(msg, "error", (e && e.message) || "Gagal.");
      }
    });
  });
})();
