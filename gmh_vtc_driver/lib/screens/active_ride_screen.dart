import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../services/ride_alert_service.dart';
import '../services/routing_service.dart';
import 'package:geolocator/geolocator.dart';

import '../services/database_service.dart';
import 'package:haptic_feedback/haptic_feedback.dart';
import '../utils/address_utils.dart';

import '../widgets/rating_dialog.dart';
import '../widgets/safety_check_sheet.dart';
import 'bon_de_commande_screen.dart';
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
  final ValueListenable<Map<String, dynamic>?>? queuedRideListenable;
  final VoidCallback? onStarted;
  final ValueChanged<String?>? onCompleted;

  const ActiveRideScreen({
    super.key,
    required this.approachRoute,
    required this.transitRoute,
    required this.rideId,
    required this.clientId,
    required this.rideData,
    this.queuedRideListenable,
    this.onStarted,
    this.onCompleted,
  });

  @override
  State<ActiveRideScreen> createState() => _ActiveRideScreenState();
}

class _ActiveRideScreenState extends State<ActiveRideScreen> {
  static const MethodChannel _appControlChannel = MethodChannel(
    'fr.gmhvtc.driver/app_control',
  );
  static const double _autoArrivalRadiusMeters = 50.0;

  final MapController _mapController = MapController();
  final MapController _pipMapController = MapController();
  bool _mapReady = false;
  bool _pipMapReady = false;
  ActiveRideState _rideState = ActiveRideState.approaching;
  bool _isExpanded = false;
  StreamSubscription<DocumentSnapshot>? _rideSub;
  Timer? _waitingTimer;
  int _waitingSeconds = 0;
  bool _didAutoReturnPickup = false;
  bool _didAutoReturnDropoff = false;
  int _swipeResetCounter = 0;

  LatLng? _currentPosition;
  double _currentBearing = 0.0;
  StreamSubscription<Position>? _positionSub;
  Timer? _locationSyncTimer;
  bool _ownsLocationTracking = false;
  StreamSubscription<QuerySnapshot>? _messagesSub;
  bool _isFirstMessagesLoad = true;
  bool _hasUnreadMessages = false;
  late List<LatLng> _approachRoute;
  late List<LatLng> _transitRoute;
  late Map<String, dynamic> _liveRideData;
  int _lastDestinationChangeCount = 0;

  String _instruction = 'Suivez l\'itinéraire';
  String _subText = 'Navigation vers le client...';
  IconData _navigationIcon = Icons.explore;
  String _distanceRemaining = 'Approche';
  double? _currentSpeed;
  final bool _isSpeeding = false;

  LatLng? _extractPoint(Map<String, dynamic> data, {required bool pickup}) {
    final nested = pickup
        ? (data['pickup'] as Map?)
        : ((data['destination'] as Map?) ?? (data['dropoff'] as Map?));
    double? lat;
    double? lng;
    if (nested != null) {
      final loc = nested['location'] as Map?;
      lat = ((loc?['latitude'] ?? nested['lat'] ?? nested['latitude']) as num?)
          ?.toDouble();
      lng = ((loc?['longitude'] ?? nested['lng'] ?? nested['longitude']) as num?)
          ?.toDouble();
    }
    lat ??= (data[pickup ? 'pickupLat' : 'destinationLat'] as num?)?.toDouble();
    lng ??= (data[pickup ? 'pickupLng' : 'destinationLng'] as num?)?.toDouble();
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    return LatLng(lat, lng);
  }

  String _clientFirstName() {
    final raw = (widget.rideData['clientName'] as String?)?.trim() ?? '';
    if (raw.isEmpty) return 'Client';
    return raw.split(RegExp(r'\s+')).first;
  }

