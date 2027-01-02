import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'history_screen.dart';
import 'payment_methods_screen.dart';
import 'profile_screen.dart';
import 'support_screen.dart';
import 'diagnostics_screen.dart';
import 'tutorials_screen.dart';

class _HelpTopic {
  final String category;
  final String question;
  final String answer;
  final String keywords;

  const _HelpTopic(this.category, this.question, this.answer, this.keywords);
}

const _categories = <(String, IconData)>[
  ('Courses', Icons.directions_car_outlined),
  ('Paiements', Icons.credit_card_outlined),
  ('Compte', Icons.person_outline),
  ('Objets perdus', Icons.work_outline),
  ('Sécurité', Icons.health_and_safety_outlined),
];

const _topics = <_HelpTopic>[
  _HelpTopic(
      'Courses',
      'Comment commander une course ?',
      'Depuis la carte, recherchez votre destination, vérifiez le point de départ et choisissez une catégorie de véhicule. Vérifiez le prix et le moyen de paiement avant de commander.',
      'réserver trajet adresse départ destination véhicule'),
  _HelpTopic(
      'Courses',
      'Comment annuler une course ?',
      'Ouvrez la course en cours et utilisez l’option d’annulation si elle est disponible. Consultez les éventuels frais affichés avant de confirmer.',
      'annulation frais chauffeur'),
  _HelpTopic(
      'Courses',
      'Mon trajet ou mon chauffeur ne s’affiche pas',
      'Vérifiez votre connexion et les autorisations de localisation de l’application. Revenez à la course en cours. Si le problème persiste, contactez l’assistance avec la référence de la course.',
      'carte gps position suivi itinéraire'),
  _HelpTopic(
      'Courses',
      'Comment signaler un problème sur une course ?',
      'Ouvrez Mes courses, sélectionnez la course concernée et utilisez l’option de signalement. Vous pouvez aussi envoyer une demande à l’assistance.',
      'réclamation historique retard itinéraire'),
  _HelpTopic(
      'Paiements',
      'Comment retrouver mon reçu ?',
      'Ouvrez Mes courses et sélectionnez la course terminée pour consulter les détails et les options de reçu disponibles.',
      'facture justificatif historique'),
  _HelpTopic(
      'Paiements',
      'Comment changer mon moyen de paiement ?',
      'Ouvrez Moyen de paiement depuis le menu pour consulter vos moyens de paiement. Vérifiez votre choix avant de commander.',
      'carte espèces argent'),
  _HelpTopic(
      'Paiements',
      'Le montant facturé me semble incorrect',
      'Consultez les détails de la course dans Mes courses. Si le montant reste incorrect, contactez l’assistance en indiquant la course et le montant concerné.',
      'prix tarif remboursement débit facture'),
  _HelpTopic(
      'Paiements',
      'Mon paiement ne fonctionne pas',
      'Vérifiez les informations de paiement et votre connexion. Si le paiement reste impossible, contactez votre banque ou l’assistance en précisant le message affiché.',
      'carte refusée erreur paiement'),
  _HelpTopic(
      'Compte',
      'Comment modifier mes informations ?',
      'Ouvrez Mon profil depuis le menu pour consulter et modifier les informations disponibles, puis enregistrez vos changements.',
      'nom email téléphone identité'),
  _HelpTopic(
      'Compte',
      'Je ne peux pas me connecter',
      'Depuis l’écran de connexion, utilisez l’option de mot de passe oublié. Vérifiez aussi les courriers indésirables si vous ne recevez pas le message.',
      'identifiant mot de passe oublié connexion'),
  _HelpTopic(
      'Objets perdus',
      'J’ai oublié un objet dans un véhicule',
      'Contactez l’assistance en indiquant la course, la date et une description de l’objet. Notre équipe pourra vous aider à retrouver la course concernée.',
      'oublié téléphone sac portefeuille chauffeur'),
  _HelpTopic(
      'Sécurité',
      'Je souhaite signaler un incident',
      'En cas de danger immédiat, appelez les services d’urgence au 112. Pour signaler un incident lié à une course, contactez ensuite l’assistance en indiquant la référence de la course.',
      'urgence danger comportement accident signalement'),
];

