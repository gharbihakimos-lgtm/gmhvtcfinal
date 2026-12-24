import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';

class DatabaseService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final Map<String, List<String>> _vehicleCategoriesCache = {};
  final Map<String, DateTime> _vehicleCategoriesFetchedAt = {};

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
      'bannerPreset': 'Bleu Minuit',
      'rating': 5.0,
      'approved': false,
      'profileCompleted': true,
      'cguAccepted': true,
      'cguAcceptedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
      'lastLogin': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Mettre à jour la position et le statut
  Future<void> updateDriverLocation(
    String uid,
    double lat,
    double lng,
    bool isOnline,
  ) async {
    if (!isOnline) {
      await _db.collection('driver_locations').doc(uid).delete();
      return;
    }

    await _db.collection('driver_locations').doc(uid).set({
      'driverId': uid,
      'latitude': lat,
      'longitude': lng,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // Écouter les courses en attente
  Stream<List<Map<String, dynamic>>> getPendingRides() {
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs
          .map((doc) => {...doc.data(), 'id': doc.id})
          .where((ride) {
        final createdAt = ride['createdAt'] as Timestamp?;
        if (createdAt == null) return true;
        return DateTime.now().difference(createdAt.toDate()).inMinutes < 15;
      }).toList();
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
    await _db.collection('rides').doc(rideId).update(data);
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

  // Annuler la course par le chauffeur (remet en pending)
  Future<void> cancelRideAsDriver(String rideId, {String? cancelReason}) async {
    final Map<String, dynamic> data = {
      'status': 'pending',
      'driverId': FieldValue.delete(),
      'driverName': FieldValue.delete(),
      'driverRatingDisplay': FieldValue.delete(),
    };
    if (cancelReason != null) {
      data['driverCancelReason'] = cancelReason;
    }
    await _db.collection('rides').doc(rideId).update(data);
  }

  // Récupérer l'historique des courses terminées
  Future<List<Map<String, dynamic>>> getCompletedRides(String userId) async {
    final snapshot = await _db
        .collection('rides')
        .where('clientId', isEqualTo: userId)
        .where('status', isEqualTo: 'completed')
        .get();

    final docs =
        snapshot.docs.map((doc) => {...doc.data(), 'id': doc.id}).toList();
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
    final doc = await _db.collection('users').doc(userId).get();
    if (doc.exists && doc.data()!.containsKey('averageRating')) {
      return (doc.data()!['averageRating'] as num).toDouble();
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
  Stream<List<Map<String, dynamic>>> getAvailableScheduledRides() {
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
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
      String driverId) {
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
        .where('acceptedByDriverId', isEqualTo: driverId)
        .snapshots()
        .map((snapshot) {
      final docs =
          snapshot.docs.map((doc) => {...doc.data(), 'id': doc.id}).toList();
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
  Stream<List<Map<String, dynamic>>> getScheduledRides() {
    return _db
        .collection('rides')
        .where('status', isEqualTo: 'scheduled')
        .snapshots()
        .map((snapshot) {
      final docs =
          snapshot.docs.map((doc) => {...doc.data(), 'id': doc.id}).toList();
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
      String uid, Map<String, dynamic> data) async {
    await _db.collection('drivers').doc(uid).set(data, SetOptions(merge: true));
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

  // --- CLIENT APP METHODS ---

  Future<String?> getDefaultPaymentMethod(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    if (doc.exists && doc.data() != null) {
      return doc.data()!['defaultPaymentMethod'] as String?;
    }
    return null;
  }

  Future<void> saveDefaultPaymentMethod(String uid, String methodId) async {
    await _db
        .collection('users')
        .doc(uid)
        .update({'defaultPaymentMethod': methodId});
  }

  Future<void> updateUserProfile(String uid, Map<String, dynamic> data) async {
    await _db.collection('users').doc(uid).update(data);
  }

  Future<Map<String, dynamic>> getFavoriteAddresses(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    if (doc.exists &&
        doc.data() != null &&
        doc.data()!.containsKey('favoriteAddresses')) {
      return doc.data()!['favoriteAddresses'] as Map<String, dynamic>;
    }
    return {};
  }

  Future<void> saveFavoriteAddress(
      String uid, String type, Map<String, dynamic> addressData) async {
    await _db.collection('users').doc(uid).set({
      'favoriteAddresses': {type: addressData}
    }, SetOptions(merge: true));
  }

  Future<void> saveEmergencyContacts(String uid, List<dynamic> contacts) async {
    await _db
        .collection('users')
        .doc(uid)
        .update({'emergencyContacts': contacts});
  }

  Future<void> createUserProfile(String uid, String email, String phone,
      String firstName, String lastName) async {
    await _db.collection('users').doc(uid).set({
      'uid': uid,
      'email': email,
      'phone': phone,
      'firstName': firstName,
      'lastName': lastName,
      'createdAt': FieldValue.serverTimestamp()
    }, SetOptions(merge: true));
  }

  Future<void> createUserProfileFull({
    required String uid,
    required String email,
    required String firstName,
    required String lastName,
    required String phone,
  }) async {
    await _db.collection('users').doc(uid).set({
      'uid': uid,
      'email': email,
      'firstName': firstName,
      'lastName': lastName,
      'phone': phone,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<String> getOrCreateReferralCode(String uid, String email) async {
    final doc = await _db.collection('users').doc(uid).get();
    final existing = doc.data()?['referralCode'];
    if (existing is String && existing.trim().isNotEmpty) {
      return existing;
    }
    final localPart = email.split('@').first;
    final cleaned =
        localPart.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final prefix = cleaned.length >= 4
        ? cleaned.substring(0, 4)
        : cleaned.padRight(4, 'G');
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final suffix = List.generate(
      4,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    final code = '$prefix$suffix';
    await _db
        .collection('users')
        .doc(uid)
        .set({'referralCode': code}, SetOptions(merge: true));
    return code;
  }

  Stream<List<Map<String, dynamic>>> getUserScheduledRides(String uid) {
    return _db
        .collection('rides')
        .where('clientId', isEqualTo: uid)
        .where('status', isEqualTo: 'scheduled')
        .orderBy('scheduledAt')
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList());
  }

  Future<void> cancelScheduledRide(String rideId) async {
    await _db.collection('rides').doc(rideId).update({
      'status': 'cancelled',
      'cancelledBy': 'client',
      'cancelledAt': FieldValue.serverTimestamp(),
    });
  }

  Future<String> createRide(Map<String, dynamic> rideData) async {
    final docRef = await _db.collection('rides').add({
      ...rideData,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  Future<void> createScheduledRide(Map<String, dynamic> rideData) async {
    await _db.collection('rides').add({
      ...rideData,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<Map<String, dynamic>>> getOnlineDrivers() {
    return _db
        .collection('drivers')
        .where('isOnline', isEqualTo: true)
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList());
  }

  Stream<List<Map<String, dynamic>>> getAvailableDriverLocations() {
    return _db
        .collection('driver_locations')
        .snapshots()
        .asyncMap((snapshot) async {
      final drivers = await Future.wait(snapshot.docs.map((locationDoc) async {
        final location = locationDoc.data();
        final driverId = location['driverId'] ?? locationDoc.id;
        final liveCategories = location['vehicleCategories'];
        if (liveCategories is List) {
          return {
            ...location,
            'driverId': driverId,
            'vehicleCategories': List<String>.from(liveCategories)
          };
        }
        var categories = _vehicleCategoriesCache[driverId];
        final fetchedAt = _vehicleCategoriesFetchedAt[driverId];
        if (categories == null ||
            fetchedAt == null ||
            DateTime.now().difference(fetchedAt) > const Duration(minutes: 1)) {
          try {
            final publicDoc =
                await _db.collection('driver_public').doc(driverId).get();
            final value = publicDoc.data()?['vehicleCategories'];
            categories = value is List ? List<String>.from(value) : <String>[];
          } catch (_) {
            categories = <String>[];
          }
          _vehicleCategoriesCache[driverId] = categories;
          _vehicleCategoriesFetchedAt[driverId] = DateTime.now();
        }
        return {
          ...location,
          'driverId': driverId,
          'vehicleCategories': categories,
        };
      }));
      return drivers;
    });
  }
}
