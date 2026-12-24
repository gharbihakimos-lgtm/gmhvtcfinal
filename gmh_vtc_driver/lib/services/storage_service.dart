import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_storage/firebase_storage.dart';

class StorageService {
  final FirebaseStorage _storage = FirebaseStorage.instance;

  Future<String> uploadDriverDocument({
    required String uid,
    required String
    docType, // e.g. 'id_recto', 'vtc_card', 'license', 'car_photo'
    required Uint8List fileBytes,
    required String extension,
  }) async {
    try {
      final normalizedExtension = extension.toLowerCase().startsWith('.')
          ? extension.toLowerCase()
          : '.${extension.toLowerCase()}';
      final contentType = switch (normalizedExtension) {
        '.pdf' => 'application/pdf',
        '.png' => 'image/png',
        '.jpg' || '.jpeg' => 'image/jpeg',
        _ => throw ArgumentError('Format de document non pris en charge.'),
      };
      if (fileBytes.isEmpty || fileBytes.length > 10 * 1024 * 1024) {
        throw ArgumentError('Le document doit faire moins de 10 Mo.');
      }

      final fileName =
          '${docType}_${DateTime.now().millisecondsSinceEpoch}$normalizedExtension';
      final ref = _storage
          .ref()
          .child('drivers')
          .child(uid)
          .child('documents')
          .child(fileName);

      final uploadTask = ref.putData(
        fileBytes,
        SettableMetadata(contentType: contentType),
      );
      await uploadTask.timeout(
        const Duration(minutes: 2),
        onTimeout: () {
          throw TimeoutException(
            "L'envoi prend trop de temps. Vérifiez la connexion puis réessayez.",
          );
        },
      );
      final downloadUrl = await ref.getDownloadURL();

      return downloadUrl;
    } on FirebaseException catch (error, stackTrace) {
      debugPrint(
        'Driver document upload failed: ${error.code}: ${error.message}\n$stackTrace',
      );
      final guidance = switch (error.code) {
        'unauthorized' =>
          'Vérifiez les règles Firebase Storage et que le chauffeur est connecté.',
        'bucket-not-found' || 'project-not-found' =>
          'Le bucket Firebase Storage du projet est introuvable.',
        'unknown' =>
          'Échec de connexion au stockage. Vérifiez Internet, l’accès au bucket gmh-vtc-498613.firebasestorage.app et les règles Storage. Détail Firebase : ${error.message ?? "non fourni"}',
        _ => error.message ?? 'Erreur Firebase Storage non détaillée.',
      };
      throw Exception('Erreur Storage (${error.code}) : $guidance');
    } catch (error) {
      throw Exception('Erreur lors de l\'upload du document : $error');
    }
  }

  Future<void> deleteDriverDocument(String fileUrl) async {
    try {
      final ref = _storage.refFromURL(fileUrl);
      await ref.delete();
    } catch (e) {
      throw Exception('Erreur lors de la suppression du document : $e');
    }
  }
}
