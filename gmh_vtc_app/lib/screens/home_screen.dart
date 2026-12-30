import '../services/promo_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math' as math;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import '../models/place.dart';
import '../models/route_info.dart';
import '../services/database_service.dart';
import '../services/routing_service.dart';
import '../services/pricing_service.dart';
import '../utils/address_utils.dart';
import '../services/geocoding_service.dart';
import 'package:haptic_feedback/haptic_feedback.dart';
import 'package:geolocator/geolocator.dart';
import '../widgets/premium_button.dart';
import '../widgets/premium_card.dart';
import '../widgets/map_layers.dart';
import '../widgets/active_ride_bottom_sheet.dart' as bottom_sheet;
import '../widgets/rating_dialog.dart';
import '../widgets/safety_check_sheet.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ride_chat_screen.dart';
import '../widgets/notification_overlay.dart';
import 'search_screen.dart';
import 'profile_screen.dart';
import 'history_screen.dart';
import 'payment_methods_screen.dart';
import 'referral_screen.dart';
import 'legal_screen.dart';
import 'help_screen.dart';
import '../widgets/schedule_bottom_sheet.dart';
import '../services/client_notification_service.dart';
import '../services/push_notification_service.dart';
import '../services/quote_service.dart';

enum RideState {
  initial,
  route_calculated,
  searching,
  accepted,
  arrived,
  in_progress,
  completed
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final MapController _mapController = MapController();
  bool _mapReady = false;
  User? get user => FirebaseAuth.instance.currentUser;

  Place? _pickup;
  Place? _destination;
  List<Place> _stops = [];
  RouteInfo? _routeInfo;

  VehicleOption _selectedVehicle = PricingService.vehicleOptions.first;
  RideState _rideState = RideState.initial;
  String? _currentRideId;
  Map<String, dynamic>? _currentRideData;

  int _groupPassengers = 7;
  String? _resolvedClientName;
  String? _currentGroupId;
  List<Map<String, dynamic>> _activeRides = [];
  final PageController _carouselController =
      PageController(viewportFraction: 0.92);
  Map<String, dynamic> _favorites = {};

  List<Map<String, dynamic>> _availableDrivers = [];
  StreamSubscription? _driversSub;
  Timer? _driverFreshnessTimer;

  bool _isRecentDriver(Map<String, dynamic> driver) {
    final updatedAt = driver['updatedAt'];
    return updatedAt is Timestamp &&
        DateTime.now().difference(updatedAt.toDate()) <=
            const Duration(seconds: 90);
  }

