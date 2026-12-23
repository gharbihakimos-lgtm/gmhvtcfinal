import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../services/database_service.dart';
import '../utils/address_utils.dart';

class ReservationsScreen extends StatefulWidget {
  const ReservationsScreen({super.key});

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<String> _vehicleCategories = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadVehicleCategories();
  }

  Future<void> _loadVehicleCategories() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final profile = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      final categories = List<String>.from(
        profile.data()?['vehicleCategories'] ?? const <String>[],
      );
      if (mounted) setState(() => _vehicleCategories = categories);
    } catch (_) {
      // Sans catégories définies par l'admin, aucune réservation ne doit être proposée.
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: Text(
          'Réservations',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: context.textPrimary,
          ),
        ),
        backgroundColor: context.surface,
        iconTheme: IconThemeData(color: context.textPrimary),
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: context.primary,
          indicatorWeight: 3,
          labelColor: context.primary,
          unselectedLabelColor: context.textSecondary,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          tabs: const [
            Tab(text: 'Disponibles'),
            Tab(text: 'Mes Réservations'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _AvailableTab(vehicleCategories: _vehicleCategories),
          _MyReservationsTab(),
        ],
      ),
    );
  }
}

// ─── Onglet 1 : Réservations Disponibles ─────────────────────────

class _AvailableTab extends StatelessWidget {
  final List<String> vehicleCategories;

  const _AvailableTab({required this.vehicleCategories});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: DatabaseService().getAvailableScheduledRides(vehicleCategories),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
            child: CircularProgressIndicator(color: context.primary),
          );
        }
        final rides = (snapshot.data ?? [])
            .where((ride) => vehicleCategories.contains(ride['vehicleType']))
            .toList();
        if (rides.isEmpty) {
          return _buildEmptyState(
            context,
            Icons.event_available,
            'Aucune réservation disponible',
            'Les nouvelles réservations clients\napparaîtront ici',
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rides.length,
          itemBuilder: (context, index) {
            return _AvailableRideCard(ride: rides[index]);
          },
        );
      },
    );
  }
}

class _AvailableRideCard extends StatefulWidget {
  final Map<String, dynamic> ride;
  const _AvailableRideCard({required this.ride});

  @override
  State<_AvailableRideCard> createState() => _AvailableRideCardState();
}

class _AvailableRideCardState extends State<_AvailableRideCard> {
  bool _isAccepting = false;

  Future<void> _acceptReservation() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _isAccepting = true);

    final driverRating = await DatabaseService().getUserAverageRating(user.uid);
    final success = await DatabaseService().acceptScheduledRide(
      widget.ride['id'],
      user.uid,
      user.displayName ?? user.email ?? 'Chauffeur',
      driverRating,
    );

    if (!mounted) return;
    setState(() => _isAccepting = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Réservation acceptée !'),
          backgroundColor: context.success,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Réservation déjà prise par un autre chauffeur'),
          backgroundColor: context.warning,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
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
    final price = (ride['estimatedPrice'] ?? ride['price'] ?? 0.0);
    final vehicle = ride['vehicleType'] ?? '';
    final clientName = ride['clientName'] ?? 'Client';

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
          // En-tête avec date
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: context.primary.withAlpha(context.isDark ? 30 : 10),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusLg),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_month, size: 18, color: context.primary),
                const SizedBox(width: 8),
                Text(
                  scheduledAt != null
                      ? DateFormat('EEE d MMM', 'fr_FR').format(scheduledAt)
                      : '—',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.primary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    vehicle,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.textSecondary,
                    ),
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
                // Heure + Client
                Row(
                  children: [
                    Text(
                      scheduledAt != null
                          ? DateFormat('HH:mm').format(scheduledAt)
                          : '—',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: context.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: context.primary.withAlpha(20),
                          child: Icon(
                            Icons.person,
                            size: 16,
                            color: context.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          clientName,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Trajet
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Icon(Icons.trip_origin, size: 14, color: context.info),
                        Container(height: 20, width: 2, color: context.divider),
                        Icon(
                          Icons.location_on,
                          size: 14,
                          color: context.primary,
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pickup,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            dropoff,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Prix + Bouton Accepter
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${(price is num ? price.toDouble() : 0.0).toStringAsFixed(2)} €',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: context.textPrimary,
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isAccepting ? null : _acceptReservation,
                      icon: _isAccepting
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.surface,
                              ),
                            )
                          : const Icon(Icons.check_circle, size: 18),
                      label: Text(_isAccepting ? 'En cours...' : 'Accepter'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: context.success,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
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

// ─── Onglet 2 : Mes Réservations ─────────────────────────

class _MyReservationsTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: DatabaseService().getMyAcceptedScheduledRides(user.uid),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
            child: CircularProgressIndicator(color: context.primary),
          );
        }
        final rides = snapshot.data ?? [];
        if (rides.isEmpty) {
          return _buildEmptyState(
            context,
            Icons.event_busy,
            'Aucune réservation acceptée',
            'Acceptez une réservation depuis\nl\'onglet "Disponibles"',
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rides.length,
          itemBuilder: (context, index) {
            return _MyReservationCard(ride: rides[index]);
          },
        );
      },
    );
  }
}

