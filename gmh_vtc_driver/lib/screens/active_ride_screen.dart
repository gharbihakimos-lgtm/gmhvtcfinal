import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';
import '../widgets/swipe_to_confirm.dart';
import '../widgets/map_layers.dart';
import '../widgets/cancel_reason_dialog.dart';
import '../services/navigation_service.dart';
import '../services/location_service.dart';
import 'package:geolocator/geolocator.dart';

import '../services/database_service.dart';
import 'package:haptic_feedback/haptic_feedback.dart';
import '../utils/address_utils.dart';

import '../widgets/rating_dialog.dart';
import 'ride_chat_screen.dart';
import 'package:simple_pip_mode/simple_pip.dart';
import 'package:simple_pip_mode/pip_widget.dart';

enum ActiveRideState { approaching, arrived, inTransit }

class ActiveRideScreen extends StatefulWidget {
  final List<LatLng> approachRoute;
  final List<LatLng> transitRoute;
  final String rideId;
  final String clientId;
  final Map<String, dynamic> rideData;

  const ActiveRideScreen({
    super.key,
    required this.approachRoute,
    required this.transitRoute,
    required this.rideId,
    required this.clientId,
    required this.rideData,
  });

  @override
  State<ActiveRideScreen> createState() => _ActiveRideScreenState();
}

class _ActiveRideScreenState extends State<ActiveRideScreen> {
  final MapController _mapController = MapController();
  final MapController _pipMapController = MapController();
  bool _mapReady = false;
  bool _pipMapReady = false;
  ActiveRideState _rideState = ActiveRideState.approaching;
  bool _isExpanded = false;
  StreamSubscription<DocumentSnapshot>? _rideSub;
  Timer? _waitingTimer;
  int _waitingSeconds = 0;

  LatLng? _currentPosition;
  double _currentBearing = 0.0;
  StreamSubscription<Position>? _positionSub;
  bool _ownsLocationTracking = false;
  StreamSubscription<QuerySnapshot>? _messagesSub;
  bool _isFirstMessagesLoad = true;
  bool _hasUnreadMessages = false;

  String _instruction = 'Suivez l\'itinéraire';
  String _subText = 'Navigation vers le client...';
  IconData _navigationIcon = Icons.explore;
  String _distanceRemaining = 'Approche';
  double? _currentSpeed;
  final bool _isSpeeding = false;

