import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';

/// Service centralisé pour gérer les alertes sonores et vibratoires
/// lorsqu'une nouvelle course arrive pour le chauffeur.
class RideAlertService {
  RideAlertService._();
  static final RideAlertService instance = RideAlertService._();

  // Clés SharedPreferences
  static const String _keySoundEnabled = 'alert_sound_enabled';
  static const String _keyVibrationEnabled = 'alert_vibration_enabled';
  static const String _keyVolume = 'alert_volume';
  static const String _keyRingtone = 'alert_ringtone';

  // Valeurs par défaut
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  double _volume = 0.8;
  String _ringtone = 'GMH Horizon';

  bool get soundEnabled => _soundEnabled;
  bool get vibrationEnabled => _vibrationEnabled;
  double get volume => _volume;
  String get ringtone => _ringtone;

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// Initialiser le plugin de notifications locales
  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    const AndroidInitializationSettings initAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings initIOS =
        DarwinInitializationSettings();
    const InitializationSettings initSettings = InitializationSettings(
      android: initAndroid,
      iOS: initIOS,
    );
    await _notificationsPlugin.initialize(settings: initSettings);
    _initialized = true;
  }

  /// Charger les préférences depuis SharedPreferences
  Future<void> loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _soundEnabled = prefs.getBool(_keySoundEnabled) ?? true;
    _vibrationEnabled = prefs.getBool(_keyVibrationEnabled) ?? true;
    _volume = prefs.getDouble(_keyVolume) ?? 0.8;
    _ringtone = prefs.getString(_keyRingtone) ?? 'GMH Horizon';
  }

  /// Sauvegarder les préférences
  Future<void> setSoundEnabled(bool value) async {
    _soundEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySoundEnabled, value);
  }

  Future<void> setVibrationEnabled(bool value) async {
    _vibrationEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyVibrationEnabled, value);
  }

  Future<void> setVolume(double value) async {
    _volume = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyVolume, value);
  }

  Future<void> setRingtone(String value) async {
    _ringtone = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyRingtone, value);
  }

  /// Déclencher l'alerte complète (son + vibration + notification visible) pour une course entrante
  Future<void> triggerIncomingRideAlert() async {
    // Vibration forte et répétée
    if (_vibrationEnabled) {
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 200), () {
        HapticFeedback.heavyImpact();
      });
      Future.delayed(const Duration(milliseconds: 400), () {
        HapticFeedback.heavyImpact();
      });
    }

    // Notification locale avec son (visible même hors de l'app)
    if (_soundEnabled) {
      await _showRideNotification();
    }
  }

  /// Afficher une notification locale haute priorité (heads-up) 
  /// visible même si le chauffeur n'est pas dans l'app
  Future<void> _showRideNotification() async {
    await _ensureInitialized();

    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'incoming_ride_channel',
      'Courses entrantes',
      channelDescription: 'Alertes lorsqu\'une nouvelle course est disponible',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      fullScreenIntent: true,
      category: AndroidNotificationCategory.alarm,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      additionalFlags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    await _notificationsPlugin.show(
      id: 42, // ID fixe pour les courses entrantes (remplace la précédente)
      title: '🚗 Nouvelle course disponible !',
      body: 'Une course vient d\'arriver. Ouvrez l\'application pour l\'accepter.',
      notificationDetails: notificationDetails,
    );
  }

  /// Annuler la notification de course (quand le chauffeur l'a vue)
  Future<void> cancelRideNotification() async {
    await _ensureInitialized();
    await _notificationsPlugin.cancel(id: 42);
  }
}