String _normalizeHelp(String value) {
  const accents = {
    'àáâäãå': 'a',
    'ç': 'c',
    'èéêë': 'e',
    'ìíîï': 'i',
    'òóôöõ': 'o',
    'ùúûü': 'u',
    'ÿ': 'y',
    'œ': 'oe',
  };
  var result = value.toLowerCase();
  for (final entry in accents.entries) {
    for (final character in entry.key.split('')) {
      result = result.replaceAll(character, entry.value);
    }
  }
  return result;
}

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _query = '';
  String? _category;

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _contact([String subject = '']) {
    _open(NewTicketScreen(initialSubject: subject));
  }

  void _openDestination(String category) {
    switch (category) {
      case 'Courses':
        _open(const HistoryScreen());
        break;
      case 'Paiements':
        _open(const PaymentMethodsScreen());
        break;
      case 'Compte':
        _open(const ProfileScreen());
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = _normalizeHelp(_query.trim())
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final topics = _topics.where((topic) {
      final searchable = _normalizeHelp(
          '${topic.category} ${topic.question} ${topic.answer} ${topic.keywords}');
      return (_category == null || topic.category == _category) &&
          words.every(searchable.contains);
    }).toList();

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text('Aide et assistance'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text('Comment pouvons-nous vous aider ?',
              style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('Retrouvez les réponses aux questions sur GMH VTC.',
              style: TextStyle(color: context.textSecondary)),
          const SizedBox(height: 20),
          TextField(
            onChanged: (value) => setState(() => _query = value),
            style: TextStyle(color: context.textPrimary),
            decoration: InputDecoration(
              hintText: 'Rechercher une question ou un mot-clé',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: context.surface,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 24),
          Text('Tous les sujets',
              style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                  label: const Text('Tous'),
                  selected: _category == null,
                  onSelected: (_) => setState(() => _category = null)),
              for (final category in _categories)
                ChoiceChip(
                  avatar: Icon(category.$2, size: 18),
                  label: Text(category.$1),
                  selected: _category == category.$1,
                  onSelected: (_) => setState(() => _category = category.$1),
                ),
            ],
          ),
          if (_category == 'Courses' ||
              _category == 'Paiements' ||
              _category == 'Compte')
            TextButton(
              onPressed: () => _openDestination(_category!),
              child: Text(_category == 'Courses'
                  ? 'Ouvrir Mes courses'
                  : _category == 'Paiements'
                      ? 'Ouvrir les moyens de paiement'
                      : 'Ouvrir mon profil'),
            ),
          const SizedBox(height: 24),
          Text(words.isEmpty ? 'Questions fréquentes' : 'Résultats',
              style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          if (topics.isEmpty)
            Text('Aucun résultat. Essayez un autre mot ou sélectionnez Tous.',
                style: TextStyle(color: context.textSecondary)),
          for (final topic in topics)
            Card(
              color: context.surface,
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                title: Text(topic.question,
                    style: TextStyle(
                        color: context.textPrimary,
                        fontWeight: FontWeight.w600)),
                subtitle: Text(topic.category,
                    style: TextStyle(color: context.textSecondary)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Text(topic.answer,
                          style: TextStyle(
                              color: context.textSecondary, height: 1.4))),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => _contact(topic.question),
                        child: const Text('Contacter l’assistance'),
                      )),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text('Assistance',
              style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.play_circle_outline_rounded, color: context.primary),
            title: const Text('Guides & tutoriels'),
            subtitle: Text(
              'Découvrez comment utiliser GMH VTC étape par étape.',
              style: TextStyle(color: context.textSecondary, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const TutorialsScreen()),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.work_outline, color: context.primary),
            title: const Text('Signaler un objet oublié'),
            subtitle: Text(
              'Indiquez la course, la date et la description de l’objet.',
              style: TextStyle(color: context.textSecondary, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _contact('Objet oublié dans un véhicule'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.support_agent, color: context.primary),
            title: const Text('Envoyer une demande'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _contact(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.forum_outlined, color: context.primary),
            title: const Text('Mes demandes et messages'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const SupportScreen()),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.troubleshoot_rounded, color: context.primary),
            title: const Text('Auto-diagnostic (GPS, réseau, push)'),
            subtitle: Text(
              'Vérifiez le bon fonctionnement de votre appareil.',
              style: TextStyle(color: context.textSecondary, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const DiagnosticsScreen()),
          ),
        ],
      ),
    );
  }
}
