import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ============================================================================
/// 1) الموجه الديناميكي لمشاريع Firebase المتعددة (Multi-Project Sharding)
/// يجعل مشروع ARJANHO هو المرجع المركزي للتفعيل والفهرس (`global_student_index`
/// و`activation_codes` و`system_config` و`developer_feedback`)، ويوجه بيانات
/// كل مؤسسة تلقائياً لمشروعها المجاني الخاص إذا وُجد `firebase_config`.
/// ============================================================================
class MultiProjectFirestoreRouter {
  MultiProjectFirestoreRouter._();

  static const String _cachePrefix = 'arjan_school_firebase_config_v1_';
  static final Map<String, FirebaseFirestore> _routedInstances = {};
  static final Map<String, Map<String, dynamic>> _memoryConfigs = {};

  /// المرجع المركزي (ARJANHO)
  static FirebaseFirestore get centralDb => FirebaseFirestore.instance;

  static bool isValidConfig(Map<String, dynamic>? cfg) {
    if (cfg == null || cfg.isEmpty) return false;
    final apiKey = (cfg['apiKey'] ?? cfg['api_key'] ?? '').toString().trim();
    final appId = (cfg['appId'] ?? cfg['app_id'] ?? '').toString().trim();
    final senderId =
        (cfg['messagingSenderId'] ?? cfg['messaging_sender_id'] ?? '')
            .toString()
            .trim();
    final projectId =
        (cfg['projectId'] ?? cfg['project_id'] ?? '').toString().trim();
    return apiKey.isNotEmpty &&
        appId.isNotEmpty &&
        senderId.isNotEmpty &&
        projectId.isNotEmpty;
  }

  static Map<String, dynamic>? normalizeConfig(dynamic raw) {
    if (raw == null) return null;
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().startsWith('{')) {
      try {
        final dec = jsonDecode(raw.trim());
        if (dec is Map) map = Map<String, dynamic>.from(dec);
      } catch (_) {}
    }
    if (!isValidConfig(map)) return null;
    final m = map!;
    return {
      'apiKey': (m['apiKey'] ?? m['api_key'] ?? '').toString().trim(),
      'appId': (m['appId'] ?? m['app_id'] ?? '').toString().trim(),
      'messagingSenderId':
          (m['messagingSenderId'] ?? m['messaging_sender_id'] ?? '')
              .toString()
              .trim(),
      'projectId': (m['projectId'] ?? m['project_id'] ?? '').toString().trim(),
      if ((m['authDomain'] ?? m['auth_domain'] ?? '').toString().trim().isNotEmpty)
        'authDomain':
            (m['authDomain'] ?? m['auth_domain'] ?? '').toString().trim(),
      if ((m['storageBucket'] ?? m['storage_bucket'] ?? '')
          .toString()
          .trim()
          .isNotEmpty)
        'storageBucket':
            (m['storageBucket'] ?? m['storage_bucket'] ?? '').toString().trim(),
      if ((m['measurementId'] ?? m['measurement_id'] ?? '')
          .toString()
          .trim()
          .isNotEmpty)
        'measurementId':
            (m['measurementId'] ?? m['measurement_id'] ?? '').toString().trim(),
    };
  }

  static Future<void> saveSchoolConfig(
      String schoolCode, dynamic rawConfig) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    if (cleanCode.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final cfg = normalizeConfig(rawConfig);
    if (cfg == null) {
      _memoryConfigs.remove(cleanCode);
      _routedInstances.remove(cleanCode);
      await prefs.remove('$_cachePrefix$cleanCode');
      return;
    }
    _memoryConfigs[cleanCode] = cfg;
    await prefs.setString('$_cachePrefix$cleanCode', jsonEncode(cfg));
    await dbForSchool(cleanCode, firebaseConfig: cfg);
  }

  static Future<Map<String, dynamic>?> getCachedSchoolConfig(
      String schoolCode) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    if (cleanCode.isEmpty) return null;
    if (_memoryConfigs.containsKey(cleanCode)) {
      return _memoryConfigs[cleanCode];
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_cachePrefix$cleanCode');
      final cfg = normalizeConfig(raw);
      if (cfg != null) {
        _memoryConfigs[cleanCode] = cfg;
        return cfg;
      }
    } catch (_) {}
    return null;
  }

  /// إرجاع نسخة Firestore المخصصة للمؤسسة (أو ARJANHO افتراضياً)
  static Future<FirebaseFirestore> dbForSchool(
    String schoolCode, {
    Map<String, dynamic>? firebaseConfig,
  }) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    if (cleanCode.isEmpty || cleanCode == 'XYZ') return centralDb;

    final incoming = normalizeConfig(firebaseConfig);
    if (incoming != null) {
      _memoryConfigs[cleanCode] = incoming;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_cachePrefix$cleanCode', jsonEncode(incoming));
      } catch (_) {}
    }

    final existingDb = _routedInstances[cleanCode];
    final cfg = incoming ?? await getCachedSchoolConfig(cleanCode);
    if (cfg == null) return centralDb;

    final projectId = (cfg['projectId'] ?? '').toString().trim().toLowerCase();
    if (projectId.isEmpty || projectId == 'arjanho') return centralDb;

    if (existingDb != null &&
        existingDb.app.options.projectId.toLowerCase() == projectId) {
      return existingDb;
    }

    final safeAppName =
        'school_${cleanCode.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';
    try {
      FirebaseApp app;
      try {
        app = Firebase.app(safeAppName);
      } catch (_) {
        app = await Firebase.initializeApp(
          name: safeAppName,
          options: FirebaseOptions(
            apiKey: cfg['apiKey'] as String,
            appId: cfg['appId'] as String,
            messagingSenderId: cfg['messagingSenderId'] as String,
            projectId: cfg['projectId'] as String,
            authDomain: cfg['authDomain'] as String?,
            storageBucket: cfg['storageBucket'] as String?,
            measurementId: cfg['measurementId'] as String?,
          ),
        );
      }
      final db = FirebaseFirestore.instanceFor(app: app);
      try {
        db.settings = const Settings(
          persistenceEnabled: true,
          cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
        );
      } catch (_) {}
      _routedInstances[cleanCode] = db;
      return db;
    } catch (e) {
      debugPrint('MultiProjectRouter fallback to ARJANHO for $cleanCode: $e');
      return centralDb;
    }
  }

  /// نسخة سريعة متزامنة (تستخدم القيمة المخزنة بالذاكرة أو ARJANHO)
  static FirebaseFirestore dbForSchoolSync(String schoolCode) {
    final cleanCode = schoolCode.trim().toUpperCase();
    return _routedInstances[cleanCode] ?? centralDb;
  }

  /// تحميل config لمؤسسة من الذاكرة ثم مسح الكاش عند الحاجة
  static Future<void> warmupSchool(String schoolCode) async {
    await dbForSchool(schoolCode);
  }
}

/// ============================================================================
/// 2) طابور المزامنة الآمنة (Safe Sync Queue)
/// يعالج انقطاع الشبكة بأمان ويعيد المزامنة تلقائياً عند عودة الاتصال بدون فقدان أي سجل.
/// ============================================================================
class SafeSyncQueue {
  SafeSyncQueue._();

  static const String _queueKey = 'arjan_safe_sync_queue_v1';
  static bool _flushing = false;

