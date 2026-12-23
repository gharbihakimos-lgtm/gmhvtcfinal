import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/pdf_receipt_generator.dart';
import '../utils/address_utils.dart';
import '../services/tip_notification_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({Key? key}) : super(key: key);

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  List<Map<String, dynamic>> _rides = [];
  bool _isLoading = true;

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
      {'icon': Icons.person_off, 'label': 'Comportement du passager', 'value': 'passenger_behavior'},
      {'icon': Icons.wrong_location, 'label': 'Mauvais point de prise en charge', 'value': 'wrong_pickup'},
      {'icon': Icons.cancel, 'label': 'Annulation tardive', 'value': 'late_cancel'},
      {'icon': Icons.monetization_on, 'label': 'Problème de paiement', 'value': 'payment'},
      {'icon': Icons.group_add, 'label': 'Passager supplémentaire non déclaré', 'value': 'extra_passenger'},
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
                left: 24, right: 24, top: 24,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(color: context.divider, borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withAlpha(20),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.report_problem_rounded, color: Colors.redAccent, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Signaler un problème', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: context.textPrimary)),
                              const SizedBox(height: 2),
                              Text('Course du ${DateFormat('dd MMM yyyy').format((ride['createdAt'] as dynamic).toDate())}', style: TextStyle(fontSize: 12, color: context.textSecondary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text('Catégorie du problème', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textSecondary, letterSpacing: 0.5)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: categories.map((cat) {
                        final isSelected = _selectedCategory == cat['value'];
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() => _selectedCategory = cat['value'] as String);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected ? context.primary.withAlpha(20) : context.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: isSelected ? context.primary : context.divider, width: isSelected ? 2 : 1),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(cat['icon'] as IconData, size: 16, color: isSelected ? context.primary : context.textSecondary),
                                const SizedBox(width: 6),
                                Text(cat['label'] as String, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isSelected ? context.primary : context.textPrimary)),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _descController,
                      maxLines: 4,
                      style: TextStyle(color: context.textPrimary, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Décrivez le problème rencontré...',
                        hintStyle: TextStyle(color: context.textSecondary.withAlpha(120)),
                        filled: true,
                        fillColor: context.bg,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: context.primary, width: 1.5)),
                        contentPadding: const EdgeInsets.all(16),
                      ),
                    ),
                    const SizedBox(height: 24),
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
                                  await FirebaseFirestore.instance.collection('support_tickets').add({
                                    'userId': user?.uid,
                                    'userName': user?.displayName ?? 'Chauffeur',
                                    'userRole': 'driver',
                                    'rideId': ride['id'] ?? '',
                                    'category': _selectedCategory,
                                    'description': _descController.text.trim(),
                                    'status': 'open',
                                    'createdAt': FieldValue.serverTimestamp(),
                                    'pickup': AddressUtils.formatAddress(ride['pickup']?['address']),
                                    'dropoff': AddressUtils.formatAddress(
                                      ride['destination']?['address'] ??
                                          ride['dropoff']?['address'] ??
                                          ride['destinationAddress'],
                                    ),
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Row(children: [Icon(Icons.check_circle, color: Colors.white, size: 18), SizedBox(width: 10), Text('Signalement envoyé')]),
                                        backgroundColor: AppTheme.success,
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  setSheetState(() => _isSending = false);
                                }
                              }
                            : null,
                        icon: _isSending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                        label: Text(_isSending ? 'Envoi...' : 'Envoyer le signalement', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          disabledBackgroundColor: context.divider,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
    double totalEarnings = _rides.fold(0.0, (sum, ride) {
      return sum + (ride['finalPrice'] ?? ride['price'] ?? 0.0);
    });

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
              : Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      margin: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.primary,
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        boxShadow: [
                          BoxShadow(
                            color: context.primary.withAlpha(50),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Gains totaux',
                            style: TextStyle(
                              color: context.surface,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${totalEarnings.toStringAsFixed(2)} €',
                            style: TextStyle(
                              color: context.surface,
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _rides.length,
                        itemBuilder: (context, index) {
                    final ride = _rides[index];
                    final date = (ride['createdAt'] != null)
                        ? (ride['createdAt'] as dynamic).toDate()
                        : DateTime.now();
                    final formattedDate = DateFormat('dd MMM yyyy, HH:mm').format(date);
                    final vehicle = ride['vehicleType'] ?? 'Standard';
                    num priceNum = ride['finalPrice'] ?? ride['price'] ?? 0.0;
                    if (vehicle == 'Bonus Quête') {
                      priceNum = ride['tipAmount'] ?? 0.0;
                    }
                    final price = priceNum;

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
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: context.primary.withAlpha(30),
                                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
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
                                Icon(Icons.my_location, color: context.info, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    AddressUtils.formatAddress(ride['pickup']?['address']),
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
                              padding: EdgeInsets.only(left: 7.0, top: 4.0, bottom: 4.0),
                              child: Icon(Icons.more_vert, color: Colors.grey, size: 16),
                            ),
                            Row(
                              children: [
                                Icon(Icons.location_on, color: context.primary, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    AddressUtils.formatAddress(
                                      ride['destination']?['address'] ??
                                          ride['dropoff']?['address'] ??
                                          ride['destinationAddress'],
                                    ),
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
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: context.divider,
                                      child: Icon(Icons.person, size: 14, color: context.textSecondary),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      ride['clientName'] ?? 'Client inconnu',
                                      style: TextStyle(
                                        color: context.textPrimary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${price.toStringAsFixed(2)} €',
                                  style: TextStyle(
                                    color: context.textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(Icons.download, color: context.primary),
                                  onPressed: () {
                                    HapticFeedback.lightImpact();
                                    PdfReceiptGenerator.generateAndPrintReceipt(ride);
                                  },
                                  tooltip: 'Télécharger le reçu',
                                ),
                                IconButton(
                                  icon: const Icon(Icons.flag_rounded, color: Colors.redAccent, size: 20),
                                  onPressed: () => _showReportProblemSheet(ride),
                                  tooltip: 'Signaler un problème',
                                ),
                              ],
                            ),
                            if (vehicle != 'Bonus Quête' && ((ride['tipAmount'] as num?) ?? 0.0) > 0) ...[
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Divider(height: 1),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.monetization_on_rounded, color: Colors.amber, size: 18),
                                      const SizedBox(width: 8),
                                      Text('Pourboire', style: TextStyle(color: context.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Text('+${(ride['tipAmount']).toStringAsFixed(2)} €', style: const TextStyle(color: Colors.amber, fontSize: 16, fontWeight: FontWeight.bold)),
                                      if (!(ride['tipThanked'] ?? true)) ...[
                                        const SizedBox(width: 12),
                                        TextButton(
                                          onPressed: () async {
                                            HapticFeedback.mediumImpact();
                                            setState(() {
                                              ride['tipThanked'] = true;
                                            });
                                            await TipNotificationService().sayThankYouFromHistory(_auth.currentUser!.uid, ride['id']);
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(content: Text('Remerciement envoyé !'), backgroundColor: Colors.green),
                                              );
                                            }
                                          },
                                          style: TextButton.styleFrom(
                                            backgroundColor: context.primary.withAlpha(20),
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                          ),
                                          child: Text('Dire merci', style: TextStyle(color: context.primary, fontSize: 12, fontWeight: FontWeight.bold)),
                                        ),
                                      ]
                                    ],
                                  )
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
    );
  }
}
