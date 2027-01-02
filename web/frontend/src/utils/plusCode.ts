const ALPHABET = '23456789CFGHJMPQRVWX';
const PAIR_RESOLUTIONS = [20, 1, 0.05, 0.0025, 0.000125];
const SEPARATOR_POS = 8;

/** Minimal zero-dependency Open Location Code (Plus Code) encoder (10 chars, ~14m x 14m). */
export function encodePlusCode(lat: number, lon: number, codeLength = 10): string {
  let clampedLat = Math.max(-90, Math.min(90, lat));
  if (clampedLat === 90) clampedLat -= 0.000125 / 2;
  const normLon = ((((lon + 180) % 360) + 360) % 360) - 180;

  let adjLat = clampedLat + 90;
  let adjLon = normLon + 180;
  let out = '';

  const pairs = Math.max(1, Math.min(5, Math.floor(codeLength / 2)));
  for (let i = 0; i < pairs; i++) {
    const res = PAIR_RESOLUTIONS[i];
    const latDigit = Math.min(19, Math.max(0, Math.floor(adjLat / res)));
    const lonDigit = Math.min(19, Math.max(0, Math.floor(adjLon / res)));
    adjLat -= latDigit * res;
    adjLon -= lonDigit * res;
    out += ALPHABET[latDigit] + ALPHABET[lonDigit];
    if (out.length === SEPARATOR_POS) out += '+';
  }
  while (out.length < SEPARATOR_POS) out += '0';
  if (!out.includes('+')) out += '+';
  return out;
}
