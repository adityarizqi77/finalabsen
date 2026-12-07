'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { calculatePay, monthlyPay, rangePay, validateSettings, validateHourlyWage, validateRole, validateAdjustment, netPay, timeToMinutes, DEFAULT_SETTINGS } = require('./calc.js');

const WAGE = 12500;                        // Rp/jam -> 9 jam x 12.500 = 112.500 per hari
const DAILY = WAGE * 9;
const OT = DEFAULT_SETTINGS.overtimeRatePerBlock;   // 3.125 per 15 menit

test('upah harian = upah per jam x maksimal jam kerja, jam masuk bebas', () => {
  for (const [i, o] of [['08:00', '17:00'], ['07:00', '16:00'], ['10:30', '19:30']]) {
    const p = calculatePay(i, o, DEFAULT_SETTINGS, WAGE);
    assert.equal(p.workMinutes, 540);
    assert.equal(p.normalPay, DAILY);
    assert.equal(p.shortBlocks, 0);
    assert.equal(p.overtimeMinutes, 0);
    assert.equal(p.totalPay, DAILY);
  }
});

test('upah tiap karyawan berbeda mengikuti upah per jam masing-masing, bukan role/divisi', () => {
  assert.equal(calculatePay('08:00', '17:00', DEFAULT_SETTINGS, 10000).totalPay, 90000);
  assert.equal(calculatePay('08:00', '17:00', DEFAULT_SETTINGS, 20000).totalPay, 180000);
});

test('lembur: lebih dari 9 jam, per blok 15 menit penuh, tarif sama untuk semua karyawan', () => {
  assert.equal(calculatePay('08:00', '17:14', DEFAULT_SETTINGS, WAGE).overtimeMinutes, 0);
  const a = calculatePay('08:00', '17:15', DEFAULT_SETTINGS, 10000);
  const b = calculatePay('08:00', '17:15', DEFAULT_SETTINGS, 30000);
  assert.equal(a.overtimeMinutes, 15);
  assert.equal(a.overtimePay, OT);
  assert.equal(b.overtimePay, OT);                         // lembur tidak bergantung upah per jam
  assert.equal(calculatePay('08:00', '19:00', DEFAULT_SETTINGS, WAGE).totalPay, DAILY + 8 * OT);
});

test('kurang dari 9 jam: potongan per 15 menit (dibulatkan ke atas) = upah per jam / 4', () => {
  assert.equal(calculatePay('08:00', '16:59', DEFAULT_SETTINGS, WAGE).shortBlocks, 1);
  assert.equal(calculatePay('08:00', '16:59', DEFAULT_SETTINGS, WAGE).shortDeduction, 3125);
  assert.equal(calculatePay('08:00', '16:44', DEFAULT_SETTINGS, WAGE).shortBlocks, 2);
  assert.equal(calculatePay('08:00', '16:00', DEFAULT_SETTINGS, WAGE).totalPay, DAILY - 4 * 3125);
  assert.equal(calculatePay('08:00', '16:59', DEFAULT_SETTINGS, 20000).shortDeduction, 5000);
});

test('total upah tidak pernah di bawah nol', () => {
  assert.equal(calculatePay('12:00', '12:15', DEFAULT_SETTINGS, 0).totalPay, 0);
  // 15 menit kerja: kurang 8j45m = 35 blok x 250 = 8.750 dari upah pokok 9.000
  assert.equal(calculatePay('12:00', '12:15', DEFAULT_SETTINGS, 1000).totalPay, 250);
  assert.equal(calculatePay('12:00', '12:15', { ...DEFAULT_SETTINGS, maxWorkHours: 9 }, 1000).shortDeduction, 8750);
});

test('maksimal jam kerja kustom (boleh desimal)', () => {
  const s = { maxWorkHours: 7.5, overtimeRatePerBlock: 5000 };
  assert.equal(calculatePay('09:00', '16:30', s, 20000).totalPay, 150000);
  assert.equal(calculatePay('09:00', '17:00', s, 20000).totalPay, 160000);   // lembur 30 menit = 2 blok
});

