import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:confetti/confetti.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../services/database_service.dart';
import '../widgets/incoming_ride_sheet.dart';
import '../widgets/slide_action_button.dart';
import '../widgets/radar_bottom_sheet.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import 'active_ride_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import 'history_screen.dart';
import 'earnings_screen.dart';
import 'reservations_screen.dart';
import 'settings_screen.dart';
import '../services/push_notification_service.dart';
import '../services/reservation_notification_service.dart';
import '../services/tip_notification_service.dart';
import '../services/location_service.dart';
import '../widgets/map_layers.dart';
import 'package:geolocator/geolocator.dart';
import 'package:simple_pip_mode/simple_pip.dart';
import 'package:simple_pip_mode/pip_widget.dart';
import 'legal_screen.dart';
import 'driver_help_screen.dart';
import 'ride_preferences_screen.dart';
import 'safety_tools_sheet.dart';
import 'bon_de_commande_screen.dart';
import 'demand_trends_screen.dart';
import 'driver_referral_screen.dart';
import 'inbox_screen.dart';
import 'selfie_verification_screen.dart';
import '../services/routing_service.dart';
import '../services/ride_alert_service.dart';
// Removed HUD screen import

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen>
    with TickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final MapController _mapController = MapController();
  final MapController _pipMapController = MapController();
  bool _mapReady = false;
  bool _pipMapReady = false;
  bool _hasLocationFix = false;
  LatLng _currentLocation = const LatLng(
    48.1180,
    -1.6790,
  ); // Fallback par défaut

  StreamSubscription<Position>? _locationSub;
  Timer? _locationHeartbeat;
  LatLng? _onlinePosition;
  String _gpsStatus = 'Position GPS en attente';

  bool _isOnline = false;
  bool _showIncomingRide = false;

  StreamSubscription? _availableScheduledSub;
  StreamSubscription? _myScheduledSub;
  int _pendingReservations = 0;
  int _acceptedReservations = 0;

  // New features: Quests & Home Mode
  bool _isHomeModeActive = false;
  String? _homeAddress;
  int _dailyRidesCompleted = 0;
  int _dailyQuestTarget = 5;
  int _dailyQuestBonus = 20;
  bool _questCompleted = false;
  late ConfettiController _confettiController;

  String _driverVehicleType = 'Berline';
  List<String> _driverVehicleCategories = [];

  Future<void> _fetchDailyQuestProgress() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final today = DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);

    try {
      // Fetch global settings for target and bonus
      try {
        final settingsDoc = await FirebaseFirestore.instance
            .collection('settings')
            .doc('global')
            .get();
        if (settingsDoc.exists) {
          final data = settingsDoc.data();
          if (data != null) {
            final quests = data['quests'];
            Map<String, dynamic>? activeQuest;
            if (quests is List) {
              for (final item in quests) {
                if (item is Map && item['active'] == true) {
                  activeQuest = Map<String, dynamic>.from(item);
                  break;
                }
              }
            }
            if (activeQuest != null) {
              _dailyQuestTarget = (activeQuest['target'] as num?)?.toInt() ?? 5;
              _dailyQuestBonus = (activeQuest['bonus'] as num?)?.toInt() ?? 20;
            } else {
              _dailyQuestTarget =
                  (data['dailyQuestTarget'] as num?)?.toInt() ?? 5;
              _dailyQuestBonus =
                  (data['dailyQuestBonus'] as num?)?.toInt() ?? 20;
            }
          }
        }
      } catch (e) {
        debugPrint('Failed to fetch global quest settings: $e');
      }

      final snapshot = await FirebaseFirestore.instance
          .collection('rides')
          .where('driverId', isEqualTo: user.uid)
          .where('status', isEqualTo: 'completed')
          .get();

      int count = 0;
      for (var doc in snapshot.docs) {
        final ride = doc.data();
        if (ride['vehicleType'] == 'Bonus Quête') continue;
        final completedAt = ride['completedAt'] ?? ride['createdAt'];
        if (completedAt is Timestamp) {
          if (completedAt.toDate().isAfter(startOfDay)) {
            count++;
          }
        } else if (completedAt is String) {
          final date = DateTime.tryParse(completedAt);
          if (date != null && date.isAfter(startOfDay)) {
            count++;
          }
        }
      }

      if (mounted) {
        setState(() {
          _dailyRidesCompleted = count;
          _questCompleted = _dailyQuestTarget > 0 && count >= _dailyQuestTarget;
        });

        if (_questCompleted) {
          _confettiController.play();
          try {
            final res = await FirebaseFunctions.instanceFor(
              region: 'europe-west1',
            ).httpsCallable('claimDailyQuestBonus').call();
            final result = res.data;
            if (result is Map && result['awarded'] == true && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Bonus quête de +${result['bonus'] ?? _dailyQuestBonus}€ crédité !',
                  ),
                  backgroundColor: AppTheme.success,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          } catch (e) {
            debugPrint('Error claiming daily quest bonus: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching quest progress: $e');
    }
  }

  List<LatLng> _currentRoute = [];
  List<LatLng> _approachRoute = [];
  List<LatLng> _transitRoute = [];
  LatLng? _currentPickup;
  LatLng? _currentDestination;

  Map<String, dynamic>? _rideMapValue(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  LatLng? _ridePoint(Map<String, dynamic> ride, {required bool pickup}) {
    final nested = _rideMapValue(
      pickup ? ride['pickup'] : (ride['destination'] ?? ride['dropoff']),
    );
    final location = _rideMapValue(nested?['location']);
    final lat = (location?['latitude'] as num?)?.toDouble() ??
        (nested?['lat'] as num?)?.toDouble() ??
        (nested?['latitude'] as num?)?.toDouble() ??
        (pickup
            ? (ride['pickupLat'] as num?)?.toDouble()
            : (ride['destinationLat'] as num?)?.toDouble());
    final lng = (location?['longitude'] as num?)?.toDouble() ??
        (nested?['lng'] as num?)?.toDouble() ??
        (nested?['longitude'] as num?)?.toDouble() ??
        (pickup
            ? (ride['pickupLng'] as num?)?.toDouble()
            : (ride['destinationLng'] as num?)?.toDouble());
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    return LatLng(lat, lng);
  }

  String _rideAddress(Map<String, dynamic> ride, {required bool pickup}) {
    final addressData = _rideMapValue(
      pickup ? ride['pickup'] : (ride['destination'] ?? ride['dropoff']),
    );
    final value = addressData?['address'] ??
        (pickup ? ride['pickupAddress'] : ride['destinationAddress']);
    return value is String && value.trim().isNotEmpty ? value.trim() : 'Adresse';
  }

  Future<void> _fetchRouteForRide(Map<String, dynamic> ride) async {
    // Parse pickup coordinates - handle both {lat,lng} and {location:{latitude,longitude}} formats
    double? pLat, pLng, dLat, dLng;

    final pickupData = ride['pickup'];
    final destData = ride['destination'] ?? ride['dropoff'];

    if (pickupData != null) {
      if (pickupData['location'] != null) {
        pLat = (pickupData['location']['latitude'] as num?)?.toDouble();
        pLng = (pickupData['location']['longitude'] as num?)?.toDouble();
      }
      pLat ??=
          (pickupData['lat'] as num?)?.toDouble() ??
          (pickupData['latitude'] as num?)?.toDouble();
      pLng ??=
          (pickupData['lng'] as num?)?.toDouble() ??
          (pickupData['longitude'] as num?)?.toDouble();
    }
    // Fallback to flat fields
    pLat ??= (ride['pickupLat'] as num?)?.toDouble();
    pLng ??= (ride['pickupLng'] as num?)?.toDouble();

    if (destData != null) {
      if (destData['location'] != null) {
        dLat = (destData['location']['latitude'] as num?)?.toDouble();
        dLng = (destData['location']['longitude'] as num?)?.toDouble();
      }
      dLat ??=
          (destData['lat'] as num?)?.toDouble() ??
          (destData['latitude'] as num?)?.toDouble();
      dLng ??=
          (destData['lng'] as num?)?.toDouble() ??
          (destData['longitude'] as num?)?.toDouble();
    }
    // Fallback to flat fields
    dLat ??= (ride['destinationLat'] as num?)?.toDouble();
    dLng ??= (ride['destinationLng'] as num?)?.toDouble();

    if (pLat == null || pLng == null || dLat == null || dLng == null) return;

    final double pickupLat = pLat;
    final double pickupLng = pLng;
    final double destLat = dLat;
    final double destLng = dLng;
    final cLat = _currentLocation.latitude;
    final cLng = _currentLocation.longitude;

    setState(() {
      _currentPickup = LatLng(pickupLat, pickupLng);
      _currentDestination = LatLng(destLat, destLng);
      _currentRoute = [];
      _approachRoute = [];
      _transitRoute = [];
    });

    final routeInfo = _hasLocationFix
        ? await RoutingService.getRoute(
            LatLng(cLat, cLng),
            LatLng(pickupLat, pickupLng),
          )
        : null;
    final routeInfo2 = await RoutingService.getRoute(
      LatLng(pickupLat, pickupLng),
      LatLng(destLat, destLng),
    );

    if (mounted) {
      setState(() {
        if (routeInfo != null) {
          _approachRoute = routeInfo.points;
        } else {
          _approachRoute = [LatLng(pickupLat, pickupLng)];
        }

        if (routeInfo2 != null) {
          _transitRoute = routeInfo2.points;
        } else {
          _transitRoute = [LatLng(destLat, destLng)];
        }

        _currentRoute = [..._approachRoute, ..._transitRoute];
      });
      _fitMapToRoute();
    }
  }

  void _fitMapToRoute() {
    if (!_mapReady || _currentPickup == null || _currentDestination == null) {
      return;
    }
    final bounds = LatLngBounds.fromPoints([
      _currentLocation,
      _currentPickup!,
      _currentDestination!,
      ..._currentRoute,
    ]);
    _mapController.fitCamera(
      CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(50.0)),
    );
  }

  Future<void> _presentNextRideOffer(Map<String, dynamic> ride) async {
    final rideId = ride['id'] as String?;
    final activeRide = _activeRideData;
    if (rideId == null || activeRide == null || _queuedOfferModalOpen) return;
    final destination = _ridePoint(activeRide, pickup: false);
    final pickup = _ridePoint(ride, pickup: true);
    if (destination == null || pickup == null) return;

    setState(() => _queuedOfferModalOpen = true);
    final offerContext = context;
    final route = await RoutingService.getRoute(destination, pickup);
    if (!mounted || !offerContext.mounted) return;

    final straightLineKm = const Distance().as(
      LengthUnit.Kilometer,
      destination,
      pickup,
    );
    final offer = <String, dynamic>{
      ...ride,
      'approachFromAddress': _rideAddress(activeRide, pickup: false),
      'approachDistanceKm': route?.distanceKm ?? straightLineKm,
      'approachDurationText': route == null
          ? 'Estimation indisponible'
          : '${route.durationMinutes.round()} min',
      'approachIsApproximate': route == null,
    };

    await showModalBottomSheet<void>(
      context: offerContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => IncomingRideSheet(
        key: ValueKey('next_ride_offer_$rideId'),
        rideData: offer,
        onAccept: () => unawaited(_acceptNextRide(offer, modalContext)),
        onDecline: () => unawaited(_declineNextRide(rideId, modalContext)),
      ),
    );

    if (mounted) setState(() => _queuedOfferModalOpen = false);
  }

  Future<void> _acceptNextRide(
    Map<String, dynamic> ride,
    BuildContext modalContext,
  ) async {
    if (_acceptingRide) return;
    final rideId = ride['id'] as String?;
    if (rideId == null) return;
    final modalNavigator = Navigator.of(modalContext);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    setState(() => _acceptingRide = true);
    RideAlertService.instance.cancelRideNotification();
    try {
      final result = await DatabaseService().acceptRide(rideId);
      if (result['queued'] != true) {
        if (modalContext.mounted) modalNavigator.pop();
        if (mounted) {
          setState(() => _acceptingRide = false);
          await _openAcceptedRide({...ride, 'status': 'accepted'});
        }
        return;
      }
      RideAlertService.instance.cancelRideNotification();
      if (!mounted) return;
      setState(() => _rejectedFromRadarRides.add(rideId));
      _setQueuedRide(ride);
      if (modalContext.mounted) modalNavigator.pop();
      scaffoldMessenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Course acceptée. Le guidage démarrera après la course en cours.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible d’accepter cette course : $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _acceptingRide = false);
    }
  }

  Future<void> _declineNextRide(
    String rideId,
    BuildContext modalContext,
  ) async {
    if (_acceptingRide) return;
    _rejectedFromRadarRides.add(rideId);
    Navigator.of(modalContext).pop();
    await _recordDeclinedRide(rideId);
  }

  Future<void> _recordDeclinedRide(String rideId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('rides').doc(rideId).update({
        'declinedDrivers': FieldValue.arrayUnion([user.uid]),
      });
    } catch (error) {
      debugPrint('Ride decline update failed: $error');
    }
  }

  void _setQueuedRide(Map<String, dynamic>? ride) {
    final rideId = ride?['id']?.toString();
    final currentId = _queuedRideData?['id']?.toString();
    if (rideId == currentId) {
      _queuedRideData = ride;
      _queuedRideNotifier.value = ride;
      return;
    }

    _queuedRideSub?.cancel();
    _queuedRideSub = null;
    _queuedRideData = ride;
    _queuedRideNotifier.value = ride;
    if (rideId == null) return;

    final driverId = FirebaseAuth.instance.currentUser?.uid;
    _queuedRideSub = FirebaseFirestore.instance
        .collection('rides')
        .doc(rideId)
        .snapshots()
        .listen((snapshot) {
          if (!mounted || _queuedRideData?['id'] != rideId) return;
          final data = snapshot.data();
          if (!snapshot.exists ||
              data == null ||
              data['status'] != 'accepted' ||
              data['driverId'] != driverId) {
            setState(() => _queuedRideData = null);
            _setQueuedRide(null);
            if (_activeRideData?['status'] == 'in_progress') {
              _maybePresentNextRideOffer(_latestPendingRides);
            }
            return;
          }

          final updatedRide = {...data, 'id': rideId};
          _queuedRideData = updatedRide;
          _queuedRideNotifier.value = updatedRide;
        }, onError: (Object error) {
          debugPrint('Queued ride listener failed: $error');
        });
  }

  void _maybePresentNextRideOffer(List<Map<String, dynamic>> rides) {
    final activeRide = _activeRideData;
    if (activeRide?['status'] != 'in_progress' ||
        _queuedRideData != null ||
        _queuedOfferModalOpen) {
      return;
    }
    final destination = _ridePoint(activeRide!, pickup: false);
    if (destination == null) return;

    final userId = FirebaseAuth.instance.currentUser?.uid;
    final candidates = rides.where((ride) {
      final rideId = ride['id'] as String?;
      final declined = List<String>.from(
        ride['declinedDrivers'] ?? const <String>[],
      );
      return rideId != null &&
          !_rejectedFromRadarRides.contains(rideId) &&
          (userId == null || !declined.contains(userId)) &&
          _ridePoint(ride, pickup: true) != null;
    }).toList();
    candidates.sort((a, b) {
      final distance = const Distance();
      final aPickup = _ridePoint(a, pickup: true)!;
      final bPickup = _ridePoint(b, pickup: true)!;
      return distance
          .as(LengthUnit.Meter, destination, aPickup)
          .compareTo(distance.as(LengthUnit.Meter, destination, bPickup));
    });
    if (candidates.isNotEmpty) {
      unawaited(_presentNextRideOffer(candidates.first));
    }
  }

  late AnimationController _radarController;
  late AnimationController _sheetController;
  late Animation<double> _sheetAnimation;

  Map<String, dynamic>? _currentRideData;
  Map<String, dynamic>? _activeRideData;
  bool _isOpeningRide = false;
  Map<String, dynamic>? _queuedRideData;
  bool _queuedOfferModalOpen = false;
  bool _acceptingRide = false;
  List<Map<String, dynamic>> _latestPendingRides = const [];
  StreamSubscription? _pendingRidesSub;
  StreamSubscription<DocumentSnapshot>? _driverSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _queuedRideSub;
  String _driverStatus = 'pending_approval';

  final Set<String> _seenRides = {};
  final Set<String> _rejectedFromRadarRides = {};
  final Map<String, int> _seenDispatchVersions = {};
  List<Map<String, dynamic>> _radarRides = [];
  final ValueNotifier<List<Map<String, dynamic>>> _radarRidesNotifier =
      ValueNotifier([]);
  final ValueNotifier<Map<String, dynamic>?> _queuedRideNotifier =
      ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      PushNotificationService().saveFCMToken();
      unawaited(
        DatabaseService().syncPublicDriverProfile(user.uid).catchError((error) {
          debugPrint('Public driver profile sync failed: $error');
        }),
      );
    }
    ReservationNotificationService().startListening(context, const []);
    TipNotificationService().startListening(context);
    _listenToDriverStatus();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );

    _sheetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _sheetAnimation = CurvedAnimation(
      parent: _sheetController,
      curve: Curves.easeOutCubic,
    );
    _confettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    _fetchDailyQuestProgress();
    RideAlertService.instance.loadPreferences();
    _listenToReservations();
    unawaited(_restoreActiveRideIfAny());
    if (!kIsWeb) {
      try {
        SimplePip().setAutoPipMode(aspectRatio: const (9, 16));
      } catch (e) {
        // Ignored on non-Android or older devices
      }
    }
  }

  @override
  void dispose() {
    _pendingRidesSub?.cancel();
    _pendingRidesSub = null;
    _availableScheduledSub?.cancel();
    _myScheduledSub?.cancel();
    _locationSub?.cancel();
    _locationHeartbeat?.cancel();
    if (_isOnline) {
      LocationService().stopTracking();
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        DatabaseService()
            .updateDriverLocation(uid, 0, 0, false)
            .catchError(
              (Object error) => debugPrint('Offline update failed: $error'),
            );
      }
    }
    _locationSub = null;
    _driverSub?.cancel();
    _driverSub = null;
    _queuedRideSub?.cancel();
    _queuedRideSub = null;
    ReservationNotificationService().stopListening();
    TipNotificationService().stopListening();
    _radarController.dispose();
    _sheetController.dispose();
    _confettiController.dispose();
    _mapMoveController?.dispose();
    _mapMoveController = null;
    _radarRidesNotifier.dispose();
    _queuedRideNotifier.dispose();
    super.dispose();
  }

  void _listenToDriverStatus() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _driverSub = FirebaseFirestore.instance
        .collection('drivers')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
          if (doc.exists && mounted) {
            final data = doc.data() as Map<String, dynamic>;
            final newStatus = data['status'] ?? 'pending_approval';
            var categories = List<String>.from(
                          data['vehicleCategories'] ?? const <String>[],
                        );
                        if (categories.isEmpty) {
                          final vehicle = data['vehicle'];
                          if (vehicle is String && vehicle.trim().isNotEmpty) {
                            categories.add(vehicle);
                          }
                        }

            setState(() {
              _driverVehicleCategories = categories;
              _driverStatus = newStatus;
              if (_driverStatus != 'approved' && _isOnline) {
                // Force offline
                _isOnline = false;
                _radarController.stop();
                _pendingRidesSub?.cancel();
                _pendingRidesSub = null;
                _availableScheduledSub?.cancel();
                _availableScheduledSub = null;
                _locationSub?.cancel();
                _locationHeartbeat?.cancel();
                _onlinePosition = null;
                _locationSub = null;
                LocationService().stopTracking();
                DatabaseService().updateDriverLocation(user.uid, 0, 0, false);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _driverStatus == 'suspended'
                          ? "Votre compte a été suspendu. Vous avez été déconnecté."
                          : "Votre compte est en cours d'examen. Vous avez été déconnecté.",
                    ),
                    backgroundColor: Colors.red,
                    duration: const Duration(seconds: 5),
                  ),
                );
              }
            });
            ReservationNotificationService().startListening(
              context,
              newStatus == 'approved' ? categories : const [],
            );
          }
        });
  }

  void _listenToReservations() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _availableScheduledSub = DatabaseService()
        .getAvailableScheduledRides(_driverVehicleCategories)
        .listen((rides) {
          if (mounted) {
            setState(() {
              _pendingReservations = rides
                  .where(
                    (ride) =>
                        _driverVehicleCategories.contains(ride['vehicleType']),
                  )
                  .length;
            });
          }
        });

    _myScheduledSub = DatabaseService()
        .getMyAcceptedScheduledRides(user.uid)
        .listen((rides) {
          if (mounted) {
            setState(() {
              _acceptedReservations = rides.length;
            });
          }
        });
  }

  void _toggleOnline() async {
    HapticFeedback.heavyImpact();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    if (!_isOnline) {
      if (_driverStatus != 'approved') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _driverStatus == 'suspended'
                    ? "Votre compte a été suspendu. Veuillez contacter le support."
                    : "Votre compte est en cours d'examen. Vous ne pouvez pas encore recevoir de courses.",
              ),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        }
        return;
      }

      unawaited(_fetchDailyQuestProgress());

      try {
        final doc = await FirebaseFirestore.instance
            .collection('drivers')
            .doc(user.uid)
            .get();
        if (doc.exists) {
          final data = doc.data() as Map<String, dynamic>;
          _driverVehicleType = data['vehicle'] ?? 'Berline';
                    _driverVehicleCategories = List<String>.from(
                      data['vehicleCategories'] ?? const <String>[],
                    );
                    if (_driverVehicleCategories.isEmpty) {
                      final vehicle = data['vehicle'];
                      if (vehicle is String && vehicle.trim().isNotEmpty) {
                        _driverVehicleCategories.add(vehicle);
                      }
                    }
        }
      } catch (e) {
        debugPrint('Failed to get driver vehicle: $e');
      }

      // Random selfie identity check (1 to 3 times per week) before going online.
      final selfieDue = await SelfieVerificationScreen.isCheckDue(user.uid);
      if (selfieDue && mounted) {
        final verified = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => const SelfieVerificationScreen(),
          ),
        );
        if (verified != true) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Vérification selfie requise pour passer en ligne.',
                ),
                backgroundColor: Colors.orange,
              ),
            );
          }
          return;
        }
      }

      // Going online
      final permStatus =
          await LocationService().checkAndRequestPermissionsDetailed();
      if (!permStatus.granted) {
        if (kIsWeb) {
          setState(() {
            _gpsStatus =
                permStatus.message ??
                'Localisation refusée. Touchez ici pour réessayer.';
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '${permStatus.message ?? "GPS indisponible."} Vous recevrez les propositions sans position GPS.',
                ),
              ),
            );
          }
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  permStatus.message ??
                      "Permissions GPS requises pour passer en ligne.",
                ),
              ),
            );
          }
          return;
        }
      } else {
        setState(() => _gpsStatus = 'Recherche du signal GPS...');
      }

      try {
        _onlinePosition = null;
        void publishPosition(Position pos) {
          if (!mounted) return;

          double lat = pos.latitude;
          double lng = pos.longitude;

          final newLoc = LatLng(lat, lng);
          _onlinePosition = newLoc;
          setState(() {
            _currentLocation = newLoc;
            _hasLocationFix = true;
          });
          if (_mapReady) {
            _animatedMapMove(newLoc, _mapController.camera.zoom);
          }
          if (_pipMapReady) {
            _pipMapController.move(newLoc, _pipMapController.camera.zoom);
          }
          DatabaseService()
              .updateDriverLocation(
                user.uid,
                lat,
                lng,
                true,
                vehicleType: _driverVehicleType,
                vehicleCategories: _driverVehicleCategories,
              )
              .then((_) {
                if (mounted && _gpsStatus != 'Position GPS transmise') {
                  setState(() => _gpsStatus = 'Position GPS transmise');
                }
              })
              .catchError((Object error) {
                debugPrint('Position update failed: $error');
                if (mounted) {
                  setState(() => _gpsStatus = 'Envoi GPS impossible : $error');
                }
              });
        }

        // Subscribe BEFORE startTracking() so early fixes/errors are never lost.
        await _locationSub?.cancel();
        _locationSub = LocationService().locationStream.listen(
          publishPosition,
          onError: (Object error) {
            if (mounted) {
              setState(() => _gpsStatus = 'GPS : $error (touchez pour réessayer)');
            }
          },
        );
        if (permStatus.granted) {
          await LocationService().startTracking();
        }
        final initialPosition = LocationService().currentPosition;
        if (initialPosition != null) publishPosition(initialPosition);
        _locationHeartbeat?.cancel();
        _locationHeartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
          final position = _onlinePosition;
          if (position == null) return;
          DatabaseService()
              .updateDriverLocation(
                user.uid,
                position.latitude,
                position.longitude,
                true,
                vehicleType: _driverVehicleType,
                vehicleCategories: _driverVehicleCategories,
              )
              .catchError(
                (Object error) => debugPrint('Position update failed: $error'),
              );
        });
      } catch (e) {
        debugPrint("==== ERREUR START TRACKING: $e ====");
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text("Erreur de localisation: $e")));
        }
        return;
      }
    }

    setState(() {
      _isOnline = !_isOnline;
      if (_isOnline) {
        _radarController.repeat();
        unawaited(_restoreActiveRideIfAny());

        _pendingRidesSub = DatabaseService()
            .getPendingRides(user.uid, _driverVehicleCategories)
            .listen((rides) {
              if (!mounted) return;
              _latestPendingRides = rides;
              if (_activeRideData != null) {
                if (_activeRideData?['status'] == 'in_progress') {
                  _maybePresentNextRideOffer(rides);
                }
                if (_radarRides.isNotEmpty) {
                  setState(() {
                    _radarRides = [];
                    _radarRidesNotifier.value = const [];
                  });
                }
                return;
              }
              if (rides.isNotEmpty) {
                Map<String, dynamic>? newRide;
                List<Map<String, dynamic>> radarList = [];

                for (var ride in rides) {
                  final rideId = ride['id'] as String;
                  final targetDriverId = ride['targetDriverId'] as String?;

                  // Filtrage Direction Maison
                  if (_isHomeModeActive &&
                      _homeAddress != null &&
                      _homeAddress!.isNotEmpty) {
                    final destName =
                        ride['destination']?['shortName']
                            ?.toString()
                            .toLowerCase() ??
                        '';
                    final homeLower = _homeAddress!.toLowerCase();
                    if (!destName.contains(homeLower) &&
                        !homeLower.contains(destName)) {
                      continue; // Skip this ride, it's not going towards home
                    }
                  }

                  if (targetDriverId == user.uid) {
                    if (!_driverVehicleCategories.contains(
                      ride['vehicleType'],
                    )) {
                      continue;
                    }
                    final dispatchTs = ride['adminDispatchAt'] as Timestamp?;
                    final dispatchMs = dispatchTs?.millisecondsSinceEpoch ?? 0;
                    final lastSeenDispatch = _seenDispatchVersions[rideId] ?? 0;
                    final isFreshAdminDispatch =
                        dispatchMs > 0 && dispatchMs > lastSeenDispatch;
                    if (!_seenRides.contains(rideId) || isFreshAdminDispatch) {
                      if (isFreshAdminDispatch) {
                        _seenDispatchVersions[rideId] = dispatchMs;
                        _rejectedFromRadarRides.remove(rideId);
                      }
                      newRide ??= ride;
                    }
                  } else if (targetDriverId == null) {
                    final categories = List<String>.from(
                      _driverVehicleCategories,
                    );
                    if (!categories.contains(ride['vehicleType'])) {
                      continue;
                    }
                    if (!_rejectedFromRadarRides.contains(rideId)) {
                      radarList.add(ride);
                    }
                  }
                }

                setState(() {
                  if (radarList.length > 5) {
                    radarList = radarList.sublist(0, 5);
                  }
                  _radarRides = radarList;
                  _radarRidesNotifier.value = List.from(radarList);
                  if (newRide != null && !_showIncomingRide) {
                    _showIncomingRide = true;
                    _currentRideData = newRide;
                    _seenRides.add(newRide['id']);
                    _radarController.stop();
                    _sheetController.forward();
                    _fetchRouteForRide(newRide);
                    // Déclencher l'alerte sonore et vibratoire
                    RideAlertService.instance.triggerIncomingRideAlert();
                  }
                });
              } else {
                setState(() {
                  _radarRides = [];
                  _radarRidesNotifier.value = [];
                });
                if (_showIncomingRide && !_acceptingRide && _activeRideData == null) {
                  _sheetController.reverse().then((_) {
                    if (mounted && !_acceptingRide) {
                      setState(() => _showIncomingRide = false);
                    }
                  });
                }
              }
            }, onError: (Object error) {
              debugPrint('Pending rides stream error: $error');
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Impossible de lire les courses : $error'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            });
      } else {
        _radarController.stop();
        _radarController.reset();
        _pendingRidesSub?.cancel();

        LocationService().stopTracking();
        _locationSub?.cancel();
        _locationHeartbeat?.cancel();
        _onlinePosition = null;

        // Retirer la position de la base
        DatabaseService().updateDriverLocation(user.uid, 0, 0, false);

        if (_showIncomingRide) {
          _sheetController.reverse().then((_) {
            if (mounted) setState(() => _showIncomingRide = false);
          });
        }
      }
    });
  }

  void _onRideDeclined() async {
    if (_acceptingRide) return;
    RideAlertService.instance.cancelRideNotification();
    if (_currentRideData != null) {
      final rideId = _currentRideData!['id'] as String?;
      if (rideId != null) {
        _seenRides.add(rideId);
        await _recordDeclinedRide(rideId);
      }
    }
    _sheetController.reverse().then((_) {
      if (mounted) {
        setState(() {
          _showIncomingRide = false;
          _currentRideData = null;
          _animatedMapMove(_currentLocation, 14.5);
          if (_isOnline) {
            _radarController.repeat();
          }
        });
      }
    });
  }

  Future<void> _onRideAccepted({Map<String, dynamic>? rideOverride}) async {
    final ride = rideOverride ?? _currentRideData;
    final rideId = ride?['id'] as String?;
    if (ride == null || rideId == null || _acceptingRide) return;
    if (_ridePoint(ride, pickup: true) == null ||
        _ridePoint(ride, pickup: false) == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Coordonnées de la course indisponibles.'),
          ),
        );
      }
      return;
    }

    setState(() => _acceptingRide = true);
    RideAlertService.instance.cancelRideNotification();
    Map<String, dynamic> result;
    try {
      result = await DatabaseService().acceptRide(rideId);
    } catch (error) {
      if (mounted) {
        setState(() => _acceptingRide = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible d’accepter la course : $error')),
        );
      }
      return;
    }

    if (!mounted) return;
    if (result['queued'] == true) {
      _sheetController.reset();
      setState(() {
        _showIncomingRide = false;
        _currentRideData = null;
        _acceptingRide = false;
      });
      _setQueuedRide(ride);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Course acceptée. Le guidage démarrera après la course en cours.',
          ),
        ),
      );
      return;
    }

    // Immediately close the incoming overlay without awaiting an animation
    // that could be canceled by a concurrent Firestore snapshot update.
    _sheetController.reset();
    setState(() {
      _showIncomingRide = false;
      _currentRideData = null;
      _acceptingRide = false;
    });
    await _openAcceptedRide({...ride, 'status': 'accepted'});
  }

  Future<void> _restoreActiveRideIfAny() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _activeRideData != null) return;
    try {
      final dispatchSnap = await FirebaseFirestore.instance
          .collection('driver_dispatch')
          .doc(user.uid)
          .get();
      final activeRideId = dispatchSnap.data()?['activeRideId'] as String?;
      if (activeRideId == null || activeRideId.isEmpty || !mounted) return;
      final ride = await DatabaseService().getRideById(activeRideId);
      if (!mounted || ride == null) return;
      final status = ride['status'] as String?;
      if (status != 'accepted' && status != 'arrived' && status != 'in_progress') {
        return;
      }
      if (_activeRideData != null) return;
      await _openAcceptedRide(ride);
    } catch (e) {
      debugPrint('Could not restore active ride: $e');
    }
  }

  Future<void> _openAcceptedRide(Map<String, dynamic> ride) async {
    if (_isOpeningRide) return;
    final rideId = ride['id'] as String?;
    final pickup = _ridePoint(ride, pickup: true);
    final destination = _ridePoint(ride, pickup: false);
    if (!mounted || rideId == null || pickup == null || destination == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible d’ouvrir la course : coordonnées manquantes.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    _isOpeningRide = true;
    setState(() {
      _activeRideData = {...ride, 'id': rideId};
      _currentPickup = pickup;
      _currentDestination = destination;
    });

    final initialApproach = <LatLng>[
      if (_hasLocationFix) _currentLocation,
      pickup,
    ];
    final initialTransit = <LatLng>[pickup, destination];

    String? nextRideId;
    try {
      nextRideId = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => ActiveRideScreen(
            approachRoute: initialApproach,
            transitRoute: initialTransit,
            rideId: rideId,
            clientId: ride['clientId'] as String? ?? '',
            rideData: ride,
            queuedRideListenable: _queuedRideNotifier,
            onStarted: () {
              if (mounted && _activeRideData?['id'] == rideId) {
                setState(() {
                  _activeRideData = {
                    ...(_activeRideData ?? <String, dynamic>{}),
                    'status': 'in_progress',
                  };
                });
                _maybePresentNextRideOffer(_latestPendingRides);
              }
            },
            onCompleted: (_) {
              if (mounted && _activeRideData?['id'] == rideId) {
                setState(() {
                  _activeRideData = {
                    ...(_activeRideData ?? <String, dynamic>{}),
                    'status': 'completed',
                  };
                });
              }
            },
          ),
        ),
      );
    } catch (e) {
      debugPrint('Failed to open ActiveRideScreen: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de l’ouverture de la course : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      _isOpeningRide = false;
    }

    if (!mounted) return;
    setState(() {
      _activeRideData = null;
    });
    _setQueuedRide(null);
    if (nextRideId != null) {
      final nextRide = await DatabaseService().getRideById(nextRideId);
      if (nextRide != null && mounted) {
        await _openAcceptedRide(nextRide);
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'La prochaine course est acceptée, mais ses informations sont indisponibles.',
            ),
          ),
        );
      }
    }
    if (mounted) unawaited(_fetchDailyQuestProgress());
  }

  void _acceptFromRadar(Map<String, dynamic> ride, BuildContext modalCtx) {
    if (ModalRoute.of(modalCtx)?.isCurrent == true) {
      Navigator.pop(modalCtx);
    }
    unawaited(_onRideAccepted(rideOverride: ride));
  }

  void _rejectFromRadar(Map<String, dynamic> ride, BuildContext modalCtx) {
    final rideId = ride['id'] as String;
    setState(() {
      _rejectedFromRadarRides.add(rideId);
      _radarRides.removeWhere((r) => r['id'] == rideId);
      _radarRidesNotifier.value = List.from(_radarRides);
    });
    // Si le radar est vide après refus, on ferme la bottom sheet
    if (_radarRides.isEmpty && ModalRoute.of(modalCtx)?.isCurrent == true) {
      Navigator.pop(modalCtx);
    }
  }

  void _clearAllRadar(BuildContext modalCtx) {
    setState(() {
      for (final ride in _radarRides) {
        _rejectedFromRadarRides.add(ride['id'] as String);
      }
      _radarRides.clear();
      _radarRidesNotifier.value = [];
    });
    if (ModalRoute.of(modalCtx)?.isCurrent == true) {
      Navigator.pop(modalCtx);
    }
  }

  void _showRadarSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RadarBottomSheet(
        ridesNotifier: _radarRidesNotifier,
        onAccept: (ride) => _acceptFromRadar(ride, ctx),
        onReject: (ride) => _rejectFromRadar(ride, ctx),
        onClose: () {
          if (ModalRoute.of(ctx)?.isCurrent == true) {
            Navigator.pop(ctx);
          }
        },
        onClearAll: () => _clearAllRadar(ctx),
      ),
    );
  }

  AnimationController? _mapMoveController;

  void _animatedMapMove(LatLng destLocation, double destZoom) {
    if (!mounted || !_mapReady) return;

    _mapMoveController?.dispose();
    _mapMoveController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );

    final latTween = Tween<double>(
      begin: _mapController.camera.center.latitude,
      end: destLocation.latitude,
    );
    final lngTween = Tween<double>(
      begin: _mapController.camera.center.longitude,
      end: destLocation.longitude,
    );
    final zoomTween = Tween<double>(
      begin: _mapController.camera.zoom,
      end: destZoom,
    );

    final Animation<double> animation = CurvedAnimation(
      parent: _mapMoveController!,
      curve: Curves.fastOutSlowIn,
    );

    _mapMoveController!.addListener(() {
      _mapController.move(
        LatLng(latTween.evaluate(animation), lngTween.evaluate(animation)),
        zoomTween.evaluate(animation),
      );
    });

    _mapMoveController!.forward();
  }

  Widget _buildMap(
    BuildContext context, {
    MapController? mapController,
    bool isPipMap = false,
  }) {
    final controller = mapController ?? _mapController;
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: _currentLocation,
        initialZoom: 14.5,
        onMapReady: () {
          if (isPipMap) {
            _pipMapReady = true;
            _pipMapController.move(_currentLocation, 14.5);
          } else {
            _mapReady = true;
            if (_currentRoute.isNotEmpty) {
              _fitMapToRoute();
            } else {
              _mapController.move(_currentLocation, 14.5);
            }
          }
        },
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
      ),
      children: [
        // Map tiles suited for driver (dynamic theme)
        ...buildGmhMapLayers(
          isDark: context.isDark,
          packageName: 'fr.gmhvtc.driver',
        ),

        // Route & Markers for incoming ride
        if (_showIncomingRide && _currentRoute.isNotEmpty)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _currentRoute,
                strokeWidth: 8,
                color: context.isDark ? Colors.black54 : Colors.black26,
              ),
              Polyline(
                points: _currentRoute,
                strokeWidth: 5,
                color: context.primary,
              ),
            ],
          ),

        if (_showIncomingRide &&
            _currentPickup != null &&
            _currentDestination != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _currentPickup!, // Pickup
                width: 24,
                height: 24,
                child: Container(
                  decoration: BoxDecoration(
                    color: context.online,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                ),
              ),
              Marker(
                point: _currentDestination!, // Dropoff
                width: 32,
                height: 32,
                child: Icon(Icons.place, color: context.primary, size: 32),
              ),
            ],
          ),

        // Driver Location Marker & Radar
        MarkerLayer(
          markers: [
            if (_hasLocationFix)
              Marker(
                point: _currentLocation,
                width: 200,
                height: 200,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Radar pulse (only when online)
                    if (_isOnline)
                      AnimatedBuilder(
                        animation: _radarController,
                        builder: (context, child) {
                          return Container(
                            width: 200 * _radarController.value,
                            height: 200 * _radarController.value,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.primary.withAlpha(
                                (100 * (1 - _radarController.value)).toInt(),
                              ),
                              border: Border.all(
                                color: context.primary.withAlpha(
                                  (255 * (1 - _radarController.value)).toInt(),
                                ),
                                width: 1,
                              ),
                            ),
                          );
                        },
                      ),

                    // Car icon
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: context.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: context.primary, width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(100),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.navigation,
                        color: context.primary,
                        size: 24,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return PipWidget(
      pipChild: Scaffold(
        backgroundColor: context.bg,
        body: _buildMap(
          context,
          mapController: _pipMapController,
          isPipMap: true,
        ),
      ),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: context.bg,
        drawer: _buildDrawer(context),
        body: Stack(
          children: [
            // ═══════ MAP ═══════
            _buildMap(context),

            // ═══════ CONFETTI ═══════
            Align(
              alignment: Alignment.topCenter,
              child: ConfettiWidget(
                confettiController: _confettiController,
                blastDirectionality: BlastDirectionality.explosive,
                emissionFrequency: 0.05,
                numberOfParticles: 20,
                maxBlastForce: 100,
                minBlastForce: 80,
                gravity: 0.2,
                colors: const [
                  Colors.green,
                  Colors.blue,
                  Colors.pink,
                  Colors.orange,
                  Colors.purple,
                ],
              ),
            ),

            if (_driverStatus != 'approved')
              Positioned(
                top: topPadding + 68,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: _driverStatus == 'suspended'
                        ? Colors.red.shade900
                        : Colors.orange.shade800,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(50),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _driverStatus == 'suspended'
                            ? Icons.block
                            : Icons.access_time,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _driverStatus == 'suspended'
                              ? "Compte suspendu. Contactez le support."
                              : "Compte en attente de vérification.",
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // ═══════ QUEST & SURGE BANNERS ═══════
            if (_isOnline)
              Positioned(
                top: _driverStatus != 'approved'
                    ? topPadding + 140
                    : topPadding + 68,
                left: 16,
                right: 16,
                child: Column(
                  children: [
                    // Quest Banner
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: context.surface.withAlpha(240),
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                          color: context.primary.withAlpha(50),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(20),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _questCompleted
                                    ? 'Quête terminée 🎉'
                                    : 'Quête du jour',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: context.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                _questCompleted
                                    ? 'Atteinte'
                                    : '+$_dailyQuestBonus€',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: AppTheme.success,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          if (!_questCompleted) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: _dailyQuestTarget > 0
                                    ? (_dailyRidesCompleted / _dailyQuestTarget)
                                          .clamp(0.0, 1.0)
                                    : 0.0,
                                backgroundColor: context.divider,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppTheme.success,
                                ),
                                minHeight: 8,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$_dailyRidesCompleted / $_dailyQuestTarget courses terminées',
                              style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ).animate().fadeIn().slideY(begin: -0.1, end: 0),
                  ],
                ),
              ),

            // ═══════ TOP BAR ═══════
            Positioned(
              top: topPadding + 12,
              left: 16,
              right: 16,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => _scaffoldKey.currentState?.openDrawer(),
                          child: GlassContainer(
                            borderRadius: 20,
                            padding: const EdgeInsets.all(8),
                            child: Icon(Icons.menu, color: context.textPrimary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Logo Column
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'GMH',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: context.primary,
                                    letterSpacing: 2,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'VTC',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w300,
                                    color: context.textPrimary,
                                    letterSpacing: 4,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'BY GMH MOTORS',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: context.textSecondary,
                                letterSpacing: 3,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),

                    // Controls (Profile, Status, Earnings, Theme)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // Profile & Status
                        GlassContainer(
                          borderRadius: 30,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: GestureDetector(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const ProfileScreen(),
                                ),
                              );
                            },
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: _isOnline
                                  ? context.online.withAlpha(40)
                                  : context.offline.withAlpha(40),
                              child: Icon(
                                Icons.person,
                                color: _isOnline
                                    ? context.online
                                    : context.offline,
                                size: 20,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(width: 8),

                        // Reservations
                        GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ReservationsScreen(),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: context.surface.withAlpha(240),
                              borderRadius: BorderRadius.circular(30),
                              border: Border.all(color: context.divider),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_month,
                                  color: context.textPrimary,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                if (_pendingReservations > 0) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.withAlpha(40),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.orange),
                                    ),
                                    child: Text(
                                      '$_pendingReservations',
                                      style: const TextStyle(
                                        color: Colors.orange,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.success.withAlpha(40),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppTheme.success),
                                  ),
                                  child: Text(
                                    '$_acceptedReservations',
                                    style: TextStyle(
                                      color: AppTheme.success,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(width: 8),
                        // Earnings
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            GestureDetector(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const EarningsScreen(),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: context.surface.withAlpha(240),
                                  borderRadius: BorderRadius.circular(30),
                                  border: Border.all(color: context.divider),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.account_balance_wallet,
                                      color: context.textSecondary,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Gains',
                                      style: TextStyle(
                                        color: context.textPrimary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // ═══════ RADAR BUTTON ═══════
            if (_isOnline && _radarRides.isNotEmpty && !_showIncomingRide)
              Positioned(
                bottom: bottomPadding + 144, // Au-dessus de la barre GPS
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: _showRadarSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: context.primary,
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(
                            color: context.primary.withAlpha(80),
                            blurRadius: 15,
                            spreadRadius: 2,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.radar,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'RADAR (${_radarRides.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            if (_isOnline)
              Positioned(
                bottom: bottomPadding + 92,
                left: 20,
                right: 20,
                child: Material(
                  color: _gpsStatus == 'Position GPS transmise'
                      ? Colors.green.shade800
                      : Colors.black87,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() => _gpsStatus = 'Recherche du signal GPS...');
                      if (LocationService().isTracking) {
                        unawaited(LocationService().retryInitialPosition());
                      } else {
                        unawaited(LocationService().startTracking());
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        _gpsStatus,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
            // ═══════ BOTTOM BUTTON (ONLINE TOGGLE) ═══════
            Positioned(
              bottom: bottomPadding + 20,
              left: 20,
              right: 20,
              child: SlideActionButton(
                onSlideComplete: _toggleOnline,
                text: kIsWeb
                    ? (_isOnline ? 'PASSER HORS LIGNE' : 'PASSER EN LIGNE')
                    : (_isOnline
                          ? 'GLISSER POUR HORS LIGNE'
                          : 'GLISSER POUR EN LIGNE'),
                baseColor: _isOnline
                    ? context.offline.withAlpha(200)
                    : context.online.withAlpha(200),
                slideColor: _isOnline ? context.offline : context.online,
                icon: _isOnline ? Icons.power_settings_new : Icons.radar,
              ),
            ),

            // ═══════ SAFETY SHIELD BUTTON ═══════
            if (!_showIncomingRide)
              Positioned(
                left: 20,
                bottom: bottomPadding + (_isOnline ? 140 : 100),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    SafetyToolsSheet.show(
                      context,
                      activeRide: _activeRideData,
                      currentLat: _currentLocation.latitude,
                      currentLng: _currentLocation.longitude,
                      isOnline: _isOnline,
                    );
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.blueAccent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.blueAccent.withAlpha(110),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.shield,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),

            // ═══════ GPS BUTTON ═══════
            // ═══════ HOME MODE BUTTON ═══════
            if (_isOnline && !_showIncomingRide)
              Positioned(
                bottom: bottomPadding + 260,
                right: 20,
                child: GestureDetector(
                  onTap: () async {
                    if (_isHomeModeActive) {
                      setState(() {
                        _isHomeModeActive = false;
                        _homeAddress = null;
                      });
                      HapticFeedback.mediumImpact();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: const Text(
                            'Mode Direction Maison désactivé',
                          ),
                          backgroundColor: context.primary,
                          behavior: SnackBarBehavior.floating,
                          duration: const Duration(seconds: 2),
                          margin: const EdgeInsets.all(16),
                        ),
                      );
                    } else {
                      // Ask for address
                      TextEditingController controller =
                          TextEditingController();
                      final address = await showDialog<String>(
                        context: context,
                        builder: (context) {
                          return AlertDialog(
                            title: const Text('Direction Maison'),
                            content: TextField(
                              controller: controller,
                              decoration: const InputDecoration(
                                hintText: 'Entrez votre ville/quartier',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Annuler'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(context, controller.text),
                                child: const Text('Valider'),
                              ),
                            ],
                          );
                        },
                      );
                      if (address != null && address.trim().isNotEmpty) {
                        setState(() {
                          _isHomeModeActive = true;
                          _homeAddress = address.trim();
                        });
                        HapticFeedback.mediumImpact();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Mode Direction Maison activé vers "$_homeAddress"',
                            ),
                            backgroundColor: AppTheme.success,
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(seconds: 2),
                            margin: const EdgeInsets.all(16),
                          ),
                        );
                      }
                    }
                  },
                  child: GlassContainer(
                    borderRadius: 30,
                    padding: const EdgeInsets.all(12),
                    child: Icon(
                      Icons.home_work,
                      color: _isHomeModeActive
                          ? AppTheme.success
                          : context.textPrimary,
                      size: 24,
                    ),
                  ),
                ),
              ),

            Positioned(
              right: 20,
              bottom: bottomPadding +
                  (_showIncomingRide ? 350 : (_isOnline ? 140 : 100)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () {
                      unawaited(
                        applyThemePreference(
                          context.isDark ? 'light' : 'dark',
                        ),
                      );
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: context.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: context.divider),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(50),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        context.isDark ? Icons.light_mode : Icons.dark_mode,
                        color: context.primary,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      if (_isOnline) {
                        setState(() => _gpsStatus = 'Recherche du signal GPS...');
                        if (LocationService().isTracking) {
                          unawaited(LocationService().retryInitialPosition());
                        } else {
                          unawaited(LocationService().startTracking());
                        }
                      } else {
                        unawaited(
                          LocationService().retryInitialPosition().catchError((_) {}),
                        );
                      }
                      _animatedMapMove(_currentLocation, 14.5);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: context.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: context.divider),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(50),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.my_location,
                        color: context.primary,
                        size: 22,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ═══════ ACTIVE RIDE BANNER (SAFETY NET) ═══════
            if (_activeRideData != null && !_showIncomingRide)
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPadding + 92,
                child: Material(
                  color: context.online,
                  borderRadius: BorderRadius.circular(16),
                  elevation: 6,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      final ride = _activeRideData;
                      if (ride != null) unawaited(_openAcceptedRide(ride));
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.navigation_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Course en cours — Reprendre le guidage',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // ═══════ INCOMING RIDE SHEET ═══════
            if (_showIncomingRide && _currentRideData != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(_sheetAnimation),
                  child: IncomingRideSheet(
                    key: ValueKey('incoming_${_currentRideData!['id']}'),
                    rideData: _currentRideData!,
                    isAccepting: _acceptingRide,
                    onAccept: _onRideAccepted,
                    onDecline: _onRideDeclined,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _signOutFromDrawer() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Se déconnecter',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Voulez-vous vraiment vous déconnecter de votre compte chauffeur ?',
          style: TextStyle(color: context.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: context.offline,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Se déconnecter',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      LocationService().stopTracking();
      if (uid != null) {
        await FirebaseFirestore.instance
            .collection('driver_locations')
            .doc(uid)
            .delete()
            .catchError((_) {});
      }
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _buildDrawerItem(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: Icon(icon, color: context.primary, size: 28),
      title: Text(
        title,
        style: TextStyle(
          color: context.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
      trailing: Icon(
        Icons.arrow_forward_ios,
        color: context.textSecondary.withValues(alpha: 0.5),
        size: 16,
      ),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      backgroundColor: context.bg,
      child: Column(
        children: [
          FutureBuilder<DocumentSnapshot>(
            future: FirebaseFirestore.instance
                .collection('drivers')
                .doc(FirebaseAuth.instance.currentUser?.uid)
                .get(),
            builder: (context, snapshot) {
              String name = 'Chauffeur VIP';
              double rating = 5.0;
              String vehicle = 'Berline';
              LinearGradient gradient = AppTheme.getPrimaryGradient(context);

              if (snapshot.hasData && snapshot.data!.exists) {
                final data = snapshot.data!.data() as Map<String, dynamic>;
                name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
                    .trim()
                    .toUpperCase();
                rating = (data['rating'] ?? 5.0).toDouble();
                vehicle = data['vehicle'] ?? 'Berline';
                final banner = data['bannerPreset'] ?? 'Bleu Minuit';

                switch (banner) {
                  case 'Or Couchant':
                    gradient = const LinearGradient(
                      colors: [Colors.orangeAccent, Colors.redAccent],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    break;
                  case 'Vert Émeraude':
                    gradient = const LinearGradient(
                      colors: [Colors.green, Colors.teal],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    break;
                  case 'Carbone':
                    gradient = const LinearGradient(
                      colors: [Color(0xFF232526), Color(0xFF414345)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    break;
                  case 'Bleu Minuit':
                  default:
                    gradient = const LinearGradient(
                      colors: [
                        Color(0xFF0F2027),
                        Color(0xFF203A43),
                        Color(0xFF2C5364),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                }
              }

              if (name.isEmpty) name = 'CHAUFFEUR VIP';

              return Container(
                padding: EdgeInsets.only(
                  top: MediaQuery.of(context).padding.top + 20,
                  bottom: 20,
                  left: 24,
                  right: 24,
                ),
                decoration: BoxDecoration(
                  gradient: gradient,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 5,
                              ),
                            ],
                          ),
                          child: CircleAvatar(
                            radius: 35,
                            backgroundColor: context.surface,
                            child: Icon(
                              Icons.person,
                              size: 40,
                              color: context.primary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.star,
                                color: Colors.amberAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                rating.toStringAsFixed(1),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Véhicule: $vehicle',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10),
              children: [
                _buildDrawerItem(
                  Icons.history,
                  'Mes Courses & Gains',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const HistoryScreen()),
                  ),
                ),
                StreamBuilder<List<Map<String, dynamic>>>(
                  stream: DatabaseService().getAvailableScheduledRides(
                    _driverVehicleCategories,
                  ),
                  builder: (context, snapshot) {
                    final count = (snapshot.data ?? [])
                        .where(
                          (ride) => _driverVehicleCategories.contains(
                            ride['vehicleType'],
                          ),
                        )
                        .length;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 4,
                      ),
                      leading: Icon(
                        Icons.calendar_month,
                        color: context.primary,
                        size: 28,
                      ),
                      title: Row(
                        children: [
                          Text(
                            'Réservations',
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (count > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: context.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$count',
                                style: TextStyle(
                                  color: context.surface,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      trailing: Icon(
                        Icons.arrow_forward_ios,
                        color: context.textSecondary.withValues(alpha: 0.5),
                        size: 16,
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ReservationsScreen(),
                          ),
                        );
                      },
                    );
                  },
                ),
                _buildDrawerItem(
                  Icons.person,
                  'Mon Profil',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ProfileScreen()),
                  ),
                ),
                _buildDrawerItem(
                  Icons.bar_chart_rounded,
                  'Tendances de la demande',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DemandTrendsScreen(),
                    ),
                  ),
                ),
                _buildDrawerItem(
                  Icons.tune_rounded,
                  'Préférences de courses',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RidePreferencesScreen(
                        allowedCategories: _driverVehicleCategories,
                      ),
                    ),
                  ),
                ),
                _buildDrawerItem(
                  Icons.description_outlined,
                  'Bon de commande VTC',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => BonDeCommandeScreen(
                        activeRide: _activeRideData,
                      ),
                    ),
                  ),
                ),
                _buildDrawerItem(
                  Icons.inbox_outlined,
                  'Boîte de réception',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const InboxScreen()),
                  ),
                ),
                _buildDrawerItem(
                  Icons.card_giftcard_rounded,
                  'Parrainage',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DriverReferralScreen(),
                    ),
                  ),
                ),
                _buildDrawerItem(
                  Icons.help_outline,
                  'Aide et assistance',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DriverHelpScreen()),
                  ),
                ),
                const Divider(height: 30),
                _buildDrawerItem(
                  Icons.settings,
                  'Paramètres',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                ),
                _buildDrawerItem(
                  Icons.gavel_rounded,
                  'Mentions Légales',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalScreen()),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        unawaited(_signOutFromDrawer());
                      },
                      icon: Icon(Icons.logout_rounded, color: context.offline),
                      label: Text(
                        'Se déconnecter',
                        style: TextStyle(
                          color: context.offline,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: context.offline.withAlpha(140)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'GMH Driver v1.0.5',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
