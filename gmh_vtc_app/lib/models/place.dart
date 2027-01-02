import '../utils/address_utils.dart';

class Place {
  final String displayName;
  final String address;
  final double lat;
  final double lng;
  final String? googlePlaceId;

  const Place({
    required this.displayName,
    required this.address,
    required this.lat,
    required this.lng,
    this.googlePlaceId,
  });

  bool get needsResolution => googlePlaceId != null && lat == 0 && lng == 0;

  factory Place.fromNominatim(Map<String, dynamic> json) {
    final addr = json['address'] is Map
        ? Map<String, dynamic>.from(json['address'] as Map)
        : null;
    final formatted = AddressUtils.formatNominatimComponents(
      addr,
      fallbackName: json['name'] as String?,
      displayName: json['display_name'] as String?,
    );
    return Place(
      displayName: formatted,
      address: formatted,
      lat: double.parse(json['lat'].toString()),
      lng: double.parse(json['lon'].toString()),
    );
  }

  /// Returns the normalized address: "numéro type et nom de rue, code postal ville".
  String get shortName => AddressUtils.formatAddress(displayName);

  @override
  String toString() => shortName;
}