  static Future<void> enqueue({
    required String kind, // 'student_rollup' | 'teacher_rollup' | 'feedback' | 'index_upsert'
    required Map<String, dynamic> payload,
    String? dedupKey,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey);
      final List<Map<String, dynamic>> items = [];
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is List) {
          for (final e in dec.whereType<Map>()) {
            items.add(Map<String, dynamic>.from(e));
          }
        }
      }
      if (dedupKey != null && dedupKey.isNotEmpty) {
        items.removeWhere((e) => e['dedup_key'] == dedupKey);
      }
      items.add({
        'id': '${DateTime.now().millisecondsSinceEpoch}_${items.length}',
        'kind': kind,
        'dedup_key': dedupKey ?? '',
        'payload': payload,
        'queued_at': DateTime.now().toIso8601String(),
        'attempts': 0,
      });
      await prefs.setString(_queueKey, jsonEncode(items));
    } catch (e) {
      debugPrint('SafeSyncQueue.enqueue error: $e');
    }
  }

  static Future<int> flush() async {
    if (_flushing) return 0;
    _flushing = true;
    int synced = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey);
      if (raw == null || raw.isEmpty) return 0;
      final dec = jsonDecode(raw);
      if (dec is! List || dec.isEmpty) return 0;

      final remaining = <Map<String, dynamic>>[];
      for (final rawItem in dec.whereType<Map>()) {
        final item = Map<String, dynamic>.from(rawItem);
        final kind = (item['kind'] ?? '').toString();
        final payload = item['payload'] is Map
            ? Map<String, dynamic>.from(item['payload'] as Map)
            : <String, dynamic>{};
        bool ok = false;
        try {
          switch (kind) {
            case 'feedback':
              await MultiProjectFirestoreRouter.centralDb
                  .collection('developer_feedback')
                  .add({
                ...payload,
                'created_at': FieldValue.serverTimestamp(),
              }).timeout(const Duration(seconds: 6));
              ok = true;
              break;
            case 'student_rollup':
              final sc = (payload['school_code'] ?? '').toString();
              final mc = (payload['massar_code'] ?? '').toString();
              final data = payload['data'] is Map
                  ? Map<String, dynamic>.from(payload['data'] as Map)
                  : <String, dynamic>{};
              if (sc.isNotEmpty && mc.isNotEmpty) {
                final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
                await db
                    .collection('schools')
                    .doc(sc)
                    .collection('students')
                    .doc(mc)
                    .set({
                  ...data,
                  'updated_at': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));
              }
              ok = true;
              break;
            case 'teacher_rollup':
              final sc = (payload['school_code'] ?? '').toString();
              final tid = (payload['teacher_id'] ?? '').toString();
              final data = payload['data'] is Map
                  ? Map<String, dynamic>.from(payload['data'] as Map)
                  : <String, dynamic>{};
              if (sc.isNotEmpty && tid.isNotEmpty) {
                final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
                await db
                    .collection('schools')
                    .doc(sc)
                    .collection('teacher_archives')
                    .doc(tid)
                    .set({
                  ...data,
                  'updated_at': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));
              }
              ok = true;
              break;
            default:
              ok = true;
          }
        } catch (_) {
          ok = false;
        }
        if (ok) {
          synced++;
        } else {
          item['attempts'] = ((item['attempts'] as num?)?.toInt() ?? 0) + 1;
          remaining.add(item);
        }
      }
      await prefs.setString(_queueKey, jsonEncode(remaining));
    } catch (e) {
      debugPrint('SafeSyncQueue.flush error: $e');
    } finally {
      _flushing = false;
    }
    return synced;
  }
}

/// ============================================================================
/// 3) محرك الأرشيف السحابي الدائم والمضغوط (Zero-Loss Compact Cloud Archiving)
/// - لا يحذف أي سجل تاريخي بعد 30 يوماً مطلقاً.
/// - يدمج السجلات الأقدم من 30 يوماً بصيغة مضغوطة داخل حقل `annual_archive`
///   في مستند التلميذ (`schools/{school_code}/students/{massar_code}`)
///   ومستند أرشيف الأستاذ (`schools/{school_code}/teacher_archives/{teacher_id}`)
///   لتحمل السنة كاملة بقراءة واحدة (`1 Read`) وبحجم مستهدف ≤ 15KB للتلميذ.
/// ============================================================================
class CompactArchiveService {
  CompactArchiveService._();

  static const int maxTargetBytes = 14800; // أقل من 15KB بهامش أمان
  static const int rollUpAgeDays = 30;

  static String currentSchoolYear([DateTime? ref]) {
    final dt = ref ?? DateTime.now();
    return dt.month >= 8 ? '${dt.year}/${dt.year + 1}' : '${dt.year - 1}/${dt.year}';
  }

  static DateTime? parseFlexibleDate(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return null;
    final direct = DateTime.tryParse(s);
    if (direct != null) return direct;
    final norm = s.replaceAll('/', '-');
    final m = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(norm);
    if (m != null) {
      return DateTime.tryParse(
        '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}-${m.group(3)!.padLeft(2, '0')}',
      );
    }
    return null;
  }

  static String _shortDate(DateTime dt) => DateFormat('yyMMdd').format(dt);

  static String expandShortDate(String d) {
    if (d.length == 6 && RegExp(r'^\d{6}$').hasMatch(d)) {
      return '20${d.substring(0, 2)}/${d.substring(2, 4)}/${d.substring(4, 6)}';
    }
    return d;
  }

  /// بناء حزمة `annual_archive` المضغوطة (مع قاموس لتقليص الحجم وحفظ 100% من السجلات)
  static ({Map<String, dynamic> compact, List<Map<String, dynamic>> overflow})
      buildCompactStudentArchive({
    required List<Map<String, dynamic>> history,
    required Map<String, dynamic> summary,
    List<Map<String, dynamic>> grades = const [],
    List<Map<String, dynamic>> absences = const [],
    String? schoolYear,
  }) {
    final sy = schoolYear ?? currentSchoolYear();
    final cutoff = DateTime.now().subtract(const Duration(days: rollUpAgeDays));
    final List<String> dict = [];
    int dictIdx(String raw) {
      final v = raw.trim();
      if (v.isEmpty) return -1;
      final i = dict.indexOf(v);
      if (i != -1) return i;
      dict.add(v);
      return dict.length - 1;
    }

    // فصل السجلات: الأحدث (≤30 يوم) تبقى مفصلة، الأقدم (>30 يوم) تدمج مضغوطة
    final recent = <List<dynamic>>[];
    final rolled = <List<dynamic>>[];
    final overflow = <Map<String, dynamic>>[];

    final sorted = List<Map<String, dynamic>>.from(history);
    sorted.sort((a, b) =>
        (b['date'] ?? b['sent_at'] ?? '').toString().compareTo(
            (a['date'] ?? a['sent_at'] ?? '').toString()));

    for (final item in sorted) {
      final dt = parseFlexibleDate(item['date'] ?? item['sent_at']);
      final dStr = dt != null
          ? _shortDate(dt)
          : (item['date'] ?? '').toString().trim();
      final cat = (item['category'] ?? '').toString();
      final ch = (item['communication_type'] ?? item['channel'] ?? '').toString();
      final txt = (item['violation'] ?? item['message'] ?? item['title'] ?? '')
          .toString()
          .trim();
      final author = (item['author'] ?? item['owner_name'] ?? '').toString();
      final compactRow = [
        dStr,
        dictIdx(cat),
        dictIdx(ch),
        txt,
        dictIdx(author),
      ];
      final isOlder = dt != null && dt.isBefore(cutoff);
      if (isOlder) {
        rolled.add(compactRow);
      } else {
        recent.add(compactRow);
      }
    }

    final compactGrades = grades
        .map((g) => [
              dictIdx((g['subject'] ?? '').toString()),
              g['exam_number'] ?? 1,
              (g['note'] ?? '').toString(),
              (g['source'] ?? 'a').toString().startsWith('t') ? 't' : 'a',
            ])
        .toList();

    final compactAbs = absences
        .map((a) => [
              (a['date'] ?? '').toString().replaceAll('-', ''),
              a['hours'] ?? 0,
              a['justifie'] == true ? 1 : 0,
            ])
        .toList();

    // تجميع إحصائي شهري لا يُفقد أبداً مهما بلغ عدد السجلات
    final monthlyCounts = <String, int>{};
    for (final item in sorted) {
      final dt = parseFlexibleDate(item['date'] ?? item['sent_at']);
      final mk = dt != null ? DateFormat('yy-MM').format(dt) : 'hist';
      monthlyCounts[mk] = (monthlyCounts[mk] ?? 0) + 1;
    }

    Map<String, dynamic> buildPayload() => {
          'v': 1,
          'sy': sy,
          'u': DateTime.now().toIso8601String(),
          's': summary,
          'm': monthlyCounts,
          'd': dict,
          'g': compactGrades,
          'a': compactAbs,
          'r': recent, // ≤ 30 يوم
          'o': rolled, // > 30 يوم مدمجة بدون حذف
        };

    var payload = buildPayload();
    // إذا تجاوز الحجم 14.8KB في حالات نادرة جداً، نُنقل السجلات التفصيلية الأقدم لملف overflow بدون حذف أي سجل!
    while (utf8.encode(jsonEncode(payload)).length > maxTargetBytes &&
        rolled.isNotEmpty) {
      final moved = rolled.removeLast();
      final catIdx = moved[1] is int ? moved[1] as int : -1;
      final chIdx = moved[2] is int ? moved[2] as int : -1;
      final auIdx = moved[4] is int ? moved[4] as int : -1;
      overflow.add({
        'date': expandShortDate((moved[0] ?? '').toString()),
        'category': (catIdx >= 0 && catIdx < dict.length) ? dict[catIdx] : '',
        'channel': (chIdx >= 0 && chIdx < dict.length) ? dict[chIdx] : '',
        'text': (moved[3] ?? '').toString(),
        'author': (auIdx >= 0 && auIdx < dict.length) ? dict[auIdx] : '',
      });
      payload['o'] = rolled;
      payload['has_overflow'] = true;
    }

    return (compact: payload, overflow: overflow);
  }

