import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../utils/address_utils.dart';
import 'dart:async';

class RadarBottomSheet extends StatefulWidget {
  final ValueNotifier<List<Map<String, dynamic>>> ridesNotifier;
  final Function(Map<String, dynamic>) onAccept;
  final Function(Map<String, dynamic>) onReject;
  final VoidCallback onClose;
  final VoidCallback onClearAll;

  const RadarBottomSheet({
    super.key,
    required this.ridesNotifier,
    required this.onAccept,
    required this.onReject,
    required this.onClose,
    required this.onClearAll,
  });

  @override
  State<RadarBottomSheet> createState() => _RadarBottomSheetState();
}

class _RadarBottomSheetState extends State<RadarBottomSheet> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Refresh UI every second to update timers
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: widget.ridesNotifier,
      builder: (context, rides, child) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).padding.bottom + 20,
          ),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusXl),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.radar, color: context.primary),
                      const SizedBox(width: 8),
                      Text(
                        'RADAR (${rides.length})',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: context.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.cleaning_services_rounded, color: Colors.orange, size: 20),
                        tooltip: 'Tout effacer',
                        onPressed: widget.onClearAll,
                      ),
                      IconButton(
                        icon: Icon(Icons.close, color: context.textSecondary),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              
              if (rides.isEmpty)
                Builder(
                  builder: (ctx) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && Navigator.canPop(context)) {
                        Navigator.pop(context);
                      }
                    });
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        'Aucune course dans le radar pour le moment.',
                        style: TextStyle(color: context.textSecondary),
                      ),
                    );
                  }
                )
              else
                Flexible(
                  child: Builder(
                    builder: (context) {
                      // Trier les courses par temps restant décroissant (plus de temps = en haut)
                      final sortedRides = List<Map<String, dynamic>>.from(rides);
                      sortedRides.sort((a, b) {
                        final ageA = DateTime.now().difference(
                          ((a['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now())
                        ).inSeconds;
                        final ageB = DateTime.now().difference(
                          ((b['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now())
                        ).inSeconds;
                        final radarAgeA = ageA > 16 ? ageA - 16 : 0;
                        final radarAgeB = ageB > 16 ? ageB - 16 : 0;
                        final remainA = 60 - (radarAgeA % 60);
                        final remainB = 60 - (radarAgeB % 60);
                        return remainB.compareTo(remainA); // Plus de temps restant en haut
                      });

                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: sortedRides.length,
                        itemBuilder: (context, index) {
                          final ride = sortedRides[index];
                          final createdAt = (ride['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
                          final age = DateTime.now().difference(createdAt).inSeconds;
                          final radarAge = age > 16 ? age - 16 : 0;
                          final remaining = 60 - (radarAge % 60); // Cycle de 60s
                          final cycleNumber = (radarAge ~/ 60) + 1;
                      
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: context.bg,
                              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              border: Border.all(color: context.divider),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 14,
                                          backgroundColor: context.divider,
                                          child: Icon(Icons.person, size: 16, color: context.textSecondary),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          ride['clientName'] ?? 'Client',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: context.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: remaining < 15 ? Colors.red.withAlpha(20) : context.primary.withAlpha(20),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (cycleNumber > 1) ...[
                                            Icon(Icons.refresh, size: 10, color: remaining < 15 ? Colors.red : context.primary),
                                            const SizedBox(width: 2),
                                          ],
                                          Text(
                                            '${remaining}s',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: remaining < 15 ? Colors.red : context.primary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Icon(Icons.my_location, size: 14, color: context.info),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        AddressUtils.formatAddress(ride['pickup']?['address']),
                                        style: TextStyle(color: context.textSecondary, fontSize: 13),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Icon(Icons.location_on, size: 14, color: context.primary),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        AddressUtils.formatAddress(ride['destination']?['address'] ?? ride['dropoff']?['address'] ?? ride['destinationAddress']),
                                        style: TextStyle(color: context.textSecondary, fontSize: 13),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text(
                                      "${(ride['price'] ?? 0.0).toStringAsFixed(2)} €",
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: context.textPrimary,
                                      ),
                                    ),
                                    const Spacer(),
                                    // Bouton Refuser
                                    OutlinedButton(
                                      onPressed: () => widget.onReject(ride),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.red,
                                        side: const BorderSide(color: Colors.red),
                                        padding: const EdgeInsets.symmetric(horizontal: 16),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                      ),
                                      child: const Text('Refuser'),
                                    ),
                                    const SizedBox(width: 8),
                                    // Bouton Accepter
                                    ElevatedButton(
                                      onPressed: () => widget.onAccept(ride),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: context.primary,
                                        foregroundColor: context.surface,
                                        padding: const EdgeInsets.symmetric(horizontal: 16),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                      ),
                                      child: const Text('Accepter'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
