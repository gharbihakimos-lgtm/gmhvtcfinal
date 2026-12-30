import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../theme/app_theme.dart';
import '../utils/address_utils.dart';

class BonDeCommandeScreen extends StatefulWidget {
  final Map<String, dynamic>? activeRide;

  const BonDeCommandeScreen({super.key, this.activeRide});

  @override
  State<BonDeCommandeScreen> createState() => _BonDeCommandeScreenState();
}

class _BonDeCommandeScreenState extends State<BonDeCommandeScreen> {
  bool _loading = true;
  Map<String, dynamic> _driverData = {};
  List<Map<String, dynamic>> _rides = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final driverDoc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      _driverData = driverDoc.data() ?? {};

      if (widget.activeRide != null) {
        _rides = [widget.activeRide!];
      } else {
        final snap = await FirebaseFirestore.instance
            .collection('rides')
            .where('driverId', isEqualTo: user.uid)
            .get();
        final list = snap.docs
            .map((d) => {...d.data(), 'id': d.id})
            .where((r) => ['accepted', 'arrived', 'in_progress', 'completed']
                .contains(r['status']))
            .toList();
        list.sort((a, b) {
          final at = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          final bt = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          return bt.compareTo(at);
        });
        _rides = list.take(15).toList();
      }
    } catch (e) {
      debugPrint('Erreur bon de commande: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _formatOrderText(Map<String, dynamic> ride) {
    final fmt = DateFormat('dd/MM/yyyy HH:mm');
    final created = (ride['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    final scheduled = (ride['scheduledAt'] as Timestamp?)?.toDate();
    final driverName =
        '${_driverData['firstName'] ?? ''} ${_driverData['lastName'] ?? ''}'.trim();
    final details = _driverData['vehicleDetails'] as Map<String, dynamic>?;
    final plate = details?['registration'] ??
        details?['licensePlate'] ??
        details?['plate'] ??
        '—';
    final pickup = AddressUtils.formatAddress(
      ride['pickup']?['address'] ?? ride['pickupAddress'],
    );
    final dest = AddressUtils.formatAddress(
      ride['destination']?['address'] ??
          ride['dropoff']?['address'] ??
          ride['destinationAddress'],
    );
    final price = ((ride['finalPrice'] ?? ride['price'] ?? 0) as num)
        .toStringAsFixed(2);
    return '''
BON DE COMMANDE VTC — GMH VTC (Art. R3120-2 Code des transports)
Exploitant / Centrale : GMH MOTORS SASU — SIRET 992 745 901 00015
Siège : 280 rue de Fougères, 35700 Rennes
Référence : ${(ride['id'] ?? '').toString().toUpperCase()}
Date de commande : ${fmt.format(created)}
Prise en charge prévue : ${scheduled != null ? fmt.format(scheduled) : fmt.format(created)}
Chauffeur : ${driverName.isEmpty ? 'Chauffeur GMH VTC' : driverName}
Carte VTC : ${_driverData['vtcCardNumber'] ?? '—'}
Véhicule / Plaque : ${_driverData['vehicle'] ?? 'VTC'} ($plate)
Client : ${ride['clientName'] ?? 'Client GMH VTC'}
Prise en charge : $pickup
Destination : $dest
Prix TTC : $price € (${ride['paymentMethod'] ?? 'Carte bancaire'})
Statut : ${ride['status'] ?? '—'}
'''.trim();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text(
          'Bon de commande VTC',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : _rides.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Aucun bon de commande disponible pour le moment.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.textSecondary),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _rides.length,
                  itemBuilder: (context, index) {
                    final ride = _rides[index];
                    final text = _formatOrderText(ride);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: context.primary.withAlpha(80)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.description_outlined,
                                      color: context.primary),
                                  const SizedBox(width: 8),
                                  Text(
                                    'VTC — Art. L3120-2',
                                    style: TextStyle(
                                      color: context.primary,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    icon: Icon(Icons.copy,
                                        color: context.textSecondary, size: 20),
                                    onPressed: () async {
                                      await Clipboard.setData(
                                          ClipboardData(text: text));
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                              'Bon de commande copié.'),
                                        ),
                                      );
                                    },
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.share,
                                        color: context.primary, size: 20),
                                    onPressed: () async {
                                      await SharePlus.instance
                                          .share(ShareParams(text: text));
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Divider(color: context.divider),
                          SelectableText(
                            text,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 13,
                              height: 1.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
