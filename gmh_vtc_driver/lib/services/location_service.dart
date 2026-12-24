import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationService {
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  StreamSubscription<Position>? _positionStreamSubscription;
  final StreamController<Position> _locationController =
      StreamController<Position>.broadcast();
  Stream<Position> get locationStream => _locationController.stream;

  Position? _currentPosition;
  Position? get currentPosition => _currentPosition;
  bool get isTracking => _positionStreamSubscription != null;

  Future<bool> checkAndRequestPermissions() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      debugPrint('Les services de localisation sont désactivés.');
      return false;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        debugPrint('Les permissions de localisation sont refusées');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      debugPrint(
        'Les permissions de localisation sont refusées de façon permanente.',
      );
      return false;
    }

    return true;
  }

  Future<void> startTracking() async {
    final hasPermission = await checkAndRequestPermissions();
    if (!hasPermission) return;

    late LocationSettings locationSettings;

    if (kIsWeb) {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        forceLocationManager: true,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationText:
              "L'application GMH Chauffeur utilise votre position en arrière-plan pour recevoir des courses.",
          notificationTitle: "GMH Chauffeur Actif",
          enableWakeLock: true,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 10,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );
    }

    await _positionStreamSubscription?.cancel();
    _positionStreamSubscription =
        Geolocator.getPositionStream(locationSettings: locationSettings).listen(
          (Position position) {
            _currentPosition = position;
            _locationController.add(position);
          },
          onError: (e) {
            debugPrint('Erreur positionStream: $e');
            _locationController.addError(e);
          },
        );
    // Request an initial fix without blocking the online toggle. The browser
    // can take time to obtain a position, especially on a stationary device.
    unawaited(_publishInitialPosition());
  }

  Future<void> _publishInitialPosition() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!isTracking) return;
      _currentPosition = position;
      _locationController.add(position);
    } catch (error) {
      debugPrint('Position initiale indisponible : $error');
      if (isTracking) _locationController.addError(error);
    }
  }

  void stopTracking() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    _currentPosition = null;
  }
}
