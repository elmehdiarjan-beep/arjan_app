import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// مخزن وخدمة حركية التلاميذ (الوافدون والمغادرون وسجل المراسلات)
/// مشترك بين مركز الاستيراد (زر ملف التلاميذ ذو 3 أقسام) ومجلد حركية التلاميذ بمولد الوثائق.
class StudentMobilityStore {
  StudentMobilityStore._();

  static List<Map<String, dynamic>> incomingStudents = [];
  static List<Map<String, dynamic>> outgoingStudents = [];
  static List<Map<String, dynamic>> correspondenceLog = [];
  static Map<String, dynamic> headerSettings = {
    'school_name': '',
    'directorate': '',
    'academy': '',
    'city': '',
    'logo_height': 75.0,
    'date_font_size': 13.5,
    'hierarchy_font_size': 14.0,
    'table_font_size': 12.0,
    'body_font_size': 12.5,
    'footer_font_size': 11.0,
  };

  static bool _loaded = false;

  static Future<void> load(String schoolCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final incRaw = prefs.getString('mobility_incoming_$schoolCode');
      final outRaw = prefs.getString('mobility_outgoing_$schoolCode');
      final logRaw = prefs.getString('mobility_correspondence_$schoolCode');
      final cfgRaw = prefs.getString('mobility_header_cfg_$schoolCode');

      if (incRaw != null && incRaw.isNotEmpty) {
        incomingStudents = (jsonDecode(incRaw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (outRaw != null && outRaw.isNotEmpty) {
        outgoingStudents = (jsonDecode(outRaw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (logRaw != null && logRaw.isNotEmpty) {
        correspondenceLog = (jsonDecode(logRaw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (cfgRaw != null && cfgRaw.isNotEmpty) {
        headerSettings = {
          ...headerSettings,
          ...Map<String, dynamic>.from(jsonDecode(cfgRaw) as Map),
        };
      }
      _loaded = true;
    } catch (_) {}

    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('base_data')
            .doc('student_mobility')
            .get()
            .timeout(const Duration(seconds: 6));
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          if (d['incoming'] is List && (d['incoming'] as List).isNotEmpty) {
            incomingStudents = (d['incoming'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (d['outgoing'] is List && (d['outgoing'] as List).isNotEmpty) {
            outgoingStudents = (d['outgoing'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (d['correspondence'] is List) {
            correspondenceLog = (d['correspondence'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (d['header_settings'] is Map) {
            headerSettings = {
              ...headerSettings,
              ...Map<String, dynamic>.from(d['header_settings'] as Map),
            };
          }
          await saveLocalOnly(schoolCode);
        }
      } catch (_) {}
    }
  }

  static Future<void> ensureLoaded(String schoolCode) async {
    if (!_loaded) await load(schoolCode);
  }

  static Future<void> saveLocalOnly(String schoolCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mobility_incoming_$schoolCode', jsonEncode(incomingStudents));
      await prefs.setString('mobility_outgoing_$schoolCode', jsonEncode(outgoingStudents));
      await prefs.setString('mobility_correspondence_$schoolCode', jsonEncode(correspondenceLog));
      await prefs.setString('mobility_header_cfg_$schoolCode', jsonEncode(headerSettings));
    } catch (_) {}
  }

  static Future<void> save(String schoolCode) async {
    await saveLocalOnly(schoolCode);
    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('base_data')
            .doc('student_mobility')
            .set({
          'incoming': incomingStudents,
          'outgoing': outgoingStudents,
          'correspondence': correspondenceLog,
          'header_settings': headerSettings,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  /// استيراد ملفات مسار (ListEleveRecus أو ListElevePartant أو JSON)
  /// يدعم اختيار عدة ملفات لجميع المستويات دفعة واحدة مع التعرف التلقائي على المستوى والنوع.
  static Future<MobilityImportResult> importMassarFiles({
    required String schoolCode,
    required bool? forceIncoming, // null = auto detect from sheet/headers
  }) async {
    const group = XTypeGroup(
      label: 'Massar Mobility Files',
      extensions: ['xlsx', 'xls', 'json'],
    );
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty) {
      return const MobilityImportResult(incomingAdded: 0, outgoingAdded: 0, cancelled: true);
    }

    int incAdded = 0;
    int outAdded = 0;
    String detectedSchool = '';
    String detectedDir = '';
    String detectedAcademy = '';

    for (final file in files) {
      final bytes = await file.readAsBytes();
      final lowerName = file.name.toLowerCase();

      if (lowerName.endsWith('.json')) {
        try {
          final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
          if (decoded is Map) {
            if (decoded['incoming'] is List) {
              for (final item in decoded['incoming']) {
                if (item is Map) {
                  _upsertRecord(incomingStudents, Map<String, dynamic>.from(item));
                  incAdded++;
                }
              }
            }
            if (decoded['outgoing'] is List) {
              for (final item in decoded['outgoing']) {
                if (item is Map) {
                  _upsertRecord(outgoingStudents, Map<String, dynamic>.from(item));
                  outAdded++;
                }
              }
            }
          }
        } catch (_) {}
        continue;
      }

      final excel = Excel.decodeBytes(bytes);
      for (final sheetName in excel.tables.keys) {
        final sheet = excel.tables[sheetName];
        if (sheet == null || sheet.rows.isEmpty) continue;

        final sLow = sheetName.toLowerCase();
        bool isIncoming = forceIncoming ??
            (sLow.contains('recu') ||
                sLow.contains('وافد') ||
                lowerName.contains('recu') ||
                lowerName.contains('وافد'));
        bool isOutgoing = forceIncoming == false ||
            (!isIncoming &&
                (sLow.contains('partant') ||
                    sLow.contains('مغادر') ||
                    lowerName.contains('partant') ||
                    lowerName.contains('مغادر')));

        String level = '';
        int headerRow = -1;

        for (int r = 0; r < sheet.rows.length && r < 20; r++) {
          final row = sheet.rows[r];
          final vals = row.map((c) => (c?.value?.toString() ?? '').trim()).toList();
          final joined = vals.join(' ');
          if (joined.contains('الوافدون') || joined.contains('الوافدين')) {
            isIncoming = forceIncoming ?? true;
            isOutgoing = !isIncoming;
          } else if (joined.contains('المغادرون') || joined.contains('المغادرين')) {
            isOutgoing = forceIncoming == false || !isIncoming;
            isIncoming = !isOutgoing;
          }

          for (int c = 0; c < vals.length; c++) {
            final v = vals[c];
            if (v.contains('الأكاديمية')) {
              final next = _nextNonEmpty(vals, c + 1);
              if (next.isNotEmpty) detectedAcademy = next;
            }
            if (v.contains('المديرية')) {
              final next = _nextNonEmpty(vals, c + 1);
              if (next.isNotEmpty) detectedDir = next;
            }
            if (v.contains('المؤسسة:')) {
              final next = _nextNonEmpty(vals, c + 1);
              if (next.isNotEmpty) detectedSchool = next;
            }
            if (v.contains('المستوى')) {
              final next = _nextNonEmpty(vals, c + 1);
              if (next.isNotEmpty) level = next;
            }
          }

          if (vals.any((v) => v.contains('رقم التلميذ') || v.contains('رمز مسار'))) {
            headerRow = r;
            break;
          }
        }

        if (headerRow == -1) continue;
        final headerVals = sheet.rows[headerRow]
            .map((c) => (c?.value?.toString() ?? '').trim())
            .toList();

        // إذا لم يُحدد النوع، نستنتج من أعمدة المؤسسة
        if (!isIncoming && !isOutgoing) {
          if (headerVals.any((h) => h.contains('الأصلية'))) {
            isIncoming = true;
          } else {
            isOutgoing = true;
          }
        }

        int colCode = _findCol(headerVals, ['رقم التلميذ', 'رمز مسار', 'الرمز']);
        int colLast = _findCol(headerVals, ['النسب']);
        int colFirst = _findCol(headerVals, ['الإسم', 'الاسم']);
        int colDate = _findCol(headerVals, ['تاريخ التحويل', 'تاريخ المغادرة', 'التاريخ']);
        int colType = _findCol(headerVals, ['نوع التحويل', 'النوع']);
        int colOrigSchool = _findCol(headerVals, ['المؤسسة الأصلية', 'مؤسسة الأصل']);
        int colOrigDir = _findCol(headerVals, ['م. الإقليمية الأصلية', 'المديرية الأصلية']);
        int colOrigAcad = _findCol(headerVals, ['الأكاديمية الأصلية', 'أكاديمية الأصل']);
        int colDestSchool = _findCol(headerVals, ['مؤسسة الإستقبال', 'مؤسسة الاستقبال', 'المؤسسة المستقبلة']);
        int colDestDir = _findCol(headerVals, ['م. الإقليمية الاستقبال', 'المديرية الإستقبال', 'م. الإقليمية الإستقبال']);
        int colDestAcad = _findCol(headerVals, ['أكاديمية الإستقبال', 'أكاديمية الاستقبال']);

        for (int r = headerRow + 1; r < sheet.rows.length; r++) {
          final row = sheet.rows[r];
          if (row.isEmpty) continue;
          String getC(int idx) =>
              (idx >= 0 && idx < row.length) ? (row[idx]?.value?.toString() ?? '').trim() : '';

          final code = getC(colCode >= 0 ? colCode : 0);
          if (code.isEmpty || !RegExp(r'^[A-Za-z]\d{6,12}$').hasMatch(code)) continue;

          final lastName = getC(colLast >= 0 ? colLast : 1);
          final firstName = getC(colFirst >= 0 ? colFirst : 2);
          final fullName = '$lastName $firstName'.trim();
          final transferDate = getC(colDate >= 0 ? colDate : 3);
          final transferType = getC(colType >= 0 ? colType : 4);

          final partnerSchool = isIncoming
              ? getC(colOrigSchool >= 0 ? colOrigSchool : 6)
              : getC(colDestSchool >= 0 ? colDestSchool : 6);
          final partnerDir = isIncoming
              ? getC(colOrigDir >= 0 ? colOrigDir : 7)
              : getC(colDestDir >= 0 ? colDestDir : 7);
          final partnerAcad = isIncoming
              ? getC(colOrigAcad >= 0 ? colOrigAcad : 8)
              : getC(colDestAcad >= 0 ? colDestAcad : 8);

          final rec = <String, dynamic>{
            'code': code,
            'last_name': lastName,
            'first_name': firstName,
            'full_name': fullName,
            'level': level,
            'transfer_date': transferDate,
            'transfer_type': transferType,
            'partner_school': partnerSchool,
            'partner_directorate': partnerDir,
            'partner_academy': partnerAcad,
            'status': isIncoming ? 'في انتظار طلب الملف' : 'لم يُطلب بعد',
            'request_ref': '',
            'request_date': '',
            'sent_ref': '',
            'sent_date': '',
            'notes': '',
            'updated_at': DateTime.now().toIso8601String(),
          };

          if (isIncoming) {
            _upsertRecord(incomingStudents, rec);
            incAdded++;
          } else {
            _upsertRecord(outgoingStudents, rec);
            outAdded++;
          }
        }
      }
    }

    if (detectedSchool.isNotEmpty && (headerSettings['school_name'] ?? '').toString().isEmpty) {
      headerSettings['school_name'] = detectedSchool;
    }
    if (detectedDir.isNotEmpty && (headerSettings['directorate'] ?? '').toString().isEmpty) {
      headerSettings['directorate'] = detectedDir;
    }
    if (detectedAcademy.isNotEmpty && (headerSettings['academy'] ?? '').toString().isEmpty) {
      headerSettings['academy'] = detectedAcademy;
    }

    await save(schoolCode);
    return MobilityImportResult(incomingAdded: incAdded, outgoingAdded: outAdded, cancelled: false);
  }

  static void _upsertRecord(List<Map<String, dynamic>> target, Map<String, dynamic> incoming) {
    final code = (incoming['code'] ?? '').toString().trim().toUpperCase();
    final idx = target.indexWhere((e) => (e['code'] ?? '').toString().trim().toUpperCase() == code);
    if (idx != -1) {
      target[idx] = {
        ...target[idx],
        ...incoming,
        'status': (target[idx]['status'] ?? incoming['status'] ?? '').toString(),
        'request_ref': (target[idx]['request_ref'] ?? '').toString(),
        'request_date': (target[idx]['request_date'] ?? '').toString(),
        'sent_ref': (target[idx]['sent_ref'] ?? '').toString(),
        'sent_date': (target[idx]['sent_date'] ?? '').toString(),
      };
    } else {
      target.add(incoming);
    }
  }

  static String _nextNonEmpty(List<String> row, int start) {
    for (int i = start; i < row.length && i < start + 4; i++) {
      final v = row[i].trim();
      if (v.isNotEmpty && v != ':') return v;
    }
    return '';
  }

  static int _findCol(List<String> headers, List<String> keywords) {
    for (int i = 0; i < headers.length; i++) {
      final h = headers[i].replaceAll(' ', '');
      for (final kw in keywords) {
        if (h.contains(kw.replaceAll(' ', ''))) return i;
      }
    }
    return -1;
  }

  static Future<String?> exportBackupJson() async {
    final payload = jsonEncode({
      'exported_at': DateTime.now().toIso8601String(),
      'incoming': incomingStudents,
      'outgoing': outgoingStudents,
      'correspondence': correspondenceLog,
      'header_settings': headerSettings,
    });
    if (kIsWeb) return null;
    final path = await getSaveLocation(suggestedName: 'arjan_mobility_backup.json');
    if (path == null) return null;
    final f = File(path.path);
    await f.writeAsString(payload, flush: true);
    return f.path;
  }
}

class MobilityImportResult {
  final int incomingAdded;
  final int outgoingAdded;
  final bool cancelled;

  const MobilityImportResult({
    required this.incomingAdded,
    required this.outgoingAdded,
    this.cancelled = false,
  });
}
