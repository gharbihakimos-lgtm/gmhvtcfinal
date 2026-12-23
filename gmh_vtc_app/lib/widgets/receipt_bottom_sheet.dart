import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class ReceiptBottomSheet extends StatefulWidget {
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
  State<ReceiptBottomSheet> createState() => _ReceiptBottomSheetState();
}

class _ReceiptBottomSheetState extends State<ReceiptBottomSheet> {
  double _tip = 1.0; // Quick action starts at 1€
  bool _showTipSection = true;

  Widget _buildTipCard() {
    if (!_showTipSection) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.primary.withAlpha(15),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.primary.withAlpha(40)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.volunteer_activism, color: context.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Laisser un pourboire ?',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  // Minus button
                  IconButton(
                    icon: Icon(Icons.remove_circle_outline, color: context.primary, size: 22),
                    onPressed: () {
                      if (_tip > 1.0) {
                        setState(() => _tip -= 1.0);
                      }
                    },
                  ),
                  // Tip Amount
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: context.primary,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_tip.toInt()} €',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  // Plus button
                  IconButton(
                    icon: Icon(Icons.add_circle_outline, color: context.primary, size: 22),
                    onPressed: () {
                      setState(() => _tip += 1.0);
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          // "pas cette fois" button
          GestureDetector(
            onTap: () {
              setState(() {
                _tip = 0.0;
                _showTipSection = false;
              });
            },
            child: Text(
              'pas cette fois',
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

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
          const SizedBox(height: 24),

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
                _buildRow(context, 'Distance', widget.distanceText),
                const SizedBox(height: 12),
                _buildRow(context, 'Durée estimée', widget.durationText),
                if (widget.waitTimeSeconds > 0) ...[
                  const SizedBox(height: 12),
                  _buildRow(context, 'Temps d\'attente', '${(widget.waitTimeSeconds / 60).floor()} min ${widget.waitTimeSeconds % 60} s'),
                ],
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1),
                ),
                _buildRow(context, 'Prix de base', '${widget.basePrice.toStringAsFixed(2)} €'),
                if (widget.waitTimeFee > 0) ...[
                  const SizedBox(height: 12),
                  _buildRow(context, 'Frais d\'attente', '+${widget.waitTimeFee.toStringAsFixed(2)} €', valueColor: context.warning),
                ],
                if (_tip > 0.0) ...[
                  const SizedBox(height: 12),
                  _buildRow(context, 'Pourboire', '+${_tip.toStringAsFixed(2)} €', valueColor: context.primary),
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
                      '${(widget.finalPrice + _tip).toStringAsFixed(2)} €',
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
          
          // Tip section
          _buildTipCard(),

          const SizedBox(height: 24),

          // Bouton Continuer
          ElevatedButton(
            onPressed: widget.onContinue,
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
