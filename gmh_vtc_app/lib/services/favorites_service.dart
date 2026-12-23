import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FavoritesService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  CollectionReference get _favRef =>
      _db.collection('users').doc(_uid).collection('favorites');

  // Récupère toutes les adresses favorites
  Stream<List<Map<String, dynamic>>> getFavoritesStream() {
    if (_uid == null) return const Stream.empty();
    return _favRef.orderBy('order').snapshots().map((snap) =>
        snap.docs.map((d) => {'id': d.id, ...d.data() as Map<String, dynamic>}).toList());
  }

  // Ajouter ou mettre à jour une adresse favorite
  Future<void> saveFavorite({
    required String label, // 'home', 'work', or custom
    required String displayName,
    required String address,
    required double lat,
    required double lng,
    int order = 99,
  }) async {
    if (_uid == null) return;
    // Check if label already exists
    final existing = await _favRef.where('label', isEqualTo: label).get();
    if (existing.docs.isNotEmpty) {
      await _favRef.doc(existing.docs.first.id).update({
        'displayName': displayName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await _favRef.add({
        'label': label,
        'displayName': displayName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'order': order,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  // Supprimer une adresse favorite
  Future<void> deleteFavorite(String id) async {
    if (_uid == null) return;
    await _favRef.doc(id).delete();
  }
}
