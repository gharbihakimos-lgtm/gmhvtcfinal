import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/place.dart';
import '../utils/address_utils.dart';

class GeocodingService {
  static const String _baseUrl = 'https://nominatim.openstreetmap.org';
  static Map<String, String> get _headers => kIsWeb
      ? const {'Accept': 'application/json'}
      : const {
          'User-Agent': 'GMH-VTC-App/1.0',
          'Accept': 'application/json',
        };

  /// Searches for places matching [query] using Nominatim.
  /// Limited to France by default. Returns up to 8 results.
  static Future<List<Place>> searchAddress(String query) async {
    if (query.length < 3) return [];

    try {
      final url = Uri.parse(
        '$_baseUrl/search'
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
        '$_baseUrl/reverse?lat=$lat&lon=$lng&format=json&addressdetails=1',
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
