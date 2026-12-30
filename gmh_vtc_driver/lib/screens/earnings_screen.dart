import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../utils/pdf_receipt_generator.dart';
import '../utils/address_utils.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  bool _isLoading = true;
  double _defaultCommissionRate = 0.20;
  List<Map<String, dynamic>> _rides = [];
  double _todayEarnings = 0;
  double _weekEarnings = 0;
  double _weekTips = 0;
  double _weekCash = 0;
  int _todayRidesCount = 0;
  int _weekOffset = 0; // 0 = current week, -1 = last week, etc.

  Map<int, double> _dailyEarnings = {
    1: 0.0,
    2: 0.0,
    3: 0.0,
    4: 0.0,
    5: 0.0,
    6: 0.0,
    7: 0.0,
  };

  @override
  void initState() {
    super.initState();
    _loadEarnings();
  }

  Future<void> _loadEarnings() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final rides = await DatabaseService().getCompletedRides(user.uid);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      // Calculate start and end of the selected week
      var currentStartOfWeek = today
          .subtract(Duration(days: today.weekday - 1))
          .add(const Duration(hours: 4));
      if (now.isBefore(currentStartOfWeek)) {
        currentStartOfWeek = currentStartOfWeek.subtract(
          const Duration(days: 7),
        );
      }
      final startOfWeek = currentStartOfWeek.add(
        Duration(days: 7 * _weekOffset),
      );
      final endOfWeek = startOfWeek.add(const Duration(days: 7));

      double todaySum = 0;
      double weekSum = 0;
      double weekTips = 0;
      double weekCash = 0;
      int todayCount = 0;
      Map<int, double> tempDaily = {
        1: 0.0,
        2: 0.0,
        3: 0.0,
        4: 0.0,
        5: 0.0,
        6: 0.0,
        7: 0.0,
      };

      final pricingDoc = await FirebaseFirestore.instance
          .collection('config')
          .doc('pricing')
          .get();
      if (pricingDoc.exists) {
        final rawRate =
            ((pricingDoc.data()?['commission'] ?? 20) as num).toDouble() / 100;
        if (rawRate.isFinite && rawRate >= 0 && rawRate <= 1) {
          _defaultCommissionRate = rawRate;
        }
      }

      for (var ride in rides) {
        final date =
            (ride['completedAt'] as Timestamp?)?.toDate() ??
            (ride['createdAt'] as Timestamp?)?.toDate() ??
            now;
        final rideDate = DateTime(date.year, date.month, date.day);

        final price = ((ride['finalPrice'] ?? ride['price'] ?? 0.0) as num)
            .toDouble();
        final tip = ((ride['tipAmount'] ?? 0.0) as num).toDouble();
        final paymentMethod = ride['paymentMethod'] as String? ?? '';
        final netEarnings =
            ((ride['driverPayout'] as num?)?.toDouble() ??
                price * (1 - _defaultCommissionRate)) +
            tip;

        if (rideDate.isAtSameMomentAs(today) && _weekOffset == 0) {
          todaySum += netEarnings;
          todayCount++;
        }

        if (rideDate.isAfter(
              startOfWeek.subtract(const Duration(milliseconds: 1)),
            ) &&
            rideDate.isBefore(endOfWeek.add(const Duration(milliseconds: 1)))) {
          weekSum += netEarnings;
          weekTips += tip;
          if (paymentMethod == 'Espèces') {
            weekCash += price + tip;
          }
          final weekday = date.weekday; // 1 = Monday, 7 = Sunday
          tempDaily[weekday] = (tempDaily[weekday] ?? 0.0) + netEarnings;
        }
      }

      setState(() {
        _rides = rides;
        _todayEarnings = todaySum;
        _weekEarnings = weekSum;
        _weekTips = weekTips;
        _weekCash = weekCash;
        _todayRidesCount = todayCount;
        _dailyEarnings = tempDaily;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Erreur chargement gains: $e");
      setState(() => _isLoading = false);
    }
  }

  void _showRideDetailsSheet(BuildContext context, Map<String, dynamic> ride) {
    final date = (ride['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    final formattedDate = DateFormat(
      'dd MMM yyyy, HH:mm',
      'fr_FR',
    ).format(date);
    final price = ((ride['finalPrice'] ?? ride['price'] ?? 0.0) as num)
        .toDouble();
    final netPrice = (ride['driverPayout'] as num?)?.toDouble() ??
        price * (1 - _defaultCommissionRate);
    final commission =
        (ride['commissionAmount'] as num?)?.toDouble() ?? price - netPrice;

    final pickup = AddressUtils.formatAddress(ride['pickup']?['address']);
    final dropoff = AddressUtils.formatAddress(
      ride['destination']?['address'] ??
          ride['dropoff']?['address'] ??
          ride['destinationAddress'],
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: context.bg,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusXl),
            ),
            boxShadow: [
              BoxShadow(color: Colors.black.withAlpha(50), blurRadius: 30),
            ],
          ),
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).padding.bottom + 24,
          ),
          child: Column(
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
              const SizedBox(height: 20),
              Text(
                'Détails de la course'.toUpperCase(),
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                formattedDate,
                style: TextStyle(
                  color: context.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 20),

              // Route Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  border: Border.all(color: context.divider),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.trip_origin,
                          size: 14,
                          color: AppTheme.success,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            pickup,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      margin: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
                      height: 12,
                      width: 2,
                      color: context.divider,
                    ),
                    Row(
                      children: [
                        Icon(Icons.place, size: 14, color: context.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            dropoff,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Pricing Recap
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  border: Border.all(color: context.divider),
                ),
                child: Column(
                  children: [
                    _buildPricingRow(
                      context,
                      'Prix brut client',
                      '${price.toStringAsFixed(2)} €',
                    ),
                    const SizedBox(height: 8),
                    _buildPricingRow(
                      context,
                      'Commission GMH',
                      '-${commission.toStringAsFixed(2)} €',
                      color: Colors.redAccent,
                    ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Revenu Net Chauffeur',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          '${netPrice.toStringAsFixed(2)} €',
                          style: const TextStyle(
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // PDF Action Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(context);
                    await PdfReceiptGenerator.generateAndPrintReceipt(ride);
                  },
                  icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
                  label: const Text(
                    'Facture & Reçu PDF',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPricingRow(
    BuildContext context,
    String label,
    String value, {
    Color? color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(color: context.textSecondary, fontSize: 13),
        ),
        Text(
          value,
          style: TextStyle(
            color: color ?? context.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Widget _buildWeeklyChart(BuildContext context) {
    final days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    double maxDaily = 50.0;
    for (var val in _dailyEarnings.values) {
      if (val > maxDaily) maxDaily = val;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 30 : 5),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: Icon(Icons.chevron_left, color: context.textPrimary),
                onPressed: () {
                  setState(() => _weekOffset--);
                  _loadEarnings();
                },
              ),
              Text(
                _weekOffset == 0
                    ? 'CETTE SEMAINE'
                    : 'SEMAINE ${_weekOffset < 0 ? _weekOffset : "+$_weekOffset"}',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.chevron_right,
                  color: _weekOffset >= 0
                      ? context.divider
                      : context.textPrimary,
                ),
                onPressed: _weekOffset >= 0
                    ? null
                    : () {
                        setState(() => _weekOffset++);
                        _loadEarnings();
                      },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(7, (index) {
              final dayIndex = index + 1; // 1 = Monday, 7 = Sunday
              final val = _dailyEarnings[dayIndex] ?? 0.0;
              final heightPct = val / maxDaily;
              final barHeight = 100.0 * heightPct;

              return Column(
                children: [
                  Text(
                    val > 0 ? '${val.toInt()}€' : '',
                    style: TextStyle(
                      color: context.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${days[index]} : ${val.toStringAsFixed(2)} € nets',
                          ),
                          duration: const Duration(seconds: 1),
                          backgroundColor: context.primary,
                        ),
                      );
                    },
                    child: Container(
                      width: 24,
                      height: barHeight > 6 ? barHeight : 6,
                      decoration: BoxDecoration(
                        gradient: val > 0
                            ? AppTheme.getPrimaryGradient(context)
                            : LinearGradient(
                                colors: [context.divider, context.divider],
                              ),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    days[index],
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: Text(
          'Gains',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: context.textPrimary,
          ),
        ),
        backgroundColor: context.surface,
        iconTheme: IconThemeData(color: context.textPrimary),
        elevation: 0,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : CustomScrollView(
              slivers: [
                // Solde et virement
                SliverToBoxAdapter(child: const SizedBox(height: 10)),
                // Graphique
                SliverToBoxAdapter(child: _buildWeeklyChart(context)),
                // Recap
                SliverToBoxAdapter(child: _buildSummaryCards(context)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 8,
                    ),
                    child: Text(
                      'Historique des courses',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                ),
                _rides.isEmpty
                    ? SliverToBoxAdapter(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32.0),
                            child: Text(
                              'Aucune course terminée',
                              style: TextStyle(color: context.textSecondary),
                            ),
                          ),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final ride = _rides[index];
                          return _buildRideItem(context, ride);
                        }, childCount: _rides.length),
                      ),
              ],
            ),
    );
  }

  Widget _buildSummaryCards(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        children: [
          // Gains d'aujourd'hui
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: AppTheme.getPrimaryGradient(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              boxShadow: [
                BoxShadow(
                  color: context.primary.withAlpha(60),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gains du jour (net)',
                      style: TextStyle(
                        color: Colors.white.withAlpha(200),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_todayEarnings.toStringAsFixed(2)} €',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(40),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.payments,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Stats de la semaine
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.date_range, color: context.primary, size: 24),
                      const SizedBox(height: 12),
                      Text(
                        'Total (Net)',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_weekEarnings.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.volunteer_activism,
                        color: Colors.pink,
                        size: 24,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Pourboires',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_weekTips.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Stats de la semaine (suite)
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.money, color: Colors.green, size: 24),
                      const SizedBox(height: 12),
                      Text(
                        'Espèces',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_weekCash.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.directions_car, color: context.info, size: 24),
                      const SizedBox(height: 12),
                      Text(
                        'Courses (Auj.)',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$_todayRidesCount',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRideItem(BuildContext context, Map<String, dynamic> ride) {
    final date = (ride['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    final formattedDate = DateFormat(
      'dd MMM yyyy, HH:mm',
      'fr_FR',
    ).format(date);
    final price = ((ride['finalPrice'] ?? ride['price'] ?? 0.0) as num)
        .toDouble();
    final tip = ((ride['tipAmount'] ?? 0.0) as num).toDouble();
    final netPrice =
        ((ride['driverPayout'] as num?)?.toDouble() ??
            price * (1 - _defaultCommissionRate)) +
        tip;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Card(
        color: context.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          side: BorderSide(color: context.divider),
        ),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: () => _showRideDetailsSheet(context, ride),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.primary.withAlpha(20),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle,
                    color: context.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formattedDate,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        ride['vehicleType'] == 'Bonus Quête'
                            ? 'Bonus Quête'
                            : 'Course ${ride['vehicleType'] ?? ''}',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '+${netPrice.toStringAsFixed(2)} €',
                      style: const TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    if (ride['vehicleType'] != 'Bonus Quête') ...[
                      const SizedBox(height: 2),
                      Text(
                        'Brut: ${price.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
