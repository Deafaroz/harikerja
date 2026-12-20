/* Kolom isi-dengan-saran (listview yang bisa diketik).
 * Isi bebas tetap boleh; daftar hanya membantu.
 * Pakai: Picker.attach(input, ["Retail", "Kafe", ...])
 */
(function () {
  var MAX_ROWS = 8;

  var INDUSTRIES = [
    "Retail / Toko",
    "F&B / Restoran & Kafe",
    "Fashion & Tekstil",
    "Minimarket & Grosir",
    "Logistik & Pengiriman",
    "Manufaktur / Pabrik",
    "Konstruksi & Properti",
    "Pertanian & Perkebunan",
    "Klinik & Layanan Kesehatan",
    "Apotek",
    "Pendidikan & Kursus",
    "Salon & Kecantikan",
    "Bengkel & Otomotif",
    "Hotel & Penginapan",
    "Teknologi & Software",
    "Keuangan & Asuransi",
    "Jasa Profesional / Konsultan",
    "Event & Hiburan",
    "Media & Kreatif",
    "Kebersihan & Fasilitas"
  ];

  var CITIES = [
    "Jakarta", "Jakarta Selatan", "Jakarta Pusat", "Jakarta Barat", "Jakarta Timur", "Jakarta Utara",
    "Bogor", "Depok", "Tangerang", "Tangerang Selatan", "Bekasi", "Bandung", "Cimahi",
    "Semarang", "Solo", "Yogyakarta", "Surabaya", "Malang", "Sidoarjo", "Gresik",
    "Medan", "Palembang", "Padang", "Pekanbaru", "Banda Aceh", "Batam",
    "Bandar Lampung", "Pontianak", "Banjarmasin", "Balikpapan", "Samarinda", "Makassar", "Manado",
    "Denpasar", "Mataram", "Kupang", "Jayapura", "Ambon"
  ];

  function normalize(text) {
    return String(text || "").toLowerCase().replace(/\s+/g, " ").trim();
  }

  /* Cocok di awal kata lebih dulu, lalu cocok di tengah kata. */
  function filter(items, query) {
    var q = normalize(query);
    if (!q) return items.slice();

    var starts = [];
    var contains = [];
    items.forEach(function (item) {
      var text = normalize(item);
      var at = text.indexOf(q);
      if (at === 0) starts.push(item);
      else if (at > 0) contains.push(item);
    });
    return starts.concat(contains);
  }

  function attach(input, items) {
    if (!input || input.dataset.pickerReady === "1") return;

    var wrapper = document.createElement("div");
    wrapper.className = "picker";
    input.parentNode.insertBefore(wrapper, input);
    wrapper.appendChild(input);

    var list = document.createElement("div");
    list.className = "picker-list";
    list.hidden = true;
    list.id = (input.id || "picker") + "-list";
    list.setAttribute("role", "listbox");
    wrapper.appendChild(list);

    input.setAttribute("role", "combobox");
    input.setAttribute("aria-autocomplete", "list");
    input.setAttribute("aria-controls", list.id);
    input.setAttribute("aria-expanded", "false");
    input.setAttribute("autocomplete", "off");
    input.dataset.pickerReady = "1";

    var shown = [];
    var active = -1;

    function close() {
      list.hidden = true;
      list.innerHTML = "";
      input.setAttribute("aria-expanded", "false");
      shown = [];
      active = -1;
    }

    function paint() {
      var rows = list.querySelectorAll(".picker-item");
      [].forEach.call(rows, function (row, i) {
        row.classList.toggle("is-active", i === active);
        row.setAttribute("aria-selected", i === active ? "true" : "false");
      });
      if (active >= 0 && rows[active]) {
        input.setAttribute("aria-activedescendant", rows[active].id);
      } else {
        input.removeAttribute("aria-activedescendant");
      }
    }

    function pick(index) {
      if (index < 0 || index >= shown.length) return;
      input.value = shown[index];
      close();
      input.dispatchEvent(new Event("change", { bubbles: true }));
    }

    function open(force) {
      var query = input.value;
      if (!force && !query.trim()) { close(); return; }

      shown = filter(items, query).slice(0, MAX_ROWS);

      if (!shown.length) {
        if (!query.trim()) { close(); return; }
        list.innerHTML = '<p class="picker-empty">Tidak ada saran. Isian bebas tetap bisa dipakai.</p>';
        list.hidden = false;
        input.setAttribute("aria-expanded", "true");
        active = -1;
        return;
      }

      list.innerHTML = shown.map(function (item, i) {
        return (
          '<button type="button" class="picker-item" id="' + list.id + "-" + i + '"' +
          ' role="option" aria-selected="false" data-index="' + i + '">' +
          item.replace(/&/g, "&amp;").replace(/</g, "&lt;") +
          "</button>"
        );
      }).join("");
      list.hidden = false;
      input.setAttribute("aria-expanded", "true");
      active = -1;
      paint();
    }

    input.addEventListener("input", function () { open(false); });
    input.addEventListener("focus", function () { open(true); });

    input.addEventListener("keydown", function (event) {
      if (event.key === "ArrowDown") {
        if (list.hidden) { open(true); return; }
        event.preventDefault();
        active = Math.min(shown.length - 1, active + 1);
        paint();
      } else if (event.key === "ArrowUp") {
        if (list.hidden) return;
        event.preventDefault();
        active = Math.max(0, active - 1);
        paint();
      } else if (event.key === "Enter") {
        if (!list.hidden && active >= 0) {
          event.preventDefault();
          pick(active);
        }
      } else if (event.key === "Escape") {
        if (!list.hidden) { event.preventDefault(); close(); }
      } else if (event.key === "Tab") {
        close();
      }
    });

    /* Ketuk saran tanpa menutup papan ketik di ponsel. */
    list.addEventListener("pointerdown", function (event) {
      var row = event.target.closest(".picker-item");
      if (!row) return;
      event.preventDefault();
      pick(Number(row.getAttribute("data-index")));
    });

    document.addEventListener("click", function (event) {
      if (!wrapper.contains(event.target)) close();
    });

    input.addEventListener("blur", function () {
      /* Tunggu sesaat supaya ketukan pada saran sempat diproses. */
      setTimeout(close, 150);
    });
  }

  window.Picker = {
    attach: attach,
    INDUSTRIES: INDUSTRIES,
    CITIES: CITIES
  };
})();
