import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class NavigationService {
  static const String _prefKey = 'preferred_navigation_app';

  /// Returns 'In-App', 'Google Maps' or 'Waze'.
  static Future<String> getPreferredApp() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_prefKey);
    if (value == 'Google Maps' || value == 'Waze' || value == 'In-App') {
      return value!;
    }
    return 'In-App';
  }

  static Future<void> setPreferredApp(String app) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, app);
  }

  /// Launches Google Maps or Waze directly if selected in settings.
  /// Returns true if an external navigation app was launched.
  static Future<bool> launchPreferredNavigation(double lat, double lng) async {
    final app = await getPreferredApp();
    if (app == 'Waze') {
      await _launchWaze(lat, lng);
      return true;
    }
    if (app == 'Google Maps') {
      await _launchGoogleMaps(lat, lng);
      return true;
    }
    return false;
  }

  static Future<void> openNavigationMenu(
    BuildContext context,
    double lat,
    double lng,
  ) async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Ouvrir la navigation avec',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.navigation, color: Colors.blue),
                ),
                title: const Text(
                  'Waze',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.pop(ctx);
                  _launchWaze(lat, lng);
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Divider(color: Colors.grey[200]),
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.red.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.map, color: Colors.red),
                ),
                title: const Text(
                  'Google Maps',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.pop(ctx);
                  _launchGoogleMaps(lat, lng);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  static Future<void> _launchWaze(double lat, double lng) async {
    final url = Uri.parse('waze://?ll=$lat,$lng&navigate=yes');
    final fallbackUrl = Uri.parse(
      'https://waze.com/ul?ll=$lat,$lng&navigate=yes',
    );

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(fallbackUrl, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      await launchUrl(fallbackUrl, mode: LaunchMode.externalApplication);
    }
  }

  static Future<void> _launchGoogleMaps(double lat, double lng) async {
    final url = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
    final fallbackUrl = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving',
    );

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(fallbackUrl, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      await launchUrl(fallbackUrl, mode: LaunchMode.externalApplication);
    }
  }
}
