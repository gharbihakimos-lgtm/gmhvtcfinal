import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import '../theme/app_theme.dart';
import '../services/database_service.dart';

class PaymentMethodsScreen extends StatefulWidget {
  final bool cashOnly;

  const PaymentMethodsScreen({super.key, this.cashOnly = false});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  final User? user = FirebaseAuth.instance.currentUser;
  String _selectedMethod = 'Apple Pay';
  bool _isLoading = true;

  final List<Map<String, dynamic>> _methods = [
    {
      'id': 'Apple Pay',
      'title': 'Apple Pay',
      'icon': Icons.apple,
      'isWallet': false,
    },
    {
      'id': 'Google Pay',
      'title': 'Google Pay',
      'icon': Icons.g_mobiledata,
      'isWallet': false,
    },
    {
      'id': 'Carte Bancaire',
      'title': 'Carte bancaire',
      'icon': Icons.credit_card,
      'isWallet': false,
    },
    {
      'id': 'Espèces',
      'title': 'Espèces (à bord)',
      'icon': Icons.payments_outlined,
      'isWallet': false,
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadDefaultMethod();
  }

  Future<void> _loadDefaultMethod() async {
    if (widget.cashOnly) {
      if (mounted) {
        setState(() {
          _selectedMethod = 'Espèces';
          _isLoading = false;
        });
      }
      return;
    }
    if (user != null) {
      final method = await DatabaseService().getDefaultPaymentMethod(user!.uid);
      if (mounted) {
        setState(() {
          _selectedMethod = method ?? 'Carte Bancaire';
          _isLoading = false;
        });
      }
    } else {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _selectMethod(String methodId) async {
    if (widget.cashOnly && methodId != 'Espèces') return;
    setState(() => _selectedMethod = methodId);
    if (!widget.cashOnly && user != null) {
      await DatabaseService().saveDefaultPaymentMethod(user!.uid, methodId);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Moyen de paiement "$methodId" sélectionné'),
          backgroundColor: context.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context, methodId);
    }
  }

  Future<void> _addCardStripe() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sur navigateur, le paiement sécurisé par carte se fait directement via Stripe Checkout lors de la confirmation de votre course.',
          ),
        ),
      );
      return;
    }
    try {
      // 1. Call Firebase function to get SetupIntent
      final HttpsCallable callable = FirebaseFunctions.instanceFor(region: 'europe-west1').httpsCallable('createSetupIntent');
      final result = await callable.call();
      final data = result.data;

      // 2. Initialize PaymentSheet
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          customFlow: false,
          merchantDisplayName: 'GMH VTC',
          setupIntentClientSecret: data['setupIntent'],
          customerEphemeralKeySecret: data['ephemeralKey'],
          customerId: data['customer'],
          style: ThemeMode.dark,
          googlePay: const PaymentSheetGooglePay(merchantCountryCode: 'FR', testEnv: false),
          applePay: const PaymentSheetApplePay(merchantCountryCode: 'FR'),
        ),
      );

      // 3. Display PaymentSheet
      await Stripe.instance.presentPaymentSheet();

      // 4. Success
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Carte ajoutée avec succès !'),
          backgroundColor: context.primary,
        ),
      );
      
      // Optionally reload methods from Stripe here
    } catch (e) {
      if (!mounted) return;
      if (e is StripeException) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: ${e.error.localizedMessage}')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur Stripe : $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleMethods = widget.cashOnly
        ? _methods.where((m) => m['id'] == 'Espèces').toList()
        : _methods;

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Paiement',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        iconTheme: IconThemeData(color: context.textPrimary),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  Text(
                    widget.cashOnly
                        ? 'Les courses Groupe (flotte de plusieurs véhicules) sont payables uniquement en espèces à bord.'
                        : 'Choisissez votre moyen de paiement par défaut pour vos prochaines courses.',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 30),
                  Expanded(
                    child: ListView.separated(
                      itemCount: visibleMethods.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 16),
                      itemBuilder: (context, index) {
                        final method = visibleMethods[index];
                        final isSelected = _selectedMethod == method['id'];

                        return GestureDetector(
                          onTap: () => _selectMethod(method['id']),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? context.primary.withAlpha(20)
                                  : context.surface,
                              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                              border: Border.all(
                                color: isSelected
                                    ? context.primary
                                    : context.divider,
                                width: isSelected ? 2 : 1,
                              ),
                              boxShadow: [
                                if (isSelected)
                                  BoxShadow(
                                    color: context.primary.withAlpha(50),
                                    blurRadius: 15,
                                    offset: const Offset(0, 5),
                                  ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: context.divider.withAlpha(50),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    method['icon'],
                                    color: context.textPrimary,
                                    size: 28,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Text(
                                    method['title'],
                                    style: TextStyle(
                                      color: context.textPrimary,
                                      fontSize: 18,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Icon(Icons.check_circle, color: context.primary, size: 28),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (!widget.cashOnly) ...[
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton.icon(
                        onPressed: _addCardStripe,
                        icon: const Icon(Icons.add_card, color: Colors.white),
                        label: const Text(
                          'Ajouter une carte bancaire',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: context.textPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }
}


