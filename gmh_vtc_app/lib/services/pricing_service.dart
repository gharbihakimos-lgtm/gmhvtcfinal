import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/route_info.dart';

class VehicleOption {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  final double basePrice;
  final double pricePerKm;
  final double pricePerMin;
  final double minimumPrice;
  final int estimatedArrivalMin;

  const VehicleOption({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.basePrice,
    required this.pricePerKm,
    required this.pricePerMin,
    required this.minimumPrice,
    required this.estimatedArrivalMin,
  });

  VehicleOption copyWith({
    double? basePrice,
    double? pricePerKm,
    double? pricePerMin,
    double? minimumPrice,
  }) {
    return VehicleOption(
      id: id,
      name: name,
      description: description,
      icon: icon,
      basePrice: basePrice ?? this.basePrice,
      pricePerKm: pricePerKm ?? this.pricePerKm,
      pricePerMin: pricePerMin ?? this.pricePerMin,
      minimumPrice: minimumPrice ?? this.minimumPrice,
      estimatedArrivalMin: estimatedArrivalMin,
    );
  }
}

class PricingService {
  static const List<VehicleOption> _defaultVehicleOptions = [
    VehicleOption(
      id: 'eco',
      name: 'Éco',
      description: 'Berline économique',
      icon: Icons.directions_car_outlined,
      basePrice: 2.00,
      pricePerKm: 1.50,
      pricePerMin: 0.25,
      minimumPrice: 10.60,
      estimatedArrivalMin: 3,
    ),
    VehicleOption(
      id: 'elec',
      name: 'Élec',
      description: 'Véhicule 100% électrique',
      icon: Icons.electric_car_rounded,
      basePrice: 2.50,
      pricePerKm: 1.65,
      pricePerMin: 0.30,
      minimumPrice: 11.00,
      estimatedArrivalMin: 4,
    ),
    VehicleOption(
      id: 'confort',
      name: 'Confort',
      description: 'Berline haut de gamme',
      icon: Icons.directions_car_filled,
      basePrice: 3.50,
      pricePerKm: 1.90,
      pricePerMin: 0.35,
      minimumPrice: 12.00,
      estimatedArrivalMin: 5,
    ),
    VehicleOption(
      id: 'premium',
      name: 'Premium',
      description: 'Véhicule de luxe',
      icon: Icons.local_taxi,
      basePrice: 6.00,
      pricePerKm: 2.80,
      pricePerMin: 0.50,
      minimumPrice: 16.00,
      estimatedArrivalMin: 7,
    ),
    VehicleOption(
      id: 'van',
      name: 'Van',
      description: '1-6 passagers',
      icon: Icons.airport_shuttle,
      basePrice: 5.00,
      pricePerKm: 2.20,
      pricePerMin: 0.40,
      minimumPrice: 14.00,
      estimatedArrivalMin: 9,
    ),
    VehicleOption(
      id: 'group',
      name: 'Groupe',
      description: '7+ passagers',
      icon: Icons.groups,
      basePrice: 6.00,
      pricePerKm: 2.00,
      pricePerMin: 0.40,
      minimumPrice: 16.00,
      estimatedArrivalMin: 12,
    ),
  ];

  static List<VehicleOption> _vehicleOptions =
      List<VehicleOption>.from(_defaultVehicleOptions);
  static double _nightSurge = 1.20;
  static double _weekendSurge = 1.00;
  static double _commissionRate = 0.15;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _configSub;

  /// Incremented whenever Firestore `config/pricing` updates.
  static final ValueNotifier<int> configVersion = ValueNotifier<int>(0);

  /// Live vehicle pricing options (defaults until Firestore responds).
  static List<VehicleOption> get vehicleOptions => _vehicleOptions;

  static double get nightSurge => _nightSurge;
  static double get weekendSurge => _weekendSurge;

  /// Starts real-time listening on `config/pricing`. Safe to call multiple times.
  static void startListening() {
    if (_configSub != null) return;
    _configSub = FirebaseFirestore.instance
        .collection('config')
        .doc('pricing')
        .snapshots()
        .listen(
      (snapshot) {
        if (!snapshot.exists || snapshot.data() == null) return;
        applyConfigMap(snapshot.data()!);
      },
      onError: (Object error) {
        debugPrint('PricingService config listener error: $error');
      },
    );
  }

