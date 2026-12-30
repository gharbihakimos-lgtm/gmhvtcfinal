import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationPermissionStatus {
  final bool granted;
  final String? message;
  const LocationPermissionStatus({required this.granted, this.message});
}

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

  Future<LocationPermissionStatus> checkAndRequestPermissionsDetailed() async {
    try {
      if (!kIsWeb) {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          return const LocationPermissionStatus(
            granted: false,
            message: 'Les services de localisation sont désactivés.',
          );
        }
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const LocationPermissionStatus(
            granted: false,
            message:
                'Localisation refusée. Autorisez-la dans le navigateur (icône cadenas/réglages).',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationPermissionStatus(
          granted: false,
          message:
              'Localisation bloquée. Réactivez-la dans les paramètres du site/téléphone.',
        );
      }

      return const LocationPermissionStatus(granted: true);
    } catch (e) {
      return LocationPermissionStatus(
        granted: false,
        message: 'Erreur de permission GPS : $e',
      );
    }
  }

  Future<bool> checkAndRequestPermissions() async {
    final status = await checkAndRequestPermissionsDetailed();
    if (!status.granted && status.message != null) {
      debugPrint(status.message);
    }
    return status.granted;
  }

  /// Tries a high-accuracy fix briefly, then falls back to low/network accuracy
  /// so desktop browsers (without hardware GPS) resolve immediately.
  Future<Position> getCurrentPositionWithFallback() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
    } catch (_) {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 12),
        ),
      );
    }
  }

  Future<void> startTracking() async {
    final permStatus = await checkAndRequestPermissionsDetailed();
    if (!permStatus.granted) {
      _locationController.addError(
        permStatus.message ?? 'Permission GPS refusée.',
      );
      return;
    }

    late LocationSettings locationSettings;

    if (kIsWeb) {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 0,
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
    // Request an initial fix without blocking the online toggle.
    unawaited(_publishInitialPosition());
  }

  Future<void> retryInitialPosition() async {
    final permStatus = await checkAndRequestPermissionsDetailed();
    if (!permStatus.granted) {
      _locationController.addError(
        permStatus.message ?? 'Permission GPS refusée.',
      );
      return;
    }
    try {
      final position = await getCurrentPositionWithFallback();
      _currentPosition = position;
      _locationController.add(position);
    } catch (error) {
      debugPrint('Position initiale indisponible : $error');
      _locationController.addError(
        'Position GPS introuvable. Vérifiez la localisation du navigateur/appareil.',
      );
    }
  }

  Future<void> _publishInitialPosition() async {
    try {
      final position = await getCurrentPositionWithFallback();
      if (!isTracking) return;
      _currentPosition = position;
      _locationController.add(position);
    } catch (error) {
      debugPrint('Position initiale indisponible : $error');
      if (isTracking) {
        _locationController.addError(
          'Position GPS introuvable. Vérifiez la localisation du navigateur/appareil.',
        );
      }
    }
  }

  void stopTracking() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    _currentPosition = null;
  }
}
