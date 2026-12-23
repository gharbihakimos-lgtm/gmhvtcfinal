class Place {
  final String displayName;
  final String address;
  final double lat;
  final double lng;

  const Place({
    required this.displayName,
    required this.address,
    required this.lat,
    required this.lng,
  });

  factory Place.fromNominatim(Map<String, dynamic> json) {
    return Place(
      displayName: json['display_name'] ?? '',
      address: json['display_name'] ?? '',
      lat: double.parse(json['lat'].toString()),
      lng: double.parse(json['lon'].toString()),
    );
  }

  /// Returns a shortened version: "Street, City" instead of the full address.
  String get shortName {
    final parts = displayName.split(',');
    if (parts.length >= 2) {
      return '${parts[0].trim()}, ${parts[1].trim()}';
    }
    return displayName;
  }

  @override
  String toString() => shortName;
}
