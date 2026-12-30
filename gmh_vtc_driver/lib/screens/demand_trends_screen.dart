import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class DemandTrendsScreen extends StatefulWidget {
  const DemandTrendsScreen({super.key});

  @override
  State<DemandTrendsScreen> createState() => _DemandTrendsScreenState();
}

class _DemandTrendsScreenState extends State<DemandTrendsScreen> {
  bool _loading = true;
  List<int> _hourlyCounts = List<int>.filled(24, 0);
  int _totalRides = 0;

  @override
  void initState() {
    super.initState();
    _loadTrends();
  }

  Future<void> _loadTrends() async {
    try {
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      final snap = await FirebaseFirestore.instance
          .collection('rides')
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
          .limit(500)
          .get();
      final counts = List<int>.filled(24, 0);
      int total = 0;
      for (final doc in snap.docs) {
        final data = doc.data();
        final ts = data['createdAt'] as Timestamp?;
        if (ts == null) continue;
        final hour = ts.toDate().hour;
        if (hour >= 0 && hour < 24) {
          counts[hour]++;
          total++;
        }
      }
      if (mounted) {
        setState(() {
          _hourlyCounts = counts;
          _totalRides = total;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Erreur tendances: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nowHour = DateTime.now().hour;
    final maxCount = _hourlyCounts.fold<int>(1, (a, b) => a > b ? a : b);
    int peakHour = 0;
    for (var i = 0; i < 24; i++) {
      if (_hourlyCounts[i] > _hourlyCounts[peakHour]) peakHour = i;
    }

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text(
          'Tendances de la demande',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Créneaux horaires actifs',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _totalRides > 0
                            ? 'Basé sur $_totalRides course(s) des 7 derniers jours • Pic autour de ${peakHour}h'
                            : 'Aucune course enregistrée sur les 7 derniers jours.',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 180,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(24, (hour) {
                            final count = _hourlyCounts[hour];
                            final ratio = count / maxCount;
                            final isCurrent = hour == nowHour;
                            final isPeak = count > 0 && hour == peakHour;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                child: Tooltip(
                                  message: '${hour}h : $count course(s)',
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.bottomCenter,
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 400,
                                            ),
                                            height: count == 0
                                                ? 6
                                                : (140 * ratio).clamp(12, 140),
                                            decoration: BoxDecoration(
                                              color: isCurrent
                                                  ? Colors.orangeAccent
                                                  : isPeak
                                                      ? context.primary
                                                      : context.textSecondary
                                                          .withAlpha(80),
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                top: Radius.circular(4),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        hour % 4 == 0 ? '${hour}h' : '',
                                        style: TextStyle(
                                          color: isCurrent
                                              ? Colors.orangeAccent
                                              : context.textSecondary,
                                          fontSize: 10,
                                          fontWeight: isCurrent
                                              ? FontWeight.w900
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _legend(Colors.orangeAccent, 'Heure actuelle (${nowHour}h)'),
                          const SizedBox(width: 16),
                          _legend(context.primary, 'Heure de pointe'),
                        ],
                      ),
                    ],
                  ),
                ),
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
                      Icon(Icons.tips_and_updates_outlined,
                          color: context.primary, size: 28),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Connectez-vous 15 minutes avant les créneaux de forte demande pour maximiser vos courses et atteindre le bonus journalier.',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _legend(Color color, String label) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(color: context.textSecondary, fontSize: 12),
        ),
      ],
    );
  }
}
