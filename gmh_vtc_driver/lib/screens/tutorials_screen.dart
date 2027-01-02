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

const _defaultDriverTutorials = <_TutorialItem>[
  _TutorialItem(
    title: 'Accepter une course et naviguer (A → B)',
    description: 'Prise en charge du client puis guidage automatique vers la destination.',
    duration: '0:50',
    icon: Icons.navigation_rounded,
    steps: [
      'Passez En ligne depuis l’écran principal.',
      'Touchez ACCEPTER quand une course apparaît (ou dans le Radar).',
      'La navigation vous guide d’abord vers le point A (client).',
      'Une fois le client à bord, glissez pour démarrer : le GPS bascule vers le point B.',
    ],
  ),
  _TutorialItem(
    title: 'Configurer mon RIB & virements Stripe',
    description: 'Recevez vos gains automatiquement sur votre compte bancaire.',
    duration: '0:40',
    icon: Icons.account_balance_rounded,
    steps: [
      'Ouvrez Mon profil → Configurer mes paiements (Stripe).',
      'Saisissez vos informations et votre IBAN sur la page sécurisée Stripe.',
      'Les virements sont déclenchés automatiquement après chaque course validée.',
    ],
  ),
  _TutorialItem(
    title: 'Points & statuts trimestriels (Bronze → Platine)',
    description: 'Cumulez des points à chaque course, renouvelés tous les 3 mois.',
    duration: '0:35',
    icon: Icons.workspace_premium_rounded,
    steps: [
      'Chaque course terminée rapporte +10 points (+5 pts en heures de pointe).',
      'Vos statuts Argent, Or et Platine se débloquent automatiquement.',
      'Les compteurs repartent à zéro au début de chaque trimestre civil.',
    ],
  ),
  _TutorialItem(
    title: 'Objet oublié par un passager',
    description: 'Déclarer rapidement un objet retrouvé dans votre véhicule.',
    duration: '0:30',
    icon: Icons.work_outline_rounded,
    steps: [
      'Ouvrez Aide et assistance depuis le menu.',
      'Touchez « Signaler un objet oublié ».',
      'Indiquez la course, la date et la description pour mise en relation sécurisée.',
    ],
  ),
];

class TutorialsScreen extends StatefulWidget {
  const TutorialsScreen({super.key});

  @override
  State<TutorialsScreen> createState() => _TutorialsScreenState();
}

class _TutorialsScreenState extends State<TutorialsScreen> {
  List<_TutorialItem> _items = _defaultDriverTutorials;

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
      final list = snap.data()?['driver'];
      if (list is List && list.isNotEmpty && mounted) {
        final remote = list
            .whereType<Map>()
            .map((m) => _TutorialItem(
                  title: m['title']?.toString() ?? 'Guide GMH Chauffeur',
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
