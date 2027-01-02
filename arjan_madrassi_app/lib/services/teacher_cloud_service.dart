import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'zero_cost_cloud_services.dart';

/// خدمة المزامنة السحابية الموحدة لتطبيق التدبير المدرسي (متطابقة تماماً مع arjan_idari_erp)
class TeacherCloudService {
  TeacherCloudService._();

  static Future<FirebaseFirestore> _schoolDb(String schoolCode) =>
      MultiProjectFirestoreRouter.dbForSchool(schoolCode);

  static Future<Map<String, String>> loadTeacherContext() async {
    final prefs = await SharedPreferences.getInstance();
    final schoolCode = (prefs.getString('school_code') ?? '').trim().toUpperCase();
    final teacherName = (prefs.getString('teacher_name') ??
            prefs.getString('admin_name') ??
            '')
        .trim();
    final subjectName = (prefs.getString('subject_name') ??
            prefs.getString('user_subject') ??
            '')
        .trim();
    final teacherPhone = (prefs.getString('admin_phone') ??
            prefs.getString('teacher_phone') ??
            '')
        .trim();
    final schoolName = (prefs.getString('saved_school_name') ??
            prefs.getString('school_name') ??
            'المؤسسة التعليمية')
        .trim();
    final regionInfo = (prefs.getString('saved_region_info') ??
            prefs.getString('region_info') ??
            '')
        .trim();
    final ownerId = teacherPhone.isNotEmpty
        ? teacherPhone
        : (prefs.getString('custom_device_id') ?? teacherName).trim();

    return {
      'school_code': schoolCode,
      'teacher_name': teacherName,
      'subject_name': subjectName,
      'teacher_phone': teacherPhone,
      'school_name': schoolName,
      'region_info': regionInfo,
      'owner_id': ownerId,
    };
  }

  /// قراءة البيانات الأساسية المقسمة من نفس مسار arjan_idari_erp:
  /// schools/{schoolCode}/base_data/(students|notes|teachers|timetable|monthly_absence)_i
  /// مع دعم الحقول القديمة (*_db) على وثيقة المؤسسة تلقائياً.
  static Future<Map<String, dynamic>> loadPartitionedBaseData(
      String schoolCode) async {
    final code = schoolCode.trim().toUpperCase();
    if (code.isEmpty || code == 'XYZ') return {};

    final db = await _schoolDb(code);
    final schoolRef = db.collection('schools').doc(code);
    final schoolSnap = await schoolRef.get();
    if (!schoolSnap.exists || schoolSnap.data() == null) return {};

    final meta = Map<String, dynamic>.from(schoolSnap.data()!);
    final baseCol = schoolRef.collection('base_data');

    final int stChunks = (meta['student_chunks'] as num?)?.toInt() ?? 0;
    final int ntChunks = (meta['notes_chunks'] as num?)?.toInt() ?? 0;
    final int trChunks = (meta['teachers_chunks'] as num?)?.toInt() ?? 0;
    final int ttChunks = (meta['timetable_chunks'] as num?)?.toInt() ?? 0;
    final int maChunks = (meta['monthly_absence_chunks'] as num?)?.toInt() ?? 0;

    final results = await Future.wait([
      Future.wait(List.generate(
          stChunks, (i) => baseCol.doc('students_$i').get())),
      Future.wait(
          List.generate(ntChunks, (i) => baseCol.doc('notes_$i').get())),
      Future.wait(
          List.generate(trChunks, (i) => baseCol.doc('teachers_$i').get())),
      Future.wait(
          List.generate(ttChunks, (i) => baseCol.doc('timetable_$i').get())),
      Future.wait(List.generate(
          maChunks, (i) => baseCol.doc('monthly_absence_$i').get())),
    ]);

    final List<dynamic> students = [];
    final Map<String, dynamic> tuteurs = {};
    if (stChunks > 0) {
      for (final s in results[0]) {
        if (s.exists && s.data() != null) {
          final d = s.data()!;
          students.addAll(List<dynamic>.from(d['students'] ?? []));
          if (d['tuteurs'] is Map) {
            tuteurs.addAll(Map<String, dynamic>.from(d['tuteurs'] as Map));
          }
        }
      }
    } else if (meta['students_db'] is List) {
      students.addAll(List<dynamic>.from(meta['students_db'] as List));
      if (meta['tuteurs_db'] is Map) {
        tuteurs.addAll(Map<String, dynamic>.from(meta['tuteurs_db'] as Map));
      }
    }

    List<dynamic> collect(List<DocumentSnapshot<Map<String, dynamic>>> snaps,
        dynamic fallback) {
      if (snaps.isNotEmpty) {
        final out = <dynamic>[];
        for (final s in snaps) {
          if (s.exists && s.data() != null) {
            out.addAll(List<dynamic>.from(s.data()!['rows'] ?? []));
          }
        }
        return out;
      }
      return fallback is List ? List<dynamic>.from(fallback) : <dynamic>[];
    }

    return {
      'meta': meta,
      'students': students,
      'tuteurs': tuteurs,
      'notes': collect(results[1], meta['notes_db']),
      'teachers': collect(results[2], meta['teachers_db']),
      'timetable': collect(results[3], meta['timetable_db']),
      'monthly_absence': collect(results[4], null),
    };
  }

