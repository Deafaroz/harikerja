/* Pendaftaran perusahaan (tenant baru) + akun admin pertama, desain baru. */
(function () {
  var stepTitle = document.getElementById("step-title");
  var stepSub = document.getElementById("step-sub");
  var panels = [].slice.call(document.querySelectorAll("[data-panel]"));
  var stepMarks = [].slice.call(document.querySelectorAll(".steps__item"));
  var msg1 = document.getElementById("msg-1");
  var msg2 = document.getElementById("msg-2");
  var msg3 = document.getElementById("msg-3");
  var toastEl = document.getElementById("toast");

  var companyInput = document.getElementById("company-name");
  var industryInput = document.getElementById("industry");
  var headcountInput = document.getElementById("headcount");
  var headcountMinus = document.getElementById("headcount-minus");
  var headcountPlus = document.getElementById("headcount-plus");
  var seatHint = document.getElementById("seat-hint");
  var plansBox = document.getElementById("plans");
  var chips = [].slice.call(document.querySelectorAll("#chips-cycle .chip"));
  var pricePreview = document.getElementById("price-preview");
  var cityInput = document.getElementById("city");

  var adminName = document.getElementById("admin-name");
  var adminEmail = document.getElementById("admin-email");
  var adminPhone = document.getElementById("admin-phone");
  var passwordInput = document.getElementById("password");
  var password2Input = document.getElementById("password2");
  var pwMeter = document.getElementById("pw-meter");

  var agree = document.getElementById("agree");
  var btnStep1 = document.getElementById("btn-step-1");
  var btnStep2 = document.getElementById("btn-step-2");
  var submit = document.getElementById("btn-submit");
  var doneText = document.getElementById("done-text");
  var doneLink = document.getElementById("done-link");

  var TITLES = {
    1: ["Tentang perusahaanmu", "Data ini dipakai untuk menyiapkan aplikasi dan tagihan."],
    2: ["Akun admin perusahaan", "Kamu yang akan mengatur karyawan, cabang, dan jadwal."],
    3: ["Periksa sekali lagi", "Kalau sudah benar, kirim pendaftaran."]
  };

  var INDUSTRY_LABEL = {
    jasa: "Jasa / konsultan",
    perdagangan: "Perdagangan / retail",
    manufaktur: "Manufaktur / pabrik",
    konstruksi: "Konstruksi / properti",
    logistik: "Logistik / transportasi",
    kesehatan: "Kesehatan",
    pendidikan: "Pendidikan",
    lainnya: "Lainnya"
  };

  var PLAN_DESC = {
    standard: "Absensi GPS, shift, cuti & rekap harian",
    pro: "Tambah kunjungan lapangan, lembur & payroll",
    enterprise: "Multi-cabang besar, kebijakan khusus & SLA"
  };
  var PLANS = {};
  var state = { step: 1, maxStep: 1, planCode: "", cycle: "monthly" };
  var TAX_RATE = 0.11;

  function value(el) { return el ? el.value.trim() : ""; }
  function intValue(text) { var n = parseInt(text, 10); return isNaN(n) ? 0 : n; }

  function fieldError(id, message) {
    var hint = document.getElementById(id + "-error");
    if (hint) { hint.textContent = message || ""; hint.hidden = !message; }
    var input = document.getElementById(id);
    if (input) input.classList.toggle("is-invalid", Boolean(message));
    return !message;
  }

  function clearMsg(el) { if (el) { el.hidden = true; el.textContent = ""; } }
  function showMsg(el, text, kind) {
    if (!el) return;
    el.className = "form-msg";
    if (kind === "error") el.style.color = "var(--c-danger)";
    else el.style.color = "var(--c-ok)";
    el.textContent = text;
    el.hidden = false;
  }

  function go(step) {
    state.step = Math.min(4, Math.max(1, step));
    panels.forEach(function (panel) {
      panel.hidden = Number(panel.getAttribute("data-panel")) !== state.step;
    });
    stepMarks.forEach(function (item) {
      var n = Number(item.getAttribute("data-step"));
      item.classList.toggle("is-active", n === state.step);
      item.classList.toggle("is-done", n < state.step);
    });
    if (TITLES[state.step]) {
      stepTitle.textContent = TITLES[state.step][0];
      stepSub.textContent = TITLES[state.step][1];
    } else {
      stepTitle.textContent = "Pendaftaran berhasil";
      stepSub.textContent = "Akun perusahaan sudah aktif. Lanjut atur perusahaanmu.";
    }
    window.scrollTo({ top: 0, behavior: "smooth" });
    if (state.step === 2) setTimeout(function () { adminName.focus(); }, 120);
    state.maxStep = Math.max(state.maxStep, state.step);
  }

  function selectedPlan() {
    return PLANS[state.planCode] || null;
  }
  function selectedCycle() {
    var code = state.cycle;
    var discount = code === "annual" ? 5 : (code === "semiannual" ? 3 : 0);
    var label = code === "annual" ? "Tahunan" : (code === "semiannual" ? "6 bulan" : "Bulanan");
    return { code: code, label: label, discount: discount };
  }

  function chargedSeats(plan) {
    var staff = intValue(headcountInput.value);
    var paid = staff - (plan.free_seats || 0);
    return Math.max(paid, plan.min_seats || 1);
  }

  function renderPlans() {
    var codes = Object.keys(PLANS);
    if (!codes.length) {
      plansBox.innerHTML = '<p class="muted small">Paket tidak tersedia.</p>';
      return;
    }
    plansBox.innerHTML = codes.map(function (code) {
      var p = PLANS[code];
      var popular = code === "pro" ? ' <span class="plan__badge">Populer</span>' : "";
      return (
        '<label class="plan">' +
          '<input class="plan__radio" type="radio" name="plan" value="' + code + '"' + (code === state.planCode ? " checked" : "") + '>' +
          '<span class="plan__body">' +
            '<span class="plan__top">' +
              '<span class="plan__name">' + p.name + popular + '</span>' +
              '<span class="plan__price">' + Ui.rupiah(p.price_per_employee) + ' <small>/staf/bln</small></span>' +
            '</span>' +
            '<span class="plan__desc">' + (PLAN_DESC[p.code] || ("Paket " + p.name)) + '</span>' +
          '</span>' +
        '</label>'
      );
    }).join("");

    plansBox.querySelectorAll(".plan__radio").forEach(function (radio) {
      radio.addEventListener("change", function () {
        state.planCode = radio.value;
        renderPrice();
        clearMsg(msg1);
      });
    });
  }

  function renderPrice() {
    var plan = selectedPlan();
    if (!plan) {
      document.getElementById("price-rate").textContent = "—";
      document.getElementById("price-seats").textContent = "—";
      document.getElementById("price-subtotal").textContent = "—";
      document.getElementById("price-tax").textContent = "—";
      document.getElementById("price-total").textContent = "—";
      pricePreview.hidden = false;
      return;
    }

    var cycle = selectedCycle();
    var headcount = intValue(headcountInput.value);
    var valid = Number.isInteger(headcount) && headcount >= 1 && headcount <= 5000;
    pricePreview.hidden = !valid;
    if (!valid) return;

    var seats = chargedSeats(plan);
    var subtotal = seats * Number(plan.price_per_employee);
    var discount = Math.round((subtotal * cycle.discount) / 100);
    var tax = Math.round(((subtotal - discount) * 11) / 100);
    var total = subtotal - discount + tax;

    seatHint.textContent = (plan.free_seats || 0) > 0 ? ((plan.free_seats || 0) + " seat pertama gratis") : "Tanpa seat gratis";
    document.getElementById("price-rate").textContent = Ui.rupiah(plan.price_per_employee) + " /staf/bln";
    document.getElementById("price-seats-label").textContent = (plan.free_seats || 0) > 0
      ? ("Seat ditagihkan (min. " + plan.min_seats + ", gratis " + plan.free_seats + ")")
      : ("Seat ditagihkan (min. " + plan.min_seats + ", tanpa seat gratis)");
    document.getElementById("price-seats").textContent = seats + " seat";
    document.getElementById("price-subtotal").textContent = Ui.rupiah(subtotal);
    document.getElementById("price-tax").textContent = Ui.rupiah(tax);
    document.getElementById("price-total").textContent = Ui.rupiah(total);

    var discountRow = document.getElementById("price-discount-row");
    discountRow.hidden = discount <= 0;
    if (discount > 0) {
      document.getElementById("price-discount-label").textContent = "Diskon " + cycle.label.toLowerCase() + " " + cycle.discount + "%";
      document.getElementById("price-discount").textContent = "-" + Ui.rupiah(discount);
    }
  }

  function paintPasswordMeter(el, pwd) {
    if (!el) return;
    var bars = el.querySelectorAll(".pw__bar");
    var label = el.querySelector(".pw__label");
    var score = 0;
    if (pwd.length >= 10) score++;
    if (/[A-Z]/.test(pwd) && /[a-z]/.test(pwd)) score++;
    if (/[0-9]/.test(pwd) || /[^A-Za-z0-9]/.test(pwd)) score++;
    bars.forEach(function (bar, i) {
      bar.style.background = i < score ? "var(--c-primary)" : "#214B57";
    });
    if (label) {
      if (pwd.length === 0) label.textContent = "Minimal 10 karakter";
      else if (score <= 1) label.textContent = "Lemah";
      else if (score === 2) label.textContent = "Cukup";
      else label.textContent = "Kuat";
    }
  }

  function fillSummary() {
    var plan = selectedPlan();
    var cycle = selectedCycle();
    var headcount = intValue(headcountInput.value);
    var seats = plan ? chargedSeats(plan) : 0;
    var subtotal = plan ? seats * Number(plan.price_per_employee) : 0;
    var discount = Math.round((subtotal * cycle.discount) / 100);
    var tax = Math.round(((subtotal - discount) * 11) / 100);
    var total = subtotal - discount + tax;

    document.getElementById("sum-company").textContent = value(companyInput) || "—";
    document.getElementById("sum-industry").textContent = INDUSTRY_LABEL[value(industryInput)] || value(industryInput) || "—";
    document.getElementById("sum-headcount").textContent = headcount + " orang";
    document.getElementById("sum-plan").textContent = plan ? (plan.name + " · " + Ui.rupiah(plan.price_per_employee) + "/staf/bln") : "—";
    document.getElementById("sum-cycle").textContent = cycle.discount > 0 ? (cycle.label + " (diskon " + cycle.discount + "%)") : "Bulanan";
    document.getElementById("sum-city").textContent = value(cityInput) || "—";
    document.getElementById("sum-admin").textContent = value(adminName) || "—";
    document.getElementById("sum-contact").textContent = (value(adminEmail) || "—") + " · " + (value(adminPhone) || "—");
    document.getElementById("sum-total").textContent = Ui.rupiah(total);

    var discountRow = document.getElementById("sum-discount-row");
    discountRow.hidden = discount <= 0;
    if (discount > 0) document.getElementById("sum-discount").textContent = "-" + Ui.rupiah(discount);

    document.getElementById("sum-note").textContent = plan
      ? ("Paket " + plan.name + ", " + Math.max(seats - (plan.free_seats || 0), 0) + " karyawan berbayar. " +
        ((plan.free_seats || 0) > 0 ? ((plan.free_seats || 0) + " karyawan pertama gratis. ") : "") +
        "Sudah termasuk PPN. Masa percobaan 14 hari gratis.")
      : "";
  }

  function validateStep(step) {
    var ok = true;
    if (step === 1) {
      var name = value(companyInput);
      ok = fieldError("company-name", name.replace(/\s/g, "").length >= 2 ? "" : "Nama perusahaan minimal 2 huruf.") && ok;
      var industry = value(industryInput);
      ok = fieldError("industry", industry ? "" : "Pilih bidang usaha dulu.") && ok;
      var headcount = intValue(headcountInput.value);
      ok = fieldError("headcount", headcount >= 1 && headcount <= 5000 ? "" : "Jumlah staf antara 1 dan 5000.") && ok;
      var city = value(cityInput);
      ok = fieldError("city", city ? "" : "Isi kota kantor pusat.") && ok;
      ok = fieldError("plan", state.planCode ? "" : "Pilih paket dulu.") && ok;
    }
    return ok;
  }

  function validateAdmin() {
    var ok = true;
    var name = value(adminName);
    var email = value(adminEmail).toLowerCase();
    var phone = value(adminPhone);
    var password = passwordInput.value;
    var password2 = password2Input.value;

    ok = fieldError("admin-name", name.length >= 2 ? "" : "Nama admin minimal 2 huruf.") && ok;
    ok = fieldError("admin-email", /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) ? "" : "Email belum benar.") && ok;
    ok = fieldError("admin-phone", phone === "" || /^(\+?62|0)8[0-9]{7,13}$/.test(phone) ? "" : "Nomor WhatsApp belum benar. Contoh: 081234567890.") && ok;
    ok = fieldError("password", password.length >= 6 ? "" : "Kata sandi minimal 6 huruf.") && ok;
    ok = fieldError("password2", password2 === password ? "" : "Kata sandi belum sama.") && ok;
    return ok;
  }

  /* Pendaftar perusahaan otomatis berjabatan Supervisor di divisi Human
   * Resource. RPC pendaftaran belum mengisi dua kolom ini, jadi dirapikan
   * sesudah pendaftar berhasil masuk. */
  var HR_POSITION = "Supervisor";
  var HR_DEPARTMENT = "Human Resource";

  function sameName(a, b) {
    return String(a == null ? "" : a).trim().toLowerCase() === String(b == null ? "" : b).trim().toLowerCase();
  }

  async function findDepartment(companyId, name) {
    var res = await window.sb.from("departments").select("id, name").eq("company_id", companyId);
    if (res.error) { console.error("[hr-identity] departments", res.error); return null; }
    var hit = (res.data || []).filter(function (d) { return sameName(d.name, name); })[0];
    return hit ? hit.id : null;
  }

  async function ensureDepartment(companyId, name) {
    var id = await findDepartment(companyId, name);
    if (id) return id;

    var ins = await window.sb.from("departments").insert({ company_id: companyId, name: name });
    if (ins.error) console.error("[hr-identity] insert department", ins.error);

    // INSERT kadang balik tanpa isi, jadi baca ulang.
    return findDepartment(companyId, name);
  }

  async function applyHrIdentity() {
    try {
      var userRes = await window.sb.auth.getUser();
      var user = userRes && userRes.data ? userRes.data.user : null;
      if (!user) return;

      var empRes = await window.sb.from("employees")
        .select("id, company_id")
        .eq("user_id", user.id)
        .limit(1);
      if (empRes.error || !empRes.data || !empRes.data.length) {
        console.error("[hr-identity] employee", empRes.error);
        return;
      }

      var emp = empRes.data[0];
      var deptId = await ensureDepartment(emp.company_id, HR_DEPARTMENT);

      var patch = { position: HR_POSITION };
      if (deptId) patch.department_id = deptId;

      var upd = await window.sb.from("employees").update(patch).eq("id", emp.id);
      if (upd.error) console.error("[hr-identity] update employee", upd.error);
    } catch (e) {
      console.error("[hr-identity]", e);
    }
  }

  async function loadPlans() {
    var res = await window.sb.from("plans")
      .select("code, name, price_per_employee, min_seats, free_seats")
      .eq("is_active", true)
      .order("sort_order", { ascending: true });

    if (res.error || !res.data || !res.data.length) {
      console.error("[plans]", res.error);
      plansBox.innerHTML = '<p class="muted small">Daftar paket tidak bisa dimuat. Coba muat ulang halaman.</p>';
      return;
    }

    res.data.forEach(function (p) {
      PLANS[p.code] = p;
      if (!state.planCode) state.planCode = p.code;
    });

    // set first if not set
    if (!state.planCode && res.data.length) state.planCode = res.data[0].code;

    renderPlans();
    renderPrice();
  }

  // password toggle
  document.querySelectorAll("[data-toggle-password]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var id = btn.getAttribute("data-toggle-password");
      var input = document.getElementById(id);
      if (!input) return;
      var show = input.type === "password";
      input.type = show ? "text" : "password";
      btn.setAttribute("aria-pressed", show ? "true" : "false");
      btn.setAttribute("aria-label", show ? "Sembunyikan password" : "Tampilkan password");
    });
  });

  // stepper
  headcountMinus.addEventListener("click", function () {
    var n = intValue(headcountInput.value) - 1;
    headcountInput.value = Math.min(5000, Math.max(1, n));
    renderPrice();
    clearMsg(msg1);
    fieldError("headcount", "");
  });
  headcountPlus.addEventListener("click", function () {
    var n = intValue(headcountInput.value) + 1;
    headcountInput.value = Math.min(5000, Math.max(1, n));
    renderPrice();
    clearMsg(msg1);
    fieldError("headcount", "");
  });
  headcountInput.addEventListener("input", function () {
    renderPrice();
    clearMsg(msg1);
  });

  // chips
  chips.forEach(function (chip) {
    chip.addEventListener("click", function () {
      chips.forEach(function (other) { other.classList.toggle("is-on", other === chip); });
      state.cycle = chip.getAttribute("data-cycle");
      renderPrice();
      clearMsg(msg1);
    });
  });

  passwordInput.addEventListener("input", function () {
    paintPasswordMeter(pwMeter, passwordInput.value);
  });

  btnStep1.addEventListener("click", function () {
    if (!validateStep(1)) return;
    Ui.clear(msg1);
    go(2);
  });

  btnStep2.addEventListener("click", function () {
    if (!validateAdmin()) return;
    // validate step2 fields (headcount, plan already)
    Ui.clear(msg2);
    fillSummary();
    go(3);
  });

  document.querySelectorAll("[data-back]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var back = btn.getAttribute("data-back");
      go(back ? Number(back) : state.step - 1);
    });
  });

  submit.addEventListener("click", async function () {
    clearMsg(msg3);
    if (!agree.checked) {
      showMsg(msg3, "Centang persetujuan dulu sebelum mengirim.", "error");
      return;
    }
    if (!validateStep(1)) { go(1); return; }
    if (!validateAdmin()) { go(2); return; }

    Ui.busy(submit, true, "Mengirim…");
    var res = await Rpc.edge("register-company", {
      company: { name: value(companyInput), industry: value(industryInput), city: value(cityInput), headcount: intValue(headcountInput.value) },
      admin: { name: value(adminName), email: value(adminEmail).toLowerCase(), phone: value(adminPhone) },
      password: passwordInput.value,
      plan_code: state.planCode,
      billing_cycle: state.cycle
    }, { auth: false });

    if (!res.ok) {
      Ui.busy(submit, false);
      showMsg(msg3, res.message, "error");
      return;
    }

    if (res.message) doneText.textContent = res.message;

    if (res.home) {
      doneLink.href = res.home;
      doneLink.textContent = "Mulai atur perusahaan";
    }
    doneText.textContent = "Perusahaan " + (res.companyName || value(companyInput)) + " sudah aktif dengan masa coba 14 hari, mulai hari ini. Kamu bisa langsung masuk dan menyiapkan cabang, karyawan, dan jadwal. Staff Absen akan menghubungi lewat WhatsApp untuk membantu penyiapan awal.";

    // auto sign-in
    var signIn = await window.sb.auth.signInWithPassword({ email: value(adminEmail).toLowerCase(), password: passwordInput.value });
    if (signIn.error) {
      Ui.busy(submit, false);
      doneLink.href = "/index.html";
      doneLink.textContent = "Masuk untuk melanjutkan";
      doneText.textContent = "Perusahaan " + (res.companyName || value(companyInput)) + " sudah aktif dengan masa coba 14 hari. Masuk dengan email dan kata sandi yang tadi kamu isi untuk mulai menyiapkan cabang, karyawan, dan jadwal.";
      go(4);
      return;
    }
    await applyHrIdentity();
    Ui.busy(submit, false);
    go(4);

    // if home provided, redirect after short delay? keep on done screen with link
  });

  // boot
  if (!window.sb) {
    var boot = document.getElementById("boot");
    if (boot) {
      boot.textContent = window.SB_ERROR || "Supabase belum siap.";
      boot.style.display = "block";
    }
    submit.disabled = true;
    return;
  }

  if (!window.APP_READY) {
    var banner = document.querySelector(".demo-banner");
    if (banner) banner.hidden = false;
  }

  loadPlans();
  go(1);
})();