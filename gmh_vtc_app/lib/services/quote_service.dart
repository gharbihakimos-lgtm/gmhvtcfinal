import 'package:cloud_functions/cloud_functions.dart';

import '../models/place.dart';

/// Véhicule d'une flotte (course Groupe), avec le prix servé par le serveur.
class QuoteVehicle {
  final String vehicleId;
  final String name;
  final double basePrice;
  final double promoDiscount;
  final double price;
  final int basePriceCents;
  final int promoDiscountCents;
  final int priceCents;

  const QuoteVehicle({
    required this.vehicleId,
    required this.name,
    required this.basePrice,
    required this.promoDiscount,
    required this.price,
    required this.basePriceCents,
    required this.promoDiscountCents,
    required this.priceCents,
  });

  factory QuoteVehicle.fromMap(Map<String, dynamic> map) {
    int cents(dynamic value) => (value is num) ? value.toInt() : int.tryParse('$value') ?? 0;
    return QuoteVehicle(
      vehicleId: (map['vehicleId'] as String?) ?? '',
      name: (map['name'] as String?) ?? '',
      basePrice: (map['basePrice'] as num?)?.toDouble() ?? 0,
      promoDiscount: (map['promoDiscount'] as num?)?.toDouble() ?? 0,
      price: (map['price'] as num?)?.toDouble() ?? 0,
      basePriceCents: cents(map['basePriceCents']),
      promoDiscountCents: cents(map['promoDiscountCents']),
      priceCents: cents(map['priceCents']),
    );
  }
}

/// Devis généré par la fonction Cloud `createRideQuote`.
/// Le montant définitif d'une course vient de ici, jamais du calcul client.
class RideQuote {
  final String quoteId;
  final double price;
  final double basePrice;
  final double promoDiscount;
  final double distanceKm;
  final double durationMins;
  final double surge;
  final String vehicleId;
  final String vehicleName;
  final List<QuoteVehicle> vehicles;

  const RideQuote({
    required this.quoteId,
    required this.price,
    required this.basePrice,
    required this.promoDiscount,
    required this.distanceKm,
    required this.durationMins,
    this.surge = 1.0,
    required this.vehicleId,
    required this.vehicleName,
    required this.vehicles,
  });

  bool get isGroup => vehicleId == 'group';

  factory RideQuote.fromMap(Map<String, dynamic> map) {
    final rawVehicles = map['vehicles'];
    final vehicles = rawVehicles is List
        ? rawVehicles
            .whereType<Map>()
            .map((e) => QuoteVehicle.fromMap(Map<String, dynamic>.from(e)))
            .toList()
        : <QuoteVehicle>[];

    final fallback = vehicles.isNotEmpty ? vehicles.first : null;
    return RideQuote(
      quoteId: (map['quoteId'] as String?) ?? '',
      price: (map['price'] as num?)?.toDouble() ?? fallback?.price ?? 0,
      basePrice: (map['basePrice'] as num?)?.toDouble() ?? fallback?.basePrice ?? 0,
      promoDiscount: (map['promoDiscount'] as num?)?.toDouble() ?? fallback?.promoDiscount ?? 0,
      distanceKm: (map['distanceKm'] as num?)?.toDouble() ?? 0,
      durationMins: (map['durationMins'] as num?)?.toDouble() ?? 0,
      surge: (map['surge'] as num?)?.toDouble() ?? 1.0,
      vehicleId: (map['vehicleId'] as String?) ?? fallback?.vehicleId ?? '',
      vehicleName: (map['vehicleName'] as String?) ?? fallback?.name ?? '',
      vehicles: vehicles,
    );
  }
}

class QuoteService {
  static final _functions = FirebaseFunctions.instanceFor(region: 'europe-west1');

  /// Demande un devis au serveur. Lève une exception si le serveur refuse.
  static Future<RideQuote> create({
    required Place pickup,
    required Place destination,
    required String vehicleId,
    required int passengers,
    String? promoCode,
    DateTime? scheduledAt,
  }) async {
    final result = await _functions.httpsCallable('createRideQuote').call({
      'pickup': {
        'lat': pickup.lat,
        'lng': pickup.lng,
        'address': pickup.address,
      },
      'destination': {
        'lat': destination.lat,
        'lng': destination.lng,
        'address': destination.address,
      },
      'vehicleId': vehicleId,
      'passengers': passengers,
      if (promoCode != null && promoCode.isNotEmpty) 'promoCode': promoCode,
      if (scheduledAt != null)
        'scheduledAt': scheduledAt.toUtc().toIso8601String(),
    });
    return RideQuote.fromMap(Map<String, dynamic>.from(result.data as Map));
  }
}
