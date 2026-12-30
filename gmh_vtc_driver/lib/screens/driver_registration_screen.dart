import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/storage_service.dart';
import 'driver_home_screen.dart';
import 'legal_screen.dart';
import 'pending_approval_screen.dart';
import 'stripe_payout_setup_screen.dart';
import '../widgets/premium_button.dart';
import '../widgets/premium_card.dart';
import '../widgets/premium_text_field.dart';
import 'login_screen.dart';

class PickedDoc {
  final Uint8List bytes;
  final String extension;
  PickedDoc(this.bytes, this.extension);
}

class DriverRegistrationScreen extends StatefulWidget {
  const DriverRegistrationScreen({super.key});

  @override
  State<DriverRegistrationScreen> createState() =>
      _DriverRegistrationScreenState();
}

class _DriverRegistrationScreenState extends State<DriverRegistrationScreen> {
  int _currentStep = 0;
  bool _isLoading = false;
  bool _isAlreadyLoggedIn = false;

  final _authService = AuthService();
  final StorageService _storageService = StorageService();

  // Step 1: Infos
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _vtcCardController = TextEditingController();
  bool _obscurePassword = true;

  // Step 3: Vehicule
  final _vehicleBrandController = TextEditingController();
  final _vehicleModelController = TextEditingController();
  final _vehicleRegistrationController = TextEditingController();

  // Step 4: CGU
  bool _acceptCGU = false;

