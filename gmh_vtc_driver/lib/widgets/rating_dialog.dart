import 'package:flutter/material.dart';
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

  List<String> get _tags {
    if (widget.role == 'client') {
      return ['Conduite', 'Propreté', 'Retard', 'Comportement', 'Itinéraire'];
    } else {
      return ['Retard', 'Comportement', 'Politesse', 'Propreté'];
    }
  }

  void _submitRating() async {
    if (_rating == 0) return;

    setState(() => _isSubmitting = true);

    String finalFeedback = _feedbackController.text.trim();
    if (_rating < 5 && _selectedTags.isNotEmpty) {
      final tagsStr = _selectedTags.map((t) => '[$t]').join(' ');
      finalFeedback = finalFeedback.isEmpty
          ? tagsStr
          : '$tagsStr - $finalFeedback';
    }

    try {
      await DatabaseService().submitRating(
        widget.rideId,
        _rating,
        finalFeedback,
        widget.role,
      );
    } catch (e) {
      debugPrint('Error submitting rating: $e');
    }

    if (mounted) {
      widget.onSubmitted();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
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
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? context.primary
                                    : context.bg,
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
                                      ? context.surface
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
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusMd,
                            ),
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
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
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
    );
  }
}
