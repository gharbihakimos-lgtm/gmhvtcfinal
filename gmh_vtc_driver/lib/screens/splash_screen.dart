import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'driver_registration_screen.dart';
import 'pending_approval_screen.dart';
import 'stripe_payout_setup_screen.dart';
import '../theme/app_theme.dart';
import 'driver_home_screen.dart';
import 'login_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _iconFade;
  late final Animation<double> _titleFade;
  late final Animation<double> _subtitleFade;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _scaleAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.67, curve: Curves.easeOutBack),
      ),
    );

    _iconFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.67, curve: Curves.easeOut),
      ),
    );

    _titleFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.33, 0.75, curve: Curves.easeOut),
      ),
    );

    _subtitleFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.50, 0.85, curve: Curves.easeOut),
      ),
    );

    _controller.forward();
    _navigateAfterDelay();
  }

  Future<void> _navigateAfterDelay() async {
    final authFuture = FirebaseAuth.instance
        .authStateChanges()
        .first
        .timeout(const Duration(seconds: 4), onTimeout: () => FirebaseAuth.instance.currentUser);
    final results = await Future.wait<Object?>([
      Future.delayed(const Duration(milliseconds: 2500)),
      authFuture,
    ]);
    if (!mounted) return;

    final navigator = Navigator.of(context);
    final user = results[1] as User?;
    Widget destination = const LoginScreen();

    if (user != null) {
      try {
        final doc = await FirebaseFirestore.instance.collection('drivers').doc(user.uid).get();
        if (doc.exists) {
          final data = doc.data()!;
          final bool hasCompletedOnboarding = data['hasCompletedOnboarding'] ?? false;
          final String status = data['status'] ?? 'pending_approval';
          final String? stripeParam = Uri.base.queryParameters['stripe'];
          final bool returningFromStripe =
              stripeParam == 'return' || stripeParam == 'refresh';

          if (!hasCompletedOnboarding) {
            destination = const DriverRegistrationScreen();
          } else if (returningFromStripe) {
            destination = StripePayoutSetupScreen(
              nextScreen: (status == 'pending_approval' || status == 'pending')
                  ? const PendingApprovalScreen()
                  : const DriverHomeScreen(),
            );
          } else if (status == 'pending_approval' || status == 'pending') {
            destination = data['stripeBankSetupComplete'] == true
                ? const PendingApprovalScreen()
                : const StripePayoutSetupScreen(nextScreen: PendingApprovalScreen());
          } else {
            destination = const DriverHomeScreen();
          }
        } else {
          destination = const DriverRegistrationScreen();
        }
      } catch (e) {
        destination = const LoginScreen();
      }
    }

    if (!mounted) return;
    navigator.pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => destination,
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }


  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Container(
            width: double.infinity,
            height: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF0A0A0A),
                  Color(0xFF111111),
                  Color(0xFF0A0A0A),
                ],
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(flex: 3),

                // ─── Icône animée ───
                FadeTransition(
                  opacity: _iconFade,
                  child: ScaleTransition(
                    scale: _scaleAnimation,
                    child: Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.05),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.1),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.local_taxi,
                        size: 48,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                // ─── Titre ───
                FadeTransition(
                  opacity: _titleFade,
                  child: const Text(
                    'GMH VTC',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 4,
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                // ─── Sous-titre ───
                FadeTransition(
                  opacity: _subtitleFade,
                  child: Text(
                    'Espace Chauffeur',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 14,
                      fontWeight: FontWeight.w300,
                      letterSpacing: 2,
                    ),
                  ),
                ),

                const Spacer(flex: 3),

                // ─── Indicateur de chargement ───
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.white.withValues(alpha: 0.5),
                    ),
                  ),
                ),

                const SizedBox(height: 48),
              ],
            ),
          );
        },
      ),
    );
  }
}