  Future<bool> _getClientRequirePin() async {
    if (user == null) return false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      return doc.data()?['requirePinCode'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _getClientDisplayName() async {
    final authName = (user?.displayName ?? '').trim();
    if (authName.isNotEmpty) return authName;
    if ((_resolvedClientName ?? '').isNotEmpty) return _resolvedClientName;
    if (user == null) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      final data = doc.data();
      if (data != null) {
        final full =
            '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'.trim();
        if (full.isNotEmpty) {
          _resolvedClientName = full;
          return full;
        }
      }
    } catch (_) {}
    return null;
  }

  double? _driverLat;
  double? _driverLng;
  List<LatLng> _driverApproachPoints = [];
  DateTime? _lastApproachRouteFetch;
  LatLng? _lastApproachDriverPos;
  bool _fetchingApproachRoute = false;
  StreamSubscription<DocumentSnapshot>? _rideStatusSub;
  final Map<String, StreamSubscription> _groupMessageSubs = {};
  final Set<String> _unreadRideIds = {};
  StreamSubscription<QuerySnapshot>? _groupStatusSub;
  StreamSubscription<QuerySnapshot>? _messagesSub;
  bool _isFirstMessagesLoad = true;

  // Animation pour les courses de groupe
  Map<String, LatLng> _oldGroupDriverPositions = {};
  Map<String, LatLng> _newGroupDriverPositions = {};
  AnimationController? _groupDriverMoveController;

  late AnimationController _pulseController;
  AnimationController? _driverMoveController;
  LatLng? _oldDriverPos;
  LatLng? _newDriverPos;

  final Set<String> _ratingShownRides = {};
  final Set<String> _safetyPromptedRides = {};
  int _unpaidDebtCents = 0;
  StreamSubscription<DocumentSnapshot>? _userDocSub;

  String _paymentMethod = 'Carte bancaire';
  String? _previousNonGroupPaymentMethod;
  String? _currentPaymentIntentId;
  RideQuote? _quote;
  String? _appliedPromo;
  String? _appliedPromoId;
  double _promoDiscount = 0.0;
  final TextEditingController _promoController = TextEditingController();

  static const _quickDestinations = <(String, IconData, Place)>[
    (
      'Gare',
      Icons.train_rounded,
      Place(
          displayName: 'Place de la Gare, 35000 Rennes',
          address: 'Place de la Gare, 35000 Rennes',
          lat: 48.1033846,
          lng: -1.6724291)
    ),
    (
      'Centre-ville',
      Icons.location_city_rounded,
      Place(
          displayName: 'Place de la Mairie, 35000 Rennes',
          address: 'Place de la Mairie, 35000 Rennes',
          lat: 48.1113630,
          lng: -1.6794252)
    ),
    (
      'Aéroport',
      Icons.flight_rounded,
      Place(
          displayName: 'Rue de la Buhotière, 35136 Saint-Jacques-de-la-Lande',
          address: 'Rue de la Buhotière, 35136 Saint-Jacques-de-la-Lande',
          lat: 48.0689094,
          lng: -1.7301868)
    ),
    (
      'Parc Expo',
      Icons.event_rounded,
      Place(
          displayName: 'Rue Jules Vallès, 35136 Saint-Jacques-de-la-Lande',
          address: 'Rue Jules Vallès, 35136 Saint-Jacques-de-la-Lande',
          lat: 48.0603630,
          lng: -1.7311410)
    ),
  ];

  Future<void> _selectQuickDestination(Place place) async {
    setState(() {
      _destination = place;
      _routeInfo = null;
      _rideState = RideState.initial;
    });
    await _calculateRoute();
  }

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    _getCurrentLocation();

    _driversSub =
        DatabaseService().getAvailableDriverLocations().listen((drivers) {
      if (mounted) setState(() => _availableDrivers = drivers);
    });
    _driverFreshnessTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _availableDrivers.isNotEmpty) setState(() {});
    });

    if (user != null) {
      ClientNotificationService().initialize(user!.uid, context);
      PushNotificationService().setForegroundHandler((message) {
        final notification = message.notification;
        if (!mounted || notification == null) return;
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.alert);
        NotificationOverlay.show(
          context,
          title: notification.title ?? 'GMH VTC',
          message: notification.body ?? '',
          icon: Icons.notifications_active,
          iconColor: Colors.amber,
          onTap: () {},
        );
      });
      PushNotificationService().saveFCMToken();
      _userDocSub = FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .snapshots()
          .listen((snap) {
        if (!mounted) return;
        final debt = ((snap.data()?['unpaidDebtCents'] as num?) ?? 0).toInt();
        if (debt != _unpaidDebtCents) {
          setState(() => _unpaidDebtCents = debt);
        }
      });
    }

    PricingService.startListening();
    PricingService.configVersion.addListener(_onPricingConfigChanged);

    _loadDefaultPayment();
    _loadFavorites();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (kIsWeb) {
        _handleWebCheckoutReturn();
      }
      _checkPendingSafetyCheck();
    });
  }

  static const String _webCheckoutDraftKey = 'pending_web_checkout_ride_v1';
  static const String _webDestChangeDraftKey = 'pending_web_dest_change_v1';

  Future<void> _checkPendingSafetyCheck() async {
    if (user == null || !mounted) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('rides')
          .where('clientId', isEqualTo: user!.uid)
          .where('status', isEqualTo: 'completed')
          .where('paymentReviewStatus', isEqualTo: 'pending_admin_review')
          .limit(5)
          .get();
      if (!mounted || snap.docs.isEmpty) return;
      for (final doc in snap.docs) {
        final data = doc.data();
        if (data['safetyCheckClientResponse'] != null) continue;
        if (_safetyPromptedRides.contains(doc.id)) continue;
        _safetyPromptedRides.add(doc.id);
        await SafetyCheckSheet.show(
          context,
          rideId: doc.id,
          role: 'client',
          reason: data['safetyCheckReason'] as String?,
          dropoffDistanceMeters:
              (data['dropoffDistanceMeters'] as num?)?.toInt(),
          onDone: () {},
        );
        break;
      }
    } catch (e) {
      debugPrint('checkPendingSafetyCheck failed: $e');
    }
  }

  Future<void> _handleWebCheckoutReturn() async {
    final params = Uri.base.queryParameters;
    final destCheckout = params['dest_checkout'];
    if (destCheckout != null) {
      final prefs = await SharedPreferences.getInstance();
      if (destCheckout == 'cancel') {
        await prefs.remove(_webDestChangeDraftKey);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Supplément annulé. La destination initiale est conservée.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }
      if (destCheckout == 'success') {
        final sessionId = params['session_id'];
        final raw = prefs.getString(_webDestChangeDraftKey);
        await prefs.remove(_webDestChangeDraftKey);
        if (sessionId != null && sessionId.isNotEmpty && raw != null && user != null) {
          try {
            final draft = Map<String, dynamic>.from(jsonDecode(raw) as Map);
            final rideId = draft['rideId'] as String;
            final dest = Map<String, dynamic>.from(draft['destination'] as Map);
            final res = await FirebaseFunctions.instanceFor(region: 'europe-west1')
                .httpsCallable('confirmRideDestinationChange')
                .call({
              'rideId': rideId,
              'destination': dest,
              'checkoutSessionId': sessionId,
            });
            final data = Map<String, dynamic>.from(res.data as Map);
            final newPrice = (data['newPrice'] as num?)?.toDouble() ?? 0.0;
            if (mounted) {
              _currentRideId = rideId;
              _destination = Place(
                displayName: dest['address']?.toString() ?? '',
                address: dest['address']?.toString() ?? '',
                lat: (dest['lat'] as num).toDouble(),
                lng: (dest['lng'] as num).toDouble(),
              );
              _listenToRideStatus(rideId);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Destination mise à jour — nouveau tarif : ${newPrice.toStringAsFixed(2)} €',
                  ),
                  backgroundColor: const Color(0xFF10B981),
                ),
              );
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Erreur lors de la validation du supplément : $e'),
                  backgroundColor: Colors.redAccent,
                ),
              );
            }
          }
        }
        return;
      }
    }

    final checkoutStatus = params['checkout'];
    if (checkoutStatus == null) return;

    final prefs = await SharedPreferences.getInstance();
    if (checkoutStatus == 'cancel') {
      await prefs.remove(_webCheckoutDraftKey);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Paiement annulé. Votre course n\'a pas été commandée.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    if (checkoutStatus != 'success') return;
    final sessionId = params['session_id'];
    final draftRaw = prefs.getString(_webCheckoutDraftKey);
    if (sessionId == null ||
        sessionId.isEmpty ||
        draftRaw == null ||
        user == null) {
      return;
    }

    await prefs.remove(_webCheckoutDraftKey);

    try {
      final verifyRes =
          await FirebaseFunctions.instanceFor(region: 'europe-west1')
              .httpsCallable('verifyWebCheckoutSession')
              .call({'sessionId': sessionId});
      final data = Map<String, dynamic>.from(verifyRes.data as Map);
      if (data['verified'] != true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content:
                  Text('Le paiement n\'a pas encore été validé par Stripe.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }
      if (data['alreadyUsed'] == true) {
        final existingId = data['existingRideId'] as String?;
        if (existingId != null && mounted) {
          _currentRideId = existingId;
          setState(() => _rideState = RideState.searching);
          _listenToRideStatus(existingId);
        }
        return;
      }

      final paymentIntentId = data['paymentIntentId'] as String;
      final draft = Map<String, dynamic>.from(jsonDecode(draftRaw) as Map);
      final otpCode = (1000 + math.Random().nextInt(9000)).toString();
      final requirePinCode = await _getClientRequirePin();
      final resolvedClientName = await _getClientDisplayName();

      // Compute eligible online drivers sorted by proximity right after Stripe redirect.
      final pLat = (draft['pickupLat'] as num?)?.toDouble() ?? 0.0;
      final pLng = (draft['pickupLng'] as num?)?.toDouble() ?? 0.0;
      final vType = (draft['vehicleType'] ?? '').toString();
      List<String> vProposedDrivers = [];
      try {
        final driverSnap = await FirebaseFirestore.instance
            .collection('driver_locations')
            .get();
        final freshDrivers = driverSnap.docs
            .map((d) => {...d.data(), 'driverId': d.data()['driverId'] ?? d.id})
            .where((driver) {
              if (!_isRecentDriver(driver)) return false;
              final categories = List<String>.from(
                driver['vehicleCategories'] ?? const <String>[],
              );
              return categories.contains(vType);
            })
            .toList();
      final distanceCalc = const Distance();
      final rand = math.Random();
      final scoredDrivers = freshDrivers.map((d) {
        final dLat = (d['latitude'] as num?)?.toDouble() ?? 0;
        final dLng = (d['longitude'] as num?)?.toDouble() ?? 0;
        final km = distanceCalc.as(
          LengthUnit.Meter,
          LatLng(pLat, pLng),
          LatLng(dLat, dLng),
        ) / 1000.0;
        // Bucket drivers within ~500m of each other for fair dispatch.
        final bucket = (km / 0.5).floor();
        return (id: d['driverId'] as String?, bucket: bucket, tie: rand.nextDouble());
      }).where((e) => e.id != null && e.id!.isNotEmpty).toList();
      scoredDrivers.sort((a, b) {
        final cmp = a.bucket.compareTo(b.bucket);
        return cmp != 0 ? cmp : a.tie.compareTo(b.tie);
      });
      vProposedDrivers = scoredDrivers.map((e) => e.id!).toList();
      } catch (e) {
        debugPrint('Web checkout driver lookup failed: $e');
      }
      final vTargetDriverId =
          vProposedDrivers.isNotEmpty ? vProposedDrivers.first : null;

      final rideData = {
        'userId': user!.uid,
        'clientId': user!.uid,
        if (resolvedClientName != null && resolvedClientName.isNotEmpty)
          'clientName': resolvedClientName,
        'status': 'pending',
        'pickupAddress': draft['pickupAddress'],
        'pickupLat': draft['pickupLat'],
        'pickupLng': draft['pickupLng'],
        'pickup': draft['pickup'],
        'destination': draft['destination'],
        'dropoff': draft['destination'],
        'destinationAddress': draft['destinationAddress'],
        'destinationLat': draft['destinationLat'],
        'destinationLng': draft['destinationLng'],
        'vehicleType': draft['vehicleType'],
        'price': draft['price'],
        'basePrice': draft['basePrice'],
        'promoCode': draft['promoCode'],
        'promoDiscount': draft['promoDiscount'],
        'quoteId': draft['quoteId'],
        'distanceKm': draft['distanceKm'],
        'durationMins': draft['durationMins'],
        'paymentMethod': draft['paymentMethod'] ?? 'Carte bancaire',
        'paymentIntentId': paymentIntentId,
        'checkoutSessionId': sessionId,
        'targetDriverId': vTargetDriverId,
        'proposedDrivers': vProposedDrivers,
        'declinedDrivers': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
        'activatedAt': FieldValue.serverTimestamp(),
        'otpCode': otpCode,
        'requirePinCode': requirePinCode,
      };

      final docRef =
          await FirebaseFirestore.instance.collection('rides').add(rideData);
      final promoId = draft['promoId'] as String?;
      if (promoId != null && promoId.isNotEmpty) {
        try {
          await PromoService().usePromoCode(promoId);
        } catch (_) {
          await docRef.update({
            'status': 'cancelled',
            'cancelledBy': 'client',
            'cancelReason': 'Code promo invalide ou expiré',
            'cancelledAt': FieldValue.serverTimestamp(),
          });
          throw StateError(
              'Ce code promo a déjà été utilisé ou vient d’expirer.');
        }
      }

      if (mounted) {
        _currentRideId = docRef.id;
        _currentPaymentIntentId = paymentIntentId;
        setState(() => _rideState = RideState.searching);
        _listenToRideStatus(docRef.id);
        if (vProposedDrivers.isNotEmpty) {
          _dispatchLoop(docRef.id, vProposedDrivers);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Paiement validé ! Recherche d\'un chauffeur en cours...'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      // Le paiement est autorisé mais la course n'existe pas : on libère le
      // paiement immédiatement, sinon le job planifié le fera dans 30 min.
      try {
        await FirebaseFunctions.instanceFor(region: 'europe-west1')
            .httpsCallable('releaseWebCheckoutPayment')
            .call({'sessionId': sessionId});
      } catch (releaseError) {
        debugPrint('Could not release web checkout: ***');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de la finalisation du paiement : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _onPricingConfigChanged() {
    if (!mounted) return;
    setState(() {
      _selectedVehicle = PricingService.vehicleOptions.firstWhere(
        (v) => v.id == _selectedVehicle.id,
        orElse: () => PricingService.vehicleOptions.first,
      );
    });
  }

  Future<void> _loadFavorites() async {
    if (user != null) {
      final favs = await DatabaseService().getFavoriteAddresses(user!.uid);
      if (mounted) {
        setState(() => _favorites = favs);
      }
    }
  }

  Future<void> _getCurrentLocation({bool showFeedback = false}) async {
    void notify(String msg) {
      if (!showFeedback || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }

    try {
      if (!kIsWeb) {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          notify('Activez la localisation sur votre appareil.');
          return;
        }
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          notify(
            'Localisation refusée. Autorisez-la dans votre navigateur ou choisissez une adresse de départ.',
          );
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        notify(
          'Localisation bloquée dans les réglages du navigateur. Choisissez votre départ manuellement.',
        );
        return;
      }

      Position position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {
        // Fallback for desktop browsers without hardware GPS.
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 12),
          ),
        );
      }

      double lat = position.latitude;
      double lng = position.longitude;
      const addressName = 'Position actuelle';
      if (!mounted) return;
      setState(() {
        _pickup = Place(
            displayName: addressName,
            address: addressName,
            lat: lat,
            lng: lng);
      });
      if (_mapReady) _mapController.move(LatLng(lat, lng), 15.0);
      if (_destination != null && _rideState == RideState.initial) {
        await _calculateRoute();
      }
      final reverseGeocoded = await GeocodingService.reverseGeocode(lat, lng);
      if (mounted && reverseGeocoded != null) {
        setState(() => _pickup = Place(
            displayName: reverseGeocoded,
            address: reverseGeocoded,
            lat: lat,
            lng: lng));
      }
    } catch (error) {
      debugPrint('Position actuelle indisponible : $error');
      notify(
        'Position GPS introuvable sur cet appareil. Choisissez votre adresse de départ manuellement.',
      );
    }
  }

  List<VehicleOption> _calculateGroupFleet(int passengers) {
    List<VehicleOption> fleet = [];
    final van = PricingService.vehicleOptions.firstWhere((v) => v.id == 'van');
    final eco = PricingService.vehicleOptions.firstWhere((v) => v.id == 'eco');

    int remaining = passengers;
    while (remaining > 0) {
      if (remaining > 4) {
        fleet.add(van);
        remaining -= 6;
      } else {
        fleet.add(eco);
        remaining -= 4;
      }
    }
    return fleet;
  }

  String _getFleetDescription(int passengers) {
    final fleet = _calculateGroupFleet(passengers);
    int vans = fleet.where((v) => v.id == 'van').length;
    int ecos = fleet.where((v) => v.id == 'eco').length;
    List<String> parts = [];
    if (vans > 0) parts.add('$vans Van${vans > 1 ? "s" : ""}');
    if (ecos > 0) parts.add('$ecos Berline${ecos > 1 ? "s" : ""}');
    return parts.join(' + ');
  }

  Future<void> _loadDefaultPayment() async {
    if (user != null) {
      final method = await DatabaseService().getDefaultPaymentMethod(user!.uid);
      if (mounted && method != null) {
        setState(() {
          if (_selectedVehicle.id == 'group') {
            _previousNonGroupPaymentMethod = method;
            _paymentMethod = 'Espèces';
          } else {
            _paymentMethod = method;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    PricingService.configVersion.removeListener(_onPricingConfigChanged);
    PushNotificationService().setForegroundHandler(null);
    _pulseController.dispose();
    _driverMoveController?.dispose();
    _rideStatusSub?.cancel();
    _userDocSub?.cancel();
    _groupStatusSub?.cancel();
    _messagesSub?.cancel();
    _driversSub?.cancel();
    _driverFreshnessTimer?.cancel();
    _carouselController.dispose();
    _promoController.dispose();
    super.dispose();
  }

  Future<void> _applyPromoCode() async {
    final code = _promoController.text.trim().toUpperCase();
    if (code.isEmpty) return;
    if (_selectedVehicle.id == 'group') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Les codes promo ne sont pas disponibles pour une flotte Groupe.'),
      ));
      return;
    }
    try {
      final promo = await PromoService().validatePromoCode(code);
      if (!mounted) return;
      if (promo == null || _routeInfo == null) {
        setState(() {
          _appliedPromo = null;
          _appliedPromoId = null;
          _promoDiscount = 0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Code promo invalide ou expiré')));
        return;
      }
      final total = PricingService.calculatePrice(_selectedVehicle, _routeInfo!,
          passengers: _groupPassengers);
      final fixed = (promo['discountFixed'] as num).toDouble();
      final percent = (promo['discountPercent'] as num).toDouble();
      final discount =
          (fixed + total * percent / 100).clamp(0.0, total).toDouble();
      setState(() {
        _appliedPromo = code;
        _appliedPromoId = promo['id'] as String;
        _promoDiscount = discount;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Code promo appliqué : -' + discount.toStringAsFixed(2) + ' €')));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Vérification du code promo indisponible.')));
    }
  }

  void _resetPromo() {
    _appliedPromo = null;
    _appliedPromoId = null;
    _promoDiscount = 0;
    _promoController.clear();
  }

  Future<void> _openSearch() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => const SearchScreen(isDestination: true)),
    );

    if (result != null && result is Place) {
      setState(() {
        _destination = result;
        _rideState = RideState.initial;
      });

      await _calculateRoute();
    }
  }

  Future<void> _editRideAddress({required bool isDestination}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          isDestination: isDestination,
          title: isDestination ? 'Modifier l’arrivée' : 'Modifier le départ',
        ),
      ),
    );
    if (result is! Place || !mounted) return;

    setState(() {
      if (isDestination) {
        _destination = result;
      } else {
        _pickup = result;
      }
      _routeInfo = null;
      _rideState = RideState.initial;
      _resetPromo();
    });
    await _calculateRoute();
  }

  Future<void> _calculateRoute() async {
    if (!mounted || _destination == null) return;
    if (_pickup == null) {
      // Keep the selected destination visible while the client supplies a
      // departure address when browser location is unavailable.
      setState(() => _rideState = RideState.initial);
      return;
    }

    // Calcul de l’itinéraire
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final points = [
        LatLng(_pickup!.lat, _pickup!.lng),
        ..._stops.map((s) => LatLng(s.lat, s.lng)),
        LatLng(_destination!.lat, _destination!.lng),
      ];
      final route = await RoutingService.getRouteWithWaypoints(points);
      if (mounted) {
        Navigator.pop(context); // close dialog
        if (route == null || route.points.length < 2) {
          setState(() {
            _routeInfo = null;
            _rideState = RideState.initial;
          });
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Impossible de calculer le trajet. Vérifiez les adresses et réessayez.'),
          ));
          return;
        }
        setState(() {
          _routeInfo = route;
          _resetPromo();
          _rideState = RideState.route_calculated;
        });
        _fitMap();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erreur calcul trajet: $e')));
      }
    }
  }

  void _fitMap() {
    if (_routeInfo == null || !_mapReady) return;
    final bounds = LatLngBounds.fromPoints(_routeInfo!.points);
    _mapController.fitCamera(
        CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(50)));
  }

  /// Devis serveur courant : seul ce prix peut être utilisé pour payer/créer la course.
  Future<RideQuote> _fetchQuote({DateTime? scheduledAt}) async {
    final pickup = _pickup!;
    final destination = _destination!;
    final result = await QuoteService.create(
      pickup: pickup,
      destination: destination,
      vehicleId: _selectedVehicle.id,
      passengers: _selectedVehicle.id == 'group' ? _groupPassengers : 1,
      promoCode: _appliedPromo,
      scheduledAt: scheduledAt,
    );
    return result;
  }

  Future<void> _requestRide() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Votre session a expiré. Reconnectez-vous pour commander.'),
            ),
          );
          return;
        }
        if (_pickup == null) {
          // Au moment de la commande, on utilise automatiquement la position
          // courante (le tap sur le bouton est un geste utilisateur, donc la
          // permission navigateur peut être demandée).
          await _getCurrentLocation();
          if (_pickup == null) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'Impossible de récupérer ta position active. Autorise la localisation dans le navigateur, puis réessaie.'),
              ),
            );
            return;
          }
        }
        if (_destination == null || _routeInfo == null) return;
    if (_selectedVehicle.id == 'group' && _paymentMethod != 'Espèces') {
      setState(() => _paymentMethod = 'Espèces');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('Les courses Groupe sont disponibles uniquement en espèces.'),
      ));
      return;
    }

    setState(() {
      _rideState = RideState.searching;
    });

    Haptics.vibrate(HapticsType.medium);

    double basePrice = PricingService.calculatePrice(
        _selectedVehicle, _routeInfo!,
        passengers: _groupPassengers);
    double finalPrice =
        math.max(0.0, basePrice - _promoDiscount); // Apply discount
    if (_paymentMethod != 'Espèces' && finalPrice < 0.50) {
      setState(() => _rideState = RideState.route_calculated);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Le paiement par carte nécessite un montant d’au moins 0,50 €. Choisissez Espèces pour utiliser cette réduction.'),
      ));
      return;
    }

    // Le prix est calculé et validé par le serveur (devis). Le client ne choisit
    // pas le montant : il consomme le devis pour le paiement et la création.
    try {
      _quote = await _fetchQuote();
    } catch (e) {
      if (!mounted) return;
      setState(() => _rideState = RideState.route_calculated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible de calculer le prix : $e')),
      );
      return;
    }

    if (_paymentMethod != 'Espèces' && _quote!.price < 0.50) {
      if (!mounted) return;
      setState(() => _rideState = RideState.route_calculated);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Le paiement par carte nécessite un montant d’au moins 0,50 €. Choisissez Espèces pour utiliser cette réduction.'),
      ));
      return;
    }

    // Determine closest driver for instant assignment
    final pLat = _pickup!.lat;
    final pLng = _pickup!.lng;

    List<String> getDriversForVehicle(String vType) {
      final eligible = _availableDrivers.where((driver) {
        if (!_isRecentDriver(driver)) return false;
        final categories =
            List<String>.from(driver['vehicleCategories'] ?? const <String>[]);
        return categories.contains(vType);
      }).toList();
      final distanceCalc = const Distance();
      final rand = math.Random();
      final scored = eligible.map((d) {
        final dLat = (d['latitude'] as num?)?.toDouble() ?? 0;
        final dLng = (d['longitude'] as num?)?.toDouble() ?? 0;
        final km = distanceCalc.as(
          LengthUnit.Meter,
          LatLng(pLat, pLng),
          LatLng(dLat, dLng),
        ) / 1000.0;
        // Group drivers into ~500m proximity buckets so nearby drivers get fair rotation.
        final bucket = (km / 0.5).floor();
        return (id: d['driverId'] as String?, bucket: bucket, tie: rand.nextDouble());
      }).where((e) => e.id != null && e.id!.isNotEmpty).toList();
      scored.sort((a, b) {
        final cmp = a.bucket.compareTo(b.bucket);
        return cmp != 0 ? cmp : a.tie.compareTo(b.tie);
      });
      return scored.map((e) => e.id!).toList();
    }

    try {
      // --- STRIPE PAYMENT INTENT (Pré-autorisation) ---
      // Si la méthode n'est pas "Espèces", on lance Stripe
      if (_paymentMethod != 'Espèces') {
        if (kIsWeb) {
          if (_selectedVehicle.id == 'group') {
            setState(() => _rideState = RideState.route_calculated);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pour une course de groupe sur navigateur, veuillez choisir « Espèces » ou utiliser l\'application Android.',
                ),
              ),
            );
            return;
          }
          try {
            await currentUser.getIdToken();
            final prefs = await SharedPreferences.getInstance();
            final draft = {
              'pickupAddress': _pickup!.address,
              'pickupLat': _pickup!.lat,
              'pickupLng': _pickup!.lng,
              'pickup': {
                'lat': _pickup!.lat,
                'lng': _pickup!.lng,
                'address': _pickup!.address,
              },
              'destination': {
                'lat': _destination!.lat,
                'lng': _destination!.lng,
                'address': _destination!.address,
              },
              'destinationAddress': _destination!.address,
              'destinationLat': _destination!.lat,
              'destinationLng': _destination!.lng,
              'vehicleType': _quote!.vehicleName,
              'price': _quote!.price,
              'basePrice': _quote!.basePrice,
              'promoCode': _appliedPromo,
              'promoId': _appliedPromoId,
              'promoDiscount': _quote!.promoDiscount,
              'quoteId': _quote!.quoteId,
              'distanceKm': _quote!.distanceKm,
              'durationMins': _quote!.durationMins,
              'paymentMethod': _paymentMethod,
            };
            await prefs.setString(_webCheckoutDraftKey, jsonEncode(draft));

            final returnBase =
                '${Uri.base.origin}${Uri.base.path.endsWith('/') ? Uri.base.path : '${Uri.base.path}/'}';
            final res =
                await FirebaseFunctions.instanceFor(region: 'europe-west1')
                    .httpsCallable('createWebCheckoutSession')
                    .call({
              'quoteId': _quote!.quoteId,
              'returnUrl': returnBase,
            });
            final checkoutUrl = res.data['url'] as String?;
            if (checkoutUrl == null || checkoutUrl.isEmpty) {
              throw StateError('URL Stripe Checkout invalide.');
            }
            await launchUrl(
              Uri.parse(checkoutUrl),
              webOnlyWindowName: '_self',
            );
          } catch (e) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove(_webCheckoutDraftKey);
            if (mounted) {
              setState(() => _rideState = RideState.route_calculated);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Erreur Stripe Checkout : $e')),
              );
            }
          }
          return;
        }
        try {
          await currentUser.getIdToken(true);
          if (FirebaseAuth.instance.currentUser?.uid != currentUser.uid) {
            throw StateError('La session client a changé. Reconnectez-vous.');
          }
          final HttpsCallable callable =
              FirebaseFunctions.instanceFor(region: 'europe-west1')
                  .httpsCallable('createPaymentIntent');
          final result = await callable.call({
            'quoteId': _quote!.quoteId,
          });

          final clientSecret = result.data['clientSecret'];
          _currentPaymentIntentId = result.data['paymentIntentId'];

          await Stripe.instance.initPaymentSheet(
            paymentSheetParameters: SetupPaymentSheetParameters(
              paymentIntentClientSecret: clientSecret,
              customerId: result.data['customer'] as String?,
              customerEphemeralKeySecret:
                  result.data['ephemeralKey'] as String?,
              merchantDisplayName: 'GMH VTC',
              style: ThemeMode.dark,
              googlePay: const PaymentSheetGooglePay(
                  merchantCountryCode: 'FR', testEnv: false),
              applePay: const PaymentSheetApplePay(merchantCountryCode: 'FR'),
              appearance: const PaymentSheetAppearance(
                colors: PaymentSheetAppearanceColors(
                  primary: Color(0xFFF59E0B),
                ),
              ),
            ),
          );

          await Stripe.instance.presentPaymentSheet();
          // Si on arrive ici, l'empreinte bancaire a été validée (ou le paiement)
        } catch (e) {
          final failedPaymentIntentId = _currentPaymentIntentId;
          _currentPaymentIntentId = null;
          if (failedPaymentIntentId != null) {
            try {
              await FirebaseFunctions.instanceFor(region: 'europe-west1')
                  .httpsCallable('cancelUnattachedPaymentIntent')
                  .call({'paymentIntentId': failedPaymentIntentId});
            } catch (cancelError) {
              debugPrint(
                  'Could not cancel declined payment authorization: $cancelError');
            }
          }
          setState(() {
            _rideState = RideState.route_calculated;
          });
          if (!mounted) return;
          if (e is StripeException) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Paiement annulé ou échoué.')),
            );
          } else if (e is FirebaseFunctionsException) {
            final msg = e.code == 'unauthenticated'
                ? 'Votre session a expiré. Veuillez vous reconnecter puis réessayer.'
                : (e.message ?? 'Impossible de lancer le paiement par carte.');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(msg)),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Impossible de lancer le paiement par carte. Vérifiez votre connexion ou réessayez.',
                ),
              ),
            );
          }
          return; // Arrêt du processus de commande
        }
      }
      // ------------------------------------------------

      if (_selectedVehicle.id == 'group') {
        final fleet = _calculateGroupFleet(_groupPassengers);
        final breakdown = _quote!.vehicles;
        if (breakdown.length != fleet.length) {
          throw StateError('Flotte incompatible avec le devis serveur.');
        }
        final groupId = FirebaseFirestore.instance.collection('rides').doc().id;
        _currentGroupId = groupId;
        final otpCode = (1000 + math.Random().nextInt(9000)).toString();
        final requirePinCode = await _getClientRequirePin();

        final groupRideRefs = <DocumentReference<Map<String, dynamic>>>[];
        for (var i = 0; i < fleet.length; i++) {
          final v = fleet[i];
          final part = breakdown[i];
          final vPrice = part.price;
          final vBasePrice = part.basePrice;
          final vProposedDrivers = getDriversForVehicle(v.name);
          final vTargetDriverId =
              vProposedDrivers.isNotEmpty ? vProposedDrivers.first : null;

          final groupClientName = await _getClientDisplayName();
          final rideData = {
            'groupId': groupId,
            'userId': user!.uid,
            'clientId': user!.uid,
            if (groupClientName != null && groupClientName.isNotEmpty)
              'clientName': groupClientName,
            'status': 'pending',
            'pickupAddress': _pickup!.address,
            'pickupLat': _pickup!.lat,
            'pickupLng': _pickup!.lng,
            'pickup': {
              'lat': _pickup!.lat,
              'lng': _pickup!.lng,
              'address': _pickup!.address
            },
            'destination': {
              'lat': _destination!.lat,
              'lng': _destination!.lng,
              'address': _destination!.address
            },
            'dropoff': {
              'lat': _destination!.lat,
              'lng': _destination!.lng,
              'address': _destination!.address
            },
            'destinationAddress': _destination!.address,
            'destinationLat': _destination!.lat,
            'destinationLng': _destination!.lng,
            'vehicleType': part.name,
            'price': vPrice,
            'basePrice': vBasePrice,
            'promoCode': _appliedPromo,
            'promoDiscount': part.promoDiscount,
            'quoteId': _quote!.quoteId,
            'groupIndex': i,
            'groupTotal': breakdown.length,
            'distanceKm': _quote!.distanceKm,
            'durationMins': _quote!.durationMins,
            'surge': _quote!.surge,
            'paymentMethod': _paymentMethod,
            'targetDriverId': vTargetDriverId,
            'proposedDrivers': vProposedDrivers,
            'declinedDrivers': [],
            'activatedAt': FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
            'otpCode': otpCode,
            'requirePinCode': requirePinCode,
          };
          final docRef = await FirebaseFirestore.instance
              .collection('rides')
              .add(rideData);
          groupRideRefs.add(docRef);
          _dispatchLoop(docRef.id, vProposedDrivers);
        }
        if (_appliedPromoId != null) {
          try {
            await PromoService().usePromoCode(_appliedPromoId!);
          } catch (_) {
            final batch = FirebaseFirestore.instance.batch();
            for (final ref in groupRideRefs) {
              batch.update(ref, {
                'status': 'cancelled',
                'cancelledBy': 'client',
                'cancelReason': 'Code promo invalide ou expiré',
                'cancelledAt': FieldValue.serverTimestamp(),
              });
            }
            await batch.commit();
            throw StateError(
                'Ce code promo a déjà été utilisé ou vient d’expirer.');
          }
        }
        _listenToGroupStatus(groupId);
      } else {
        final otpCode = (1000 + math.Random().nextInt(9000)).toString();
        final requirePinCode = await _getClientRequirePin();
        final vProposedDrivers = getDriversForVehicle(_selectedVehicle.name);
        final vTargetDriverId =
            vProposedDrivers.isNotEmpty ? vProposedDrivers.first : null;

        final singleClientName = await _getClientDisplayName();
        final rideData = {
          'userId': user!.uid,
          'clientId': user!.uid,
          if (singleClientName != null && singleClientName.isNotEmpty)
            'clientName': singleClientName,
          'status': 'pending',
          'pickupAddress': _pickup!.address,
          'pickupLat': _pickup!.lat,
          'pickupLng': _pickup!.lng,
          'pickup': {
            'lat': _pickup!.lat,
            'lng': _pickup!.lng,
            'address': _pickup!.address
          },
          'destination': {
            'lat': _destination!.lat,
            'lng': _destination!.lng,
            'address': _destination!.address
          },
          'dropoff': {
            'lat': _destination!.lat,
            'lng': _destination!.lng,
            'address': _destination!.address
          },
          'destinationAddress': _destination!.address,
          'destinationLat': _destination!.lat,
          'destinationLng': _destination!.lng,
          'vehicleType': _quote!.vehicleName,
          'price': _quote!.price,
          'basePrice': _quote!.basePrice,
          'promoCode': _appliedPromo,
          if (_appliedPromoId != null) 'promoId': _appliedPromoId,
          'promoDiscount': _quote!.promoDiscount,
          'quoteId': _quote!.quoteId,
          'distanceKm': _quote!.distanceKm,
          'durationMins': _quote!.durationMins,
          'surge': _quote!.surge,
          'paymentMethod': _paymentMethod,
          'paymentIntentId': _currentPaymentIntentId,
          'targetDriverId': vTargetDriverId,
          'proposedDrivers': vProposedDrivers,
          'declinedDrivers': [],
          'createdAt': FieldValue.serverTimestamp(),
          'activatedAt': FieldValue.serverTimestamp(),
          'otpCode': otpCode,
          'requirePinCode': requirePinCode,
        };

        final docRef =
            await FirebaseFirestore.instance.collection('rides').add(rideData);
        final rideId = docRef.id;
        _currentRideId = rideId;
        if (_appliedPromoId != null) {
          try {
            await PromoService().usePromoCode(_appliedPromoId!);
          } catch (_) {
            await docRef.update({
              'status': 'cancelled',
              'cancelledBy': 'client',
              'cancelReason': 'Code promo invalide ou expiré',
              'cancelledAt': FieldValue.serverTimestamp(),
            });
            _currentRideId = null;
            throw StateError(
                'Ce code promo a déjà été utilisé ou vient d’expirer.');
          }
        }
        _listenToRideStatus(rideId);
        _dispatchLoop(rideId, vProposedDrivers);
      }
    } catch (e) {
      final paymentIntentId = _currentPaymentIntentId;
      _currentPaymentIntentId = null;
      if (paymentIntentId != null) {
        try {
          await FirebaseFunctions.instanceFor(region: 'europe-west1')
              .httpsCallable('cancelUnattachedPaymentIntent')
              .call({'paymentIntentId': paymentIntentId});
        } catch (cancelError) {
          debugPrint(
              'Could not cancel pending payment authorization: $cancelError');
        }
      }
      setState(() {
        _rideState = RideState.route_calculated;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erreur commande: $e')));
    }
  }

  void _showScheduleSheet() {
    if (_pickup == null || _destination == null || _routeInfo == null) return;
    final isGroupRide = _selectedVehicle.id == 'group';
    final effectivePaymentMethod = isGroupRide ? 'Espèces' : _paymentMethod;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ScheduleRideBottomSheet(
        routeInfo: _routeInfo!,
        departure: _pickup!,
        destination: _destination!,
        selectedVehicle: _selectedVehicle,
        paymentMethod: effectivePaymentMethod,
        onPaymentTap: () async {
          if (isGroupRide) return;
          Navigator.pop(ctx);
          final method = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PaymentMethodsScreen(cashOnly: isGroupRide),
            ),
          );
          if (method != null) {
            setState(() => _paymentMethod = method as String);
            _showScheduleSheet();
          } else {
            _showScheduleSheet();
          }
        },
        onCancel: () => Navigator.pop(ctx),
        onScheduleConfirm: (DateTime scheduledAt) async {
          Navigator.pop(ctx);
          if (isGroupRide && effectivePaymentMethod != 'Espèces') {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Les courses Groupe sont disponibles uniquement en espèces.',
                ),
              ),
            );
            return;
          }
          try {
            final quote = await _fetchQuote(scheduledAt: scheduledAt);
            final rides = FirebaseFirestore.instance.collection('rides');
            final fleet = _selectedVehicle.id == 'group'
                ? _calculateGroupFleet(_groupPassengers)
                : [_selectedVehicle];
            final breakdown = quote.vehicles;
            if (breakdown.length != fleet.length) {
              throw StateError('Flotte incompatible avec le devis serveur.');
            }
            final groupId = fleet.length > 1 ? rides.doc().id : null;
            final batch = FirebaseFirestore.instance.batch();
            final scheduledClientName = await _getClientDisplayName();
            final rideRefs = <DocumentReference<Map<String, dynamic>>>[];
            for (var index = 0; index < fleet.length; index++) {
              final rideRef = rides.doc();
              rideRefs.add(rideRef);
              final part = breakdown[index];
              batch.set(rideRef, {
                if (groupId != null) 'groupId': groupId,
                if (groupId != null) 'groupIndex': index,
                if (groupId != null) 'groupTotal': breakdown.length,
                'userId': user!.uid,
                'clientId': user!.uid,
                if (scheduledClientName != null && scheduledClientName.isNotEmpty)
                  'clientName': scheduledClientName,
                'status': 'scheduled',
                'pickupAddress': _pickup!.address,
                'pickupLat': _pickup!.lat,
                'pickupLng': _pickup!.lng,
                'pickup': {
                  'lat': _pickup!.lat,
                  'lng': _pickup!.lng,
                  'address': _pickup!.address
                },
                'destination': {
                  'lat': _destination!.lat,
                  'lng': _destination!.lng,
                  'address': _destination!.address
                },
                'dropoff': {
                  'lat': _destination!.lat,
                  'lng': _destination!.lng,
                  'address': _destination!.address
                },
                'destinationAddress': _destination!.address,
                'destinationLat': _destination!.lat,
                'destinationLng': _destination!.lng,
                'vehicleType': part.name,
                'price': part.price,
                'basePrice': part.basePrice,
                'promoCode': _appliedPromo,
                if (_appliedPromoId != null) 'promoId': _appliedPromoId,
                'promoDiscount': part.promoDiscount,
                'quoteId': quote.quoteId,
                'distanceKm': quote.distanceKm,
                'durationMins': quote.durationMins,
                'paymentMethod': effectivePaymentMethod,
                'scheduledAt': Timestamp.fromDate(scheduledAt),
                'createdAt': FieldValue.serverTimestamp(),
              });
            }
            await batch.commit();
            if (_appliedPromoId != null) {
              try {
                await PromoService().usePromoCode(_appliedPromoId!);
              } catch (_) {
                final cancellation = FirebaseFirestore.instance.batch();
                for (final rideRef in rideRefs) {
                  cancellation.update(rideRef, {
                    'status': 'cancelled',
                    'cancelledBy': 'system',
                    'cancelledAt': FieldValue.serverTimestamp(),
                  });
                }
                await cancellation.commit();
                throw StateError(
                    'Ce code promo a déjà été utilisé ou vient d’expirer.');
              }
            }
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('✅ Course planifiée avec succès !'),
                  backgroundColor: Colors.green,
                ),
              );
              _cleanupRide();
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                    content: Text('Erreur planification: $e'),
                    backgroundColor: Colors.red),
              );
            }
          }
        },
      ),
    );
  }

  void _dispatchLoop(String rideId, List<String> proposedDrivers) async {
    final rideRef = FirebaseFirestore.instance.collection('rides').doc(rideId);
    for (int i = 0; i < proposedDrivers.length; i++) {
      if (_rideState != RideState.searching) return;

      final targetId = proposedDrivers[i];
      // Assign to this driver only if not already declined/assigned
      try {
        final currentSnap = await rideRef.get();
        if (!currentSnap.exists) return;
        final currentData = currentSnap.data()!;
        if (currentData['status'] != 'pending') return;
        final alreadyDeclined = List<String>.from(
          currentData['declinedDrivers'] ?? const [],
        );
        if (alreadyDeclined.contains(targetId)) continue;
        if (currentData['targetDriverId'] != targetId) {
          await rideRef.update({'targetDriverId': targetId});
        }
      } catch (_) {
        continue;
      }

      // Attendre au maximum 16s (le chauffeur a 15s pour répondre)
      final completer = Completer<bool>();
      final sub = rideRef.snapshots().listen((snap) {
        if (completer.isCompleted) return;
        if (!snap.exists) {
          completer.complete(true);
          return;
        }
        final data = snap.data()!;
        if (data['status'] != 'pending') {
          completer.complete(true);
          return;
        }
        final declined = List<String>.from(data['declinedDrivers'] ?? const []);
        if (declined.contains(targetId)) {
          completer.complete(true);
        }
      });

      bool responded = false;
      try {
        responded = await completer.future.timeout(
          const Duration(seconds: 16),
          onTimeout: () => false,
        );
      } finally {
        await sub.cancel();
      }

      if (_rideState != RideState.searching) return;

      if (!responded) {
        try {
          await rideRef.update({
            'declinedDrivers': FieldValue.arrayUnion([targetId]),
          });
        } catch (_) {}
      }
    }

    if (_rideState == RideState.searching) {
      // Aucun chauffeur n'a accepté : passage automatique au RADAR
      try {
        final snap = await rideRef.get();
        if (snap.exists && snap.data()?['status'] == 'pending') {
          await rideRef.update({'targetDriverId': null});
        }
      } catch (_) {}
    }
  }

  void _listenToGroupStatus(String groupId) {
    _rideStatusSub?.cancel();
    _userDocSub?.cancel();
    _groupStatusSub?.cancel();
    _groupStatusSub = FirebaseFirestore.instance
        .collection('rides')
        .where('groupId', isEqualTo: groupId)
        .where('clientId', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;

      final rides =
          snapshot.docs.map((d) => {'id': d.id, ...d.data()}).toList();
      if (rides.isEmpty) return;

      RideState newState = RideState.searching;
      if (rides.every(
          (r) => r['status'] == 'completed' || r['status'] == 'cancelled')) {
        newState = RideState.completed;
        final completedRides =
            rides.where((r) => r['status'] == 'completed').toList();
        for (var r in completedRides) {
          if (!_ratingShownRides.contains(r['id'])) {
            _ratingShownRides.add(r['id']);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _showRatingDialog(r['id'], r['driverId']);
              }
            });
          }
        }
        _cleanupRide();
      } else if (rides.any((r) => r['status'] == 'in_progress')) {
        newState = RideState.in_progress;
      } else if (rides.any((r) => r['status'] == 'arrived')) {
        newState = RideState.arrived;
      } else if (rides.any((r) => r['status'] == 'accepted')) {
        newState = RideState.accepted;
      }

      setState(() {
        _activeRides = rides;
        _rideState = newState;

        for (var ride in rides) {
          final rideId = ride['id'];
          if (!_groupMessageSubs.containsKey(rideId)) {
            bool isFirstLoad = true;
            _groupMessageSubs[rideId] = FirebaseFirestore.instance
                .collection('rides')
                .doc(rideId)
                .collection('messages')
                .orderBy('createdAt', descending: false)
                .snapshots()
                .listen((snapshot) {
              if (!mounted) return;
              if (isFirstLoad) {
                isFirstLoad = false;
                return;
              }
              if (!RideChatScreen.isChatOpen) {
                for (var change in snapshot.docChanges) {
                  if (change.type == DocumentChangeType.added) {
                    final data = change.doc.data() as Map<String, dynamic>;
                    final senderRole = data['senderRole'] as String? ?? '';
                    if (senderRole != 'client') {
                      setState(() {
                        _unreadRideIds.add(rideId);
                      });
                      final text = data['text'] as String? ?? 'Nouveau message';
                      NotificationOverlay.show(
                        context,
                        title: 'Message du chauffeur 💬',
                        message: text,
                        icon: Icons.chat_bubble,
                        iconColor: Colors.blue,
                        onTap: () {
                          setState(() {
                            _unreadRideIds.remove(rideId);
                          });
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RideChatScreen(
                                rideId: rideId,
                                senderRole: 'client',
                                senderName:
                                    user?.email?.split('@').first ?? 'Client',
                                recipientName:
                                    ride['driverName'] ?? 'Chauffeur',
                              ),
                            ),
                          );
                        },
                      );
                    }
                  }
                }
              }
            });
          }
        }
      });
      _animateGroupDrivers(rides);
    });
  }

  void _animateGroupDrivers(List<Map<String, dynamic>> rides) {
    bool positionsChanged = false;

    for (var ride in rides) {
      final rideId = ride['id'];
      if (ride['driverLat'] != null && ride['driverLng'] != null) {
        final newPos = LatLng((ride['driverLat'] as num).toDouble(),
            (ride['driverLng'] as num).toDouble());

        if (_newGroupDriverPositions.containsKey(rideId)) {
          final oldPos = _newGroupDriverPositions[rideId]!;
          if (oldPos.latitude != newPos.latitude ||
              oldPos.longitude != newPos.longitude) {
            _oldGroupDriverPositions[rideId] = oldPos;
            positionsChanged = true;
          }
        } else {
          // Si c'est la première fois, initialiser oldPos
          _oldGroupDriverPositions[rideId] = newPos;
        }
        _newGroupDriverPositions[rideId] = newPos;
      }
    }

    if (positionsChanged) {
      _groupDriverMoveController?.dispose();
      _groupDriverMoveController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1500),
      );

      _groupDriverMoveController!.addListener(() {
        if (mounted) {
          setState(() {}); // trigger rebuild for group driver markers
        }
      });

      _groupDriverMoveController!.forward();
    }
  }

  void _listenToRideStatus(String rideId) {
    _rideStatusSub?.cancel();
    _userDocSub?.cancel();
    _groupStatusSub?.cancel();
    _messagesSub?.cancel();
    _isFirstMessagesLoad = true;

    // Écouter les messages du chauffeur pour notifier le client
    _messagesSub = FirebaseFirestore.instance
        .collection('rides')
        .doc(rideId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .listen((snapshot) {
      if (_isFirstMessagesLoad) {
        _isFirstMessagesLoad = false;
        return;
      }
      if (!RideChatScreen.isChatOpen) {
        for (var change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final data = change.doc.data() as Map<String, dynamic>;
            final senderRole = data['senderRole'] as String? ?? '';
            if (senderRole != 'client' && mounted) {
              setState(() {
                if (rideId.isNotEmpty) {
                  _unreadRideIds.add(rideId);
                }
              });
              final text = data['text'] as String? ?? 'Nouveau message';
              NotificationOverlay.show(
                context,
                title: 'Message du chauffeur 💬',
                message: text,
                icon: Icons.chat_bubble,
                iconColor: Colors.blue,
                onTap: () {
                  if (_currentRideId != null) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RideChatScreen(
                          rideId: _currentRideId!,
                          senderRole: 'client',
                          senderName: user?.displayName ?? 'Client',
                          recipientName:
                              _currentRideData?['driverName'] ?? 'Chauffeur',
                        ),
                      ),
                    );
                  }
                },
              );
            }
          }
        }
      }
    });
    _rideStatusSub = FirebaseFirestore.instance
        .collection('rides')
        .doc(rideId)
        .snapshots()
        .listen((doc) {
      if (!doc.exists) return;
      final data = doc.data() as Map<String, dynamic>;
      final status = data['status'];

      if (mounted) {
        setState(() {
          _currentRideData = data;

          if (status == 'accepted') {
            if (_rideState != RideState.accepted) {
              HapticFeedback.heavyImpact();
              Future.delayed(const Duration(milliseconds: 300),
                  () => HapticFeedback.heavyImpact());
              SystemSound.play(SystemSoundType.alert);
            }
            _rideState = RideState.accepted;
          } else if (status == 'pending') {
            _rideState = RideState.searching;
            _driverLat = null;
            _driverLng = null;
          } else if (status == 'arrived') {
            if (_rideState != RideState.arrived) {
              HapticFeedback.heavyImpact();
              Future.delayed(const Duration(milliseconds: 300),
                  () => HapticFeedback.heavyImpact());
              SystemSound.play(SystemSoundType.alert);
            }
            _rideState = RideState.arrived;
          } else if (status == 'in_progress') {
            _rideState = RideState.in_progress;
          } else if (status == 'completed') {
            _rideState = RideState.completed;
            final safetyRequired = data['safetyCheckRequired'] == true;
            final safetyReason = data['safetyCheckReason'] as String?;
            final dropoffDist =
                (data['dropoffDistanceMeters'] as num?)?.toInt();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_ratingShownRides.contains(rideId)) {
                _ratingShownRides.add(rideId);
                if (safetyRequired) {
                  SafetyCheckSheet.show(
                    context,
                    rideId: rideId,
                    role: 'client',
                    reason: safetyReason,
                    dropoffDistanceMeters: dropoffDist,
                    onDone: () {
                      if (mounted) _showRatingDialog(rideId, data['driverId']);
                    },
                  );
                } else {
                  _showRatingDialog(rideId, data['driverId']);
                }
              }
            });
            _cleanupRide();
          }

          if (data['driverLat'] != null && data['driverLng'] != null) {
            final newLat = (data['driverLat'] as num).toDouble();
            final newLng = (data['driverLng'] as num).toDouble();
            final newPos = LatLng(newLat, newLng);
            if (_driverLat != null && _driverLng != null) {
              _animateDriverMove(LatLng(_driverLat!, _driverLng!), newPos);
            }
            _driverLat = newLat;
            _driverLng = newLng;
            if ((_rideState == RideState.accepted ||
                    _rideState == RideState.arrived) &&
                _pickup != null) {
              unawaited(
                _updateDriverApproachRoute(
                  newPos,
                  LatLng(_pickup!.lat, _pickup!.lng),
                ),
              );
            } else if (_driverApproachPoints.isNotEmpty) {
              _driverApproachPoints = [];
            }
          }
        });
      }
    });
  }

  Future<void> _updateDriverApproachRoute(
    LatLng driverPos,
    LatLng pickupPos,
  ) async {
    if (_fetchingApproachRoute) return;
    final now = DateTime.now();
    if (_lastApproachRouteFetch != null &&
        now.difference(_lastApproachRouteFetch!) < const Duration(seconds: 8) &&
        _lastApproachDriverPos != null) {
      final movedMeters = const Distance()
          .as(LengthUnit.Meter, _lastApproachDriverPos!, driverPos);
      if (movedMeters < 100) return;
    }
    _fetchingApproachRoute = true;
    _lastApproachRouteFetch = now;
    _lastApproachDriverPos = driverPos;
    try {
      final route = await RoutingService.getRoute(driverPos, pickupPos);
      if (!mounted) return;
      if (_rideState != RideState.accepted && _rideState != RideState.arrived) {
        return;
      }
      setState(() {
        _driverApproachPoints = (route != null && route.points.isNotEmpty)
            ? route.points
            : [driverPos, pickupPos];
      });
    } catch (_) {
      if (mounted && _driverApproachPoints.isEmpty) {
        setState(() => _driverApproachPoints = [driverPos, pickupPos]);
      }
    } finally {
      _fetchingApproachRoute = false;
    }
  }

  void _animateDriverMove(LatLng from, LatLng to) {
    _oldDriverPos = from;
    _newDriverPos = to;

    _driverMoveController?.dispose();
    _driverMoveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );

    _driverMoveController!.addListener(() {
      if (mounted) setState(() {}); // trigger rebuild for driver marker
    });

    _driverMoveController!.forward();
  }

  Future<void> _changeActiveRideDestination(String rideId) async {
    final result = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => const SearchScreen(
          isDestination: true,
          title: 'Nouvelle destination',
        ),
      ),
    );
    if (result == null || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    Map<String, dynamic> preview;
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('previewRideDestinationChange');
      final res = await callable.call({
        'rideId': rideId,
        'destination': {
          'lat': result.lat,
          'lng': result.lng,
          'address': result.address,
        },
      });
      preview = Map<String, dynamic>.from(res.data as Map);
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible de recalculer le tarif : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    final oldPrice = (preview['oldPrice'] as num?)?.toDouble() ?? 0.0;
    final newPrice = (preview['newPrice'] as num?)?.toDouble() ?? 0.0;
    final diff = newPrice - oldPrice;
    final distKm = (preview['distanceKm'] as num?)?.toDouble() ?? 0.0;
    final durationMins = (preview['durationMins'] as num?)?.toInt() ?? 0;
    final extraCentsToPay = ((preview['extraCentsToPay'] as num?) ?? 0).toInt();
    final requiresExtraPayment =
        preview['requiresExtraPayment'] == true && extraCentsToPay >= 50;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Confirmer la nouvelle destination',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: context.textPrimary,
            fontSize: 18,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.address,
              style: TextStyle(
                color: context.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Trajet estimé : ${distKm.toStringAsFixed(1)} km • $durationMins min',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.primary.withAlpha(80)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ancien tarif',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '${oldPrice.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textSecondary,
                          decoration: TextDecoration.lineThrough,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Nouveau tarif',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '${newPrice.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        '${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: diff > 0
                              ? Colors.orange
                              : const Color(0xFF10B981),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (requiresExtraPayment) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blueAccent.withAlpha(20),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.blueAccent.withAlpha(70)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.credit_card, color: Colors.blueAccent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Supplément carte à autoriser : +${(extraCentsToPay / 100).toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: context.primary,
              foregroundColor: context.bg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              requiresExtraPayment ? 'Autoriser et confirmer' : 'Confirmer',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final destPayload = {
      'lat': result.lat,
      'lng': result.lng,
      'address': result.address,
    };

    try {
      String? extraPaymentIntentId;
      if (requiresExtraPayment) {
        final createExtraCallable =
            FirebaseFunctions.instanceFor(region: 'europe-west1')
                .httpsCallable('createDestinationChangePayment');
        final extraRes = await createExtraCallable.call({
          'rideId': rideId,
          'destination': destPayload,
          'platform': kIsWeb ? 'web' : 'mobile',
          if (kIsWeb) 'returnUrl': Uri.base.toString(),
        });
        final extraData = Map<String, dynamic>.from(extraRes.data as Map);
        if (extraData['requiresExtraPayment'] == true) {
          if (kIsWeb) {
            final url = extraData['url'] as String?;
            if (url == null || url.isEmpty) {
              throw Exception('Lien de paiement Stripe indisponible.');
            }
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              _webDestChangeDraftKey,
              jsonEncode({'rideId': rideId, 'destination': destPayload}),
            );
            await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
            return;
          } else {
            final secret = extraData['clientSecret'] as String?;
            final customerId = extraData['customer'] as String?;
            final ephemeralKey = extraData['ephemeralKey'] as String?;
            extraPaymentIntentId = extraData['paymentIntentId'] as String?;
            if (secret == null || extraPaymentIntentId == null) {
              throw Exception('Impossible d’initialiser le supplément carte.');
            }
            await Stripe.instance.initPaymentSheet(
              paymentSheetParameters: SetupPaymentSheetParameters(
                paymentIntentClientSecret: secret,
                customerId: customerId,
                customerEphemeralKeySecret: ephemeralKey,
                merchantDisplayName: 'GMH VTC',
              ),
            );
            await Stripe.instance.presentPaymentSheet();
          }
        }
      }

      final callable = FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('confirmRideDestinationChange');
      await callable.call({
        'rideId': rideId,
        'destination': destPayload,
        if (extraPaymentIntentId != null)
          'extraPaymentIntentId': extraPaymentIntentId,
      });
      if (!mounted) return;
      setState(() {
        _destination = result;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Destination mise à jour — nouveau tarif : ${newPrice.toStringAsFixed(2)} €',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible de modifier la destination : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _showRatingDialog(String rideId, String? driverId) {
    if (driverId == null) return;
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => RatingDialog(
        rideId: rideId,
        role: 'client',
        onSubmitted: () {
          Navigator.pop(context);
        },
      ),
    );
  }

  void _cleanupRide() {
    for (var sub in _groupMessageSubs.values) {
      sub.cancel();
    }
    _groupMessageSubs.clear();
    _unreadRideIds.clear();
    _groupDriverMoveController?.dispose();
    _oldGroupDriverPositions.clear();
    _newGroupDriverPositions.clear();

    setState(() {
      _destination = null;
      _stops = [];
      _routeInfo = null;
      _driverLat = null;
      _driverLng = null;
      _driverApproachPoints = [];
      _lastApproachRouteFetch = null;
      _lastApproachDriverPos = null;
      _currentRideId = null;
      _currentRideData = null;
      _currentGroupId = null;
      _activeRides = [];
      _rideState = RideState.initial;
    });
    _rideStatusSub?.cancel();
    _userDocSub?.cancel();
    _groupStatusSub?.cancel();
    _messagesSub?.cancel();
    _isFirstMessagesLoad = true;

    // Refresh current location so _pickup is not null for the next ride
    _getCurrentLocation();
  }

  void _cancelRide() async {
    final cancelData = {
      'status': 'cancelled',
      'cancelledBy': 'client',
      'cancelReason': 'Annulée par le client',
      'cancelledAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (_currentRideId != null) {
      await FirebaseFirestore.instance
          .collection('rides')
          .doc(_currentRideId)
          .update(cancelData);
    } else if (_currentGroupId != null) {
      final snap = await FirebaseFirestore.instance
          .collection('rides')
          .where('groupId', isEqualTo: _currentGroupId)
          .where('clientId', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
          .get();
      for (var doc in snap.docs) {
        await doc.reference.update(cancelData);
      }
    }
    _cleanupRide();
  }

  void _cancelSpecificRide(String rideId) async {
    await FirebaseFirestore.instance.collection('rides').doc(rideId).update({
      'status': 'cancelled',
      'cancelledBy': 'client',
      'cancelReason': 'Annulée par le client',
      'cancelledAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // If all are cancelled, it will trigger the group cleanup in listenToGroupStatus
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      drawer: _buildDrawer(context),
      body: Stack(
        children: [
          _buildMap(),
          _buildTopBar(),
          _buildBottomSheet(),
          // ═══ BOUTON CENTRER SUR MA POSITION ═══
          if (_rideState == RideState.initial)
            Positioned(
              bottom: 340,
              right: 16,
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
                    child: GlassContainer(
                      borderRadius: 23,
                      padding: EdgeInsets.zero,
                      child: Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        child: Icon(
                          context.isDark ? Icons.light_mode : Icons.dark_mode,
                          color: context.primary,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => _getCurrentLocation(showFeedback: true),
                    child: GlassContainer(
                      borderRadius: 23,
                      padding: EdgeInsets.zero,
                      child: Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        child: Icon(Icons.my_location,
                            color: context.primary, size: 22),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: const LatLng(48.117266, -1.6777926),
        initialZoom: 13.0,
        onMapReady: () {
          _mapReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_routeInfo != null) {
              _fitMap();
            } else if (_pickup != null) {
              _mapController.move(LatLng(_pickup!.lat, _pickup!.lng), 15);
            }
          });
        },
      ),
      children: [
        ...buildGmhMapLayers(
          isDark: context.isDark,
          packageName: 'fr.gmhvtc.client',
        ),
        if (_routeInfo != null)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _routeInfo!.points,
                color: context.primary,
                strokeWidth: 4.0,
              ),
            ],
          ),
        if ((_rideState == RideState.accepted ||
                _rideState == RideState.arrived) &&
            _driverApproachPoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _driverApproachPoints,
                color: Colors.blueAccent,
                strokeWidth: 5.0,
              ),
            ],
          ),
        MarkerLayer(
          markers: _buildMarkers(),
        ),
      ],
    );
  }

  double _calculateBearing(LatLng start, LatLng end) {
    double lat1 = start.latitude * math.pi / 180.0;
    double lng1 = start.longitude * math.pi / 180.0;
    double lat2 = end.latitude * math.pi / 180.0;
    double lng2 = end.longitude * math.pi / 180.0;

    double dLon = (lng2 - lng1);

    double y = math.sin(dLon) * math.cos(lat2);
    double x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);

    double brng = math.atan2(y, x);
    return brng;
  }

  List<Marker> _buildMarkers() {
    List<Marker> markers = [];

    if (_pickup != null) {
      markers.add(Marker(
        point: LatLng(_pickup!.lat, _pickup!.lng),
        width: 120,
        height: 120,
        child: Builder(builder: (ctx) {
          if (_rideState == RideState.searching) {
            return AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final v1 = _pulseController.value;
                final v2 = (v1 - 0.33) % 1.0;
                final v3 = (v1 - 0.66) % 1.0;

                Widget buildRing(double v) {
                  if (v < 0) v += 1.0;
                  return Container(
                    width: 120 * v,
                    height: 120 * v,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.primary.withValues(alpha: (1 - v) * 0.5),
                      border: Border.all(
                          color: context.primary.withValues(alpha: 1 - v),
                          width: 1.5),
                    ),
                  );
                }

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    buildRing(v1),
                    buildRing(v2),
                    buildRing(v3),
                    Icon(Icons.person_pin_circle,
                        color: context.isDark ? Colors.white : Colors.black,
                        size: 36),
                  ],
                );
              },
            );
          }
          return Icon(Icons.person_pin_circle,
              color: context.isDark ? Colors.white : Colors.black, size: 36);
        }),
      ));
    }

    if (_destination != null) {
      markers.add(Marker(
        point: LatLng(_destination!.lat, _destination!.lng),
        width: 40,
        height: 40,
        child: const Icon(Icons.location_on, color: Colors.red, size: 40),
      ));
    }

    // Available drivers map markers
    if (_rideState == RideState.initial ||
        _rideState == RideState.route_calculated) {
      for (final d in _availableDrivers) {
        if (!_isRecentDriver(d)) continue;
        if (d['latitude'] != null && d['longitude'] != null) {
          markers.add(Marker(
            point: LatLng((d['latitude'] as num).toDouble(),
                (d['longitude'] as num).toDouble()),
            width: 34,
            height: 34,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: context.primary, width: 2),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black26,
                      blurRadius: 4,
                      offset: Offset(0, 2))
                ],
              ),
              child: const Icon(Icons.directions_car,
                  color: Colors.black87, size: 20),
            ),
          ));
        }
      }
    }

    // Assigned Driver(s) marker
    if (_rideState == RideState.accepted ||
        _rideState == RideState.arrived ||
        _rideState == RideState.in_progress) {
      if (_currentGroupId != null && _activeRides.isNotEmpty) {
        for (final ride in _activeRides) {
          final rideId = ride['id'];
          if (ride['driverLat'] != null && ride['driverLng'] != null) {
            LatLng driverPos = LatLng((ride['driverLat'] as num).toDouble(),
                (ride['driverLng'] as num).toDouble());
            double angle = 0;

            if (_oldGroupDriverPositions.containsKey(rideId) &&
                _newGroupDriverPositions.containsKey(rideId) &&
                _groupDriverMoveController != null) {
              final oldPos = _oldGroupDriverPositions[rideId]!;
              final newPos = _newGroupDriverPositions[rideId]!;
              final t = _groupDriverMoveController!.value;
              final lat =
                  oldPos.latitude + (newPos.latitude - oldPos.latitude) * t;
              final lng =
                  oldPos.longitude + (newPos.longitude - oldPos.longitude) * t;
              driverPos = LatLng(lat, lng);
              angle = _calculateBearing(oldPos, newPos);
            }

            markers.add(Marker(
              point: driverPos,
              width: 40,
              height: 40,
              child: Transform.rotate(
                angle: angle,
                child: Container(
                  decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: context.primary, width: 2)),
                  child: const Icon(Icons.navigation,
                      color: Colors.black, size: 20),
                ),
              ),
            ));
          }
        }
      } else if (_driverLat != null && _driverLng != null) {
        LatLng driverPos = LatLng(_driverLat!, _driverLng!);
        double angle = 0;
        if (_oldDriverPos != null &&
            _newDriverPos != null &&
            _driverMoveController != null) {
          final t = _driverMoveController!.value;
          final lat = _oldDriverPos!.latitude +
              (_newDriverPos!.latitude - _oldDriverPos!.latitude) * t;
          final lng = _oldDriverPos!.longitude +
              (_newDriverPos!.longitude - _oldDriverPos!.longitude) * t;
          driverPos = LatLng(lat, lng);
          angle = _calculateBearing(_oldDriverPos!, _newDriverPos!);
        }

        markers.add(Marker(
          point: driverPos,
          width: 40,
          height: 40,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.primary, width: 2)),
              child:
                  const Icon(Icons.navigation, color: Colors.black, size: 20),
            ),
          ),
        ));
      }
    }

    return markers;
  }

  Widget _buildDrawer(BuildContext context) {
    final String initial =
        user?.email?.isNotEmpty == true ? user!.email![0].toUpperCase() : 'G';
    final String displayName =
        user?.email?.split('@').first.toUpperCase() ?? 'MEMBRE VIP';

    return Drawer(
      backgroundColor: context.bg,
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 20,
                bottom: 30,
                left: 24,
                right: 24),
            decoration: BoxDecoration(
              gradient: AppTheme.getPrimaryGradient(context),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 10,
                    offset: const Offset(0, 5))
              ],
            ),
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 5)
                    ],
                  ),
                  child: CircleAvatar(
                    radius: 35,
                    backgroundColor: context.surface,
                    child: Text(initial,
                        style: TextStyle(
                            color: context.primary,
                            fontSize: 32,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(displayName,
                          style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text('MEMBRE PREMIUM',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10),
              children: [
                _buildDrawerItem(
                    Icons.history,
                    'Mes Courses',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const HistoryScreen()))),
                _buildDrawerItem(
                    Icons.person,
                    'Mon Profil',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ProfileScreen()))),
                _buildDrawerItem(
                    Icons.payment,
                    'Moyen de paiement',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const PaymentMethodsScreen()))),
                _buildDrawerItem(
                    Icons.card_giftcard,
                    'Parrainage',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ReferralScreen()))),
                const Divider(height: 30),
                _buildDrawerItem(
                    Icons.help_outline,
                    'Aide et assistance',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const HelpScreen()))),
                _buildDrawerItem(
                    Icons.gavel_rounded,
                    'Mentions Légales',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const LegalScreen()))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text('GMH VTC v1.0.0',
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawerItem(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: Icon(icon, color: context.primary, size: 28),
      title: Text(title,
          style: TextStyle(
              color: context.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.bold)),
      trailing: Icon(Icons.arrow_forward_ios,
          color: context.textSecondary.withValues(alpha: 0.5), size: 16),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
  }

  Widget _buildTopBar() {
    Widget rightAction;
    if (_rideState == RideState.searching) {
      rightAction = GlassContainer(
        borderRadius: 20,
        padding: EdgeInsets.zero,
        child: IconButton(
          icon: Icon(Icons.close,
              color: context.isDark ? Colors.white : Colors.black),
          onPressed: _cancelRide,
        ),
      );
    } else if (_rideState == RideState.accepted ||
        _rideState == RideState.arrived ||
        _rideState == RideState.in_progress) {
      rightAction = FloatingActionButton.small(
        heroTag: 'sos_btn',
        backgroundColor: Colors.red,
        onPressed: () {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Urgence SOS',
                  style: TextStyle(color: Colors.red)),
              content: const Text(
                  'Voulez-vous vraiment appeler les services d\'urgence (112) ?\nVotre position sera partagée.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Annuler')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final uri = Uri.parse('tel:112');
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri);
                    } else if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content:
                                  Text('Impossible de lancer l\'appel.')));
                    }
                  },
                  child: const Text('APPELER LE 112',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
        child: const Icon(Icons.shield, color: Colors.white, size: 20),
      );
    } else {
      rightAction = GlassContainer(
        borderRadius: 20,
        padding: EdgeInsets.zero,
        child: IconButton(
          icon: Icon(Icons.person,
              color: context.isDark ? Colors.white : Colors.black),
          onPressed: () {
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()));
          },
        ),
      );
    }

    return Positioned(
      top: MediaQuery.of(context).padding.top + 12,
      left: 16,
      right: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GlassContainer(
            borderRadius: 20,
            padding: EdgeInsets.zero,
            child: IconButton(
              icon: Icon(Icons.menu,
                  color: context.isDark ? Colors.white : Colors.black),
              onPressed: () {
                _scaffoldKey.currentState?.openDrawer();
              },
            ),
          ),

          // Titre de l'application
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'GMH VTC',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: context.primary,
                  letterSpacing: 2,
                ),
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

          rightAction,
        ],
      ),
    );
  }

  Widget _buildBottomSheet() {
    if (_rideState == RideState.accepted ||
        _rideState == RideState.arrived ||
        _rideState == RideState.in_progress) {
      if (_currentGroupId != null && _activeRides.isNotEmpty) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.65),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              itemCount: _activeRides.length,
              itemBuilder: (context, index) {
                final ride = _activeRides[index];
                if (ride['status'] == 'completed' ||
                    ride['status'] == 'cancelled')
                  return const SizedBox.shrink();

                final rState = ride['status'] == 'accepted'
                    ? bottom_sheet.RideState.driverArriving
                    : (ride['status'] == 'arrived'
                        ? bottom_sheet.RideState.driverArrived
                        : bottom_sheet.RideState.inTransit);

                final vehicleOpt = PricingService.vehicleOptions.firstWhere(
                    (v) => v.name == ride['vehicleType'],
                    orElse: () => PricingService.vehicleOptions.first);

                return bottom_sheet.ActiveRideBottomSheet(
                  isGroupCard: true,
                  state: rState,
                  vehicle: vehicleOpt,
                  progress: 0.5,
                  driverIsFinishingRide:
                      ride['driverIsFinishingRide'] == true,
                  onCancel: () => _cancelSpecificRide(ride['id']),
                  driverId: ride['driverId'],
                  driverName: ride['driverName'] ?? 'Chauffeur ${index + 1}',
                  otpCode:
                      ride['requirePinCode'] == true ? ride['otpCode'] : null,
                  hasUnreadMessages: _unreadRideIds.contains(ride['id']),
                  onChat: () {
                    setState(() {
                      _unreadRideIds.remove(ride['id']);
                    });
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RideChatScreen(
                          rideId: ride['id'],
                          senderRole: 'client',
                          senderName: 'Client',
                          recipientName: ride['driverName'] ?? 'Chauffeur',
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
      }
      if (_currentRideId == null) return const SizedBox.shrink();

      final activeState = _rideState == RideState.accepted
          ? bottom_sheet.RideState.driverArriving
          : (_rideState == RideState.arrived
              ? bottom_sheet.RideState.driverArrived
              : bottom_sheet.RideState.inTransit);

      return Align(
        alignment: Alignment.bottomCenter,
        child: bottom_sheet.ActiveRideBottomSheet(
          state: activeState,
          vehicle: _selectedVehicle,
          progress: 0.5,
          driverIsFinishingRide:
              _currentRideData?['driverIsFinishingRide'] == true,
          destinationAddress:
              _currentRideData?['destinationAddress']?.toString() ??
                  _currentRideData?['destination']?['address']?.toString() ??
                  _destination?.address,
          onEditDestination: _currentRideId != null
              ? () => _changeActiveRideDestination(_currentRideId!)
              : null,
          onCancel: _cancelRide,
          driverId: _currentRideData?['driverId'],
          driverName: _currentRideData?['driverName'] ?? 'Chauffeur',
          otpCode: (_currentRideData != null &&
                  _currentRideData!['requirePinCode'] == true)
              ? _currentRideData!['otpCode']
              : null,
          driverRating:
              (_currentRideData?['driverRating'] as num?)?.toDouble() ?? 4.9,
          hasUnreadMessages:
              _currentRideId != null && _unreadRideIds.contains(_currentRideId),
          onChat: () {
            if (_currentRideId == null) return;
            setState(() {
              _unreadRideIds.remove(_currentRideId!);
            });
            Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RideChatScreen(
                    rideId: _currentRideId!,
                    senderRole: 'client',
                    senderName: 'Client',
                    recipientName:
                        _currentRideData?['driverName'] ?? 'Chauffeur',
                  ),
                ));
          },
          onCall: () async {
            final driverPhone =
                (_currentRideData?['driverPhone'] as String?)?.trim() ?? '';
            if (driverPhone.isEmpty) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Numéro du chauffeur indisponible. Utilisez le chat.',
                    ),
                  ),
                );
              }
              return;
            }
            final url = Uri(scheme: 'tel', path: driverPhone);
            if (await canLaunchUrl(url)) {
              await launchUrl(url);
            }
          },
        ),
      );
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_unpaidDebtCents > 0) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.redAccent.withAlpha(110)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.redAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Frais d’annulation impayés : ${(_unpaidDebtCents / 100).toStringAsFixed(2)} €',
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_rideState == RideState.initial && _destination != null) ...[
                  Text('Destination sélectionnée', style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold, color: context.textPrimary)),
                  const SizedBox(height: 8),
                  Text(_destination!.displayName, style: TextStyle(color: context.textSecondary)),
                  const SizedBox(height: 12),
                  if (_pickup == null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () =>
                              _editRideAddress(isDestination: false),
                          icon: const Icon(Icons.trip_origin),
                          label: const Text('Choisir mon départ'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _getCurrentLocation(showFeedback: true),
                          icon: const Icon(Icons.my_location),
                          label: const Text('Ma position'),
                        ),
                      ],
                    )
                  else ...[
                    Text('Départ : ${_pickup!.displayName}', style: TextStyle(color: context.textSecondary)),
                    ElevatedButton.icon(
                      onPressed: _calculateRoute,
                      icon: const Icon(Icons.route),
                      label: const Text('Calculer le trajet'),
                    ),
                  ],
                  TextButton(onPressed: () => _editRideAddress(isDestination: true), child: const Text('Modifier la destination')),
                ] else if (_rideState == RideState.initial) ...[
                  Text('Où allez-vous ?',
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimary)),
                  const SizedBox(height: 16),
                  PremiumCard(
                    onTap: _openSearch,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        const Icon(Icons.search, color: Colors.grey),
                        const SizedBox(width: 12),
                        Text('Rechercher une destination',
                            style: TextStyle(
                                color: context.textSecondary, fontSize: 16)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _buildShortcutButton(
                          icon: Icons.home_rounded,
                          title: 'Domicile',
                          color: context.primary,
                          onTap: () => _handleShortcut('home', 'Domicile'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildShortcutButton(
                          icon: Icons.work_rounded,
                          title: 'Travail',
                          color: Colors.blueAccent,
                          onTap: () => _handleShortcut('work', 'Travail'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (var index = 0;
                      index < _quickDestinations.length;
                      index += 2) ...[
                    Row(children: [
                      for (var offset = 0; offset < 2; offset++) ...[
                        if (offset > 0) const SizedBox(width: 12),
                        Expanded(
                            child: _buildShortcutButton(
                          icon: _quickDestinations[index + offset].$2,
                          title: _quickDestinations[index + offset].$1,
                          color: context.primary,
                          onTap: () => _selectQuickDestination(
                              _quickDestinations[index + offset].$3),
                        )),
                      ],
                    ]),
                    const SizedBox(height: 10),
                  ],
                ] else if (_rideState == RideState.route_calculated) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: context.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.divider),
                    ),
                    child: Column(
                      children: [
                        _buildEditableRideAddress(
                          icon: Icons.trip_origin_rounded,
                          color: Colors.green,
                          label: 'Départ',
                          place: _pickup,
                          onTap: () => _editRideAddress(isDestination: false),
                        ),
                        Divider(height: 1, color: context.divider),
                        _buildEditableRideAddress(
                          icon: Icons.location_on_rounded,
                          color: context.primary,
                          label: 'Arrivée',
                          place: _destination,
                          onTap: () => _editRideAddress(isDestination: true),
                        ),
                      ],
                    ),
                  ),
                  Text('Choisissez votre véhicule',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimary)),
                  const SizedBox(height: 16),
                  Column(
                    children: PricingService.vehicleOptions
                        .map((v) => _buildVehicleOption(v, _routeInfo!))
                        .toList(),
                  ),
                  if (_selectedVehicle.id == 'group') ...[
                    const SizedBox(height: 16),
                    Text('Nombre de passagers',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: context.textPrimary)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () {
                              if (_groupPassengers > 7) {
                                setState(() {
                                  _groupPassengers--;
                                  _resetPromo();
                                });
                              }
                            }),
                        Text('$_groupPassengers',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: context.textPrimary)),
                        IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () {
                              setState(() {
                                _groupPassengers++;
                                _resetPromo();
                              });
                            }),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: context.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.info_outline,
                                  color: context.primary, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Flotte prévue : ${_getFleetDescription(_groupPassengers)}',
                                  style: TextStyle(
                                      color: context.primary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.only(left: 28),
                            child: Text(
                              'Note : la composition réelle de la flotte dépend de la disponibilité et de l\'acceptation des chauffeurs (fournie à titre indicatif).',
                              style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic),
                            ),
                          ),
                        ],
                      ),
                    )
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Icon(
                        _selectedVehicle.id == 'group'
                            ? Icons.payments_outlined
                            : Icons.payment,
                        color: _selectedVehicle.id == 'group'
                            ? context.primary
                            : Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedVehicle.id == 'group'
                              ? 'Paiement : Espèces (obligatoire pour Groupe)'
                              : 'Paiement: $_paymentMethod',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (_selectedVehicle.id != 'group')
                        TextButton(
                          onPressed: () async {
                            final method = await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const PaymentMethodsScreen(),
                              ),
                            );
                            if (method != null) {
                              setState(
                                () => _paymentMethod = method as String,
                              );
                            }
                          },
                          child: const Text('Modifier'),
                        )
                      else
                        Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: context.textSecondary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _promoController,
                          decoration: InputDecoration(
                            hintText: 'Code promo',
                            hintStyle: TextStyle(
                                color: context.textSecondary, fontSize: 13),
                            prefixIcon: const Icon(Icons.local_offer, size: 18),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: context.divider),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: context.divider),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: context.primary),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _applyPromoCode,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: context.primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                        ),
                        child: const Text('Appliquer',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  if (_appliedPromo != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0, left: 4),
                      child: Text(
                        '✓ Code $_appliedPromo appliqué (-${_promoDiscount.toStringAsFixed(2)}€)',
                        style: const TextStyle(
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 16),
                  PremiumButton(
                    text: 'Commander',
                    onPressed: _requestRide,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _showScheduleSheet,
                      icon: Icon(Icons.calendar_month, color: context.primary),
                      label: Text(
                        'Planifier pour plus tard',
                        style: TextStyle(
                          color: context.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: context.primary),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ] else if (_rideState == RideState.searching) ...[
                  const Center(child: CircularProgressIndicator()),
                  const SizedBox(height: 16),
                  const Center(
                      child: Text('Recherche de chauffeur en cours...',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVehicleOption(VehicleOption vehicle, RouteInfo route) {
    double basePrice = PricingService.calculatePrice(vehicle, route,
        passengers: _groupPassengers);
    double finalPrice = math.max(0.0, basePrice - _promoDiscount);
    final isSelected = _selectedVehicle.id == vehicle.id;

    String carModels = "";
    String maxPassengers = "4 max";
    String badgeLabel = "Économique";
    if (vehicle.id == 'eco') {
      carModels = "Peugeot 308, Toyota Yaris ou similaire";
      maxPassengers = "4 max";
      badgeLabel = "Économique";
    } else if (vehicle.id == 'elec') {
      carModels = "Véhicule 100% électrique";
      maxPassengers = "4 max";
      badgeLabel = "100% Électrique";
    } else if (vehicle.id == 'confort') {
      carModels = "Peugeot 508 Hybrid, Tesla Model 3";
      maxPassengers = "3 max";
      badgeLabel = "Confort";
    } else if (vehicle.id == 'premium') {
      carModels = "Mercedes Classe S, Audi A8";
      maxPassengers = "2 max";
      badgeLabel = "Premium VIP";
    } else if (vehicle.id == 'van') {
      carModels = "Mercedes Classe V, VW Caravelle";
      maxPassengers = "6 max";
      badgeLabel = "Van";
    } else if (vehicle.id == 'group') {
      carModels = "Flotte de plusieurs véhicules";
      maxPassengers = "7+";
      badgeLabel = "Groupe";
    }

    return GestureDetector(
      onTap: () => setState(() {
        final wasGroup = _selectedVehicle.id == 'group';
        _selectedVehicle = vehicle;
        if (vehicle.id == 'group') {
          if (!wasGroup && _paymentMethod != 'Espèces') {
            _previousNonGroupPaymentMethod = _paymentMethod;
          }
          _paymentMethod = 'Espèces';
        } else if (wasGroup && _previousNonGroupPaymentMethod != null) {
          _paymentMethod = _previousNonGroupPaymentMethod!;
          _previousNonGroupPaymentMethod = null;
        }
        _resetPromo();
      }),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? context.primary.withValues(alpha: 0.1)
              : context.surface,
          border: Border.all(
              color: isSelected ? context.primary : context.divider,
              width: isSelected ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(context.isDark ? 30 : 5),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected
                    ? context.primary.withValues(alpha: 0.15)
                    : context.divider.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                vehicle.icon,
                color: isSelected ? context.primary : context.textPrimary,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        vehicle.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: context.textPrimary,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: context.divider,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badgeLabel,
                          style: TextStyle(
                            fontSize: 10,
                            color: context.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? context.primary.withValues(alpha: 0.12)
                              : context.divider.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.person,
                              size: 10,
                              color: isSelected
                                  ? context.primary
                                  : context.textSecondary,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              maxPassengers,
                              style: TextStyle(
                                fontSize: 10,
                                color: isSelected
                                    ? context.primary
                                    : context.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    carModels,
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_appliedPromo != null)
                  Text(
                    '${basePrice.toStringAsFixed(2)} €',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 12,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                Text(
                  '${finalPrice.toStringAsFixed(2)} €',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: context.textPrimary,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShortcutButton(
      {required IconData icon,
      required String title,
      required Color color,
      required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: context.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.divider),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text(title,
                style: TextStyle(
                    color: context.textPrimary, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildEditableRideAddress({
    required IconData icon,
    required Color color,
    required String label,
    required Place? place,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          color: context.textSecondary, fontSize: 11)),
                  const SizedBox(height: 2),
                  Text(
                    place?.shortName ?? 'Choisir une adresse',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.edit_outlined, size: 18, color: context.textSecondary),
          ],
        ),
      ),
    );
  }

  void _handleShortcut(String type, String fallbackName) {
    if (_favorites.containsKey(type)) {
      final fav = _favorites[type];
      final rawAddress = (fav['address'] ?? fav['displayName'] ?? fallbackName) as String?;
      final formatted = AddressUtils.formatAddress(rawAddress);
      final place = Place(
        displayName: formatted,
        address: formatted,
        lat: double.parse(fav['lat'].toString()),
        lng: double.parse(fav['lng'].toString()),
      );
      setState(() {
        _destination = place;
        _rideState = RideState.initial;
      });
      _calculateRoute();
    } else {
      _openSearch();
    }
  }
}
