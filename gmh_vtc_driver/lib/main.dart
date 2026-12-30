import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

import 'services/push_notification_service.dart';
import 'services/ride_alert_service.dart';

const String themePreferenceKey = 'theme_mode_pref';
final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.light);
final ValueNotifier<String> themePreferenceNotifier = ValueNotifier('auto');
Timer? _autoThemeTimer;

ThemeMode resolveAutoThemeMode() {
  final hour = DateTime.now().hour;
  // Clair le jour (7h–20h), sombre la nuit (20h–7h)
  return (hour >= 7 && hour < 20) ? ThemeMode.light : ThemeMode.dark;
}

Future<void> applyThemePreference(String pref) async {
  final normalized = (pref == 'dark' || pref == 'auto') ? pref : 'light';
  themePreferenceNotifier.value = normalized;
  _autoThemeTimer?.cancel();
  _autoThemeTimer = null;

  if (normalized == 'auto') {
    themeNotifier.value = resolveAutoThemeMode();
    _autoThemeTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final target = resolveAutoThemeMode();
      if (themeNotifier.value != target) {
        themeNotifier.value = target;
      }
    });
  } else {
    themeNotifier.value = normalized == 'dark' ? ThemeMode.dark : ThemeMode.light;
  }

  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(themePreferenceKey, normalized);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final prefs = await SharedPreferences.getInstance();
    await applyThemePreference(prefs.getString(themePreferenceKey) ?? 'auto');
    await RideAlertService.instance.loadPreferences();
  } catch (e) {
    debugPrint("Preferences init error: $e");
  }
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (!kIsWeb) {
      try {
        await FirebaseCrashlytics.instance
            .setCrashlyticsCollectionEnabled(!kDebugMode);
        FlutterError.onError =
            FirebaseCrashlytics.instance.recordFlutterFatalError;
        PlatformDispatcher.instance.onError = (error, stack) {
          FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
          return true;
        };
      } catch (e) {
        debugPrint("Crashlytics init error: $e");
      }
    }
    try {
      const recaptchaKey = String.fromEnvironment('RECAPTCHA_V3_SITE_KEY');
      if (!kIsWeb || recaptchaKey.isNotEmpty) {
        await FirebaseAppCheck.instance.activate(
          providerAndroid: kReleaseMode
              ? const AndroidPlayIntegrityProvider()
              : const AndroidDebugProvider(),
          providerApple: kReleaseMode
              ? const AppleDeviceCheckProvider()
              : const AppleDebugProvider(),
          providerWeb: recaptchaKey.isNotEmpty
              ? ReCaptchaV3Provider(recaptchaKey)
              : null,
        );
      }
    } catch (e) {
      debugPrint("App Check init error: $e");
    }
    // Initialiser les notifications push en arrière-plan (sans bloquer le lancement)
    PushNotificationService().initialize().catchError((e) {
      debugPrint("FCM initialization error: $e");
    });
  } catch (e) {
    debugPrint("Firebase not initialized: $e");
  }
  await initializeDateFormatting('fr_FR', null);
  runApp(const DriverApp());
}

class DriverApp extends StatelessWidget {
  const DriverApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, ThemeMode currentMode, __) {
        return MaterialApp(
          title: 'GMH VTC Driver',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: currentMode,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('fr', 'FR'),
          ],
          home: const SplashScreen(),
        );
      },
    );
  }
}
