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
          'Mentions Légales & CGU',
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
            Text(
              'Dernière mise à jour : 30 décembre 2026',
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 16),

            // ─── Section 1 : CGU / CGV Client ───
            _buildSectionHeader(context, 'CONDITIONS GÉNÉRALES D\'UTILISATION ET DE VENTE'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              '1. Objet du service & centrale de réservation VTC',
              'La plateforme GMH VTC, exploitée par GMH MOTORS SASU, agit en qualité de centrale de réservation VTC (articles L3142-1 et suivants du Code des transports). '
                  'Elle met en relation des passagers avec des chauffeurs VTC indépendants dûment enregistrés et titulaires d\'une carte professionnelle valide. '
                  'Conformément à la réglementation française, toute course fait l\'objet d\'une réservation électronique préalable ; la maraude électronique est strictement interdite.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '2. Inscription et compte utilisateur',
              'L\'accès au service nécessite la création d\'un compte avec des informations exactes et à jour (nom, prénom, e-mail, téléphone). '
                  'L\'utilisateur est responsable de la confidentialité de ses identifiants et de toute activité réalisée depuis son compte. '
                  'GMH VTC se réserve le droit de suspendre ou de supprimer tout compte en cas de fraude, d\'impayé non régularisé ou de comportement inapproprié envers un chauffeur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '3. Tarification, attente et modification de trajet',
              'Le tarif estimé TTC est affiché de manière transparente avant toute confirmation et inclut les éventuelles majorations horaires (nuit ou week-end). '
                  'Les codes promotionnels s\'appliquent selon leurs conditions de validité. '
                  'Au point de prise en charge, les 2 premières minutes d\'attente sont gratuites ; au-delà, l\'attente est facturée 0,50 € TTC par minute. '
                  'En cours de course, le passager peut modifier sa destination : un nouveau tarif est calculé et soumis à validation (avec autorisation carte complémentaire le cas échéant) avant mise à jour.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '4. Paiement par carte et en espèces',
              'Les paiements par carte bancaire (et Apple Pay / Google Pay lorsqu\'ils sont disponibles) sont sécurisés par Stripe (certifié PCI-DSS niveau 1). '
                  'Une pré-autorisation est effectuée à la commande et seul le montant final dû est débité à l\'issue du trajet. '
                  'Les courses Groupe (7+ passagers) sont payables uniquement en espèces auprès du chauffeur.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '5. Annulation, non-présentation (no-show) et impayés',
              'Si le passager ne se présente pas dans les 5 minutes suivant l\'arrivée du chauffeur au point de rendez-vous, le chauffeur peut annuler la course sans pénalité et appliquer des frais d\'annulation (7,00 € par défaut selon la grille en vigueur). '
                  'Sur une course par carte, ces frais sont prélevés sur la pré-autorisation et le surplus est immédiatement libéré. '
                  'Sur une course en espèces, ces frais sont enregistrés en dette sur le compte client et devront être régularisés.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '6. Vérification de sécurité en fin de course',
              'Afin de protéger les passagers et les chauffeurs, si une course est clôturée à plus de 200 mètres de la destination prévue ou très rapidement après le départ (< 60 s), '
                  'une vérification de sécurité est proposée aux deux parties. En cas de signalement d\'incident, l\'encaissement est suspendu pour examen par l\'administration GMH VTC (validation intégrale, partielle à 50 % ou annulation totale).',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '7. Sécurité, urgences et responsabilité',
              'En cas de danger immédiat pendant un trajet, contactez directement les services d\'urgence (112) ou utilisez le bouton SOS de l\'application. '
                  'GMH MOTORS SASU intervient comme plateforme d\'intermédiation et centrale de réservation ; les chauffeurs partenaires sont des professionnels indépendants assurés pour le transport de personnes à titre onéreux. '
                  'GMH VTC ne saurait être tenue responsable des retards imputables aux conditions de circulation, travaux ou cas de force majeure.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              '8. Réclamations et médiation de la consommation',
              'Pour toute réclamation liée à une course, un tarif ou un comportement, contactez notre support depuis l\'application ou à contact@gmhvtc.fr en précisant la référence de la course. '
                  'À défaut de résolution amiable dans un délai de 30 jours, tout consommateur peut saisir gratuitement le médiateur de la consommation : '
                  'CM2C (adhésion en cours de finalisation) — 49 rue de Ponthieu, 75008 Paris — declarer-un-litige@cm2c.net — www.cm2c.net — 01 89 47 00 14.',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 2 : RGPD & Données personnelles ───
            _buildSectionHeader(context, 'POLITIQUE DE CONFIDENTIALITÉ (RGPD)'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Données collectées et finalités',
              'GMH MOTORS SASU collecte uniquement les données nécessaires à l\'exécution du service : identité (nom, prénom, e-mail, téléphone), '
                  'adresses et coordonnées GPS pendant la commande et le trajet actif, historique des réservations, reçus et échanges de messagerie sécurisés. '
                  'Les données de carte bancaire sont traitées exclusivement par Stripe et ne sont jamais stockées sur nos serveurs. '
                  'Aucun cookie publicitaire ni traceur tiers à visée commerciale n\'est utilisé.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Destinataires et transferts',
              'Les données strictement utiles à la prise en charge (prénom, position de départ, destination, téléphone en cours de course) sont transmises au chauffeur assigné. '
                  'Nos sous-traitants techniques (Google Firebase pour l\'hébergement et les notifications, Stripe pour les paiements, services de cartographie/routage) agissent dans le cadre de garanties conformes au RGPD (clauses contractuelles types pour tout traitement hors EEE).',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Durées de conservation',
              '• Compte client et profil : pendant toute la durée d\'utilisation du compte, puis suppression ou anonymisation après 3 ans d\'inactivité.\n'
                  '• Géolocalisation en direct : uniquement pendant la course active.\n'
                  '• Historique des trajets : 12 mois à des fins de support et sécurité.\n'
                  '• Pièces comptables, factures et reçus de paiement : 10 ans conformément à l\'article L123-22 du Code de commerce.',
            ),
            const SizedBox(height: 12),

            _buildParagraph(
              context,
              'Vos droits et réclamation CNIL',
              'Conformément au RGPD et à la loi Informatique et Libertés, vous disposez d\'un droit d\'accès, de rectification, de portabilité, d\'opposition et de suppression de vos données (y compris directement depuis votre Profil). '
                  'Vous pouvez également écrire à contact@gmhvtc.fr (réponse sous 30 jours maximum) ou introduire une réclamation auprès de la CNIL (www.cnil.fr).',
            ),

            const SizedBox(height: 32),
            Divider(color: context.divider),
            const SizedBox(height: 32),

            // ─── Section 3 : Propriété intellectuelle & Mentions légales ───
            _buildSectionHeader(context, 'PROPRIÉTÉ INTELLECTUELLE & MENTIONS LÉGALES'),
            const SizedBox(height: 16),

            _buildParagraph(
              context,
              'Propriété intellectuelle',
              'L\'ensemble des éléments de l\'application GMH VTC (marque, logo, interfaces, textes, codes sources) est la propriété exclusive de GMH MOTORS SASU. '
                  'Toute reproduction, extraction ou utilisation non autorisée est interdite.',
            ),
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
