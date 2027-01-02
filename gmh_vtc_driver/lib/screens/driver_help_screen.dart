import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'history_screen.dart';
import 'earnings_screen.dart';
import 'reservations_screen.dart';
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
  ('Inscription et documents', Icons.description_outlined),
  ('Courses', Icons.directions_car_outlined),
  ('Réservations', Icons.calendar_month_outlined),
  ('Revenus', Icons.euro_outlined),
  ('Objets perdus', Icons.work_outline),
  ('Compte et application', Icons.person_outline),
  ('Sécurité', Icons.health_and_safety_outlined),
];

const _topics = <_HelpTopic>[
  _HelpTopic(
    'Inscription et documents',
    'Comment suivre mon inscription ?',
    'Consultez l’état de votre dossier dans l’application. Si votre dossier reste en attente ou si une pièce doit être corrigée, contactez l’assistance en précisant le document concerné.',
    'validation dossier activation chauffeur',
  ),
  _HelpTopic(
    'Inscription et documents',
    'Un document a été refusé ou ne se téléverse pas',
    'Vérifiez que le document est lisible et que votre connexion fonctionne. Si l’envoi échoue encore, contactez l’assistance en indiquant le type de pièce et le message affiché.',
    'permis carte professionnelle assurance véhicule erreur upload',
  ),
  _HelpTopic(
    'Inscription et documents',
    'Comment mettre à jour mes informations ?',
    'Ouvrez Mon profil pour consulter les informations disponibles. Pour une modification que vous ne pouvez pas effectuer, adressez une demande à l’assistance.',
    'véhicule immatriculation documents réglementaires',
  ),
  _HelpTopic(
    'Courses',
    'Comment passer en ligne ?',
    'Depuis la carte, utilisez le bouton pour passer en ligne. Vérifiez que la localisation de l’appareil est autorisée et que votre connexion est disponible.',
    'disponible hors ligne gps position',
  ),
  _HelpTopic(
    'Courses',
    'Je ne reçois pas de propositions de course',
    'Vérifiez votre statut en ligne, votre position et votre connexion. Les propositions dépendent aussi des demandes disponibles et des catégories de véhicule associées à votre compte.',
    'commande demande véhicule aucune course',
  ),
  _HelpTopic(
    'Courses',
    'Comment signaler un problème sur une course ?',
    'Consultez Mes courses pour retrouver la course concernée. Contactez l’assistance avec sa référence, la date et une description du problème.',
    'annulation trajet litige passager historique',
  ),
  _HelpTopic(
    'Courses',
    'La carte ou mon itinéraire ne s’affiche pas',
    'Vérifiez votre connexion et les autorisations de localisation. Revenez à la carte. Si le problème persiste, indiquez à l’assistance ce qui apparaît à l’écran.',
    'gps carte navigation position trajet',
  ),
  _HelpTopic(
    'Réservations',
    'Où voir les courses réservées ?',
    'Ouvrez Réservations depuis le menu pour consulter les réservations disponibles. Vérifiez les informations de prise en charge avant de vous déplacer.',
    'planifiée horaire calendrier',
  ),
  _HelpTopic(
    'Revenus',
    'Où consulter mes gains ?',
    'Ouvrez Mes courses et gains depuis le menu pour retrouver vos courses et les montants affichés. Vous pouvez aussi consulter la vue des gains lorsqu’elle est disponible.',
    'revenus semaine chiffre affaires historique',
  ),
  _HelpTopic(
    'Revenus',
    'Un montant ou un versement me semble incorrect',
    'Vérifiez le détail de la course dans votre historique. Pour un écart ou un versement manquant, contactez l’assistance avec la référence, la date et le montant concerné.',
    'commission paiement stripe espèces solde facture',
  ),
  _HelpTopic(
    'Compte et application',
    'Je ne peux pas me connecter',
    'Utilisez l’option de mot de passe oublié sur l’écran de connexion. Si vous ne recevez pas le message, vérifiez les courriers indésirables et l’adresse utilisée.',
    'identifiant mot de passe connexion',
  ),
  _HelpTopic(
    'Compte et application',
    'Comment modifier mon profil ?',
    'Ouvrez Mon profil depuis le menu, modifiez les informations disponibles et enregistrez les changements.',
    'compte téléphone nom email',
  ),
  _HelpTopic(
    'Objets perdus',
    'Un passager a oublié un objet dans mon véhicule',
    'Signalez immédiatement l’objet via le bouton dédié en précisant la course, la date et une description. Notre équipe mettra en relation le passager et vous en toute sécurité.',
    'oublié téléphone sac portefeuille passager objet trouvé',
  ),
  _HelpTopic(
    'Sécurité',
    'Comment signaler un incident ?',
    'En cas de danger immédiat, appelez les services d’urgence au 112. Pour signaler un incident à GMH VTC, contactez l’assistance avec la référence de la course si elle est disponible.',
    'urgence danger accident comportement passager',
  ),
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

class DriverHelpScreen extends StatefulWidget {
  const DriverHelpScreen({super.key});

  @override
  State<DriverHelpScreen> createState() => _DriverHelpScreenState();
}

class _DriverHelpScreenState extends State<DriverHelpScreen> {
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
      case 'Réservations':
        _open(const ReservationsScreen());
        break;
      case 'Revenus':
        _open(const EarningsScreen());
        break;
      case 'Inscription et documents':
      case 'Compte et application':
        _open(const ProfileScreen());
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = _normalizeHelp(
      _query.trim(),
    ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
    final topics = _topics.where((topic) {
      final searchable = _normalizeHelp(
        '${topic.category} ${topic.question} ${topic.answer} ${topic.keywords}',
      );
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
          Text(
            'Comment pouvons-nous vous aider ?',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Retrouvez les réponses aux questions sur GMH VTC.',
            style: TextStyle(color: context.textSecondary),
          ),
          const SizedBox(height: 20),
          TextField(
            onChanged: (value) => setState(() => _query = value),
            style: TextStyle(color: context.textPrimary),
            decoration: InputDecoration(
              hintText: 'Rechercher une question ou un mot-clé',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: context.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Tous les sujets',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Tous'),
                selected: _category == null,
                onSelected: (_) => setState(() => _category = null),
              ),
              for (final category in _categories)
                ChoiceChip(
                  avatar: Icon(category.$2, size: 18),
                  label: Text(category.$1),
                  selected: _category == category.$1,
                  onSelected: (_) => setState(() => _category = category.$1),
                ),
            ],
          ),
          if (_category != null && _category != 'Sécurité' && _category != 'Objets perdus')
            TextButton(
              onPressed: () => _openDestination(_category!),
              child: Text(
                _category == 'Courses'
                    ? 'Ouvrir Mes courses'
                    : _category == 'Réservations'
                    ? 'Ouvrir Réservations'
                    : _category == 'Revenus'
                    ? 'Consulter mes gains'
                    : 'Ouvrir mon profil',
              ),
            ),
          const SizedBox(height: 24),
          Text(
            words.isEmpty ? 'Questions fréquentes' : 'Résultats',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          if (topics.isEmpty)
            Text(
              'Aucun résultat. Essayez un autre mot ou sélectionnez Tous.',
              style: TextStyle(color: context.textSecondary),
            ),
          for (final topic in topics)
            Card(
              color: context.surface,
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                title: Text(
                  topic.question,
                  style: TextStyle(
                    color: context.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  topic.category,
                  style: TextStyle(color: context.textSecondary),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      topic.answer,
                      style: TextStyle(
                        color: context.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => _contact(topic.question),
                      child: const Text('Contacter l’assistance'),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Assistance',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.play_circle_outline_rounded, color: context.primary),
            title: const Text('Guides & tutoriels'),
            subtitle: Text(
              'Guides pas à pas pour démarrer et optimiser vos courses.',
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
              'Signalez un objet laissé par un passager dans votre véhicule.',
              style: TextStyle(color: context.textSecondary, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _contact('Objet oublié par un passager'),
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
