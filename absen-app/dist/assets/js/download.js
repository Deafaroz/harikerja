/* Unduh file dan cetak dokumen. Di APK memakai jembatan AndroidDownload; di web memakai unduhan biasa. */
(function () {
  function bridge() {
    if (window.AndroidDownload && typeof window.AndroidDownload.saveFile === "function") return window.AndroidDownload;
    return null;
  }

  function isNative() { return !!bridge(); }

  function toBase64(str) {
    var text = String(str == null ? "" : str);
    var bytes;
    if (window.TextEncoder) bytes = new TextEncoder().encode(text);
    else {
      var esc = unescape(encodeURIComponent(text));
      bytes = new Uint8Array(esc.length);
      for (var i = 0; i < esc.length; i++) bytes[i] = esc.charCodeAt(i);
    }
    var bin = "";
    var chunk = 0x8000;
    for (var j = 0; j < bytes.length; j += chunk) {
      bin += String.fromCharCode.apply(null, bytes.subarray(j, j + chunk));
    }
    return btoa(bin);
  }

  function saveBase64(filename, base64, mime) {
    var b = bridge();
    if (!b) return false;
    try { b.saveFile(filename, base64, mime || "application/octet-stream"); return true; }
    catch (e) { return false; }
  }

  /* Simpan teks (CSV) sebagai file. Di web memakai tautan unduhan biasa. */
  function saveText(filename, text, mime) {
    var type = mime || "text/csv;charset=utf-8";
    if (isNative()) return saveBase64(filename, toBase64(text), type);
    var blob = new Blob([text], { type: type });
    var url = URL.createObjectURL(blob);
    var a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
    return true;
  }

  /* Cetak dokumen HTML. Di web dipanggil dari iframe pratinjau; di APK lewat dialog cetak Android. */
  function printHtml(html, title) {
    var b = bridge();
    if (!b || typeof b.printHtml !== "function") return false;
    try { b.printHtml(html, title || "HariKerja"); return true; }
    catch (e) { return false; }
  }

  window.NativeIO = {
    isNative: isNative,
    saveBase64: saveBase64,
    saveText: saveText,
    printHtml: printHtml
  };
})();
