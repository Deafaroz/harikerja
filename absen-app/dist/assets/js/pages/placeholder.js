/* Halaman contoh kerangka: penjaga, shell, lalu tampilkan judul.
 * Ganti isi halaman dengan modul sendiri saat fitur mulai dikerjakan.
 */
(function () {
  var roles = document.body.dataset.roles ? document.body.dataset.roles.split(",") : null;

  Guard.requireAuth({ roles: roles }).then(function (profile) {
    if (!profile) return;
    Shell.mount(profile);

    var title = document.body.dataset.title || "Halaman";
    var heading = document.getElementById("page-title");
    if (heading) heading.textContent = title;
  });
})();
