-- ============================================================================
-- DATA UJI (FAKE) untuk mengetes absensi, rekap gaji, lembur, tabungan, dll.
-- Riwayat absen diisi dari tanggal 1 BULAN LALU sampai HARI INI (WIB), jadi tabel Absensi
-- (default hari ini) dan Rekap bulan lalu maupun bulan ini langsung terisi.
-- Jalankan di SQL Editor Supabase. Semua data diberi awalan TEST- sehingga mudah dihapus:
--   jalankan  seed_data_uji_hapus.sql  untuk membersihkannya.
-- Aman dijalankan ulang (data uji lama dihapus dulu).
-- Karyawan uji TIDAK punya akun login (hanya untuk dilihat Admin di Absensi dan Rekap).
-- ============================================================================
do $$
declare
  hari_ini date := (now() at time zone 'Asia/Jakarta')::date;
  jam_skrg time := date_trunc('minute', now() at time zone 'Asia/Jakarta')::time;
  bulan   date := (date_trunc('month', hari_ini) - interval '1 month')::date;   -- tanggal 1 bulan lalu
  akhir   date := hari_ini;
  periode text;
  d       date;
  e       record;
  masuk   time;
  menit   int;          -- lama kerja (menit)
  r       double precision;
begin
  perform setseed(0.42);                      -- acak yang selalu sama setiap dijalankan

  -- bersihkan data uji lama
  delete from attendance where employee_id like 'TEST-%';
  delete from employees  where id like 'TEST-%';

  insert into employees (id, nik, name, job, division, email, hourly_wage) values
    ('TEST-001', 'TEST-NIK-001', 'Budi Rajin (uji)',        'Operator mesin',  'Produksi', 'test001@example.test', 12500),
    ('TEST-002', 'TEST-NIK-002', 'Sari Lembur (uji)',       'Staf packing',    'Produksi', 'test002@example.test', 11111),
    ('TEST-003', 'TEST-NIK-003', 'Dedi Shift Malam (uji)',  'Penjaga gudang',  'Gudang',   'test003@example.test', 10000),
    ('TEST-004', 'TEST-NIK-004', 'Wati Sering Pulang Cepat (uji)', 'Admin gudang', 'Gudang', 'test004@example.test', 15000),
    ('TEST-005', 'TEST-NIK-005', 'Joko Izin dan Alpha (uji)', 'Driver',        'Distribusi','test005@example.test', 10000),
    ('TEST-006', 'TEST-NIK-006', 'Rina Tanpa Absensi (uji)', 'Asisten driver', 'Distribusi','test006@example.test', 9000);

  for d in select generate_series(bulan, akhir, interval '1 day')::date loop
    continue when extract(isodow from d) = 7;                   -- Minggu libur

    -- TEST-001: tepat 9 jam; sesekali lembur 30 menit
    masuk := time '08:00';
    menit := case when extract(day from d)::int % 7 = 0 then 9*60 + 30 else 9*60 end;
    insert into attendance (employee_id, work_date, status, check_in, check_out)
      values ('TEST-001', d, 'hadir', masuk, masuk + make_interval(mins => menit));

    -- TEST-002: jam masuk bervariasi 07:45-08:20; lama kerja 9 jam - 0 s.d. +2 jam (sering lembur)
    r := random();
    masuk := time '07:45' + make_interval(mins => (r * 35)::int);
    menit := 9*60 + ((random() * 8)::int * 15) - case when random() < 0.15 then 30 else 0 end;
    insert into attendance (employee_id, work_date, status, check_in, check_out)
      values ('TEST-002', d, 'hadir', masuk, masuk + make_interval(mins => menit));

    -- TEST-003: shift malam 20:00 s.d. 05:00-07:00 (jam pulang < jam masuk, lewat tengah malam)
    masuk := time '20:00';
    menit := 9*60 + ((random() * 8)::int * 15);
    insert into attendance (employee_id, work_date, status, check_in, check_out)
      values ('TEST-003', d, 'hadir', masuk, masuk + make_interval(mins => menit));

    -- TEST-004: sering kurang jam (7 s.d. 8 jam 45 menit), kadang tepat 9 jam
    masuk := time '08:00';
    menit := case when random() < 0.25 then 9*60 else 7*60 + ((random() * 7)::int * 15) end;
    insert into attendance (employee_id, work_date, status, check_in, check_out)
      values ('TEST-004', d, 'hadir', masuk, masuk + make_interval(mins => menit));

    -- TEST-005: hadir normal, tetapi ada izin, sakit, cuti, alpha pada tanggal tertentu
    if extract(day from d)::int in (3, 4) then
      insert into attendance (employee_id, work_date, status) values ('TEST-005', d, 'izin');
    elsif extract(day from d)::int = 10 then
      insert into attendance (employee_id, work_date, status) values ('TEST-005', d, 'sakit');
    elsif extract(day from d)::int in (17, 18, 19) then
      insert into attendance (employee_id, work_date, status) values ('TEST-005', d, 'cuti');
    elsif extract(day from d)::int = 24 then
      insert into attendance (employee_id, work_date, status) values ('TEST-005', d, 'alpha');
    else
      masuk := time '07:30';
      insert into attendance (employee_id, work_date, status, check_in, check_out)
        values ('TEST-005', d, 'hadir', masuk, masuk + make_interval(mins => 9*60 + case when random() < 0.3 then 60 else 0 end));
    end if;
    -- TEST-006: sengaja tanpa absensi (uji bulan kosong: tabungan wajib tidak dipotong)
  end loop;

  -- Hari ini: yang jam masuknya belum tiba dihapus; sisanya masih bekerja (belum absen pulang)
  delete from attendance where employee_id like 'TEST-%' and work_date = hari_ini and status = 'hadir' and check_in > jam_skrg;
  update attendance set check_out = null where employee_id like 'TEST-%' and work_date = hari_ini and status = 'hadir';

  -- bonus, bon, tabungan tambahan per karyawan, untuk bulan lalu dan bulan ini
  foreach periode in array array[to_char(bulan, 'YYYY-MM'), to_char(hari_ini, 'YYYY-MM')] loop
    insert into payroll_adjustments (employee_id, period, bonus, bon, savings, note) values
      ('TEST-001', periode, 100000,      0,      0, 'Bonus kehadiran penuh'),
      ('TEST-002', periode,  50000, 200000,  25000, 'Cicilan bon ke-1 + tabungan tambahan'),
      ('TEST-004', periode,      0,  75000,      0, 'Bon darurat'),
      ('TEST-005', periode,      0,      0,  10000, 'Tabungan tambahan')
    on conflict (employee_id, period) do update
      set bonus = excluded.bonus, bon = excluded.bon, savings = excluded.savings, note = excluded.note;
  end loop;
end $$;