  /// تنظيف مفتاح معرف للوثائق
  static String safeDocKey(String raw) => raw
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[^\w\u0600-\u06FF-]+'), '_');

  /// حفظ ورقة التنقيط والأنشطة المندمجة الخاصة بالأستاذ في Firestore:
  /// schools/{schoolCode}/teacher_marks/{classKey}__{subjectKey}
  /// بحيث تظهر النقط فوراً في تطبيق أولياء الأمور حتى قبل تحيين الإدارة لمسار.
  static Future<void> saveTeacherMarkSheet({
    required String className,
    required String subjectName,
    required String teacherName,
    required bool hasIntegratedActivities,
    required String semesterLabel,
    required List<Map<String, dynamic>> studentRows,
  }) async {
    final ctx = await loadTeacherContext();
    final schoolCode = ctx['school_code'] ?? '';
    final prefs = await SharedPreferences.getInstance();
    final localKey =
        'teacher_marksheet_${schoolCode}_${safeDocKey(className)}_${safeDocKey(subjectName)}';

    final payload = {
      'class': className.trim(),
      'subject': subjectName.trim(),
      'semester': semesterLabel,
      'has_integrated_activities': hasIntegratedActivities,
      'teacher_name': teacherName.trim(),
      'rows': studentRows,
      'updated_at_iso': DateTime.now().toIso8601String(),
    };
    await prefs.setString(localKey, jsonEncode(payload));

    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;

    final docId = '${safeDocKey(className)}__${safeDocKey(subjectName)}';
    try {
      final db = await _schoolDb(schoolCode);
      await db
          .collection('schools')
          .doc(schoolCode)
          .collection('teacher_marks')
          .doc(docId)
          .set({
        ...payload,
        'student_codes': studentRows
            .map((r) => (r['code'] ?? '').toString().trim().toUpperCase())
            .where((c) => c.isNotEmpty)
            .toList(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('saveTeacherMarkSheet cloud error: $e');
    }
  }

  /// قراءة ورقة التنقيط المحفوظة محلياً أو من السحابة
  static Future<Map<String, dynamic>?> loadTeacherMarkSheet({
    required String className,
    required String subjectName,
  }) async {
    final ctx = await loadTeacherContext();
    final schoolCode = ctx['school_code'] ?? '';
    final prefs = await SharedPreferences.getInstance();
    final localKey =
        'teacher_marksheet_${schoolCode}_${safeDocKey(className)}_${safeDocKey(subjectName)}';

    Map<String, dynamic>? localData;
    final raw = prefs.getString(localKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        localData = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }

    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      final docId = '${safeDocKey(className)}__${safeDocKey(subjectName)}';
      try {
        final db = await _schoolDb(schoolCode);
        final snap = await db
            .collection('schools')
            .doc(schoolCode)
            .collection('teacher_marks')
            .doc(docId)
            .get()
            .timeout(const Duration(seconds: 6));
        if (snap.exists && snap.data() != null) {
          final cloudData = Map<String, dynamic>.from(snap.data()!);
          cloudData.remove('updated_at');
          if (localData == null ||
              ((cloudData['updated_at_iso'] ?? '')
                      .toString()
                      .compareTo((localData['updated_at_iso'] ?? '').toString()) >
                  0)) {
            await prefs.setString(localKey, jsonEncode(cloudData));
            return cloudData;
          }
        }
      } catch (_) {}
    }

    return localData;
  }

  /// حفظ إشعار أو وثيقة أرسلها الأستاذ:
  /// 1) محلياً داخل أرشيف الأستاذ فقط
  /// 2) سحابياً داخل `schools/{schoolCode}/teacher_app_archive/{entryId}` (يظهر في التدبير الإداري!)
  /// 3) عند وجود تلميذ محدد (massarCode)، يُضاف أيضاً إلى `schools/{schoolCode}/student_archive/{massarCode}`
  ///    ليظهر في بوابة أولياء الأمور بالتطبيق الإداري وفي تطبيق أولياء الأمور فوراً.
  static Future<Map<String, dynamic>> logTeacherArchiveEntry({
    required String portal,
    required String type, // 'notification' | 'absence' | 'remark' | 'document'
    required String title,
    required String message,
    String recipientName = '',
    String recipientPhone = '',
    String className = '',
    String massarCode = '',
    String channel = 'WhatsApp',
    String category = 'ملاحظات هيئة التدريس',
    bool mirrorToStudentArchive = true,
  }) async {
    final ctx = await loadTeacherContext();
    final prefs = await SharedPreferences.getInstance();
    final schoolCode = ctx['school_code'] ?? '';
    final ownerId = ctx['owner_id'] ?? '';
    final ownerName = ctx['teacher_name'] ?? 'الأستاذ';
    final ownerSubject = ctx['subject_name'] ?? '';
    final now = DateTime.now();
    final id =
        '${now.millisecondsSinceEpoch}_${(title + recipientName + massarCode + ownerId).hashCode.abs()}';

    final entry = <String, dynamic>{
      'id': id,
      'timestamp': now.millisecondsSinceEpoch,
      'date': DateFormat('yyyy/MM/dd').format(now),
      'time': DateFormat('HH:mm').format(now),
      'portal': portal,
      'type': type,
      'title': title,
      'message': message,
      'category': category,
      'recipient_name': recipientName,
      'recipient_phone': recipientPhone,
      'class_name': className,
      'massar_code': massarCode.trim().toUpperCase(),
      'channel': channel,
      'owner_app': 'التدبير المدرسي',
      'owner_id': ownerId,
      'owner_name': ownerName,
      'owner_subject': ownerSubject,
    };

    // 1. الحفظ المحلي لأرشيف هذا الأستاذ فقط
    final localKey = 'teacher_own_archive_${schoolCode}_${safeDocKey(ownerId)}';
    final List<dynamic> localList = [];
    final raw = prefs.getString(localKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        localList.addAll(jsonDecode(raw) as List<dynamic>);
      } catch (_) {}
    }
    localList.insert(0, entry);
    await prefs.setString(localKey, jsonEncode(localList));

    if (schoolCode.isEmpty || schoolCode == 'XYZ') return entry;

    // 2. الحفظ السحابي في teacher_app_archive + دمج سنوي مضغوط في teacher_archives/{teacher_id} (بدون حذف)
    try {
      final db = await _schoolDb(schoolCode);
      await db
          .collection('schools')
          .doc(schoolCode)
          .collection('teacher_app_archive')
          .doc(id)
          .set({
        ...entry,
        'server_time': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final typedEntries = localList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      await CompactArchiveService.saveTeacherAnnualArchive(
        schoolCode: schoolCode,
        teacherId: ownerId,
        teacherName: ownerName,
        entries: typedEntries,
      );
    } catch (e) {
      debugPrint('teacher_app_archive write error: $e');
      await SafeSyncQueue.enqueue(
        kind: 'teacher_rollup',
        dedupKey: 'teacher_rollup_${schoolCode}_${safeDocKey(ownerId)}',
        payload: {
          'school_code': schoolCode,
          'teacher_id': safeDocKey(ownerId),
          'data': {
            'teacher_id': safeDocKey(ownerId),
            'teacher_name': ownerName,
            'school_code': schoolCode,
            'annual_archive': CompactArchiveService.compactEntries(
              localList
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            ).compact,
          },
        },
      );
    }

    // 3. المزامنة مع student_archive (بنفس بنية arjan_idari_erp تماماً)
    final cleanMassar = massarCode.trim().toUpperCase();
    if (mirrorToStudentArchive && cleanMassar.isNotEmpty) {
      try {
        final db = await _schoolDb(schoolCode);
        final stDocRef = db
            .collection('schools')
            .doc(schoolCode)
            .collection('student_archive')
            .doc(cleanMassar);
        final snap = await stDocRef.get();
        final existing = snap.exists && snap.data() != null
            ? Map<String, dynamic>.from(snap.data()!)
            : <String, dynamic>{
                'student_code': cleanMassar,
                'calls_count': 0,
                'notifications_count': 0,
                'parent_visits': 0,
                'violation_type': 'تربوي',
                'violation_count': 0,
                'responded': 'لا',
                'attended': 'لا',
                'resolved': 'لا',
                'history': <dynamic>[],
              };
        final history = List<dynamic>.from(existing['history'] ?? []);
        history.add({
          'notification_id': id,
          'date': DateFormat('yyyy/MM/dd').format(now),
          'sent_at': DateFormat('yyyy/MM/dd HH:mm').format(now),
          'category': category,
          'violation': message,
          'communication_type': channel,
          'author': ownerName,
          'source_app': 'teacher_app',
          'subject': ownerSubject,
          'responded': 'لا',
          'attended': 'لا',
          'resolved': 'لا',
        });
        existing['history'] = history;
        existing['notifications_count'] = history.length;
        existing['violation_count'] = history.length;
        existing['last_violation'] = message;
        existing['last_sent_date'] = DateFormat('yyyy/MM/dd HH:mm').format(now);
        existing['archive_category'] = category;
        existing['communication_type'] = channel;
        existing['author'] = ownerName;
        existing['updated_at'] = FieldValue.serverTimestamp();
        await stDocRef.set(existing, SetOptions(merge: true));
      } catch (e) {
        debugPrint('student_archive mirror error: $e');
      }
    }

    return entry;
  }

  /// استرجاع أرشيف هذا الأستاذ فقط (ولا يُظهر أبداً أرشيف الإدارة العامة أو أساتذة آخرين)
  static Future<List<Map<String, dynamic>>> loadOwnArchive({
    bool onlyDocuments = false,
  }) async {
    final ctx = await loadTeacherContext();
    final prefs = await SharedPreferences.getInstance();
    final schoolCode = ctx['school_code'] ?? '';
    final ownerId = (ctx['owner_id'] ?? '').trim();
    final ownerName = (ctx['teacher_name'] ?? '').trim();
    final localKey = 'teacher_own_archive_${schoolCode}_${safeDocKey(ownerId)}';

    final Map<String, Map<String, dynamic>> merged = {};
    final raw = prefs.getString(localKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final item in (jsonDecode(raw) as List<dynamic>)) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            final id = (m['id'] ?? '').toString();
            if (id.isNotEmpty) merged[id] = m;
          }
        }
      } catch (_) {}
    }

    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        // 1. تحميل الأرشيف السنوي المضغوط بقراءة واحدة (1 Read) حتى بعد تغيير الهاتف أو إعادة التثبيت
        final annualItems = await CompactArchiveService.loadTeacherAnnualArchive(
          schoolCode: schoolCode,
          teacherId: ownerId.isNotEmpty ? ownerId : ownerName,
        );
        for (final it in annualItems) {
          final id = (it['id'] ?? '').toString();
          if (id.isNotEmpty && !merged.containsKey(id)) {
            merged[id] = it;
          }
        }
        // 2. دمج الإدخالات الحديثة من teacher_app_archive
        final db = await _schoolDb(schoolCode);
        final snap = await db
            .collection('schools')
            .doc(schoolCode)
            .collection('teacher_app_archive')
            .get()
            .timeout(const Duration(seconds: 6));
        for (final doc in snap.docs) {
          final d = Map<String, dynamic>.from(doc.data());
          d.remove('server_time');
          final dOwnerId = (d['owner_id'] ?? '').toString().trim();
          final dOwnerName = (d['owner_name'] ?? '').toString().trim();
          final belongsToMe =
              (ownerId.isNotEmpty && dOwnerId == ownerId) ||
                  (ownerName.isNotEmpty && dOwnerName == ownerName);
          if (belongsToMe) {
            merged[doc.id] = d;
          }
        }
        final sortedAll = merged.values.toList()
          ..sort((a, b) => ((b['timestamp'] as num?)?.toInt() ?? 0)
              .compareTo((a['timestamp'] as num?)?.toInt() ?? 0));
        await prefs.setString(localKey, jsonEncode(sortedAll));
      } catch (_) {}
    }

    final result = merged.values.where((m) {
      if (onlyDocuments) {
        return (m['type'] ?? '').toString() == 'document';
      }
      return (m['type'] ?? '').toString() != 'document';
    }).toList()
      ..sort((a, b) => ((b['timestamp'] as num?)?.toInt() ?? 0)
          .compareTo((a['timestamp'] as num?)?.toInt() ?? 0));
    return result;
  }
}
