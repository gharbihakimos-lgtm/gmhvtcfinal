import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: context.bg,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios, color: context.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Mentions Légales',
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ─── Section 1 : CGU ───
            _buildSectionHeader(context, 'CONDITIONS GÉNÉRALES D\'UTILISATION'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Objet du service',
              'La plateforme GMH VTC met en relation des utilisateurs avec des chauffeurs privés titulaires d\'une carte professionnelle VTC. '
                  'Le service permet la réservation de trajets à la demande ou programmés, dans le respect de la réglementation française en vigueur relative au transport de personnes. '
                  'L\'utilisation de l\'application implique l\'acceptation pleine et entière des présentes conditions générales d\'utilisation.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Inscription et compte utilisateur',
              'Pour accéder au service, l\'utilisateur doit créer un compte en fournissant des informations exactes et à jour, notamment son adresse email et un mot de passe sécurisé. '
                  'L\'utilisateur est responsable de la confidentialité de ses identifiants de connexion. '
                  'Toute activité réalisée depuis son compte est réputée avoir été effectuée par l\'utilisateur lui-même. '
                  'GMH VTC se réserve le droit de suspendre ou de supprimer tout compte en cas de violation des présentes conditions.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Utilisation du service',
              'L\'utilisateur s\'engage à utiliser le service de manière conforme à sa destination. '
                  'Il est interdit d\'utiliser la plateforme à des fins illicites, frauduleuses ou portant atteinte aux droits de tiers. '
                  'Les réservations passées via l\'application constituent un engagement ferme. '
                  'Toute annulation tardive ou absence non signalée pourra donner lieu à des frais conformément à la grille tarifaire en vigueur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Responsabilités',
              'GMH VTC agit en qualité d\'intermédiaire technique entre les utilisateurs et les chauffeurs partenaires. '
                  'La société ne saurait être tenue responsable des retards liés aux conditions de circulation, des dommages causés par un tiers ou des événements de force majeure. '
                  'Les chauffeurs partenaires sont des professionnels indépendants, assurés et titulaires de toutes les autorisations nécessaires à l\'exercice de leur activité.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Données personnelles',
              'Les données personnelles collectées dans le cadre de l\'utilisation du service sont traitées conformément à la réglementation en vigueur, '
                  'notamment le Règlement Général sur la Protection des Données (RGPD). '
                  'Pour plus d\'informations, veuillez consulter notre Politique de Confidentialité ci-dessous.',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 2 : Politique de confidentialité ───
            _buildSectionHeader(context, 'POLITIQUE DE CONFIDENTIALITÉ'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Collecte de données',
              'Dans le cadre de l\'utilisation de l\'application GMH VTC, nous collectons les données suivantes : '
                  'nom, prénom, adresse email, numéro de téléphone, données de localisation GPS lors des trajets, '
                  'informations de paiement (traitées de manière sécurisée par nos prestataires certifiés PCI-DSS), '
                  'et historique des courses. Ces données sont nécessaires à la fourniture du service et à l\'amélioration de l\'expérience utilisateur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Droits de l\'utilisateur',
              'Conformément au RGPD, vous disposez d\'un droit d\'accès, de rectification, de portabilité et de suppression de vos données personnelles. '
                  'Vous pouvez également vous opposer au traitement de vos données ou demander la limitation de celui-ci. '
                  'Pour exercer ces droits, vous pouvez nous contacter à l\'adresse suivante : contact@gmhvtc.fr. '
                  'Nous nous engageons à traiter votre demande dans un délai maximum de 30 jours.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Suppression des données',
              'Vous pouvez demander la suppression de votre compte et de l\'ensemble de vos données personnelles à tout moment. '
                  'La demande sera examinée dans les délais applicables au RGPD, '
                  'sous réserve des obligations légales de conservation, notamment fiscales et comptables. '
                  'Les données anonymisées à des fins statistiques pourront être conservées.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Cookies et traceurs',
              'L\'application GMH VTC utilise des technologies de suivi limitées et strictement nécessaires au bon fonctionnement du service. '
                  'Aucun cookie publicitaire n\'est utilisé. '
                  'Les données de session et de préférences utilisateur sont stockées localement sur l\'appareil. '
                  'Vous pouvez gérer vos préférences de confidentialité depuis les paramètres de l\'application.',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),
            _buildSectionHeader(context, 'INFORMATIONS SUR LES COURSES'),
            const SizedBox(height: 16),
            _buildParagraph(
              context,
              'Prix et paiement',
              'Le prix estimé est affiché avant la commande. Il dépend notamment du véhicule, de la distance, de la durée et des éventuels suppléments indiqués. '
                  'Le montant final peut évoluer si le trajet ou les prestations changent, notamment en cas d’attente. Consultez le détail de la course et contactez l’assistance en cas de contestation. '
                  'Les courses Groupe sont réservables uniquement en espèces. Les paiements par carte disponibles sont traités par Stripe.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Annulation et réclamations',
              'Vous pouvez consulter l’état de votre réservation dans l’application. Les frais éventuels d’annulation doivent être communiqués avant leur application. '
                  'Pour signaler un problème de trajet, de paiement ou de comportement, contactez contact@gmhvtc.fr en indiquant la référence de la course. '
                  'Après une réclamation préalable restée sans solution, un consommateur peut saisir le médiateur de la consommation compétent.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Médiation de la consommation — adhésion en cours',
              'GMH MOTORS effectue actuellement les démarches d’adhésion au CM2C. Ces coordonnées sont provisoires et CM2C ne sera le médiateur désigné qu’après validation de l’adhésion. '
                  'CM2C — 49 rue de Ponthieu, 75008 Paris. '
                  'Saisine : declarer-un-litige@cm2c.net ou www.cm2c.net/comment-nous-saisir.php. '
                  'Téléphone : 01 89 47 00 14.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Accessibilité et assistance',
              'Signalez vos besoins de mobilité lors de la réservation ou contactez l’assistance pour préparer la prise en charge. '
                  'En cas d’urgence, contactez les services d’urgence compétents. Pour toute autre difficulté, utilisez l’assistance de l’application.',
            ),
            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),
            _buildSectionHeader(context, 'UTILISATION DES DONNÉES'),
            const SizedBox(height: 16),
            _buildParagraph(
              context,
              'Finalités et destinataires',
              'Les données du compte, les adresses de prise en charge et de destination, la localisation pendant le service, les échanges et l’historique servent à organiser et suivre les courses, gérer les comptes et traiter les demandes. '
                  'Pour les chauffeurs, les justificatifs professionnels et du véhicule servent à examiner le dossier. '
                  'Les données nécessaires sont communiquées aux intervenants concernés par la course et aux prestataires utilisés pour l’hébergement, les notifications, les itinéraires et les paiements. '
                  'Les traitements nécessaires au service reposent sur l’exécution du contrat. Les obligations comptables relèvent des obligations légales.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Localisation et conservation',
              'La localisation dépend des autorisations de votre appareil ou navigateur. Vous pouvez les modifier dans ses réglages. '
                  'Sans localisation, renseignez manuellement une adresse de départ lorsque cette option est disponible. '
                  'Les données sont conservées pendant la durée nécessaire à chaque finalité, puis supprimées ou archivées selon les obligations applicables. '
                  'Certains prestataires peuvent traiter des données hors de l’Espace économique européen. Contactez-nous pour connaître les garanties applicables.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Réclamation auprès de la CNIL',
              'Pour exercer vos droits sur vos données, écrivez à contact@gmhvtc.fr. Vous pouvez également adresser une réclamation à la CNIL sur cnil.fr.',
            ),
            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),
            _buildSectionHeader(context, 'INFORMATIONS POUR LES CHAUFFEURS'),
            const SizedBox(height: 16),
            _buildParagraph(
              context,
              'Proposition de course et rémunération',
              'Avant d’accepter une proposition, consultez la destination, la distance et le prix minimal garanti après déduction de la commission lorsque ces informations sont présentées. '
                  'Le détail des frais et de la rémunération figure dans les éléments de course et de gains. Contactez l’assistance en cas d’écart.',
            ),
            const SizedBox(height: 12),
            _buildParagraph(
              context,
              'Liberté du chauffeur',
              'Le chauffeur indépendant peut accepter ou refuser une proposition et choisir son itinéraire en tenant compte des conditions de circulation. '
                  'Le refus d’une proposition ne doit pas entraîner de pénalisation. Pour signaler une difficulté concernant votre compte ou une décision de la plateforme, contactez l’assistance.',
            ),
            const SizedBox(height: 12),
            // ─── Section 3 : Conditions spécifiques chauffeur ───
            _buildSectionHeader(context, 'CONDITIONS SPÉCIFIQUES CHAUFFEUR'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Obligations du chauffeur',
              'Le chauffeur partenaire s\'engage à fournir un service de transport de qualité, '
                  'dans le respect des règles de sécurité routière et du code de la route. '
                  'Il doit maintenir son véhicule en parfait état de propreté et de fonctionnement, '
                  'et accueillir chaque passager avec courtoisie et professionnalisme. '
                  'Le chauffeur doit être ponctuel et respecter les horaires de prise en charge confirmés via l\'application.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Carte professionnelle VTC',
              'Tout chauffeur partenaire de GMH VTC doit être titulaire d\'une carte professionnelle VTC en cours de validité, '
                  'délivrée par la préfecture compétente conformément à l\'article L3122-4 du Code des transports. '
                  'Le chauffeur s\'engage à présenter sa carte lors de toute demande des autorités compétentes '
                  'et à informer GMH VTC de tout changement de statut, suspension ou retrait de sa carte dans un délai de 24 heures. '
                  'Le défaut de carte professionnelle valide entraînera la suspension immédiate du compte chauffeur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Assurance et véhicule',
              'Le chauffeur doit disposer d\'une assurance responsabilité civile professionnelle couvrant le transport de personnes à titre onéreux. '
                  'Le véhicule utilisé doit être conforme aux exigences réglementaires applicables aux VTC, '
                  'notamment en termes d\'âge du véhicule, de puissance, de nombre de places et de contrôle technique à jour. '
                  'Le chauffeur doit être en mesure de fournir à tout moment les justificatifs d\'assurance et de contrôle technique.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Code de conduite',
              'Le chauffeur s\'engage à respecter le code de conduite GMH VTC, qui inclut : '
                  'le respect de la confidentialité des conversations des passagers, '
                  'l\'interdiction de consommation d\'alcool ou de substances illicites pendant le service, '
                  'le port d\'une tenue vestimentaire soignée et professionnelle, '
                  'l\'assistance aux passagers à mobilité réduite dans la mesure du possible, '
                  'et le respect strict de l\'itinéraire le plus adapté ou de celui demandé par le passager. '
                  'Tout manquement au code de conduite pourra entraîner un avertissement, une suspension temporaire ou une exclusion définitive de la plateforme.',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 4 : Mentions légales ───
            _buildSectionHeader(context, 'MENTIONS LÉGALES'),
            const SizedBox(height: 16),

            _buildInfoRow(context, 'Raison sociale', 'GMH MOTORS SASU'),
            _buildInfoRow(context, 'Capital', '10 000 €'),
            _buildInfoRow(
              context,
              'Siège social',
              '280 rue de fougeres 35700 Rennes',
            ),
            _buildInfoRow(context, 'SIRET', '99274590100015'),
            _buildInfoRow(context, 'RCS', 'Rennes'),
            _buildInfoRow(context, 'Dir. publication', 'Gharbi Mohamed Hakim'),
            _buildInfoRow(context, 'Email', 'contact@gmhvtc.fr'),
            _buildInfoRow(
              context,
              'Hébergement',
              'Google LLC, Firebase Hosting',
            ),
            _buildInfoRow(context, 'Droit applicable', 'Droit français'),
            _buildInfoRow(
              context,
              'Litiges',
              'Les juridictions compétentes sont déterminées selon les règles applicables.',
            ),

            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: TextStyle(
        color: context.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildParagraph(BuildContext context, String title, String body) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          body,
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 14,
            height: 1.6,
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
