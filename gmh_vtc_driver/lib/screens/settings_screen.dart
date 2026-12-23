import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import 'profile_screen.dart';
import '../services/ride_alert_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Préférences Générales
  bool _radarSound = true;
  bool _reservationSound = true;
  bool _autoAccept = false;
  bool _vibrationEnabled = true;

  // Préférences de Navigation (Nouveau)
  String _selectedNavigation = 'Waze';
  final List<Map<String, dynamic>> _navigationApps = [
    {'id': 'In-App', 'name': 'Application Intégrée', 'icon': Icons.map},
    {'id': 'Google Maps', 'name': 'Google Maps', 'icon': Icons.directions},
    {'id': 'Waze', 'name': 'Waze GPS', 'icon': Icons.navigation},
  ];

  // Volume & Sons (Nouveau)
  double _notificationVolume = 0.8;
  String _selectedRingtone = 'GMH Horizon';
  final List<String> _ringtones = [
    'GMH Horizon',
    'Zen Wave',
    'Classic Bell',
    'Vibrant Pulse',
  ];

  @override
  void initState() {
    super.initState();
    _loadAlertPreferences();
  }

  Future<void> _loadAlertPreferences() async {
    final alertService = RideAlertService.instance;
    await alertService.loadPreferences();
    if (mounted) {
      setState(() {
        _radarSound = alertService.soundEnabled;
        _vibrationEnabled = alertService.vibrationEnabled;
        _notificationVolume = alertService.volume;
        _selectedRingtone = alertService.ringtone;
      });
    }
  }

  // Choix du Véhicule (Nouveau)
  String _selectedVehicle = 'Peugeot 508 Hybrid (AA-123-BB)';
  List<Map<String, dynamic>> _vehicles = [
    {
      'id': 'Peugeot 508 Hybrid (AA-123-BB)',
      'model': 'Peugeot 508 Hybrid',
      'plate': 'AA-123-BB',
      'category': 'Berline',
      'icon': Icons.directions_car,
    },
    {
      'id': 'Mercedes-Benz Classe V (CC-456-DD)',
      'model': 'Mercedes-Benz Classe V',
      'plate': 'CC-456-DD',
      'category': 'Van',
      'icon': Icons.airport_shuttle,
    },
    {
      'id': 'Tesla Model S Plaid (EE-789-FF)',
      'model': 'Tesla Model S Plaid',
      'plate': 'EE-789-FF',
      'category': 'VIP Premium',
      'icon': Icons.stars,
    },
  ];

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
            const Icon(
              Icons.warning_amber_rounded,
              color: Colors.redAccent,
              size: 28,
            ),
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
          'Attention : Cette action mettra fin à votre contrat GMH VTC. Toutes vos données d\'activité, historique de courses professionnelles et gains cumulés seront définitivement supprimés de nos serveurs actifs.',
          style: TextStyle(color: context.textSecondary, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Annuler',
              style: TextStyle(
                color: context.textSecondary,
                fontWeight: FontWeight.w600,
              ),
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
                final user = FirebaseAuth.instance.currentUser;
                if (user != null) {
                  await user.delete();
                }
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Votre compte Chauffeur a été supprimé.'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Erreur : Re-connexion requise avant suppression.',
                    ),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text(
              'Confirmer la suppression',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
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
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Text(
          'Assistance Chauffeur Pro',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ligne d\'assistance prioritaire dédiée exclusivement aux chauffeurs partenaires GMH.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.phone_in_talk, color: context.primary),
              title: Text(
                'Ligne Prioritaire (Tél)',
                style: TextStyle(color: context.textPrimary, fontSize: 14),
              ),
              subtitle: Text(
                '+33 7 65 25 55 75',
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
              onTap: () async {
                final uri = Uri(scheme: 'tel', path: '+33765255575');
                final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Impossible de lancer l\'appel.')),
                  );
                }
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.mail_outline, color: context.primary),
              title: Text(
                'Email Pro support',
                style: TextStyle(color: context.textPrimary, fontSize: 14),
              ),
              subtitle: Text(
                'contact@gmhmotors.fr',
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
              onTap: () async {
                final uri = Uri(
                  scheme: 'mailto',
                  path: 'contact@gmhmotors.fr',
                  queryParameters: {'subject': 'Support Chauffeur GMH VTC'},
                );
                final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Impossible d\'ouvrir votre messagerie.')),
                  );
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Fermer',
              style: TextStyle(
                color: context.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showCommissionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Text(
          'Grille Tarifaire & Commission',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildPricingRow('Commission GMH', 'Taux défini par GMH'),
              const Divider(),
              _buildPricingRow('Tarif de base (Berline)', '7.50 €'),
              _buildPricingRow('Tarif de base (Van)', '12.00 €'),
              const Divider(),
              _buildPricingRow('Majoration Heures de Pointe', 'Jusqu\'à x1.5'),
              const SizedBox(height: 12),
              Text(
                'Les transferts de course sont envoyés sur votre solde Stripe Connect. La date de versement bancaire dépend de votre calendrier Stripe et des vérifications de votre compte ; l’application ne garantit pas un jour fixe.',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Compris',
              style: TextStyle(
                color: context.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAddVehicleDialog() {
    final modelCtrl = TextEditingController();
    final plateCtrl = TextEditingController();
    String selectedCat = 'Berline';
    final categories = ['Berline', 'Van', 'VIP Premium'];

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: context.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: Text(
                'Ajouter un véhicule',
                style: TextStyle(
                  color: context.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: modelCtrl,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Modèle (ex: Audi A6)',
                        labelStyle: TextStyle(
                          color: context.textSecondary,
                          fontSize: 12,
                        ),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: context.divider),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: context.primary),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: plateCtrl,
                      textCapitalization: TextCapitalization.characters,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Immatriculation (ex: AA-123-BB)',
                        labelStyle: TextStyle(
                          color: context.textSecondary,
                          fontSize: 12,
                        ),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: context.divider),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: context.primary),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Gamme du Véhicule',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      dropdownColor: context.surface,
                      value: selectedCat,
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: context.divider),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: context.primary),
                        ),
                      ),
                      style: TextStyle(
                        color: context.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      items: categories
                          .map(
                            (cat) =>
                                DropdownMenuItem(value: cat, child: Text(cat)),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => selectedCat = val);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Annuler',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    final model = modelCtrl.text.trim();
                    final plate = plateCtrl.text.trim().toUpperCase();
                    if (model.isNotEmpty && plate.isNotEmpty) {
                      final newId = '$model ($plate)';
                      final icon = selectedCat == 'Van'
                          ? Icons.airport_shuttle
                          : (selectedCat == 'VIP Premium'
                                ? Icons.stars
                                : Icons.directions_car);

                      setState(() {
                        _vehicles.add({
                          'id': newId,
                          'model': model,
                          'plate': plate,
                          'category': selectedCat,
                          'icon': icon,
                        });
                        _selectedVehicle = newId;
                      });
                      Navigator.pop(context);
                    }
                  },
                  child: const Text(
                    'Ajouter',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildPricingRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: context.primary,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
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
          'Paramètres Chauffeur',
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
            // APPARENCE
            _buildSectionHeader('Apparence'),
            _buildSettingsCard(
              children: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeNotifier,
                  builder: (context, currentMode, _) {
                    final isDark = currentMode == ThemeMode.dark;
                    return ListTile(
                      leading: Icon(
                        isDark ? Icons.dark_mode : Icons.light_mode,
                        color: isDark
                            ? Colors.purpleAccent
                            : Colors.orangeAccent,
                      ),
                      title: Text(
                        'Mode Sombre',
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        isDark ? 'Activé' : 'Désactivé',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Switch.adaptive(
                        value: isDark,
                        activeThumbColor: context.primary,
                        onChanged: (val) {
                          themeNotifier.value = val
                              ? ThemeMode.dark
                              : ThemeMode.light;
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // SYSTEME DE NAVIGATION (Nouveau)
            _buildSectionHeader('Système de Navigation'),
            _buildSettingsCard(
              children: _navigationApps.map((app) {
                final isSelected = _selectedNavigation == app['id'];
                return Column(
                  children: [
                    RadioListTile<String>(
                      activeColor: context.primary,
                      secondary: Icon(
                        app['icon'] as IconData,
                        color: isSelected
                            ? context.primary
                            : context.textSecondary,
                      ),
                      title: Text(
                        app['name'] as String,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        isSelected
                            ? 'Sélectionné par défaut'
                            : 'Définir comme GPS principal',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      value: app['id'] as String,
                      groupValue: _selectedNavigation,
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedNavigation = val);
                        }
                      },
                    ),
                    if (app != _navigationApps.last)
                      Divider(color: context.divider.withAlpha(30), height: 1),
                  ],
                );
              }).toList(),
            ),
            const SizedBox(height: 24),

            // VOLUME & SONNERIE (Nouveau)
            _buildSectionHeader('Volume & Sons des Alertes'),
            _buildSettingsCard(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Volume des alertes',
                            style: TextStyle(
                              color: context.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            '${(_notificationVolume * 100).toInt()}%',
                            style: TextStyle(
                              color: context.primary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.volume_mute,
                            color: context.textSecondary,
                            size: 18,
                          ),
                          Expanded(
                            child: Slider(
                              value: _notificationVolume,
                              activeColor: context.primary,
                              inactiveColor: context.divider.withAlpha(50),
                              onChanged: (val) {
                                setState(() => _notificationVolume = val);
                                RideAlertService.instance.setVolume(val);
                              },
                            ),
                          ),
                          Icon(
                            Icons.volume_up,
                            color: context.primary,
                            size: 18,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                ListTile(
                  leading: Icon(Icons.music_note, color: Colors.blueAccent),
                  title: Text(
                    'Sonnerie d\'alerte',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    'Tonalité sélectionnée : $_selectedRingtone',
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  trailing: DropdownButton<String>(
                    dropdownColor: context.surface,
                    value: _selectedRingtone,
                    underline: const SizedBox(),
                    icon: Icon(
                      Icons.keyboard_arrow_down,
                      color: context.textSecondary,
                    ),
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    items: _ringtones.map((String ringtone) {
                      return DropdownMenuItem<String>(
                        value: ringtone,
                        child: Text(ringtone),
                      );
                    }).toList(),
                    onChanged: (String? newVal) {
                      if (newVal != null) {
                        setState(() => _selectedRingtone = newVal);
                        RideAlertService.instance.setRingtone(newVal);
                      }
                    },
                  ),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildSwitchTile(
                  icon: Icons.vibration,
                  iconColor: Colors.deepPurpleAccent,
                  title: 'Vibration',
                  subtitle:
                      'Faire vibrer le téléphone à la réception d\'une course',
                  value: _vibrationEnabled,
                  onChanged: (val) {
                    setState(() => _vibrationEnabled = val);
                    RideAlertService.instance.setVibrationEnabled(val);
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // CHOIX DU VÉHICULE ACTIF (Nouveau)
            _buildSectionHeader('Mon Véhicule Actif'),
            _buildSettingsCard(
              children: [
                ..._vehicles.map((v) {
                  final isSelected = _selectedVehicle == v['id'];
                  return Column(
                    children: [
                      ListTile(
                        onTap: () {
                          setState(() => _selectedVehicle = v['id'] as String);
                        },
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.primary.withAlpha(20)
                                : context.divider.withAlpha(20),
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusSm,
                            ),
                          ),
                          child: Icon(
                            v['icon'] as IconData,
                            color: isSelected
                                ? context.primary
                                : context.textSecondary,
                          ),
                        ),
                        title: Text(
                          v['model'] as String,
                          style: TextStyle(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${v['plate']} • Gamme ${v['category']}',
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle,
                                color: context.primary,
                                size: 22,
                              )
                            : Icon(
                                Icons.radio_button_unchecked,
                                color: context.textSecondary.withAlpha(100),
                                size: 20,
                              ),
                      ),
                      if (v != _vehicles.last)
                        Divider(
                          color: context.divider.withAlpha(30),
                          height: 1,
                        ),
                    ],
                  );
                }).toList(),
                Divider(color: context.divider.withAlpha(30), height: 1),
                ListTile(
                  onTap: _showAddVehicleDialog,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: context.primary.withAlpha(15),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Icon(Icons.add, color: context.primary, size: 20),
                  ),
                  title: Text(
                    'Ajouter un véhicule',
                    style: TextStyle(
                      color: context.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right,
                    color: context.primary,
                    size: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // OPTIONS DE RADAR & ALERTES
            _buildSectionHeader('Options du Radar & Alertes'),
            _buildSettingsCard(
              children: [
                _buildSwitchTile(
                  icon: Icons.volume_up_outlined,
                  iconColor: Colors.teal,
                  title: 'Sonnerie d\'alerte radar',
                  subtitle:
                      'Émettre un signal sonore lors d\'un radar immédiat',
                  value: _radarSound,
                  onChanged: (val) {
                    setState(() => _radarSound = val);
                    RideAlertService.instance.setSoundEnabled(val);
                  },
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildSwitchTile(
                  icon: Icons.calendar_month_outlined,
                  iconColor: Colors.orange,
                  title: 'Alertes Réservations',
                  subtitle:
                      'M\'avertir dès qu\'une course programmée est disponible',
                  value: _reservationSound,
                  onChanged: (val) => setState(() => _reservationSound = val),
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildSwitchTile(
                  icon: Icons.offline_bolt_outlined,
                  iconColor: Colors.blueAccent,
                  title: 'Acceptation Automatique',
                  subtitle:
                      'Accepter automatiquement les demandes prioritaires',
                  value: _autoAccept,
                  onChanged: (val) => setState(() => _autoAccept = val),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // COMPTE & STATUT
            _buildSectionHeader('Mon Compte & Statut'),
            _buildSettingsCard(
              children: [
                _buildActionTile(
                  icon: Icons.person_outline,
                  iconColor: context.primary,
                  title: 'Profil professionnel',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ProfileScreen()),
                    );
                  },
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildActionTile(
                  icon: Icons.delete_outline,
                  iconColor: Colors.redAccent,
                  title: 'Supprimer mon compte Chauffeur',
                  textColor: Colors.redAccent,
                  onTap: _showDeleteAccountDialog,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ASSISTANCE & TARIFS
            _buildSectionHeader('Assistance Professionnelle'),
            _buildSettingsCard(
              children: [
                _buildActionTile(
                  icon: Icons.support_agent,
                  iconColor: Colors.green,
                  title: 'Assistance Chauffeur 24/7',
                  onTap: _showSupportDialog,
                ),
                Divider(color: context.divider.withAlpha(30), height: 1),
                _buildActionTile(
                  icon: Icons.euro_symbol,
                  iconColor: Colors.blueGrey,
                  title: 'Tarifs, Commission & Versements',
                  onTap: _showCommissionsDialog,
                ),
              ],
            ),
            const SizedBox(height: 32),

            // FOOTER VERSION
            Center(
              child: Column(
                children: [
                  Text(
                    'GMH VTC Driver',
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
      child: Column(children: children),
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
          fontSize: 14,
        ),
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
      trailing: Icon(
        Icons.chevron_right,
        color: context.textSecondary,
        size: 18,
      ),
    );
  }
}
