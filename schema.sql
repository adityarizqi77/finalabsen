
-- ========== TABEL ==========
create table admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

-- Tabel role: nama, divisi, keterangan slip gaji (upah ditentukan per karyawan, bukan per role)
create table roles (
  id             bigint primary key generated always as identity,
  name           text not null,
  division       text not null,
  slip_note      text not null default '',
  constraint roles_name_key unique (name)
);

create table employees (
  id        text primary key,                 -- contoh: EMP-001
  user_id   uuid unique references auth.users(id) on delete set null,
  nik       text not null unique,
  name      text not null,
  job       text not null,
  division  text not null,
  email     text not null unique,             -- dipakai untuk login (Supabase Auth)
  role_id   bigint references roles(id) on delete restrict,  -- divisi mengikuti role
  hourly_wage int not null default 0 check (hourly_wage >= 0),  -- upah per jam (Rp) per karyawan
  active    boolean not null default true
);

create table attendance (
  id          bigint primary key generated always as identity,
  employee_id text not null references employees(id),
  work_date   date not null,
  status      text not null default 'hadir' check (status in ('hadir','izin','sakit','cuti','alpha')),
  check_in    time,
  check_out   time,
  unique (employee_id, work_date)             -- satu catatan per karyawan per tanggal
);

create table attendance_audit (
  id            bigint primary key generated always as identity,
  attendance_id bigint not null references attendance(id) on delete cascade,
  at            timestamptz not null default now(),
  by_name       text not null,
  action        text not null,
  reason        text not null,
  before        jsonb,
  after         jsonb
);

create table settings (
  id             int primary key default 1 check (id = 1),   -- hanya boleh 1 baris
  max_work_hours numeric(4,2) not null default 9 check (max_work_hours > 0 and max_work_hours <= 24),  -- maksimal jam kerja per hari
  rate_per_block int  not null default 3125   check (rate_per_block >= 0),  -- tarif lembur per 15 menit, sama untuk semua karyawan
  mandatory_savings int not null default 0 check (mandatory_savings >= 0)   -- tabungan wajib per bulan (Rp), dipotong dari gaji semua karyawan
);
insert into settings (id) values (1);

-- ========== FUNGSI BANTU ==========
create or replace function is_admin() returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid())
$$;

-- Hubungkan akun login (auth.users) dengan data karyawan lewat email yang sama
create or replace function link_user_to_employee() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update employees set user_id = new.id where lower(email) = lower(new.email) and user_id is null;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function link_user_to_employee();

create or replace function link_employee_to_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.user_id is null then
    select id into new.user_id from auth.users where lower(email) = lower(new.email) limit 1;
  end if;
  return new;
end $$;
create trigger employees_link_user before insert or update of email on employees
  for each row execute function link_employee_to_user();

-- ========== ABSEN MASUK/PULANG (waktu diambil dari SERVER, bukan browser) ==========
create or replace function punch(kind text) returns void
language plpgsql security definer set search_path = public as $$
declare
  emp employees;
  rec attendance;
  wib timestamp := now() at time zone 'Asia/Jakarta';
  today date := (now() at time zone 'Asia/Jakarta')::date;
  open_in_h constant int := 18;   -- absen masuk kemarin yang belum pulang dianggap shift malam selama maks. 18 jam
  hhmm time := date_trunc('minute', now() at time zone 'Asia/Jakarta')::time;