test('input tidak valid mengembalikan null', () => {
  assert.equal(calculatePay('', '16:00'), null);
  assert.equal(calculatePay('08:00', ''), null);
  assert.equal(calculatePay('8:00', '16:00'), null);
  assert.equal(calculatePay('25:00', '26:00'), null);
  assert.equal(calculatePay('08:00', '08:00'), null);
});

test('shift malam 20:00-07:00 = 11 jam: 2 jam lembur (8 blok)', () => {
  const p = calculatePay('20:00', '07:00', DEFAULT_SETTINGS, WAGE);
  assert.equal(p.overnight, true);
  assert.equal(p.workMinutes, 660);
  assert.equal(p.overtimeMinutes, 120);
  assert.equal(p.totalPay, DAILY + 8 * OT);
  assert.equal(calculatePay('23:00', '00:00', DEFAULT_SETTINGS, WAGE).workMinutes, 60);
  assert.equal(calculatePay('08:00', '16:00', DEFAULT_SETTINGS, WAGE).overnight, false);
});

test('timeToMinutes', () => {
  assert.equal(timeToMinutes('00:00'), 0);
  assert.equal(timeToMinutes('08:30'), 510);
  assert.equal(timeToMinutes('24:00'), null);
  assert.equal(timeToMinutes(null), null);
});

test('validateSettings', () => {
  const r = validateSettings({ maxWorkHours: '9', overtimeRatePerBlock: '4000', mandatorySavings: '50000' });
  assert.equal(r.ok, true);
  assert.deepEqual(r.value, { maxWorkHours: 9, overtimeRatePerBlock: 4000, mandatorySavings: 50000 });
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, mandatorySavings: -1 }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, mandatorySavings: '1.5' }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, mandatorySavings: '' }).ok, false);
  assert.equal(validateSettings(DEFAULT_SETTINGS).ok, true);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, maxWorkHours: 0 }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, maxWorkHours: 25 }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, maxWorkHours: '' }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, overtimeRatePerBlock: -1 }).ok, false);
  assert.equal(validateSettings({ ...DEFAULT_SETTINGS, overtimeRatePerBlock: '' }).ok, false);
  assert.equal(validateSettings({}).ok, false);
});

test('validateHourlyWage: bilangan bulat >= 0', () => {
  assert.deepEqual(validateHourlyWage('12500'), { ok: true, value: 12500 });
  assert.equal(validateHourlyWage(0).ok, true);
  for (const bad of ['', null, undefined, -1, '1.5', 'abc']) assert.equal(validateHourlyWage(bad).ok, false, String(bad));
});

test('validateRole: hanya nama, divisi, keterangan slip (tanpa upah)', () => {
  const r = validateRole({ name: ' Staf Gudang ', division: 'Logistik', slipNote: ' Tunjangan makan ' });
  assert.deepEqual(r, { ok: true, value: { name: 'Staf Gudang', division: 'Logistik', slipNote: 'Tunjangan makan' } });
  assert.equal(validateRole({ name: '', division: 'B' }).ok, false);
  assert.equal(validateRole({ name: 'A', division: ' ' }).ok, false);
});

test('validateAdjustment: kosong dianggap 0, nilai negatif/desimal/teks ditolak', () => {
  assert.deepEqual(validateAdjustment({ bonus: '', bon: '', savings: '' }).value, { bonus: 0, bon: 0, savings: 0, note: '' });
  assert.deepEqual(validateAdjustment({ bonus: '50000', bon: '20000', savings: '10000', note: ' THR ' }).value, { bonus: 50000, bon: 20000, savings: 10000, note: 'THR' });
  assert.equal(validateAdjustment({ bonus: -1 }).ok, false);
  assert.equal(validateAdjustment({ bon: '1.5' }).ok, false);
  assert.equal(validateAdjustment({ savings: 'abc' }).ok, false);
});

