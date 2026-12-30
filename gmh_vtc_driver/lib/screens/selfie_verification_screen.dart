import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../theme/app_theme.dart';

class SelfieVerificationScreen extends StatefulWidget {
  const SelfieVerificationScreen({super.key});

  /// Returns true if a random selfie check is due right now (1 to 3 times per week).
  static Future<bool> isCheckDue(String uid) async {
    try {
      final ref = FirebaseFirestore.instance.collection('drivers').doc(uid);
      final doc = await ref.get();
      final data = doc.data();
      if (data == null) return false;

      final dueTs = data['nextSelfieCheckDueAt'] as Timestamp?;
      if (dueTs == null) {
        // Schedule the first random check between 2 and 7 days from now (1-3x/week).
        final days = 2 + Random().nextInt(6); // 2..7 days
        await ref.set({
          'nextSelfieCheckDueAt':
              Timestamp.fromDate(DateTime.now().add(Duration(days: days))),
        }, SetOptions(merge: true));
        return false;
      }
      return !DateTime.now().isBefore(dueTs.toDate());
    } catch (e) {
      debugPrint('Erreur vérification échéance selfie: $e');
      return false;
    }
  }

  @override
  State<SelfieVerificationScreen> createState() =>
      _SelfieVerificationScreenState();
}

class _SelfieVerificationScreenState extends State<SelfieVerificationScreen> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _imageBytes;
  bool _uploading = false;
  String? _error;

  Future<void> _takeSelfie() async {
    setState(() => _error = null);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 80,
        maxWidth: 1024,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _imageBytes = bytes);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Impossible d’ouvrir la caméra : $e';
        });
      }
    }
  }

  Future<void> _submitSelfie() async {
    final user = FirebaseAuth.instance.currentUser;
    final bytes = _imageBytes;
    if (user == null || bytes == null) return;

    setState(() {
      _uploading = true;
      _error = null;
    });

    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final storageRef = FirebaseStorage.instance
          .ref()
          .child('drivers')
          .child(user.uid)
          .child('selfie_checks')
          .child('selfie_$ts.jpg');

      await storageRef.putData(
        bytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      final downloadUrl = await storageRef.getDownloadURL();

      final db = FirebaseFirestore.instance;
      final driverRef = db.collection('drivers').doc(user.uid);
      await driverRef.collection('selfie_checks').add({
        'imageUrl': downloadUrl,
        'status': 'pending',
        'platform': kIsWeb ? 'web' : 'mobile',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Schedule next random selfie check between 2 and 7 days (1 to 3 times per week).
      final nextDays = 2 + Random().nextInt(6);
      await driverRef.set({
        'lastSelfieCheckAt': FieldValue.serverTimestamp(),
        'nextSelfieCheckDueAt':
            Timestamp.fromDate(DateTime.now().add(Duration(days: nextDays))),
      }, SetOptions(merge: true));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selfie vérifié et envoyé ! Bonne route.'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Erreur lors de l’envoi : $e';
          _uploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text(
          'Vérification d’identité',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.verified_user_rounded, color: Colors.blueAccent, size: 54),
            const SizedBox(height: 12),
            Text(
              'Selfie de contrôle rapide',
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Prenez un selfie clair, visage découvert et bien éclairé, pour confirmer que c’est bien vous avant de passer en ligne.',
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Expanded(
              child: Center(
                child: _imageBytes != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.memory(
                          _imageBytes!,
                          fit: BoxFit.cover,
                          width: 260,
                          height: 320,
                        ),
                      )
                    : Container(
                        width: 240,
                        height: 280,
                        decoration: BoxDecoration(
                          color: context.surface,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.blueAccent.withAlpha(120),
                            width: 2,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.camera_front_rounded,
                              size: 64,
                              color: Colors.blueAccent.withAlpha(180),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Caméra frontale requise',
                              style: TextStyle(
                                color: context.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 20),
            if (_imageBytes == null)
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _takeSelfie,
                  icon: const Icon(Icons.camera_alt, color: Colors.white),
                  label: const Text(
                    'Prendre un selfie',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blueAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _uploading ? null : _takeSelfie,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Reprendre'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _uploading ? null : _submitSelfie,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _uploading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Valider & Continuer',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
