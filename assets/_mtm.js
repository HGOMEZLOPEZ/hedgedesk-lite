// ============================================================
// HedgeDesk Lite · Motor de valoración (funciones puras)
// Espejo exacto de hedge.fn_resultado_intrinseco (migración 004) y de la
// partición NIIF 9 de hedge.fn_particion_niif9 (migración 012), que usa el trigger.
// El trigger verifica cada guardado contra SQL: si cambias algo aquí,
// cámbialo allá y corre tests/mtm.test.html y supabase/checks/05.
//
// Aritmética decimal exacta con BigInt (nunca float), igual que NUMERIC.
// Redondeo canónico, mitad lejos de cero como round() de Postgres:
//   agrícola: mtm_usd = round2(delta × factor_a_usd × cantidad × ratio/100); mtm_cop = round2(mtm_usd × trm)
//   divisa:   mtm_cop = round2(delta × cantidad × ratio/100);                mtm_usd = round2(mtm_cop / trm)
// Lite = valor intrínseco, sin valor tiempo. Pro enchufa Black-Scholes
// detrás de la misma interfaz valorar(posicion, mercado).
// ============================================================

export const METODO_CALCULO = 'intrinseco';
export const VERSION_MOTOR = 'lite-intrinseco-2';
// Regla de partición ORI / resultados que fija el trigger en valoracion_mtm.regla_particion.
// 'nic39-banda' = regla anterior (dentro de banda todo a ORI); solo la llevan valoraciones viejas.
export const REGLA_PARTICION = 'niif9-lower-of';
export const TIPOS_NIIF9 = {
  flujo_efectivo: 'Flujo de efectivo',
  valor_razonable: 'Valor razonable',
  no_designada: 'No designada',
};

export const INSTRUMENTOS = ['futuro', 'forward', 'swap', 'fx_forward', 'opcion_call', 'opcion_put', 'collar'];

// ------------------------------------------------------------
// Decimal exacto: { n: BigInt, s: escala }  →  valor = n / 10^s
// ------------------------------------------------------------
const DIEZ = (k) => 10n ** BigInt(k);

export function dec(x, campo = 'valor') {
  if (x !== null && typeof x === 'object' && typeof x.n === 'bigint') return x;
  if (x === null || x === undefined || x === '') {
    throw new Error(`Falta ${campo}.`);
  }
  let t;
  if (typeof x === 'number') {
    if (!Number.isFinite(x)) throw new Error(`${campo} no es un número válido (${x}).`);
    t = String(x);
    if (/e/i.test(t)) t = x.toFixed(20);
  } else {
    t = String(x).trim();
  }
  const m = /^([+-]?)(\d*)(?:\.(\d*))?$/.exec(t);
  if (!m || (m[2] === '' && (m[3] ?? '') === '')) {
    throw new Error(`${campo} no es un número válido ("${x}"). Usa punto como separador decimal.`);
  }
  const frac = (m[3] ?? '').replace(/0+$/, '');
  const n = BigInt((m[2] || '0') + frac) * (m[1] === '-' ? -1n : 1n);
  return { n, s: frac.length };
}

function alinear(a, b) {
  const s = Math.max(a.s, b.s);
  return [a.n * DIEZ(s - a.s), b.n * DIEZ(s - b.s), s];
}
export const sumar = (a, b) => { const [x, y, s] = alinear(dec(a), dec(b)); return { n: x + y, s }; };
export const restar = (a, b) => { const [x, y, s] = alinear(dec(a), dec(b)); return { n: x - y, s }; };
export const multiplicar = (a, b) => { a = dec(a); b = dec(b); return { n: a.n * b.n, s: a.s + b.s }; };
export const comparar = (a, b) => { const [x, y] = alinear(dec(a), dec(b)); return x < y ? -1 : x > y ? 1 : 0; };
export const maxCero = (a) => (dec(a).n < 0n ? { n: 0n, s: 0 } : dec(a));
const negar = (a) => ({ n: -dec(a).n, s: dec(a).s });
const dividirEntre100 = (a) => ({ n: dec(a).n, s: dec(a).s + 2 });

// Cociente entero redondeado mitad lejos de cero
function divRedondeo(num, den) {
  const q = num / den;
  const r = num % den;
  const absR = r < 0n ? -r : r;
  const absD = den < 0n ? -den : den;
  if (absR * 2n >= absD) return q + ((num < 0n) !== (den < 0n) ? -1n : 1n);
  return q;
}

export function redondear(a, k = 2) {
  a = dec(a);
  if (a.s <= k) return { n: a.n * DIEZ(k - a.s), s: k };
  return { n: divRedondeo(a.n, DIEZ(a.s - k)), s: k };
}

// round(a / b, k) exacto sobre el racional
export function dividir(a, b, k = 2) {
  a = dec(a); b = dec(b);
  if (b.n === 0n) throw new Error('División por cero.');
  return { n: divRedondeo(a.n * DIEZ(b.s + k), b.n * DIEZ(a.s)), s: k };
}

// Texto: con escala fija si se pide; si no, sin ceros sobrantes
export function texto(a, escala = null) {
  a = dec(a);
  if (escala !== null) a = redondear(a, escala);
  const neg = a.n < 0n;
  let d = (neg ? -a.n : a.n).toString().padStart(a.s + 1, '0');
  let ent = a.s ? d.slice(0, -a.s) : d;
  let fr = a.s ? d.slice(-a.s) : '';
  if (escala === null) fr = fr.replace(/0+$/, '');
  const cero = /^0*$/.test(ent + fr);
  return (neg && !cero ? '-' : '') + ent + (fr ? '.' + fr : '');
}

export const iguales = (a, b) => comparar(a, b) === 0;

