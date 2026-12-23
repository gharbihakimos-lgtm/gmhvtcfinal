import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:flutter_stripe/flutter_stripe.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'services/pricing_service.dart';
import 'services/push_notification_service.dart';
import 'theme/app_theme.dart';

final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.light);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  PushNotificationService().initialize().catchError((e) {
    debugPrint('FCM initialization error: $e');
  });
  PricingService.startListening();
  
  if (!kIsWeb) {
    Stripe.publishableKey = 'pk_live_51SJFejPrSp37VxZeAkP1D2sYx8GENYkiX2ObZKZzKR9ndzmlci4o3xPPfIscluALjXqNjHX8j8i4f7d8xyllxyoj00tGRxqCO4';
    await Stripe.instance.applySettings();
  }
  
  await initializeDateFormatting('fr_FR', null);
  runApp(const GMHVTCApp());
}

class GMHVTCApp extends StatelessWidget {
  const GMHVTCApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, ThemeMode currentMode, __) {
        // Ajuster la barre de statut selon le thème
        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: currentMode == ThemeMode.dark
                ? Brightness.light
                : Brightness.dark,
          ),
        );

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'GMH VTC',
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
