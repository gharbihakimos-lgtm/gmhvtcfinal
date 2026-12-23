import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:math' as math;
import '../theme/app_theme.dart';
import '../services/database_service.dart';

class RatingDialog extends StatefulWidget {
  final String rideId;
  final String role; // 'client' or 'driver'
  final VoidCallback onSubmitted;

  const RatingDialog({
    super.key,
    required this.rideId,
    required this.role,
    required this.onSubmitted,
  });

  @override
  State<RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<RatingDialog> {
  int _rating = 5;
  final TextEditingController _feedbackController = TextEditingController();
  final List<String> _selectedTags = [];
  bool _isSubmitting = false;

  // Premium tip variables
  double _selectedTip = 0.0;
  bool _isCustomTipSelected = false;
  double _customTipAmount = 0.0;

  List<String> get _tags {
    if (widget.role == 'client') {
      return ['Conduite', 'Propreté', 'Retard', 'Comportement', 'Itinéraire'];
    } else {
      return [
        'Retard',
        'Comportement',
        'Lieu incorrect',
        'Passager supplémentaire'
      ];
    }
  }

  void _showCelebration(BuildContext context) {
    final overlayState = Overlay.of(context);
    late OverlayEntry overlayEntry;
    overlayEntry = OverlayEntry(
      builder: (context) => GoldenStarsRainOverlay(
        onFinished: () {
          overlayEntry.remove();
        },
      ),
    );
    overlayState.insert(overlayEntry);
  }

  void _submitRating() async {
    if (_rating == 0) return;

    setState(() => _isSubmitting = true);
    HapticFeedback.mediumImpact();

    String finalFeedback = _feedbackController.text.trim();
    if (_rating < 5 && _selectedTags.isNotEmpty) {
      final tagsStr = _selectedTags.map((t) => '[$t]').join(' ');
      finalFeedback =
          finalFeedback.isEmpty ? tagsStr : '$tagsStr - $finalFeedback';
    }

    try {
      // 1. Submit rating to DatabaseService
      await DatabaseService().submitRating(
        widget.rideId,
        _rating,
        finalFeedback,
        widget.role,
      );

      // 2. Client role Tip handling
      if (widget.role == 'client' && _selectedTip > 0) {
        // Fetch ride details to find driverId
        final rideDoc = await FirebaseFirestore.instance
            .collection('rides')
            .doc(widget.rideId)
            .get();
        if (rideDoc.exists && rideDoc.data() != null) {
          final driverId = rideDoc.data()!['driverId'] as String?;
          if (driverId != null && driverId.isNotEmpty) {
            // Note: Le pourboire sera facturé sur le moyen de paiement direct du client
            // Send notification message to the driver collection
            final notificationData = {
              'title': 'Nouveau pourboire ! 🎉',
              'message': 'Un passager vous a laissé un pourboire de ${_selectedTip.toStringAsFixed(2)} € !',
              'amount': _selectedTip,
              'type': 'tip',
              'rideId': widget.rideId,
              'read': false,
              'createdAt': FieldValue.serverTimestamp(),
            };

            await FirebaseFirestore.instance
                .collection('drivers')
                .doc(driverId)
                .collection('notifications')
                .add(notificationData);

            await FirebaseFirestore.instance
                .collection('drivers')
                .doc(driverId)
                .collection('messages')
                .add(notificationData);
          }
        }

        // Update the ride document with the tip amount
        await FirebaseFirestore.instance.collection('rides').doc(widget.rideId).update({
          'tipAmount': _selectedTip,
          'tipThanked': false,
        });

        // Trigger celebratory golden stars rain overlay
        if (mounted) {
          _showCelebration(context);
        }
        // Wait for 2 seconds celebration overlay
        await Future.delayed(const Duration(seconds: 2));
      }
    } catch (e) {
      debugPrint('Error submitting rating and tip: $e');
    }

    if (mounted) {
      widget.onSubmitted();
    }
  }

  Widget _buildTipOption(String label, double amount) {
    final isSelected = amount == -1.0 ? _isCustomTipSelected : (!_isCustomTipSelected && _selectedTip == amount);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            if (amount == -1.0) {
              _isCustomTipSelected = true;
              _selectedTip = _customTipAmount;
            } else {
              _isCustomTipSelected = false;
              _selectedTip = amount;
            }
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected ? context.primary : context.bg,
            border: Border.all(
              color: isSelected ? context.primary : context.divider,
              width: 2,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: context.primary.withAlpha(100),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    )
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : context.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusXl)),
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
          const SizedBox(height: 24),

          Text(
            widget.role == 'client'
                ? 'Comment s\'est passée la course ?'
                : 'Comment s\'est passé le trajet avec le client ?',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: context.textPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),

