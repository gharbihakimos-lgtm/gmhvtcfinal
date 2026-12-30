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
          'Mentions Légales & Contrat Chauffeur',
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 17,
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
            Text(
              'Dernière mise à jour : 30 décembre 2026',
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 16),

            // ─── Section 1 : Contrat de partenariat & Mandat ───
            _buildSectionHeader(context, 'CONTRAT DE PARTENARIAT & MANDAT D\'ENCAISSEMENT'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              '1. Statut indépendant et centrale de réservation',
              'GMH MOTORS SASU exploite la centrale de réservation électronique GMH VTC (articles L3142-1 et suivants du Code des transports). '
                  'Le chauffeur partenaire exerce en toute indépendance (entrepreneur individuel ou société) sans aucun lien de subordination. '
                  'Il reste libre de ses horaires de connexion, de l\'acceptation ou du refus de chaque course, du choix de son itinéraire et de l\'utilisation d\'autres plateformes.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '2. Liberté de refus et transparence préalable',
              'Avant toute acceptation, la plateforme affiche : l\'adresse de prise en charge, la destination, la distance, la durée estimée, le mode de paiement (Carte ou Espèces), ainsi que le revenu net garanti après commission. '
                  'Aucun refus de course (en offre directe ou dans le Radar) n\'entraîne de pénalité ni de déconnexion automatique.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '3. Planchers légaux ARPE & commission GMH VTC',
              'Conformément aux accords du secteur des plateformes VTC (ARPE), la rémunération nette du chauffeur respecte au minimum : '
                  '9,00 € net par course, 1,00 € net par kilomètre et 30,00 € net par heure d\'activité (0,50 €/min). '
                  'La commission plateforme de référence est de 15 % TTC (paramétrable). '
                  'Les codes promotionnels offerts aux passagers sont intégralement financés par GMH VTC et ne sont jamais déduits de la part du chauffeur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '4. Mandat d\'encaissement (Carte & Espèces)',
              'Pour les courses réglées par carte bancaire, le chauffeur donne mandat à GMH MOTORS SASU d\'encaisser le prix de la course via Stripe Connect et de lui reverser sa part nette après déduction de la commission plateforme. '
                  'Pour les courses en espèces, le chauffeur encaisse directement la totalité auprès du passager ; la commission due à GMH VTC est automatiquement compensée sur les règlements par carte suivants. '
                  'Les frais d\'annulation (no-show après 5 min sur carte) sont également reversés au chauffeur selon les mêmes conditions.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '5. Bon de commande VTC et interdiction de maraude',
              'Conformément à l\'article R3120-2 du Code des transports, la maraude électronique et le racolage sur la voie publique sont strictement interdits. '
                  'Un bon de commande électronique nominatif (mentionnant l\'exploitant, le chauffeur, le véhicule, le passager et les adresses) est généré pour chaque course et doit être présenté en cas de contrôle routier.',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 2 : Documents, Contrôles & Sécurité ───
            _buildSectionHeader(context, 'DOCUMENTS OBLIGATOIRES, CONTRÔLES & SÉCURITÉ'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Carte professionnelle VTC & exploitant',
              'Le chauffeur doit détenir une carte professionnelle VTC valide (art. L3122-4 du Code des transports) et être rattaché à une entreprise inscrite au registre REVTC. '
                  'Il s\'engage à signaler sous 24 heures toute suspension, retrait ou modification de ses titres.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Véhicule, assurance RC Pro & macaron',
              'Le véhicule doit respecter les normes VTC (âge, puissance, propreté, contrôle technique à jour, macaron VTC apposé) et être couvert par une assurance responsabilité civile professionnelle pour le transport de personnes à titre onéreux. '
                  'Tout ajout de véhicule dans l\'application est soumis à validation administrative préalable.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Expiration des documents & suspension automatique',
              'À compter de 30 jours avant l\'échéance d\'un justificatif, une notification quotidienne est envoyée au chauffeur. '
                  'En cas d\'expiration non renouvelée d\'un document obligatoire, le compte est automatiquement suspendu et ne peut plus recevoir de courses jusqu\'à mise à jour et validation par l\'administration.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Contrôles d\'identité (selfie aléatoire) et antifraude',
              'Pour garantir la sécurité des passagers et empêcher le prêt de compte, l\'application peut demander aléatoirement un selfie de vérification (1 à 3 fois par semaine) comparé au selfie d\'inscription. '
                  'De même, un démarrage à plus de 200 m du point de prise en charge ou une clôture de course à plus de 200 m de la destination (ou < 60 s) déclenche une vérification de sécurité. '
                  'En cas de signalement d\'incident, le règlement est mis en attente pour arbitrage administratif (100 %, 50 % ou 0 %).',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Code de conduite & urgence',
              'Le chauffeur s\'engage à adopter une attitude courtoise, une tenue soignée, à respecter la confidentialité des passagers, à conduire sobrement et à respecter strictement le Code de la route. '
                  'En cas d\'urgence ou de danger, le chauffeur dispose dans l\'application d\'un bouton SOS (appel 112 et alerte SMS géolocalisée).',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 3 : RGPD & Données personnelles ───
            _buildSectionHeader(context, 'PROTECTION DES DONNÉES (RGPD)'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Finalités et géolocalisation',
              'Les données d\'identité, coordonnées, justificatifs professionnels, selfies de contrôle, données bancaires (Stripe Connect) et positions GPS en ligne servent exclusivement à l\'attribution des courses, à la vérification réglementaire, aux reversements financiers et à la lutte contre la fraude.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Durées de conservation et droits',
              '• Justificatifs professionnels et véhicules : durée du partenariat + 5 ans.\n'
                  '• Pièces comptables et relevés de commissions : 10 ans (art. L123-22 Code de commerce).\n'
                  '• Localisation GPS en direct : supprimée dès déconnexion ou fin de course.\n'
                  'Vous disposez d\'un droit d\'accès, de rectification, de portabilité et de suppression via contact@gmhvtc.fr ou la CNIL (www.cnil.fr).',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 4 : Mentions légales ───
            _buildSectionHeader(context, 'MENTIONS LÉGALES'),
            const SizedBox(height: 16),

            _buildInfoRow(context, 'Raison sociale', 'GMH MOTORS SASU'),
            _buildInfoRow(context, 'Capital social', '10 000 €'),
            _buildInfoRow(context, 'Siège social', '280 rue de Fougères, 35700 Rennes'),
            _buildInfoRow(context, 'SIRET', '992 745 901 00015'),
            _buildInfoRow(context, 'RCS', 'Rennes'),
            _buildInfoRow(context, 'Dir. publication', 'Gharbi Mohamed Hakim'),
            _buildInfoRow(context, 'Contact & Support', 'contact@gmhvtc.fr'),
            _buildInfoRow(context, 'Hébergement', 'Google LLC — Firebase (UE / europe-west1)'),
            _buildInfoRow(context, 'Droit applicable', 'Droit français — Tribunaux compétents de Rennes'),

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