  static void applyConfigMap(Map<String, dynamic> data) {
    final globalMin = _toPositiveDouble(data['clientBaseFare']);
    final globalPerKm = _toPositiveDouble(data['perKmRate']);
    final rawCommission = _toPositiveDouble(data['commission']);
    final night = _toPositiveDouble(data['nightSurge']);
    final weekend = _toPositiveDouble(data['weekendSurge']);

    if (rawCommission != null && rawCommission <= 90) {
      _commissionRate = rawCommission / 100.0;
    }
    if (night != null && night >= 1.0) _nightSurge = night;
    if (weekend != null && weekend >= 1.0) _weekendSurge = weekend;

    final rawCategories = data['categories'];
    final categoriesMap = rawCategories is Map<String, dynamic>
        ? rawCategories
        : rawCategories is Map
            ? Map<String, dynamic>.from(rawCategories)
            : null;

    _vehicleOptions = _defaultVehicleOptions.map((def) {
      final rawCat = categoriesMap?[def.name];
      final catMap = rawCat is Map<String, dynamic>
          ? rawCat
          : rawCat is Map
              ? Map<String, dynamic>.from(rawCat)
              : null;

      final catBase = _toPositiveDouble(catMap?['baseFare']);
      final catPerKm = _toPositiveDouble(catMap?['perKmRate']);
      final catPerMin = _toPositiveDouble(catMap?['perMinRate']);

      return def.copyWith(
        basePrice: catBase ?? def.basePrice,
        pricePerKm: catPerKm ??
            (def.id == 'eco' && globalPerKm != null
                ? globalPerKm
                : def.pricePerKm),
        pricePerMin: catPerMin ?? def.pricePerMin,
        minimumPrice: def.id == 'eco' && globalMin != null
            ? globalMin
            : def.minimumPrice,
      );
    }).toList(growable: false);

    configVersion.value++;
  }

  static double? _toPositiveDouble(dynamic value) {
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite && d >= 0 ? d : null;
    }
    if (value is String) {
      final d = double.tryParse(value.replaceAll(',', '.').trim());
      return d != null && d.isFinite && d >= 0 ? d : null;
    }
    return null;
  }

  static double _activeSurgeMultiplier(DateTime now) {
    final isNight = now.hour >= 22 || now.hour < 6;
    final isWeekend =
        now.weekday == DateTime.saturday || now.weekday == DateTime.sunday;
    double multiplier = 1.0;
    if (isNight && _nightSurge > multiplier) multiplier = _nightSurge;
    if (isWeekend && _weekendSurge > multiplier) multiplier = _weekendSurge;
    return multiplier;
  }

  static VehicleOption _resolveLiveVehicle(VehicleOption vehicle) {
    return _vehicleOptions.firstWhere(
      (v) => v.id == vehicle.id,
      orElse: () => vehicle,
    );
  }

  /// Plancher légal ARPE France (9 € net/course, 1 €/km, 30 €/h = 0,50 €/min).
  static double _arpeMinGrossEuros(double distanceKm, double durationMinutes) {
    final rate = _commissionRate.clamp(0.0, 0.90);
    final byKm = (distanceKm > 0 ? distanceKm : 0.0) * 1.0;
    final byMin = (durationMinutes > 0 ? durationMinutes : 0.0) * 0.5;
    double minNet = 9.0;
    if (byKm > minNet) minNet = byKm;
    if (byMin > minNet) minNet = byMin;
    return (minNet / (1.0 - rate) * 100.0).ceilToDouble() / 100.0;
  }

  /// Calculates the ride price for a given [vehicle] and [route] using live config.
  static double calculatePrice(
    VehicleOption vehicle,
    RouteInfo route, {
    int passengers = 7,
  }) {
    final liveVehicle = _resolveLiveVehicle(vehicle);
    final surge = _activeSurgeMultiplier(DateTime.now());
    final distRounded = (route.distanceKm * 100).roundToDouble() / 100.0;
    final durRounded = (route.durationMinutes * 10).roundToDouble() / 10.0;
    final arpeFloor = _arpeMinGrossEuros(distRounded, durRounded);

    if (liveVehicle.id == 'group') {
      final van = _vehicleOptions.firstWhere((v) => v.id == 'van');
      final eco = _vehicleOptions.firstWhere((v) => v.id == 'eco');

      final List<VehicleOption> fleet = [];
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

      final baseGroupVehiclePrice = liveVehicle.basePrice +
          (distRounded * liveVehicle.pricePerKm) +
          (durRounded * liveVehicle.pricePerMin);

      final totalForOne = baseGroupVehiclePrice * surge;
      double singleVehiclePrice = totalForOne;
      if (liveVehicle.minimumPrice > singleVehiclePrice) {
        singleVehiclePrice = liveVehicle.minimumPrice;
      }
      if (arpeFloor > singleVehiclePrice) {
        singleVehiclePrice = arpeFloor;
      }

      return singleVehiclePrice * fleet.length;
    }

    final base = liveVehicle.basePrice +
        (distRounded * liveVehicle.pricePerKm) +
        (durRounded * liveVehicle.pricePerMin);

    double total = base * surge;
    if (liveVehicle.minimumPrice > total) total = liveVehicle.minimumPrice;
    if (arpeFloor > total) total = arpeFloor;
    return total;
  }

  static String formatPrice(double price) {
    return '${price.toStringAsFixed(2)} €';
  }
}
