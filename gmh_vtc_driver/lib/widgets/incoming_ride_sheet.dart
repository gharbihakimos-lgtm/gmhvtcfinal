import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../utils/address_utils.dart';

class IncomingRideSheet extends StatefulWidget {
  final Map<String, dynamic> rideData;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final bool isAccepting;

  const IncomingRideSheet({
    super.key,
    required this.rideData,
    required this.onAccept,
    required this.onDecline,
    this.isAccepting = false,
  });

  @override
  State<IncomingRideSheet> createState() => _IncomingRideSheetState();
}

class _IncomingRideSheetState extends State<IncomingRideSheet>
    with SingleTickerProviderStateMixin {
  // Keep deadlines per rideId so a widget rebuild can never reset the 15s timer.
  static final Map<String, DateTime> _rideDeadlines = {};
  late AnimationController _timerController;
  bool _didDecline = false;
  bool _localAccepting = false;

  bool get _busyAccepting => _localAccepting || widget.isAccepting;

  @override
  void initState() {
    super.initState();
    const totalDuration = Duration(seconds: 15);
    final rideId = widget.rideData['id']?.toString() ?? '';
    final now = DateTime.now();
    final existingDeadline = rideId.isNotEmpty ? _rideDeadlines[rideId] : null;
    final deadline = (existingDeadline != null && existingDeadline.isAfter(now))
        ? existingDeadline
        : now.add(totalDuration);
    if (rideId.isNotEmpty) {
      _rideDeadlines[rideId] = deadline;
    }

    final remainingMs = deadline
        .difference(now)
        .inMilliseconds
        .clamp(0, totalDuration.inMilliseconds);
    final initialValue = 1.0 - (remainingMs / totalDuration.inMilliseconds);

    // Do NOT call setState() on every tick of the AnimationController;
    // the progress bar is isolated inside an AnimatedBuilder + RepaintBoundary
    // so the sheet never drops touch events or stalls the UI thread.
    _timerController =
        AnimationController(vsync: this, duration: totalDuration)
          ..value = initialValue
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed &&
                !_didDecline &&
                !_busyAccepting) {
              _didDecline = true;
              if (rideId.isNotEmpty) _rideDeadlines.remove(rideId);
              widget.onDecline();
            }
          });

    if (remainingMs <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_didDecline && !_busyAccepting && mounted) {
          _didDecline = true;
          if (rideId.isNotEmpty) _rideDeadlines.remove(rideId);
          widget.onDecline();
        }
      });
    } else {
      _timerController.forward(from: initialValue);
      // Vibration forte à l'apparition d'une nouvelle course seulement
      if (initialValue < 0.05) {
        HapticFeedback.heavyImpact();
      }
    }
  }

  @override
  void didUpdateWidget(covariant IncomingRideSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If parent finished an accept attempt with an error and kept the sheet open,
    // unlock the button and resume countdown cleanly.
    if (oldWidget.isAccepting && !widget.isAccepting && _localAccepting) {
      setState(() => _localAccepting = false);
      if (!_didDecline && _timerController.value < 1.0) {
        _timerController.forward();
      }
    }
  }

  void _handleAcceptTap() {
    if (_busyAccepting || _didDecline) return;
    HapticFeedback.heavyImpact();
    _timerController.stop();
    final rideId = widget.rideData['id']?.toString() ?? '';
    if (rideId.isNotEmpty) _rideDeadlines.remove(rideId);
    setState(() => _localAccepting = true);
    widget.onAccept();
  }

  @override
  void dispose() {
    _timerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final approachKm = (widget.rideData['approachDistanceKm'] as num?)
        ?.toDouble();
    final approachTime = widget.rideData['approachDurationText'] as String?;
    final approachLabel = approachKm == null
        ? '1 min'
        : '${widget.rideData['approachIsApproximate'] == true ? '≈' : ''}${approachKm.toStringAsFixed(1)} km${approachTime == null ? '' : ' · $approachTime'}';

    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).padding.bottom + 24,
      ),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusXl),
        ),
        border: Border(
          top: BorderSide(color: context.divider, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 140 : 45),
            blurRadius: 28,
            offset: const Offset(0, -8),
          ),
        ],
      ),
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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if ((((widget.rideData['surge'] ??
                                    widget.rideData['surgeMultiplier']) as num?)
                                ?.toDouble() ??
                            1.0) >
                        1.01) ...[
                      Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.blueAccent.withAlpha(35),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.blueAccent.withAlpha(140),
                          ),
                        ),
                        child: const Icon(
                          Icons.bolt_rounded,
                          color: Colors.blueAccent,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    GestureDetector(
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
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Details Row
          Builder(
            builder: (context) {
              final rawPrice =
                  ((widget.rideData['price'] ?? 15.50) as num).toDouble();
              final rawBasePrice =
                  (widget.rideData['basePrice'] as num?)?.toDouble();
              final hasPromo =
                  ((widget.rideData['promoDiscount'] as num?)?.toDouble() ??
                      0.0) >
                  0.0;
              final grossPrice =
                  (hasPromo && rawBasePrice != null && rawBasePrice >= rawPrice)
                  ? rawBasePrice
                  : rawPrice;
              final commissionPct =
                  ((widget.rideData['commissionPct'] ?? 15) as num).toDouble();
              double computedNet =
                  grossPrice * (1 - (commissionPct / 100).clamp(0.0, 0.9));
              if (widget.rideData['groupId'] == null &&
                  grossPrice >= 9.0 &&
                  computedNet < 9.0) {
                computedNet = 9.0;
              }
              final netPrice =
                  (widget.rideData['driverPayout'] as num?)?.toDouble() ??
                  computedNet;
              final distanceKm =
                  (widget.rideData['distanceKm'] as num?)?.toDouble();
              final paymentMethod =
                  (widget.rideData['paymentMethod'] ?? 'Carte bancaire')
                      .toString();
              final isCash = paymentMethod.toLowerCase().contains('esp');

              return Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${netPrice.toStringAsFixed(2)} €',
                        style: TextStyle(
                          color: context.primary,
                          fontSize: 38,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isCash
                              ? Colors.green.withAlpha(35)
                              : Colors.blueAccent.withAlpha(35),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isCash ? 'ESPÈCES' : 'CARTE',
                          style: TextStyle(
                            color: isCash ? Colors.green : Colors.blueAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (distanceKm != null && distanceKm > 0)
                    Text(
                      'Estimation de ${(netPrice / distanceKm).toStringAsFixed(2).replaceAll('.', ',')}€/Km',
                      style: const TextStyle(
                        color: Colors.blueAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildDetail(
                        Icons.directions_car,
                        'Approche',
                        approachLabel,
                      ),
                      Container(width: 1, height: 36, color: context.divider),
                      _buildDetail(
                        Icons.route,
                        'Course',
                        distanceKm != null
                            ? '${distanceKm.toStringAsFixed(1)} km'
                            : (widget.rideData['durationText'] ?? '—'),
                      ),
                      Container(width: 1, height: 36, color: context.divider),
                      _buildDetail(
                        Icons.schedule,
                        'Durée',
                        widget.rideData['durationText'] ??
                            (widget.rideData['durationMins'] != null
                                ? '${widget.rideData['durationMins']} min'
                                : '—'),
                      ),
                    ],
                  ),
                ],
              );
            },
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

          if (widget.rideData['approachFromAddress'] is String) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.info.withAlpha(14),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(color: context.info.withAlpha(45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.alt_route, color: context.info, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Proposition depuis votre destination actuelle',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.rideData['approachFromAddress'] as String,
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
            ),
            const SizedBox(height: 18),
          ],

          // Accept Button with Integrated Full-Width Progress Bar (Uber-style)
          RepaintBoundary(
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _busyAccepting ? null : _handleAcceptTap,
                splashColor: Colors.white24,
                highlightColor: Colors.white12,
                child: AnimatedBuilder(
                  animation: _timerController,
                  builder: (context, _) {
                    final remainingSeconds =
                        (15 * (1 - _timerController.value)).ceil().clamp(0, 15);
                    final fillColor = _busyAccepting
                        ? context.online
                        : (remainingSeconds > 5
                              ? context.online
                              : context.offline);
                    return Container(
                      width: double.infinity,
                      height: 60,
                      color: context.divider.withAlpha(120),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: _busyAccepting
                                  ? 1.0
                                  : (1 - _timerController.value).clamp(0.0, 1.0),
                              heightFactor: 1.0,
                              child: Container(color: fillColor),
                            ),
                          ),
                          Center(
                            child: _busyAccepting
                                ? const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Text(
                                        'ACCEPTATION...',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 16,
                                          letterSpacing: 1.1,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Text(
                                        'ACCEPTER',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 17,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withAlpha(65),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${remainingSeconds}s',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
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
