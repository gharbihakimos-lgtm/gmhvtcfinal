import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../widgets/notification_overlay.dart';

class ClientNotificationService {
  static final ClientNotificationService _instance = ClientNotificationService._internal();
  factory ClientNotificationService() => _instance;
  ClientNotificationService._internal();

  bool _isInitialized = false;

  void initialize(String userId, BuildContext context) {
    if (_isInitialized) return;
    _isInitialized = true;

    FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('notifications')
        .where('read', isEqualTo: false)
        .snapshots()
        .listen((snapshot) {
      for (var change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final data = change.doc.data();
          if (data == null) continue;
          final type = data['type'] as String?;
          if (type == 'tip_thanks' || type == 'admin_message') {
            final isAdmin = type == 'admin_message';
            final title = data['title'] as String? ??
                (isAdmin ? 'Message GMH VTC' : 'Message du chauffeur');
            final message = data['message'] as String? ??
                (isAdmin ? '' : 'Votre chauffeur vous remercie !');

            if (context.mounted) {
              HapticFeedback.mediumImpact();
              SystemSound.play(SystemSoundType.alert);
              NotificationOverlay.show(
                context,
                title: title,
                message: message,
                icon: isAdmin ? Icons.notifications_active : Icons.favorite,
                iconColor: isAdmin ? Colors.amber : Colors.pink,
                onTap: () {},
              );
            }

            // Mark as read
            change.doc.reference.update({'read': true});
          }
        }
      }
    });
  }
}
