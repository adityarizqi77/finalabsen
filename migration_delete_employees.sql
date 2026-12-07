-- Fitur hapus karyawan (individu dan semua). Jalankan sekali di SQL Editor pada database yang sudah berjalan.

-- ========== HAPUS KARYAWAN (khusus admin) ==========
-- Menghapus karyawan beserta absensi, riwayat audit, dan bonus/bon/tabungannya, serta akun login-nya.
-- Akun admin tidak pernah ikut terhapus.
create or replace function delete_employee(p_id text) returns void
language plpgsql security definer set search_path = public as $$
declare
  uid uuid;
begin
  if not is_admin() then raise exception 'Hanya Admin/HR yang boleh menghapus karyawan.'; end if;
  select user_id into uid from employees where id = p_id;
  if not found then raise exception 'Karyawan tidak ditemukan.'; end if;
  delete from attendance where employee_id = p_id;        -- riwayat audit ikut terhapus (cascade)
  delete from employees where id = p_id;                  -- bonus/bon/tabungan ikut terhapus (cascade)
  if uid is not null and not exists (select 1 from admins where user_id = uid) then
    delete from auth.users where id = uid;
  end if;
end $$;

create or replace function delete_all_employees() returns int
language plpgsql security definer set search_path = public as $$
declare
  total int;
  uids uuid[];
begin
  if not is_admin() then raise exception 'Hanya Admin/HR yang boleh menghapus karyawan.'; end if;
  select count(*) into total from employees;
  select array_agg(user_id) into uids from employees
   where user_id is not null and user_id not in (select user_id from admins);
  delete from attendance where true;   -- 'where' wajib: Supabase menolak DELETE tanpa WHERE
  delete from employees where true;
  if uids is not null then delete from auth.users where id = any(uids); end if;
  return total;
end $$;
revoke execute on function delete_employee(text), delete_all_employees() from public, anon;
grant  execute on function delete_employee(text), delete_all_employees() to authenticated;
