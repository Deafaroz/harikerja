/* Halaman masuk. */
(function () {
  var form = document.getElementById("form-login");
  var submit = document.getElementById("btn-submit");
  var msg = document.getElementById("msg");
  var boot = document.getElementById("boot");
  var params = new URLSearchParams(window.location.search);

  var REASON = {
    "no-profile": "Akun ini belum terhubung ke data karyawan. Minta kode aktivasi ke HR.",
    config: "Kunci Supabase belum diisi di assets/js/config.js.",
    forbidden: "Anda tidak berhak membuka halaman itu."
  };

  if (!window.sb) {
    boot.textContent = window.SB_ERROR || "Supabase belum siap.";
    boot.style.display = "block";
    submit.disabled = true;
    return;
  }

  if (params.get("err")) {
    Ui.alert(msg, "warn", REASON[params.get("err")] || "Sesi tidak valid. Silakan masuk lagi.");
  }

  /* Tombol tampilkan/sembunyikan password. */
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

  /* Simpan email terakhir jika "Tetap masuk" dicentang. */
  var emailInput = document.getElementById("email");
  var remember = document.getElementById("tetap-masuk");
  try {
    var saved = localStorage.getItem("absen.email-terakhir");
    if (saved) emailInput.value = saved;
  } catch (e) { /* abaikan */ }

  function saveRememberedEmail() {
    try {
      if (remember.checked) localStorage.setItem("absen.email-terakhir", emailInput.value.trim());
      else localStorage.removeItem("absen.email-terakhir");
    } catch (e) { /* abaikan */ }
  }

  function validate(email, password) {
    var ok = true;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) {
      Ui.fieldError("email", "Email belum benar.");
      ok = false;
    } else {
      Ui.fieldError("email", "");
    }
    if (password.length < 6) {
      Ui.fieldError("password", "Kata sandi minimal 6 huruf.");
      ok = false;
    } else {
      Ui.fieldError("password", "");
    }
    return ok;
  }

  /* Kalau sudah masuk, langsung ke halaman sesuai peran. */
  window.sb.auth.getSession().then(async function (res) {
    var session = res && res.data ? res.data.session : null;
    if (!session) return;
    var profile = await Profile.load();
    if (profile) {
      var home = await Guard.homeFor(profile);
      window.location.replace(home);
    }
  });

  form.addEventListener("submit", async function (event) {
    event.preventDefault();
    Ui.clear(msg);

    var email = emailInput.value.trim().toLowerCase();
    var password = document.getElementById("password").value;
    if (!validate(email, password)) return;

    Ui.busy(submit, true, "Masuk…");
    var res = await window.sb.auth.signInWithPassword({ email: email, password: password });

    if (res.error) {
      Ui.busy(submit, false);
      Ui.alert(msg, "error", Ui.authMessage(res.error));
      return;
    }

    var profile = await Profile.load();
    if (!profile) {
      await window.sb.auth.signOut();
      Ui.busy(submit, false);
      Ui.alert(msg, "error", REASON["no-profile"]);
      return;
    }

    saveRememberedEmail();

    var next = params.get("next");
    var home = await Guard.homeFor(profile);
    window.location.replace(next || home);
  });
})();