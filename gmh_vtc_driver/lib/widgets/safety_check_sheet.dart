import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../theme/app_theme.dart';

class SafetyCheckSheet extends StatefulWidget {
  final String rideId;
  final String role; // 'driver' | 'client'
  final String? reason; // 'dropoff_distance' | 'early_completion' | 'both'
  final int? dropoffDistanceMeters;
  final VoidCallback onDone;

  const SafetyCheckSheet({
    super.key,
    required this.rideId,
    required this.role,
    this.reason,
    this.dropoffDistanceMeters,
    required this.onDone,
  });

  static Future<void> show(
    BuildContext context, {
    required String rideId,
    required String role,
    String? reason,
    int? dropoffDistanceMeters,
    required VoidCallback onDone,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => SafetyCheckSheet(
        rideId: rideId,
        role: role,
        reason: reason,
        dropoffDistanceMeters: dropoffDistanceMeters,
        onDone: onDone,
      ),
    );
  }

  @override
  State<SafetyCheckSheet> createState() => _SafetyCheckSheetState();
}

class _SafetyCheckSheetState extends State<SafetyCheckSheet> {
  static const List<String> _incidentOptions = [
    'Problème de paiement / tarif',
    'Comportement inapproprié',
    'Itinéraire / arrêt imprévu',
    'Autre',
  ];

  bool _showIncidents = false;
  bool _submitting = false;
  String? _selectedIncident;
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  String _subtitleText() {
    final dist = widget.dropoffDistanceMeters;
    switch (widget.reason) {
      case 'both':
        return 'Cette course a été terminée très rapidement et à ${dist ?? ">200"} m de la destination prévue. Tout s’est bien passé ?';
      case 'early_completion':
        return 'Cette course a été terminée très rapidement après le départ. Tout s’est bien passé ?';
      case 'dropoff_distance':
      default:
        return dist != null
            ? 'La course a été terminée à $dist m de la destination prévue. Tout s’est bien passé ?'
            : 'La course s’est terminée en dehors de la zone prévue (±200 m). Tout s’est bien passé ?';
    }
  }

  Future<void> _submit({required String status}) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'europe-west1')
          .httpsCallable('submitRideSafetyCheck')
          .call({
            'rideId': widget.rideId,
            'role': widget.role,
            'status': status,
            'incidentType': status == 'incident' ? (_selectedIncident ?? 'Autre') : '',
            'note': status == 'incident' ? _noteController.text.trim() : '',
          });
    } catch (e) {
      debugPrint('submitRideSafetyCheck error: $e');
    } finally {
      if (mounted) {
        Navigator.of(context).pop();
        widget.onDone();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPadding + 20),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: context.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blueAccent.withAlpha(25),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.verified_user_rounded,
                    color: Colors.blueAccent,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Vérification de sécurité',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: context.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _subtitleText(),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: context.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            if (!_showIncidents) ...[
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : () => _submit(status: 'ok'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.check_circle_outline, size: 24),
                  label: const Text(
                    'Ça va, merci',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => setState(() => _showIncidents = true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.report_problem_outlined, size: 20),
                label: const Text(
                  'Signaler un incident',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ] else ...[
              Text(
                'Quel est le motif de l’incident ?',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              ..._incidentOptions.asMap().entries.map((entry) {
                final letter = String.fromCharCode(97 + entry.key);
                final option = entry.value;
                final selected = _selectedIncident == option;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => setState(() => _selectedIncident = option),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.redAccent.withAlpha(25)
                            : Colors.grey.withAlpha(25),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? Colors.redAccent
                              : Colors.transparent,
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '$letter. ',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? Colors.redAccent
                                  : context.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              option,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: context.textPrimary,
                              ),
                            ),
                          ),
                          if (selected)
                            const Icon(
                              Icons.check_circle,
                              color: Colors.redAccent,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              if (_selectedIncident == 'Autre') ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'Précisez brièvement (optionnel)...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _submitting
                          ? null
                          : () => setState(() => _showIncidents = false),
                      child: const Text('Retour'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _submitting || _selectedIncident == null
                          ? null
                          : () => _submit(status: 'incident'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Envoyer le signalement',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
