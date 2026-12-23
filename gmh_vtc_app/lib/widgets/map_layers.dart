import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Use CARTO when configured, with OpenStreetMap as the fallback.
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
    TileLayer(
      urlTemplate: tileUrl,
      userAgentPackageName: packageName,
    ),
    RichAttributionWidget(
      attributions: [
        TextSourceAttribution(apiKey.isEmpty
            ? '© OpenStreetMap contributors'
            : '© OpenStreetMap contributors · © CARTO'),
      ],
    ),
  ];
}
