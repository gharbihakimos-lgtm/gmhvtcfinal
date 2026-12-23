import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../models/route_info.dart';

class RoutingService {
  static const String _baseUrl = 'https://router.project-osrm.org';

  /// Calculates a driving route between [start] and [end] using OSRM.
  /// Returns null if the route cannot be calculated.
  static Future<RouteInfo?> getRoute(LatLng start, LatLng end) async {
    return getRouteWithWaypoints([start, end]);
  }

  /// Calculates a driving route passing sequentially through [points] using OSRM.
  /// Returns null if the route cannot be calculated.
  static Future<RouteInfo?> getRouteWithWaypoints(List<LatLng> points) async {
    if (points.length < 2) return null;
    try {
      final coordsString = points
          .map((p) => '${p.longitude},${p.latitude}')
          .join(';');

      final url = Uri.parse(
        '$_baseUrl/route/v1/driving/$coordsString?overview=full&geometries=geojson',
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['routes'] == null || (data['routes'] as List).isEmpty) {
          return null;
        }

        final route = data['routes'][0];
        final coords = route['geometry']['coordinates'] as List;

        final pointsList = coords
            .map<LatLng>(
              (c) => LatLng(
                (c[1] as num).toDouble(),
                (c[0] as num).toDouble(),
              ),
            )
            .toList();

        final distanceKm = (route['distance'] as num).toDouble() / 1000;
        final durationMin = (route['duration'] as num).toDouble() / 60;

        return RouteInfo(
          points: pointsList,
          distanceKm: distanceKm,
          durationMinutes: durationMin,
        );
      }
    } catch (_) {
      // Network error or invalid response — return null
    }

    return null;
  }
}
