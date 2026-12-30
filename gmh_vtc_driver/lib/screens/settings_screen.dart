import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import 'profile_screen.dart';
import '../services/navigation_service.dart';
import '../services/ride_alert_service.dart';
import '../services/storage_service.dart';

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
  bool _requirePinCode = false;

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
    final navApp = await NavigationService.getPreferredApp();
    bool requirePin = false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('drivers')
            .doc(uid)
            .get();
        requirePin = doc.data()?['requirePinCode'] == true;
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _radarSound = alertService.soundEnabled;
        _vibrationEnabled = alertService.vibrationEnabled;
        _notificationVolume = alertService.volume;
        _selectedRingtone = alertService.ringtone;
        _selectedNavigation = navApp;
        _requirePinCode = requirePin;
      });
    }
  }

  Future<void> _togglePinSetting(bool value) async {
    setState(() => _requirePinCode = value);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .set({'requirePinCode': value}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Erreur mise à jour code PIN: $e');
    }
  }

  // Véhicule actif (chargé depuis Firestore drivers/{uid}/vehicles)
  String _selectedVehicle = '';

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
                'contact@gmhvtc.fr',
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
              onTap: () async {
                final uri = Uri(
                  scheme: 'mailto',
                  path: 'contact@gmhvtc.fr',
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
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final brandCtrl = TextEditingController();
    final modelCtrl = TextEditingController();
    final plateCtrl = TextEditingController();
    String selectedCat = 'Éco';
    final categories = ['Éco', 'Élec', 'Confort', 'Premium', 'Van'];
    final Map<String, PlatformFile?> pickedDocs = {
      'carte_grise': null,
      'assurance_onereuse': null,
      'macaron': null,
      'car_photo': null,
    };
    const docLabels = {
      'carte_grise': 'Carte grise *',
      'assurance_onereuse': 'Assurance à titre onéreux *',
      'macaron': 'Macaron VTC *',
      'car_photo': 'Photo du véhicule *',
    };
    bool isUploading = false;

    showDialog(
      context: context,
      barrierDismissible: !isUploading,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> pickDoc(String key) async {
              final res = await FilePicker.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
                withData: true,
              );
              if (res != null && res.files.single.bytes != null) {
                setDialogState(() => pickedDocs[key] = res.files.single);
              }
            }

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
                    Text(
                      'Votre véhicule sera envoyé à l’administration pour validation avant de pouvoir être utilisé.',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: brandCtrl,
                      decoration: InputDecoration(
                        labelText: 'Marque * (ex: Mercedes)',
                        labelStyle: TextStyle(color: context.textSecondary, fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: modelCtrl,
                      decoration: InputDecoration(
                        labelText: 'Modèle * (ex: Classe E)',
                        labelStyle: TextStyle(color: context.textSecondary, fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: plateCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'Immatriculation * (ex: AA-123-BB)',
                        labelStyle: TextStyle(color: context.textSecondary, fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Catégorie demandée',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      dropdownColor: context.surface,
                      value: selectedCat,
                      items: categories
                          .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => selectedCat = val);
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Pièces justificatives obligatoires',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...docLabels.entries.map((entry) {
                      final file = pickedDocs[entry.key];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          file != null ? Icons.check_circle : Icons.upload_file,
                          color: file != null ? Colors.green : context.primary,
                        ),
                        title: Text(
                          entry.value,
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          file != null ? file.name : 'PDF, JPG ou PNG (max 10 Mo)',
                          style: TextStyle(color: context.textSecondary, fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: isUploading ? null : () => pickDoc(entry.key),
                      );
                    }),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isUploading ? null : () => Navigator.pop(dialogCtx),
                  child: Text(
                    'Annuler',
                    style: TextStyle(color: context.textSecondary, fontWeight: FontWeight.w600),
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
                  onPressed: isUploading
                      ? null
                      : () async {
                          final brand = brandCtrl.text.trim();
                          final model = modelCtrl.text.trim();
                          final plate = plateCtrl.text.trim().toUpperCase();
                          final missingDoc = pickedDocs.values.any((f) => f == null || f.bytes == null);
                          if (brand.isEmpty || model.isEmpty || plate.isEmpty || missingDoc) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Veuillez remplir tous les champs et fournir les 4 documents requis.'),
                                backgroundColor: Colors.orange,
                              ),
                            );
                            return;
                          }
                          setDialogState(() => isUploading = true);
                          try {
                            final vehicleRef = FirebaseFirestore.instance
                                .collection('drivers')
                                .doc(user.uid)
                                .collection('vehicles')
                                .doc();
                            final storage = StorageService();
                            final Map<String, String> urls = {};
                            for (final entry in pickedDocs.entries) {
                              final f = entry.value!;
                              final ext = '.${(f.extension ?? 'jpg').toLowerCase()}';
                              urls[entry.key] = await storage.uploadDriverDocument(
                                uid: user.uid,
                                docType: 'vehicle_${vehicleRef.id}_${entry.key}',
                                fileBytes: f.bytes!,
                                extension: ext,
                              );
                            }
                            await vehicleRef.set({
                              'brand': brand,
                              'model': model,
                              'registration': plate,
                              'category': selectedCat,
                              'documents': urls,
                              'status': 'pending',
                              'createdAt': FieldValue.serverTimestamp(),
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text('Véhicule envoyé pour validation par l’administrateur.'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          } catch (e) {
                            setDialogState(() => isUploading = false);
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text('Erreur lors de l’envoi : $e'),
                                  backgroundColor: Colors.redAccent,
                                ),
                              );
                            }
                          }
                        },
                  child: Text(
                    isUploading ? 'Envoi…' : 'Soumettre',
                    style: const TextStyle(fontWeight: FontWeight.bold),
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
                          NavigationService.setPreferredApp(val);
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

            // CHOIX DU VÉHICULE ACTIF (Temps réel depuis Firestore)
            _buildSectionHeader('Mes Véhicules'),
            _buildSettingsCard(
              children: [
                if (FirebaseAuth.instance.currentUser != null)
                  StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: FirebaseFirestore.instance
                        .collection('drivers')
                        .doc(FirebaseAuth.instance.currentUser!.uid)
                        .collection('vehicles')
                        .orderBy('createdAt', descending: true)
                        .snapshots(),
                    builder: (context, snap) {
                      final docs = snap.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Aucun véhicule supplémentaire ajouté. Ajoutez un véhicule avec ses pièces justificatives pour le faire valider.',
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: docs.map((docSnap) {
                          final v = docSnap.data();
                          final id = docSnap.id;
                          final status = (v['status'] as String?) ?? 'pending';
                          final isApproved = status == 'approved';
                          final isSelected = isApproved && _selectedVehicle == id;
                          final label = '${v['brand'] ?? ''} ${v['model'] ?? ''}'.trim();
                          final cat = (v['category'] as String?) ?? 'Éco';
                          final plate = (v['registration'] as String?) ?? '';
                          final statusLabel = isApproved
                              ? 'Validé'
                              : (status == 'rejected' ? 'Refusé' : 'En attente de validation');
                          final statusColor = isApproved
                              ? Colors.green
                              : (status == 'rejected' ? Colors.redAccent : Colors.orange);
                          return ListTile(
                            onTap: isApproved
                                ? () async {
                                    setState(() => _selectedVehicle = id);
                                    final uid = FirebaseAuth.instance.currentUser?.uid;
                                    if (uid != null) {
                                      await FirebaseFirestore.instance
                                          .collection('drivers')
                                          .doc(uid)
                                          .update({
                                            'vehicle': label.isEmpty ? 'Berline' : label,
                                            'updatedAt': FieldValue.serverTimestamp(),
                                          });
                                    }
                                  }
                                : () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          status == 'rejected'
                                              ? 'Ce véhicule a été refusé par l’administration.'
                                              : 'Ce véhicule doit être validé par l’administration avant utilisation.',
                                        ),
                                        backgroundColor: Colors.orange,
                                      ),
                                    );
                                  },
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? context.primary.withAlpha(20)
                                    : context.divider.withAlpha(20),
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                              ),
                              child: Icon(
                                cat == 'Van' ? Icons.airport_shuttle : Icons.directions_car,
                                color: isSelected ? context.primary : context.textSecondary,
                              ),
                            ),
                            title: Text(
                              label.isEmpty ? 'Véhicule' : label,
                              style: TextStyle(
                                color: context.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              '$plate • $cat • $statusLabel',
                              style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            trailing: isSelected
                                ? Icon(Icons.check_circle, color: context.primary, size: 22)
                                : Icon(
                                    isApproved ? Icons.radio_button_unchecked : Icons.lock_outline,
                                    color: context.textSecondary.withAlpha(140),
                                    size: 20,
                                  ),
                          );
                        }).toList(),
                      );
                    },
                  ),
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
                    'Demander le code à 4 chiffres du passager avant de démarrer',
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
