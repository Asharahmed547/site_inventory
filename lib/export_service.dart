import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'theme.dart';

class ExportService {
  static Future<void> exportDailyReportPdf({
    required String siteName,
    required DateTime date,
    required List<ItemMap> balances,
    required Map<String, double> requirements,
    required List<ItemMap> entries,
    required List<ItemMap> progressLines,
    required List<ItemMap> workingLines,
    required List<ItemMap> manpowerLines,
    required bool priceEnabled,
  }) async {
    final doc = pw.Document();
    final received = entries.where((e) => e['entry_type'] == 'received').toList();
    final utilized = entries.where((e) => e['entry_type'] == 'utilized').toList();

    final dark = PdfColor.fromHex('#111827');
    final brand = PdfColor.fromHex('#0F62FE');
    final subtle = PdfColor.fromHex('#F9FAFB');
    final border = PdfColor.fromHex('#D1D5DB');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: dark, width: 1.2),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'MEMON REAL ESTATE',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: dark,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'Daily Site Progress & Material Report',
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Site: $siteName',
                      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'Date: ${showDate(date)}',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          _pdfHeader('1. MATERIAL SUMMARY (REQUIRED / IN / OUT / BALANCE)', brand),
          pw.SizedBox(height: 6),
          if (balances.isEmpty)
            pw.Text('Nill', style: const pw.TextStyle(fontSize: 10))
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              headerDecoration: pw.BoxDecoration(color: subtle),
              border: pw.TableBorder.all(color: border, width: 0.6),
              headers: ['Material', 'Unit', 'Required', 'Received', 'Utilized', 'Balance'],
              data: [
                for (final b in balances)
                  [
                    '${b['item_name']}',
                    '${b['unit']}',
                    requirements['${b['item_id']}'] != null
                        ? fmtNum(requirements['${b['item_id']}'])
                        : 'Nill',
                    fmtNum(b['total_received']),
                    fmtNum(b['total_utilized']),
                    fmtNum(b['balance']),
                  ]
              ],
            ),
          pw.SizedBox(height: 14),

          _pdfHeader('2. TODAY\'S MATERIAL ACTIVITY (${showDate(date)})', brand),
          pw.SizedBox(height: 6),
          if (received.isEmpty && utilized.isEmpty)
            pw.Text('Nill', style: const pw.TextStyle(fontSize: 10))
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              headerDecoration: pw.BoxDecoration(color: subtle),
              border: pw.TableBorder.all(color: border, width: 0.6),
              headers: [
                'Type',
                'Material',
                'Quantity',
                'Used At / Supplier',
                if (priceEnabled) 'Rate',
              ],
              data: [
                for (final e in entries)
                  [
                    e['entry_type'] == 'received' ? 'RECEIVED' : 'UTILIZED',
                    '${(e['items'] as ItemMap?)?['name'] ?? 'Item'}',
                    '${fmtNum(e['quantity'])} ${(e['items'] as ItemMap?)?['unit'] ?? ''}',
                    e['entry_type'] == 'received'
                        ? '${e['supplier'] ?? '-'}'
                        : '${e['location'] ?? '-'}',
                    if (priceEnabled)
                      e['price'] != null ? 'Rs ${fmtNum(e['price'])}' : 'Price not entered',
                  ]
              ],
            ),
          pw.SizedBox(height: 14),

          _pdfLinesBlock('3. PROGRESS', progressLines, brand),
          pw.SizedBox(height: 12),
          _pdfLinesBlock('4. WORKING', workingLines, brand),
          pw.SizedBox(height: 12),
          _pdfLinesBlock('5. MAN POWER', manpowerLines, brand),
        ],
      ),
    );

    await Printing.layoutPdf(
      name: 'Memon_Real_Estate_${siteName}_${dbDate(date)}.pdf',
      onLayout: (format) async => doc.save(),
    );
  }

  static pw.Widget _pdfHeader(String text, PdfColor color) {
    return pw.Text(
      text,
      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: color),
    );
  }

  static pw.Widget _pdfLinesBlock(String title, List<ItemMap> lines, PdfColor color) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _pdfHeader(title, color),
        pw.SizedBox(height: 4),
        if (lines.isEmpty)
          pw.Text('• Nill', style: const pw.TextStyle(fontSize: 10))
        else
          for (final l in lines)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 2),
              child: pw.Text('• ${l['title']}', style: const pw.TextStyle(fontSize: 10)),
            ),
      ],
    );
  }

  static Future<String> exportEntriesExcel({
    required String filenamePrefix,
    required List<ItemMap> entries,
    required bool priceEnabled,
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel['Stock Entries'];
    excel.delete('Sheet1');

    final headers = [
      TextCellValue('Date'),
      TextCellValue('Site'),
      TextCellValue('Type'),
      TextCellValue('Material'),
      TextCellValue('Quantity'),
      TextCellValue('Unit'),
      TextCellValue('Used At / Supplier'),
      if (priceEnabled) TextCellValue('Rate (Rs)'),
      TextCellValue('Note'),
    ];
    sheet.appendRow(headers);

    for (final e in entries) {
      final item = e['items'] as ItemMap?;
      final site = e['sites'] as ItemMap?;
      final isIn = e['entry_type'] == 'received';
      sheet.appendRow([
        TextCellValue('${e['entry_date'] ?? ''}'),
        TextCellValue('${site?['name'] ?? ''}'),
        TextCellValue(isIn ? 'Received (IN)' : 'Utilized (OUT)'),
        TextCellValue('${item?['name'] ?? ''}'),
        DoubleCellValue((e['quantity'] as num?)?.toDouble() ?? 0),
        TextCellValue('${item?['unit'] ?? ''}'),
        TextCellValue(isIn ? '${e['supplier'] ?? ''}' : '${e['location'] ?? ''}'),
        if (priceEnabled)
          TextCellValue(e['price'] != null ? fmtNum(e['price']) : 'Price not entered'),
        TextCellValue('${e['note'] ?? ''}'),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) throw Exception('Failed to encode Excel file.');

    final fileName = '${filenamePrefix}_${dbDate(DateTime.now())}.xlsx';
    if (kIsWeb) {
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: fileName);
      return fileName;
    }

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);

    if (Platform.isAndroid || Platform.isIOS) {
      await Share.shareXFiles([XFile(file.path)], text: 'Memon Real Estate Stock Export');
    }
    return file.path;
  }
}
