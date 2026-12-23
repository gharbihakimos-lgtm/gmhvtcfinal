import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../services/database_service.dart';
import 'login_screen.dart';
import 'package:intl/intl.dart';
import '../utils/address_utils.dart';
import 'support_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final User? user = FirebaseAuth.instance.currentUser;
  bool _isLoading = true;
  List<Map<String, dynamic>> _completedRides = [];

  // Controllers for editing
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _languageController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _bioController = TextEditingController();

  String _selectedBanner = 'Bleu Minuit';
  final List<String> _banners = ['Bleu Minuit', 'Or Couchant', 'Vert Émeraude', 'Carbone'];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _languageController.dispose();
    _cityController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (user != null) {
      try {
        final doc = await FirebaseFirestore.instance.collection('users').doc(user!.uid).get();
        if (doc.exists && doc.data() != null) {
          final data = doc.data()!;
          _firstNameController.text = data['firstName'] ?? '';
          _lastNameController.text = data['lastName'] ?? '';
          _phoneController.text = data['phone'] ?? '';
          _languageController.text = data['preferredLanguage'] ?? 'Français';
          _cityController.text = data['homeCity'] ?? 'Rennes';
          _bioController.text = data['bio'] ?? '';
          _selectedBanner = data['bannerPreset'] ?? 'Bleu Minuit';
        } else {
          // Default fallbacks
          _firstNameController.text = user!.email?.split('@').first.toUpperCase() ?? 'Client';
          _lastNameController.text = '';
          _phoneController.text = '';
          _languageController.text = 'Français';
          _cityController.text = 'Rennes';
          _bioController.text = '';
          _selectedBanner = 'Bleu Minuit';
        }

        final rides = await DatabaseService().getCompletedRides(user!.uid);
        setState(() {
          _completedRides = rides;
          _isLoading = false;
        });
      } catch (e) {
        debugPrint('Erreur chargement profil client: $e');
        setState(() => _isLoading = false);
      }
    } else {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveProfile() async {
    if (user == null) return;
    setState(() => _isLoading = true);

    final updateData = {
      'firstName': _firstNameController.text.trim(),
      'lastName': _lastNameController.text.trim(),
      'phone': _phoneController.text.trim(),
      'preferredLanguage': _languageController.text.trim(),
      'homeCity': _cityController.text.trim(),
      'bio': _bioController.text.trim(),
      'bannerPreset': _selectedBanner,
    };

    final messenger = ScaffoldMessenger.of(context);
    try {
      await DatabaseService().updateUserProfile(user!.uid, updateData);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Profil client enregistré !'),
          backgroundColor: Colors.green,
        ),
      );
      _loadProfile();
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Erreur lors de la sauvegarde.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      setState(() => _isLoading = false);
    }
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
        await FirebaseFirestore.instance.collection('users').doc(user!.uid).delete();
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
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Mon Espace Client',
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
          : CustomScrollView(
              slivers: [
                // Banner header
                SliverToBoxAdapter(
                  child: _buildPremiumBanner(),
                ),

                // VIP Loyalty Card
                SliverToBoxAdapter(
                  child: _buildVipLoyaltyCard(),
                ),

                // Fields
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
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
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _phoneController,
                              icon: Icons.phone_android_outlined,
                              label: 'Téléphone (Optionnel)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        _buildSectionHeader('Préférences & Bio'),
                        _buildSettingsCard(
                          children: [
                            _buildTextFieldTile(
                              controller: _languageController,
                              icon: Icons.translate,
                              label: 'Langue préférée',
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _cityController,
                              icon: Icons.map_outlined,
                              label: 'Ville principale',
                            ),
                            Divider(color: context.divider.withAlpha(30), height: 1),
                            _buildTextFieldTile(
                              controller: _bioController,
                              icon: Icons.chat_bubble_outline,
                              label: 'Ma Bio (Optionnelle)',
                              maxLines: 2,
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),

                        // Action buttons
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _saveProfile,
                            icon: const Icon(Icons.save, color: Colors.white),
                            label: const Text('Enregistrer mes modifications', style: TextStyle(fontWeight: FontWeight.bold)),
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
                            icon: const Icon(Icons.logout, color: Colors.red),
                            label: const Text('Se déconnecter', style: TextStyle(color: Colors.red)),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: Colors.red.withAlpha(100)),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const SizedBox(height: 24),
                        Divider(color: context.divider),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const SupportScreen()),
                              );
                            },
                            icon: Icon(Icons.support_agent, color: context.textPrimary),
                            label: Text('Support & Réclamations', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold)),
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
                      ],
                    ),
                  ),
                ),

                // History Section
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    child: Text(
                      'Mon Historique de Courses',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                ),

                if (_completedRides.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(
                        child: Text(
                          "Vous n'avez pas encore effectué de course.",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.textSecondary),
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        return _buildRideHistoryCard(context, _completedRides[index]);
                      },
                      childCount: _completedRides.length,
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: 40),
                ),
              ],
            ),
    );
  }

  Widget _buildPremiumBanner() {
    return Container(
      height: 180,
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
          Positioned.fill(
            child: Container(
              color: Colors.black.withAlpha(20),
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
                child: const CircleAvatar(
                  radius: 36,
                  backgroundColor: Colors.white,
                  child: Icon(Icons.person, size: 44, color: Colors.blueGrey),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${_firstNameController.text.toUpperCase()} ${_lastNameController.text.toUpperCase()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                user?.email ?? '',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVipLoyaltyCard() {
    final int rideCount = _completedRides.length;
    final int points = rideCount * 100;
    
    final String tierName;
    final LinearGradient tierGradient;
    final String benefits;
    final String nextTierInfo;
    final double progress;
    
    if (rideCount >= 12) {
      tierName = 'Platinum Member';
      tierGradient = const LinearGradient(
        colors: [Color(0xFF2E0854), Color(0xFF4B0082), Color(0xFF8A2BE2), Color(0xFF4B0082)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
      benefits = 'Bonus de réduction de +10% & dispatch prioritaire';
      nextTierInfo = 'Rang maximal atteint !';
      progress = 1.0;
    } else if (rideCount >= 7) {
      tierName = 'Gold Member';
      tierGradient = const LinearGradient(
        colors: [Color(0xFFB8860B), Color(0xFFD4AF37), Color(0xFFFFD700), Color(0xFFDAA520)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
      benefits = 'Bonus de réduction de +5%';
      final int ridesNeeded = 12 - rideCount;
      nextTierInfo = '$ridesNeeded course${ridesNeeded > 1 ? "s" : ""} restante${ridesNeeded > 1 ? "s" : ""} avant le statut Platinum';
      progress = (rideCount - 7) / (12 - 7);
    } else if (rideCount >= 3) {
      tierName = 'Silver Member';
      tierGradient = const LinearGradient(
        colors: [Color(0xFF4F4F4F), Color(0xFF708090), Color(0xFFC0C0C0), Color(0xFFE6E6E6)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
      benefits = 'Avantages statut Silver';
      final int ridesNeeded = 7 - rideCount;
      nextTierInfo = '$ridesNeeded course${ridesNeeded > 1 ? "s" : ""} restante${ridesNeeded > 1 ? "s" : ""} avant le statut Gold';
      progress = (rideCount - 3) / (7 - 3);
    } else {
      tierName = 'Bronze Member';
      tierGradient = const LinearGradient(
        colors: [Color(0xFF5C4033), Color(0xFF8C7853), Color(0xFFCD7F32), Color(0xFF8C7853)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
      benefits = 'Avantages statut Bronze';
      final int ridesNeeded = 3 - rideCount;
      nextTierInfo = '$ridesNeeded course${ridesNeeded > 1 ? "s" : ""} restante${ridesNeeded > 1 ? "s" : ""} avant le statut Silver';
      progress = rideCount / 3.0;
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      decoration: BoxDecoration(
        gradient: tierGradient,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(80),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withAlpha(15),
                ),
              ),
            ),
            Positioned(
              left: -50,
              bottom: -50,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withAlpha(10),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tierName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                                shadows: [
                                  Shadow(
                                    blurRadius: 10,
                                    color: Colors.black45,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              benefits,
                              style: TextStyle(
                                color: Colors.white.withAlpha(210),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.military_tech_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SOLDE DE POINTS',
                            style: TextStyle(
                              color: Colors.white.withAlpha(180),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$points PTS',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'COURSES TERMINÉES',
                            style: TextStyle(
                              color: Colors.white.withAlpha(180),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$rideCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      backgroundColor: Colors.white.withAlpha(50),
                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                      minHeight: 8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          nextTierInfo,
                          style: TextStyle(
                            color: Colors.white.withAlpha(220),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(progress.clamp(0.0, 1.0) * 100).toInt()}%',
                        style: TextStyle(
                          color: Colors.white.withAlpha(220),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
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

  Widget _buildRideHistoryCard(BuildContext context, Map<String, dynamic> ride) {
    final pickup = AddressUtils.formatAddress(ride['pickup']?['address']);
    final dropoff = AddressUtils.formatAddress(
      ride['destination']?['address'] ??
          ride['dropoff']?['address'] ??
          ride['destinationAddress'],
    );
    final price = ride['price'] ?? 0.0;

    String dateStr = '';
    if (ride['createdAt'] != null) {
      final dt = (ride['createdAt'] as dynamic).toDate();
      dateStr = DateFormat('dd MMM yyyy • HH:mm').format(dt);
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                dateStr,
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${price.toStringAsFixed(2)} €',
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.trip_origin, size: 14, color: AppTheme.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pickup,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.textPrimary, fontSize: 13),
                ),
              ),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
            height: 12,
            width: 2,
            color: context.divider,
          ),
          Row(
            children: [
              Icon(Icons.place, size: 14, color: context.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dropoff,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.textPrimary, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