  Future<void> _bringAppToFront() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _appControlChannel.invokeMethod('bringToFront');
    } catch (e) {
      debugPrint('bringToFront unavailable: $e');
    }
  }

  void _updatePosition(Position position) {
    if (!mounted) return;
    final current = LatLng(position.latitude, position.longitude);
    final isTransit = _rideState == ActiveRideState.inTransit;
    final route = isTransit ? _transitRoute : _approachRoute;
    final target =
        _extractPoint(_liveRideData, pickup: !isTransit) ??
        (route.isNotEmpty ? route.last : current);
    final meters = const Distance()
        .as(LengthUnit.Meter, current, target)
        .round();
    final firstName = _clientFirstName();
    final shouldAutoArrive =
        _rideState == ActiveRideState.approaching &&
        !_didAutoReturnPickup &&
        route.isNotEmpty &&
        meters <= _autoArrivalRadiusMeters;
    final shouldAutoReturnDropoff =
        _rideState == ActiveRideState.inTransit &&
        !_didAutoReturnDropoff &&
        route.isNotEmpty &&
        meters <= _autoArrivalRadiusMeters;

    setState(() {
      _currentPosition = current;
      if (position.heading.isFinite && position.heading >= 0) {
        _currentBearing = position.heading * 3.141592653589793 / 180;
      }
      _currentSpeed = position.speed.isFinite && position.speed >= 0
          ? position.speed * 3.6
          : null;
      _distanceRemaining = meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} km'
          : '$meters m';
      if (_rideState == ActiveRideState.inTransit) {
        _instruction = 'Dépose de $firstName';
        _subText = '$_distanceRemaining restants';
        _navigationIcon = Icons.flag;
      } else if (_rideState == ActiveRideState.arrived) {
        _instruction = 'En attente de $firstName';
        _subText = 'Au point de prise en charge';
        _navigationIcon = Icons.hourglass_bottom;
      } else {
        _instruction = 'Vers $firstName';
        _subText = '$_distanceRemaining du point de prise en charge';
        _navigationIcon = Icons.location_on;
      }
    });

    if (shouldAutoArrive) {
      _didAutoReturnPickup = true;
      unawaited(_bringAppToFront());
      _onJeSuisArrive(autoTriggered: true);
    } else if (shouldAutoReturnDropoff) {
      _didAutoReturnDropoff = true;
      unawaited(_bringAppToFront());
      Haptics.vibrate(HapticsType.medium);
      RideAlertService.instance.playNotificationFeedback();
      if (mounted) {
        setState(() => _isExpanded = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Arrivé à destination (${_clientFirstName()}) — glissez pour terminer la course.',
            ),
            backgroundColor: context.online,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }

    if (_mapReady) _mapController.move(current, _mapController.camera.zoom);
    if (_pipMapReady) {
      _pipMapController.move(current, _pipMapController.camera.zoom);
    }
    DatabaseService()
        .updateRideLocation(
          widget.rideId,
          position.latitude,
          position.longitude,
        )
        .catchError(
          (Object error) =>
              debugPrint('GPS upload failed: $error'),
        );
  }

  @override
  void initState() {
    super.initState();
    _approachRoute = List<LatLng>.from(widget.approachRoute);
    _transitRoute = List<LatLng>.from(widget.transitRoute);
    _liveRideData = Map<String, dynamic>.from(widget.rideData);
    _lastDestinationChangeCount =
        ((_liveRideData['destinationChangeCount'] as num?) ?? 0).toInt();
    final initialStatus = widget.rideData['status'] as String?;
    final firstName = _clientFirstName();
    if (initialStatus == 'in_progress') {
      _rideState = ActiveRideState.inTransit;
      _instruction = 'Dépose de $firstName';
      _subText = 'En route vers la destination';
      _navigationIcon = Icons.flag;
    } else if (initialStatus == 'arrived') {
      _rideState = ActiveRideState.arrived;
      _didAutoReturnPickup = true;
      _instruction = 'En attente de $firstName';
      _subText = 'Au point de prise en charge';
      _navigationIcon = Icons.hourglass_bottom;
      _startWaitingTimer();
    } else {
      _instruction = 'Vers $firstName';
      _subText = 'Navigation vers le point de prise en charge';
    }
    final cachedPos = LocationService().currentPosition;
    if (cachedPos != null) {
      _currentPosition = LatLng(cachedPos.latitude, cachedPos.longitude);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mapReady) _fitRoute();
      // Step 3: When accepting a ride (approaching), launch navigation to pickup (point A).
      if (mounted && _rideState == ActiveRideState.approaching) {
        final pickup = _extractPoint(widget.rideData, pickup: true) ??
            (_approachRoute.isNotEmpty ? _approachRoute.last : null);
        if (pickup != null) {
          unawaited(
            NavigationService.launchPreferredNavigation(
              pickup.latitude,
              pickup.longitude,
            ),
          );
        }
      }
    });
    _loadRoutesIfNeeded();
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
      final changeCount =
          ((data['destinationChangeCount'] as num?) ?? 0).toInt();
      if (mounted) {
        _liveRideData = Map<String, dynamic>.from(data);
      }
      if (changeCount > _lastDestinationChangeCount && mounted) {
        _lastDestinationChangeCount = changeCount;
        unawaited(_handleDestinationChangedByClient(data));
      }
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
              RideAlertService.instance.playNotificationFeedback();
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
      _positionSub = service.locationStream.listen(_updatePosition);
      if (service.currentPosition != null && mounted) {
        _updatePosition(service.currentPosition!);
      }
      if (!service.isTracking) {
        if (!await service.checkAndRequestPermissions() || !mounted) return;
        await service.startTracking();
        _ownsLocationTracking = true;
      }
      if (!mounted) {
        if (_ownsLocationTracking) service.stopTracking();
        return;
      }
      try {
        final position = await service.getCurrentPositionWithFallback();
        if (mounted) _updatePosition(position);
      } catch (e) {
        debugPrint('Initial active-ride GPS fix failed: $e');
      }
      // Keep position synced every 5s so both driver and client maps stay live
      // even when stream updates are throttled on mobile/web browsers.
      _locationSyncTimer?.cancel();
      _locationSyncTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
        if (!mounted) return;
        try {
          final pos = await service.getCurrentPositionWithFallback();
          if (mounted) _updatePosition(pos);
        } catch (_) {
          // Ignore transient GPS miss; next tick or stream will update.
        }
      });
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
    _locationSyncTimer?.cancel();
    _rideSub?.cancel();
    _positionSub?.cancel();
    if (_ownsLocationTracking) LocationService().stopTracking();
    _messagesSub?.cancel();
    super.dispose();
  }

  Future<void> _loadRoutesIfNeeded() async {
    try {
      if (_approachRoute.length >= 2 && _approachRoute.length <= 2) {
        final route = await RoutingService.getRoute(
          _approachRoute.first,
          _approachRoute.last,
        ).timeout(const Duration(seconds: 6));
        if (mounted && route != null && route.points.isNotEmpty) {
          setState(() => _approachRoute = route.points);
          _fitRoute();
        }
      }
      if (_transitRoute.length >= 2 && _transitRoute.length <= 2) {
        final route = await RoutingService.getRoute(
          _transitRoute.first,
          _transitRoute.last,
        ).timeout(const Duration(seconds: 6));
        if (mounted && route != null && route.points.isNotEmpty) {
          setState(() => _transitRoute = route.points);
          _fitRoute();
        }
      }
    } catch (e) {
      debugPrint('Background route load failed: $e');
    }
  }

  void _fitRoute() {
    if (!_mapReady) return;
    final isApproaching =
        _rideState == ActiveRideState.approaching ||
        _rideState == ActiveRideState.arrived;
    final currentPath = isApproaching ? _approachRoute : _transitRoute;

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

  Future<void> _handleDestinationChangedByClient(
    Map<String, dynamic> data,
  ) async {
    final newDest = _extractPoint(data, pickup: false);
    final newAddress =
        data['destinationAddress']?.toString() ??
        data['destination']?['address']?.toString() ??
        'Nouvelle destination';
    final newPrice = (data['price'] as num?)?.toDouble();
    final priceLabel = newPrice != null
        ? '${newPrice.toStringAsFixed(2)} €'
        : 'recalculé';

    if (newDest != null) {
      final origin = _currentPosition ??
          (_transitRoute.isNotEmpty ? _transitRoute.first : newDest);
      try {
        final route = await RoutingService.getRoute(origin, newDest);
        if (mounted) {
          final distKm = (data['distanceKm'] as num?)?.toDouble();
          setState(() {
            _didAutoReturnDropoff = false;
            _transitRoute = (route != null && route.points.isNotEmpty)
                ? route.points
                : [origin, newDest];
            _instruction = 'Dépose de ${_clientFirstName()}';
            _subText = '$newAddress • $priceLabel';
            if (distKm != null) {
              _distanceRemaining = '${distKm.toStringAsFixed(1)} km';
            }
          });
          _fitRoute();
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _didAutoReturnDropoff = false;
            _transitRoute = [origin, newDest];
            _instruction = 'Dépose de ${_clientFirstName()}';
            _subText = '$newAddress • $priceLabel';
          });
        }
      }
      // Automatically relaunch preferred GPS navigation (Waze/Maps) to the new destination
      if (_rideState == ActiveRideState.inTransit) {
        unawaited(
          NavigationService.launchPreferredNavigation(
            newDest.latitude,
            newDest.longitude,
          ),
        );
      }
    }

    if (!mounted) return;
    Haptics.vibrate(HapticsType.warning);
    RideAlertService.instance.playNotificationFeedback();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.blueAccent,
        duration: const Duration(seconds: 7),
        behavior: SnackBarBehavior.floating,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Destination modifiée par le client',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '$newAddress • Nouveau tarif : $priceLabel',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
        action: newDest == null
            ? null
            : SnackBarAction(
                label: 'GPS',
                textColor: Colors.white,
                onPressed: () {
                  unawaited(
                    NavigationService.launchPreferredNavigation(
                      newDest.latitude,
                      newDest.longitude,
                    ),
                  );
                },
              ),
      ),
    );
  }

  void _startWaitingTimer() {
    _waitingTimer?.cancel();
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

  void _onJeSuisArrive({bool autoTriggered = false}) {
    if (_rideState == ActiveRideState.arrived) return;
    final firstName = _clientFirstName();
    setState(() {
      _rideState = ActiveRideState.arrived;
      _didAutoReturnPickup = true;
      _waitingSeconds = 0;
      _instruction = 'En attente de $firstName';
      _subText = 'Au point de prise en charge';
      _navigationIcon = Icons.hourglass_bottom;
    });
    // Update Firestore
    DatabaseService().updateRideStatus(widget.rideId, 'arrived');
    _startWaitingTimer();
    if (autoTriggered && mounted) {
      Haptics.vibrate(HapticsType.medium);
      RideAlertService.instance.playNotificationFeedback();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Arrivé à proximité — en attente de $firstName'),
          backgroundColor: context.info,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _onActionButtonPressed() async {
    if (_rideState == ActiveRideState.approaching ||
        _rideState == ActiveRideState.arrived) {
      bool farPickupConfirmed = false;
      final pickupPoint = _extractPoint(_liveRideData, pickup: true) ??
          (_approachRoute.isNotEmpty ? _approachRoute.last : null);
      if (_currentPosition != null && pickupPoint != null) {
        final pickupMeters = const Distance()
            .as(LengthUnit.Meter, _currentPosition!, pickupPoint)
            .round();
        if (pickupMeters > 200) {
          final distLabel = pickupMeters >= 1000
              ? '${(pickupMeters / 1000).toStringAsFixed(1)} km'
              : '$pickupMeters m';
          Haptics.vibrate(HapticsType.warning);
          final confirmed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              backgroundColor: context.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Confirmation de démarrage',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vous êtes actuellement à $distLabel du point de prise en charge.',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Le passager est-il bien à bord ? Ce démarrage à distance sera enregistré pour éviter les erreurs ou abus.',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.info,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text(
                    'Oui, démarrer',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) {
            if (mounted) setState(() => _swipeResetCounter++);
            return;
          }
          farPickupConfirmed = true;
        }
      }

      bool requirePinCode = widget.rideData['requirePinCode'] == true;
      try {
        if (!requirePinCode) {
          final settingsDoc = await FirebaseFirestore.instance
              .collection('settings')
              .doc('global')
              .get();
          if (settingsDoc.exists &&
              settingsDoc.data()?['requirePinCode'] == true) {
            requirePinCode = true;
          }
        }
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (!requirePinCode && uid != null) {
          final driverDoc = await FirebaseFirestore.instance
              .collection('drivers')
              .doc(uid)
              .get();
          if (driverDoc.data()?['requirePinCode'] == true) {
            requirePinCode = true;
          }
        }
      } catch (e) {
        debugPrint('Failed to fetch PIN setting: $e');
      }

      final otpCode = widget.rideData['otpCode'];
      if (requirePinCode && otpCode != null) {
        final enteredOtp = await _showOtpDialog();
        if (enteredOtp != otpCode) {
          if (mounted) {
            setState(() => _swipeResetCounter++);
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
      final previousRideState = _rideState;
      // Driver starts the transit
      setState(() {
        _rideState = ActiveRideState.inTransit;
        _didAutoReturnDropoff = false;
        _instruction = 'Dépose de ${_clientFirstName()}';
        _subText = 'En route vers la destination';
        _navigationIcon = Icons.flag;
      });
      _fitRoute();
      try {
        await DatabaseService().startRide(
          widget.rideId,
          driverLat: _currentPosition?.latitude,
          driverLng: _currentPosition?.longitude,
          farPickupConfirmed: farPickupConfirmed,
        );
        widget.onStarted?.call();
        final dest = _extractPoint(_liveRideData, pickup: false) ??
            (_transitRoute.isNotEmpty ? _transitRoute.last : null);
        if (dest != null) {
          await NavigationService.launchPreferredNavigation(
            dest.latitude,
            dest.longitude,
          );
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _rideState = previousRideState;
            _swipeResetCounter++;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Impossible de démarrer la course : $e')),
          );
        }
      }
    } else {
      // Ride completed
      String? nextRideId;
      bool safetyCheckRequired = false;
      String? safetyCheckReason;
      int? dropoffDistanceMeters;
      try {
        final completion = await DatabaseService().completeRide(
          widget.rideId,
          _waitingSeconds,
          driverLat: _currentPosition?.latitude,
          driverLng: _currentPosition?.longitude,
        );
        nextRideId = completion['nextRideId'] as String?;
        safetyCheckRequired = completion['safetyCheckRequired'] == true;
        safetyCheckReason = completion['safetyCheckReason'] as String?;
        dropoffDistanceMeters =
            (completion['dropoffDistanceMeters'] as num?)?.toInt();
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
      widget.onCompleted?.call(nextRideId);

      void openRating() {
        if (!mounted) return;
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
              Navigator.of(context).pop(nextRideId);
            },
          ),
        );
      }

      if (safetyCheckRequired) {
        await SafetyCheckSheet.show(
          context,
          rideId: widget.rideId,
          role: 'driver',
          reason: safetyCheckReason,
          dropoffDistanceMeters: dropoffDistanceMeters,
          onDone: openRating,
        );
      } else {
        openRating();
      }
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
    final approachRoute = _approachRoute;
    final transitRoute = _transitRoute;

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

            // ═══════ TOP NAVIGATION INSTRUCTIONS & QUEUED BANNER ═══════
            Positioned(
              top: topPadding + 16,
              left: 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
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
                                ? (_extractPoint(widget.rideData, pickup: true) ??
                                    (_approachRoute.isNotEmpty
                                        ? _approachRoute.last
                                        : null))
                                : (_extractPoint(widget.rideData, pickup: false) ??
                                    (_transitRoute.isNotEmpty
                                        ? _transitRoute.last
                                        : null));
                            if (target != null) {
                              NavigationService.openNavigationMenu(
                                context,
                                target.latitude,
                                target.longitude,
                              );
                            }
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
                  if (widget.queuedRideListenable != null)
                    ValueListenableBuilder<Map<String, dynamic>?>(
                      valueListenable: widget.queuedRideListenable!,
                      builder: (context, queuedRide, child) {
                        if (queuedRide == null &&
                            _rideState != ActiveRideState.inTransit) {
                          return const SizedBox.shrink();
                        }
                        final pickup = queuedRide?['pickup'];
                        final pickupAddress = queuedRide == null
                            ? 'Vous pouvez accepter une course suivante.'
                            : pickup is Map
                                ? pickup['address']?.toString() ??
                                    'Prochaine prise en charge'
                                : queuedRide['pickupAddress']?.toString() ??
                                    'Prochaine prise en charge';
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: context.surface.withAlpha(245),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: context.online.withAlpha(100)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withAlpha(25),
                                  blurRadius: 16,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  queuedRide == null ? Icons.radar : Icons.event_available,
                                  color: context.online,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        queuedRide == null
                                            ? 'Prêt à recevoir une course'
                                            : 'Prochaine course acceptée',
                                        style: TextStyle(
                                          color: context.textPrimary,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        pickupAddress,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: context.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],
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

                      // Drop-off banner when in transit
                      if (_rideState == ActiveRideState.inTransit) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: context.info.withAlpha(20),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.info.withAlpha(70),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.flag, color: context.info, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Dépose de ${_clientFirstName()}',
                                  style: TextStyle(
                                    color: context.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Text(
                                _distanceRemaining,
                                style: TextStyle(
                                  color: context.info,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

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
                            onTap: () async {
                              final clientPhone =
                                  (_liveRideData['clientPhone'] as String?)
                                      ?.trim() ??
                                  '';
                              if (clientPhone.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Numéro du client indisponible. Utilisez le chat.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final uri = Uri(scheme: 'tel', path: clientPhone);
                              if (await canLaunchUrl(uri)) {
                                await launchUrl(uri);
                              } else if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Impossible d’ouvrir le composeur téléphonique.',
                                    ),
                                  ),
                                );
                              }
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
                                _liveRideData['destination']?['address'] ??
                                    _liveRideData['destinationAddress'] ??
                                    _liveRideData['dropoff']?['address'],
                              ),
                              isLast: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Divider(color: context.divider, height: 1),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => BonDeCommandeScreen(
                                    activeRide: _liveRideData,
                                  ),
                                ),
                              );
                            },
                            icon: Icon(
                              Icons.description_outlined,
                              color: context.primary,
                              size: 18,
                            ),
                            label: Text(
                              'Bon de commande VTC',
                              style: TextStyle(
                                color: context.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: context.divider),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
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
                          key: ValueKey('${_rideState}_$_swipeResetCounter'),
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
                              final isCashRide =
                                  _liveRideData['paymentMethod'] == 'Espèces';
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
                                    isCashRide
                                        ? "Le client ne s'est pas présenté après 5 minutes d'attente.\n\nCourse en espèces : les frais de $feeLabel seront enregistrés en dette sur le compte du client."
                                        : "Le client ne s'est pas présenté après 5 minutes d'attente.\n\nVoulez-vous lui facturer des frais d'annulation de $feeLabel ?",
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
                                    'Course acceptée par erreur',
                                    'Problème d\'itinéraire de prise en charge',
                                    'Mauvaise direction empruntée',
                                    'La prise en charge n\'en vaut pas la peine',
                                    'Prise en charge non sécurisée',
                                    'Problème de véhicule',
                                    'Passager introuvable',
                                    'Autres problèmes',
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
