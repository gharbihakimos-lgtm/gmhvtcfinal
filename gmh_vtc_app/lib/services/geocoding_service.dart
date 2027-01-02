import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/place.dart';
import '../utils/address_utils.dart';

class GeocodingService {
  static const String _nominatimBaseUrl = 'https://nominatim.openstreetmap.org';
  static const String _googleApiKey =
      String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static String? _currentSessionToken;
  static bool _googlePlacesDisabled = false;

  static Map<String, String> get _headers => kIsWeb
      ? const {'Accept': 'application/json'}
      : const {
          'User-Agent': 'GMH-VTC-App/1.0',
          'Accept': 'application/json',
        };

  /// Active Google Places session token (groups all keystrokes + final detail
  /// lookup into a single billable session).
  static String get _sessionToken {
    return _currentSessionToken ??= _generateSessionToken();
  }

  /// Call this after the user selects an address or cancels a search.
  static void resetSessionToken() {
    _currentSessionToken = null;
  }

  static String _generateSessionToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Searches for places matching [query].
  /// Uses Google Places Autocomplete (with sessionToken) when
  /// `GOOGLE_MAPS_API_KEY` is configured and healthy; otherwise falls back to
  /// Nominatim (OpenStreetMap).
  static Future<List<Place>> searchAddress(String query) async {
    if (query.length < 3) return [];

    if (_googleApiKey.isNotEmpty && !_googlePlacesDisabled) {
      final googleResults = await _searchGooglePlaces(query);
      if (googleResults != null) return googleResults;
    }

    return _searchNominatim(query);
  }

  static Future<List<Place>?> _searchGooglePlaces(String query) async {
    try {
      final url =
          Uri.parse('https://places.googleapis.com/v1/places:autocomplete');
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': _googleApiKey,
              'X-Goog-FieldMask':
                  'suggestions.placePrediction.placeId,suggestions.placePrediction.text,suggestions.placePrediction.structuredFormat',
            },
            body: jsonEncode({
              'input': query,
              'languageCode': 'fr',
              'regionCode': 'FR',
              'includedRegionCodes': ['fr'],
              'sessionToken': _sessionToken,
              'locationBias': {
                'circle': {
                  'center': {'latitude': 48.1173, 'longitude': -1.6778},
                  'radius': 50000.0,
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        if (response.statusCode == 401 ||
            response.statusCode == 403 ||
            response.statusCode == 429) {
          _googlePlacesDisabled = true;
        }
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final suggestions = (data['suggestions'] as List<dynamic>?) ?? [];
      final places = <Place>[];
      for (final item in suggestions.take(8)) {
        final pred = item is Map ? item['placePrediction'] as Map? : null;
        if (pred == null) continue;
        final placeId = pred['placeId']?.toString();
        final text = pred['text'] is Map
            ? pred['text']['text']?.toString() ?? ''
            : '';
        if (placeId == null || text.isEmpty) continue;
        // Return lazy suggestion — Place Details is fetched ONCE on selection
        // so the entire search session counts as a single billable session.
        places.add(Place(
          displayName: text,
          address: text,
          lat: 0,
          lng: 0,
          googlePlaceId: placeId,
        ));
      }
      return places;
    } catch (_) {
      return null;
    }
  }

  /// Resolves coordinates for a lazy Google Places suggestion using the active
  /// sessionToken, then resets the token so the next search starts fresh.
  static Future<Place?> resolvePlace(Place place) async {
    if (!place.needsResolution) {
      resetSessionToken();
      return place;
    }
    final resolved =
        await _fetchGooglePlaceDetails(place.googlePlaceId!, place.displayName);
    resetSessionToken();
    return resolved;
  }

  static Future<Place?> _fetchGooglePlaceDetails(
      String placeId, String fallbackName) async {
    try {
      final url = Uri.parse(
        'https://places.googleapis.com/v1/places/$placeId'
        '?sessionToken=$_sessionToken',
      );
      final response = await http
          .get(
            url,
            headers: {
              'X-Goog-Api-Key': _googleApiKey,
              'X-Goog-FieldMask': 'id,formattedAddress,location,displayName',
            },
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final loc = data['location'] as Map<String, dynamic>?;
      if (loc == null) return null;
      final lat = (loc['latitude'] as num?)?.toDouble();
      final lng = (loc['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      final display = data['formattedAddress']?.toString() ?? fallbackName;
      return Place(displayName: display, address: display, lat: lat, lng: lng);
    } catch (_) {
      return null;
    }
  }

  static Future<List<Place>> _searchNominatim(String query) async {
    try {
      final url = Uri.parse(
        '$_nominatimBaseUrl/search'
        '?q=${Uri.encodeComponent(query)}'
        '&format=json'
        '&addressdetails=1'
        '&limit=8'
        '&countrycodes=fr',
      );

      final response = await http.get(url, headers: _headers);

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        return data.map((json) => Place.fromNominatim(json)).toList();
      }
    } catch (_) {
      // Network error — return empty
    }

    return [];
  }

  /// Reverse-geocodes [lat], [lng] to a French postal address:
  /// `<numéro> <type et nom de rue>, <code postal> <ville>`.
  static Future<String?> reverseGeocode(double lat, double lng) async {
    try {
      final url = Uri.parse(
        '$_nominatimBaseUrl/reverse?lat=$lat&lon=$lng&format=json&addressdetails=1',
      );

      final response = await http.get(url, headers: _headers);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final addr = data['address'] is Map
            ? Map<String, dynamic>.from(data['address'] as Map)
            : null;
        return AddressUtils.formatNominatimComponents(
          addr,
          fallbackName: data['name'] as String?,
          displayName: data['display_name'] as String?,
        );
      }
    } catch (_) {
      // Network error — return null
    }

    return null;
  }
}