  /// فك الضغط من حقل `annual_archive` لعرض كل السجلات بدون أي فقدان
  static List<Map<String, dynamic>> unpackHistory(dynamic annualArchive) {
    if (annualArchive is! Map) return [];
    final rawDict = annualArchive['d'];
    final dict = rawDict is List
        ? rawDict.map((e) => e.toString()).toList()
        : <String>[];
    String lookup(dynamic idx) {
      if (idx is int && idx >= 0 && idx < dict.length) return dict[idx];
      return '';
    }

    final out = <Map<String, dynamic>>[];
    for (final bucket in ['r', 'o']) {
      final list = annualArchive[bucket];
      if (list is! List) continue;
      for (final row in list) {
        if (row is! List || row.length < 4) continue;
        out.add({
          'date': expandShortDate((row[0] ?? '').toString()),
          'category': lookup(row[1]),
          'communication_type': lookup(row[2]),
          'violation': (row[3] ?? '').toString(),
          'author': row.length > 4 ? lookup(row[4]) : '',
          'archived_tier': bucket == 'o' ? 'compact_annual' : 'recent',
        });
      }
    }
    return out;
  }

  /// رفع أرشيف التلميذ المضغوط في مستند واحد (`schools/{school_code}/students/{massar_code}`)
  static Future<void> saveStudentCompactArchive({
    required String schoolCode,
    required String massarCode,
    required Map<String, dynamic> studentMeta,
    required Map<String, dynamic> logData,
    List<Map<String, dynamic>> grades = const [],
    List<Map<String, dynamic>> absences = const [],
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final mc = massarCode.trim().toUpperCase();
    if (sc.isEmpty || sc == 'XYZ' || mc.isEmpty) return;

    final rawHist = logData['history'];
    final history = rawHist is List
        ? rawHist.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];

    final summary = {
      'calls': logData['calls_count'] ?? 0,
      'notifs': logData['notifications_count'] ?? history.length,
      'visits': logData['parent_visits'] ?? 0,
      'unjustified_hours': logData['unjustified_hours'] ?? 0,
      'justified_hours': logData['justified_hours'] ?? 0,
      'tardiness': logData['tardiness_count'] ?? 0,
      'rep_ind': logData['reports_individual'] ?? 0,
      'rep_col': logData['reports_collective'] ?? 0,
      'rep_org': logData['reports_org'] ?? 0,
      'rep_sev': logData['reports_severe'] ?? 0,
      'behavior_score': logData['behavior_score'],
      'responded': logData['responded'] ?? 'لا',
      'attended': logData['attended'] ?? 'لا',
      'resolved': logData['resolved'] ?? 'لا',
    };

    final built = buildCompactStudentArchive(
      history: history,
      summary: summary,
      grades: grades,
      absences: absences,
    );

    final docPayload = <String, dynamic>{
      'massar_code': mc,
      'school_code': sc,
      ...studentMeta,
      'annual_archive': built.compact,
      'archive_bytes': utf8.encode(jsonEncode(built.compact)).length,
      'total_records_retained': history.length,
    };

    // تخزين محلي فوري
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'arjan_compact_student_${sc}_$mc',
        jsonEncode(docPayload),
      );
    } catch (_) {}

    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final stRef = db
          .collection('schools')
          .doc(sc)
          .collection('students')
          .doc(mc);
      await stRef.set({
        ...docPayload,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));

      if (built.overflow.isNotEmpty) {
        final syKey = currentSchoolYear().replaceAll('/', '_');
        await stRef
            .collection('archive_overflow')
            .doc(syKey)
            .set({
          'items': built.overflow,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));
      }
    } catch (_) {
      await SafeSyncQueue.enqueue(
        kind: 'student_rollup',
        dedupKey: 'student_rollup_${sc}_$mc',
        payload: {
          'school_code': sc,
          'massar_code': mc,
          'data': docPayload,
        },
      );
    }
  }

  /// دمج أرشيف الأستاذ المضغوط في `schools/{school_code}/teacher_archives/{teacher_id}`
  static Future<void> saveTeacherCompactArchive({
    required String schoolCode,
    required String teacherId,
    required String teacherName,
    required List<Map<String, dynamic>> history,
    Map<String, dynamic> summary = const {},
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final tid = teacherId
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF-]+'), '_');
    if (sc.isEmpty || sc == 'XYZ' || tid.isEmpty) return;

    final built = buildCompactStudentArchive(
      history: history,
      summary: {
        ...summary,
        'total': history.length,
      },
    );

    final payload = <String, dynamic>{
      'teacher_id': tid,
      'teacher_name': teacherName,
      'school_code': sc,
      'annual_archive': built.compact,
      'total_records_retained': history.length,
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'arjan_compact_teacher_${sc}_$tid',
        jsonEncode(payload),
      );
    } catch (_) {}

    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final ref = db
          .collection('schools')
          .doc(sc)
          .collection('teacher_archives')
          .doc(tid);
      await ref.set({
        ...payload,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 8));

      if (built.overflow.isNotEmpty) {
        final syKey = currentSchoolYear().replaceAll('/', '_');
        await ref.collection('archive_overflow').doc(syKey).set({
          'items': built.overflow,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (_) {
      await SafeSyncQueue.enqueue(
        kind: 'teacher_rollup',
        dedupKey: 'teacher_rollup_${sc}_$tid',
        payload: {
          'school_code': sc,
          'teacher_id': tid,
          'data': payload,
        },
      );
    }
  }
}

/// ============================================================================
/// 4) فهرس التوجيه السحابي متعدد المؤسسات (`global_student_index`) + كود QR
/// ============================================================================
class GlobalStudentIndexService {
  GlobalStudentIndexService._();

  static const String qrPrefix = 'ARJQR1:';

  static String _cleanPin(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty || s.toUpperCase() == 'XXXXX' || s == 'غير متوفر') return '';
    return s;
  }

  static String _normalizePhone(dynamic raw) {
    var d = (raw ?? '').toString().replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('00212')) d = d.substring(5);
    if (d.startsWith('212') && d.length >= 12) d = d.substring(3);
    if (d.startsWith('0') && d.length == 10) d = d.substring(1);
    return d.length >= 9 ? d.substring(d.length - 9) : '';
  }

  /// توليد معرف موحد لولي الأمر (guardian_id) لربط الإخوة حتى في مؤسسات مختلفة
  static String buildGuardianId(
    Map<String, dynamic> student,
    Map<String, dynamic>? tuteur,
  ) {
    final cin = (student['tuteur_cin'] ?? tuteur?['tuteur_cin'] ?? '')
        .toString()
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cin.length >= 4) return 'CIN:$cin';

    for (final p in [
      student['tuteur_phone'],
      tuteur?['tuteur_phone'],
      student['father_phone'],
      tuteur?['father_phone'],
      student['mother_phone'],
      tuteur?['mother_phone'],
    ]) {
      final norm = _normalizePhone(p);
      if (norm.isNotEmpty) return 'TEL:0$norm';
    }

    final tName = (student['tuteur_name'] ??
            tuteur?['tuteur_name'] ??
            student['father_name'] ??
            '')
        .toString()
        .trim();
    if (tName.isNotEmpty && tName != 'غير متوفر') {
      final hash = sha256.convert(utf8.encode(tName)).toString().substring(0, 12);
      return 'NM:$hash';
    }
    return '';
  }

  /// رمز تفعيل سريع مشفر للبطاقة التربوية (QR Code)
  static String buildQrToken({
    required String schoolCode,
    required String massarCode,
    String studentPin = '',
    String guardianPin = '',
  }) {
    final seed =
        'ARJAN_QR_V1|${schoolCode.trim().toUpperCase()}|${massarCode.trim().toUpperCase()}|$studentPin|$guardianPin|ARJANHO';
    return sha256.convert(utf8.encode(seed)).toString().substring(0, 16).toUpperCase();
  }

  /// توليد نص كود QR للبطاقة التربوية الشاملة
  static Future<String> buildStudentQrPayload({
    required String schoolCode,
    required String schoolName,
    required Map<String, dynamic> student,
    Map<String, dynamic>? tuteur,
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final mc = (student['code'] ?? student['massar'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    final stPin = _cleanPin(
        student['massar_pass_eleve'] ?? tuteur?['massar_pass_eleve']);
    final gPin = _cleanPin(
        student['massar_pass_tuteur'] ?? tuteur?['massar_pass_tuteur']);
    final token = buildQrToken(
      schoolCode: sc,
      massarCode: mc,
      studentPin: stPin,
      guardianPin: gPin,
    );
    final cfg = await MultiProjectFirestoreRouter.getCachedSchoolConfig(sc);
    final body = <String, dynamic>{
      'v': 1,
      'sc': sc,
      'sn': schoolName.trim(),
      'mc': mc,
      'nm': (student['name'] ?? '').toString().trim(),
      'cl': (student['class'] ?? '').toString().trim(),
      'tk': token,
      if (cfg != null) 'fc': cfg,
    };
    return '$qrPrefix${base64UrlEncode(utf8.encode(jsonEncode(body)))}';
  }

  /// مزامنة جميع التلاميذ في مجموعة `global_student_index/{massar_code}`
  /// ومستند `schools/{school_code}/students/{massar_code}` تلقائياً بعد كل استيراد!
  static Future<int> syncSchoolIndex({
    required String schoolCode,
    required String schoolName,
    required List<dynamic> students,
    required Map<String, dynamic> tuteurs,
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    if (sc.isEmpty || sc == 'XYZ' || students.isEmpty) return 0;

    final centralDb = MultiProjectFirestoreRouter.centralDb;
    final schoolDb = await MultiProjectFirestoreRouter.dbForSchool(sc);
    final fbConfig = await MultiProjectFirestoreRouter.getCachedSchoolConfig(sc);

    int syncedCount = 0;
    final validEntries = <Map<String, dynamic>>[];

    for (final raw in students) {
      if (raw is! Map) continue;
      final st = Map<String, dynamic>.from(raw);
      final mc = (st['code'] ?? st['massar'] ?? '').toString().trim().toUpperCase();
      if (mc.isEmpty) continue;
      final tutRaw = tuteurs[mc] ?? tuteurs[st['code']] ?? tuteurs[mc.toLowerCase()];
      final tut = tutRaw is Map ? Map<String, dynamic>.from(tutRaw) : null;

      final studentPin = _cleanPin(
          st['massar_pass_eleve'] ?? tut?['massar_pass_eleve']);
      final guardianPin = _cleanPin(
          st['massar_pass_tuteur'] ?? tut?['massar_pass_tuteur']);
      final guardianId = buildGuardianId(st, tut);
      final qrToken = buildQrToken(
        schoolCode: sc,
        massarCode: mc,
        studentPin: studentPin,
        guardianPin: guardianPin,
      );

      validEntries.add({
        'massar_code': mc,
        'school_code': sc,
        'school_name': schoolName.trim().isEmpty ? 'المؤسسة التعليمية' : schoolName.trim(),
        'student_name': (st['name'] ?? st['full_name'] ?? mc).toString().trim(),
        'class_name': (st['class'] ?? st['classe'] ?? '').toString().trim(),
        'student_pin': studentPin,
        'guardian_id': guardianId,
        'guardian_pin': guardianPin,
        'qr_token': qrToken,
        'cycle': 'lycee',
        if (fbConfig != null) 'firebase_config': fbConfig,
      });
    }

    // 1. الكتابة في ARJANHO: global_student_index/{massar_code}
    for (int i = 0; i < validEntries.length; i += 400) {
      final batch = centralDb.batch();
      final end = (i + 400 > validEntries.length) ? validEntries.length : i + 400;
      for (int j = i; j < end; j++) {
        final item = validEntries[j];
        final mc = item['massar_code'] as String;
        batch.set(
          centralDb.collection('global_student_index').doc(mc),
          {
            ...item,
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      try {
        await batch.commit();
        syncedCount += (end - i);
      } catch (e) {
        debugPrint('global_student_index batch error: $e');
      }
    }

    // 2. الكتابة في مستند التلميذ داخل مشروع المؤسسة: schools/{school_code}/students/{massar_code}
    for (int i = 0; i < validEntries.length; i += 400) {
      final batch = schoolDb.batch();
      final end = (i + 400 > validEntries.length) ? validEntries.length : i + 400;
      for (int j = i; j < end; j++) {
        final item = validEntries[j];
        final mc = item['massar_code'] as String;
        batch.set(
          schoolDb
              .collection('schools')
              .doc(sc)
              .collection('students')
              .doc(mc),
          {
            'massar_code': mc,
            'school_code': sc,
            'school_name': item['school_name'],
            'student_name': item['student_name'],
            'class_name': item['class_name'],
            'guardian_id': item['guardian_id'],
            'qr_token': item['qr_token'],
            'cycle': 'lycee',
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      try {
        await batch.commit();
      } catch (e) {
        debugPrint('schools/students batch error: $e');
      }
    }

    return syncedCount;
  }
}

/// ============================================================================
/// 5) حلقة التطوير الذاتي (Developer Feedback Loop)
/// ============================================================================
class DeveloperFeedbackService {
  DeveloperFeedbackService._();

  static const String appName = 'arjan_idari_erp';

  /// استخراج وسم [[FEEDBACK:bug|ملخص]] أو اكتشاف تلقائي لطلب ميزة/تبليغ خطأ
  static ({String type, String summary})? detectFeedback({
    required String userMessage,
    required String aiReply,
  }) {
    final tagMatch = RegExp(r'\[\[FEEDBACK:(bug|feature|suggestion)\|([^\]]+)\]\]',
            caseSensitive: false)
        .firstMatch(aiReply);
    if (tagMatch != null) {
      return (
        type: tagMatch.group(1)!.toLowerCase(),
        summary: tagMatch.group(2)!.trim(),
      );
    }
    final l = userMessage.toLowerCase();
    const bugWords = [
      'خطأ',
      'خطا',
      'عطل',
      'مشكل',
      'لا يعمل',
      'مكيخدمش',
      'كيتبلوكا',
      'يتوقف',
      'انهار',
      'bug',
      'erreur',
    ];
    const featureWords = [
      'أقترح',
      'اقترح',
      'اقتراح',
      'ميزة جديدة',
      'أضيفوا',
      'اضيفوا',
      'نريد ميزة',
      'يا ريت تزيدو',
      'بغينا ميزة',
      'طوروا',
      'تحسين',
    ];
    if (bugWords.any((w) => l.contains(w))) {
      return (type: 'bug', summary: userMessage.trim());
    }
    if (featureWords.any((w) => l.contains(w))) {
      return (type: 'feature', summary: userMessage.trim());
    }
    return null;
  }

  static String stripTags(String text) => text
      .replaceAll(
          RegExp(r'\[\[FEEDBACK:(?:bug|feature|suggestion)\|[^\]]+\]\]',
              caseSensitive: false),
          '')
      .replaceAll(RegExp(r'\[\[NAVIGATE:[a-z0-9_]+\]\]', caseSensitive: false), '')
      .trim();

  static Future<bool> submit({
    required String type,
    required String message,
    required String aiSummary,
    String schoolCode = '',
    String userRole = 'admin',
    String appVersion = '',
  }) async {
    final payload = <String, dynamic>{
      'app_name': appName,
      'type': type,
      'message': message.trim(),
      'ai_summary': aiSummary.trim(),
      'school_code': schoolCode.trim().toUpperCase(),
      'user_role': userRole,
      'app_version': appVersion,
      'status': 'open',
    };
    try {
      await MultiProjectFirestoreRouter.centralDb
          .collection('developer_feedback')
          .add({
        ...payload,
        'created_at': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      await SafeSyncQueue.enqueue(kind: 'feedback', payload: payload);
      return false;
    }
  }
}

/// ============================================================================
/// 6) نظام الاشتراكات الموسمية (من 1 غشت إلى 31 غشت من السنة الموالية)
/// - الفردي (50 درهم): مستعمل واحد / جهاز واحد
/// - المؤسساتي (2500 درهم): كود مؤسسة موحد + كود مشترك لعدد غير محدود من الأجهزة
/// - التجريبي: فترة تجربة مجانية
/// ============================================================================
class SubscriptionVerifyResult {
  final bool valid;
  final bool isPending;
  final bool isOwner;
  final String message;
  final String planType;
  final String season;
  final String schoolCode;
  final String expiresAtIso;
  final Map<String, dynamic>? firebaseConfig;

  const SubscriptionVerifyResult({
    required this.valid,
    required this.message,
    this.isPending = false,
    this.isOwner = false,
    this.planType = '',
    this.season = '',
    this.schoolCode = '',
    this.expiresAtIso = '',
    this.firebaseConfig,
  });
}

/// ============================================================================
/// 6-ب) خدمة توحيد إدارة الأجهزة متعددة المستخدمين (`attadbir`)
/// تتكامل مع `ownerDeviceId` / `allowedDevices` / `pendingDevices` في
/// `attadbir/{schoolCode}` و`schools/{schoolCode}/devices` بدون كسر التوافق مع القديم.
/// ============================================================================
class SchoolDeviceAccessResult {
  final bool approved;
  final bool isPending;
  final bool isOwner;
  final String schoolCode;
  final String message;

  const SchoolDeviceAccessResult({
    required this.approved,
    required this.message,
    this.isPending = false,
    this.isOwner = false,
    this.schoolCode = '',
  });
}

class SchoolDeviceAccessService {
  SchoolDeviceAccessService._();

  static const String registryCollection = 'attadbir';
  static const String packageName = 'com.arjan.admin_erp';
  static const String pendingJoinPrefsKey = 'pending_join_school_code';
  static const String kPendingJoinMessage =
      'تم إرسال طلب الالتحاق بالمؤسسة، في انتظار موافقة المشرف الرئيسي للمؤسسة';

  static FirebaseFirestore get _db => MultiProjectFirestoreRouter.centralDb;

  static List<String> normalizeDeviceList(dynamic raw) {
    if (raw is! List) return <String>[];
    final out = <String>[];
    for (final item in raw) {
      String id = '';
      if (item is String) {
        id = item.trim().toUpperCase();
      } else if (item is Map) {
        id = (item['device_id'] ?? item['deviceId'] ?? item['id'] ?? '')
            .toString()
            .trim()
            .toUpperCase();
      }
      if (id.isNotEmpty && !out.contains(id)) out.add(id);
    }
    return out;
  }

  static Future<Map<String, dynamic>?> getRegistryData(String schoolCode) async {
    final code = schoolCode.trim().toUpperCase();
    if (code.isEmpty) return null;
    final ref = _db.collection(registryCollection).doc(code);
    try {
      final snap = await ref.get(const GetOptions(source: Source.server));
      return snap.exists ? snap.data() : null;
    } catch (_) {
      try {
        final snap = await ref.get();
        return snap.exists ? snap.data() : null;
      } catch (_) {
        return null;
      }
    }
  }

  static Stream<DocumentSnapshot<Map<String, dynamic>>> watchRegistryDoc(
      String schoolCode) {
    return _db
        .collection(registryCollection)
        .doc(schoolCode.trim().toUpperCase())
        .snapshots();
  }

  static bool isOwnerOrAllowedInMap(
      Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    final owner = (data['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
    if (owner.isNotEmpty && owner == dev) return true;
    final allowed = normalizeDeviceList(data['allowedDevices']);
    return allowed.contains(dev);
  }

  static bool isPendingInMap(Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    final pending = normalizeDeviceList(data['pendingDevices']);
    return pending.contains(dev);
  }

  static bool isOwnerInMap(Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    final owner = (data['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
    return owner.isNotEmpty && owner == dev;
  }

  /// تسجيل جهاز جديد أو إرسال طلب التحاق بمؤسسة قائمة في `attadbir` و`schools/{code}/devices`
  static Future<SchoolDeviceAccessResult> registerOrJoinSchool({
    required String schoolCode,
    required String deviceId,
    required String adminName,
    required String adminPhone,
    String activationCode = '',
    bool forceApproveFromValidCode = false,
  }) async {
    final code = schoolCode.trim().toUpperCase();
    final dev = deviceId.trim().toUpperCase();
    if (code.isEmpty || dev.isEmpty) {
      return const SchoolDeviceAccessResult(
        approved: false,
        message: '⚠️ المرجو إدخال رمز المؤسسة ومعرف الجهاز.',
      );
    }

    final regRef = _db.collection(registryCollection).doc(code);
    final schoolRef = _db.collection('schools').doc(code);
    final devRef = schoolRef.collection('devices').doc(dev);

    DocumentSnapshot<Map<String, dynamic>>? regSnap;
    DocumentSnapshot<Map<String, dynamic>>? schoolSnap;
    QuerySnapshot<Map<String, dynamic>>? devicesSnap;

    try {
      regSnap = await regRef.get(const GetOptions(source: Source.server));
    } catch (_) {
      try {
        regSnap = await regRef.get();
      } catch (_) {}
    }

    try {
      schoolSnap = await schoolRef.get(const GetOptions(source: Source.server));
      devicesSnap = await schoolRef
          .collection('devices')
          .get(const GetOptions(source: Source.server));
    } catch (_) {
      try {
        schoolSnap = await schoolRef.get();
        devicesSnap = await schoolRef.collection('devices').get();
      } catch (_) {}
    }

    final bool regExists = regSnap != null && regSnap.exists;
    final bool schoolExists = schoolSnap != null && schoolSnap.exists;
    final regData = regSnap?.data();
    final schoolData = schoolSnap?.data();
    final bool hasDevicesInSchool =
        devicesSnap != null && devicesSnap.docs.isNotEmpty;

    if (regExists && regData != null && regData['isActive'] == false) {
      return SchoolDeviceAccessResult(
        approved: false,
        schoolCode: code,
        message: '⛔ تم إيقاف اشتراك هذه المؤسسة من طرف المطور.',
      );
    }

    final existingOwnerInReg =
        (regData?['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
    final existingOwnerInSchool = (schoolData?['master_device_id'] ??
            schoolData?['creator_device_id'] ??
            '')
        .toString()
        .trim()
        .toUpperCase();
    final resolvedOwner = existingOwnerInReg.isNotEmpty
        ? existingOwnerInReg
        : existingOwnerInSchool;
    final allowedList = normalizeDeviceList(regData?['allowedDevices']);
    final pendingList = normalizeDeviceList(regData?['pendingDevices']);

    // التحقق إن كان الجهاز مسجلاً مسبقاً كموافق عليه في السجل القديم
    bool alreadyApprovedInLegacy = false;
    if (devicesSnap != null) {
      for (final d in devicesSnap.docs) {
        if (d.id.trim().toUpperCase() == dev &&
            (d.data()['status'] == 'approved' || d.data()['is_master'] == true)) {
          alreadyApprovedInLegacy = true;
          break;
        }
      }
    }

    final bool isBrandNew = !regExists && !schoolExists && !hasDevicesInSchool;
    final bool needsOwnerClaim = resolvedOwner.isEmpty &&
        allowedList.isEmpty &&
        (isBrandNew || forceApproveFromValidCode);
    final bool isAlreadyOwner = resolvedOwner.isNotEmpty && resolvedOwner == dev;
    final bool isAlreadyAllowed = allowedList.contains(dev) ||
        alreadyApprovedInLegacy ||
        isAlreadyOwner;

    if (needsOwnerClaim || isBrandNew) {
      final expiry = SeasonalSubscriptionService.seasonEnd(
          SeasonalSubscriptionService.currentSeason());
      final expiryStr = DateFormat('yyyy-MM-dd').format(expiry);
      if (!regExists) {
        await regRef.set({
          'activationCode': activationCode.trim().toUpperCase(),
          'schoolCode': code,
          'adminName': adminName.trim(),
          'adminPhone': adminPhone.trim(),
          'boundPackage': packageName,
          'ownerDeviceId': dev,
          'allowedDevices': [dev],
          'pendingDevices': <String>[],
          'isActive': true,
          'expiryDate': expiryStr,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await regRef.set({
          if (existingOwnerInReg.isEmpty) 'ownerDeviceId': dev,
          'allowedDevices': FieldValue.arrayUnion([dev]),
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      if (!schoolExists) {
        await schoolRef.set({
          'school_code': code,
          'school_name': 'مؤسسة تعليمية',
          'region': '',
          'master_device_id': dev,
          'creator_device_id': dev,
          'creator_name': adminName.trim(),
          'creator_phone': adminPhone.trim(),
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await devRef.set({
        'device_id': dev,
        'admin_phone': adminPhone.trim(),
        'admin_name': adminName.trim(),
        'user_role': 'إداري',
        'subject': 'إدارة',
        'status': 'approved',
        'is_master': true,
        if (activationCode.trim().isNotEmpty)
          'activation_code': activationCode.trim().toUpperCase(),
        'requested_at': FieldValue.serverTimestamp(),
        'activated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return SchoolDeviceAccessResult(
        approved: true,
        isOwner: true,
        schoolCode: code,
        message: '✅ تم تسجيل المؤسسة وتعيين هذا الجهاز كمشرف رئيسي.',
      );
    }

    if (isAlreadyAllowed || forceApproveFromValidCode) {
      if (!regExists) {
        final expiry = SeasonalSubscriptionService.seasonEnd(
            SeasonalSubscriptionService.currentSeason());
        await regRef.set({
          'activationCode': activationCode.trim().toUpperCase(),
          'schoolCode': code,
          'adminName': (schoolData?['creator_name'] ?? adminName).toString(),
          'adminPhone': (schoolData?['creator_phone'] ?? adminPhone).toString(),
          'boundPackage': packageName,
          'ownerDeviceId': resolvedOwner.isNotEmpty ? resolvedOwner : dev,
          'allowedDevices': {
            if (resolvedOwner.isNotEmpty) resolvedOwner,
            dev,
          }.toList(),
          'pendingDevices': <String>[],
          'isActive': true,
          'expiryDate': DateFormat('yyyy-MM-dd').format(expiry),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        final updates = <String, dynamic>{
          'allowedDevices': FieldValue.arrayUnion([dev]),
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (existingOwnerInReg.isEmpty && resolvedOwner.isNotEmpty) {
          updates['ownerDeviceId'] = resolvedOwner;
        }
        await regRef.update(updates);
      }

      await devRef.set({
        'device_id': dev,
        if (adminPhone.trim().isNotEmpty) 'admin_phone': adminPhone.trim(),
        if (adminName.trim().isNotEmpty) 'admin_name': adminName.trim(),
        'user_role': 'إداري',
        'subject': 'إدارة',
        'status': 'approved',
        'is_master': isAlreadyOwner || (resolvedOwner.isEmpty && dev == resolvedOwner),
        if (activationCode.trim().isNotEmpty)
          'activation_code': activationCode.trim().toUpperCase(),
        'activated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return SchoolDeviceAccessResult(
        approved: true,
        isOwner: isAlreadyOwner,
        schoolCode: code,
        message: '✅ تم التحقق من الجهاز بنجاح.',
      );
    }

    // المؤسسة قائمة والجهاز ليس ضمن المشرف أو الأجهزة المقبولة → إضافة إلى pendingDevices
    if (!regExists) {
      final expiry = SeasonalSubscriptionService.seasonEnd(
          SeasonalSubscriptionService.currentSeason());
      final seedAllowed = <String>{
        if (resolvedOwner.isNotEmpty) resolvedOwner,
        if (devicesSnap != null)
          ...devicesSnap.docs
              .where((d) =>
                  d.data()['status'] == 'approved' ||
                  d.data()['is_master'] == true)
              .map((d) => d.id.trim().toUpperCase()),
      }.where((e) => e.isNotEmpty).toList();
      await regRef.set({
        'activationCode': activationCode.trim().toUpperCase(),
        'schoolCode': code,
        'adminName': (schoolData?['creator_name'] ?? '').toString(),
        'adminPhone': (schoolData?['creator_phone'] ?? '').toString(),
        'boundPackage': packageName,
        'ownerDeviceId': resolvedOwner,
        'allowedDevices': seedAllowed,
        'pendingDevices': [dev],
        'isActive': true,
        'expiryDate': DateFormat('yyyy-MM-dd').format(expiry),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else if (!pendingList.contains(dev)) {
      await regRef.update({
        'pendingDevices': FieldValue.arrayUnion([dev]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await devRef.set({
      'device_id': dev,
      if (adminPhone.trim().isNotEmpty) 'admin_phone': adminPhone.trim(),
      if (adminName.trim().isNotEmpty) 'admin_name': adminName.trim(),
      'user_role': 'إداري',
      'subject': 'إدارة',
      'status': 'pending',
      'is_master': false,
      if (activationCode.trim().isNotEmpty)
        'activation_code': activationCode.trim().toUpperCase(),
      'requested_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // مزامنة pendingDevices مع وثيقة activation_codes إن وُجد رمز معروف
    final linkedCode =
        (regData?['activationCode'] ?? activationCode).toString().trim().toUpperCase();
    if (linkedCode.isNotEmpty) {
      try {
        await _db.collection('activation_codes').doc(linkedCode).update({
          'pendingDevices': FieldValue.arrayUnion([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }

    return SchoolDeviceAccessResult(
      approved: false,
      isPending: true,
      schoolCode: code,
      message: kPendingJoinMessage,
    );
  }

  /// طلب تغيير رمز المؤسسة للالتحاق بمؤسسة مشتركة
  static Future<SchoolDeviceAccessResult> requestChangeSchoolCode({
    required String newSchoolCode,
    required String oldSchoolCode,
    required String deviceId,
    required String adminName,
    required String adminPhone,
  }) async {
    final newCode = newSchoolCode.trim().toUpperCase();
    final oldCode = oldSchoolCode.trim().toUpperCase();
    final dev = deviceId.trim().toUpperCase();
    if (newCode.isEmpty) {
      return const SchoolDeviceAccessResult(
        approved: false,
        message: '⚠️ المرجو إدخال رمز المؤسسة الجديد.',
      );
    }
    if (newCode == oldCode) {
      return SchoolDeviceAccessResult(
        approved: false,
        schoolCode: oldCode,
        message: 'أنت مرتبط بالفعل بهذا الرمز ($oldCode).',
      );
    }

    final result = await registerOrJoinSchool(
      schoolCode: newCode,
      deviceId: dev,
      adminName: adminName,
      adminPhone: adminPhone,
    );

    final prefs = await SharedPreferences.getInstance();
    if (result.isPending) {
      await prefs.setString(pendingJoinPrefsKey, newCode);
      await prefs.setBool('is_app_activated', false);
      if (oldCode.isNotEmpty) {
        await prefs.remove('is_master_device_$oldCode');
      }
      await prefs.remove('school_code');
    } else if (result.approved) {
      await prefs.remove(pendingJoinPrefsKey);
      await prefs.setString('school_code', newCode);
      await prefs.setBool('is_app_activated', true);
      if (oldCode.isNotEmpty) {
        await prefs.remove('is_master_device_$oldCode');
      }
      await prefs.setBool('is_master_device_$newCode', result.isOwner);
    }
    return result;
  }

  /// موافقة المشرف الرئيسي على جهاز معلق (نقل من pendingDevices → allowedDevices)
  static Future<void> approvePendingDevice({
    required String schoolCode,
    required String targetDeviceId,
  }) async {
    final code = schoolCode.trim().toUpperCase();
    final dev = targetDeviceId.trim().toUpperCase();
    if (code.isEmpty || dev.isEmpty) return;

    final regRef = _db.collection(registryCollection).doc(code);
    String linkedCode = '';
    try {
      final snap = await regRef.get();
      if (snap.exists) {
        linkedCode =
            (snap.data()?['activationCode'] ?? '').toString().trim().toUpperCase();
        await regRef.update({
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'allowedDevices': FieldValue.arrayUnion([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (_) {}

    await _db
        .collection('schools')
        .doc(code)
        .collection('devices')
        .doc(dev)
        .set({
      'device_id': dev,
      'status': 'approved',
      'activated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (linkedCode.isNotEmpty) {
      try {
        await _db.collection('activation_codes').doc(linkedCode).update({
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'allowedDevices': FieldValue.arrayUnion([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }

  /// رفض طلب التحاق جهاز معلق (حذفه من pendingDevices ومن devices)
  static Future<void> rejectPendingDevice({
    required String schoolCode,
    required String targetDeviceId,
  }) async {
    final code = schoolCode.trim().toUpperCase();
    final dev = targetDeviceId.trim().toUpperCase();
    if (code.isEmpty || dev.isEmpty) return;

    final regRef = _db.collection(registryCollection).doc(code);
    String linkedCode = '';
    try {
      final snap = await regRef.get();
      if (snap.exists) {
        linkedCode =
            (snap.data()?['activationCode'] ?? '').toString().trim().toUpperCase();
        await regRef.update({
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (_) {}

    try {
      await _db
          .collection('schools')
          .doc(code)
          .collection('devices')
          .doc(dev)
          .delete();
    } catch (_) {}

    if (linkedCode.isNotEmpty) {
      try {
        await _db.collection('activation_codes').doc(linkedCode).update({
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }

  /// حذف عضو مقبول (مع عدم السماح بحذف ownerDeviceId)
  static Future<void> removeAllowedDevice({
    required String schoolCode,
    required String targetDeviceId,
  }) async {
    final code = schoolCode.trim().toUpperCase();
    final dev = targetDeviceId.trim().toUpperCase();
    if (code.isEmpty || dev.isEmpty) return;

    final regRef = _db.collection(registryCollection).doc(code);
    String linkedCode = '';
    try {
      final snap = await regRef.get();
      if (snap.exists) {
        final owner = (snap.data()?['ownerDeviceId'] ?? '')
            .toString()
            .trim()
            .toUpperCase();
        if (owner == dev) return;
        linkedCode =
            (snap.data()?['activationCode'] ?? '').toString().trim().toUpperCase();
        await regRef.update({
          'allowedDevices': FieldValue.arrayRemove([dev]),
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (_) {}

    try {
      await _db
          .collection('schools')
          .doc(code)
          .collection('devices')
          .doc(dev)
          .delete();
    } catch (_) {}

    if (linkedCode.isNotEmpty) {
      try {
        await _db.collection('activation_codes').doc(linkedCode).update({
          'allowedDevices': FieldValue.arrayRemove([dev]),
          'pendingDevices': FieldValue.arrayRemove([dev]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }
}

class SeasonalSubscriptionService {
  SeasonalSubscriptionService._();

  static const String _subPrefsKey = 'arjan_subscription_state_v1';
  static const String _trialStartKey = 'arjan_local_trial_started_v1';
  static const int freeTrialDays = 7;

  static String currentSeason([DateTime? ref]) {
    final dt = ref ?? DateTime.now();
    return dt.month >= 8 ? '${dt.year}/${dt.year + 1}' : '${dt.year - 1}/${dt.year}';
  }

  static DateTime seasonEnd(String season) {
    final parts = season.split('/');
    final endYear = parts.length == 2
        ? (int.tryParse(parts[1]) ?? DateTime.now().year + 1)
        : (DateTime.now().month >= 8 ? DateTime.now().year + 1 : DateTime.now().year);
    return DateTime(endYear, 8, 31, 23, 59, 59);
  }

  static Future<SubscriptionVerifyResult> verifyActivationCode({
    required String code,
    required String schoolCode,
    required String deviceId,
    required String userName,
    required String userPhone,
    String targetApp = 'arjan_idari_erp',
  }) async {
    final cleanCode = code.trim().toUpperCase();
    final cleanSchool = schoolCode.trim().toUpperCase();
    final cleanDev = deviceId.trim().toUpperCase();
    if (cleanCode.isEmpty) {
      return const SubscriptionVerifyResult(
        valid: false,
        message: 'المرجو إدخال كود التفعيل.',
      );
    }

    try {
      final db = MultiProjectFirestoreRouter.centralDb;
      final docRef = db.collection('activation_codes').doc(cleanCode);
      final snap = await docRef.get(const GetOptions(source: Source.server));
      if (!snap.exists || snap.data() == null) {
        return const SubscriptionVerifyResult(
          valid: false,
          message: 'كود التفعيل غير مسجل في السحابة.',
        );
      }

      final data = snap.data()!;
      final status = (data['status'] ?? 'active').toString().toLowerCase();
      if (status != 'active') {
        return const SubscriptionVerifyResult(
          valid: false,
          message: '⛔ تم إيقاف هذا الكود عن بُعد. تواصل مع المطور للتجديد.',
        );
      }

      final allowedApp = (data['target_app'] ?? 'both').toString().toLowerCase();
      if (allowedApp != 'both' && allowedApp != targetApp.toLowerCase()) {
        return SubscriptionVerifyResult(
          valid: false,
          message: 'هذا الكود مخصص لتطبيق آخر ($allowedApp).',
        );
      }

      final planType = (data['plan_type'] ?? 'individual').toString().toLowerCase();
      final season = (data['season'] ?? currentSeason()).toString();
      DateTime? expiresAt;
      final rawExp = data['expires_at'];
      if (rawExp is Timestamp) {
        expiresAt = rawExp.toDate();
      } else if (rawExp is String) {
        expiresAt = DateTime.tryParse(rawExp);
      }
      expiresAt ??= seasonEnd(season);
      if (DateTime.now().isAfter(expiresAt)) {
        return SubscriptionVerifyResult(
          valid: false,
          message:
              '⌛ انتهت صلاحية الاشتراك (الموسم $season — ينتهي في ${DateFormat('yyyy/MM/dd').format(expiresAt)}).',
        );
      }

      final codeSchool = (data['school_code'] ?? '').toString().trim().toUpperCase();
      if (planType == 'institutional' &&
          codeSchool.isNotEmpty &&
          cleanSchool.isNotEmpty &&
          codeSchool != cleanSchool) {
        return SubscriptionVerifyResult(
          valid: false,
          message: 'هذا الكود المؤسساتي مخصص لرمز المؤسسة ($codeSchool).',
        );
      }

      // الاشتراك الفردي: جهاز واحد فقط
      final boundDevice =
          (data['bound_device_id'] ?? '').toString().trim().toUpperCase();
      final maxDevices = (data['max_devices'] as num?)?.toInt() ??
          (planType == 'institutional' ? 0 : 1);
      if (planType == 'individual' || maxDevices == 1) {
        if (boundDevice.isNotEmpty && boundDevice != cleanDev) {
          return const SubscriptionVerifyResult(
            valid: false,
            message:
                '⚠️ هذا الاشتراك الفردي (50 درهم) مرتبط بجهاز آخر بالفعل.',
          );
        }
      }

      // التحقق من ownerDeviceId / allowedDevices / pendingDevices
      final effectiveSchool = codeSchool.isNotEmpty ? codeSchool : cleanSchool;
      final existingOwner =
          (data['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
      final allowedDevices =
          SchoolDeviceAccessService.normalizeDeviceList(data['allowedDevices']);
      final pendingDevices =
          SchoolDeviceAccessService.normalizeDeviceList(data['pendingDevices']);

      final bool isInstitutional = planType == 'institutional';
      bool isOwner = false;

      if (isInstitutional) {
        if (existingOwner.isEmpty && allowedDevices.isEmpty) {
          isOwner = true;
        } else if (existingOwner == cleanDev ||
            allowedDevices.contains(cleanDev)) {
          isOwner = existingOwner == cleanDev;
        } else {
          // جهاز إضافي يحاول الالتحاق بنفس الكود المؤسساتي → إضافة إلى pendingDevices
          await docRef.set({
            'pendingDevices': FieldValue.arrayUnion([cleanDev]),
            'last_seen_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

          if (effectiveSchool.isNotEmpty) {
            await SchoolDeviceAccessService.registerOrJoinSchool(
              schoolCode: effectiveSchool,
              deviceId: cleanDev,
              adminName: userName,
              adminPhone: userPhone,
              activationCode: cleanCode,
            );
          }

          return SubscriptionVerifyResult(
            valid: false,
            isPending: true,
            message: SchoolDeviceAccessService.kPendingJoinMessage,
            planType: planType,
            season: season,
            schoolCode: effectiveSchool,
            expiresAtIso: expiresAt.toIso8601String(),
          );
        }
      } else {
        isOwner = existingOwner.isEmpty || existingOwner == cleanDev;
      }

      // تحديث الربط في Firestore
      final existingDevices = data['used_devices'] is List
          ? List<dynamic>.from(data['used_devices'] as List)
          : <dynamic>[];
      existingDevices.removeWhere((e) => e is Map && e['device_id'] == cleanDev);
      existingDevices.add({
        'device_id': cleanDev,
        'user_name': userName.trim(),
        'user_phone': userPhone.trim(),
        'app': targetApp,
        'activated_at': DateTime.now().toIso8601String(),
      });

      final updatePayload = <String, dynamic>{
        if (planType == 'individual' || maxDevices == 1)
          'bound_device_id': cleanDev,
        if (existingOwner.isEmpty) 'ownerDeviceId': cleanDev,
        'allowedDevices': FieldValue.arrayUnion([cleanDev]),
        if (pendingDevices.contains(cleanDev))
          'pendingDevices': FieldValue.arrayRemove([cleanDev]),
        'used_devices': existingDevices,
        'last_seen_at': FieldValue.serverTimestamp(),
      };
      await docRef.set(updatePayload, SetOptions(merge: true));

      final fbCfg = MultiProjectFirestoreRouter.normalizeConfig(
        data['firebase_config'],
      );
      if (fbCfg != null && effectiveSchool.isNotEmpty) {
        await MultiProjectFirestoreRouter.saveSchoolConfig(effectiveSchool, fbCfg);
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(SchoolDeviceAccessService.pendingJoinPrefsKey);
      await prefs.setString(
        _subPrefsKey,
        jsonEncode({
          'code': cleanCode,
          'plan_type': planType,
          'season': season,
          'school_code': effectiveSchool,
          'expires_at': expiresAt.toIso8601String(),
          'verified_at': DateTime.now().toIso8601String(),
        }),
      );

      final planLabel = planType == 'institutional'
          ? 'المؤسساتي (2500 درهم)'
          : (planType == 'trial' ? 'التجريبي' : 'الفردي (50 درهم)');
      return SubscriptionVerifyResult(
        valid: true,
        isOwner: isOwner,
        message: '✅ تم التفعيل بنجاح — الاشتراك $planLabel ($season).',
        planType: planType,
        season: season,
        schoolCode: effectiveSchool,
        expiresAtIso: expiresAt.toIso8601String(),
        firebaseConfig: fbCfg,
      );
    } catch (e) {
      return SubscriptionVerifyResult(
        valid: false,
        message: 'تعذر التحقق السحابي من الكود: تحقق من الأنترنت.',
      );
    }
  }

  /// التحقق من فترة التجربة المجانية المحلية (7 أيام)
  static Future<({bool active, int remainingDays})> checkOrStartFreeTrial({
    bool startIfUnset = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_trialStartKey);
    DateTime? started = raw != null ? DateTime.tryParse(raw) : null;
    if (started == null) {
      if (!startIfUnset) return (active: false, remainingDays: freeTrialDays);
      started = DateTime.now();
      await prefs.setString(_trialStartKey, started.toIso8601String());
    }
    final elapsed = DateTime.now().difference(started).inDays;
    final rem = (freeTrialDays - elapsed).clamp(0, freeTrialDays);
    return (active: rem > 0, remainingDays: rem);
  }

  static Future<Map<String, dynamic>?> getSavedSubscription() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_subPrefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  /// فحص الحالة عن بُعد (لإيقاف التطبيق فوراً إذا تم تعطيل الكود من لوحة المطور)
  static Stream<bool>? watchCodeActiveStatus(String code) {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) return null;
    return MultiProjectFirestoreRouter.centralDb
        .collection('activation_codes')
        .doc(clean)
        .snapshots()
        .map((snap) {
      if (!snap.exists || snap.data() == null) return false;
      final data = snap.data()!;
      final status = (data['status'] ?? 'active').toString().toLowerCase();
      if (status != 'active') return false;
      final rawExp = data['expires_at'];
      DateTime? exp;
      if (rawExp is Timestamp) exp = rawExp.toDate();
      if (rawExp is String) exp = DateTime.tryParse(rawExp);
      if (exp != null && DateTime.now().isAfter(exp)) return false;
      return true;
    });
  }
}

/// ============================================================================
/// 7) خدمة المواعيد الإدارية الذكية بقفل لحظي (Real-Time Slot Locking)
/// المسار: schools/{school_code}/appointments/{target_role}_{YYYY-MM-DD}_{slot_code}
/// ============================================================================
class AppointmentsService {
  AppointmentsService._();

  static const Map<String, dynamic> defaultConfig = {
    'enabled': true,
    'reception_days': [1, 2, 3, 4, 5], // الاثنين -> الجمعة (Dart weekday)
    'mode': 'interval_slots', // 'single_per_half_day' | 'interval_slots'
    'slot_duration_minutes': 30, // 20 | 30
    'morning_start': '08:30',
    'morning_end': '12:00',
    'afternoon_start': '14:30',
    'afternoon_end': '18:00',
  };

  static String roleLabel(String role) =>
      role == 'administration' ? 'الإدارة التربوية' : 'الحراسة العامة';

  static String statusLabel(String status) {
    switch (status) {
      case 'confirmed':
        return 'مؤكد ✅';
      case 'completed':
        return 'تمت الزيارة 🏁';
      case 'cancelled':
        return 'ملغى';
      default:
        return 'في انتظار التأكيد ⏳';
    }
  }

  static Future<Map<String, dynamic>> loadConfig(String schoolCode) async {
    final sc = schoolCode.trim().toUpperCase();
    if (sc.isEmpty || sc == 'XYZ') return Map<String, dynamic>.from(defaultConfig);
    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final snap = await db
          .collection('schools')
          .doc(sc)
          .collection('settings')
          .doc('appointments_config')
          .get();
      if (snap.exists && snap.data() != null) {
        return {
          ...defaultConfig,
          ...snap.data()!,
        };
      }
    } catch (_) {}
    return Map<String, dynamic>.from(defaultConfig);
  }

  static Future<void> saveConfig(
      String schoolCode, Map<String, dynamic> cfg) async {
    final sc = schoolCode.trim().toUpperCase();
    if (sc.isEmpty || sc == 'XYZ') return;
    final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
    await db
        .collection('schools')
        .doc(sc)
        .collection('settings')
        .doc('appointments_config')
        .set({
      ...cfg,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Stream<QuerySnapshot<Map<String, dynamic>>> watchAppointments(
      String schoolCode) {
    final sc = schoolCode.trim().toUpperCase();
    final db = MultiProjectFirestoreRouter.dbForSchoolSync(sc);
    return db
        .collection('schools')
        .doc(sc)
        .collection('appointments')
        .snapshots();
  }

  static Future<void> updateStatus({
    required String schoolCode,
    required String slotId,
    required String status,
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
    final ref = db
        .collection('schools')
        .doc(sc)
        .collection('appointments')
        .doc(slotId);
    if (status == 'cancelled') {
      // حذف الوثيقة لتحرير الفترة فوراً لأولياء الأمور الآخرين
      await ref.delete();
    } else {
      await ref.set({
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  /// ملخص سريع لمواعيد اليوم لاستخدامه في تنبيه الروبو الإداري
  static Future<({int todayTotal, int pendingTotal})> fetchTodaySummary(
      String schoolCode) async {
    final sc = schoolCode.trim().toUpperCase();
    if (sc.isEmpty || sc == 'XYZ') return (todayTotal: 0, pendingTotal: 0);
    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final snap = await db
          .collection('schools')
          .doc(sc)
          .collection('appointments')
          .get()
          .timeout(const Duration(seconds: 5));
      int todayCount = 0;
      int pendingCount = 0;
      for (final d in snap.docs) {
        final data = d.data();
        final st = (data['status'] ?? 'pending').toString();
        if (st == 'cancelled') continue;
        if (st == 'pending') pendingCount++;
        if ((data['date'] ?? '').toString() == today) todayCount++;
      }
      return (todayTotal: todayCount, pendingTotal: pendingCount);
    } catch (_) {
      return (todayTotal: 0, pendingTotal: 0);
    }
  }
}
