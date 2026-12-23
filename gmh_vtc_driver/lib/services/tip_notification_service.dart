import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/notification_overlay.dart';

class TipNotificationService {
  static final TipNotificationService _instance =
      TipNotificationService._internal();
  factory TipNotificationService() => _instance;
  TipNotificationService._internal();

  StreamSubscription? _subscription;
  final Set<String> _seenNotificationIds = {};

  void startListening(BuildContext context) {
    if (_subscription != null) return; // Already listening

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _subscription = FirebaseFirestore.instance
        .collection('drivers')
        .doc(user.uid)
        .collection('notifications')
        .where('type', isEqualTo: 'tip')
        .where('read', isEqualTo: false)
        .snapshots()
        .listen((snapshot) {
          if (!context.mounted) return;

          final docs = snapshot.docs;
          final currentIds = docs.map((doc) => doc.id).toSet();

          // Détécter les nouveaux pourboires non lus
          final newIds = currentIds.difference(_seenNotificationIds);

          for (final newId in newIds) {
            final doc = docs.firstWhere((d) => d.id == newId);
            final data = doc.data();
            final amount = data['amount'] ?? 0.0;
            final rideId = data['rideId'] as String?;

            if (context.mounted && rideId != null) {
              NotificationOverlay.show(
                context,
                title: 'Nouveau pourboire ! 🎉',
                message:
                    'Vous avez reçu un pourboire de ${amount.toStringAsFixed(2)} €.',
                icon: Icons.monetization_on_rounded,
                iconColor: Colors.amber,
                duration: const Duration(seconds: 5),
                actionLabel: 'Dire merci pour le pourboire',
                onAction: () async {
                  await _sayThankYou(user.uid, newId, rideId);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Remerciement envoyé au client !'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                },
                onTap: () {},
              );
            }
          }

          _seenNotificationIds.addAll(newIds);
        });
  }

  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
  }

  Future<void> _sayThankYou(
    String driverId,
    String notificationId,
    String rideId,
  ) async {
    try {
      // 1. Marquer la notification comme lue
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .collection('notifications')
          .doc(notificationId)
          .update({'read': true});

      // 2. Mettre à jour la course pour indiquer que le chauffeur a dit merci
      await FirebaseFirestore.instance.collection('rides').doc(rideId).update({
        'tipThanked': true,
      });

      // 3. Envoyer une notification au client
      final rideDoc = await FirebaseFirestore.instance
          .collection('rides')
          .doc(rideId)
          .get();
      if (rideDoc.exists) {
        final clientId = rideDoc.data()?['clientId'] as String?;
        if (clientId != null && clientId.isNotEmpty) {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(clientId)
              .collection('notifications')
              .add({
                'title': 'Votre chauffeur vous remercie !',
                'message': 'Le chauffeur vous remercie pour votre pourboire.',
                'type': 'tip_thanks',
                'rideId': rideId,
                'createdAt': FieldValue.serverTimestamp(),
                'read': false,
              });
        }
      }
    } catch (e) {
      debugPrint('Error in _sayThankYou: $e');
    }
  }

  // Permet d'appeler l'action depuis l'historique sans notification id spécifique (ou trouve la première)
  Future<void> sayThankYouFromHistory(String driverId, String rideId) async {
    try {
      // Find the notification for this ride
      final notifs = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .collection('notifications')
          .where('type', isEqualTo: 'tip')
          .where('rideId', isEqualTo: rideId)
          .where('read', isEqualTo: false)
          .get();

      String? notifId;
      if (notifs.docs.isNotEmpty) {
        notifId = notifs.docs.first.id;
      }

      if (notifId != null) {
        await _sayThankYou(driverId, notifId, rideId);
      } else {
        // Fallback si la notification a été supprimée ou n'existe pas
        await FirebaseFirestore.instance.collection('rides').doc(rideId).update(
          {'tipThanked': true},
        );

        final rideDoc = await FirebaseFirestore.instance
            .collection('rides')
            .doc(rideId)
            .get();
        if (rideDoc.exists) {
          final clientId = rideDoc.data()?['clientId'] as String?;
          if (clientId != null && clientId.isNotEmpty) {
            await FirebaseFirestore.instance
                .collection('users')
                .doc(clientId)
                .collection('notifications')
                .add({
                  'title': 'Votre chauffeur vous remercie !',
                  'message': 'Le chauffeur vous remercie pour votre pourboire.',
                  'type': 'tip_thanks',
                  'rideId': rideId,
                  'createdAt': FieldValue.serverTimestamp(),
                  'read': false,
                });
          }
        }
      }
    } catch (e) {
      debugPrint('Error in sayThankYouFromHistory: $e');
    }
  }
}
