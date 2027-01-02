import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';

class _TutorialItem {
  final String title;
  final String description;
  final String duration;
  final IconData icon;
  final List<String> steps;
  final String? videoUrl;

  const _TutorialItem({
    required this.title,
    required this.description,
    required this.duration,
    required this.icon,
    required this.steps,
    this.videoUrl,
  });
}

const _defaultClientTutorials = <_TutorialItem>[
  _TutorialItem(
    title: 'Commander une course en 30 secondes',
    description: 'Saisir votre destination, choisir la gamme (Éco, Élec, Confort, Van) et suivre votre chauffeur.',
    duration: '0:45',
    icon: Icons.directions_car_rounded,
    steps: [
      'Entrez votre adresse de destination dans la barre de recherche.',
      'Vérifiez votre point de départ sur la carte.',
      'Choisissez votre catégorie de véhicule (ex. Élec 100 % électrique).',
      'Confirmez votre moyen de paiement puis commandez.',
    ],
  ),
  _TutorialItem(
    title: 'Modifier la destination en cours de route',
    description: 'Ajoutez ou changez votre adresse d’arrivée avec recalcul transparent du tarif.',
    duration: '0:35',
    icon: Icons.edit_location_alt_rounded,
    steps: [
      'Pendant la course, touchez le crayon à côté de votre destination.',
      'Sélectionnez la nouvelle adresse.',
      'Validez le nouveau tarif proposé : le GPS du chauffeur se met à jour automatiquement.',
    ],
  ),
  _TutorialItem(
    title: 'Carte bancaire, Espèces et Offre -50 %',
    description: 'Gérer vos cartes et profiter automatiquement de votre offre de lancement.',
    duration: '0:40',
    icon: Icons.credit_card_rounded,
    steps: [
      'Ouvrez Moyens de paiement pour ajouter une carte sécurisée via Stripe.',
      'Vos 3 premières courses bénéficient de -50 % (plafonné à 10 € / course).',
      'Consultez vos reçus à tout moment dans Mes courses.',
    ],
  ),
  _TutorialItem(
    title: 'Signaler un objet oublié ou un incident',
    description: 'Contacter rapidement le chauffeur ou notre équipe d’assistance.',
    duration: '0:30',
    icon: Icons.work_outline_rounded,
    steps: [
      'Ouvrez Aide et assistance depuis le menu.',
      'Touchez « Signaler un objet oublié ».',
      'Précisez la course, la date et une description claire.',
    ],
  ),
];

class TutorialsScreen extends StatefulWidget {
  const TutorialsScreen({super.key});

  @override
  State<TutorialsScreen> createState() => _TutorialsScreenState();
}

class _TutorialsScreenState extends State<TutorialsScreen> {
  List<_TutorialItem> _items = _defaultClientTutorials;

  @override
  void initState() {
    super.initState();
    _loadRemoteVideos();
  }

  Future<void> _loadRemoteVideos() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('config')
          .doc('tutorials')
          .get();
      final list = snap.data()?['client'];
      if (list is List && list.isNotEmpty && mounted) {
        final remote = list
            .whereType<Map>()
            .map((m) => _TutorialItem(
                  title: m['title']?.toString() ?? 'Guide GMH VTC',
                  description: m['description']?.toString() ?? '',
                  duration: m['duration']?.toString() ?? '1:00',
                  icon: Icons.play_circle_outline_rounded,
                  videoUrl: m['videoUrl']?.toString(),
                  steps: (m['steps'] is List)
                      ? (m['steps'] as List).map((e) => e.toString()).toList()
                      : const [],
                ))
            .toList();
        if (remote.isNotEmpty) {
          setState(() => _items = remote);
        }
      }
    } catch (_) {
      // Keep default walkthroughs
    }
  }

  Future<void> _openVideo(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: context.textPrimary,
        title: const Text('Guides & tutoriels'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = _items[index];
          return Card(
            color: context.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: context.divider.withAlpha(40)),
            ),
            child: ExpansionTile(
              leading: CircleAvatar(
                backgroundColor: context.primary.withAlpha(25),
                child: Icon(item.icon, color: context.primary),
              ),
              title: Text(
                item.title,
                style: TextStyle(
                  color: context.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.description,
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: context.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      item.duration,
                      style: TextStyle(
                        color: context.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                for (var i = 0; i < item.steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. ',
                          style: TextStyle(
                            color: context.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            item.steps[i],
                            style: TextStyle(
                              color: context.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (item.videoUrl != null && item.videoUrl!.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ElevatedButton.icon(
                      onPressed: () => _openVideo(item.videoUrl!),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Regarder la vidéo'),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
