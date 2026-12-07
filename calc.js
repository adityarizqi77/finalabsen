(function (root) {
  'use strict';

  const BLOCK_MINUTES = 15;
  // Upah pokok tiap karyawan = upah per jam (diisi per karyawan) x maksimal jam kerja per hari.
  // Kerja melebihi maksimal = lembur dengan tarif per 15 menit yang SAMA untuk semua karyawan.
  const DEFAULT_SETTINGS = Object.freeze({
    maxWorkHours: 9,
    overtimeRatePerBlock: 3125,
    mandatorySavings: 0      // tabungan wajib per bulan (Rp), dipotong dari gaji semua karyawan
  });

  function timeToMinutes(time) {
    if (typeof time !== 'string' || !/^\d{2}:\d{2}$/.test(time)) return null;
    const [hours, minutes] = time.split(':').map(Number);
    if (hours > 23 || minutes > 59) return null;
    return hours * 60 + minutes;
  }

  function toNumber(value) {
    return value === '' || value === null || value === undefined ? NaN : Number(value);
  }

  // Mengembalikan { ok, value } bila valid, atau { ok: false, error }.
  function validateSettings(raw = {}) {
    const value = {
      maxWorkHours: toNumber(raw.maxWorkHours),
      overtimeRatePerBlock: toNumber(raw.overtimeRatePerBlock),
      mandatorySavings: toNumber(raw.mandatorySavings)
    };
    if (!Number.isFinite(value.maxWorkHours) || value.maxWorkHours <= 0 || value.maxWorkHours > 24) {
      return { ok: false, error: 'Maksimal jam kerja harus berupa angka lebih dari 0 dan paling banyak 24 jam.' };
    }
    if (!Number.isFinite(value.overtimeRatePerBlock) || value.overtimeRatePerBlock < 0) {
      return { ok: false, error: 'Tarif lembur per 15 menit harus berupa angka 0 atau lebih.' };
    }
    if (!Number.isInteger(value.mandatorySavings) || value.mandatorySavings < 0) {
      return { ok: false, error: 'Tabungan wajib harus berupa bilangan bulat 0 atau lebih.' };
    }
    return { ok: true, value };
  }

  // Upah per jam karyawan: bilangan bulat rupiah, 0 atau lebih.
  function validateHourlyWage(raw) {
    const value = toNumber(raw);
    if (!Number.isInteger(value) || value < 0) return { ok: false, error: 'Upah per jam harus berupa bilangan bulat 0 atau lebih.' };
    return { ok: true, value };
  }

  // Validasi form role: hanya nama, divisi, dan keterangan slip. Upah tidak lagi ditentukan role.
  function validateRole(raw = {}) {
    const name = String(raw.name ?? '').trim();
    const division = String(raw.division ?? '').trim();
    if (!name) return { ok: false, error: 'Nama role wajib diisi.' };
    if (!division) return { ok: false, error: 'Divisi wajib diisi.' };
    return { ok: true, value: { name, division, slipNote: String(raw.slipNote ?? '').trim() } };
  }

  // Penyesuaian gaji per karyawan per bulan: bonus (menambah), bon dan potongan tabungan (mengurangi).
  function validateAdjustment(raw = {}) {
    const read = v => (v === '' || v === null || v === undefined ? 0 : Number(v));
    const value = { bonus: read(raw.bonus), bon: read(raw.bon), savings: read(raw.savings), note: String(raw.note ?? '').trim() };
    if (![value.bonus, value.bon, value.savings].every(n => Number.isInteger(n) && n >= 0)) {
      return { ok: false, error: 'Bonus, bon, dan potongan tabungan harus berupa bilangan bulat 0 atau lebih.' };
    }
    return { ok: true, value };
  }
  // Gaji bersih = gaji kotor + bonus - bon - tabungan tambahan - tabungan wajib.
  function netPay(gross, adjustment, mandatorySavings = 0) {
    const adj = adjustment || {};
    return gross + (adj.bonus || 0) - (adj.bon || 0) - (adj.savings || 0) - (mandatorySavings || 0);
  }

  // Rekap gaji satu karyawan dalam satu bulan. `details` = hasil calculatePay untuk tiap hari yang sudah punya jam pulang.
  // Tabungan wajib hanya dipotong pada bulan yang punya absensi selesai.
  function monthlyPay(details, adjustment, mandatorySavings = 0) {
    const adj = adjustment || {};
    const overtimePay = details.reduce((sum, d) => sum + d.overtimePay, 0);
    const basePay = details.reduce((sum, d) => sum + d.totalPay, 0) - overtimePay;   // upah pokok setelah potongan kurang jam
    const mandatory = details.length ? (mandatorySavings || 0) : 0;
    const extra = adj.savings || 0;
    const bonus = adj.bonus || 0;
    const bon = adj.bon || 0;
    return { basePay, overtimePay, bonus, bon, mandatorySavings: mandatory, extraSavings: extra, savings: mandatory + extra,
             total: basePay + overtimePay + bonus - bon - mandatory - extra };
  }

  // Jam masuk/pulang tidak punya patokan tetap; yang dihitung adalah lama kerja dibanding maksimal jam kerja.
  // - Upah pokok = upahPerJam x maksimal jam kerja.
  // - Kurang dari maksimal: dipotong per blok 15 menit (dibulatkan ke atas) sebesar upahPerJam / 4 (mengikuti upah karyawan itu).
  // - Lebih dari maksimal: lembur per blok 15 menit penuh dengan tarif umum yang sama untuk semua karyawan.
  function calculatePay(checkIn, checkOut, settings = DEFAULT_SETTINGS, hourlyWage = 0) {
    const start = timeToMinutes(checkIn);
    const end = timeToMinutes(checkOut);
    if (start === null || end === null || end === start) return null;
    // Jam pulang lebih kecil dari jam masuk = shift malam yang berakhir di hari berikutnya (mis. 20:00-07:00).
    const overnight = end < start;
    const workMinutes = overnight ? end + 24 * 60 - start : end - start;
    const maxMinutes = Math.round(settings.maxWorkHours * 60);
    const wage = Number.isFinite(Number(hourlyWage)) ? Number(hourlyWage) : 0;
    const shortMinutes = Math.max(0, maxMinutes - workMinutes);
    const shortBlocks = Math.ceil(shortMinutes / BLOCK_MINUTES);
    const overtimeBlocks = Math.floor(Math.max(0, workMinutes - maxMinutes) / BLOCK_MINUTES);
    const normalPay = Math.round(wage * settings.maxWorkHours);
    const shortDeduction = Math.round(shortBlocks * wage * BLOCK_MINUTES / 60);
    const overtimePay = overtimeBlocks * settings.overtimeRatePerBlock;
    return {
      workMinutes,
      overnight,
      maxMinutes,
      hourlyWage: wage,
      shortMinutes,
      shortBlocks,
      shortDeduction,
      overtimeMinutes: overtimeBlocks * BLOCK_MINUTES,
      overtimePay,
      normalPay,
      totalPay: Math.max(0, normalPay - shortDeduction + overtimePay)
    };
  }

  // Rekap gaji untuk rentang tanggal bebas. `details` = hasil calculatePay semua hari selesai dalam rentang.
  // `months` = bulan yang SELURUHNYA tercakup rentang: [{ details (hari selesai bulan itu), adjustment }].
  // Gaji pokok dan lembur dihitung dari seluruh rentang; bonus, bon, tabungan tambahan, dan tabungan wajib
  // (yang sifatnya bulanan) hanya ikut dihitung untuk bulan yang tercakup penuh.
  function rangePay(details, months = [], mandatorySavings = 0) {
    const attendance = monthlyPay(details, null, 0);
    let bonus = 0, bon = 0, mandatory = 0, extra = 0;
    for (const m of months) {
      const p = monthlyPay(m.details || [], m.adjustment, mandatorySavings);
      bonus += p.bonus; bon += p.bon; mandatory += p.mandatorySavings; extra += p.extraSavings;
    }
    return { basePay: attendance.basePay, overtimePay: attendance.overtimePay, bonus, bon,
             mandatorySavings: mandatory, extraSavings: extra, savings: mandatory + extra,
             total: attendance.basePay + attendance.overtimePay + bonus - bon - mandatory - extra };
  }

  const api = { DEFAULT_SETTINGS, BLOCK_MINUTES, timeToMinutes, validateSettings, validateHourlyWage, validateRole, validateAdjustment, netPay, monthlyPay, rangePay, calculatePay };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.HadirCalc = api;
})(typeof self !== 'undefined' ? self : this);
