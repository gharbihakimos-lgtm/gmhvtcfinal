import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../services/database_service.dart';
import '../utils/address_utils.dart';

class ScheduledRidesScreen extends StatelessWidget {
  const ScheduledRidesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: Text('Courses programmées', style: TextStyle(fontWeight: FontWeight.w800, color: context.textPrimary)),
        backgroundColor: context.surface,
        iconTheme: IconThemeData(color: context.textPrimary),
        elevation: 0,
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: DatabaseService().getUserScheduledRides(user.uid),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(child: CircularProgressIndicator(color: context.primary));
          }
          final rides = snapshot.data ?? [];
          if (rides.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.calendar_today_rounded, size: 64, color: context.divider),
                  const SizedBox(height: 16),
                  Text('Aucune course programmée', style: TextStyle(fontSize: 16, color: context.textSecondary)),
                  const SizedBox(height: 8),
                  Text('Programmez une course depuis la carte', style: TextStyle(fontSize: 13, color: context.textSecondary.withAlpha(150))),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: rides.length,
            itemBuilder: (context, index) {
              final ride = rides[index];
              return ScheduledRideCard(ride: ride);
            },
          );
        },
      ),
    );
  }
}

class ScheduledRideCard extends StatefulWidget {
  final Map<String, dynamic> ride;

  const ScheduledRideCard({super.key, required this.ride});

  @override
  State<ScheduledRideCard> createState() => _ScheduledRideCardState();
}

class _ScheduledRideCardState extends State<ScheduledRideCard> {
  Timer? _timer;
  String _countdown = '';

  @override
  void initState() {
    super.initState();
    _updateCountdown();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _updateCountdown());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateCountdown() {
    final scheduledAt = (widget.ride['scheduledAt'] as Timestamp?)?.toDate();
    if (scheduledAt == null) return;

    final now = DateTime.now();
    final difference = scheduledAt.difference(now);

    if (difference.isNegative) {
      setState(() {
        _countdown = 'En cours / Passée';
      });
      return;
    }

    if (difference.inHours < 24) {
      final hours = difference.inHours;
      final minutes = difference.inMinutes % 60;
      setState(() {
        if (hours > 0) {
          _countdown = 'Dans $hours h ${minutes.toString().padLeft(2, '0')} min';
        } else {
          _countdown = 'Dans $minutes min';
        }
      });
    } else {
      final days = difference.inDays;
      setState(() {
        _countdown = 'Dans $days jour${days > 1 ? 's' : ''}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    final scheduledAt = (ride['scheduledAt'] as Timestamp?)?.toDate();
    final pickup = AddressUtils.formatAddress(ride['pickup']?['address']);
    final dropoff = AddressUtils.formatAddress(
      ride['destination']?['address'] ??
          ride['dropoff']?['address'] ??
          ride['destinationAddress'],
    );
    final price = (ride['price'] ?? 0.0);
    final vehicle = ride['vehicleType'] ?? '';
    final status = ride['status'] ?? 'pending';

    String statusText = 'En attente';
    Color statusColor = Colors.orange;

    if (ride['acceptedByDriverId'] != null) {
      statusText = 'Chauffeur confirmé';
      statusColor = context.success;
    } else if (status == 'accepted') {
      statusText = 'Chauffeur validé';
      statusColor = Colors.blue;
    } else if (status == 'arriving') {
      statusText = 'Chauffeur en approche';
      statusColor = Colors.green;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.divider.withAlpha(50)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 50 : 20),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête : Date & Status
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: context.primary.withAlpha(context.isDark ? 30 : 10),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTheme.radiusLg)),
              border: Border(bottom: BorderSide(color: context.divider.withAlpha(30))),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_month, size: 18, color: context.primary),
                const SizedBox(width: 8),
                Text(
                  scheduledAt != null
                      ? DateFormat('EEE d MMM', 'fr_FR').format(scheduledAt)
                      : '—',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: context.primary),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusColor.withAlpha(100)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 12, color: statusColor),
                      const SizedBox(width: 4),
                      Text(
                        statusText,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Compte à rebours
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      scheduledAt != null
                          ? DateFormat('HH:mm').format(scheduledAt)
                          : '—',
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: context.textPrimary),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: context.bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: context.divider),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.timer, size: 14, color: context.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            _countdown,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Trajet
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Icon(Icons.trip_origin, size: 14, color: context.info),
                        Container(height: 20, width: 2, color: context.divider),
                        Icon(Icons.location_on, size: 14, color: context.primary),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(pickup, style: TextStyle(color: context.textPrimary, fontSize: 13, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 18),
                          Text(dropoff, style: TextStyle(color: context.textSecondary, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Footer : Prix, Véhicule & Annuler
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${price.toStringAsFixed(2)} €',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: context.textPrimary),
                        ),
                        Text(
                          vehicle,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.textSecondary),
                        ),
                      ],
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            backgroundColor: context.surface,
                            title: Text('Annuler la réservation ?', style: TextStyle(color: context.textPrimary)),
                            content: Text('Cette course programmée sera annulée.', style: TextStyle(color: context.textSecondary)),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Non', style: TextStyle(color: context.textSecondary))),
                              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui, annuler', style: TextStyle(color: Colors.red))),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await DatabaseService().cancelScheduledRide(ride['id']);
                        }
                      },
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text('Annuler'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
