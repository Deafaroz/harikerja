# HariKerja

Aplikasi absensi dan HR multi-tenant berbasis web (HTML, CSS, JavaScript murni + Supabase). Mobile-first, PWA fullscreen.

URL produksi: https://absen-app-0u3ap3.freebuff.site

## Stack

- Frontend: HTML/CSS/JS murni, tanpa bundler.
- Library lokal di `assets/vendor` (Supabase JS).
- Backend: Supabase (Auth, Postgres, RLS). Kunci publishable saja di frontend.
- Hosting: Freebuff Sites (Cloudflare Worker + aset statis).

## Peran pengguna

- `employee` — karyawan.
- `supervisor` — setup + operasional terbatas (approve/pengajuan cuti izin, penjadwalan divisinya, absensi sendiri bila `is_attendee`).
- `hr_admin` — "supervisor HR": setup + operasional penuh (rekap, data karyawan, payroll, persetujuan).
- `superadmin` — platform/tenant.

## Struktur folder

- `index.html`, `daftar.html`, `daftar-perusahaan.html`, `404.html` — autentikasi & onboarding.
- `pages/employee/` — beranda, absensi, cuti, profil.
- `pages/hr/` — dashboard, rekap absensi, persetujuan, data karyawan, payroll.
- `pages/setup/` — dashboard setup, perusahaan, cabang, karyawan, import, shift, kalender, gaji, penjadwalan divisi.
- `pages/platform/` — ringkasan tenant (superadmin).
- `assets/` — css, js, img, vendor.
- `dist/` — build statis (rsync assets+pages, copy *.html, manifest, sw).
- `sw.js` — service worker (cache `absen-v17`).

## Yang sudah dikerjakan

- [x] Rename brand dari "Absen" menjadi "HariKerja" (judul, manifest PWA, `APP_NAME`, logo, footer, 404).
- [x] Splash screen di halaman login sebelum form masuk.
- [x] Navigasi ala Grab: kartu mengambang (`.fcard`) + tabbar per peran.
- [x] Tabbar per peran: karyawan (Beranda·Absensi·Cuti·Profil), supervisor non-HR (Beranda·Persetujuan·Profil), hr_admin (Beranda·Rekap·Persetujuan·Profil).
- [x] Kartu absen hanya untuk karyawan peserta absen (`Guard.canAttend`).
- [x] Kartu merah "N menunggu persetujuan" bila N > 0.
- [x] Panel menu per peran + tombol Keluar.
- [x] Hak akses: `roles.setup = ["supervisor", "hr_admin"]`; rekap/payroll/data karyawan hanya `hr_admin`.
- [x] `hr/employees` dan `hr/payroll` gate `["hr_admin"]`.
- [x] `hr/attendance-recap` gate `["hr_admin"]`; `hr/approvals` gate `["supervisor","hr_admin"]`.
- [x] Beranda supervisor/hr_admin bergantung status setup (belum 8/8 → setup dashboard, sudah → HR dashboard).
- [x] Cache hasil cek setup 5 menit di `sessionStorage` (`nav.setup.<companyId>`).
- [x] 7 halaman setup dikonversi ke `app.css` + Nav (company, branches, employees, import-employees, shifts, calendar, salary).
- [x] Jadwal harian (planner pribadi): `pages/setup/schedule.html` (Minimalist Timeline, localStorage), gate `["supervisor"]`. Penjadwalan shift per karyawan (default_shift_id) dilakukan lewat `pages/setup/employees.html`.
- [x] `profile.js` menambah `department_id`/`departmentId`.
- [x] Ikon emoji → SVG (nav, shell, tabbar, kartu).
- [x] Pemicu menu: `⋯` → `☰`.
- [x] Deploy produksi sukses (URL di atas).

## Yang belum dikerjakan / terbuka

- [ ] Verifikasi end-to-end dengan akun supervisor (setup 2/8) dan hr_admin (belum ada akun hr_admin di DB).
- [ ] Uji absen sungguhan (akun uji `is_attendee=false`, `branch_id=null`, perusahaan tanpa cabang).
- [ ] Uji pengajuan cuti/approval dan payroll dengan data nyata.
- [ ] Penjadwalan: bila supervisor belum punya `department_id`, daftar menampilkan semua karyawan (fallback, bukan scoping divisi). Perketat validasi `department_id` di frontend/RLS.
- [ ] Halaman `platform/*` masih memakai Shell lama; belum dikonversi ke Nav + `app.css`.
- [ ] Edge function `register-company` (server-side) tidak ada di repo; pendaftaran perusahaan baru membuat akun `supervisor`.
- [ ] Tidak ada tes otomatis.

## Kredensial uji (dev)

- Email: fai.rahmansyah@gmail.com / Test1234
- "Admin Uji", PT Uji Coba Absen, peran supervisor, setup 2/8.
- companyId: fe6783f1-f788-465a-ac85-5e78ba08adda.

## Supabase

- Project ref: cwlajuygbeuduqxzgkmx
- URL: https://cwlajuygbeuduqxzgkmx.supabase.co
- Kunci publishable (frontend): sb_publishable_2laruQEzPuqoKLyMnIICEA_Hm821WxN

## Build & deploy

Build statis:

```
cd absen-app
rm -rf dist && mkdir -p dist
rsync -a assets pages dist/
cp *.html manifest.json sw.js dist/
```

Deploy produksi dilakukan via Freebuff Sites dengan `sites-manifest.json` (environment production). Deploy hanya setelah pengguna menulis "deploy".