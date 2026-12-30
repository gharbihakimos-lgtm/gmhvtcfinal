import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';
import '../models/place.dart';
import '../models/route_info.dart';
import '../services/pricing_service.dart';
import 'premium_button.dart';
import 'premium_card.dart';

class RideBottomSheet extends StatelessWidget {
  final RouteInfo routeInfo;
  final Place departure;
  final Place destination;
  final VehicleOption selectedVehicle;
  final ValueChanged<VehicleOption> onVehicleSelected;
  final VoidCallback onCommanderPressed;
  final VoidCallback onSchedulePressed;
  final VoidCallback onCancel;
  final String? promoCode;
  final double promoDiscountPercent;
  final double promoDiscountFixed;
  final VoidCallback onPromoTap;
  final bool isSearching;
  final String paymentMethod;
  final VoidCallback onPaymentTap;

  const RideBottomSheet({
    super.key,
    required this.routeInfo,
    required this.departure,
    required this.destination,
    required this.selectedVehicle,
    required this.onVehicleSelected,
    required this.onCommanderPressed,
    required this.onSchedulePressed,
    required this.onCancel,
    this.promoCode,
    this.promoDiscountPercent = 0,
    this.promoDiscountFixed = 0,
    required this.onPromoTap,
    this.isSearching = false,
    required this.paymentMethod,
    required this.onPaymentTap,
  });

