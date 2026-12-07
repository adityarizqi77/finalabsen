## Menjalankan (versi Supabase)

1. Buat project di Supabase, lalu jalankan seluruh isi `schema.sql` di SQL Editor.
2. (Khusus database yang sudah berjalan) jalankan `migration_roles.sql` di SQL Editor untuk menambah sistem role. Instalasi baru tidak perlu karena sudah ada di `schema.sql`.
   Lalu jalankan juga `migration_payroll.sql` (bonus, bon, potongan tabungan di menu Rekap).
3. Ikuti "LANGKAH MANUAL" di bagian bawah `schema.sql` (buat akun admin dan akun karyawan di Authentication > Users).
4. Isi `SUPABASE_URL` dan `SUPABASE_KEY` (publishable key) di `db.js`.
5. Jalankan lewat server lokal (Live Server atau `npx serve`), bukan dengan membuka file langsung.
6. Masuk dengan email dan kata sandi akun yang dibuat di langkah 2.

Perubahan dari versi demo: data tidak lagi di `localStorage` melainkan di Postgres Supabase; login memakai Supabase Auth (email); jam absen diambil dari server; hak akses dijaga RLS; koreksi dan audit dicatat atomik oleh fungsi SQL. `calc.js` dan tampilan tidak berubah.

## Fitur dan aturan upah (tidak berubah)

- Dashboard sesuai peran karyawan atau Admin/HR.
- Absen masuk/pulang dan larangan pencatatan ganda per tanggal.
- Perhitungan upah: upah normal Rp100.000; maksimal jam kerja 8 jam per hari (bisa diatur di Pengaturan); kekurangan jam kerja dipotong Rp3.125 per blok 15 menit (dibulatkan ke atas); lembur Rp3.125 per blok 15 menit penuh setelah melewati maksimal jam kerja.
- Riwayat karyawan, pengelolaan data karyawan, koreksi jam dengan alasan dan catatan audit.
- Filter divisi, rekap 30 hari terakhir (hari hadir, total kerja, total lembur, total upah), unduh CSV yang dapat dibuka di aplikasi spreadsheet, dan cetak.
- Dashboard karyawan menampilkan divisi dan ringkasan 30 hari terakhir.

## Pembaruan

- **Jam hidup** di dashboard karyawan kini berjalan tiap detik.
- **Koreksi** kini bisa mengubah status dan mengosongkan jam pulang (mis. lupa absen pulang). Setiap perubahan disimpan sebagai **riwayat audit** (waktu, pelaku, alasan, nilai sebelum/sesudah) dan ditampilkan di form koreksi.
- **Absensi manual** oleh Admin/HR (tombol "+ Tambah absensi" di halaman Absensi), satu catatan per karyawan per tanggal.
- **Status** Hadir, Izin, Sakit, Cuti, dan Alpha. Selain Hadir, upah dihitung Rp0 dan tidak dihitung sebagai hari hadir.
- **Pengaturan aturan upah** (menu Pengaturan): maksimal jam kerja per hari, upah normal, dan tarif per 15 menit, dengan validasi. Jam masuk/pulang tidak lagi punya patokan tetap. Database lama: jalankan `migration_max_work_hours.sql`.
- **Unit test** perhitungan upah: jalankan `node --test` (Node 18+). Logika hitung ada di `calc.js`.
- Perbaikan bug: tombol Simpan pada form koreksi/karyawan sebelumnya tidak bekerja karena `form.id` tertimpa input bernama `id`.


## Sistem role

- Menu **Role** (Admin/HR): tambah, ubah, hapus role dengan field nama role, divisi, upah normal per hari (diinput manual), tarif per 15 menit (opsional; kosong = ikut Pengaturan), dan keterangan slip gaji.
- Di **Data karyawan** ada field **Role**; field **Divisi** terisi otomatis dari role dan tidak bisa diketik manual. Jika divisi sebuah role diubah, divisi semua karyawan di role itu ikut berubah (trigger database).
- Upah harian, potongan, dan lembur setiap karyawan dihitung memakai upah role-nya. Karyawan yang belum punya role tetap memakai upah umum di menu Pengaturan.
- Role yang masih dipakai karyawan tidak bisa dihapus.
- Perubahan upah role ikut mengubah hasil hitung riwayat absensi yang sudah ada (sama seperti perubahan Pengaturan).

## Bonus, bon, dan potongan tabungan (menu Rekap)