begin
  select * into emp from employees where user_id = auth.uid() and active;
  if not found then raise exception 'Akun karyawan tidak aktif.'; end if;
  select * into rec from attendance where employee_id = emp.id and work_date = today;

  -- Shift malam (mis. 20:00-07:00): absen pulang tercatat di hari berikutnya, pada catatan kemarin yang masih terbuka.
  if not found then
    select * into rec from attendance
     where employee_id = emp.id and work_date = today - 1
       and status = 'hadir' and check_in is not null and check_out is null
       and (wib - ((today - 1) + check_in)) <= make_interval(hours => open_in_h);
  end if;

  if kind = 'in' then
    if found and rec.work_date = today then raise exception 'Absen masuk hari ini sudah tercatat.'; end if;
    if found then raise exception 'Absen pulang shift sebelumnya belum tercatat. Absen pulang dahulu.'; end if;
    insert into attendance (employee_id, work_date, check_in) values (emp.id, today, hhmm);
  elsif kind = 'out' then
    if not found or rec.check_in is null then raise exception 'Catat absen masuk terlebih dahulu.'; end if;
    if rec.check_out is not null then raise exception 'Absen pulang hari ini sudah tercatat.'; end if;
    if rec.work_date = today and hhmm = rec.check_in then raise exception 'Jam pulang sama dengan jam masuk. Silakan coba lagi nanti.'; end if;
    update attendance set check_out = hhmm where id = rec.id;
  else
    raise exception 'Jenis absen tidak valid.';
  end if;
end $$;

-- ========== TAMBAH MANUAL / KOREKSI (khusus admin, sekaligus mencatat audit) ==========
create or replace function save_attendance(
  p_id bigint, p_employee text, p_date date, p_status text, p_in time, p_out time, p_reason text
) returns void
language plpgsql security definer set search_path = public as $$
declare
  rec attendance;
  new_id bigint;
  who text := coalesce(auth.jwt() ->> 'email', 'Admin HR');
  snap jsonb;
begin
  if not is_admin() then raise exception 'Hanya Admin/HR yang boleh mengubah absensi.'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Alasan wajib diisi.'; end if;
  if p_status = 'hadir' and p_in is null then raise exception 'Jam masuk wajib diisi untuk status Hadir.'; end if;
  if p_status <> 'hadir' then p_in := null; p_out := null; end if;
  -- Jam pulang lebih kecil dari jam masuk diizinkan (shift malam, pulang di hari berikutnya).
  if p_in is not null and p_out is not null and p_out = p_in then
    raise exception 'Jam pulang tidak boleh sama dengan jam masuk.';
  end if;
  snap := jsonb_build_object('status', p_status,
            'checkIn',  coalesce(to_char(p_in,  'HH24:MI'), ''),
            'checkOut', coalesce(to_char(p_out, 'HH24:MI'), ''));

  if p_id is null then
    if p_date is null or p_date > (now() at time zone 'Asia/Jakarta')::date then
      raise exception 'Tanggal tidak boleh kosong atau di masa depan.';
    end if;
    insert into attendance (employee_id, work_date, status, check_in, check_out)
      values (p_employee, p_date, p_status, p_in, p_out) returning id into new_id;
    insert into attendance_audit (attendance_id, by_name, action, reason, before, after)
      values (new_id, who, 'dibuat manual', p_reason, null, snap);
  else
    select * into rec from attendance where id = p_id;
    if not found then raise exception 'Catatan absensi tidak ditemukan.'; end if;
    update attendance set status = p_status, check_in = p_in, check_out = p_out where id = p_id;
    insert into attendance_audit (attendance_id, by_name, action, reason, before, after)
      values (p_id, who, 'koreksi', p_reason,
              jsonb_build_object('status', rec.status,
                'checkIn',  coalesce(to_char(rec.check_in,  'HH24:MI'), ''),
                'checkOut', coalesce(to_char(rec.check_out, 'HH24:MI'), '')),
              snap);
  end if;
end $$;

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

-- ========== RLS: siapa boleh apa ==========
alter table admins           enable row level security;  -- tanpa policy = tidak bisa diakses lewat API
alter table employees        enable row level security;
alter table attendance       enable row level security;
alter table attendance_audit enable row level security;
alter table settings         enable row level security;

create policy "employees: admin atau diri sendiri" on employees for select to authenticated
  using (is_admin() or user_id = auth.uid());
