-- ============================================================
-- MIGRASI: bonus, bon, potongan tabungan di menu Rekap (aman dijalankan ulang)
-- Jalankan di Supabase > SQL Editor pada database yang SUDAH berjalan.
-- Instalasi baru cukup schema.sql (sudah memuat isi file ini).
-- ============================================================

create table if not exists payroll_adjustments (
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
drop policy if exists "payroll_adjustments: admin saja" on payroll_adjustments;
create policy "payroll_adjustments: admin saja" on payroll_adjustments for all to authenticated
  using (is_admin()) with check (is_admin());
grant select, insert, update, delete on payroll_adjustments to authenticated;
