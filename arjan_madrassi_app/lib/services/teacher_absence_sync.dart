import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// مزامنة الغياب الذي يسجله الأستاذ في ورقة التنقيط أو بوابة الغياب تلقائياً
/// مع بوابة الغياب في تطبيق "التدبير الإداري" وتطبيق أولياء الأمور.
/// المسار الموحد في Firestore:
/// schools/{schoolCode}/absence_daily/{className}_{yyyy-MM-dd}
class TeacherAbsenceSync {
  TeacherAbsenceSync._();

  static Future<String> _schoolCode() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString('school_code') ?? '').trim().toUpperCase();
  }

  static Future<void> recordAbsenceFromMarkSheet({
    required String className,
    required String studentCode,
    required String studentName,
    required int hourSlotIndex, // 0..7
    required bool isAbsent,
    required String teacherName,
    DateTime? date,
  }) async {
    final schoolCode = await _schoolCode();
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;

    final dateKey = DateFormat('yyyy-MM-dd').format(date ?? DateTime.now());
    final docId = '${className.trim()}_$dateKey';
    final docRef = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolCode)
        .collection('absence_daily')
        .doc(docId);

    try {
      final snap = await docRef.get();
      final Map<String, dynamic> data = snap.exists && snap.data() != null
          ? Map<String, dynamic>.from(snap.data()!)
          : {
              'classe': className.trim(),
              'date': dateKey,
              'records': <String, dynamic>{},
            };

      final records = Map<String, dynamic>.from(
        data['records'] is Map ? data['records'] as Map : {},
      );
      final stEntry = Map<String, dynamic>.from(
        records[studentCode] is Map
            ? records[studentCode] as Map
            : {
                'code': studentCode,
                'name': studentName,
                'hours': List<bool>.filled(8, false),
                'type': 'A',
                'justifie': false,
                'source': 'teacher_mark_sheet',
                'teacher': teacherName,
              },
      );
      final hours = List<bool>.from(
        stEntry['hours'] is List
            ? (stEntry['hours'] as List).map((e) => e == true)
            : List<bool>.filled(8, false),
      );
      while (hours.length < 8) {
        hours.add(false);
      }
      final safeIdx = hourSlotIndex.clamp(0, 7);
      hours[safeIdx] = isAbsent;
      stEntry['hours'] = hours;
      stEntry['updated_at'] =
          DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
      stEntry['teacher'] = teacherName;
      records[studentCode] = stEntry;

      data['records'] = records;
      data['updated_at'] = FieldValue.serverTimestamp();
      await docRef.set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  /// حفظ لائحة غياب حصة أو يوم كامل لقسم واحد
  static Future<void> saveDailyClassSession({
    required String className,
    required DateTime date,
    required List<Map<String, dynamic>> rows,
    required String teacherName,
    String source = 'teacher_absence_portal',
  }) async {
    final schoolCode = await _schoolCode();
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;

    final dateKey = DateFormat('yyyy-MM-dd').format(date);
    final docId = '${className.trim()}_$dateKey';
    final docRef = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolCode)
        .collection('absence_daily')
        .doc(docId);

    final Map<String, dynamic> records = {};
    final stamp = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    for (final r in rows) {
      final code = (r['code'] ?? '').toString().trim();
      final name = (r['name'] ?? '').toString().trim();
      final rawH = r['hours'] is List ? r['hours'] as List : const [];
      final hours = List<bool>.generate(
        8,
        (i) => i < rawH.length && rawH[i] == true,
      );
      if (code.isEmpty) continue;
      records[code] = {
        'code': code,
        'name': name,
        'hours': hours,
        'type': hours.any((e) => e) ? 'A' : '',
        'justifie': r['justifie'] == true,
        'source': source,
        'teacher': teacherName,
        'updated_at': stamp,
      };
    }

    await docRef.set({
      'classe': className.trim(),
      'date': dateKey,
      'records': records,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// قراءة غياب قسم في تاريخ معين لدمجه في واجهة الأستاذ
  static Future<Map<String, Map<String, dynamic>>> loadDailyClassSession({
    required String className,
    required DateTime date,
  }) async {
    final schoolCode = await _schoolCode();
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return {};

    final dateKey = DateFormat('yyyy-MM-dd').format(date);
    final docId = '${className.trim()}_$dateKey';
    try {
      final snap = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('absence_daily')
          .doc(docId)
          .get();
      if (!snap.exists || snap.data()?['records'] is! Map) return {};
      final raw = Map<String, dynamic>.from(snap.data()!['records'] as Map);
      final out = <String, Map<String, dynamic>>{};
      raw.forEach((k, v) {
        if (v is Map) out[k] = Map<String, dynamic>.from(v);
      });
      return out;
    } catch (_) {
      return {};
    }
  }
}
