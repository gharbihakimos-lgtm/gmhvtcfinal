import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../theme/app_theme.dart';

class _CheckResult {
  final String title;
  final String detail;
  final bool ok;

  const _CheckResult(this.title, this.detail, this.ok);
}

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  bool _running = false;
  List<_CheckResult> _results = [];

  @override
  void initState() {
    super.initState();
    _runDiagnostics();
  }

  Future<void> _runDiagnostics() async {
    setState(() {
      _running = true;
      _results = [];
    });

    final checks = <_CheckResult>[];

    // 1. Auth
    final user = FirebaseAuth.instance.currentUser;
    checks.add(
      _CheckResult(
        'Compte connecté',
        user != null
            ? '${user.email ?? user.uid}'
            : 'Aucun utilisateur connecté',
        user != null,
      ),
    );

    // 2. GPS
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      if (!serviceEnabled) {
        checks.add(const _CheckResult(
          'Localisation GPS',
          'Le service GPS est désactivé sur l’appareil.',
          false,
        ));
      } else if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        checks.add(const _CheckResult(
          'Localisation GPS',
          'Permission de localisation refusée.',
          false,
        ));
      } else {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            timeLimit: Duration(seconds: 6),
          ),
        );
        checks.add(_CheckResult(
          'Localisation GPS',
          'Position OK (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}) ±${pos.accuracy.round()} m',
          true,
        ));
      }
    } catch (e) {
      checks.add(_CheckResult(
        'Localisation GPS',
        'Impossible d’obtenir le signal GPS ($e).',
        false,
      ));
    }

    // 3. Firestore latency
    try {
      final sw = Stopwatch()..start();
      await FirebaseFirestore.instance
          .collection('config')
          .doc('pricing')
          .get(const GetOptions(source: Source.server));
      sw.stop();
      checks.add(_CheckResult(
        'Connexion serveur (Firestore)',
        'Connecté (${sw.elapsedMilliseconds} ms)',
        true,
      ));
    } catch (e) {
      checks.add(_CheckResult(
        'Connexion serveur (Firestore)',
        'Erreur de connexion ($e)',
        false,
      ));
    }

    // 4. Push Notifications & FCM token
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      final granted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
      String tokenInfo = granted ? 'Autorisées' : 'Non autorisées';
      if (user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('drivers')
            .doc(user.uid)
            .get();
        final token = doc.data()?['fcmToken']?.toString() ?? '';
        tokenInfo += token.isNotEmpty
            ? ' • Jeton push actif'
            : ' • Jeton push absent';
      }
      checks.add(_CheckResult('Notifications push', tokenInfo, granted));
    } catch (e) {
      checks.add(_CheckResult(
        'Notifications push',
        'Vérification indisponible ($e)',
        false,
      ));
    }

    if (mounted) {
      setState(() {
        _results = checks;
        _running = false;
      });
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
          'Auto-diagnostic',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _running ? null : _runDiagnostics,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _running
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: context.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Vérification GPS, réseau et notifications...',
                    style: TextStyle(color: context.textSecondary),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final r in _results)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: r.ok
                            ? Colors.green.withAlpha(120)
                            : Colors.redAccent.withAlpha(120),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          r.ok ? Icons.check_circle : Icons.error_outline,
                          color: r.ok ? Colors.green : Colors.redAccent,
                          size: 28,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                style: TextStyle(
                                  color: context.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                r.detail,
                                style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _runDiagnostics,
                  icon: const Icon(Icons.replay, color: Colors.white),
                  label: const Text(
                    'Relancer le diagnostic',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