create policy "employees: admin tambah" on employees for insert to authenticated with check (is_admin());
create policy "employees: admin ubah"   on employees for update to authenticated
  using (is_admin()) with check (is_admin());

create policy "attendance: admin atau milik sendiri" on attendance for select to authenticated
  using (is_admin() or employee_id in (select id from employees where user_id = auth.uid()));
-- insert/update absensi hanya lewat fungsi punch() dan save_attendance()

create policy "audit: admin baca" on attendance_audit for select to authenticated using (is_admin());

create policy "settings: semua login boleh baca" on settings for select to authenticated using (true);
create policy "settings: admin ubah" on settings for update to authenticated
  using (is_admin()) with check (is_admin());

-- ========== ROLE ==========
-- Divisi karyawan selalu mengikuti divisi role-nya
create or replace function sync_employee_division() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role_id is not null then
    select division into new.division from roles where id = new.role_id;
  end if;
  return new;
end $$;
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
create trigger roles_sync_division after update of division on roles
  for each row execute function sync_role_division();

-- RLS: semua yang login boleh membaca (karyawan perlu upah role-nya untuk ringkasan), hanya admin yang mengubah
alter table roles enable row level security;
create policy "roles: semua login boleh baca" on roles for select to authenticated using (true);
create policy "roles: admin tambah" on roles for insert to authenticated with check (is_admin());
create policy "roles: admin ubah"   on roles for update to authenticated using (is_admin()) with check (is_admin());
create policy "roles: admin hapus"  on roles for delete to authenticated using (is_admin());

-- ========== BONUS / BON / TABUNGAN (Rekap) ==========
create table payroll_adjustments (
  id          bigint primary key generated always as identity,
  employee_id text not null references employees(id) on delete cascade,
  period      text not null check (period ~ '^\d{4}-(0[1-9]|1[0-2])$'),   -- bulan, contoh: 2026-11
  bonus       int  not null default 0 check (bonus   >= 0),
  bon         int  not null default 0 check (bon     >= 0),   -- kasbon / pinjaman yang dipotong
  savings     int  not null default 0 check (savings >= 0),   -- potongan tabungan
  note        text not null default '',
  updated_at  timestamptz not null default now(),
  unique (employee_id, period)
);
alter table payroll_adjustments enable row level security;
create policy "payroll_adjustments: admin saja" on payroll_adjustments for all to authenticated
  using (is_admin()) with check (is_admin());

-- ========== HAK AKSES API ==========
grant select, insert, update on employees  to authenticated;
grant select, update         on settings   to authenticated;
grant select, insert, update, delete on roles to authenticated;
grant select, insert, update, delete on payroll_adjustments to authenticated;
grant select                 on attendance, attendance_audit to authenticated;

revoke execute on function punch(text), is_admin(),
  save_attendance(bigint, text, date, text, time, time, text) from public, anon;
grant  execute on function punch(text), is_admin(),
  save_attendance(bigint, text, date, text, time, time, text) to authenticated;

-- ========== LANGKAH MANUAL SETELAH SKRIP INI ==========
-- 1. Dashboard > Authentication > Users > Add user (centang "Auto Confirm User"):
--    buat akun admin, misalnya admin@contoh.com, lalu jadikan admin:
--      insert into admins (user_id) select id from auth.users where email = 'admin@contoh.com';
-- 2. (Opsional) data contoh karyawan — ganti email dengan email akun karyawan yang kamu buat:
--      insert into employees (id, nik, name, job, division, email) values
--        ('EMP-001','3507011201910001','Siti Aminah','Staf Administrasi','Operasional','siti@contoh.com'),
--        ('EMP-002','3507012302940002','Dimas Pratama','Staf Gudang','Logistik','dimas@contoh.com');
-- 3. Buat akun login tiap karyawan di Authentication > Users dengan email yang sama;
--    trigger di atas otomatis menghubungkannya ke data karyawan.
