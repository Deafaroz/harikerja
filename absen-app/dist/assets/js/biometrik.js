/* Pendaftaran sidik jari / Face ID (WebAuthn) di sisi browser. */
(function () {
  function bufferToBase64Url(buffer) {
    var bytes = new Uint8Array(buffer);
    var str = "";
    for (var i = 0; i < bytes.byteLength; i++) str += String.fromCharCode(bytes[i]);
    return btoa(str).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function base64UrlToBuffer(str) {
    var base64 = str.replace(/-/g, "+").replace(/_/g, "/");
    while (base64.length % 4) base64 += "=";
    var binary = atob(base64);
    var bytes = new Uint8Array(binary.length);
    for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes.buffer;
  }

  async function registerFingerprint(employeeId) {
    if (!window.Rpc) return { ok: false, message: "Supabase belum siap." };
    if (!window.PublicKeyCredential || !navigator.credentials || !navigator.credentials.create) {
      return { ok: false, message: "Perangkat ini tidak mendukung sidik jari/Face ID." };
    }

    var optRes = await window.Rpc.edge("webauthn-register-options", {}, { auth: true });
    if (!optRes.ok) return { ok: false, message: optRes.message };

    var options = optRes.data && optRes.data.options;
    if (!options || !options.challenge) return { ok: false, message: "Opsi pendaftaran tidak valid." };

    var pk = options;
    try {
      pk.challenge = base64UrlToBuffer(pk.challenge);
      if (pk.user && pk.user.id) pk.user.id = base64UrlToBuffer(pk.user.id);
      if (Array.isArray(pk.excludeCredentials)) {
        pk.excludeCredentials = pk.excludeCredentials.map(function (c) {
          return { type: c.type, id: base64UrlToBuffer(c.id), transports: c.transports };
        });
      }
    } catch (e) {
      return { ok: false, message: "Opsi pendaftaran tidak valid." };
    }

    var credential;
    try {
      credential = await navigator.credentials.create({ publicKey: pk });
    } catch (e) {
      if (e && e.name === "NotAllowedError") return { ok: false, message: "Pendaftaran dibatalkan atau waktu habis." };
      if (e && e.name === "InvalidStateError") return { ok: false, message: "Sidik jari ini sudah terdaftar di perangkat." };
      return { ok: false, message: (e && e.message) || "Gagal mendaftarkan sidik jari." };
    }
    if (!credential) return { ok: false, message: "Sidik jari tidak terdaftar." };

    var transports = [];
    try {
      if (typeof credential.response.getTransports === "function") transports = credential.response.getTransports();
    } catch (e) { /* abaikan */ }

    var serialized = {
      id: credential.id,
      rawId: bufferToBase64Url(credential.rawId),
      type: credential.type,
      response: {
        attestationObject: bufferToBase64Url(credential.response.attestationObject),
        clientDataJSON: bufferToBase64Url(credential.response.clientDataJSON),
        transports: transports,
      },
      authenticatorAttachment: credential.authenticatorAttachment,
      clientExtensionResults: (typeof credential.getClientExtensionResults === "function") ? credential.getClientExtensionResults() : {},
    };

    var verRes = await window.Rpc.edge("webauthn-register-verify", { response: serialized }, { auth: true });
    if (!verRes.ok) return { ok: false, message: verRes.message };
    return { ok: true };
  }

  /* Minta sidik jari / Face ID sebelum absen. Server memverifikasi tanda tangan. */
  async function assertFingerprint() {
    if (!window.Rpc) return { ok: false, message: "Supabase belum siap." };
    if (!window.PublicKeyCredential || !navigator.credentials || !navigator.credentials.get) {
      return { ok: false, message: "Perangkat ini tidak mendukung sidik jari/Face ID." };
    }

    var optRes = await window.Rpc.edge("webauthn-assert-options", {}, { auth: true });
    if (!optRes.ok) return { ok: false, message: optRes.message || "Gagal menyiapkan verifikasi sidik jari." };

    var options = optRes.data && optRes.data.options;
    if (!options || !options.challenge) return { ok: false, message: "Opsi verifikasi tidak valid." };

    var pk = options;
    try {
      pk.challenge = base64UrlToBuffer(pk.challenge);
      if (Array.isArray(pk.allowCredentials)) {
        pk.allowCredentials = pk.allowCredentials.map(function (c) {
          return { type: c.type, id: base64UrlToBuffer(c.id), transports: c.transports };
        });
      }
    } catch (e) {
      return { ok: false, message: "Opsi verifikasi tidak valid." };
    }

    var credential;
    try {
      credential = await navigator.credentials.get({ publicKey: pk });
    } catch (e) {
      if (e && e.name === "NotAllowedError") return { ok: false, message: "Verifikasi sidik jari dibatalkan atau waktu habis." };
      return { ok: false, message: (e && e.message) || "Gagal memverifikasi sidik jari." };
    }
    if (!credential) return { ok: false, message: "Sidik jari tidak dikenali." };

    var serialized = {
      id: credential.id,
      rawId: bufferToBase64Url(credential.rawId),
      type: credential.type,
      response: {
        clientDataJSON: bufferToBase64Url(credential.response.clientDataJSON),
        authenticatorData: bufferToBase64Url(credential.response.authenticatorData),
        signature: bufferToBase64Url(credential.response.signature),
        userHandle: credential.response.userHandle ? bufferToBase64Url(credential.response.userHandle) : undefined
      },
      authenticatorAttachment: credential.authenticatorAttachment,
      clientExtensionResults: (typeof credential.getClientExtensionResults === "function") ? credential.getClientExtensionResults() : {}
    };

    var verRes = await window.Rpc.edge("webauthn-assert-verify", { response: serialized }, { auth: true });
    if (!verRes.ok) return { ok: false, message: verRes.message || "Sidik jari tidak terverifikasi." };

    var credentialRowId = verRes.data && verRes.data.credential_id;
    if (!credentialRowId) return { ok: false, message: "Sidik jari tidak terverifikasi." };
    return { ok: true, credentialId: credentialRowId };
  }

  window.Biometrik = { registerFingerprint: registerFingerprint, assertFingerprint: assertFingerprint };
})();