test('netPay: upah + bonus - bon - tabungan', () => {
  assert.equal(netPay(1000000, { bonus: 100000, bon: 200000, savings: 50000 }), 850000);
  assert.equal(netPay(1000000, null), 1000000);
});

test('netPay memotong tabungan wajib', () => {
  assert.equal(netPay(1000000, { bonus: 100000, bon: 200000, savings: 50000 }, 30000), 820000);
});

test('monthlyPay: pokok, lembur, bonus, bon, tabungan wajib + tambahan, total', () => {
  const days = [
    calculatePay('08:00', '17:00', DEFAULT_SETTINGS, WAGE),   // 9 jam: 112.500
    calculatePay('08:00', '18:00', DEFAULT_SETTINGS, WAGE),   // 10 jam: 112.500 + 4 blok lembur
    calculatePay('08:00', '16:45', DEFAULT_SETTINGS, WAGE)    // kurang 15 menit: 112.500 - 3.125
  ];
  const m = monthlyPay(days, { bonus: 50000, bon: 20000, savings: 5000 }, 30000);
  assert.equal(m.overtimePay, 4 * OT);
  assert.equal(m.basePay, 3 * DAILY - 3125);
  assert.equal(m.mandatorySavings, 30000);
  assert.equal(m.savings, 35000);
  assert.equal(m.total, m.basePay + m.overtimePay + 50000 - 20000 - 35000);
});

test('monthlyPay: bulan tanpa absensi selesai tidak dipotong tabungan wajib', () => {
  const m = monthlyPay([], null, 30000);
  assert.equal(m.mandatorySavings, 0);
  assert.equal(m.total, 0);
});

test('rangePay: rentang sebagian bulan = hanya pokok dan lembur, tanpa item bulanan', () => {
  const days = [calculatePay('08:00', '17:00', DEFAULT_SETTINGS, WAGE), calculatePay('08:00', '18:00', DEFAULT_SETTINGS, WAGE)];
  const p = rangePay(days, [], 30000);
  assert.equal(p.basePay, 2 * DAILY);
  assert.equal(p.overtimePay, 4 * OT);
  assert.equal(p.savings, 0);
  assert.equal(p.total, 2 * DAILY + 4 * OT);
});

test('rangePay: bulan penuh ikut bonus, bon, tabungan wajib + tambahan; dua bulan dijumlahkan', () => {
  const d = calculatePay('08:00', '17:00', DEFAULT_SETTINGS, WAGE);
  const months = [
    { details: [d, d], adjustment: { bonus: 100000, bon: 20000, savings: 5000 } },
    { details: [d], adjustment: null }
  ];
  const p = rangePay([d, d, d], months, 30000);
  assert.equal(p.basePay, 3 * DAILY);
  assert.equal(p.bonus, 100000);
  assert.equal(p.bon, 20000);
  assert.equal(p.mandatorySavings, 60000);      // 2 bulan x 30.000
  assert.equal(p.extraSavings, 5000);
  assert.equal(p.total, 3 * DAILY + 100000 - 20000 - 65000);
});

test('rangePay: bulan penuh tanpa absensi selesai tidak dipotong tabungan wajib', () => {
  const p = rangePay([], [{ details: [], adjustment: null }], 30000);
  assert.equal(p.mandatorySavings, 0);
  assert.equal(p.total, 0);
});

test('rangePay untuk satu bulan penuh sama dengan monthlyPay', () => {
  const days = [calculatePay('08:00', '17:00', DEFAULT_SETTINGS, WAGE), calculatePay('08:00', '16:30', DEFAULT_SETTINGS, WAGE)];
  const adj = { bonus: 1000, bon: 500, savings: 200 };
  assert.deepEqual(rangePay(days, [{ details: days, adjustment: adj }], 3000), monthlyPay(days, adj, 3000));
});
