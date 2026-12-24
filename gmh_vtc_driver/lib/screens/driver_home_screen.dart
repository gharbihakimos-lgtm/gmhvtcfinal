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
  bool _isMapDark = false;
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

  late AnimationController _radarController;
  late AnimationController _sheetController;
  late Animation<double> _sheetAnimation;

  Map<String, dynamic>? _currentRideData;
  StreamSubscription? _pendingRidesSub;
  StreamSubscription<DocumentSnapshot>? _driverSub;
  String _driverStatus = 'pending_approval';

  Set<String> _seenRides = {};
  Set<String> _rejectedFromRadarRides = {};
  List<Map<String, dynamic>> _radarRides = [];
  final ValueNotifier<List<Map<String, dynamic>>> _radarRidesNotifier =
      ValueNotifier([]);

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
    ReservationNotificationService().stopListening();
    TipNotificationService().stopListening();
    _radarController.dispose();
    _sheetController.dispose();
    _confettiController.dispose();
    _mapMoveController?.dispose();
    _mapMoveController = null;
    _radarRidesNotifier.dispose();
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

      // Going online
      final hasPerms = await LocationService().checkAndRequestPermissions();
            if (!hasPerms) {
              if (kIsWeb) {
                // Sur web, la permission navigateur peut être refusée/manquée :
                // le chauffeur doit tout de même pouvoir recevoir des propositions.
                // La position GPS restera "en attente" tant que ce n'est pas autorisé.
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'GPS indisponible : vous recevrez les propositions sans position GPS. Autorisez la localisation si possible.'),
                    ),
                  );
                }
              } else {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Permissions GPS requises pour passer en ligne."),
                    ),
                  );
                }
                return;
              }
            }

      try {
        _onlinePosition = null;
        await LocationService().startTracking();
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
                if (mounted)
                  setState(() => _gpsStatus = 'Envoi GPS impossible : $error');
              });
        }

        _locationSub = LocationService().locationStream.listen(
          publishPosition,
          onError: (Object error) {
            if (mounted)
              setState(() => _gpsStatus = 'GPS indisponible : $error');
          },
        );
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

        _pendingRidesSub = DatabaseService()
            .getPendingRides(user.uid, _driverVehicleCategories)
            .listen((rides) {
              if (!mounted) return;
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
                    if (!_seenRides.contains(rideId)) {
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
                if (_showIncomingRide) {
                  _sheetController.reverse().then((_) {
                    if (mounted) setState(() => _showIncomingRide = false);
                  });
                }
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
    RideAlertService.instance.cancelRideNotification();
    if (_currentRideData != null) {
      final rideId = _currentRideData!['id'];
      _seenRides.add(rideId);

      // Mettre à jour Firestore pour proposer au chauffeur suivant ou envoyer au radar
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final driverId = user.uid;
        try {
          final docRef = FirebaseFirestore.instance
              .collection('rides')
              .doc(rideId);
          final docSnap = await docRef.get();
          if (docSnap.exists) {
            final data = docSnap.data() as Map<String, dynamic>;
            final declinedDrivers = List<String>.from(
              data['declinedDrivers'] ?? [],
            );

            if (!declinedDrivers.contains(driverId)) {
              declinedDrivers.add(driverId);
            }

            // L'application client gère maintenant le passage au chauffeur suivant (timeout de 15s)
            // On se contente d'ajouter ce chauffeur aux refusés
            await docRef.update({'declinedDrivers': declinedDrivers});
          }
        } catch (e) {
          debugPrint("==== ERREUR MISE A JOUR DECLINE: $e ====");
        }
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

  void _onRideAccepted() async {
    if (_currentPickup == null || _currentDestination == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Coordonnées de la course indisponibles.'),
          ),
        );
      }
      return;
    }
    RideAlertService.instance.cancelRideNotification();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && _currentRideData != null) {
      final driverRating = await DatabaseService().getUserAverageRating(
        user.uid,
      );
      final driverName = user.email?.split('@')[0] ?? 'Chauffeur';

      final settingsDoc = await FirebaseFirestore.instance
          .collection('users_driver')
          .doc(user.uid)
          .get();
      final requirePinCode = settingsDoc.data()?['requirePinCode'] ?? false;

      await DatabaseService().updateRideStatus(
        _currentRideData!['id'],
        'accepted',
        driverId: user.uid,
        driverName: driverName,
        driverRatingDisplay: driverRating,
        requirePinCode: requirePinCode,
      );
    }

    _sheetController.reverse().then((_) {
      if (mounted) {
        setState(() {
          _showIncomingRide = false;
        });
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ActiveRideScreen(
              approachRoute: _approachRoute.isNotEmpty
                  ? _approachRoute
                  : [_currentPickup!],
              transitRoute: _transitRoute.isNotEmpty
                  ? _transitRoute
                  : [_currentDestination!],
              rideId: _currentRideData!['id'],
              clientId: _currentRideData!['clientId'],
              rideData: _currentRideData!,
            ),
          ),
        ).then((_) {
          if (mounted) {
            _fetchDailyQuestProgress();
          }
        });
      }
    });
  }

  void _acceptFromRadar(Map<String, dynamic> ride) async {
    Navigator.pop(context);
    setState(() {
      _currentRideData = ride;
    });
    await _fetchRouteForRide(ride);
    _onRideAccepted();
  }

  void _rejectFromRadar(Map<String, dynamic> ride) {
    final rideId = ride['id'] as String;
    setState(() {
      _rejectedFromRadarRides.add(rideId);
      _radarRides.removeWhere((r) => r['id'] == rideId);
      _radarRidesNotifier.value = List.from(_radarRides);
    });
    // Si le radar est vide après refus, on ferme la bottom sheet
    if (_radarRides.isEmpty) {
      Navigator.pop(context);
    }
  }

  void _clearAllRadar() {
    setState(() {
      for (final ride in _radarRides) {
        _rejectedFromRadarRides.add(ride['id'] as String);
      }
      _radarRides.clear();
      _radarRidesNotifier.value = [];
    });
    Navigator.pop(context);
  }

  void _showRadarSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RadarBottomSheet(
        ridesNotifier: _radarRidesNotifier,
        onAccept: _acceptFromRadar,
        onReject: _rejectFromRadar,
        onClose: () => Navigator.pop(ctx),
        onClearAll: _clearAllRadar,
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
          isDark: _isMapDark,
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
                            const SizedBox(width: 8),
                            // Theme Toggle
                            GestureDetector(
                              onTap: () {
                                themeNotifier.value = context.isDark
                                    ? ThemeMode.light
                                    : ThemeMode.dark;
                              },
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: context.surface.withAlpha(240),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: context.divider),
                                ),
                                child: Icon(
                                  context.isDark
                                      ? Icons.light_mode
                                      : Icons.dark_mode,
                                  color: context.primary,
                                  size: 18,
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
                bottom: bottomPadding + 100, // Au-dessus du slider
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
                bottom: bottomPadding + 88,
                left: 20,
                right: 20,
                child: Material(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(12),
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

            // ═══════ GPS BUTTON ═══════
            // ═══════ HOME MODE BUTTON ═══════
            if (_isOnline)
              Positioned(
                bottom: MediaQuery.of(context).padding.bottom + 90,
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
              bottom: bottomPadding + (_showIncomingRide ? 350 : 100),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _isMapDark = !_isMapDark;
                      });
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
                        _isMapDark ? Icons.light_mode : Icons.dark_mode,
                        color: context.primary,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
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
                    key: UniqueKey(), // Re-init timer each time
                    rideData: _currentRideData!,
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
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'GMH Driver v1.0.0',
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
