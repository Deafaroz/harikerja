/* Palet warna: diterapkan lewat atribut data-palette pada <html>. */
(function () {
  var STORAGE_KEY = "hk-palette";
  var DEFAULT_PALETTE = "smoofy";

  var PALETTES = [
    { id: "smoofy", name: "Smoofy (Hijau)", swatches: ["#E8FAF4", "#53A687", "#C1D96C", "#F2B885"] },
    { id: "biru", name: "Biru Klasik", swatches: ["#E3E9F1", "#2F7D74", "#F2C94C", "#A8453A"] },
    { id: "sunset", name: "Sunset (Jingga)", swatches: ["#FBF3E8", "#C87941", "#E8B84A", "#B94A3F"] },
    { id: "lavender", name: "Lavender (Ungu)", swatches: ["#F4E8FA", "#7B5EA7", "#C9B8E8", "#C47A8B"] },
    { id: "monokrom", name: "Monokrom (Abu)", swatches: ["#F2F2F2", "#5A5A5A", "#BFBFBF", "#8A6A6A"] }
  ];

  function valid(id) {
    for (var i = 0; i < PALETTES.length; i++) {
      if (PALETTES[i].id === id) return true;
    }
    return false;
  }

  function get() {
    try {
      var v = localStorage.getItem(STORAGE_KEY);
      if (v && valid(v)) return v;
    } catch (e) {}
    return DEFAULT_PALETTE;
  }

  function apply(id) {
    if (!valid(id)) id = DEFAULT_PALETTE;
    var root = document.documentElement;
    root.setAttribute("data-palette", id);
    try { localStorage.setItem(STORAGE_KEY, id); } catch (e) {}
    return id;
  }

  // Terapkan sebelum render.
  apply(get());

  window.HkTheme = {
    palettes: PALETTES,
    get: get,
    apply: apply,
    set: apply
  };
})();