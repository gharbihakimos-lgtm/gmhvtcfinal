import 'dart:async';
import 'package:flutter/material.dart';
import '../services/database_service.dart';
import '../widgets/notification_overlay.dart';
import '../screens/reservations_screen.dart';

class ReservationNotificationService {
  static final ReservationNotificationService _instance =
      ReservationNotificationService._internal();
  factory ReservationNotificationService() => _instance;
  ReservationNotificationService._internal();

  StreamSubscription? _subscription;
  final Set<String> _seenRideIds = {};
  bool _isFirstLoad = true;

  void startListening(BuildContext context, List<String> vehicleCategories) {
    _subscription?.cancel();
    _isFirstLoad = true;
    _seenRideIds.clear();
    if (vehicleCategories.isEmpty) return;

    _subscription = DatabaseService()
        .getAvailableScheduledRides(vehicleCategories)
        .listen((rides) {
          final currentIds = rides.map((r) => r['id'] as String).toSet();

          if (_isFirstLoad) {
            _seenRideIds.addAll(currentIds);
            _isFirstLoad = false;
            return;
          }

          // Détecter les nouvelles réservations
          final newIds = currentIds.difference(_seenRideIds);

          for (final newId in newIds) {
            final ride = rides.firstWhere((r) => r['id'] == newId);
            final pickup = ride['pickup']?['address'] ?? 'Adresse inconnue';

            if (context.mounted) {
              NotificationOverlay.show(
                context,
                title: '📅 Nouvelle réservation !',
                message: 'Course programmée vers $pickup',
                icon: Icons.calendar_month,
                iconColor: Colors.orange,
                duration: const Duration(seconds: 6),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ReservationsScreen(),
                    ),
                  );
                },
              );
            }
          }

          _seenRideIds
            ..clear()
            ..addAll(currentIds);
        });
  }

  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
    _seenRideIds.clear();
    _isFirstLoad = true;
  }
}
