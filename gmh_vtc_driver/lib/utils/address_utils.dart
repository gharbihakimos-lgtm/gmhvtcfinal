class AddressUtils {
  static String formatAddress(String? address) {
    if (address == null || address.isEmpty) return 'Adresse inconnue';
    final parts = address.split(',').map((e) => e.trim()).toList();
    if (parts.length <= 3) return address;

    String street = parts[0];
    if (parts.length > 1 && !RegExp(r'^\d{5}$').hasMatch(parts[1])) {
      street += ', ${parts[1]}';
    }

    String zip = '';
    int zipIndex = -1;
    for (int i = 0; i < parts.length; i++) {
      if (RegExp(r'^\d{5}$').hasMatch(parts[i])) {
        zip = parts[i];
        zipIndex = i;
        break;
      }
    }

    if (zip.isNotEmpty) {
      String city = '';
      if (zipIndex >= 4 && parts[zipIndex - 1].toLowerCase().contains('france')) {
        city = parts[zipIndex - 4];
      } else if (zipIndex >= 1) {
        city = parts[zipIndex - 1];
      }
      return '$street, $zip $city';
    }

    return street;
  }
}