  void _updatePosition(Position position) {
    if (!mounted) return;
    final current = LatLng(position.latitude, position.longitude);
    final target = _rideState == ActiveRideState.inTransit
        ? widget.transitRoute.last
        : widget.approachRoute.last;
    final meters = const Distance()
        .as(LengthUnit.Meter, current, target)
        .round();
    setState(() {
      _currentPosition = current;
      if (position.heading.isFinite && position.heading >= 0) {
        _currentBearing = position.heading * 3.141592653589793 / 180;
      }
      _currentSpeed = position.speed.isFinite && position.speed >= 0
          ? position.speed * 3.6
          : null;
      _distanceRemaining = meters >= 1000
          ? (meters / 1000).toStringAsFixed(1) + ' km'
          : meters.toString() + ' m';
      _instruction = _rideState == ActiveRideState.inTransit
          ? 'Vers la destination'
          : 'Vers le client';
      _subText = 'Distance à vol d’oiseau';
      _navigationIcon = _rideState == ActiveRideState.inTransit
          ? Icons.flag
          : Icons.location_on;
    });
    if (_mapReady) _mapController.move(current, _mapController.camera.zoom);
    if (_pipMapReady)
      _pipMapController.move(current, _pipMapController.camera.zoom);
    DatabaseService()
        .updateRideLocation(
          widget.rideId,
          position.latitude,
          position.longitude,
        )
        .catchError(
          (Object error) =>
              debugPrint('GPS upload failed: ' + error.toString()),
        );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mapReady) _fitRoute();
    });
    _startLocationUpdates();
    if (!kIsWeb) {
      try {
        SimplePip().setAutoPipMode(aspectRatio: const (9, 16));
      } catch (e) {
        // Picture in picture is unavailable on some devices.
      }
    }

    _rideSub = DatabaseService().getRideStream(widget.rideId).listen((doc) {
      if (!doc.exists) return;
      final data = doc.data() as Map<String, dynamic>;
      if (data['status'] == 'cancelled') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Le client a annulé la course.',
                style: TextStyle(color: Colors.white),
              ),
              backgroundColor: Colors.red,
            ),
          );
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      }
    });

    _messagesSub = DatabaseService().getRideMessages(widget.rideId).listen((
      snapshot,
    ) {
      if (_isFirstMessagesLoad) {
        _isFirstMessagesLoad = false;
        return;
      }
      if (!RideChatScreen.isChatOpen) {
        for (var change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final data = change.doc.data() as Map<String, dynamic>;
            final senderRole = data['senderRole'];
            if (senderRole != 'driver') {
              setState(() {
                _hasUnreadMessages = true;
              });
              _showNewMessageNotification(data['text'] ?? 'Nouveau message');
            }
          }
        }
      }
    });
  }

  Future<void> _startLocationUpdates() async {
    final service = LocationService();
    try {
      if (!service.isTracking) {
        if (!await service.checkAndRequestPermissions() || !mounted) return;
        await service.startTracking();
        _ownsLocationTracking = true;
      }
      if (!mounted) {
        if (_ownsLocationTracking) service.stopTracking();
        return;
      }
      _positionSub = service.locationStream.listen(_updatePosition);
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (mounted) _updatePosition(position);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Position GPS indisponible. Vérifiez la localisation.',
            ),
          ),
        );
      }
    }
  }

  void _showNewMessageNotification(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.chat_bubble, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Nouveau message',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(bottom: 20, left: 16, right: 16),
        action: SnackBarAction(
          label: 'OUVRIR',
          textColor: Colors.white,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RideChatScreen(
                  rideId: widget.rideId,
                  senderRole: 'driver',
                  senderName: 'Moi',
                  recipientName: widget.rideData['clientName'] ?? 'Client',
                ),
              ),
            );
          },
        ),
        backgroundColor: context.primary,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  void dispose() {
    _waitingTimer?.cancel();
    _rideSub?.cancel();
    _positionSub?.cancel();
    if (_ownsLocationTracking) LocationService().stopTracking();
    _messagesSub?.cancel();
    super.dispose();
  }

  void _fitRoute() {
    if (!_mapReady) return;
    final isApproaching =
        _rideState == ActiveRideState.approaching ||
        _rideState == ActiveRideState.arrived;
    final currentPath = isApproaching
        ? widget.approachRoute
        : widget.transitRoute;

    if (currentPath.isEmpty) return;
    if (currentPath.length == 1) {
      _mapController.move(currentPath.first, 16);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: currentPath,
        padding: const EdgeInsets.only(
          top: 150,
          bottom: 450,
          left: 50,
          right: 50,
        ),
      ),
    );
  }

  void _onJeSuisArrive() {
    setState(() {
      _rideState = ActiveRideState.arrived;
      _waitingSeconds = 0;
    });
    // Update Firestore
    DatabaseService().updateRideStatus(widget.rideId, 'arrived');

    _waitingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _waitingSeconds++;
      });
    });
  }

  Future<void> _onActionButtonPressed() async {
    if (_rideState == ActiveRideState.approaching ||
        _rideState == ActiveRideState.arrived) {
      bool requirePinCode = false;
      try {
        final settingsDoc = await FirebaseFirestore.instance
            .collection('settings')
            .doc('global')
            .get();
        if (settingsDoc.exists) {
          requirePinCode = settingsDoc.data()?['requirePinCode'] ?? false;
        }
      } catch (e) {
        debugPrint('Failed to fetch PIN setting: $e');
      }

      final otpCode = widget.rideData['otpCode'];
      if (requirePinCode && otpCode != null) {
        final enteredOtp = await _showOtpDialog();
        if (enteredOtp != otpCode) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Code PIN incorrect ou annulé'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
      }

      Haptics.vibrate(HapticsType.success);
      _waitingTimer?.cancel();
      // Driver starts the transit
      setState(() {
        _rideState = ActiveRideState.inTransit;
        _instruction = 'Vers la destination';
        _subText = 'Distance à vol d’oiseau';
        _navigationIcon = Icons.flag;
      });
      _fitRoute();
      await DatabaseService().updateRideStatus(widget.rideId, 'in_progress');
    } else {
      // Ride completed
      try {
        await DatabaseService().completeRide(widget.rideId, _waitingSeconds);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Impossible de terminer la course : $e')),
          );
        }
        return;
      }

      _positionSub?.cancel();
      if (!mounted) return;
      // Skip receipt and go directly to rating dialog
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        isDismissible: false,
        enableDrag: false,
        builder: (ratingCtx) => RatingDialog(
          rideId: widget.rideId,
          role: 'driver',
          onSubmitted: () {
            Navigator.pop(ratingCtx); // Close dialog
            Navigator.of(context).popUntil((route) => route.isFirst);
          },
        ),
      );
    }
  }

  Widget _buildMap(
    BuildContext context,
    bool isApproaching,
    List<LatLng> approachRoute,
    List<LatLng> transitRoute, {
    bool isPip = false,
  }) {
    return FlutterMap(
      mapController: isPip ? _pipMapController : _mapController,
      options: MapOptions(
        initialCenter: _currentPosition ?? widget.approachRoute.first,
        initialZoom: 16,
        onMapReady: () {
          if (isPip) {
            _pipMapReady = true;
          } else {
            _mapReady = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _fitRoute();
            });
          }
        },
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
      ),
      children: [
        ...buildGmhMapLayers(
          isDark: context.isDark,
          packageName: 'fr.gmhvtc.driver',
        ),

        PolylineLayer(
          polylines: [
            if (isApproaching && approachRoute.length > 1) ...[
              Polyline(
                points: approachRoute,
                strokeWidth: 8,
                color: context.isDark ? Colors.black54 : Colors.black26,
              ),
              Polyline(
                points: approachRoute,
                strokeWidth: 5,
                color: context.info, // Blue for approach
              ),
            ] else if (!isApproaching && transitRoute.length > 1) ...[
              Polyline(
                points: transitRoute,
                strokeWidth: 8,
                color: context.isDark ? Colors.black54 : Colors.black26,
              ),
              Polyline(
                points: transitRoute,
                strokeWidth: 5,
                color: context.primary, // Gold for transit
              ),
            ],
          ],
        ),

        MarkerLayer(
          markers: [
            // Driver marker
            if (_currentPosition != null)
              Marker(
                point: _currentPosition!,
                width: 56,
                height: 56,
                child: Container(
                  decoration: BoxDecoration(
                    color: context.surface,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isApproaching ? context.info : context.primary,
                      width: 4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(50),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Transform.rotate(
                    angle: _currentBearing,
                    child: Icon(
                      Icons.navigation,
                      color: isApproaching ? context.info : context.primary,
                      size: 28,
                    ),
                  ),
                ),
              ),

            // Pickup Marker (only when approaching)
            if (isApproaching && widget.approachRoute.isNotEmpty)
              Marker(
                point: widget.approachRoute.last,
                width: 24,
                height: 24,
                child: Container(
                  decoration: BoxDecoration(
                    color: context.online,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: context.online.withAlpha(100),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                ),
              ),

            // Dropoff Marker
            if (!isApproaching && widget.transitRoute.isNotEmpty)
              Marker(
                point: widget.transitRoute.last,
                width: 32,
                height: 32,
                child: Container(
                  decoration: BoxDecoration(
                    color: context.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.surface, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: context.primary.withAlpha(100),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Icon(Icons.flag, color: context.surface, size: 18),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<String?> _showOtpDialog() {
    String pin = '';
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: context.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Code PIN Client',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: context.textPrimary,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Demandez au client son code à 4 chiffres pour démarrer la course.',
                    style: TextStyle(color: context.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      letterSpacing: 8,
                      fontWeight: FontWeight.bold,
                      color: context.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: '----',
                      counterText: '',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {
                        pin = val;
                      });
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, null),
                  child: const Text(
                    'Annuler',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.primary,
                  ),
                  onPressed: pin.length == 4
                      ? () => Navigator.pop(context, pin)
                      : null,
                  child: Text('Valider', style: TextStyle(color: context.bg)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isApproaching =
        _rideState == ActiveRideState.approaching ||
        _rideState == ActiveRideState.arrived;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final topPadding = MediaQuery.of(context).padding.top;

    // Safe routing lists
    final approachRoute = widget.approachRoute;
    final transitRoute = widget.transitRoute;

    return PipWidget(
      pipChild: Scaffold(
        backgroundColor: context.bg,
        body: _buildMap(
          context,
          isApproaching,
          approachRoute,
          transitRoute,
          isPip: true,
        ),
      ),
      child: Scaffold(
        backgroundColor: context.bg,
        body: Stack(
          children: [
            // ═══════ MAP ═══════
            _buildMap(context, isApproaching, approachRoute, transitRoute),

            // ═══════ TOP NAVIGATION INSTRUCTIONS ═══════
            // (Map moved to _buildMap)
            Positioned(
              top: topPadding + 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: context.surface.withAlpha(context.isDark ? 240 : 255),
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(
                    color: _isSpeeding
                        ? Colors.red.withAlpha(120)
                        : context.divider,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(30),
                      blurRadius: 30,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _isSpeeding
                            ? Colors.red.withAlpha(30)
                            : isApproaching
                            ? context.info.withAlpha(30)
                            : context.primary.withAlpha(30),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _navigationIcon,
                        color: _isSpeeding
                            ? Colors.red
                            : isApproaching
                            ? context.info
                            : context.primary,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _instruction,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                            ),
                          ),
                          Text(
                            _subText,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        final target = isApproaching
                            ? widget.approachRoute.last
                            : widget.transitRoute.last;
                        NavigationService.openNavigationMenu(
                          context,
                          target.latitude,
                          target.longitude,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.blue.withAlpha(20),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.blue.withAlpha(50)),
                        ),
                        child: const Icon(
                          Icons.navigation,
                          color: Colors.blue,
                          size: 24,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _isSpeeding
                            ? Colors.red.withAlpha(20)
                            : context.primary.withAlpha(20),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _isSpeeding ? Colors.red : context.primary,
                          width: 1,
                        ),
                      ),
                      child: Text(
                        _distanceRemaining,
                        style: TextStyle(
                          color: _isSpeeding ? Colors.red : context.primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // ═══════ SPEEDOMETER ═══════
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              right: 16,
              bottom: _isExpanded ? 360 : 200,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: context.surface.withAlpha(context.isDark ? 230 : 255),
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(
                    color: _isSpeeding
                        ? Colors.red.withAlpha(150)
                        : context.divider,
                    width: _isSpeeding ? 2 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _isSpeeding
                          ? Colors.red.withAlpha(50)
                          : Colors.black.withAlpha(20),
                      blurRadius: 15,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          _currentSpeed?.toInt().toString() ?? '—',
                          style: TextStyle(
                            color: _isSpeeding
                                ? Colors.red
                                : context.textPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 24,
                          ),
                        ),
                        Text(
                          'km/h',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // ═══════ SOS BUTTON ═══════
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              left: 16,
              bottom: _isExpanded ? 360 : 200,
              child: GestureDetector(
                onTap: () {
                  final user = FirebaseAuth.instance.currentUser;
                  showModalBottomSheet(
                    context: context,
                    backgroundColor: Colors.transparent,
                    isScrollControlled: true,
                    builder: (sheetCtx) {
                      return Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1B1B).withAlpha(245),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          border: Border.all(
                            color: Colors.redAccent.withAlpha(50),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.redAccent.withAlpha(30),
                              blurRadius: 30,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  color: Colors.redAccent,
                                  size: 30,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'CENTRE D\'ASSISTANCE SOS',
                                  style: TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 20,
                                    letterSpacing: 1.5,
                                    shadows: [
                                      Shadow(
                                        color: Colors.redAccent.withAlpha(200),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Avez-vous besoin d\'aide immédiate ? Sélectionnez une option de sécurité.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 24),
                            // Secours
                            GestureDetector(
                              onTap: () {
                                Navigator.pop(sheetCtx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Appel d\'urgence (112) en cours...',
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent.withAlpha(30),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.redAccent,
                                    width: 2,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.phone_in_talk,
                                      color: Colors.redAccent,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: const [
                                          Text(
                                            'Appeler les Secours (112)',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(
                                            'Ligne d\'urgence prioritaire nationale',
                                            style: TextStyle(
                                              color: Colors.white60,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios,
                                      color: Colors.white54,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            // SMS Alerte
                            GestureDetector(
                              onTap: () async {
                                Navigator.pop(sheetCtx);
                                if (user == null) return;
                                final contacts = await DatabaseService()
                                    .getEmergencyContacts(user.uid);
                                if (contacts == null || contacts.isEmpty) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Aucun contact d\'urgence configuré.',
                                        ),
                                        backgroundColor: Colors.orange,
                                      ),
                                    );
                                  }
                                  return;
                                }

                                final lat = _currentPosition?.latitude;
                                final lng = _currentPosition?.longitude;
                                if (lat == null || lng == null) {
                                  if (context.mounted)
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Position GPS indisponible.',
                                        ),
                                      ),
                                    );
                                  return;
                                }
                                final gmapsLink =
                                    'https://maps.google.com/?q=$lat,$lng';
                                final smsText =
                                    'ALERTE GMH VTC SOS CHAUFFEUR ! Je me sens en danger lors de ma course active ${widget.rideId}. Suivez ma position : $gmapsLink';

                                final phones = contacts
                                    .map(
                                      (contact) =>
                                          contact['phone']?.toString() ?? '',
                                    )
                                    .where((phone) => phone.isNotEmpty)
                                    .toList();
                                if (phones.isEmpty) return;
                                final uri = Uri(
                                  scheme: 'sms',
                                  path: phones.join(','),
                                  queryParameters: {'body': smsText},
                                );
                                final opened = await launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                                if (!opened && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Impossible d’ouvrir les SMS.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.blueAccent.withAlpha(30),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.blueAccent,
                                    width: 2,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.sms_failed_outlined,
                                      color: Colors.blueAccent,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: const [
                                          Text(
                                            'Alerte SMS de sécurité',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(
                                            'Envoie votre position en direct aux contacts de confiance',
                                            style: TextStyle(
                                              color: Colors.white60,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios,
                                      color: Colors.white54,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            // Live GPS Coordinates
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black26,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'POSITION ACTUELLE :',
                                    style: TextStyle(
                                      color: Colors.white54,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 10,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  Text(
                                    _currentPosition == null
                                        ? 'Indisponible'
                                        : '${_currentPosition!.latitude.toStringAsFixed(5)}, ${_currentPosition!.longitude.toStringAsFixed(5)}',
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      );
                    },
                  );
                },
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.redAccent.withAlpha(100),
                        blurRadius: 15,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.sos, color: Colors.white, size: 30),
                ),
              ),
            ),

            // ═══════ BOTTOM SHEET ACTION ═══════
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: GestureDetector(
                onVerticalDragUpdate: (details) {
                  if (details.delta.dy < -5) {
                    if (!_isExpanded) setState(() => _isExpanded = true);
                  } else if (details.delta.dy > 5) {
                    if (_isExpanded) setState(() => _isExpanded = false);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsets.only(
                    left: 24,
                    right: 24,
                    top: 16,
                    bottom: bottomPadding + 24,
                  ),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppTheme.radiusXl),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(20),
                        blurRadius: 30,
                        offset: const Offset(0, -10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Drag Handle
                      Center(
                        child: Container(
                          width: 40,
                          height: 5,
                          margin: const EdgeInsets.only(bottom: 20),
                          decoration: BoxDecoration(
                            color: context.divider,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),

                      // Client Details
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: context.divider,
                            child: Text(
                              (widget.rideData['clientName'] as String?)
                                          ?.isNotEmpty ==
                                      true
                                  ? (widget.rideData['clientName'] as String)
                                        .substring(0, 1)
                                        .toUpperCase()
                                  : 'C',
                              style: TextStyle(
                                color: context.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.rideData['clientName'] ?? 'Client',
                                  style: TextStyle(
                                    color: context.textPrimary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.star,
                                      color: context.primary,
                                      size: 14,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      widget.rideData['clientRating']
                                              ?.toString() ??
                                          'N/A',
                                      style: TextStyle(
                                        color: context.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Appel téléphonique bientôt disponible',
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.success.withAlpha(20),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.call,
                                color: AppTheme.success,
                                size: 20,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _hasUnreadMessages = false;
                              });
                              final clientName =
                                  widget.rideData['clientName'] ?? 'Client';
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RideChatScreen(
                                    rideId: widget.rideId,
                                    senderRole: 'driver',
                                    senderName: 'Chauffeur',
                                    recipientName: clientName,
                                  ),
                                ),
                              ).then((_) {
                                setState(() {
                                  _hasUnreadMessages = false;
                                });
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: context.primary.withAlpha(20),
                                shape: BoxShape.circle,
                              ),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Icon(
                                    Icons.message,
                                    color: context.primary,
                                    size: 20,
                                  ),
                                  if (_hasUnreadMessages)
                                    Positioned(
                                      right: -2,
                                      top: -2,
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: Colors.red,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: context.surface,
                                            width: 1.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),

                      // Trajet Multi-étapes (Timeline)
                      if (_isExpanded) ...[
                        Text(
                          'Itinéraire détaillé',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Column(
                          children: [
                            // Départ
                            _buildTimelineStep(
                              icon: Icons.trip_origin,
                              iconColor: AppTheme.success,
                              title: 'Départ',
                              subtitle: AddressUtils.formatAddress(
                                widget.rideData['pickup']?['address'],
                              ),
                              isLast:
                                  widget.rideData['stops'] == null ||
                                  (widget.rideData['stops'] as List).isEmpty,
                            ),
                            // Étapes intermédiaires
                            if (widget.rideData['stops'] != null)
                              ...List.generate(
                                (widget.rideData['stops'] as List).length,
                                (index) {
                                  final stop =
                                      (widget.rideData['stops'] as List)[index];
                                  return _buildTimelineStep(
                                    icon: Icons.circle,
                                    iconColor: Colors.blueAccent,
                                    title: 'Étape ${index + 1}',
                                    subtitle: AddressUtils.formatAddress(
                                      stop['address'] ?? stop['displayName'],
                                    ),
                                    isLast: false,
                                  );
                                },
                              ),
                            // Arrivée
                            _buildTimelineStep(
                              icon: Icons.place,
                              iconColor: context.primary,
                              title: 'Arrivée',
                              subtitle: AddressUtils.formatAddress(
                                widget.rideData['destination']?['address'] ??
                                    widget.rideData['destinationAddress'] ??
                                    widget.rideData['dropoff']?['address'],
                              ),
                              isLast: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Divider(color: context.divider, height: 1),
                        const SizedBox(height: 16),
                      ],

                      // Quick Actions (Je suis arrivé)
                      if (isApproaching) ...[
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: _rideState == ActiveRideState.arrived
                                    ? null
                                    : _onJeSuisArrive,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 300),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _rideState == ActiveRideState.arrived
                                        ? context.divider.withAlpha(100)
                                        : context.surface,
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.radiusSm,
                                    ),
                                    border: Border.all(
                                      color:
                                          _rideState == ActiveRideState.arrived
                                          ? Colors.transparent
                                          : context.divider,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        _rideState == ActiveRideState.arrived
                                            ? Icons.check_circle
                                            : Icons.notifications_active,
                                        color:
                                            _rideState ==
                                                ActiveRideState.arrived
                                            ? context.online
                                            : context.textPrimary,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _rideState == ActiveRideState.arrived
                                            ? 'Client notifié'
                                            : 'Je suis arrivé',
                                        style: TextStyle(
                                          color:
                                              _rideState ==
                                                  ActiveRideState.arrived
                                              ? context.online
                                              : context.textPrimary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Timer (when arrived)
                      if (_rideState == ActiveRideState.arrived) ...[
                        Center(
                          child: Column(
                            children: [
                              Text(
                                'Temps d\'attente',
                                style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${(_waitingSeconds ~/ 60).toString().padLeft(2, '0')}:${(_waitingSeconds % 60).toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  color: _waitingSeconds >= 300
                                      ? Colors.red
                                      : (_waitingSeconds > 120
                                            ? Colors.orange
                                            : context.textPrimary),
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_waitingSeconds > 120 &&
                                  _waitingSeconds < 300)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4.0),
                                  child: Text(
                                    'Facturation de l\'attente au client (0,50€/min)',
                                    style: TextStyle(
                                      color: Colors.orange,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (_waitingSeconds >= 300)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4.0),
                                  child: Text(
                                    'Vous pouvez annuler sans pénalité',
                                    style: TextStyle(
                                      color: Colors.red,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Action Button
                      if (isApproaching || _isExpanded) ...[
                        SwipeToConfirm(
                          key: ValueKey(_rideState),
                          text: isApproaching
                              ? 'DÉMARRER LA COURSE'
                              : 'TERMINER LA COURSE',
                          backgroundColor: isApproaching
                              ? context.info
                              : context.online,
                          thumbColor: Colors.white,
                          onConfirm: _onActionButtonPressed,
                        ),
                      ],

                      // Annuler la course
                      if (isApproaching && _isExpanded) ...[
                        const SizedBox(
                          height: 80,
                        ), // Espace important pour éviter d'annuler par erreur
                        SwipeToConfirm(
                          text:
                              (_rideState == ActiveRideState.arrived &&
                                  _waitingSeconds >= 300)
                              ? 'ANNULER (SANS PÉNALITÉ)'
                              : 'ANNULER LA COURSE',
                          backgroundColor: context.offline,
                          thumbColor: Colors.white,
                          onConfirm: () async {
                            if (_rideState == ActiveRideState.arrived &&
                                _waitingSeconds >= 300) {
                              final fee = await DatabaseService()
                                  .getCancellationFee();
                              final feeLabel = fee == fee.truncateToDouble()
                                  ? '${fee.toInt()} €'
                                  : '${fee.toStringAsFixed(2)} €';
                              if (!context.mounted) return;
                              final bool? chargeFee = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: context.surface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  title: const Text(
                                    'Annulation de la course',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.red,
                                    ),
                                  ),
                                  content: Text(
                                    "Le client ne s'est pas présenté après 5 minutes d'attente.\n\nVoulez-vous lui facturer des frais d'annulation de $feeLabel ?",
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(
                                        ctx,
                                        null,
                                      ), // Cancel dialog
                                      child: const Text(
                                        'Retour',
                                        style: TextStyle(color: Colors.grey),
                                      ),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange,
                                      ),
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text(
                                        'Ne pas facturer',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.red,
                                      ),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: Text(
                                        'Facturer $feeLabel',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );

                              if (chargeFee != null) {
                                await DatabaseService().cancelRideWithFee(
                                  widget.rideId,
                                  chargeFee: chargeFee,
                                  feeAmount: fee,
                                  cancelReason:
                                      "Le client ne s'est pas présenté après 5 minutes",
                                );
                                if (context.mounted) {
                                  Navigator.of(
                                    context,
                                  ).popUntil((route) => route.isFirst);
                                }
                              }
                            } else {
                              final reason = await showModalBottomSheet<String>(
                                context: context,
                                backgroundColor: Colors.transparent,
                                isScrollControlled: true,
                                builder: (context) => const CancelReasonDialog(
                                  reasons: [
                                    "Le client ne s'est pas présenté",
                                    "Le client a trop de bagages/passagers",
                                    "Le client n'a pas de siège auto",
                                    "Zone difficile d'accès",
                                    "Problème technique avec le véhicule",
                                    "Aucun motif ci-dessus",
                                  ],
                                ),
                              );

                              if (reason != null) {
                                await DatabaseService().cancelRideAsDriver(
                                  widget.rideId,
                                  cancelReason: reason,
                                );
                                if (context.mounted) {
                                  Navigator.of(context).popUntil(
                                    (route) => route.isFirst,
                                  ); // Go back to Home Screen
                                }
                              }
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineStep({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    bool isLast = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: iconColor.withAlpha(20),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: iconColor,
                size: icon == Icons.circle ? 10 : 14,
              ),
            ),
            if (!isLast)
              Container(width: 2, height: 36, color: context.divider),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(color: context.textSecondary, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}
