import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../theme/app_theme.dart';

class DriverReferralScreen extends StatefulWidget {
  const DriverReferralScreen({super.key});

  @override
  State<DriverReferralScreen> createState() => _DriverReferralScreenState();
}

class _DriverReferralScreenState extends State<DriverReferralScreen> {
  bool _loading = true;
  String _referralCode = '';
  int _invitedCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _generateCode(String uid) {
    final suffix = uid.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final part = suffix.length >= 5 ? suffix.substring(0, 5) : suffix.padRight(5, 'X');
    return 'DRV-$part';
  }

  Future<void> _load() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final ref = FirebaseFirestore.instance.collection('drivers').doc(user.uid);
      final doc = await ref.get();
      final data = doc.data() ?? {};
      var code = (data['referralCode'] ?? '').toString().trim();
      if (code.isEmpty) {
        code = _generateCode(user.uid);
        await ref.set({'referralCode': code}, SetOptions(merge: true));
      }
      int count = 0;
      try {
        final invited = await FirebaseFirestore.instance
            .collection('drivers')
            .where('referredByCode', isEqualTo: code)
            .get();
        count = invited.docs.length;
      } catch (_) {
        // Non-admin read of other drivers may be restricted by rules; keep 0 gracefully.
      }
      if (mounted) {
        setState(() {
          _referralCode = code;
          _invitedCount = count;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Erreur parrainage chauffeur: $e');
      if (mounted) setState(() => _loading = false);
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
          'Parrainez des chauffeurs',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [context.primary, Colors.amber.shade700],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.card_giftcard_rounded,
                          color: Colors.white, size: 38),
                      SizedBox(height: 14),
                      Text(
                        'Invitez vos collègues\nsur GMH VTC',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Partagez votre code personnel lors de leur inscription. Les primes de parrainage sont validées par l’administration GMH VTC.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'VOTRE CODE DE PARRAINAGE',
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.divider),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _referralCode,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                          letterSpacing: 2,
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(Icons.copy_rounded, color: context.primary),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: _referralCode),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Code copié !'),
                                ),
                              );
                            },
                          ),
                          ElevatedButton.icon(
                            onPressed: () async {
                              await SharePlus.instance.share(
                                ShareParams(
                                  text:
                                      'Rejoins GMH VTC Chauffeur avec mon code de parrainage : $_referralCode — https://gmh-vtc-498613.web.app/driver/',
                                ),
                              );
                            },
                            icon: const Icon(Icons.share,
                                size: 16, color: Colors.white),
                            label: const Text(
                              'Inviter',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: context.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_invitedCount > 0) ...[
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: context.divider),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.group_add, color: Colors.green, size: 28),
                        const SizedBox(width: 12),
                        Text(
                          'Chauffeurs invités : $_invitedCount',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
