import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import '../utils/address_utils.dart';

class SafetyToolsSheet extends StatefulWidget {
  final Map<String, dynamic>? activeRide;
  final double? currentLat;
  final double? currentLng;
  final bool isOnline;

  const SafetyToolsSheet({
    super.key,
    this.activeRide,
    this.currentLat,
    this.currentLng,
    this.isOnline = false,
  });

  static Future<void> show(
    BuildContext context, {
    Map<String, dynamic>? activeRide,
    double? currentLat,
    double? currentLng,
    bool isOnline = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafetyToolsSheet(
        activeRide: activeRide,
        currentLat: currentLat,
        currentLng: currentLng,
        isOnline: isOnline,
      ),
    );
  }

  @override
  State<SafetyToolsSheet> createState() => _SafetyToolsSheetState();
}

class _SafetyToolsSheetState extends State<SafetyToolsSheet> {
  bool _requirePinCode = true;
  List<Map<String, String>> _emergencyContacts = [];
  String _driverName = 'Chauffeur GMH VTC';
  String _vehicleLabel = 'VTC';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSafetySettings();
  }

  Future<void> _loadSafetySettings() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      final data = doc.data() ?? {};
      _requirePinCode = data['requirePinCode'] == true;
      _driverName =
          '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'.trim();
      if (_driverName.isEmpty) _driverName = 'Chauffeur GMH VTC';
      final details = data['vehicleDetails'] as Map<String, dynamic>?;
      if (details != null) {
        final brand = details['brand'] ?? '';
        final model = details['model'] ?? '';
        final plate = details['licensePlate'] ?? details['plate'] ?? '';
        _vehicleLabel = '$brand $model $plate'.trim();
      } else {
        _vehicleLabel = (data['vehicle'] ?? 'VTC').toString();
      }
      final rawContacts = data['emergencyContacts'] as List<dynamic>? ?? [];
      _emergencyContacts = rawContacts
          .whereType<Map>()
          .map(
            (c) => {
              'name': (c['name'] ?? '').toString(),
              'phone': (c['phone'] ?? '').toString(),
            },
          )
          .where((c) => c['phone']!.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('Erreur chargement sécurité: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _togglePin(bool value) async {
    setState(() => _requirePinCode = value);
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .set({'requirePinCode': value}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Erreur toggle PIN: $e');
    }
  }

  Future<void> _call112() async {
    final uri = Uri(scheme: 'tel', path: '112');
    try {
      await launchUrl(uri);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Composez le 112 depuis votre téléphone.'),
          ),
        );
      }
    }
  }

  Future<void> _shareLiveStatus() async {
    final lat = widget.currentLat;
    final lng = widget.currentLng;
    final ride = widget.activeRide;
    final mapUrl = (lat != null && lng != null)
        ? 'https://www.google.com/maps?q=$lat,$lng'
        : '';
    final buffer = StringBuffer('Suivi GMH VTC — $_driverName ($_vehicleLabel)\n');
    if (ride != null) {
      final dest = AddressUtils.formatAddress(
        ride['destination']?['address'] ??
            ride['dropoff']?['address'] ??
            ride['destinationAddress'],
      );
      buffer.writeln('Statut : Course active');
      buffer.writeln('Destination : $dest');
    } else {
      buffer.writeln(
        'Statut : ${widget.isOnline ? 'En ligne (en attente)' : 'Hors ligne'}',
      );
    }
    if (mapUrl.isNotEmpty) buffer.writeln('Position : $mapUrl');

    final text = buffer.toString().trim();
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Informations de suivi copiées dans le presse-papiers.'),
          ),
        );
      }
    }
  }

  void _showStatusAttestation() {
    final ride = widget.activeRide;
    final statusLabel = ride != null
        ? (ride['status'] == 'in_progress'
            ? 'COURSE EN COURS (PASSAGER À BORD)'
            : ride['status'] == 'arrived'
                ? 'EN ATTENTE DU PASSAGER'
                : 'EN ROUTE VERS LE PASSAGER')
        : widget.isOnline
            ? 'DISPONIBLE — EN ATTENTE DE COMMANDE'
            : 'HORS SERVICE';
    final statusColor = ride != null
        ? Colors.green
        : widget.isOnline
            ? Colors.blue
            : Colors.grey;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.verified_user, color: Colors.blueAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Attestation de statut VTC',
                style: TextStyle(
                  color: context.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(30),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor),
              ),
              child: Text(
                statusLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(height: 16),
            _infoRow('Chauffeur', _driverName),
            _infoRow('Véhicule', _vehicleLabel),
            _infoRow(
              'Date / Heure',
              '${DateTime.now().day.toString().padLeft(2, '0')}/${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().year} '
                  '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}',
            ),
            if (ride != null) ...[
              const Divider(height: 20),
              _infoRow('Réf. commande', (ride['id'] ?? '').toString().toUpperCase()),
              _infoRow(
                'Départ',
                AddressUtils.formatAddress(
                  ride['pickup']?['address'] ?? ride['pickupAddress'],
                ),
              ),
              _infoRow(
                'Destination',
                AddressUtils.formatAddress(
                  ride['destination']?['address'] ??
                      ride['dropoff']?['address'] ??
                      ride['destinationAddress'],
                ),
              ),
              _infoRow(
                'Montant TTC',
                '${((ride['finalPrice'] ?? ride['price'] ?? 0) as num).toStringAsFixed(2)} €',
              ),
            ],
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: context.primary),
            child: const Text('Fermer', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _manageEmergencyContacts() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: context.surface,
          title: Text(
            'Contacts d’urgence',
            style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_emergencyContacts.isEmpty)
                  Text(
                    'Aucun contact enregistré.',
                    style: TextStyle(color: context.textSecondary, fontSize: 13),
                  ),
                for (var i = 0; i < _emergencyContacts.length; i++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.contact_phone, color: Colors.blueAccent),
                    title: Text(_emergencyContacts[i]['name'] ?? 'Contact'),
                    subtitle: Text(_emergencyContacts[i]['phone'] ?? ''),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () async {
                        setDialogState(() => _emergencyContacts.removeAt(i));
                        await _saveEmergencyContacts();
                      },
                    ),
                  ),
                const Divider(height: 20),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom du contact',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fermer'),
            ),
            ElevatedButton(
              onPressed: () async {
                final phone = phoneCtrl.text.trim();
                if (phone.isEmpty) return;
                final name = nameCtrl.text.trim().isEmpty
                    ? 'Contact urgence'
                    : nameCtrl.text.trim();
                setDialogState(() {
                  _emergencyContacts.add({'name': name, 'phone': phone});
                });
                nameCtrl.clear();
                phoneCtrl.clear();
                await _saveEmergencyContacts();
              },
              style: ElevatedButton.styleFrom(backgroundColor: context.primary),
              child: const Text('Ajouter', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  Future<void> _saveEmergencyContacts() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .set({'emergencyContacts': _emergencyContacts}, SetOptions(merge: true));
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Erreur sauvegarde contacts urgence: $e');
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(
              label,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: context.textPrimary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).padding.bottom + 20,
      ),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: context.divider),
      ),
      child: _loading
          ? const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.shield, color: Colors.blueAccent, size: 28),
                    const SizedBox(width: 10),
                    Text(
                      'Outils de sécurité',
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.redAccent,
                    child: Icon(Icons.emergency, color: Colors.white),
                  ),
                  title: const Text(
                    'Assistance 112',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  subtitle: Text(
                    'Contactez les services d’urgence.',
                    style: TextStyle(color: context.textSecondary, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.call, color: Colors.redAccent),
                  onTap: _call112,
                ),
                Divider(color: context.divider, height: 8),
                ListTile(
                  leading: const Icon(Icons.share_location, color: Colors.blueAccent),
                  title: Text(
                    'Suivre ma course',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Partagez votre position et le statut actuel.',
                    style: TextStyle(color: context.textSecondary, fontSize: 12),
                  ),
                  onTap: _shareLiveStatus,
                ),
                Divider(color: context.divider, height: 8),
                SwitchListTile(
                  secondary: const Icon(Icons.pin, color: Colors.amber),
                  title: Text(
                    'Vérification à l’aide d’un code PIN',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Demander le code à 4 chiffres du passager avant départ.',
                    style: TextStyle(color: context.textSecondary, fontSize: 12),
                  ),
                  value: _requirePinCode,
                  onChanged: _togglePin,
                ),
                Divider(color: context.divider, height: 8),
                ListTile(
                  leading: const Icon(Icons.badge_outlined, color: Colors.green),
                  title: Text(
                    'Attestation du statut de la course',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Montrez votre statut actuel aux forces de l’ordre.',
                    style: TextStyle(color: context.textSecondary, fontSize: 12),
                  ),
                  onTap: _showStatusAttestation,
                ),
                Divider(color: context.divider, height: 8),
                ListTile(
                  leading: const Icon(Icons.contact_emergency_outlined, color: Colors.orange),
                  title: Text(
                    'Contacts d’urgence (${_emergencyContacts.length})',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Personnes à prévenir en cas d’urgence.',
                    style: TextStyle(color: context.textSecondary, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _manageEmergencyContacts,
                ),
              ],
            ),
    );
  }
}
