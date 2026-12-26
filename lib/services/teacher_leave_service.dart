import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// خدمة رخص الأساتذة (تظهر عبارة "في رخصة" تلقائياً في جداول الأستاذ والأقسام طوال المدة)
class TeacherLeaveService {
  TeacherLeaveService._();

  /// خريطة: اسم الأستاذ (بعد التنظيف) -> قائمة الرخص [{start: 'yyyy-MM-dd', end: 'yyyy-MM-dd', reason: '...'}]
  static Map<String, List<Map<String, String>>> leavesByTeacher = {};

  static String _norm(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static Future<void> load(String schoolCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('teacher_leaves_$schoolCode');
      if (raw != null && raw.isNotEmpty) {
        final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        leavesByTeacher = decoded.map((k, v) => MapEntry(
              k,
              (v as List)
                  .whereType<Map>()
                  .map((e) => e.map((ek, ev) => MapEntry(ek.toString(), ev.toString())))
                  .toList(),
            ));
      }
    } catch (_) {}

    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('settings')
            .doc('teacher_leaves')
            .get()
            .timeout(const Duration(seconds: 6));
        if (doc.exists && doc.data()?['leaves'] is Map) {
          final rawMap = Map<String, dynamic>.from(doc.data()!['leaves'] as Map);
          leavesByTeacher = rawMap.map((k, v) => MapEntry(
                k,
                (v as List)
                    .whereType<Map>()
                    .map((e) => e.map((ek, ev) => MapEntry(ek.toString(), ev.toString())))
                    .toList(),
              ));
        }
      } catch (_) {}
    }
  }

  static Future<void> addLeave({
    required String schoolCode,
    required String teacherName,
    required String startDate, // yyyy-MM-dd
    required String endDate,   // yyyy-MM-dd
    String reason = 'رخصة إدارية / مرضية',
  }) async {
    final key = _norm(teacherName);
    if (key.isEmpty) return;
    leavesByTeacher.putIfAbsent(key, () => []);
    leavesByTeacher[key]!.add({
      'teacher_name': teacherName.trim(),
      'start': startDate,
      'end': endDate,
      'reason': reason.trim(),
    });
    await _save(schoolCode);
  }

  static Future<void> removeLeave({
    required String schoolCode,
    required String teacherName,
    required int index,
  }) async {
    final key = _norm(teacherName);
    if (leavesByTeacher.containsKey(key) && index >= 0 && index < leavesByTeacher[key]!.length) {
      leavesByTeacher[key]!.removeAt(index);
      if (leavesByTeacher[key]!.isEmpty) leavesByTeacher.remove(key);
      await _save(schoolCode);
    }
  }

  static Future<void> _save(String schoolCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('teacher_leaves_$schoolCode', jsonEncode(leavesByTeacher));
    } catch (_) {}
    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('settings')
            .doc('teacher_leaves')
            .set({
          'leaves': leavesByTeacher,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  /// يتحقق إذا كان الأستاذ في رخصة خلال تاريخ محدد (yyyy-MM-dd)
  static String? getLeaveReasonOnDate(String teacherName, String dateStr) {
    final key = _norm(teacherName);
    final list = leavesByTeacher[key];
    if (list == null || list.isEmpty) return null;
    for (final item in list) {
      final s = item['start'] ?? '';
      final e = item['end'] ?? '';
      if (s.isNotEmpty && e.isNotEmpty && dateStr.compareTo(s) >= 0 && dateStr.compareTo(e) <= 0) {
        return (item['reason'] ?? '').isNotEmpty ? 'في رخصة (${item['reason']})' : 'في رخصة';
      }
    }
    return null;
  }

  /// يتحقق إذا كان اليوم ضمن عطلة رسمية من قائمة SchoolAgendaService
  static String? getHolidayOnDate(String dateStr, List<dynamic> holidays) {
    for (final h in holidays) {
      if (h is! Map) continue;
      final s = (h['start'] ?? '').toString();
      final e = (h['end'] ?? '').toString();
      if (s.isNotEmpty && e.isNotEmpty && dateStr.compareTo(s) >= 0 && dateStr.compareTo(e) <= 0) {
        return (h['title'] ?? 'عطلة رسمية').toString();
      }
    }
    return null;
  }
}
