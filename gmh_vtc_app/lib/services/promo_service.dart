import 'package:cloud_functions/cloud_functions.dart';

class PromoService {
  /// Vérifie un code promo et retourne ses infos si valide
  /// Retourne null si invalide/expiré/épuisé
  Future<Map<String, dynamic>?> validatePromoCode(String code) async {
    final result = await FirebaseFunctions.instanceFor(region: 'europe-west1')
        .httpsCallable('validatePromoCode')
        .call({'code': code.toUpperCase().trim()});
    final data = Map<String, dynamic>.from(result.data as Map);
    if (data['valid'] != true) return null;
    return data;
  }

  /// Incrémenter le compteur d'utilisation
  Future<void> usePromoCode(String promoId) async {
    await FirebaseFunctions.instanceFor(region: 'europe-west1')
        .httpsCallable('usePromoCode')
        .call({'promoId': promoId});
  }
}
