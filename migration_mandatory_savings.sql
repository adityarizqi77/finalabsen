-- Tabungan wajib per bulan yang dipotong dari gaji semua karyawan (diatur di menu Pengaturan).
-- Aman dijalankan berulang.
alter table settings add column if not exists mandatory_savings int not null default 0 check (mandatory_savings >= 0);
