import 'package:flutter/material.dart';
import 'package:slide_to_act/slide_to_act.dart';
import '../theme/app_theme.dart';
import '../services/pricing_service.dart';
import '../services/database_service.dart';
import 'premium_card.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_animate/flutter_animate.dart';

enum RideState {
  idle,
  searching,
  driverArriving,
  driverArrived,
  inTransit,
  completed
}

class ActiveRideBottomSheet extends StatefulWidget {
  final RideState state;
  final VehicleOption vehicle;
  final double progress; // 0.0 to 1.0
  final VoidCallback onCancel;
  final VoidCallback? onChat;
  final VoidCallback? onCall;
  final VoidCallback? onProfileTap;
  final String? driverName;
  final double? driverRating;
  final String? driverId;
  final String? otpCode;
  final bool isGroupCard;
  final bool hasUnreadMessages;
  final bool driverIsFinishingRide;
  final String? destinationAddress;
  final VoidCallback? onEditDestination;

  const ActiveRideBottomSheet({
    super.key,
    required this.state,
    required this.vehicle,
    required this.progress,
    required this.onCancel,
    this.onChat,
    this.onCall,
    this.onProfileTap,
    this.driverName,
    this.driverRating,
    this.driverId,
    this.otpCode,
    this.isGroupCard = false,
    this.hasUnreadMessages = false,
    this.driverIsFinishingRide = false,
    this.destinationAddress,
    this.onEditDestination,
  });

  @override
  State<ActiveRideBottomSheet> createState() => _ActiveRideBottomSheetState();
}

