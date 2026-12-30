import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

class DatabaseService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // Créer ou mettre à jour un profil chauffeur (connexion)
  Future<void> createDriverProfile(String uid, String email) async {
    await _db.collection('drivers').doc(uid).set({
      'email': email,
      'role': 'driver',
      'lastLogin': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Créer un profil chauffeur complet (inscription)
  Future<void> createDriverProfileFull({
    required String uid,
    required String email,
    required String firstName,
    required String lastName,
    required String phone,
    String vtcCardNumber = '',
    Map<String, String>? documentsUrls,
    Map<String, dynamic>? vehicleInfo,
  }) async {
    await _db.collection('drivers').doc(uid).set({
      'email': email,
      'role': 'driver',
      'firstName': firstName,
      'lastName': lastName,
      'phone': phone,
      'vtcCardNumber': vtcCardNumber,
      'bio': 'Chauffeur professionnel GMH VTC.',
      'languages': ['Français'],
      'workingZone': ['Rennes'],
      'seniority': 'Nouveau',
      'vehicle': 'Berline',
      'vehicleCategories': ['Éco'],
      'bannerPreset': 'Bleu Minuit',
      'approved': false,
      'status': 'pending_approval',
      'profileCompleted': true,
      'cguAccepted': true,
      'cguAcceptedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
      'lastLogin': FieldValue.serverTimestamp(),
      if (documentsUrls != null) 'documents': documentsUrls,
      if (vehicleInfo != null) 'vehicleDetails': vehicleInfo,
    }, SetOptions(merge: true));
  }

  // Mettre à jour la position et le statut
  Future<void> updateDriverLocation(
    String uid,
    double lat,
    double lng,
    bool isOnline, {
    String? vehicleType,
    List<String>? vehicleCategories,
  }) async {
    if (!isOnline) {
      await _db.collection('driver_locations').doc(uid).delete();
      return;
    }

    final data = <String, dynamic>{
      'driverId': uid,
      'latitude': lat,
      'longitude': lng,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (vehicleType != null) {
      data['vehicleType'] = vehicleType;
    }
    if (vehicleCategories != null) {
      data['vehicleCategories'] = vehicleCategories;
    }

    await _db
        .collection('driver_locations')
        .doc(uid)
        .set(data, SetOptions(merge: true));
  }

  // Écouter les courses en attente
  Stream<List<Map<String, dynamic>>> getPendingRides(
    String driverId,
    List<String> vehicleCategories,
  ) {
    if (vehicleCategories.isEmpty) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'pending')
        .where('vehicleType', whereIn: vehicleCategories)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) => {...doc.data(), 'id': doc.id})
              .where((ride) {
                final targetDriverId = ride['targetDriverId'] as String?;
                if (targetDriverId != null && targetDriverId != driverId) {
                  return false;
                }
                final proposedDrivers = ride['proposedDrivers'];
                if (proposedDrivers is List &&
                    proposedDrivers.isNotEmpty &&
                    !proposedDrivers.contains(driverId)) {
                  return false;
                }
                final activeTs =
                    (ride['activatedAt'] ?? ride['createdAt']) as Timestamp?;
                if (activeTs == null) return true;
                return DateTime.now().difference(activeTs.toDate()).inMinutes <
                    15;
              })
              .toList();
          docs.sort((a, b) {
            final aTime = a['createdAt'] as Timestamp?;
            final bTime = b['createdAt'] as Timestamp?;
            if (aTime == null || bTime == null) return 0;
            return bTime.compareTo(aTime);
          });
          return docs;
        });
  }

  // Accepter ou mettre à jour le statut d'une course
  Future<void> updateRideStatus(
    String rideId,
    String status, {
    String? driverId,
    String? driverName,
    double? driverRatingDisplay,
    bool? requirePinCode,
  }) async {
    final Map<String, dynamic> data = {
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (driverId != null) data['driverId'] = driverId;
    if (driverName != null) data['driverName'] = driverName;
    if (driverRatingDisplay != null) {
      data['driverRatingDisplay'] = driverRatingDisplay;
    }
    if (requirePinCode != null) {
      data['requirePinCode'] = requirePinCode;
    }
    await _db.collection('rides').doc(rideId).update(data);
  }

  Future<Map<String, dynamic>> acceptRide(String rideId) async {
    final result = await FirebaseFunctions.instanceFor(
      region: 'europe-west1',
    ).httpsCallable('acceptDriverRide').call({'rideId': rideId});
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> startRide(
    String rideId, {
    double? driverLat,
    double? driverLng,
    bool farPickupConfirmed = false,
  }) async {
    await FirebaseFunctions.instanceFor(
      region: 'europe-west1',
    ).httpsCallable('startDriverRide').call({
      'rideId': rideId,
      if (driverLat != null && driverLng != null) 'driverLat': driverLat,
      if (driverLat != null && driverLng != null) 'driverLng': driverLng,
      'farPickupConfirmed': farPickupConfirmed,
    });
  }

  Future<Map<String, dynamic>?> getRideById(String rideId) async {
    final snapshot = await _db.collection('rides').doc(rideId).get();
    if (!snapshot.exists) return null;
    return {...snapshot.data()!, 'id': snapshot.id};
  }

  // Écouter les mises à jour d'une course
  Stream<DocumentSnapshot> getRideStream(String rideId) {
    return _db.collection('rides').doc(rideId).snapshots();
  }

  // Mettre à jour la position du chauffeur pendant la course
  Future<void> updateRideLocation(String rideId, double lat, double lng) async {
    await _db.collection('rides').doc(rideId).update({
      'driverLat': lat,
      'driverLng': lng,
    });
  }

  // Terminer la course avec le prix final, le temps d'attente et la position finale
  Future<Map<String, dynamic>> completeRide(
    String rideId,
    int waitTimeSeconds, {
    double? driverLat,
    double? driverLng,
  }) async {
    final payload = <String, dynamic>{
      'rideId': rideId,
      'waitTimeSeconds': waitTimeSeconds,
    };
    if (driverLat != null && driverLng != null) {
      payload['driverLat'] = driverLat;
      payload['driverLng'] = driverLng;
    }
    final result = await FirebaseFunctions.instanceFor(region: 'europe-west1')
        .httpsCallable('completeDriverRide')
        .call(payload);
    return Map<String, dynamic>.from(result.data as Map);
  }

  // Annuler la course par le chauffeur (remet en pending)
  Future<void> cancelRideAsDriver(String rideId, {String? cancelReason}) async {
    await FirebaseFunctions.instanceFor(region: 'europe-west1')
        .httpsCallable('cancelDriverRide')
        .call({'rideId': rideId, 'cancelReason': cancelReason ?? ''});
  }

  // Lire les frais d'annulation configurés dans config/pricing
  Future<double> getCancellationFee() async {
    try {
      final doc = await _db.collection('config').doc('pricing').get();
      final fee = doc.data()?['cancellationFee'];
      if (fee is num && fee.isFinite && fee >= 0) {
        return fee.toDouble();
      }
    } catch (_) {
      // Fallback safely below
    }
    return 7.0;
  }

  // Annuler la course après attente (no show) via Cloud Function autoritative
  Future<void> cancelRideWithFee(
    String rideId, {
    required bool chargeFee,
    required String cancelReason,
    double? feeAmount,
  }) async {
    await FirebaseFunctions.instanceFor(region: 'europe-west1')
        .httpsCallable('cancelDriverRideWithFee')
        .call({
          'rideId': rideId,
          'chargeFee': chargeFee,
          'cancelReason': cancelReason,
        });
  }

  // Récupérer l'historique des courses terminées
  Future<List<Map<String, dynamic>>> getCompletedRides(String driverId) async {
    final snapshot = await _db
        .collection('rides')
        .where('driverId', isEqualTo: driverId)
        .where('status', isEqualTo: 'completed')
        .get();

    final docs = snapshot.docs
        .map((doc) => {...doc.data(), 'id': doc.id})
        .toList();
    docs.sort((a, b) {
      final aTime = a['createdAt'] as Timestamp?;
      final bTime = b['createdAt'] as Timestamp?;
      if (aTime == null || bTime == null) return 0;
      return bTime.compareTo(aTime);
    });
    return docs;
  }

  // Soumettre une note et un feedback, et recalculer la moyenne
  Future<void> submitRating(
    String rideId,
    int rating,
    String feedback,
    String raterRole,
  ) async {
    final Map<String, dynamic> updateData = {};

    if (raterRole == 'client') {
      updateData['clientRating'] = rating;
      updateData['clientFeedback'] = feedback;
    } else {
      updateData['driverRating'] = rating;
      updateData['driverFeedback'] = feedback;
    }

    await _db.collection('rides').doc(rideId).update(updateData);
  }

  // Récupérer la note moyenne d'un utilisateur
  Future<double> getUserAverageRating(String userId) async {
    final driverDoc = await _db.collection('drivers').doc(userId).get();
    if (driverDoc.exists && driverDoc.data()?.containsKey('rating') == true) {
      return (driverDoc.data()!['rating'] as num).toDouble();
    }
    return 5.0;
  }

  // ─── Réservations (Courses Programmées) ─────────────────────────

  // Accepter une réservation (transaction atomique — premier arrivé, premier servi)
  Future<bool> acceptScheduledRide(
    String rideId,
    String driverId,
    String driverName,
    double driverRating,
  ) async {
    try {
      return await _db.runTransaction<bool>((transaction) async {
        final docRef = _db.collection('rides').doc(rideId);
        final snapshot = await transaction.get(docRef);

        if (!snapshot.exists) return false;

        final data = snapshot.data()!;
        if (data['acceptedByDriverId'] != null) return false;
        if (data['status'] != 'scheduled') return false;

        transaction.update(docRef, {
          'acceptedByDriverId': driverId,
          'acceptedByDriverName': driverName,
          'acceptedByDriverRating': driverRating,
          'acceptedAt': FieldValue.serverTimestamp(),
        });
        return true;
      });
    } catch (e) {
      return false;
    }
  }

  // Se désister d'une réservation acceptée
  Future<void> releaseScheduledRide(String rideId) async {
    await _db.collection('rides').doc(rideId).update({
      'acceptedByDriverId': FieldValue.delete(),
      'acceptedByDriverName': FieldValue.delete(),
      'acceptedByDriverRating': FieldValue.delete(),
      'acceptedAt': FieldValue.delete(),
    });
  }

  // Stream des réservations disponibles (non acceptées par un chauffeur)
  Stream<List<Map<String, dynamic>>> getAvailableScheduledRides(
    List<String> vehicleCategories,
  ) {
    if (vehicleCategories.isEmpty) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
        .where('vehicleType', whereIn: vehicleCategories)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) => {...doc.data(), 'id': doc.id})
              .where((ride) => ride['acceptedByDriverId'] == null)
              .toList();
          docs.sort((a, b) {
            final aTime = a['scheduledAt'] as Timestamp?;
            final bTime = b['scheduledAt'] as Timestamp?;
            if (aTime == null || bTime == null) return 0;
            return aTime.compareTo(bTime);
          });
          return docs;
        });
  }

  // Stream des réservations acceptées par ce chauffeur
  Stream<List<Map<String, dynamic>>> getMyAcceptedScheduledRides(
    String driverId,
  ) {
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
        .where('acceptedByDriverId', isEqualTo: driverId)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) => {...doc.data(), 'id': doc.id})
              .toList();
          docs.sort((a, b) {
            final aTime = a['scheduledAt'] as Timestamp?;
            final bTime = b['scheduledAt'] as Timestamp?;
            if (aTime == null || bTime == null) return 0;
            return aTime.compareTo(bTime);
          });
          return docs;
        });
  }

  // Récupérer les courses programmées (toutes)
  Stream<List<Map<String, dynamic>>> getScheduledRides(
    List<String> vehicleCategories,
  ) {
    if (vehicleCategories.isEmpty) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
        .where('vehicleType', whereIn: vehicleCategories)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) => {...doc.data(), 'id': doc.id})
              .toList();
          docs.sort((a, b) {
            final aTime = a['scheduledAt'] as Timestamp?;
            final bTime = b['scheduledAt'] as Timestamp?;
            if (aTime == null || bTime == null) return 0;
            return aTime.compareTo(bTime);
          });
          return docs;
        });
  }

  Stream<QuerySnapshot> getRideMessages(String rideId) {
    return _db
        .collection('rides')
        .doc(rideId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots();
  }

  // Obtenir les informations du profil chauffeur
  Stream<DocumentSnapshot> getDriverProfileStream(String uid) {
    return _db.collection('driver_public').doc(uid).snapshots();
  }

  // Mettre à jour le profil chauffeur
  Future<void> updateDriverProfile(
    String uid,
    Map<String, dynamic> data,
  ) async {
    await _db.collection('drivers').doc(uid).set(data, SetOptions(merge: true));
    await syncPublicDriverProfile(uid);
  }

  /// Publishes only the fields needed by passengers to view an assigned driver.
  /// Identity documents and contact details remain in the private drivers doc.
  Future<void> syncPublicDriverProfile(String uid) async {
    final snapshot = await _db.collection('drivers').doc(uid).get();
    if (!snapshot.exists) return;

    final data = snapshot.data()!;
    await _db.collection('driver_public').doc(uid).set({
      'firstName': data['firstName'] ?? '',
      'lastName': data['lastName'] ?? '',
      'bio': data['bio'] ?? '',
      'languages': data['languages'] ?? <String>['Français'],
      'workingZone': data['workingZone'] ?? <String>['Rennes'],
      'seniority': data['seniority'] ?? 'Nouveau',
      'vehicle': data['vehicle'] ?? 'Berline',
      'bannerPreset': data['bannerPreset'] ?? 'Bleu Minuit',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Récupérer les contacts d'urgence (pour le chauffeur/client)
  Future<List<Map<String, dynamic>>?> getEmergencyContacts(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    if (doc.exists && doc.data() != null) {
      final data = doc.data()!;
      if (data.containsKey('emergencyContacts')) {
        final list = data['emergencyContacts'] as List<dynamic>?;
        if (list != null) {
          return list
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
        }
      }
    }
    return null;
  }
}
