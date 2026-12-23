import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../utils/address_utils.dart';

class IncomingRideSheet extends StatefulWidget {
  final Map<String, dynamic> rideData;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const IncomingRideSheet({
    super.key,
    required this.rideData,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  State<IncomingRideSheet> createState() => _IncomingRideSheetState();
}

class _IncomingRideSheetState extends State<IncomingRideSheet>
    with SingleTickerProviderStateMixin {
  late AnimationController _timerController;

  // Address formatting is now handled by AddressUtils

  @override
  void initState() {
    super.initState();
    // 15 seconds timer
    _timerController =
        AnimationController(vsync: this, duration: const Duration(seconds: 15))
          ..addListener(() {
            setState(() {});
          })
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              // Timer finished, decline automatically
              widget.onDecline();
            }
          });

    _timerController.forward();
    // Vibration forte à l'apparition d'une course
    HapticFeedback.heavyImpact();
  }

  @override
  void dispose() {
    _timerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remainingSeconds = (15 * (1 - _timerController.value)).ceil();

    return GlassContainer(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).padding.bottom + 24,
      ),
      borderRadius: AppTheme.radiusXl,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: context.divider,
                    child: Icon(
                      Icons.person,
                      color: context.textSecondary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            widget.rideData['clientName'] ?? 'Client',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: context.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: context.primary.withAlpha(40),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: context.primary.withAlpha(100),
                              ),
                            ),
                            child: Text(
                              (widget.rideData['vehicleType'] ?? 'ÉCO')
                                  .toString()
                                  .toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: context.primary,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Icon(Icons.star, color: context.primary, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            (widget.rideData['clientRatingDisplay'] as num?)
                                    ?.toStringAsFixed(1) ??
                                '5.0',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              Positioned(
                right: 0,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onDecline();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: context.divider.withAlpha(100),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close,
                      color: context.textSecondary,
                      size: 16,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Details Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildDetail(
                Icons.directions_car,
                'Approche',
                '1 min',
              ), // Hardcoded pour le moment
              Container(width: 1, height: 40, color: context.divider),
              _buildDetail(
                Icons.schedule,
                'Trajet',
                widget.rideData['durationText'] ?? '18 min',
              ),
              Container(width: 1, height: 40, color: context.divider),
              _buildDetail(
                Icons.euro,
                'Prix NET',
                "${(widget.rideData['price'] ?? 15.50).toStringAsFixed(2)} €",
                isHighlighted: true,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Addresses
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.bg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.trip_origin, color: context.online, size: 16),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AddressUtils.formatAddress(
                              widget.rideData['pickup']?['address'] ??
                                  widget.rideData['pickupAddress'],
                            ),
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Prise en charge',
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Container(
                  margin: const EdgeInsets.only(left: 7, top: 4, bottom: 4),
                  height: 16,
                  width: 2,
                  color: context.divider,
                ),
                Row(
                  children: [
                    Icon(Icons.place, color: context.primary, size: 16),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AddressUtils.formatAddress(
                              widget.rideData['destination']?['address'] ??
                                  widget.rideData['dropoff']?['address'] ??
                                  widget.rideData['destinationAddress'],
                            ),
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Destination (${widget.rideData['distanceKm'] != null ? '${(widget.rideData['distanceKm'] as num).toStringAsFixed(1)} km' : 'Inconnu'})",
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Accept Button with Circular Progress
          GestureDetector(
            onTap: () {
              HapticFeedback.heavyImpact();
              widget.onAccept();
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 120,
                  height: 120,
                  child: CircularProgressIndicator(
                    value: 1 - _timerController.value,
                    strokeWidth: 8,
                    backgroundColor: context.divider,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      remainingSeconds > 5 ? context.online : context.offline,
                    ),
                  ),
                ),
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [context.online.withAlpha(200), context.online],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: context.online.withAlpha(100),
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'ACCEPTER',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$remainingSeconds',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 24,
                          ),
                        ),
                      ],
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

  Widget _buildDetail(
    IconData icon,
    String label,
    String value, {
    bool isHighlighted = false,
  }) {
    return Column(
      children: [
        Icon(
          icon,
          color: isHighlighted ? context.primary : context.textSecondary,
          size: 20,
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            color: isHighlighted ? context.primary : context.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
