import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:intl/intl.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../utils/pdf_receipt_generator.dart';
import '../utils/address_utils.dart';
import '../widgets/map_layers.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({Key? key}) : super(key: key);

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  List<Map<String, dynamic>> _rides = [];
  bool _isLoading = true;
  final Set<String> _payingRides = {};

  Future<void> _payBalance(Map<String, dynamic> ride) async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Le règlement d\'un solde complémentaire se fait depuis l\'application mobile Android.',
          ),
        ),
      );
      return;
    }
    final id = ride['id'] as String;
    final settlement = ride['paymentSettlement'] as Map?;
    final remaining = (settlement?['remaining'] as num?)?.toDouble() ?? 0;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Régler le solde de la course'),
        content: Text('Montant complémentaire estimé ${(remaining / 100).toStringAsFixed(2)} €. Continuer vers le paiement ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuer')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _payingRides.add(id));
    try {
      final functions = FirebaseFunctions.instanceFor(region: 'europe-west1');
      final result = await functions.httpsCallable('createRideBalancePayment').call({'rideId': id});
      final data = Map<String, dynamic>.from(result.data as Map);
      if ((data['remaining'] as num? ?? 0) > 0) {
        final secret = data['clientSecret'] as String?;
        if (secret != null) {
          await Stripe.instance.initPaymentSheet(paymentSheetParameters: SetupPaymentSheetParameters(
            paymentIntentClientSecret: secret,
            merchantDisplayName: 'GMH VTC',
          ));
          await Stripe.instance.presentPaymentSheet();
        }
        await functions.httpsCallable('confirmRideBalancePayment').call({'rideId': id});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paiement confirmé.')));
        await _loadHistory();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paiement non confirmé. Vous pouvez réessayer depuis l’historique.')));
      }
    } finally {
      if (mounted) setState(() => _payingRides.remove(id));
    }
  }

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final user = _auth.currentUser;
    if (user != null) {
      try {
        final rides = await DatabaseService().getCompletedRides(user.uid);
        setState(() {
          _rides = rides;
          _isLoading = false;
        });
      } catch (e) {
        debugPrint('Erreur lors du chargement de l\'historique: $e');
        setState(() => _isLoading = false);
      }
      setState(() => _isLoading = false);
    }
  }

  void _showReportProblemSheet(Map<String, dynamic> ride) {
    HapticFeedback.mediumImpact();
    String? _selectedCategory;
    final _descController = TextEditingController();
    bool _isSending = false;

    final categories = [
      {'icon': Icons.route, 'label': 'Itinéraire incorrect', 'value': 'route'},
      {
        'icon': Icons.access_time_filled,
        'label': 'Retard excessif',
        'value': 'delay'
      },
      {
        'icon': Icons.monetization_on,
        'label': 'Problème de facturation',
        'value': 'billing'
      },
      {
        'icon': Icons.person_off,
        'label': 'Comportement du chauffeur',
        'value': 'behavior'
      },
      {
        'icon': Icons.car_crash,
        'label': 'Sécurité / Véhicule',
        'value': 'safety'
      },
      {'icon': Icons.help_outline, 'label': 'Autre problème', 'value': 'other'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Handle
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.divider,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Title
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withAlpha(20),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.report_problem_rounded,
                              color: Colors.redAccent, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Signaler un problème',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: context.textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                  'Course du ${DateFormat('dd MMM yyyy').format((ride['createdAt'] as dynamic).toDate())}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: context.textSecondary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Category selection
                    Text('Sélectionnez la catégorie',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: context.textSecondary,
                            letterSpacing: 0.5)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: categories.map((cat) {
                        final isSelected = _selectedCategory == cat['value'];
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() =>
                                _selectedCategory = cat['value'] as String);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? context.primary.withAlpha(20)
                                  : context.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? context.primary
                                    : context.divider,
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(cat['icon'] as IconData,
                                    size: 16,
                                    color: isSelected
                                        ? context.primary
                                        : context.textSecondary),
                                const SizedBox(width: 6),
                                Text(cat['label'] as String,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: isSelected
                                            ? context.primary
                                            : context.textPrimary)),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),

                    // Description
                    TextField(
                      controller: _descController,
                      maxLines: 4,
                      style:
                          TextStyle(color: context.textPrimary, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Décrivez le problème rencontré...',
                        hintStyle: TextStyle(
                            color: context.textSecondary.withAlpha(120)),
                        filled: true,
                        fillColor: context.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: context.primary, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.all(16),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Submit button
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: (_selectedCategory != null && !_isSending)
                            ? () async {
                                HapticFeedback.heavyImpact();
                                setSheetState(() => _isSending = true);
                                try {
                                  final user = _auth.currentUser;
                                  await FirebaseFirestore.instance
                                      .collection('support_tickets')
                                      .add({
                                    'userId': user?.uid,
                                    'userName': user?.displayName ?? 'Client',
                                    'userRole': 'client',
                                    'rideId': ride['id'] ?? '',
                                    'category': _selectedCategory,
                                    'description': _descController.text.trim(),
                                    'status': 'open',
                                    'createdAt': FieldValue.serverTimestamp(),
                                    'pickup': AddressUtils.formatAddress(
                                        ride['pickup']?['address']),
                                    'dropoff': AddressUtils.formatAddress(
                                        ride['destination']?['address'] ??
                                            ride['dropoff']?['address'] ??
                                            ride['destinationAddress']),
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Row(
                                          children: [
                                            Icon(Icons.check_circle,
                                                color: Colors.white, size: 18),
                                            SizedBox(width: 10),
                                            Text(
                                                'Signalement envoyé avec succès'),
                                          ],
                                        ),
                                        backgroundColor: AppTheme.success,
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  setSheetState(() => _isSending = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Erreur: $e'),
                                        backgroundColor: Colors.redAccent,
                                      ),
                                    );
                                  }
                                }
                              }
                            : null,
                        icon: _isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.send_rounded,
                                color: Colors.white, size: 18),
                        label: Text(
                          _isSending
                              ? 'Envoi en cours...'
                              : 'Envoyer le signalement',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          disabledBackgroundColor: context.divider,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: const Text('Mes Courses'),
        backgroundColor: context.surface,
        foregroundColor: context.textPrimary,
        elevation: 0,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : _rides.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.history, size: 64, color: context.divider),
                      const SizedBox(height: 16),
                      Text(
                        'Aucune course terminée',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _rides.length,
                  itemBuilder: (context, index) {
                    final ride = _rides[index];
                    final date = (ride['createdAt'] != null)
                        ? (ride['createdAt'] as dynamic).toDate()
                        : DateTime.now();
                    final formattedDate =
                        DateFormat('dd MMM yyyy, HH:mm').format(date);
                    final price = ride['finalPrice'] ?? ride['price'] ?? 0.0;
                    final vehicle = ride['vehicleType'] ?? 'Standard';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(20),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  formattedDate,
                                  style: TextStyle(
                                    color: context.textSecondary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: context.primary.withAlpha(30),
                                    borderRadius: BorderRadius.circular(
                                        AppTheme.radiusSm),
                                  ),
                                  child: Text(
                                    vehicle,
                                    style: TextStyle(
                                      color: context.primary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Icon(Icons.my_location,
                                    color: context.info, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    AddressUtils.formatAddress(
                                        ride['pickup']?['address']),
                                    style: TextStyle(
                                      color: context.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.only(
                                  left: 7.0, top: 4.0, bottom: 4.0),
                              child: Icon(Icons.more_vert,
                                  color: Colors.grey, size: 16),
                            ),
                            Row(
                              children: [
                                Icon(Icons.location_on,
                                    color: context.primary, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    AddressUtils.formatAddress(
                                        ride['destination']?['address'] ??
                                            ride['dropoff']?['address'] ??
                                            ride['destinationAddress']),
                                    style: TextStyle(
                                      color: context.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(height: 1),
                            ),

                            // ═══ Mini Carte Interactive ═══
                            if (ride['pickup']?['lat'] != null &&
                                (ride['destination']?['lat'] ??
                                        ride['dropoff']?['lat'] ??
                                        ride['destinationLat']) !=
                                    null)
                              Container(
                                height: 120,
                                margin: const EdgeInsets.only(bottom: 14),
                                decoration: BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusSm),
                                  border: Border.all(
                                      color: context.divider.withAlpha(50)),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: FlutterMap(
                                  options: MapOptions(
                                    initialCenter: LatLng(
                                      (ride['pickup']['lat'] as num).toDouble(),
                                      (ride['pickup']['lng'] as num).toDouble(),
                                    ),
                                    initialZoom: 11,
                                    interactionOptions:
                                        const InteractionOptions(
                                      flags: InteractiveFlag.none,
                                    ),
                                  ),
                                  children: [
                                    ...buildGmhMapLayers(
                                      isDark: context.isDark,
                                      packageName: 'fr.gmhvtc.client',
                                    ),
                                    MarkerLayer(
                                      markers: [
                                        Marker(
                                          point: LatLng(
                                            (ride['pickup']['lat'] as num)
                                                .toDouble(),
                                            (ride['pickup']['lng'] as num)
                                                .toDouble(),
                                          ),
                                          width: 14,
                                          height: 14,
                                          child: Container(
                                            decoration: const BoxDecoration(
                                              color: AppTheme.success,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                        Marker(
                                          point: LatLng(
                                            ((ride['destination']?['lat'] ??
                                                    ride['dropoff']?['lat'] ??
                                                    ride['destinationLat']) as num)
                                                .toDouble(),
                                            ((ride['destination']?['lng'] ??
                                                    ride['dropoff']?['lng'] ??
                                                    ride['destinationLng']) as num)
                                                .toDouble(),
                                          ),
                                          width: 14,
                                          height: 14,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: context.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                            // Chauffeur Details & Actions Row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor:
                                          context.primary.withAlpha(20),
                                      child: Icon(Icons.person,
                                          size: 16, color: context.primary),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          ride['driverName'] ?? 'Chauffeur VTC',
                                          style: TextStyle(
                                            color: context.textPrimary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Row(
                                          children: [
                                            Icon(Icons.star,
                                                color: context.primary,
                                                size: 12),
                                            const SizedBox(width: 2),
                                            Text(
                                              (ride['driverRatingDisplay'] ??
                                                      4.9)
                                                  .toString(),
                                              style: TextStyle(
                                                color: context.textSecondary,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                Text(
                                  '${price.toStringAsFixed(2)} €',
                                  style: TextStyle(
                                    color: context.textPrimary,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if ((ride['paymentSettlement'] as Map?)?['status'] == 'balance_due')
                              TextButton.icon(
                                onPressed: _payingRides.contains(ride['id']) ? null : () => _payBalance(ride),
                                icon: const Icon(Icons.payment),
                                label: const Text('Régler le solde'),
                              ),
                            // Action Buttons Row (Re-order + PDF download + Report)
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 38,
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        HapticFeedback.mediumImpact();
                                        Navigator.pop(context, ride);
                                      },
                                      icon: const Icon(Icons.replay_rounded,
                                          size: 16, color: Colors.white),
                                      label: const FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'Recommander',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: context.primary,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                              AppTheme.radiusSm),
                                        ),
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  height: 38,
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      PdfReceiptGenerator
                                          .generateAndPrintReceipt(ride);
                                    },
                                    icon: Icon(Icons.download,
                                        size: 16, color: context.textPrimary),
                                    label: Text(
                                      'Reçu',
                                      style: TextStyle(
                                          color: context.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(color: context.divider),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  height: 38,
                                  width: 38,
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        _showReportProblemSheet(ride),
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(
                                          color:
                                              Colors.redAccent.withAlpha(80)),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm),
                                      ),
                                      padding: EdgeInsets.zero,
                                    ),
                                    child: const Icon(Icons.flag_rounded,
                                        size: 16, color: Colors.redAccent),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
