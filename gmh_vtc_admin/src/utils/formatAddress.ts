const HOUSE_NUMBER_RE = /^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?$/i;
const ZIP_ONLY_RE = /^\d{5}$/;
const ZIP_CITY_RE = /^(\d{5})\s+(.+)$/;
const STREET_TYPE_RE =
  /^(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b/i;
const LEADING_HOUSE_AND_STREET_RE =
  /^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?\s+(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b/i;

/**
 * Formats an address (including legacy Nominatim `display_name`) as:
 * `<numéro> <type et nom de rue>, <code postal> <ville>`.
 */
export function formatAddress(address?: string | null, fallback = '—'): string {
  if (!address || !address.trim()) return fallback;
  const raw = address.trim();

  const parts = raw
    .split(',')
    .map((e) => e.trim())
    .filter(Boolean);

  while (parts.length > 0 && parts[parts.length - 1].toLowerCase() === 'france') {
    parts.pop();
  }

  if (parts.length === 0) return raw;
  if (parts.length === 1) return parts[0];

  if (parts.length === 2 && ZIP_CITY_RE.test(parts[1])) {
    return `${parts[0]}, ${parts[1]}`;
  }

  let zip = '';
  let city = '';
  let zipIndex = -1;

  for (let i = parts.length - 1; i >= 0; i--) {
    if (ZIP_ONLY_RE.test(parts[i])) {
      zip = parts[i];
      zipIndex = i;
      break;
    }
    const embedded = parts[i].match(ZIP_CITY_RE);
    if (embedded) {
      zip = embedded[1];
      city = embedded[2].trim();
      zipIndex = i;
      break;
    }
  }

  let street = parts[0];
  let streetEndIndex = 1;

  if (parts.length >= 2 && HOUSE_NUMBER_RE.test(parts[0])) {
    street = `${parts[0]} ${parts[1]}`;
    streetEndIndex = 2;
  } else if (
    parts.length >= 3 &&
    HOUSE_NUMBER_RE.test(parts[1]) &&
    STREET_TYPE_RE.test(parts[2])
  ) {
    street = `${parts[1]} ${parts[2]}`;
    streetEndIndex = 3;
  } else if (
    parts.length >= 2 &&
    !STREET_TYPE_RE.test(parts[0]) &&
    !LEADING_HOUSE_AND_STREET_RE.test(parts[0]) &&
    (STREET_TYPE_RE.test(parts[1]) || LEADING_HOUSE_AND_STREET_RE.test(parts[1]))
  ) {
    street = parts[1];
    streetEndIndex = 2;
  }

  if (zip && !city) {
    if (zipIndex >= 4 && parts[zipIndex - 1].toLowerCase().includes('france')) {
      city = parts[zipIndex - 4];
      if (
        city.toLowerCase().includes('arrondissement') &&
        zipIndex >= 3 &&
        parts[zipIndex - 3]
      ) {
        city = parts[zipIndex - 3];
      }
    } else if (
      zipIndex >= 1 &&
      parts[zipIndex - 1].toLowerCase().includes('france') &&
      zipIndex > streetEndIndex
    ) {
      for (let i = zipIndex - 2; i >= streetEndIndex; i--) {
        if (parts[i]) {
          city = parts[i];
          break;
        }
      }
    } else if (zipIndex > streetEndIndex) {
      city = parts[zipIndex - 1];
    }
  }

  if (city && city.toLowerCase() === street.toLowerCase()) {
    city = '';
  }

  const cityPart = [zip, city].filter(Boolean).join(' ').trim();
  if (cityPart) {
    return `${street}, ${cityPart}`;
  }

  return parts.length <= 2 ? parts.join(', ') : street;
}