          // Star Rating
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (index) {
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _rating = index + 1);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    index < _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: index < _rating ? Colors.amber : context.divider,
                    size: 48,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 24),

          // Interactive Tip Selection Bar for clients only
          if (widget.role == 'client') ...[
            Text(
              'Ajouter un pourboire pour le chauffeur ?',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildTipOption('Aucun', 0.0),
                  _buildTipOption('1 €', 1.0),
                  _buildTipOption('2 €', 2.0),
                  _buildTipOption('5 €', 5.0),
                  _buildTipOption('Autre', -1.0),
                ],
              ),
            ),
            if (_isCustomTipSelected) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: 140,
                child: TextField(
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    hintText: 'Montant',
                    hintStyle: TextStyle(color: context.textSecondary.withAlpha(120)),
                    suffixText: '€',
                    suffixStyle: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold),
                    filled: true,
                    fillColor: context.bg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: context.primary, width: 1.5),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: context.primary, width: 2),
                    ),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _customTipAmount = double.tryParse(val) ?? 0.0;
                      _selectedTip = _customTipAmount;
                    });
                  },
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],

          // Feedback Section if rating < 5
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            child: (_rating > 0 && _rating < 5)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Qu\'est-ce qui pourrait être amélioré ?',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _tags.map((tag) {
                          final isSelected = _selectedTags.contains(tag);
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                if (isSelected) {
                                  _selectedTags.remove(tag);
                                } else {
                                  _selectedTags.add(tag);
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(
                                color:
                                    isSelected ? context.primary : context.bg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isSelected
                                      ? context.primary
                                      : context.divider,
                                ),
                              ),
                              child: Text(
                                tag,
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : context.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _feedbackController,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Dites-nous en plus (facultatif)',
                          hintStyle: TextStyle(color: context.textSecondary),
                          filled: true,
                          fillColor: context.bg,
                          border: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusMd),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.all(16),
                        ),
                        maxLines: 3,
                      ),
                      const SizedBox(height: 24),
                    ],
                  )
                : const SizedBox.shrink(),
          ),

          // Submit Button
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              onPressed: _rating > 0 && !_isSubmitting ? _submitRating : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: context.primary,
                disabledBackgroundColor: context.divider,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2),
                    )
                  : Text(
                      'ENVOYER',
                      style: TextStyle(
                        color: context.isDark ? Colors.black : Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          // Skip button
          TextButton(
            onPressed: widget.onSubmitted,
            child: Text(
              'Ignorer',
              style: TextStyle(color: context.textSecondary, fontSize: 16),
            ),
          ),
        ],
      ),
    ));
  }
}

// Fullscreen celebratory golden stars rain overlay
class GoldenStarsRainOverlay extends StatefulWidget {
  final VoidCallback onFinished;

  const GoldenStarsRainOverlay({super.key, required this.onFinished});

  @override
  State<GoldenStarsRainOverlay> createState() => _GoldenStarsRainOverlayState();
}

class _GoldenStarsRainOverlayState extends State<GoldenStarsRainOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final List<_StarParticle> _particles = [];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );

    final random = math.Random();
    for (int i = 0; i < 40; i++) {
      _particles.add(_StarParticle(
        xPercent: random.nextDouble(),
        yStartPercent: -0.2 - random.nextDouble() * 0.4,
        speed: 1.0 + random.nextDouble() * 1.0,
        size: 16.0 + random.nextDouble() * 24.0,
        rotationSpeed: (random.nextDouble() - 0.5) * 4 * math.pi,
        opacity: 0.6 + random.nextDouble() * 0.4,
      ));
    }

    _controller.forward();
    _controller.addListener(() {
      setState(() {});
    });

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onFinished();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: _particles.map((p) {
          final progress = _controller.value;
          final currentY = p.yStartPercent + (progress * p.speed);

          final screenWidth = MediaQuery.of(context).size.width;
          final screenHeight = MediaQuery.of(context).size.height;

          final x = p.xPercent * screenWidth;
          final y = currentY * screenHeight;
          final opacity = (1.0 - progress).clamp(0.0, 1.0);

          return Positioned(
            left: x,
            top: y,
            child: Opacity(
              opacity: opacity * p.opacity,
              child: Transform.rotate(
                angle: progress * p.rotationSpeed,
                child: Icon(
                  Icons.star_rounded,
                  color: Colors.amber,
                  size: p.size,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _StarParticle {
  final double xPercent;
  final double yStartPercent;
  final double speed;
  final double size;
  final double rotationSpeed;
  final double opacity;

  _StarParticle({
    required this.xPercent,
    required this.yStartPercent,
    required this.speed,
    required this.size,
    required this.rotationSpeed,
    required this.opacity,
  });
}
