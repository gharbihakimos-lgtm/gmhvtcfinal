import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../widgets/premium_button.dart';

/// Stripe collects the bank details on its hosted page. The app only reads
/// whether the account has been submitted and a bank account is attached.
class StripePayoutSetupScreen extends StatefulWidget {
  final Widget? nextScreen;

  const StripePayoutSetupScreen({super.key, this.nextScreen});

  @override
  State<StripePayoutSetupScreen> createState() =>
      _StripePayoutSetupScreenState();
}

class _StripePayoutSetupScreenState extends State<StripePayoutSetupScreen>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _connected = false;
  bool _detailsSubmitted = false;
  bool _hasBankAccount = false;
  bool _payoutsEnabled = false;
  String? _bankName;
  String? _bankLast4;
  String? _scheduleInterval;
  int _requirementsDueCount = 0;
  String? _error;

  bool get _submitted => _detailsSubmitted && _hasBankAccount;

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'europe-west1');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _functions
          .httpsCallable('getDriverStripeConnectStatus')
          .call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _connected = data['connected'] == true;
        _detailsSubmitted = data['detailsSubmitted'] == true;
        _hasBankAccount = data['hasBankAccount'] == true;
        _payoutsEnabled = data['payoutsEnabled'] == true;
        _bankName = data['bankName'] as String?;
        _bankLast4 = data['bankLast4'] as String?;
        _scheduleInterval = data['payoutScheduleInterval'] as String?;
        _requirementsDueCount = (data['requirementsDueCount'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Impossible de vérifier le compte Stripe. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openStripe() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _functions
          .httpsCallable('createStripeConnectAccount')
          .call();
      final uri = Uri.parse((result.data as Map)['url'] as String);
      final opened = await launchUrl(
        uri,
        mode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
        webOnlyWindowName: kIsWeb ? '_self' : null,
      );
      if (!opened && mounted) {
        setState(() => _error = 'Impossible d’ouvrir Stripe. Réessayez.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Impossible d’ouvrir Stripe. Réessayez.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish() {
    final next = widget.nextScreen;
    if (next == null) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => next));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _payoutsEnabled && _submitted && _requirementsDueCount == 0;
    final status = isReady
        ? 'Compte bancaire prêt pour les versements.'
        : _submitted && _requirementsDueCount > 0
        ? 'Stripe demande un complément d’information ($_requirementsDueCount élément${_requirementsDueCount > 1 ? 's' : ''}).'
        : _submitted
        ? 'Coordonnées transmises. Stripe vérifie encore le compte.'
        : _connected
        ? 'Configuration Stripe à terminer.'
        : 'Compte Stripe à configurer.';
    final scheduleLabel = _scheduleInterval == 'manual'
        ? 'Versements manuels (déclenchés par GMH / Stripe)'
        : _scheduleInterval != null
        ? 'Versements automatiques (calendrier Stripe)'
        : null;
    final statusColor = isReady
        ? Colors.green
        : (_submitted ? Colors.amber : context.primary);

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('RIB et versements')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Icon(
              isReady
                  ? Icons.verified_outlined
                  : Icons.account_balance_outlined,
              size: 52,
              color: statusColor,
            ),
            const SizedBox(height: 16),
            Text(
              'Configurer mon compte bancaire',
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'Votre RIB est saisi directement sur la page sécurisée Stripe : il n’est jamais stocké dans l’application GMH VTC.',
              style: TextStyle(color: context.textSecondary, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    status,
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_hasBankAccount) ...[
                    const SizedBox(height: 8),
                    Text(
                      'RIB relié : ${_bankName ?? 'Compte bancaire'}${_bankLast4 != null ? ' •••• $_bankLast4' : ''}',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if (scheduleLabel != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      scheduleLabel,
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
            const SizedBox(height: 20),
            PremiumButton(
              text: _submitted && _requirementsDueCount == 0
                  ? 'Ouvrir mon compte Stripe'
                  : 'Renseigner mon RIB avec Stripe',
              icon: Icons.open_in_new,
              isLoading: _busy,
              onPressed: _openStripe,
            ),
            const SizedBox(height: 12),
            PremiumButton(
              text: 'Vérifier la configuration',
              isSecondary: true,
              isLoading: _busy,
              onPressed: _refresh,
            ),
            if (_submitted) ...[
              const SizedBox(height: 12),
              PremiumButton(text: 'Terminer', onPressed: _finish),
            ] else if (widget.nextScreen != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _finish,
                child: Text(
                  'Configurer plus tard depuis mon dossier',
                  style: TextStyle(color: context.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
