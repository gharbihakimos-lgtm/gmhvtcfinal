import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class ReceiptBottomSheet extends StatelessWidget {
  final double basePrice;
  final double waitTimeFee;
  final double finalPrice;
  final String distanceText;
  final String durationText;
  final int waitTimeSeconds;
  final VoidCallback onContinue;

  const ReceiptBottomSheet({
    Key? key,
    required this.basePrice,
    required this.waitTimeFee,
    required this.finalPrice,
    required this.distanceText,
    required this.durationText,
    required this.waitTimeSeconds,
    required this.onContinue,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTheme.radiusXl)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(50),
            blurRadius: 30,
            offset: const Offset(0, -10),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: bottomPadding + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête
          Center(
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: context.success.withAlpha(30),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle, color: context.success, size: 28),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Course terminée',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 32),

          // Récapitulatif
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.bg,
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              border: Border.all(color: context.divider),
            ),
            child: Column(
              children: [
                _buildRow(context, 'Distance', distanceText),
                const SizedBox(height: 12),
                _buildRow(context, 'Durée estimée', durationText),
                if (waitTimeSeconds > 0) ...[
                  const SizedBox(height: 12),
                  _buildRow(context, 'Temps d\'attente', '${(waitTimeSeconds / 60).floor()} min ${waitTimeSeconds % 60} s'),
                ],
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Divider(height: 1),
                ),
                _buildRow(context, 'Prix de base', '${basePrice.toStringAsFixed(2)} €'),
                if (waitTimeFee > 0) ...[
                  const SizedBox(height: 12),
                  _buildRow(context, 'Frais d\'attente', '+${waitTimeFee.toStringAsFixed(2)} €', valueColor: context.warning),
                ],
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total',
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${finalPrice.toStringAsFixed(2)} €',
                      style: TextStyle(
                        color: context.primary,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          const SizedBox(height: 32),

          // Bouton Continuer
          ElevatedButton(
            onPressed: onContinue,
            style: ElevatedButton.styleFrom(
              backgroundColor: context.primary,
              foregroundColor: context.surface,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Continuer',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? context.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
