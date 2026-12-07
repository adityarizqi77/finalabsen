-- Gaji dihitung per karyawan: upah per jam (employees.hourly_wage) x maksimal jam kerja per hari.
-- Lembur memakai tarif per 15 menit yang sama untuk semua karyawan (settings.rate_per_block).
-- Aman dijalankan berulang: langkah yang sudah pernah dijalankan dilewati.
do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'employees' and column_name = 'hourly_wage') then

    alter table employees add column hourly_wage int not null default 0 check (hourly_wage >= 0);

    -- Batas lembur: lebih dari 9 jam kerja per hari (dapat diubah lagi di menu Pengaturan).
    alter table settings alter column max_work_hours set default 9;
    update settings set max_work_hours = 9 where id = 1;

    -- Nilai awal upah per jam = upah harian lama (dari role, atau pengaturan umum bila tanpa role) / 9 jam.
    -- Periksa dan sesuaikan per karyawan di menu Karyawan.
    execute $q$
      update employees e
         set hourly_wage = round(s.normal_wage / 9.0)
        from settings s
       where s.id = 1
    $q$;
    execute $q$
      update employees e
         set hourly_wage = round(r.normal_wage / 9.0)
        from roles r
       where e.role_id = r.id
    $q$;
  end if;
end $$;