  @override
  Widget build(BuildContext context) {
    final basePrice = PricingService.calculatePrice(selectedVehicle, routeInfo);
    double finalPrice = basePrice;
    if (promoDiscountPercent > 0) {
      finalPrice = basePrice * (1 - promoDiscountPercent / 100);
    } else if (promoDiscountFixed > 0) {
      finalPrice = (basePrice - promoDiscountFixed).clamp(0, basePrice);
    }
    final price = finalPrice;
    // On s'assure d'avoir au moins 20 de padding en bas même sans safe area
    final bottomPadding = MediaQuery.of(context).padding.bottom > 0
        ? MediaQuery.of(context).padding.bottom
        : 20.0;

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppTheme.radiusXl)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.5 : 0.08),
            blurRadius: 30,
            offset: const Offset(0, -10),
          ),
        ],
        border: Border(
          top: BorderSide(color: context.divider, width: 0.5),
        ),
      ),
      child: isSearching ? _buildSearchingState(context, bottomPadding) : Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ═══ Drag handle & Close button ═══
          Stack(
            alignment: Alignment.center,
            children: [
              const SizedBox(
                width: double.infinity,
                height: 36,
              ),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Positioned(
                right: 16,
                child: GestureDetector(
                  onTap: onCancel,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: context.divider.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close,
                        size: 16, color: context.textSecondary),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // ═══ Route Summary ═══
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                // Dots connected by line
                Column(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppTheme.success,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.success.withValues(alpha: 0.3),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 1.5,
                      height: 24,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppTheme.success.withValues(alpha: 0.6),
                            context.primary.withValues(alpha: 0.6),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: context.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: context.primary.withValues(alpha: 0.3),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),

                // Addresses
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        departure.shortName,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        destination.shortName,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Distance + Time badges
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: context.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        routeInfo.formattedDistance,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.primary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '~${routeInfo.formattedDuration}',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          Divider(height: 1, indent: 20, endIndent: 20, color: context.divider),
          const SizedBox(height: 12),

          // ═══ Vehicle Selector (Vertical Comparator) ═══
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: PricingService.vehicleOptions.map((vehicle) {
                final isSelected = vehicle.id == selectedVehicle.id;
                final vehiclePrice = PricingService.calculatePrice(vehicle, routeInfo);
                
                String carModels = "";
                String capacities = "4 places";
                if (vehicle.id == 'eco') {
                  carModels = "Peugeot 308, Toyota Yaris ou similaire";
                  capacities = "4 places • Économique";
                } else if (vehicle.id == 'elec') {
                  carModels = "Véhicule 100% électrique";
                  capacities = "4 places • 100% Électrique";
                } else if (vehicle.id == 'confort') {
                  carModels = "Peugeot 508 Hybrid, Tesla Model 3";
                  capacities = "3 places • Confort Supérieur";
                } else if (vehicle.id == 'premium') {
                  carModels = "Mercedes Classe S, Audi A8, BMW Série 7";
                  capacities = "2 places • VIP Premium Exclusive";
                } else if (vehicle.id == 'van') {
                  carModels = "Mercedes Classe V, Volkswagen Caravelle";
                  capacities = "6 places • Bagages Volumineux";
                } else if (vehicle.id == 'group') {
                  carModels = "Flotte multi-véhicules";
                  capacities = "7+ places • Groupe";
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PremiumCard(
                    isSelected: isSelected,
                    onTap: () => onVehicleSelected(vehicle),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.primary.withValues(alpha: 0.1)
                                : context.divider.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            vehicle.icon,
                            color: isSelected
                                ? context.primary
                                : context.textPrimary,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    vehicle.name,
                                    style: TextStyle(
                                      color: context.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? context.primary.withValues(alpha: 0.1)
                                          : Colors.orange.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'Approche : ${vehicle.estimatedArrivalMin} min',
                                      style: TextStyle(
                                        color: isSelected ? context.primary : Colors.orange,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                carModels,
                                style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                capacities,
                                style: TextStyle(
                                  color: context.textSecondary.withValues(alpha: 0.6),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          PricingService.formatPrice(vehiclePrice),
                          style: TextStyle(
                            color: isSelected ? context.primary : context.textPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 8),

          // ═══ Promo Code Chip ═══
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: PremiumCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: onPromoTap,
              child: Row(
                children: [
                  Icon(
                    promoCode != null ? Icons.check_circle : Icons.local_offer_rounded,
                    size: 18,
                    color: promoCode != null ? Colors.green : context.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      promoCode != null
                          ? 'Code $promoCode appliqué (${promoDiscountPercent > 0 ? '-${promoDiscountPercent.toInt()}%' : '-${PricingService.formatPrice(promoDiscountFixed)}'})'
                          : 'Ajouter un code promo',
                      style: TextStyle(
                        color: promoCode != null ? Colors.green : context.textSecondary,
                        fontSize: 13,
                        fontWeight: promoCode != null ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (promoCode != null)
                    Icon(Icons.close, size: 16, color: Colors.green.withValues(alpha: 0.6))
                  else
                    Icon(Icons.chevron_right, size: 18, color: context.textSecondary),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // ═══ Payment Method ═══
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: PremiumCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: onPaymentTap,
              child: Row(
                children: [
                  Icon(
                    paymentMethod == 'Apple Pay' ? Icons.apple :
                    paymentMethod == 'Google Pay' ? Icons.g_mobiledata :
                    paymentMethod == 'Espèces' ? Icons.payments_outlined :
                    Icons.credit_card,
                    size: 20,
                    color: context.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      paymentMethod,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: context.textSecondary),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ═══ Buttons Row ═══
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, bottomPadding + 10),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: PremiumButton(
                    text: 'Programmer',
                    isSecondary: true,
                    onPressed: onSchedulePressed,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 7,
                  child: PremiumButton(
                    text: 'Commander - ${PricingService.formatPrice(price)}',
                    onPressed: onCommanderPressed,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchingState(BuildContext context, double bottomPadding) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 32, 24, bottomPadding + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              alignment: Alignment.center,
              children: [
                ...List.generate(3, (index) {
                  return Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: context.primary.withValues(alpha: 0.5), 
                        width: 2,
                      ),
                      color: context.primary.withValues(alpha: 0.1),
                    ),
                  ).animate(
                    onPlay: (controller) => controller.repeat(),
                  ).scale(
                    begin: const Offset(0.0, 0.0),
                    end: const Offset(1.0, 1.0),
                    duration: 2.seconds,
                    curve: Curves.easeOut,
                    delay: Duration(milliseconds: index * 600),
                  ).fadeOut(
                    duration: 2.seconds,
                    curve: Curves.easeOut,
                    delay: Duration(milliseconds: index * 600),
                  );
                }),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: context.primary.withValues(alpha: 0.3),
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.search, color: Colors.white, size: 28),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text(
            'Recherche en cours',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: context.textPrimary,
            ),
          ).animate(onPlay: (controller) => controller.repeat(reverse: true))
           .fade(begin: 0.5, end: 1.0, duration: 1.seconds),
          const SizedBox(height: 12),
          Text(
            'Mise en relation avec un chauffeur à proximité...',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: 32),
          PremiumButton(
            text: 'Annuler la recherche',
            isSecondary: true,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}
