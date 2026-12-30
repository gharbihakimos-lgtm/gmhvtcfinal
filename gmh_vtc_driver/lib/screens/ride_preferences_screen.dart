import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class RidePreferencesScreen extends StatefulWidget {
  final List<String> allowedCategories;

  const RidePreferencesScreen({
    super.key,
    required this.allowedCategories,
  });

  @override
  State<RidePreferencesScreen> createState() => _RidePreferencesScreenState();
}

class _RidePreferencesScreenState extends State<RidePreferencesScreen> {
  bool _loading = true;
  bool _saving = false;
  late List<String> _availableCategories;
  Set<String> _enabledCategories = {};
  bool _acceptCash = true;
  bool _filterByRating = false;
  double _minClientRating = 4.0;
  double _minPricePerKm = 0.0;

  static const List<double> _priceSteps = [
    0.0,
    0.8,
    1.0,
    1.2,
    1.5,
    2.0,
    2.5,
    3.0,
    3.5,
    4.0,
    4.5,
    5.0,
    5.5,
    6.0,
    6.5,
    7.0,
    7.5,
    8.0,
    8.5,
    9.0,
    9.5,
    10.0,
  ];

  @override
  void initState() {
    super.initState();
    _availableCategories = widget.allowedCategories.isNotEmpty
        ? List<String>.from(widget.allowedCategories)
        : ['Éco'];
    _enabledCategories = _availableCategories.toSet();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      final data = doc.data() ?? {};
      final remoteCats = (data['vehicleCategories'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      if (remoteCats != null && remoteCats.isNotEmpty) {
        _availableCategories = remoteCats;
      }
      final prefs = data['ridePreferences'] as Map<String, dynamic>?;
      if (prefs != null) {
        final enabled = (prefs['enabledCategories'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where((e) => _availableCategories.contains(e))
            .toSet();
        _enabledCategories = (enabled != null && enabled.isNotEmpty)
            ? enabled
            : _availableCategories.toSet();
        _acceptCash = prefs['acceptCash'] != false;
        final minRating = (prefs['minClientRating'] as num?)?.toDouble() ?? 0.0;
        _filterByRating = minRating > 0;
        _minClientRating = minRating > 0 ? minRating.clamp(3.0, 5.0) : 4.0;
        _minPricePerKm = (prefs['minPricePerKm'] as num?)?.toDouble() ?? 0.0;
      } else {
        _enabledCategories = _availableCategories.toSet();
      }
    } catch (e) {
      debugPrint('Erreur chargement préférences: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _savePreferences() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (_enabledCategories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Activez au moins une catégorie de véhicule.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final payload = <String, dynamic>{
      'enabledCategories': _enabledCategories.toList(),
      'acceptCash': _acceptCash,
      'minClientRating': _filterByRating ? _minClientRating : 0.0,
      'minPricePerKm': _minPricePerKm,
    };

    try {
      final db = FirebaseFirestore.instance;
      await db.collection('drivers').doc(user.uid).set({
        'ridePreferences': payload,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await db.collection('driver_public').doc(user.uid).set({
        'ridePreferences': payload,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Préférences de courses enregistrées !'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, payload);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur de sauvegarde : $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resetPreferences() {
    setState(() {
      _enabledCategories = _availableCategories.toSet();
      _acceptCash = true;
      _filterByRating = false;
      _minClientRating = 4.0;
      _minPricePerKm = 0.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text(
          'Préférences de courses',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _resetPreferences,
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.primary.withAlpha(60)),
                  ),
                  child: Text(
                    'Filtrez les courses proposées selon vos préférences. Ces filtres s’appliquent aux nouvelles demandes.',
                    style: TextStyle(color: context.textPrimary, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'SERVICES ACTIFS',
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _availableCategories.map((cat) {
                    final selected = _enabledCategories.contains(cat);
                    return FilterChip(
                      label: Text(
                        cat,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: selected ? Colors.white : context.textPrimary,
                        ),
                      ),
                      selected: selected,
                      selectedColor: context.primary,
                      backgroundColor: context.surface,
                      checkmarkColor: Colors.white,
                      side: BorderSide(
                        color: selected ? context.primary : context.divider,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _enabledCategories.add(cat);
                          } else if (_enabledCategories.length > 1) {
                            _enabledCategories.remove(cat);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 28),
                Text(
                  'FILTRES DE TRAJETS ET SUPPLÉMENTS',
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.divider),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: Icon(
                          Icons.payments_outlined,
                          color: context.primary,
                        ),
                        title: Text(
                          'Accepter les espèces',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          _acceptCash
                              ? 'Courses carte et espèces acceptées'
                              : 'Uniquement les courses payées par carte',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        value: _acceptCash,
                        onChanged: (v) => setState(() => _acceptCash = v),
                      ),
                      Divider(color: context.divider, height: 1),
                      SwitchListTile(
                        secondary: Icon(
                          Icons.star_outline_rounded,
                          color: context.primary,
                        ),
                        title: Text(
                          'Note minimale du passager',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          _filterByRating
                              ? 'Minimum ${_minClientRating.toStringAsFixed(1)} ★'
                              : 'Aucune restriction de note',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        value: _filterByRating,
                        onChanged: (v) => setState(() => _filterByRating = v),
                      ),
                      if (_filterByRating)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Row(
                            children: [
                              Text(
                                '3.0 ★',
                                style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _minClientRating,
                                  min: 3.0,
                                  max: 5.0,
                                  divisions: 20,
                                  label: '${_minClientRating.toStringAsFixed(1)} ★',
                                  activeColor: context.primary,
                                  onChanged: (v) =>
                                      setState(() => _minClientRating = v),
                                ),
                              ),
                              Text(
                                '5.0 ★',
                                style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Divider(color: context.divider, height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.trending_up_rounded,
                          color: context.primary,
                        ),
                        title: Text(
                          'Tarif minimum au km',
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          _minPricePerKm <= 0
                              ? 'Aucun minimum'
                              : '${_minPricePerKm.toStringAsFixed(2)} €/km ou plus',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: DropdownButton<double>(
                          value: _priceSteps.contains(_minPricePerKm)
                              ? _minPricePerKm
                              : 0.0,
                          dropdownColor: context.surface,
                          underline: const SizedBox(),
                          items: _priceSteps
                              .map(
                                (p) => DropdownMenuItem<double>(
                                  value: p,
                                  child: Text(
                                    p <= 0
                                        ? 'Aucun'
                                        : '${p.toStringAsFixed(2)} €/km',
                                    style: TextStyle(
                                      color: context.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _minPricePerKm = v);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _savePreferences,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_rounded, color: Colors.white),
                    label: Text(
                      _saving
                          ? 'Enregistrement...'
                          : 'Enregistrer les préférences',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
