import 'dart:convert';
import 'dart:io';
import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// خدمة التصدير السريع (100% دون أنترنت باستخدام خط Amiri المدمج)
/// تدعم Excel / PDF / Word لورقة التنقيط + جميع وثائق بوابة مولد الوثائق.
class TeacherExportService {
  TeacherExportService._();

  static pw.Font? _regularFont;
  static pw.Font? _boldFont;

  static Future<(pw.Font, pw.Font)> _fonts() async {
    if (_regularFont != null && _boldFont != null) {
      return (_regularFont!, _boldFont!);
    }
    try {
      final regData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
      _regularFont = pw.Font.ttf(regData);
      _boldFont = pw.Font.ttf(boldData);
    } catch (_) {
      _regularFont = await PdfGoogleFonts.cairoRegular();
      _boldFont = await PdfGoogleFonts.cairoBold();
    }
    return (_regularFont!, _boldFont!);
  }

  static String _safePdf(String input) => input
      .replaceAll(RegExp(r'[^\x20-\x7E\u0600-\u06FF\u0750-\u077F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static Future<String?> saveBytesWithDialog({
    required Uint8List bytes,
    required String suggestedName,
    String mimeType = 'application/octet-stream',
  }) async {
    if (kIsWeb) {
      return null;
    }
    final loc = await getSaveLocation(suggestedName: suggestedName);
    if (loc != null && loc.path.isNotEmpty) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      return loc.path;
    }
    return null;
  }

  /// تصدير ورقة التنقيط إلى Excel (.xlsx)
  static Future<String?> exportMarkSheetExcel({
    required String className,
    required String subjectName,
    required String teacherName,
    required bool includeActivities,
    required List<Map<String, dynamic>> rows,
  }) async {
    final excel = Excel.createExcel();
    final sheetName = 'ورقة التنقيط';
    final sh = excel[sheetName];
    if (excel.tables.containsKey('Sheet1')) excel.delete('Sheet1');

    sh.appendRow([
      TextCellValue('المادة: $subjectName'),
      TextCellValue('القسم: $className'),
      TextCellValue('الأستاذ(ة): $teacherName'),
      TextCellValue('التاريخ: ${DateFormat('yyyy/MM/dd').format(DateTime.now())}'),
    ]);

    final headers = <CellValue>[
      TextCellValue('ر.ت'),
      TextCellValue('رقم مسار'),
      TextCellValue('الاسم الكامل'),
      TextCellValue('فرض 1'),
      TextCellValue('فرض 2'),
      TextCellValue('فرض 3'),
      if (includeActivities) ...[
        TextCellValue('المشاركة /5'),
        TextCellValue('المواظبة /5'),
        TextCellValue('التحضير /5'),
        TextCellValue('السلوك والتحفيز /5'),
        TextCellValue('مجموع الأنشطة /20'),
      ],
      TextCellValue('المعدل /20'),
      TextCellValue('الملاحظة'),
    ];
    sh.appendRow(headers);

    for (final r in rows) {
      final avg = (r['average'] as num?)?.toDouble() ?? 0;
      final actSum = ((r['participation'] as num?)?.toDouble() ?? 0) +
          ((r['absence_score'] as num?)?.toDouble() ?? 0) +
          ((r['preparation'] as num?)?.toDouble() ?? 0) +
          ((r['behavior'] as num?)?.toDouble() ?? 0);
      sh.appendRow([
        IntCellValue((r['index'] as num?)?.toInt() ?? 0),
        TextCellValue((r['code'] ?? '').toString()),
        TextCellValue((r['name'] ?? '').toString()),
        TextCellValue(r['exam1'] == null ? '' : '${r['exam1']}'),
        TextCellValue(r['exam2'] == null ? '' : '${r['exam2']}'),
        TextCellValue(r['exam3'] == null ? '' : '${r['exam3']}'),
        if (includeActivities) ...[
          DoubleCellValue((r['participation'] as num?)?.toDouble() ?? 5),
          DoubleCellValue((r['absence_score'] as num?)?.toDouble() ?? 5),
          DoubleCellValue((r['preparation'] as num?)?.toDouble() ?? 5),
          DoubleCellValue((r['behavior'] as num?)?.toDouble() ?? 5),
          DoubleCellValue(double.parse(actSum.toStringAsFixed(2))),
        ],
        DoubleCellValue(double.parse(avg.toStringAsFixed(2))),
        TextCellValue((r['remark'] ?? '').toString()),
      ]);
    }

    final encoded = excel.encode();
    if (encoded == null) return null;
    final cleanCls = className.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
    return saveBytesWithDialog(
      bytes: Uint8List.fromList(encoded),
      suggestedName: 'ورقة_التنقيط_$cleanCls.xlsx',
    );
  }

  /// تصدير ورقة التنقيط إلى Word (.doc — يفتح مباشرة في Microsoft Word و LibreOffice بتنسيق عربي RTL)
  static Future<String?> exportMarkSheetWord({
    required String schoolName,
    required String className,
    required String subjectName,
    required String teacherName,
    required bool includeActivities,
    required List<Map<String, dynamic>> rows,
  }) async {
    final today = DateFormat('yyyy/MM/dd').format(DateTime.now());
    final sb = StringBuffer()
      ..writeln(
          '<!DOCTYPE html><html dir="rtl" lang="ar"><head><meta charset="utf-8">')
      ..writeln('<style>')
      ..writeln(
          'body{font-family:Arial,Traditional Arabic,sans-serif;direction:rtl;margin:20px;}')
      ..writeln('h2,p{margin:4px 0;text-align:center;}')
      ..writeln(
          'table{width:100%;border-collapse:collapse;margin-top:12px;font-size:12px;}')
      ..writeln(
          'th,td{border:1px solid #333;padding:5px;text-align:center;}')
      ..writeln('th{background:#dbeafe;font-weight:bold;}')
      ..writeln('td.name{text-align:right;}')
      ..writeln('</style></head><body>')
      ..writeln('<h2>$schoolName</h2>')
      ..writeln('<h2>ورقة التنقيط والأنشطة المندمجة</h2>')
      ..writeln(
          '<p><b>القسم:</b> $className &nbsp;|&nbsp; <b>المادة:</b> $subjectName &nbsp;|&nbsp; <b>الأستاذ(ة):</b> $teacherName &nbsp;|&nbsp; <b>التاريخ:</b> $today</p>')
      ..writeln('<table><thead><tr>')
      ..writeln('<th>ر.ت</th><th>رقم مسار</th><th>الاسم الكامل</th><th>فرض 1</th><th>فرض 2</th><th>فرض 3</th>');

    if (includeActivities) {
      sb.writeln(
          '<th>المشاركة</th><th>المواظبة</th><th>التحضير</th><th>السلوك والتحفيز</th><th>الأنشطة /20</th>');
    }
    sb.writeln('<th>المعدل /20</th><th>الملاحظة</th></tr></thead><tbody>');

    for (final r in rows) {
      final actSum = ((r['participation'] as num?)?.toDouble() ?? 0) +
          ((r['absence_score'] as num?)?.toDouble() ?? 0) +
          ((r['preparation'] as num?)?.toDouble() ?? 0) +
          ((r['behavior'] as num?)?.toDouble() ?? 0);
      final avg = ((r['average'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
      sb.write('<tr>');
      sb.write('<td>${r['index'] ?? ''}</td>');
      sb.write('<td>${r['code'] ?? ''}</td>');
      sb.write('<td class="name">${r['name'] ?? ''}</td>');
      sb.write('<td>${r['exam1'] ?? '-'}</td>');
      sb.write('<td>${r['exam2'] ?? '-'}</td>');
      sb.write('<td>${r['exam3'] ?? '-'}</td>');
      if (includeActivities) {
        sb.write('<td>${r['participation'] ?? 5}</td>');
        sb.write('<td>${r['absence_score'] ?? 5}</td>');
        sb.write('<td>${r['preparation'] ?? 5}</td>');
        sb.write('<td>${r['behavior'] ?? 5}</td>');
        sb.write('<td>${actSum.toStringAsFixed(1)}</td>');
      }
      sb.write('<td><b>$avg</b></td>');
      sb.write('<td class="name">${r['remark'] ?? ''}</td>');
      sb.writeln('</tr>');
    }

    sb.writeln('</tbody></table>');
    sb.writeln(
        '<p style="margin-top:24px;text-align:left;">توقيع الأستاذ(ة): ...............................</p>');
    sb.writeln('</body></html>');

    final cleanCls = className.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
    return saveBytesWithDialog(
      bytes: Uint8List.fromList(utf8.encode(sb.toString())),
      suggestedName: 'ورقة_التنقيط_$cleanCls.doc',
    );
  }

  /// تصدير/طباعة ورقة التنقيط إلى PDF (فوري ودون أنترنت)
  static Future<void> printMarkSheetPdf({
    required String schoolName,
    required String className,
    required String subjectName,
    required String teacherName,
    required bool includeActivities,
    required List<Map<String, dynamic>> rows,
  }) async {
    final (font, boldFont) = await _fonts();
    final pdf = pw.Document();
    final today = DateFormat('yyyy/MM/dd').format(DateTime.now());

    final headers = <String>[
      'الملاحظة',
      'المعدل',
      if (includeActivities) ...['الأنشطة', 'السلوك', 'التحضير', 'المواظبة', 'المشاركة'],
      'ف3',
      'ف2',
      'ف1',
      'الاسم الكامل',
      'مسار',
      'ر.ت',
    ];

    final tableData = rows.map((r) {
      final actSum = ((r['participation'] as num?)?.toDouble() ?? 0) +
          ((r['absence_score'] as num?)?.toDouble() ?? 0) +
          ((r['preparation'] as num?)?.toDouble() ?? 0) +
          ((r['behavior'] as num?)?.toDouble() ?? 0);
      return <String>[
        _safePdf((r['remark'] ?? '').toString()),
        ((r['average'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
        if (includeActivities) ...[
          actSum.toStringAsFixed(1),
          '${r['behavior'] ?? 5}',
          '${r['preparation'] ?? 5}',
          '${r['absence_score'] ?? 5}',
          '${r['participation'] ?? 5}',
        ],
        r['exam3'] == null ? '-' : '${r['exam3']}',
        r['exam2'] == null ? '-' : '${r['exam2']}',
        r['exam1'] == null ? '-' : '${r['exam1']}',
        _safePdf((r['name'] ?? '').toString()),
        _safePdf((r['code'] ?? '').toString()),
        '${r['index'] ?? ''}',
      ];
    }).toList();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(20),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(_safePdf(schoolName),
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
              pw.Text('ورقة التنقيط والأنشطة المندمجة',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 15)),
              pw.Text('التاريخ: $today', style: const pw.TextStyle(fontSize: 11)),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'القسم: ${_safePdf(className)}   |   المادة: ${_safePdf(subjectName)}   |   الأستاذ(ة): ${_safePdf(teacherName)}',
            style: const pw.TextStyle(fontSize: 11),
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blue100),
            headers: headers,
            data: tableData,
          ),
          pw.SizedBox(height: 18),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Text('توقيع الأستاذ(ة): ............................',
                style: const pw.TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'ورقة_التنقيط_${_safePdf(className)}.pdf',
    );
  }

  /// توليد وطباعة وثائق الأستاذ الرسمية (لائحة، تقرير إداري/سلوكي/تربوي/نقطة الصفر، محضر الدعم...)
  static Future<void> printOfficialDocumentPdf({
    required String schoolName,
    required String regionInfo,
    required String title,
    required String teacherName,
    required String subjectName,
    required String className,
    required String bodyText,
    List<List<String>> tableHeadersAndRows = const [],
    bool landscape = false,
  }) async {
    final (font, boldFont) = await _fonts();
    final pdf = pw.Document();
    final today = DateFormat('yyyy/MM/dd').format(DateTime.now());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (_) => [
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(width: 1.2)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('المملكة المغربية — وزارة التربية الوطنية',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    if (regionInfo.trim().isNotEmpty)
                      pw.Text(_safePdf(regionInfo), style: const pw.TextStyle(fontSize: 9)),
                    pw.Text(_safePdf(schoolName),
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                  ],
                ),
                pw.Text('التاريخ: $today', style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Center(
            child: pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.blueGrey700, width: 1),
                color: PdfColors.blue50,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                _safePdf(title),
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'الأستاذ(ة): ${_safePdf(teacherName)}   |   المادة: ${_safePdf(subjectName)}   |   القسم: ${_safePdf(className)}',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          if (bodyText.trim().isNotEmpty)
            pw.Text(
              bodyText,
              style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 5),
              textAlign: pw.TextAlign.justify,
            ),
          if (tableHeadersAndRows.length >= 2) ...[
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              headers: tableHeadersAndRows.first,
              data: tableHeadersAndRows.sublist(1),
            ),
          ],
          pw.SizedBox(height: 28),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('توقيع السيد(ة) المدير(ة) / الحارس العام',
                  style: const pw.TextStyle(fontSize: 10.5)),
              pw.Text('توقيع الأستاذ(ة): ${_safePdf(teacherName)}',
                  style: const pw.TextStyle(fontSize: 10.5)),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: '${_safePdf(title)}_${_safePdf(className)}.pdf',
    );
  }

  /// البحث عن ملف generate_pdf_word.exe على نظام ويندوز فقط
  static String? _findPythonGeneratorExe() {
    if (kIsWeb || !Platform.isWindows) return null;
    final appDir = File(Platform.resolvedExecutable).parent.path;
    final curDir = Directory.current.path;
    final candidates = <String>[
      '$appDir\\data\\flutter_assets\\assets\\bin\\generate_pdf_word.exe',
      '$appDir\\assets\\bin\\generate_pdf_word.exe',
      '$appDir\\generate_pdf_word.exe',
      '$curDir\\assets\\bin\\generate_pdf_word.exe',
      '$curDir\\generate_pdf_word.exe',
    ];
    for (final p in candidates) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  /// توليد وثيقة رسمية عالية الجودة عبر generate_pdf_word.exe على ويندوز فقط.
  /// يُرجع true إذا نجح التوليد والعرض، و false ليتم اللجوء تلقائياً إلى محرك Dart الاحتياطي.
  static Future<bool> tryPrintViaPythonWindows({
    required Map<String, dynamic> payload,
    required String pdfJobName,
  }) async {
    if (kIsWeb || !Platform.isWindows) return false;
    final exePath = _findPythonGeneratorExe();
    if (exePath == null) return false;

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final tempDir = Directory.systemTemp.path;
    final jsonPath = '$tempDir${Platform.pathSeparator}arjan_doc_$stamp.json';
    final outPdfPath = '$tempDir${Platform.pathSeparator}arjan_doc_$stamp.pdf';

    try {
      final finalPayload = Map<String, dynamic>.from(payload)
        ..['output_path'] = outPdfPath;
      await File(jsonPath).writeAsString(
        jsonEncode(finalPayload),
        encoding: utf8,
        flush: true,
      );

      final result = await Process.run(
        exePath,
        [jsonPath],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );

      final pdfFile = File(outPdfPath);
      if (result.exitCode == 0 && await pdfFile.exists()) {
        final bytes = await pdfFile.readAsBytes();
        if (bytes.isNotEmpty) {
          await Printing.layoutPdf(
            onLayout: (_) async => bytes,
            name: '${_safePdf(pdfJobName)}.pdf',
          );
          return true;
        }
      }
      debugPrint('Python PDF generator failed (${result.exitCode}): ${result.stderr}');
      return false;
    } catch (e) {
      debugPrint('Python PDF generator exception: $e');
      return false;
    } finally {
      try {
        final jf = File(jsonPath);
        if (await jf.exists()) await jf.delete();
      } catch (_) {}
      try {
        final pf = File(outPdfPath);
        if (await pf.exists()) await pf.delete();
      } catch (_) {}
    }
  }
}