class _ActiveRideBottomSheetState extends State<ActiveRideBottomSheet> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final progress = widget.progress;
    final vehicle = widget.vehicle;
    final driverRating = widget.driverRating;

    final bottomPadding = MediaQuery.of(context).padding.bottom > 0
        ? MediaQuery.of(context).padding.bottom
        : 20.0;

    String statusText = '';
    String timeText = '';

    final dName = widget.driverName ?? 'Jean-Marc';

    if (state == RideState.driverArriving && widget.driverIsFinishingRide) {
      statusText = '$dName termine sa course en cours';
      timeText = 'À suivre';
    } else if (state == RideState.driverArriving) {
      statusText = '$dName est en route';
      final remainingSeconds = ((1 - progress) * 15).ceil();
      timeText = '$remainingSeconds min';
    } else if (state == RideState.driverArrived) {
      statusText = 'Le chauffeur vous attend !';
      timeText = 'Maintenant';
    } else if (state == RideState.inTransit) {
      statusText = 'En direction de la destination';
      final remainingSeconds = ((1 - progress) * 20).ceil();
      timeText = '$remainingSeconds min';
    } else if (state == RideState.completed) {
      statusText = 'Vous êtes arrivé !';
      timeText = '0 min';
    }

    return GestureDetector(
      onVerticalDragUpdate: widget.isGroupCard ? null : (details) {
        if (details.delta.dy < -5 && !_isExpanded) {
          setState(() => _isExpanded = true);
        } else if (details.delta.dy > 5 && _isExpanded) {
          setState(() => _isExpanded = false);
        }
      },
      child: GlassContainer(
        border: true,
        borderRadius: AppTheme.radiusXl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            if (!widget.isGroupCard) ...[
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
            ] else ...[
              const SizedBox(height: 24),
            ],

            // Header: Status and Time
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: context.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      timeText,
                      style: TextStyle(
                        color: context.bg,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (widget.otpCode != null && (state == RideState.driverArriving || state == RideState.driverArrived || state == RideState.searching))
              Padding(
                padding: const EdgeInsets.only(top: 16.0),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, color: Colors.amber, size: 20),
                      const SizedBox(width: 10),
                      Text(
                        'Code PIN : ',
                        style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        widget.otpCode!,
                        style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.w900, fontSize: 24, letterSpacing: 2.0),
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 16),

            // Progress Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: context.divider,
                  valueColor: AlwaysStoppedAnimation<Color>(context.primary),
                ),
              ),
            ),

            if (widget.destinationAddress != null &&
                widget.destinationAddress!.trim().isNotEmpty &&
                state != RideState.completed) ...[
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: context.bg.withAlpha(120),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.divider),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.flag_rounded, color: context.primary, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Destination',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: context.textSecondary,
                              ),
                            ),
                            Text(
                              widget.destinationAddress!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: context.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.onEditDestination != null)
                        IconButton(
                          tooltip: 'Modifier la destination',
                          onPressed: widget.onEditDestination,
                          icon: Icon(
                            Icons.edit_rounded,
                            color: context.primary,
                            size: 20,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 24),
            Divider(height: 1, color: context.divider),
            const SizedBox(height: 20),            // Driver Info
            GestureDetector(
              onTap: () {
                if (widget.driverId != null) {
                  _showDriverProfileSheet(context, widget.driverId!);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: PremiumCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      // Driver Avatar
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: context.divider,
                            child: Icon(Icons.person,
                                color: context.textSecondary, size: 32),
                          ),
                          Positioned(
                            bottom: -4,
                            right: -4,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: context.surface,
                                shape: BoxShape.circle,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.success,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.star,
                                        color: Colors.white, size: 10),
                                    const SizedBox(width: 2),
                                    Text((driverRating ?? 4.9).toStringAsFixed(1),
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 16),
 
                      // Vehicle Info
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.driverName ?? 'Jean-Marc',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: context.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Consulter le profil complet',
                              style: TextStyle(
                                color: context.primary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
 
                      // Vehicle Type Icon
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: context.primary.withAlpha(20),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(vehicle.icon, color: context.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Chat & Call buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: widget.onChat,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: context.primary.withAlpha(15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.primary.withAlpha(40)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(Icons.chat_bubble_outline, color: context.primary, size: 20),
                                if (widget.hasUnreadMessages)
                                  Positioned(
                                    top: -2,
                                    right: -2,
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Message',
                              style: TextStyle(
                                color: context.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: widget.onCall,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withAlpha(15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.success.withAlpha(40)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.phone, color: AppTheme.success, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              'Appeler',
                              style: TextStyle(
                                color: AppTheme.success,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final RenderBox? box = context.findRenderObject() as RenderBox?;
                          final String shareText = 'Je suis en route en VTC. Mon chauffeur est ${widget.driverName ?? "en route"}. Arrivée estimée dans $timeText. - Envoyé depuis GMH VTC';
                          
                          await SharePlus.instance.share(
                            ShareParams(
                              text: shareText,
                              subject: 'Suivi de ma course GMH VTC',
                              sharePositionOrigin: box != null ? box.localToGlobal(Offset.zero) & box.size : null,
                            ),
                          );
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur de partage: $e')));
                          }
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(color: Colors.blueAccent.withAlpha(40)),
                        backgroundColor: Colors.blueAccent.withAlpha(15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.share, color: Colors.blueAccent, size: 20),
                      label: const Text(
                        'Partager',
                        style: TextStyle(
                          color: Colors.blueAccent,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Cancel button (only when arriving or arrived)
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              child: (state == RideState.driverArriving ||
                          state == RideState.driverArrived) &&
                      _isExpanded
                  ? Padding(
                      padding:
                          EdgeInsets.fromLTRB(24, 0, 24, bottomPadding + 10),
                      child: SlideAction(
                        outerColor: Colors.red.withAlpha(20),
                        innerColor: Colors.red,
                        sliderButtonIcon:
                            const Icon(Icons.close, color: Colors.white),
                        text: 'Glisser pour annuler',
                        textStyle: const TextStyle(
                          color: Colors.red,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        elevation: 0,
                        borderRadius: AppTheme.radiusMd,
                        onSubmit: () {
                          widget.onCancel();
                          return Future.value(null);
                        },
                      ),
                    )
                  : SizedBox(
                      height: bottomPadding + 10, width: double.infinity),
            ),
          ],
        ),
      ),
    ).animate().slideY(begin: 0.2, end: 0, duration: 400.ms, curve: Curves.easeOutCubic);
  }

  void _showDriverProfileSheet(BuildContext context, String driverId) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StreamBuilder<DocumentSnapshot>(
          stream: DatabaseService().getDriverProfileStream(driverId),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Container(
                height: 350,
                decoration: BoxDecoration(
                  color: context.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                ),
                child: Center(child: CircularProgressIndicator(color: context.primary)),
              );
            }

            final data = snapshot.data?.data() as Map<String, dynamic>?;
            
            // Sensible defaults
            final firstName = data?['firstName'] ?? widget.driverName ?? 'Chauffeur';
            final lastName = data?['lastName'] ?? '';
            final bio = data?['bio'] ?? 'Chauffeur professionnel engagé dans la communauté GMH.';
            final languages = (data?['languages'] as List<dynamic>?)?.map((s) => s.toString()).toList() ?? ['Français', 'Anglais'];
            final workingZone = (data?['workingZone'] as List<dynamic>?)?.map((s) => s.toString()).toList() ?? ['Rennes'];
            final seniority = data?['seniority'] ?? '1 an';
            final vehicleType = data?['vehicle'] ?? 'Berline';
            final bannerPreset = data?['bannerPreset'] ?? 'Bleu Minuit';
            final rating = (data?['rating'] as num?)?.toDouble() ?? widget.driverRating ?? 4.9;

            LinearGradient bannerGradient;
            switch (bannerPreset) {
              case 'Or Couchant':
                bannerGradient = const LinearGradient(colors: [Colors.orangeAccent, Colors.redAccent]);
                break;
              case 'Vert Émeraude':
                bannerGradient = const LinearGradient(colors: [Colors.green, Colors.teal]);
                break;
              case 'Carbone':
                bannerGradient = const LinearGradient(colors: [Color(0xFF232526), Color(0xFF414345)]);
                break;
              case 'Bleu Minuit':
              default:
                bannerGradient = const LinearGradient(colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)]);
                break;
            }

            return Container(
              decoration: BoxDecoration(
                color: context.bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(50),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // BANNER HEADER
                    Container(
                      height: 180,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: bannerGradient,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            top: 16,
                            right: 16,
                            child: IconButton(
                              icon: const Icon(Icons.close, color: Colors.white, size: 28),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 3),
                                ),
                                child: const CircleAvatar(
                                  radius: 36,
                                  backgroundColor: Colors.white,
                                  child: Icon(Icons.person, size: 44, color: Colors.blueGrey),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '$firstName $lastName'.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 18,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // CORE STATS (RATING & SENIORITY & VEHICLE)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildProfileStat(context, Icons.star, Colors.amber, rating.toStringAsFixed(1), 'Note étoiles'),
                              _buildProfileStat(context, Icons.history, Colors.blueAccent, seniority, 'Ancienneté'),
                              _buildProfileStat(context, Icons.directions_car, Colors.teal, vehicleType, 'Gamme'),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // BIO
                          Text('BIOGRAPHIE', style: TextStyle(color: context.textSecondary, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: context.surface,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(color: context.divider.withAlpha(20)),
                            ),
                            child: Text(
                              bio,
                              style: TextStyle(color: context.textPrimary, fontSize: 13, height: 1.5, fontStyle: FontStyle.italic),
                            ),
                          ),
                          const SizedBox(height: 24),

                          // LANGUAGES
                          Text('LANGUES PARLÉES', style: TextStyle(color: context.textSecondary, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: languages.map((lang) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: context.primary.withAlpha(15),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: context.primary.withAlpha(30)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.translate, color: context.primary, size: 14),
                                    const SizedBox(width: 6),
                                    Text(lang, style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 12)),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 24),

                          // WORKING ZONE
                          Text('ZONES DE SERVICE', style: TextStyle(color: context.textSecondary, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: workingZone.map((zone) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.blueAccent.withAlpha(15),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.blueAccent.withAlpha(30)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.map_outlined, color: Colors.blueAccent, size: 14),
                                    const SizedBox(width: 6),
                                    Text(zone, style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 12)),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 40),
                        ],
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

  Widget _buildProfileStat(BuildContext context, IconData icon, Color color, String value, String label) {
    return Container(
      width: (MediaQuery.of(context).size.width - 70) / 3,
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: context.divider.withAlpha(20)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(color: context.textSecondary, fontSize: 11)),
        ],
      ),
    );
  }
}