// ------------------------------------------------------------
// Delta en unidad de cotización, por instrumento (payoff intrínseco)
// ------------------------------------------------------------
function deltaCotizacion(tipo, posicion, strike, strike2, spot) {
  let d;
  switch (tipo) {
    case 'futuro':
    case 'forward':
    case 'swap':
    case 'fx_forward':
      d = restar(spot, strike);
      break;
    case 'opcion_call':
      d = maxCero(restar(spot, strike));
      break;
    case 'opcion_put':
      d = maxCero(restar(strike, spot));
      break;
    case 'collar':
      // Long = comprador: call comprada en strike_2, put vendida en strike
      if (strike2 === null) throw new Error('El collar necesita strike_2 (la call comprada).');
      d = restar(maxCero(restar(spot, strike2)), maxCero(restar(strike, spot)));
      break;
    default:
      throw new Error(`Tipo de instrumento desconocido: "${tipo}". Se esperaba uno de: ${INSTRUMENTOS.join(', ')}.`);
  }
  return posicion === 'Long' ? d : negar(d);
}

/**
 * Valora una posición con los precios del día (valor intrínseco).
 * @param {object} posicion  { tipo_instrumento, posicion: 'Long'|'Short', strike, strike_2?, cantidad, ratio_cobertura_pct }
 * @param {object} mercado   { spot, trm, tipo_commodity: 'agricola'|'divisa', factor_a_usd (null en divisa) }
 * @returns {{delta_cot: string, mtm_usd: string, mtm_cop: string, metodo_calculo: string, version_motor: string}}
 *          Valores como texto decimal exacto, listos para mostrar o guardar en NUMERIC.
 */
export function valorar(posicion, mercado) {
  if (!posicion || !mercado) throw new Error('valorar() necesita la posición y los precios de mercado.');
  if (posicion.posicion !== 'Long' && posicion.posicion !== 'Short') {
    throw new Error(`Posición "${posicion.posicion}" no válida: debe ser Long o Short.`);
  }
  const strike = dec(posicion.strike, 'el strike');
  const strike2 = posicion.strike_2 === null || posicion.strike_2 === undefined || posicion.strike_2 === ''
    ? null : dec(posicion.strike_2, 'el strike_2');
  const spot = dec(mercado.spot, 'el precio spot del día');
  const trm = dec(mercado.trm, 'la TRM del día');
  if (trm.n <= 0n) throw new Error('La TRM del día debe ser mayor que cero.');
  const qty = dividirEntre100(multiplicar(dec(posicion.cantidad, 'la cantidad'), dec(posicion.ratio_cobertura_pct, 'el ratio de cobertura')));

  const delta = deltaCotizacion(posicion.tipo_instrumento, posicion.posicion, strike, strike2, spot);

  let usd, cop;
  if (mercado.tipo_commodity === 'divisa') {
    cop = redondear(multiplicar(delta, qty), 2);
    usd = dividir(cop, trm, 2);
  } else if (mercado.tipo_commodity === 'agricola') {
    const factor = dec(mercado.factor_a_usd, 'el factor a USD del commodity');
    usd = redondear(multiplicar(multiplicar(delta, factor), qty), 2);
    cop = redondear(multiplicar(usd, trm), 2);
  } else {
    throw new Error(`Tipo de commodity "${mercado.tipo_commodity}" no válido: debe ser agricola o divisa.`);
  }

  return {
    delta_cot: texto(delta),
    mtm_usd: texto(usd, 2),
    mtm_cop: texto(cop, 2),
    metodo_calculo: METODO_CALCULO,
    version_motor: VERSION_MOTOR,
  };
}

/**
 * Partición NIIF 9 (espejo de hedge.fn_particion_niif9, migración 012).
 * efectividad_pct = |cambio acumulado del instrumento| / |cambio acumulado de la partida| × 100,
 * ambos desde la designación; debe ser > 0.
 *   flujo_efectivo ("lower of"): ef ≤ 100 → ori = mtm; ef > 100 → ori = round2(mtm × 100 / ef)
 *   valor_razonable, no_designada: ori = 0; todo el MTM va a resultados
 *   inefectivo_usd = mtm − ori (en valor razonable / no designada se rotula "a resultados")
 * La banda de hedge.config es solo alerta interna: en_rango no interviene en el cálculo.
 */
export function particionNiif9({ mtm_usd, efectividad_pct, tipo_cobertura_niif9, umbral_min, umbral_max }) {
  const mtm = redondear(dec(mtm_usd, 'el MTM en USD'), 2);
  const ef = dec(efectividad_pct, 'la efectividad');
  if (ef.n <= 0n) throw new Error('La efectividad debe ser mayor que cero: es el cambio acumulado del instrumento sobre el de la partida cubierta, en porcentaje.');
  if (!TIPOS_NIIF9[tipo_cobertura_niif9]) {
    throw new Error(`Tipo de cobertura NIIF 9 "${tipo_cobertura_niif9 ?? ''}" no válido: debe ser ${Object.keys(TIPOS_NIIF9).join(', ')}.`);
  }
  const enRango = comparar(ef, dec(umbral_min, 'el umbral mínimo')) >= 0
               && comparar(ef, dec(umbral_max, 'el umbral máximo')) <= 0;
  let ori;
  if (tipo_cobertura_niif9 !== 'flujo_efectivo') ori = { n: 0n, s: 2 };
  else if (comparar(ef, 100) <= 0) ori = mtm;
  else ori = dividir(multiplicar(mtm, 100), ef, 2);
  return {
    en_rango: enRango,
    ori_usd: texto(ori, 2),
    inefectivo_usd: texto(restar(mtm, ori), 2),
    regla_particion: REGLA_PARTICION,
  };
}
