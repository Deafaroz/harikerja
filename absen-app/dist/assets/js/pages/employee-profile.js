/* Profil karyawan: data diri, perusahaan, status kehadiran, tombol keluar. */
(function () {
  function esc(value) {
    return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function row(key, value) {
    return '<div class="row"><div><b>' + esc(key) + "</b></div><span>" + esc(value) + "</span></div>";
  }

  Guard.requireAuth({ roles: ["employee", "supervisor"] }).then(async function (profile) {
    if (!profile) return;
    Nav.mount(profile, { active: "/pages/employee/profile.html" });

    var firstName = String(profile.fullName || "").trim().split(/\s+/)[0] || "Kamu";
    var greeting = document.getElementById("greeting");
    if (greeting) greeting.textContent = "Halo, " + firstName;

    var nameEl = document.getElementById("full-name");
    if (nameEl) nameEl.textContent = profile.fullName || "Tanpa nama";

    var roleEl = document.getElementById("role-line");
    if (roleEl) {
      var roleText = Profile.roleLabel(profile.role);
      var posText = (profile.position || "").trim();
      roleEl.textContent = posText && posText.toLowerCase() !== roleText.toLowerCase()
        ? roleText + " · " + posText
        : roleText;
    }

    var avatar = document.querySelector(".dash__avatar");
    if (avatar) {
      var parts = String(profile.fullName || "?").trim().split(/\s+/);
      avatar.textContent = ((parts[0] || "?")[0] + (parts.length > 1 ? parts[parts.length - 1][0] : "")).toUpperCase();
    }

    var companyLine = document.getElementById("company-line");
    if (companyLine) companyLine.textContent = profile.company ? profile.company.name : "Perusahaan";

    var year = new Date().getFullYear();
    var balRes = await Rpc.select("leave_balances", function (q) {
      return q.eq("employee_id", profile.employeeId).eq("balance_year", year).select("remaining_days");
    });
    var sisa = (balRes.data || []).reduce(function (sum, b) { return sum + Number(b.remaining_days || 0); }, 0);

    var companyName = profile.company ? profile.company.name : "-";
    document.getElementById("profile-rows").innerHTML =
      row("Nama", profile.fullName || "-") +
      row("Email", profile.authEmail || "-") +
      row("Peran", Profile.roleLabel(profile.role)) +
      row("Jabatan", profile.position || "-") +
      row("Perusahaan", companyName) +
      row("Peserta absen", (profile.isAttendee || profile.role === "supervisor") ? "Ya" : "Tidak") +
      row("Sisa cuti " + year, sisa + " hari") +
      row("Status karyawan", profile.isActive ? "Aktif" : "Tidak aktif");

    /* ---- Sidik jari / Face ID ---- */
    var bioStatus = document.getElementById("bio-status");
    var btnBio = document.getElementById("btn-bio");

    function showBioMessage(text, tone) {
      if (!bioStatus) return;
      bioStatus.textContent = text;
      bioStatus.className = tone === "error" ? "form-msg form-msg--error" : "hint";
    }

    async function loadBio() {
      if (!btnBio || !profile.employeeId) return;
      var res = await window.sb.from("webauthn_credentials")
        .select("id, device_label, created_at, last_used_at")
        .eq("employee_id", profile.employeeId)
        .is("revoked_at", null);
      var creds = res.error ? [] : (res.data || []);
      if (res.error) {
        showBioMessage("Status sidik jari tidak bisa dimuat.", "error");
        return;
      }
      if (creds.length) {
        showBioMessage("Terdaftar di perangkat ini. Absen bisa memakai sidik jari/Face ID.");
        btnBio.textContent = "Daftarkan perangkat lain";
      } else {
        showBioMessage("Belum terdaftar. Daftarkan sidik jari supaya bisa absen dari HP ini.");
        btnBio.textContent = "Daftarkan sidik jari";
      }
    }

    if (btnBio) {
      if (!window.PublicKeyCredential) {
        showBioMessage("Perangkat ini tidak mendukung sidik jari/Face ID.", "error");
        btnBio.hidden = true;
      } else {
        loadBio();
        btnBio.addEventListener("click", async function () {
          if (!window.Biometrik) { showBioMessage("Modul sidik jari belum tersedia.", "error"); return; }
          btnBio.disabled = true;
          btnBio.textContent = "Menunggu sidik jari…";
          var out = await window.Biometrik.registerFingerprint(profile.employeeId);
          btnBio.disabled = false;
          if (out.ok) {
            showBioMessage("Sidik jari terdaftar di perangkat ini.");
            if (window.Ui && typeof window.Ui.toast === "function") window.Ui.toast("Sidik jari berhasil didaftarkan.", "ok");
            loadBio();
          } else {
            btnBio.textContent = "Daftarkan sidik jari";
            showBioMessage(out.message || "Gagal mendaftarkan sidik jari.", "error");
          }
        });
      }
    }

    /* ---- Palet warna ---- */
    var paletteList = document.getElementById("palette-list");
    function renderPalettes() {
      if (!paletteList || !window.HkTheme) return;
      var current = window.HkTheme.get();
      paletteList.innerHTML = window.HkTheme.palettes.map(function (p) {
        var active = p.id === current;
        return '<button type="button" class="palette-card' + (active ? ' is-active' : '') + '" data-palette="' + esc(p.id) + '">' +
          '<span class="palette-card__swatches">' + p.swatches.map(function (c) { return '<span style="background:' + esc(c) + '"></span>'; }).join("") + '</span>' +
          '<span class="palette-card__name">' + esc(p.name) + '</span>' +
          (active ? '<span class="palette-card__check">Aktif</span>' : '') +
          '</button>';
      }).join("");
      paletteList.querySelectorAll(".palette-card").forEach(function (card) {
        card.addEventListener("click", function () {
          var id = card.getAttribute("data-palette");
          window.HkTheme.apply(id);
          renderPalettes();
          if (window.Ui && typeof window.Ui.toast === "function") window.Ui.toast("Palet warna diperbarui.", "ok");
        });
      });
    }
    renderPalettes();

    var btn = document.getElementById("btn-logout");
    if (btn) {
      btn.addEventListener("click", async function () {
        btn.disabled = true;
        await window.sb.auth.signOut();
        window.location.replace("/index.html");
      });
    }
  });
})();