  // Documents state
  final Map<String, PickedDoc?> _documents = {
    'id_recto': null,
    'id_verso': null,
    'photo': null,
    'vtc_recto': null,
    'vtc_verso': null,
    'license_recto': null,
    'license_verso': null,
    'rir': null,
    'carte_grise': null,
    'assurance': null,
    'car_photo': null,
  };

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      _isAlreadyLoggedIn = true;
      _emailController.text = user.email ?? '';
      _loadExistingData(user.uid);
    }
  }

  Future<void> _loadExistingData(String uid) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .get();
      if (doc.exists && mounted) {
        final data = doc.data()!;
        setState(() {
          _firstNameController.text = data['firstName'] ?? '';
          _lastNameController.text = data['lastName'] ?? '';
          _phoneController.text = data['phone'] ?? '';
          _vtcCardController.text = data['vtcCardNumber'] ?? '';

          if (data['vehicleDetails'] != null) {
            _vehicleBrandController.text =
                data['vehicleDetails']['brand'] ?? '';
            _vehicleModelController.text =
                data['vehicleDetails']['model'] ?? '';
            _vehicleRegistrationController.text =
                data['vehicleDetails']['registration'] ?? '';
          }
        });
      } else {
        // Fallback to check users collection if they registered via client app
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .get();
        if (userDoc.exists && mounted) {
          final data = userDoc.data()!;
          setState(() {
            _firstNameController.text = data['firstName'] ?? '';
            _lastNameController.text = data['lastName'] ?? '';
            _phoneController.text = data['phone'] ?? '';
          });
        }
      }
    } catch (e) {
      // Ignore errors silently for prefilling
    }
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _vtcCardController.dispose();
    _vehicleBrandController.dispose();
    _vehicleModelController.dispose();
    _vehicleRegistrationController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(String docKey) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );

    if (pickedFile != null) {
      final bytes = await pickedFile.readAsBytes();
      setState(() {
        _documents[docKey] = PickedDoc(bytes, '.jpg');
      });
    }
  }

  Future<void> _pickFile(String docKey) async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'png', 'jpeg'],
      withData: true, // Need this for web
    );

    if (result != null && result.files.single.bytes != null) {
      final bytes = result.files.single.bytes!;
      final ext = '.${result.files.single.extension ?? 'pdf'}';
      setState(() {
        _documents[docKey] = PickedDoc(bytes, ext);
      });
    }
  }

  void _showDocumentOptions(
    String docKey,
    String title,
    String placeholderImg,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/images/$placeholderImg',
                height: 150,
                fit: BoxFit.cover,
                errorBuilder: (c, e, s) => const SizedBox(
                  height: 150,
                  child: Center(
                    child: Icon(Icons.image, size: 50, color: Colors.grey),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Exemple de document attendu. Assurez-vous qu\'il est bien lisible.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 24),
            PremiumButton(
              icon: Icons.camera_alt,
              text: 'Prendre/Choisir une photo',
              onPressed: () {
                Navigator.pop(context);
                _pickImage(docKey);
              },
            ),
            const SizedBox(height: 12),
            PremiumButton(
              icon: Icons.picture_as_pdf,
              text: 'Choisir un fichier (PDF, etc.)',
              isSecondary: true,
              onPressed: () {
                Navigator.pop(context);
                _pickFile(docKey);
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  bool _isStepValid(int step) {
    if (step == 0) {
      if (_firstNameController.text.trim().isEmpty ||
          _lastNameController.text.trim().isEmpty ||
          _emailController.text.trim().isEmpty ||
          _phoneController.text.trim().isEmpty)
        return false;
      if (!_isAlreadyLoggedIn) {
        if (_passwordController.text != _confirmPasswordController.text ||
            _passwordController.text.length < 6)
          return false;
      }
      return true;
    } else if (step == 1) {
      return _documents['id_recto'] != null &&
          _documents['id_verso'] != null &&
          _documents['photo'] != null &&
          _documents['vtc_recto'] != null &&
          _documents['vtc_verso'] != null &&
          _documents['license_recto'] != null &&
          _documents['license_verso'] != null &&
          _documents['rir'] != null;
    } else if (step == 2) {
      if (_vehicleBrandController.text.trim().isEmpty ||
          _vehicleModelController.text.trim().isEmpty ||
          _vehicleRegistrationController.text.trim().isEmpty)
        return false;
      return _documents['carte_grise'] != null &&
          _documents['assurance'] != null &&
          _documents['car_photo'] != null;
    } else if (step == 3) {
      return _acceptCGU;
    }
    return false;
  }

  Future<void> _submitOnboarding() async {
    if (!_isStepValid(3)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Veuillez fournir tous les documents requis et accepter les CGU.',
          ),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      String uid;

      if (!_isAlreadyLoggedIn) {
        // 1. Create Auth Account
        final credential = await _authService.signUp(
          email: _emailController.text.trim(),
          password: _passwordController.text.trim(),
          firstName: _firstNameController.text.trim(),
          lastName: _lastNameController.text.trim(),
          phone: _phoneController.text.trim(),
          vtcCardNumber: _vtcCardController.text.trim(),
        );
        uid = credential.user!.uid;
      } else {
        uid = FirebaseAuth.instance.currentUser!.uid;
        // Update users/{uid} only if a client profile already exists,
        // so driver onboarding never triggers the client welcome email.
        final userDocRef = FirebaseFirestore.instance.collection('users').doc(uid);
        final userDoc = await userDocRef.get();
        if (userDoc.exists) {
          await userDocRef.update({
            'firstName': _firstNameController.text.trim(),
            'lastName': _lastNameController.text.trim(),
            'phone': _phoneController.text.trim(),
          });
        }
      }

      // Storage rules check the Firestore driver status. Ensure that the
      // pending profile exists before uploading the required documents.
      final driverProfileRef = FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid);
      final existingDriverProfile = await driverProfileRef.get();
      final existingDriverData = existingDriverProfile.data();
      final driverStatus =
          existingDriverData?['status'] as String? ?? 'pending_approval';
      if (!existingDriverProfile.exists) {
        await driverProfileRef.set({
          'email': _emailController.text.trim(),
          'role': 'driver',
          'firstName': _firstNameController.text.trim(),
          'lastName': _lastNameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'vtcCardNumber': _vtcCardController.text.trim(),
          'approved': false,
          'status': driverStatus,
          'vehicleCategories': ['Éco'],
          'profileCompleted': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      Map<String, String> uploadedUrls = {};

      // 2. Upload all documents sequentially
      for (final doc in _documents.entries) {
        if (doc.value != null) {
          String url = await _storageService.uploadDriverDocument(
            uid: uid,
            docType: doc.key,
            fileBytes: doc.value!.bytes,
            extension: doc.value!.extension,
          );
          uploadedUrls[doc.key] = url;
        }
      }

      // 3. Update Firestore profile
      Map<String, dynamic> vehicleInfo = {
        'brand': _vehicleBrandController.text.trim(),
        'model': _vehicleModelController.text.trim(),
        'registration': _vehicleRegistrationController.text.trim(),
      };

      await driverProfileRef.set({
        'firstName': _firstNameController.text.trim(),
        'lastName': _lastNameController.text.trim(),
        'email': _emailController.text.trim(),
        'phone': _phoneController.text.trim(),
        'vtcCardNumber': _vtcCardController.text.trim(),
        'documents': uploadedUrls,
        'vehicleDetails': vehicleInfo,
        'vehicle': '${vehicleInfo['brand']} ${vehicleInfo['model']}',
        if (existingDriverData?['vehicleCategories'] == null ||
            (existingDriverData?['vehicleCategories'] is List &&
                (existingDriverData!['vehicleCategories'] as List).isEmpty))
          'vehicleCategories': ['Éco'],
        'cguAccepted': _acceptCGU,
        'status': driverStatus,
        'hasCompletedOnboarding': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await DatabaseService().syncPublicDriverProfile(uid);

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => StripePayoutSetupScreen(
              nextScreen: driverStatus == 'approved'
                  ? const DriverHomeScreen()
                  : const PendingApprovalScreen(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildDocUploader(String title, String docKey, String placeholderImg) {
    final docData = _documents[docKey];
    final hasFile = docData != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: PremiumCard(
        onTap: () => _showDocumentOptions(docKey, title, placeholderImg),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 80,
              height: 60,
              decoration: BoxDecoration(
                color: context.bg,
                borderRadius: BorderRadius.circular(8),
                image: (hasFile && docData.extension != '.pdf')
                    ? DecorationImage(
                        image: MemoryImage(docData.bytes),
                        fit: BoxFit.cover,
                      )
                    : DecorationImage(
                        image: AssetImage('assets/images/$placeholderImg'),
                        fit: BoxFit.cover,
                        opacity: 0.5,
                      ),
              ),
              child: (hasFile && docData.extension == '.pdf')
                  ? const Icon(
                      Icons.picture_as_pdf,
                      color: Colors.redAccent,
                      size: 30,
                    )
                  : (!hasFile
                        ? const Icon(
                            Icons.upload_file,
                            color: Colors.white,
                            size: 20,
                          )
                        : null),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasFile ? 'Document sélectionné' : 'Appuyez pour uploader',
                    style: TextStyle(
                      color: hasFile ? AppTheme.success : context.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              hasFile ? Icons.check_circle : Icons.chevron_right,
              color: hasFile ? AppTheme.success : context.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: Text(
          'Inscription Chauffeur',
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: context.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: context.textPrimary),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            tooltip: 'Se déconnecter',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (context.mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                  (route) => false,
                );
              }
            },
          ),
        ],
      ),
      body: _isLoading
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: context.primary),
                  const SizedBox(height: 20),
                  Text(
                    'Création du compte et envoi des documents...',
                    style: TextStyle(color: context.textPrimary),
                  ),
                ],
              ),
            )
          : Stepper(
              currentStep: _currentStep,
              type: StepperType.vertical,
              onStepContinue: () {
                if (_isStepValid(_currentStep)) {
                  if (_currentStep < 3) {
                    setState(() => _currentStep += 1);
                  } else {
                    _submitOnboarding();
                  }
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Veuillez compléter cette étape correctement.',
                      ),
                    ),
                  );
                }
              },
              onStepCancel: () {
                if (_currentStep > 0) {
                  setState(() => _currentStep -= 1);
                }
              },
              controlsBuilder: (context, details) {
                return Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: PremiumButton(
                          text: _currentStep == 3
                              ? 'Soumettre le dossier'
                              : 'Continuer',
                          onPressed: details.onStepContinue ?? () {},
                        ),
                      ),
                      if (_currentStep > 0) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: PremiumButton(
                            text: 'Retour',
                            isSecondary: true,
                            onPressed: details.onStepCancel ?? () {},
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              steps: [
                Step(
                  title: Text(
                    'Informations Personnelles',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  isActive: _currentStep >= 0,
                  content: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: PremiumTextField(
                              hintText: 'Prénom *',
                              controller: _firstNameController,
                              prefixIcon: Icons.person,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: PremiumTextField(
                              hintText: 'Nom *',
                              controller: _lastNameController,
                              prefixIcon: Icons.person_outline,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      PremiumTextField(
                        hintText: 'Email *',
                        controller: _emailController,
                        prefixIcon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),
                      PremiumTextField(
                        hintText: 'Téléphone *',
                        controller: _phoneController,
                        prefixIcon: Icons.phone,
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 12),
                      PremiumTextField(
                        hintText: 'N° Carte VTC *',
                        controller: _vtcCardController,
                        prefixIcon: Icons.badge_outlined,
                      ),
                      if (!_isAlreadyLoggedIn) ...[
                        const SizedBox(height: 12),
                        PremiumTextField(
                          hintText: 'Mot de passe *',
                          controller: _passwordController,
                          prefixIcon: Icons.lock_outline,
                          obscureText: _obscurePassword,
                          suffixIcon: _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                          onSuffixTap: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                        const SizedBox(height: 12),
                        PremiumTextField(
                          hintText: 'Confirmer mot de passe *',
                          controller: _confirmPasswordController,
                          prefixIcon: Icons.lock_outline,
                          obscureText: _obscurePassword,
                        ),
                      ],
                    ],
                  ),
                ),
                Step(
                  title: Text(
                    'Documents Chauffeur',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  isActive: _currentStep >= 1,
                  content: Column(
                    children: [
                      _buildDocUploader(
                        'Pièce d\'identité (Recto)',
                        'id_recto',
                        'id_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Pièce d\'identité (Verso)',
                        'id_verso',
                        'id_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Selfie photo clair (visage découvert, sans lunettes)',
                        'photo',
                        'id_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Carte VTC (Recto)',
                        'vtc_recto',
                        'vtc_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Carte VTC (Verso)',
                        'vtc_verso',
                        'vtc_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Permis de conduire (Recto)',
                        'license_recto',
                        'license_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Permis de conduire (Verso)',
                        'license_verso',
                        'license_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Relevé d\'Information (RIR)',
                        'rir',
                        'rir_placeholder.png',
                      ),
                    ],
                  ),
                ),
                Step(
                  title: Text(
                    'Véhicule & Documents',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  isActive: _currentStep >= 2,
                  content: Column(
                    children: [
                      PremiumTextField(
                        hintText: 'Marque (ex: Mercedes)',
                        controller: _vehicleBrandController,
                        prefixIcon: Icons.directions_car,
                      ),
                      const SizedBox(height: 12),
                      PremiumTextField(
                        hintText: 'Modèle (ex: Classe E)',
                        controller: _vehicleModelController,
                        prefixIcon: Icons.car_rental,
                      ),
                      const SizedBox(height: 12),
                      PremiumTextField(
                        hintText: 'Immatriculation',
                        controller: _vehicleRegistrationController,
                        prefixIcon: Icons.pin,
                      ),
                      const SizedBox(height: 20),
                      _buildDocUploader(
                        'Carte Grise',
                        'carte_grise',
                        'car_registration_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Assurance (Circulation/RC Pro)',
                        'assurance',
                        'car_registration_placeholder.png',
                      ),
                      _buildDocUploader(
                        'Photo de face du véhicule',
                        'car_photo',
                        'car_photo_placeholder.png',
                      ),
                    ],
                  ),
                ),
                Step(
                  title: Text(
                    'Conditions Générales',
                    style: TextStyle(
                      color: context.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  isActive: _currentStep >= 3,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline, color: Colors.amber),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Vos documents seront vérifiés par notre équipe. L\'activation de votre compte peut prendre jusqu\'à 48h.',
                                style: TextStyle(
                                  color: context.textPrimary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.blueAccent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.blueAccent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.account_balance_outlined,
                              color: Colors.blueAccent,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Étape suivante : vous renseignerez votre RIB directement sur la page sécurisée Stripe pour recevoir vos futurs versements.',
                                style: TextStyle(
                                  color: context.textPrimary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      CheckboxListTile(
                        value: _acceptCGU,
                        onChanged: (val) =>
                            setState(() => _acceptCGU = val ?? false),
                        title: GestureDetector(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const LegalScreen(),
                            ),
                          ),
                          child: RichText(
                            text: TextSpan(
                              style: TextStyle(
                                color: context.textPrimary,
                                fontSize: 13,
                              ),
                              children: [
                                const TextSpan(text: 'J\'accepte les '),
                                TextSpan(
                                  text: 'Conditions Générales',
                                  style: TextStyle(
                                    color: context.primary,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                                const TextSpan(
                                  text:
                                      ' et certifie l\'exactitude des informations fournies.',
                                ),
                              ],
                            ),
                          ),
                        ),
                        activeColor: context.primary,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
