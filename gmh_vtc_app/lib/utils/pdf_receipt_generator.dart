import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';

class PdfReceiptGenerator {
  static Future<void> generateAndPrintReceipt(Map<String, dynamic> rideData) async {
    final pdf = pw.Document();

    final date = (rideData['createdAt'] != null)
        ? (rideData['createdAt'] as dynamic).toDate()
        : DateTime.now();
    final formattedDate = DateFormat('dd MMM yyyy, HH:mm').format(date);
    
    final price = rideData['finalPrice'] ?? rideData['price'] ?? 0.0;
    final basePrice = rideData['price'] ?? 0.0;
    final waitTimeFee = rideData['waitTimeFee'] ?? 0.0;
    final pickup = rideData['pickup']?['address'] ?? 'Adresse de départ';
    final dropoff = rideData['destination']?['address'] ??
        rideData['dropoff']?['address'] ??
        rideData['destinationAddress'] ??
        'Adresse d\'arrivée';
    final distanceText = rideData['distanceText'] ?? '-';
    final durationText = rideData['durationText'] ?? '-';
    final driverName = rideData['driverName'] ?? 'Chauffeur GMH';

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Padding(
            padding: const pw.EdgeInsets.all(32),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Header
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('GMH VTC', style: pw.TextStyle(fontSize: 32, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                    pw.Text('REÇU', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Text('Date: $formattedDate', style: const pw.TextStyle(fontSize: 14)),
                pw.Text('Chauffeur: $driverName', style: const pw.TextStyle(fontSize: 14)),
                pw.SizedBox(height: 30),
                
                // Route details
                pw.Text('Détails du trajet', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 10),
                pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Départ: $pickup', style: const pw.TextStyle(fontSize: 14)),
                      pw.SizedBox(height: 8),
                      pw.Text('Arrivée: $dropoff', style: const pw.TextStyle(fontSize: 14)),
                      pw.SizedBox(height: 8),
                      pw.Text('Distance: $distanceText', style: const pw.TextStyle(fontSize: 14)),
                      pw.SizedBox(height: 8),
                      pw.Text('Durée estimée: $durationText', style: const pw.TextStyle(fontSize: 14)),
                    ]
                  )
                ),
                pw.SizedBox(height: 30),

                // Pricing
                pw.Text('Détails de facturation', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 10),
                pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                  ),
                  child: pw.Column(
                    children: [
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Prix de base'),
                          pw.Text('${basePrice.toStringAsFixed(2)} €'),
                        ],
                      ),
                      if (waitTimeFee > 0) ...[
                        pw.SizedBox(height: 8),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text('Frais d\'attente'),
                            pw.Text('${waitTimeFee.toStringAsFixed(2)} €'),
                          ],
                        ),
                      ],
                      pw.SizedBox(height: 8),
                      pw.Divider(color: PdfColors.grey300),
                      pw.SizedBox(height: 8),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('TOTAL', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 16)),
                          pw.Text('${price.toStringAsFixed(2)} €', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 16, color: PdfColors.blue900)),
                        ],
                      ),
                    ]
                  )
                ),
                
                pw.Spacer(),
                // Footer
                pw.Center(
                  child: pw.Text('Merci d\'avoir voyagé avec GMH VTC', style: pw.TextStyle(color: PdfColors.grey600)),
                ),
              ],
            ),
          );
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'Recu_GMH_VTC_$formattedDate.pdf',
    );
  }
}
