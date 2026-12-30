import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'legal_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import 'profile_screen.dart';
import '../services/database_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifReminders = true;
  bool _notifOffers = false;
  bool _notifInvoices = true;
  bool _requirePinCode = false;

  @override
  void initState() {
    super.initState();
    _loadPinPreference();
  }

  Future<void> _loadPinPreference() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      if (mounted) {
        setState(() => _requirePinCode = doc.data()?['requirePinCode'] == true);
      }
    } catch (_) {}
  }

  Future<void> _togglePinSetting(bool value) async {
    setState(() => _requirePinCode = value);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set({'requirePinCode': value}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Erreur mise à jour code PIN: $e');
    }
  }

  void _showEmergencyContactsDialog() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final nameCtrl1 = TextEditingController();
    final phoneCtrl1 = TextEditingController();
    final nameCtrl2 = TextEditingController();
    final phoneCtrl2 = TextEditingController();
    bool isLoading = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (isLoading) {
              DatabaseService().getEmergencyContacts(uid).then((contacts) {
                if (contacts != null) {
                  if (contacts.isNotEmpty) {
                    nameCtrl1.text = contacts[0]['name'] ?? '';
                    phoneCtrl1.text = contacts[0]['phone'] ?? '';
                  }
                  if (contacts.length > 1) {
                    nameCtrl2.text = contacts[1]['name'] ?? '';
                    phoneCtrl2.text = contacts[1]['phone'] ?? '';
                  }
                }
                setDialogState(() => isLoading = false);
              });
              return AlertDialog(
                backgroundColor: context.surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
                content: const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                ),
              );
            }

            return AlertDialog(
              backgroundColor: context.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
              title: Row(
                children: [
                  const Icon(Icons.security, color: Colors.redAccent),
                  const SizedBox(width: 8),
                  Text('Contacts d\'urgence',
                      style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 18)),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Configurez jusqu\'à 2 contacts de confiance. En cas de SOS, un SMS avec votre position en direct pourra leur être envoyé.',
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      // Contact 1
                      Text('Contact de confiance 1',
                          style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: nameCtrl1,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Nom',
                          labelStyle: TextStyle(color: context.textSecondary),
                          prefixIcon:
                              Icon(Icons.person, color: context.primary),
                          focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.primary)),
                        ),
                      ),
                      TextField(
                        controller: phoneCtrl1,
                        keyboardType: TextInputType.phone,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Téléphone (ex: +336...)',
                          labelStyle: TextStyle(color: context.textSecondary),
                          prefixIcon: Icon(Icons.phone, color: context.primary),
                          focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.primary)),
                        ),
                      ),
                      const SizedBox(height: 24),
                      // Contact 2
                      Text('Contact de confiance 2',
                          style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: nameCtrl2,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Nom',
                          labelStyle: TextStyle(color: context.textSecondary),
                          prefixIcon:
                              Icon(Icons.person, color: context.primary),
                          focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.primary)),
                        ),
                      ),
                      TextField(
                        controller: phoneCtrl2,
                        keyboardType: TextInputType.phone,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Téléphone (ex: +336...)',
                          labelStyle: TextStyle(color: context.textSecondary),
                          prefixIcon: Icon(Icons.phone, color: context.primary),
                          focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.primary)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text('Annuler',
                      style: TextStyle(
                          color: context.textSecondary,
                          fontWeight: FontWeight.bold)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: context.primary),
                  onPressed: () async {
                    final contacts = <Map<String, String>>[];
                    if (nameCtrl1.text.trim().isNotEmpty &&
                        phoneCtrl1.text.trim().isNotEmpty) {
                      contacts.add({
                        'name': nameCtrl1.text.trim(),
                        'phone': phoneCtrl1.text.trim(),
                      });
                    }
                    if (nameCtrl2.text.trim().isNotEmpty &&
                        phoneCtrl2.text.trim().isNotEmpty) {
                      contacts.add({
                        'name': nameCtrl2.text.trim(),
                        'phone': phoneCtrl2.text.trim(),
                      });
                    }

                    await DatabaseService()
                        .saveEmergencyContacts(uid, contacts);

                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Contacts d\'urgence enregistrés avec succès'),
                          backgroundColor: Colors.green,
                        ),
                      );
                      Navigator.pop(dialogCtx);
                    }
                  },
                  child: const Text('Enregistrer',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showDeleteAccountDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: Colors.redAccent.withAlpha(50)),
        ),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: Colors.redAccent, size: 28),
            const SizedBox(width: 10),
            Text(
              'Suppression de compte',
              style: TextStyle(
                color: context.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: Text(
          'Attention : Cette action est irréversible. Toutes vos données personnelles, historique de courses et informations de compte seront définitivement supprimés.',
          style: TextStyle(color: context.textSecondary, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Annuler',
              style: TextStyle(
                  color: context.textSecondary, fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              elevation: 0,
            ),
            onPressed: () async {
              Navigator.pop(context); // fermer dialog
              final messenger = ScaffoldMessenger.of(context);
              try {
                // Simulation ou suppression réelle Firestore/Auth
                final user = FirebaseAuth.instance.currentUser;
                if (user != null) {
                  await user.delete();
                }
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Votre compte a été supprimé avec succès.'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text(
                        'Erreur : Re-connexion requise avant suppression.'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text('Supprimer définitivement',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showSupportDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
        title: Text(
          'Contacter le support',
          style: TextStyle(
              color: context.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Notre équipe est disponible 24h/7j pour répondre à vos questions.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.email_outlined, color: context.primary),
              title: Text('Email support',
                  style: TextStyle(color: context.textPrimary, fontSize: 14)),
              subtitle: Text('contact@gmhvtc.fr',
                  style: TextStyle(color: context.textSecondary, fontSize: 12)),
              onTap: () async {
                final uri = Uri(
                  scheme: 'mailto',
                  path: 'contact@gmhvtc.fr',
                  queryParameters: {'subject': 'Support Client GMH VTC'},
                );
                final launched =
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content:
                            Text('Impossible d\'ouvrir votre messagerie.')),
                  );
                }
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.phone_outlined, color: context.primary),
              title: Text('Téléphone support',
                  style: TextStyle(color: context.textPrimary, fontSize: 14)),
              subtitle: Text('+33 7 65 25 55 75',
                  style: TextStyle(color: context.textSecondary, fontSize: 12)),
              onTap: () async {
                final uri = Uri(scheme: 'tel', path: '+33765255575');
                final launched =
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Impossible de lancer l\'appel.')),
                  );
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Fermer',
                style: TextStyle(
                    color: context.primary, fontWeight: FontWeight.bold)),
          )
        ],
      ),
    );
  }

  void _showCGUDialog() {
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => const LegalScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Paramètres',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.w900,
            fontSize: 20,
          ),
        ),
        centerTitle: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // SECTION 1 : THÈME / APPARENCE
            _buildSectionHeader('Apparence'),
            _buildSettingsCard(
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: themePreferenceNotifier,
                  builder: (context, pref, _) {
                    final options = [
                      ('light', 'Clair', 'Toujours clair', Icons.light_mode, Colors.orangeAccent),
                      ('dark', 'Sombre', 'Toujours sombre', Icons.dark_mode, Colors.purpleAccent),
                      ('auto', 'Auto (jour / nuit)', 'Clair 7h–20h · Sombre 20h–7h', Icons.brightness_auto, Colors.teal),
                    ];
                    return Column(
                      children: options.map((opt) {
                        final isSelected = pref == opt.$1;
                        return RadioListTile<String>(
                          activeColor: context.primary,
                          secondary: Icon(opt.$4, color: opt.$5),
                          title: Text(
                            opt.$2,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            opt.$3,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                          value: opt.$1,
                          groupValue: pref,
                          onChanged: (val) {
                            if (val != null) {
                              applyThemePreference(val);
                            }
                          },
                          selected: isSelected,
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // SECTION 2 : NOTIFICATIONS
            _buildSectionHeader('Notifications'),
            _buildSettingsCard(
              children: [
                _buildSwitchTile(
                  icon: Icons.notifications_active_outlined,
                  iconColor: Colors.blueAccent,
                  title: 'Rappels de trajet',
                  subtitle: 'Être notifié avant l\'arrivée de mon chauffeur',
                  value: _notifReminders,
                  onChanged: (val) => setState(() => _notifReminders = val),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildSwitchTile(
                  icon: Icons.receipt_long_outlined,
                  iconColor: Colors.teal,
                  title: 'Factures & Reçus',
                  subtitle: 'Recevoir un compte-rendu après chaque trajet',
                  value: _notifInvoices,
                  onChanged: (val) => setState(() => _notifInvoices = val),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildSwitchTile(
                  icon: Icons.local_offer_outlined,
                  iconColor: Colors.pinkAccent,
                  title: 'Offres promotionnelles',
                  subtitle: 'Recevoir nos codes promos exclusifs',
                  value: _notifOffers,
                  onChanged: (val) => setState(() => _notifOffers = val),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // SECTION 3 : COMPTE & SÉCURITÉ
            _buildSectionHeader('Compte & Sécurité'),
            _buildSettingsCard(
              children: [
                _buildActionTile(
                  icon: Icons.person_outline,
                  iconColor: context.primary,
                  title: 'Modifier le profil',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ProfileScreen()),
                    );
                  },
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                CheckboxListTile(
                  secondary: Icon(Icons.pin_outlined, color: context.primary),
                  title: Text(
                    'Vérification par code PIN',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    'Afficher et demander un code à 4 chiffres au chauffeur avant le départ',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  activeColor: context.primary,
                  value: _requirePinCode,
                  onChanged: (val) => _togglePinSetting(val ?? false),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildActionTile(
                  icon: Icons.security,
                  iconColor: Colors.redAccent,
                  title: 'Contacts d\'urgence',
                  onTap: _showEmergencyContactsDialog,
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildActionTile(
                  icon: Icons.delete_outline,
                  iconColor: Colors.redAccent,
                  title: 'Supprimer mon compte',
                  textColor: Colors.redAccent,
                  onTap: _showDeleteAccountDialog,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // SECTION 4 : ASSISTANCE
            _buildSectionHeader('Assistance & Informations'),
            _buildSettingsCard(
              children: [
                _buildActionTile(
                  icon: Icons.help_outline,
                  iconColor: Colors.green,
                  title: 'Contacter l\'assistance',
                  onTap: _showSupportDialog,
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildActionTile(
                  icon: Icons.gavel,
                  iconColor: Colors.blueGrey,
                  title: 'Mentions Légales & CGU',
                  onTap: _showCGUDialog,
                ),
              ],
            ),
            const SizedBox(height: 32),

            // FOOTER VERSION
            Center(
              child: Column(
                children: [
                  Text(
                    'GMH VTC Client',
                    style: TextStyle(
                      color: context.textPrimary.withAlpha(150),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Version 1.0.0 • © 2026 GMH Tech',
                    style: TextStyle(
                      color: context.textSecondary.withAlpha(150),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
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

  Widget _buildSwitchTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: iconColor.withAlpha(20),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 14),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: context.textSecondary, fontSize: 11),
      ),
      trailing: Switch.adaptive(
        value: value,
        activeThumbColor: context.primary,
        onChanged: onChanged,
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    Color? textColor,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: iconColor.withAlpha(20),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: textColor ?? context.textPrimary,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
      trailing:
          Icon(Icons.chevron_right, color: context.textSecondary, size: 18),
    );
  }
}
