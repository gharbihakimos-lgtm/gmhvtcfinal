import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../widgets/notification_overlay.dart';
import '../screens/scheduled_rides_screen.dart';

class ScheduledRideReminderService {
  static final ScheduledRideReminderService _instance =
      ScheduledRideReminderService._internal();
  factory ScheduledRideReminderService() => _instance;
  ScheduledRideReminderService._internal();

  StreamSubscription? _subscription;
  final Set<String> _notifiedRideIds = {};

  void startListening(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _subscription?.cancel();

    // Listen to upcoming rides
    _subscription = FirebaseFirestore.instance
        .collection('rides')
        .where('clientId', isEqualTo: user.uid)
        .where('status',
            whereIn: ['scheduled', 'pending', 'accepted', 'arrived'])
        .snapshots()
        .listen((snapshot) {
          final now = DateTime.now();

          for (var doc in snapshot.docs) {
            final data = doc.data();
            final rideId = doc.id;
            final scheduledAt = (data['scheduledAt'] as Timestamp?)?.toDate();

            if (scheduledAt == null) continue;

            final difference = scheduledAt.difference(now);

            // Notify if ride is exactly in less than 30 minutes and hasn't been notified yet
            if (difference.inMinutes <= 30 &&
                difference.inMinutes > 0 &&
                !_notifiedRideIds.contains(rideId)) {
              _notifiedRideIds.add(rideId);

              if (context.mounted) {
                NotificationOverlay.show(
                  context,
                  title: 'Rappel de course programmée',
                  message:
                      'Votre chauffeur arrive dans environ ${difference.inMinutes} minutes.',
                  icon: Icons.access_time_filled,
                  iconColor: Colors.orange,
                  duration: const Duration(seconds: 8),
                  onTap: () {
                    // Navigate to scheduled rides screen
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ScheduledRidesScreen()),
                    );
                  },
                );
              }
            }
          }
        });
  }

  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
    _notifiedRideIds.clear();
  }
}
