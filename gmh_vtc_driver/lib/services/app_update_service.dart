import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';

/// Checks Firestore `config/app_versions` for available app updates and shows
/// a clean non-blocking prompt (or mandatory dialog if `forceUpdate == true`).
class AppUpdateService {
  static const int currentBuildNumber = 6; // Keep synced with pubspec.yaml +N
  static bool _checkedThisSession = false;

  static Future<void> checkForUpdate(
    BuildContext context, {
    required String appKey, // 'client' or 'driver'
  }) async {
    if (_checkedThisSession || kIsWeb) return;
    _checkedThisSession = true;

    try {
      final snap = await FirebaseFirestore.instance
          .collection('config')
          .doc('app_versions')
          .get();
      final cfg = snap.data()?[appKey];
      if (cfg is! Map || !context.mounted) return;

      final latestBuild = int.tryParse('${cfg['latestBuild'] ?? 0}') ?? 0;
      final minBuild = int.tryParse('${cfg['minBuild'] ?? 0}') ?? 0;
      final storeUrl = cfg['storeUrl']?.toString() ?? '';
      final message = cfg['message']?.toString() ??
          'Une nouvelle version de GMH VTC Chauffeur est disponible avec des améliorations et correctifs.';

      if (latestBuild <= currentBuildNumber && minBuild <= currentBuildNumber) {
        return;
      }

      final forceUpdate = currentBuildNumber < minBuild;
      await showDialog<void>(
        context: context,
        barrierDismissible: !forceUpdate,
        builder: (ctx) => AlertDialog(
          title: Text(forceUpdate
              ? 'Mise à jour requise'
              : 'Mise à jour disponible'),
          content: Text(message),
          actions: [
            if (!forceUpdate)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Plus tard'),
              ),
            if (storeUrl.isNotEmpty)
              ElevatedButton(
                onPressed: () async {
                  final uri = Uri.tryParse(storeUrl);
                  if (uri != null) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                  if (!forceUpdate && ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Mettre à jour'),
              ),
          ],
        ),
      );
    } catch (_) {
      // Non-blocking check
    }
  }
}
