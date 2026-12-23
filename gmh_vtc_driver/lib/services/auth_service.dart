import 'package:firebase_auth/firebase_auth.dart';
import 'database_service.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Stream<User?> get authStateChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  /// Connexion avec email/mot de passe
  Future<UserCredential> signIn(String email, String password) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      await DatabaseService().createDriverProfile(credential.user!.uid, email);
      return credential;
    } on FirebaseAuthException catch (e) {
      throw _mapFirebaseError(e.code);
    }
  }

  /// Inscription chauffeur avec email/mot de passe + infos profil
  Future<UserCredential> signUp({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    required String phone,
    String vtcCardNumber = '',
    Map<String, String>? documentsUrls,
    Map<String, dynamic>? vehicleInfo,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = credential.user!;

      // Mettre à jour le displayName
      await user.updateDisplayName('$firstName $lastName');

      // Envoyer l'email de vérification
      if (!user.emailVerified) {
        await user.sendEmailVerification();
      }

      // Créer le profil Firestore complet
      await DatabaseService().createDriverProfileFull(
        uid: user.uid,
        email: email,
        firstName: firstName,
        lastName: lastName,
        phone: phone,
        vtcCardNumber: vtcCardNumber,
        documentsUrls: documentsUrls,
        vehicleInfo: vehicleInfo,
      );

      return credential;
    } on FirebaseAuthException catch (e) {
      throw _mapFirebaseError(e.code);
    }
  }

  /// Réinitialiser le mot de passe
  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw _mapFirebaseError(e.code);
    }
  }

  /// Renvoyer l'email de vérification
  Future<void> resendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user != null && !user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  /// Déconnexion
  Future<void> signOut() async {
    await _auth.signOut();
  }

  /// Mapper les codes d'erreur Firebase → messages français clairs
  String _mapFirebaseError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'Aucun compte trouvé avec cet email.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Mot de passe incorrect.';
      case 'email-already-in-use':
        return 'Cet email est déjà utilisé par un autre compte.';
      case 'invalid-email':
        return 'L\'adresse email n\'est pas valide.';
      case 'weak-password':
        return 'Le mot de passe doit contenir au moins 6 caractères.';
      case 'user-disabled':
        return 'Ce compte a été désactivé. Contactez le support.';
      case 'too-many-requests':
        return 'Trop de tentatives. Veuillez réessayer dans quelques minutes.';
      case 'operation-not-allowed':
        return 'Cette méthode de connexion n\'est pas activée.';
      case 'network-request-failed':
        return 'Erreur de connexion réseau. Vérifiez votre connexion internet.';
      default:
        return 'Une erreur est survenue ($code). Veuillez réessayer.';
    }
  }
}
