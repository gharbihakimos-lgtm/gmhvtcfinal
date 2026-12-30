class AddressUtils {
  static final RegExp _houseNumberRe = RegExp(
    r'^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?$',
    caseSensitive: false,
  );
  static final RegExp _zipOnlyRe = RegExp(r'^\d{5}$');
  static final RegExp _zipCityRe = RegExp(r'^(\d{5})\s+(.+)$');
  static final RegExp _streetTypeRe = RegExp(
    r'^(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b',
    caseSensitive: false,
  );
  static final RegExp _leadingHouseAndStreetRe = RegExp(
    r'^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?\s+(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b',
    caseSensitive: false,
  );

  /// Formats structured Nominatim `address` details as:
  /// `<numéro> <type et nom de rue>, <code postal> <ville>`.
  static String formatNominatimComponents(
    Map<String, dynamic>? addr, {
    String? fallbackName,
    String? displayName,
  }) {
    if (addr != null && addr.isNotEmpty) {
      String pick(List<String> keys) {
        for (final key in keys) {
          final val = addr[key];
          if (val is String && val.trim().isNotEmpty) {
            return val.trim();
          }
        }
        return '';
      }

      final houseNumber = pick(['house_number']);
      final road = pick([
        'road',
        'pedestrian',
        'residential',
        'street',
        'footway',
        'cycleway',
        'path',
        'square',
        'place',
      ]);
      final postcode = pick(['postcode']);
      final city = pick([
        'city',
        'town',
        'village',
        'municipality',
        'city_district',
        'suburb',
      ]);

      final streetPart = [houseNumber, road]
          .where((part) => part.isNotEmpty)
          .join(' ')
          .trim();
      final cityPart = [postcode, city]
          .where((part) => part.isNotEmpty)
          .join(' ')
          .trim();

      if (streetPart.isNotEmpty && cityPart.isNotEmpty) {
        return '$streetPart, $cityPart';
      }
      if (streetPart.isNotEmpty) {
        return streetPart;
      }

      final poiName = (fallbackName != null && fallbackName.trim().isNotEmpty)
          ? fallbackName.trim()
          : (displayName != null && displayName.trim().isNotEmpty
              ? displayName.split(',').first.trim()
              : '');
      if (poiName.isNotEmpty && cityPart.isNotEmpty) {
        return '$poiName, $cityPart';
      }
      if (poiName.isNotEmpty) return poiName;
      if (cityPart.isNotEmpty) return cityPart;
    }

    return formatAddress(displayName ?? fallbackName);
  }

  /// Formats an address string (including legacy Nominatim `display_name`) as:
  /// `<numéro> <type et nom de rue>, <code postal> <ville>`.
  static String formatAddress(String? address) {
    if (address == null || address.trim().isEmpty) return 'Adresse inconnue';
    final raw = address.trim();

    final parts = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    while (parts.isNotEmpty && parts.last.toLowerCase() == 'france') {
      parts.removeLast();
    }

    if (parts.isEmpty) return raw;
    if (parts.length == 1) return parts[0];

    // Already clean: "12 Rue de la Paix, 35000 Rennes"
    if (parts.length == 2 && _zipCityRe.hasMatch(parts[1])) {
      return '${parts[0]}, ${parts[1]}';
    }

    // Extract postal code and city
    String zip = '';
    String city = '';
    int zipIndex = -1;

    for (int i = parts.length - 1; i >= 0; i--) {
      if (_zipOnlyRe.hasMatch(parts[i])) {
        zip = parts[i];
        zipIndex = i;
        break;
      }
      final embedded = _zipCityRe.firstMatch(parts[i]);
      if (embedded != null) {
        zip = embedded.group(1)!;
        city = embedded.group(2)!.trim();
        zipIndex = i;
        break;
      }
    }

    // Build street segment (prefer "<numéro> <type et nom de rue>")
    String street = '';
    int streetEndIndex = 1;

    if (parts.length >= 2 && _houseNumberRe.hasMatch(parts[0])) {
      street = '${parts[0]} ${parts[1]}';
      streetEndIndex = 2;
    } else if (parts.length >= 3 &&
        _houseNumberRe.hasMatch(parts[1]) &&
        _streetTypeRe.hasMatch(parts[2])) {
      street = '${parts[1]} ${parts[2]}';
      streetEndIndex = 3;
    } else if (parts.length >= 2 &&
        !_streetTypeRe.hasMatch(parts[0]) &&
        !_leadingHouseAndStreetRe.hasMatch(parts[0]) &&
        (_streetTypeRe.hasMatch(parts[1]) ||
            _leadingHouseAndStreetRe.hasMatch(parts[1]))) {
      street = parts[1];
      streetEndIndex = 2;
    } else {
      street = parts[0];
      streetEndIndex = 1;
    }

    if (zip.isNotEmpty && city.isEmpty) {
      if (zipIndex >= 4 &&
          parts[zipIndex - 1].toLowerCase().contains('france')) {
        city = parts[zipIndex - 4];
        if (city.toLowerCase().contains('arrondissement') &&
            zipIndex >= 3 &&
            parts[zipIndex - 3].isNotEmpty) {
          city = parts[zipIndex - 3];
        }
      } else if (zipIndex >= 1 &&
          parts[zipIndex - 1].toLowerCase().contains('france') &&
          zipIndex > streetEndIndex) {
        for (int i = zipIndex - 2; i >= streetEndIndex; i--) {
          if (parts[i].isNotEmpty) {
            city = parts[i];
            break;
          }
        }
      } else if (zipIndex > streetEndIndex) {
        city = parts[zipIndex - 1];
      }
    }

    // Avoid duplicating street if street == city
    if (city.isNotEmpty && city.toLowerCase() == street.toLowerCase()) {
      city = '';
    }

    final cityPart = [zip, city].where((p) => p.isNotEmpty).join(' ').trim();
    if (cityPart.isNotEmpty) {
      return '$street, $cityPart';
    }

    return parts.length <= 2 ? parts.join(', ') : street;
  }
}
