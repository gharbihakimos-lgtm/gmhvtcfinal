import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Shared base map layers. CARTO requires a key; use OSM tiles until one is
/// supplied at build time with CARTO_BASEMAP_API_KEY.
List<Widget> buildGmhMapLayers({
  required bool isDark,
  required String packageName,
}) {
  const apiKey = String.fromEnvironment('CARTO_BASEMAP_API_KEY');
  final style = isDark ? 'dark_all' : 'light_all';
  final tileUrl = apiKey.isEmpty
      ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
      : 'https://basemaps.cartocdn.com/rastertiles/$style/{z}/{x}/{y}.png?key=$apiKey';

  return [
    TileLayer(urlTemplate: tileUrl, userAgentPackageName: packageName),
    RichAttributionWidget(
      attributions: [
        TextSourceAttribution(
          apiKey.isEmpty
              ? '© OpenStreetMap contributors'
              : '© OpenStreetMap contributors · © CARTO',
        ),
      ],
    ),
  ];
}