class _MyReservationCard extends StatefulWidget {
  final Map<String, dynamic> ride;
  const _MyReservationCard({required this.ride});

  @override
  State<_MyReservationCard> createState() => _MyReservationCardState();
}

class _MyReservationCardState extends State<_MyReservationCard> {
  Timer? _timer;
  String _countdown = '';

  @override
  void initState() {
    super.initState();
    _updateCountdown();
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _updateCountdown(),
    );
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
      setState(() => _countdown = 'Heure dépassée');
      return;
    }

    if (difference.inHours < 24) {
      final hours = difference.inHours;
      final minutes = difference.inMinutes % 60;
      setState(() {
        if (hours > 0) {
          _countdown =
              'Dans ${hours}h ${minutes.toString().padLeft(2, '0')}min';
        } else {
          _countdown = 'Dans ${minutes}min';
        }
      });
    } else {
      final days = difference.inDays;
      setState(() => _countdown = 'Dans $days jour${days > 1 ? 's' : ''}');
    }
  }

  Future<void> _releaseReservation() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Se désister ?',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Cette réservation sera de nouveau disponible pour les autres chauffeurs.',
          style: TextStyle(color: context.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Annuler',
              style: TextStyle(color: context.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Oui, me désister',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseService().releaseScheduledRide(widget.ride['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Réservation libérée'),
            backgroundColor: context.info,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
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
    final price = (ride['estimatedPrice'] ?? ride['price'] ?? 0.0);
    final vehicle = ride['vehicleType'] ?? '';
    final clientName = ride['clientName'] ?? 'Client';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.success.withAlpha(60)),
        boxShadow: [
          BoxShadow(
            color: context.success.withAlpha(context.isDark ? 30 : 10),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête : date + statut "Acceptée"
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: context.success.withAlpha(context.isDark ? 30 : 10),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusLg),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_month, size: 18, color: context.success),
                const SizedBox(width: 8),
                Text(
                  scheduledAt != null
                      ? DateFormat('EEE d MMM', 'fr_FR').format(scheduledAt)
                      : '—',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.success,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.success.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.success.withAlpha(100)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        size: 12,
                        color: context.success,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Acceptée',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: context.success,
                        ),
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
                // Heure + Compte à rebours
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      scheduledAt != null
                          ? DateFormat('HH:mm').format(scheduledAt)
                          : '—',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: context.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: context.bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: context.divider),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.timer,
                            size: 14,
                            color: context.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _countdown,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Client
                Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: context.primary.withAlpha(20),
                      child: Icon(
                        Icons.person,
                        size: 16,
                        color: context.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      clientName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: context.bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        vehicle,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: context.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Trajet
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Icon(Icons.trip_origin, size: 14, color: context.info),
                        Container(height: 20, width: 2, color: context.divider),
                        Icon(
                          Icons.location_on,
                          size: 14,
                          color: context.primary,
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pickup,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            dropoff,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Prix + Bouton Se désister
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${(price is num ? price.toDouble() : 0.0).toStringAsFixed(2)} €',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: context.textPrimary,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _releaseReservation,
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text('Se désister'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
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

// ─── Empty State commun ─────────────────────────

Widget _buildEmptyState(
  BuildContext context,
  IconData icon,
  String title,
  String subtitle,
) {
  return Center(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 64, color: context.divider),
        const SizedBox(height: 16),
        Text(
          title,
          style: TextStyle(fontSize: 16, color: context.textSecondary),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 13,
            color: context.textSecondary.withAlpha(150),
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
