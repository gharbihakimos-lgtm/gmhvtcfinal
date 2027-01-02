import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

/// Returns base map layers for GMH VTC Driver.
/// Priority:
///   1. Google Map Tiles API (when `GOOGLE_MAPS_API_KEY` is provided & healthy)
///   2. CARTO raster tiles (when `CARTO_BASEMAP_API_KEY` is provided)
///   3. OpenStreetMap fallback
List<Widget> buildGmhMapLayers({
  required bool isDark,
  required String packageName,
}) {
  return [
    _GmhBaseMapLayer(isDark: isDark, packageName: packageName),
  ];
}

class _GoogleTileSession {
  final String token;
  final DateTime expiresAt;
  const _GoogleTileSession(this.token, this.expiresAt);
  bool get isValid => DateTime.now().isBefore(expiresAt);
}

class _GoogleMapTilesClient {
  static final Map<String, _GoogleTileSession> _sessions = {};
  static bool _permanentlyFailedForSession = false;

  static const String _googleApiKey =
      String.fromEnvironment('GOOGLE_MAPS_API_KEY');

  static bool get isConfigured =>
      _googleApiKey.isNotEmpty && !_permanentlyFailedForSession;

  static String get apiKey => _googleApiKey;

  static void markFailed() {
    _permanentlyFailedForSession = true;
    _sessions.clear();
  }

  static Future<String?> getSessionToken({required bool isDark}) async {
    if (!isConfigured) return null;
    final cacheKey = isDark ? 'dark' : 'light';
    final existing = _sessions[cacheKey];
    if (existing != null && existing.isValid) return existing.token;

    try {
      final body = <String, dynamic>{
        'mapType': 'roadmap',
        'language': 'fr-FR',
        'region': 'FR',
        if (isDark)
          'styles': [
            {
              'elementType': 'geometry',
              'stylers': [
                {'color': '#1d222b'}
              ],
            },
            {
              'elementType': 'labels.text.fill',
              'stylers': [
                {'color': '#9fb0c3'}
              ],
            },
            {
              'elementType': 'labels.text.stroke',
              'stylers': [
                {'color': '#1d222b'}
              ],
            },
            {
              'featureType': 'road',
              'elementType': 'geometry',
              'stylers': [
                {'color': '#2f3745'}
              ],
            },
            {
              'featureType': 'water',
              'elementType': 'geometry',
              'stylers': [
                {'color': '#111822'}
              ],
            },
          ],
      };

      final response = await http
          .post(
            Uri.parse(
              'https://tile.googleapis.com/v1/createSession?key=$_googleApiKey',
            ),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) {
        if (response.statusCode == 401 ||
            response.statusCode == 403 ||
            response.statusCode == 429) {
          markFailed();
        }
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final token = data['session'] as String?;
      if (token == null || token.isEmpty) return null;

      final expiryRaw = int.tryParse('${data['expiry'] ?? ''}');
      final expiresAt = expiryRaw != null
          ? DateTime.fromMillisecondsSinceEpoch(expiryRaw * 1000)
              .subtract(const Duration(minutes: 5))
          : DateTime.now().add(const Duration(hours: 12));

      _sessions[cacheKey] = _GoogleTileSession(token, expiresAt);
      return token;
    } catch (_) {
      return null;
    }
  }
}

class _GmhBaseMapLayer extends StatefulWidget {
  final bool isDark;
  final String packageName;

  const _GmhBaseMapLayer({
    required this.isDark,
    required this.packageName,
  });

  @override
  State<_GmhBaseMapLayer> createState() => _GmhBaseMapLayerState();
}

class _GmhBaseMapLayerState extends State<_GmhBaseMapLayer> {
  String? _googleSessionToken;
  bool _useFallback = false;
  int _tileErrorCount = 0;

  @override
  void initState() {
    super.initState();
    _initGoogleSession();
  }

  @override
  void didUpdateWidget(covariant _GmhBaseMapLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDark != widget.isDark && !_useFallback) {
      _initGoogleSession();
    }
  }

  Future<void> _initGoogleSession() async {
    if (!_GoogleMapTilesClient.isConfigured) {
      if (mounted) setState(() => _useFallback = true);
      return;
    }
    final token =
        await _GoogleMapTilesClient.getSessionToken(isDark: widget.isDark);
    if (!mounted) return;
    if (token == null) {
      setState(() {
        _googleSessionToken = null;
        _useFallback = true;
      });
    } else {
      setState(() {
        _googleSessionToken = token;
        _useFallback = false;
        _tileErrorCount = 0;
      });
    }
  }

  void _onGoogleTileError(dynamic tile, Object error, StackTrace? stack) {
    _tileErrorCount++;
    if (_tileErrorCount >= 3 && !_useFallback && mounted) {
      _GoogleMapTilesClient.markFailed();
      setState(() {
        _useFallback = true;
        _googleSessionToken = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const cartoApiKey = String.fromEnvironment('CARTO_BASEMAP_API_KEY');
    final useGoogle = !_useFallback &&
        _googleSessionToken != null &&
        _GoogleMapTilesClient.isConfigured;

    final String tileUrl;
    final String attribution;
    if (useGoogle) {
      tileUrl =
          'https://tile.googleapis.com/v1/2dtiles/{z}/{x}/{y}?session=$_googleSessionToken&key=${_GoogleMapTilesClient.apiKey}';
      attribution = '© Google Maps';
    } else {
      final style = widget.isDark ? 'dark_all' : 'light_all';
      tileUrl = cartoApiKey.isEmpty
          ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
          : 'https://basemaps.cartocdn.com/rastertiles/$style/{z}/{x}/{y}.png?key=$cartoApiKey';
      attribution = cartoApiKey.isEmpty
          ? '© OpenStreetMap contributors'
          : '© OpenStreetMap contributors · © CARTO';
    }

    return Stack(
      children: [
        TileLayer(
          key: ValueKey(useGoogle ? 'google_${widget.isDark}' : 'fallback_${widget.isDark}'),
          urlTemplate: tileUrl,
          userAgentPackageName: widget.packageName,
          errorTileCallback: useGoogle ? _onGoogleTileError : null,
        ),
        RichAttributionWidget(
          attributions: [TextSourceAttribution(attribution)],
        ),
      ],
    );
  }
}
