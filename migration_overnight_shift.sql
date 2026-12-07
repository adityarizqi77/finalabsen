-- Mendukung shift malam (mis. 20:00-07:00): jam pulang boleh lebih kecil dari jam masuk.
-- Jalankan sekali di SQL Editor pada database yang sudah berjalan.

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
