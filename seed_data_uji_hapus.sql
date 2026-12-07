-- Menghapus seluruh data uji (karyawan berawalan TEST-, absensi, bonus/bon/tabungannya).
delete from attendance where employee_id like 'TEST-%';
delete from employees  where id like 'TEST-%';   -- payroll_adjustments ikut terhapus (cascade)
