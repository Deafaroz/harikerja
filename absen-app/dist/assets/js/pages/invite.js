/* Aktivasi akun karyawan dengan kode 6 angka, desain baru.
 * Pembuatan akun login dan pengikatan ke data karyawan dilakukan Edge Function
 * "activate-account", karena rpc_activate_invite hanya boleh dipanggil server.
 */
(function () {
  var panels = [].slice.call(document.querySelectorAll("[data-panel]"));
  var stepMarks = [].slice.call(document.querySelectorAll(".steps__item"));
  var stepTitle = document.getElementById("step-title");
  var stepSub = document.getElementById("step-sub");
  var msg1 = document.getElementById("msg-1");
  var msg2 = document.getElementById("msg-2");
  var msg3 = document.getElementById("msg-3");
  var toastEl = document.getElementById("toast");
  var pwMeter = document.getElementById("pw-meter");

  var boxes = [].slice.call(document.querySelectorAll(".otp__box"));
  var otp = document.getElementById("otp");
  var btnStep1 = document.getElementById("btn-step-1");
  var btnStep2 = document.getElementById("btn-step-2");
  var btnBio = document.getElementById("btn-bio");
  var btnSkip = document.getElementById("btn-skip");
  var emailInput = document.getElementById("email");
  var passwordInput = document.getElementById("password");
  var password2Input = document.getElementById("password2");

  var TITLES = {
    1: ["Masukkan kode aktivasi", "6 angka yang dikirim admin lewat WhatsApp atau email."],
    2: ["Buat akunmu", "Email dan password ini yang nanti kamu pakai untuk masuk."],
    3: ["Daftarkan sidik jari", "Sekali saja, di HP yang kamu pakai untuk absen."]
  };

  var state = { step: 1, code: "", email: "", password: "", employeeId: null };

  function isConfigured() { return Boolean(window.APP_READY); }

  function clearMsg(el) { if (el) { el.hidden = true; el.textContent = ""; } }
  function showMsg(el, text, kind) {
    if (!el) return;
    el.textContent = text;
    el.hidden = false;
    el.style.color = kind === "error" ? "var(--c-danger)" : "var(--c-ok)";
  }

  function toast(message) {
    if (window.Ui && typeof window.Ui.toast === "function") {
      window.Ui.toast(message);
      return;
    }
    if (!toastEl) return;
    toastEl.textContent = message;
    toastEl.hidden = false;
    setTimeout(function () { toastEl.hidden = true; }, 2500);
  }

  function go(step) {
    state.step = step;
    panels.forEach(function (panel) {
      panel.hidden = Number(panel.getAttribute("data-panel")) !== step;
    });
    stepMarks.forEach(function (item) {
      var n = Number(item.getAttribute("data-step"));
      item.classList.toggle("is-active", n === step);
      item.classList.toggle("is-done", n < step);
    });
    if (TITLES[step]) {
      stepTitle.textContent = TITLES[step][0];
      stepSub.textContent = TITLES[step][1];
    }
    window.scrollTo({ top: 0, behavior: "smooth" });
    if (step === 2) setTimeout(function () { (emailInput && emailInput.readOnly ? passwordInput : emailInput).focus(); }, 120);
  }

  function finish() {
    var url = "/pages/employee/dashboard.html" + (isConfigured() ? "" : "?demo=1");
    window.location.replace(url);
  }

  function paintPasswordMeter(el, pwd) {
    if (!el) return;
    var bars = el.querySelectorAll(".pw__bar");
    var label = el.querySelector(".pw__label");
    var score = 0;
    if (pwd.length >= 6) score++;
    if (/[A-Z]/.test(pwd) && /[a-z]/.test(pwd)) score++;
    if (/[0-9]/.test(pwd) || /[^A-Za-z0-9]/.test(pwd)) score++;
    bars.forEach(function (bar, i) {
      bar.style.background = i < score ? "var(--c-primary)" : "#214B57";
    });
    if (label) {
      if (pwd.length === 0) label.textContent = "Minimal 6 karakter";
      else if (score <= 1) label.textContent = "Lemah";
      else if (score === 2) label.textContent = "Cukup";
      else label.textContent = "Kuat";
    }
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

  // OTP boxes
  boxes.forEach(function (box, index) {
    box.addEventListener("input", function () {
      box.value = box.value.replace(/\D/g, "").slice(0, 1);
      clearMsg(msg1);
      if (otp) otp.classList.remove("is-invalid");
      if (box.value && index < boxes.length - 1) boxes[index + 1].focus();
    });
    box.addEventListener("keydown", function (event) {
      if (event.key === "Backspace" && !box.value && index > 0) {
        event.preventDefault();
        boxes[index - 1].value = "";
        boxes[index - 1].focus();
      }
      if (event.key === "ArrowLeft" && index > 0) boxes[index - 1].focus();
      if (event.key === "ArrowRight" && index < boxes.length - 1) boxes[index + 1].focus();
    });
    box.addEventListener("paste", function (event) {
      var digits = (event.clipboardData && event.clipboardData.getData("text") || "").replace(/\D/g, "").slice(0, 6);
      if (!digits) return;
      event.preventDefault();
      digits.split("").forEach(function (digit, i) {
        if (boxes[i]) boxes[i].value = digit;
      });
      boxes[Math.min(digits.length, boxes.length - 1)].focus();
    });
  });

  function readCode() { return boxes.map(function (box) { return box.value; }).join(""); }

  function shakeOtp() {
    if (!otp) return;
    otp.classList.add("is-invalid", "shake");
    setTimeout(function () { otp.classList.remove("shake"); }, 500);
  }

  if (btnStep1) {
    btnStep1.addEventListener("click", async function () {
      var code = readCode();
      if (code.length !== 6) {
        shakeOtp();
        showMsg(msg1, "Kode terdiri dari 6 angka.", "error");
        return;
      }

      clearMsg(msg1);

      if (!isConfigured()) {
        state.code = code;
        go(2);
        return;
      }

      // Periksa kode dulu, lalu isi email dari data karyawan yang diisi HR.
      if (window.Ui) window.Ui.busy(btnStep1, true, "Memeriksa kode…");
      var result;
      try {
        result = await window.Rpc.edge("activate-account", { action: "lookup", code: code }, { auth: false });
      } finally {
        if (window.Ui) window.Ui.busy(btnStep1, false);
      }

      if (!result.ok) {
        shakeOtp();
        showMsg(msg1, result.message || "Kode aktivasi tidak cocok.", "error");
        return;
      }

      var data = result.data || {};
      var empEmail = String(data.email || "").trim();
      if (!empEmail) {
        shakeOtp();
        showMsg(msg1, "Kode benar, tetapi email kamu belum diisi HRD. Hubungi HRD untuk melengkapinya.", "error");
        return;
      }

      state.code = code;
      if (emailInput) emailInput.value = empEmail;
      go(2);
    });
  }

  if (passwordInput) {
    passwordInput.addEventListener("input", function (event) {
      paintPasswordMeter(pwMeter, event.target.value);
    });
  }

  if (btnStep2) {
    btnStep2.addEventListener("click", async function () {
      var email = emailInput.value.trim();
      var password = passwordInput.value;
      var password2 = password2Input.value;

      clearMsg(msg2);

      if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) {
        showMsg(msg2, "Email belum benar. Contoh: nama@perusahaan.com", "error");
        emailInput.focus();
        return;
      }
      if (password.length < 6) {
        showMsg(msg2, "Password minimal 6 karakter.", "error");
        passwordInput.focus();
        return;
      }
      if (password !== password2) {
        showMsg(msg2, "Kedua password belum sama.", "error");
        password2Input.focus();
        return;
      }

      state.email = email;
      state.password = password;

      if (!isConfigured()) {
        toast("Mode tampilan — akun belum dibuat.");
        go(3);
        return;
      }

      if (window.Ui) window.Ui.busy(btnStep2, true, "Membuat akun…");
      var result;
      try {
        result = await window.Rpc.edge("activate-account", {
          code: state.code,
          email: email,
          password: password
        }, { auth: false });
      } finally {
        if (window.Ui) window.Ui.busy(btnStep2, false);
      }

      if (!result.ok) {
        if (result.code === "45006") {
          showMsg(msg1, result.message, "error");
          if (otp) otp.classList.add("is-invalid");
          go(1);
          boxes.forEach(function (box) { box.value = ""; });
          if (boxes[0]) boxes[0].focus();
        } else {
          showMsg(msg2, result.message, "error");
        }
        return;
      }

      state.employeeId = (result.data && result.data.employeeId) ? result.data.employeeId : null;

      // sign in
      var signIn = await window.sb.auth.signInWithPassword({ email: email, password: password });
      if (signIn.error) {
        showMsg(msg2, "Akun aktif. Silakan masuk lewat halaman Masuk.", "ok");
        return;
      }
      try {
        var prof = await window.Profile.load();
        if (prof && prof.employeeId) state.employeeId = prof.employeeId;
      } catch (e) { /* abaikan */ }
      go(3);
    });
  }

  document.querySelectorAll("[data-back]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      clearMsg(msg2);
      go(Number(btn.getAttribute("data-back")));
    });
  });

  if (btnBio) {
    btnBio.addEventListener("click", async function () {
      if (!window.Biometrik) {
        toast("Modul sidik jari belum tersedia.");
        return;
      }
      if (window.Ui) window.Ui.busy(btnBio, true, "Menunggu sidik jari…");
      var result;
      try {
        result = await window.Biometrik.registerFingerprint(state.employeeId);
      } finally {
        if (window.Ui) window.Ui.busy(btnBio, false);
      }
      if (!result.ok) {
        showMsg(msg3, result.message, "error");
        return;
      }
      showMsg(msg3, "Sidik jari terdaftar. Mengarahkan ke beranda…", "ok");
      if (window.Ui && typeof window.Ui.toast === "function") window.Ui.toast("Sidik jari berhasil didaftarkan.", "ok");
      setTimeout(finish, 900);
    });
  }
  if (btnSkip) {
    btnSkip.addEventListener("click", function () {
      toast("Sidik jari bisa didaftarkan nanti dari Profil.");
      finish();
    });
  }

  // boot
  if (!window.sb) {
    var boot = document.getElementById("boot");
    if (boot) {
      boot.textContent = window.SB_ERROR || "Supabase belum siap.";
      boot.style.display = "block";
    }
    if (btnStep1) btnStep1.disabled = true;
    if (btnStep2) btnStep2.disabled = true;
    return;
  }

  if (!window.APP_READY) {
    var banner = document.querySelector(".demo-banner");
    if (banner) banner.hidden = false;
    // Mode tampilan: tidak ada data HR, jadi email boleh diketik sendiri.
    if (emailInput) { emailInput.readOnly = false; emailInput.removeAttribute("readonly"); }
  }

  go(1);
})();
