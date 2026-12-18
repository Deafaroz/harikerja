# HariKerja

Aplikasi absensi dan HR multi-tenant berbasis web. Mobile-first, PWA fullscreen.

URL produksi: https://harikerja.freebuff.site

## Unduh APK

APK Android (debug) tersedia di rilis GitHub:
https://github.com/Deafaroz/harikerja/releases/latest

## Stack

- Frontend: HTML, CSS, JavaScript murni.
- Backend: Supabase (Auth, Postgres, RLS).
- Hosting: Freebuff Sites.

## Peran pengguna

- Karyawan
- Supervisor
- Supervisor HR
- Superadmin (platform/tenant)

## Fitur utama

- Absensi dengan sidik jari wajib; deteksi fake GPS di server.
- Cuti, izin, sakit, dan pengajuan lembur dalam satu menu.
- Persetujuan pengajuan (cuti, izin, lembur).
- Rekap absensi per karyawan, dengan total kehadiran dan uang hadir.
- Export rekap absensi ke PDF dan Excel.
- Payroll dengan BPJS berdasar peraturan pemerintah; cetak slip per karyawan.
- Setup perusahaan, cabang, karyawan, shift, kalender, gaji, dan penjadwalan divisi.
- Rate kehadiran 25.000 per hari.
- Tema Smoofy dengan pilihan palet warna.
- Paginasi 4 item per halaman.
- Akses setup perusahaan, data karyawan, waktu, dan penggajian hanya untuk supervisor divisi HR.

## Catatan

Repo ini berisi deskripsi, fitur, dan workflow build APK. Kode sumber aplikasi web tidak disertakan.
