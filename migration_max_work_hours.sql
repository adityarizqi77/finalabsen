-- Mengganti aturan jam masuk/jam selesai tetap dengan maksimal jam kerja per hari.
-- Aman dijalankan berulang: bagian yang sudah pernah dijalankan dilewati.
alter table settings
  add column if not exists max_work_hours numeric(4,2) not null default 8
  check (max_work_hours > 0 and max_work_hours <= 24);

do $$
begin
  -- Nilai awal diambil dari selisih jam lama (mis. 08:00-16:00 = 8 jam), hanya bila kolom lama masih ada.
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'settings' and column_name = 'shift_start')
     and exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'settings' and column_name = 'shift_end') then
    execute $q$
      update settings
         set max_work_hours = round((extract(epoch from (shift_end - shift_start)) / 3600)::numeric, 2)
       where id = 1 and shift_end > shift_start
    $q$;
  end if;
end $$;

alter table settings drop column if exists shift_start;
alter table settings drop column if exists shift_end;
