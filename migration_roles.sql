-- ============================================================
-- MIGRASI: sistem role karyawan (aman dijalankan ulang)
-- Jalankan di Supabase > SQL Editor pada database yang SUDAH berjalan.
-- Untuk instalasi baru cukup jalankan schema.sql (sudah memuat isi file ini).
-- ============================================================

-- Tabel role: nama, divisi, upah normal per hari (input manual), tarif per 15 menit (opsional), keterangan slip gaji
create table if not exists roles (
  id             bigint primary key generated always as identity,
  name           text not null,
  division       text not null,
  normal_wage    int  not null default 0 check (normal_wage >= 0),
  rate_per_block int  check (rate_per_block is null or rate_per_block >= 0),  -- null = ikut tabel settings
  slip_note      text not null default '',
  constraint roles_name_key unique (name)
);

-- Karyawan terhubung ke role. Karyawan lama dibiarkan tanpa role (memakai upah dari tabel settings).
alter table employees add column if not exists role_id bigint references roles(id) on delete restrict;

-- Divisi karyawan selalu mengikuti divisi role-nya
create or replace function sync_employee_division() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role_id is not null then
    select division into new.division from roles where id = new.role_id;
  end if;
  return new;
end $$;
drop trigger if exists employees_sync_division on employees;
create trigger employees_sync_division before insert or update of role_id, division on employees
  for each row execute function sync_employee_division();

-- Jika divisi sebuah role diubah, semua karyawan di role itu ikut berubah
create or replace function sync_role_division() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.division is distinct from old.division then
    update employees set division = new.division where role_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists roles_sync_division on roles;
create trigger roles_sync_division after update of division on roles
  for each row execute function sync_role_division();

-- RLS: semua yang login boleh membaca (karyawan perlu upah role-nya untuk ringkasan), hanya admin yang mengubah
alter table roles enable row level security;
drop policy if exists "roles: semua login boleh baca" on roles;
drop policy if exists "roles: admin tambah" on roles;
drop policy if exists "roles: admin ubah"   on roles;
drop policy if exists "roles: admin hapus"  on roles;
create policy "roles: semua login boleh baca" on roles for select to authenticated using (true);
create policy "roles: admin tambah" on roles for insert to authenticated with check (is_admin());
create policy "roles: admin ubah"   on roles for update to authenticated using (is_admin()) with check (is_admin());
create policy "roles: admin hapus"  on roles for delete to authenticated using (is_admin());

grant select, insert, update, delete on roles to authenticated;
