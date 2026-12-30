import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';
import '../services/database_service.dart';
import 'login_screen.dart';
import 'driver_help_screen.dart';
import 'stripe_payout_setup_screen.dart';
import 'driver_referral_screen.dart';
import 'ride_preferences_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final User? user = FirebaseAuth.instance.currentUser;
  bool _isLoading = true;

  // Controllers pour l'édition
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _bioController = TextEditingController();
  final TextEditingController _languagesController = TextEditingController();
  final TextEditingController _workingZoneController = TextEditingController();
  final TextEditingController _seniorityController = TextEditingController();

  String _selectedVehicle = 'Berline';
  String _selectedBanner = 'Bleu Minuit';

  List<String> _vehicles = ['Berline', 'Van', 'VIP Premium'];
  List<String> _banners = ['Bleu Minuit', 'Or Couchant', 'Vert Émeraude', 'Carbone'];

  Map<String, dynamic>? _driverData;
  int _completedRidesCount = 0;
  double _cancelRatePct = 0.0;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _bioController.dispose();
    _languagesController.dispose();
    _workingZoneController.dispose();
    _seniorityController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (user == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance.collection('drivers').doc(user!.uid).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        _driverData = data;
        _firstNameController.text = data['firstName']?.toString() ?? '';
        _lastNameController.text = data['lastName']?.toString() ?? '';
        _bioController.text = data['bio']?.toString() ?? '';
        final rawLanguages = data['languages'];
        _languagesController.text = rawLanguages is List
            ? rawLanguages.map((e) => e.toString()).join(', ')
            : (rawLanguages?.toString() ?? 'Français, Anglais');
        final rawZones = data['workingZone'];
        _workingZoneController.text = rawZones is List
            ? rawZones.map((e) => e.toString()).join(', ')
            : (rawZones?.toString() ?? 'Rennes');
        _seniorityController.text = data['seniority']?.toString() ?? '1 an';
        final rawVehicle = data['vehicle'];
        if (rawVehicle is String && rawVehicle.trim().isNotEmpty) {
          _selectedVehicle = rawVehicle.trim();
        } else if (rawVehicle is Map) {
          final label = '${rawVehicle['brand'] ?? rawVehicle['make'] ?? ''} ${rawVehicle['model'] ?? ''}'.trim();
          _selectedVehicle = label.isNotEmpty ? label : 'Berline';
        } else {
          _selectedVehicle = 'Berline';
        }
        if (!_vehicles.contains(_selectedVehicle)) {
          _vehicles.add(_selectedVehicle);
        }
        final rawBanner = data['bannerPreset']?.toString();
        _selectedBanner = (rawBanner != null && rawBanner.isNotEmpty)
            ? rawBanner
            : 'Bleu Minuit';
        if (!_banners.contains(_selectedBanner)) {
          _banners.add(_selectedBanner);
        }
      } else {
        // Defaults
        _firstNameController.text = user!.email?.split('@').first.toUpperCase() ?? 'Chauffeur';
        _lastNameController.text = 'GMH';
        _bioController.text = 'Chauffeur professionnel passionné par le service client.';
        _languagesController.text = 'Français, Anglais';
        _workingZoneController.text = 'Rennes, Saint-Malo';
        _seniorityController.text = '2 ans';
        _selectedVehicle = 'Berline';
        _selectedBanner = 'Bleu Minuit';
      }
      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      debugPrint('Erreur chargement profil: $e');
      if (mounted) setState(() => _isLoading = false);
    }
    try {
      final ridesSnap = await FirebaseFirestore.instance
          .collection('rides')
          .where('driverId', isEqualTo: user!.uid)
          .get();
      int completed = 0;
      int cancelledByDriver = 0;
      for (final r in ridesSnap.docs) {
        final rd = r.data();
        if (rd['status'] == 'completed') completed++;
        if (rd['status'] == 'cancelled' && rd['cancelledBy'] == 'driver') {
          cancelledByDriver++;
        }
      }
      final total = completed + cancelledByDriver;
      if (mounted) {
        setState(() {
          _completedRidesCount = completed;
          _cancelRatePct = total > 0 ? (cancelledByDriver / total) * 100 : 0.0;
        });
      }
    } catch (_) {
      // Non-blocking stats load
    }
  }

  Future<void> _saveProfile() async {
    if (user == null) return;
    setState(() => _isLoading = true);

    final languages = _languagesController.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final zones = _workingZoneController.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

    final updateData = {
      'firstName': _firstNameController.text.trim(),
      'lastName': _lastNameController.text.trim(),
      'bio': _bioController.text.trim(),
      'languages': languages,
      'workingZone': zones,
      'seniority': _seniorityController.text.trim(),
      'vehicle': _selectedVehicle,
      'bannerPreset': _selectedBanner,
    };

    try {
      await DatabaseService().updateDriverProfile(user!.uid, updateData);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profil enregistré avec succès !'),
            backgroundColor: Colors.green,
          ),
        );
      }
      _loadProfile();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Erreur lors de la sauvegarde.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      setState(() => _isLoading = false);
    }
  }

  void _configureStripePayments() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const StripePayoutSetupScreen()),
    );
  }

  void _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            const SizedBox(width: 12),
            Text('Supprimer le compte', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.w900, fontSize: 18)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Cette action est irréversible. Toutes vos données seront définitivement supprimées.',
              style: TextStyle(color: context.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 16),
            Text(
              'Tapez "SUPPRIMER" pour confirmer :',
              style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (val) {},
              style: TextStyle(color: context.textPrimary),
              decoration: InputDecoration(
                hintText: 'SUPPRIMER',
                hintStyle: TextStyle(color: context.textSecondary.withAlpha(80)),
                filled: true,
                fillColor: context.bg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Annuler', style: TextStyle(color: context.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Supprimer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true && user != null) {
      try {
        // Delete Firestore data first
        await FirebaseFirestore.instance.collection('drivers').doc(user!.uid).delete();
        // Delete Firebase Auth account
        await user!.delete();
        if (mounted) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Erreur: reconnectez-vous et réessayez. ($e)'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
    }
  }

  void _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  LinearGradient _getBannerGradient(String preset) {
    switch (preset) {
      case 'Or Couchant':
        return const LinearGradient(
          colors: [Colors.orangeAccent, Colors.redAccent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      case 'Vert Émeraude':
        return const LinearGradient(
          colors: [Colors.green, Colors.teal],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      case 'Carbone':
        return const LinearGradient(
          colors: [Color(0xFF232526), Color(0xFF414345)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      case 'Bleu Minuit':
      default:
        return const LinearGradient(
          colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawRating = _driverData?['rating'];
    final double rating = rawRating is num
        ? rawRating.toDouble()
        : (double.tryParse(rawRating?.toString() ?? '') ?? 4.9);

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Mon Espace Profil',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (!_isLoading)
            IconButton(
              icon: Icon(Icons.save, color: context.primary),
              onPressed: _saveProfile,
            ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: context.primary))
          : SingleChildScrollView(
              child: Column(
                children: [
                  // PREMIUM BANNER WITH RATING AND PHOTO
                  _buildPremiumBanner(rating),
                  const SizedBox(height: 16),

                  // PERFORMANCE & BADGES CARD (Uber-style)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        border: Border.all(color: context.divider.withAlpha(40)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PERFORMANCES & BADGES',
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _buildStatItem(
                                '${rating.toStringAsFixed(2)} ★',
                                'Note',
                                Colors.amber,
                              ),
                              _buildStatItem(
                                '$_completedRidesCount',
                                'Courses',
                                context.primary,
                              ),
                              _buildStatItem(
                                '${_cancelRatePct.toStringAsFixed(0)} %',
                                'Annulation',
                                _cancelRatePct <= 5 ? Colors.green : Colors.orange,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (_completedRidesCount >= 1)
                                _buildBadgeChip('Premier trajet', Icons.flag, Colors.green),
                              if (_completedRidesCount >= 50)
                                _buildBadgeChip('50+ courses', Icons.emoji_events, Colors.amber),
                              if (rating >= 4.8)
                                _buildBadgeChip('Top Note', Icons.verified, Colors.blueAccent),
                              if (_cancelRatePct <= 5)
                                _buildBadgeChip('Fiable', Icons.shield, Colors.teal),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // EDIT FORM
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader('Bannière & Style'),
                        _buildSettingsCard(
                          children: [
                            ListTile(
                              leading: Icon(Icons.palette_outlined, color: context.primary),
                              title: Text('Style de la bannière', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 14)),
                              trailing: DropdownButton<String>(
                                dropdownColor: context.surface,
                                underline: const SizedBox(),
                                value: _selectedBanner,
                                style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
                                items: _banners.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _selectedBanner = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        _buildSectionHeader('Informations Personnelles'),
                        _buildSettingsCard(
                          children: [
                            _buildTextFieldTile(
                              controller: _firstNameController,
                              icon: Icons.person_outline,
                              label: 'Prénom',
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _lastNameController,
                              icon: Icons.person,
                              label: 'Nom',
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        _buildSectionHeader('Gamme Véhicule & Ancienneté'),
                        _buildSettingsCard(
                          children: [
                            ListTile(
                              leading: Icon(Icons.directions_car, color: context.primary),
                              title: Text('Véhicule Enregistré', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 14)),
                              trailing: Text(
                                _selectedVehicle,
                                style: TextStyle(color: context.textSecondary, fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _seniorityController,
                              icon: Icons.history,
                              label: 'Ancienneté (ex: 2 ans)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        _buildSectionHeader('Présentation & Activité'),
                        _buildSettingsCard(
                          children: [
                            _buildTextFieldTile(
                              controller: _bioController,
                              icon: Icons.chat_bubble_outline,
                              label: 'Courte Bio',
                              maxLines: 3,
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _languagesController,
                              icon: Icons.translate,
                              label: 'Langues (séparées par des virgules)',
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _workingZoneController,
                              icon: Icons.map_outlined,
                              label: 'Zone de travail (ex: Rennes, Saint-Malo)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),

                        // QUICK ACTIONS: PREFERENCES & REFERRAL
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  final cats = (_driverData?['vehicleCategories']
                                              as List<dynamic>?)
                                          ?.map((e) => e.toString())
                                          .toList() ??
                                      ['Éco'];
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => RidePreferencesScreen(
                                        allowedCategories: cats,
                                      ),
                                    ),
                                  );
                                },
                                icon: Icon(Icons.tune_rounded,
                                    color: context.primary, size: 18),
                                label: const Text('Préférences'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const DriverReferralScreen(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.card_giftcard_rounded,
                                    color: Colors.amber, size: 18),
                                label: const Text('Parrainage'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // STRIPE CONNECT BUTTON
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _configureStripePayments,
                            icon: const Icon(Icons.account_balance, color: Colors.blueAccent),
                            label: const Text('Configurer mes paiements (Stripe)', style: TextStyle(color: Colors.blueAccent, fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.blueAccent),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // SUPPORT BUTTON
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const DriverHelpScreen()),
                              );
                            },
                            icon: Icon(Icons.help_outline_rounded, color: context.textPrimary),
                            label: Text('Aide et assistance', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: context.divider),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // LOGOUT BUTTON
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _saveProfile,
                            icon: const Icon(Icons.save, color: Colors.white),
                            label: const Text('Enregistrer le profil', style: TextStyle(fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: context.primary,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _signOut,
                            icon: Icon(Icons.logout, color: context.offline),
                            label: Text(
                              'Se déconnecter',
                              style: TextStyle(color: context.offline),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: context.offline.withAlpha(100)),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Divider(color: context.divider),
                        const SizedBox(height: 24),
                        Text(
                          'ZONE DANGEREUSE',
                          style: TextStyle(
                            color: Colors.red,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _deleteAccount,
                            icon: const Icon(Icons.delete_forever, color: Colors.red),
                            label: const Text('Supprimer mon compte', style: TextStyle(color: Colors.red)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.red),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildPremiumBanner(double rating) {
    return Container(
      height: 200,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: _getBannerGradient(_selectedBanner),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(100),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Semi transparent overlay pattern
          Positioned.fill(
            child: Container(
              color: Colors.black.withAlpha(20),
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Avatar
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withAlpha(50), blurRadius: 10),
                  ],
                ),
                child: const CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.white,
                  child: Icon(Icons.person, size: 50, color: Colors.blueGrey),
                ),
              ),
              const SizedBox(height: 12),
              // Name
              Text(
                '${_firstNameController.text.toUpperCase()} ${_lastNameController.text.toUpperCase()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 6),
              // Rating stars
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.star, color: Colors.amberAccent, size: 18),
                  const SizedBox(width: 4),
                  Text(
                    rating.toStringAsFixed(1),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String value, String label, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildBadgeChip(String label, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: context.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildSettingsCard({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.divider.withAlpha(30)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 30 : 5),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: children,
      ),
    );
  }

  Widget _buildTextFieldTile({
    required TextEditingController controller,
    required IconData icon,
    required String label,
    int maxLines = 1,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: context.primary.withAlpha(20),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Icon(icon, color: context.primary, size: 20),
      ),
      title: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          style: TextStyle(color: context.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(color: context.textSecondary, fontSize: 12),
            border: InputBorder.none,
            isDense: true,
          ),
        ),
      ),
    );
  }
}