- Pilih periode di Rekap: **30 hari terakhir** (seperti sebelumnya, hanya baca) atau **satu bulan** (default bulan berjalan).
- Pada tampilan bulan, tombol **Edit** di tiap karyawan membuka form bonus, bon, potongan tabungan, dan catatan. Tersimpan per karyawan per bulan (`payroll_adjustments`, hanya Admin/HR yang bisa akses).
- **Total diterima = upah absensi + bonus − bon − potongan tabungan**. Kolom baru ikut di CSV dan cetak rekap.

## Shift malam

- Jam pulang yang lebih kecil dari jam masuk dibaca sebagai hari berikutnya (mis. masuk 20.00, pulang 07.00 = 11 jam). Jam masuk dan jam pulang yang sama ditolak.
- Catatan tetap memakai tanggal hari masuk. Absen pulang lewat tombol akan menutup catatan kemarin yang masih terbuka (maks. 18 jam sejak masuk).
- Database lama: jalankan `migration_overnight_shift.sql` (memperbarui fungsi `punch` dan `save_attendance`).

## Gaji per karyawan (upah per jam)

- Upah tidak lagi mengikuti role atau divisi. Setiap karyawan punya **Upah per jam (Rp)** di menu Karyawan.
- **Upah harian = upah per jam × maksimal jam kerja per hari** (default 9 jam, diatur di Pengaturan).
- **Lembur**: kerja melebihi maksimal jam kerja dihitung per 15 menit penuh dengan **tarif lembur per 15 menit yang sama untuk semua karyawan** (Pengaturan).
- Kerja kurang dari maksimal dipotong per 15 menit (dibulatkan ke atas) sebesar seperempat upah per jam karyawan itu.
- Menu Role hanya mengatur nama, divisi, dan keterangan slip. Database lama: jalankan `migration_hourly_wage.sql` (upah per jam awal = upah harian lama / 9, silakan periksa per karyawan).

## Hapus karyawan

- Menu Karyawan: tombol **Hapus** di tiap kartu, dan **Hapus semua karyawan** (harus mengetik `HAPUS SEMUA`). Hanya Admin/HR.
- Yang ikut terhapus: absensi, riwayat koreksi, bonus/bon/tabungan, dan akun login karyawan. Akun Admin tidak terhapus. Tidak dapat dibatalkan; unduh rekap dulu bila perlu.
- Database lama: jalankan `migration_delete_employees.sql`.

## Tabungan wajib, absensi harian, rekap bulanan

- **Pengaturan**: isian **Tabungan wajib per bulan (Rp)**. Dipotong sekali per bulan dari gaji setiap karyawan yang punya absensi selesai bulan itu (0 = tidak ada).
- **Absensi**: hanya menampilkan satu tanggal (pilih tanggal; default hari ini). Unduh CSV mengikuti tanggal terpilih.
- **Rekap**: per bulan saja. Kolom: gaji pokok, lembur, bonus, bon, tabungan (wajib + tambahan per karyawan), total gaji. Total = pokok + lembur + bonus − bon − tabungan.
- Tombol Edit di rekap kini mengisi **tabungan tambahan** (di luar tabungan wajib).
- Database lama: jalankan `migration_mandatory_savings.sql`.

## Riwayat absen bulanan

- Menu Rekap: tombol **Riwayat** di tiap karyawan membuka daftar absensi karyawan itu selama bulan terpilih (tanggal, masuk, pulang, durasi, lembur, kurang jam, upah/status) beserta ringkasan hadir, izin, sakit, cuti, alpha.

## Rekap rentang tanggal

- Menu Rekap kini memakai **Dari tanggal – Sampai tanggal** (bebas), dengan tombol cepat **Bulan ini**, **Bulan lalu**, **30 hari terakhir**. Tombol Riwayat membuka absen karyawan pada rentang itu.
- Gaji pokok dan lembur dihitung dari seluruh rentang. **Bonus, bon, tabungan tambahan, dan tabungan wajib bersifat bulanan**, sehingga hanya ikut dihitung untuk bulan kalender yang **seluruh harinya** ada di dalam rentang (mis. 1–31 Des). Rentang sebagian (mis. 1–15 Des) hanya menampilkan pokok dan lembur.
- Tombol Edit (bonus/bon/tabungan) muncul bila rentang mencakup minimal satu bulan penuh; bila ada beberapa bulan, pilih bulannya di form.
- Unduh CSV memakai nama `rekap-gaji-<dari>-sd-<sampai>.csv`.
