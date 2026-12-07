create or replace function employee_roles()
returns table(employee_id text, is_admin boolean, has_account boolean)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Hanya Admin/HR yang boleh mengelola role.'; end if;
  return query
    select e.id, (a.user_id is not null), (e.user_id is not null)
    from employees e
    left join admins a on a.user_id = e.user_id
    order by e.name;
end $$;

create or replace function set_employee_role(p_employee_id text, p_role text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  target_user_id uuid;
begin
  if not is_admin() then raise exception 'Hanya Admin/HR yang boleh mengelola role.'; end if;
  if p_role is null or p_role not in ('admin', 'employee') then raise exception 'Role tidak valid.'; end if;
  select user_id into target_user_id from employees where id = p_employee_id;
  if not found then raise exception 'Karyawan tidak ditemukan.'; end if;
  if target_user_id is null then raise exception 'Akun karyawan belum terhubung.'; end if;

  if p_role = 'admin' then
    insert into admins (user_id) values (target_user_id) on conflict do nothing;
  else
    perform user_id from admins for update;
    if not is_admin() then raise exception 'Hanya Admin/HR yang boleh mengelola role.'; end if;
    if target_user_id = auth.uid() then raise exception 'Role akun yang sedang digunakan tidak dapat diubah.'; end if;
    if exists (select 1 from admins where user_id = target_user_id)
       and (select count(*) from admins) <= 1 then
      raise exception 'Admin/HR aktif terakhir tidak dapat diturunkan rolenya.';
    end if;
    delete from admins where user_id = target_user_id;
  end if;
end $$;

revoke execute on function employee_roles(), set_employee_role(text, text) from public, anon;
grant execute on function employee_roles(), set_employee_role(text, text) to authenticated;
