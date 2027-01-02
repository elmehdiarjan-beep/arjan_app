import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// الموجه الديناميكي لمشاريع Firebase المتعددة (Multi-Project Sharding)
class MultiProjectFirestoreRouter {
  MultiProjectFirestoreRouter._();

  static const String _cachePrefix = 'arjan_school_firebase_config_v1_';
  static final Map<String, FirebaseFirestore> _routedInstances = {};
  static final Map<String, Map<String, dynamic>> _memoryConfigs = {};

  static FirebaseFirestore get centralDb => FirebaseFirestore.instance;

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
    if (map == null) return null;
    final apiKey = (map['apiKey'] ?? map['api_key'] ?? '').toString().trim();
    final appId = (map['appId'] ?? map['app_id'] ?? '').toString().trim();
    final senderId =
        (map['messagingSenderId'] ?? map['messaging_sender_id'] ?? '')
            .toString()
            .trim();
    final projectId =
        (map['projectId'] ?? map['project_id'] ?? '').toString().trim();
    if (apiKey.isEmpty || appId.isEmpty || senderId.isEmpty || projectId.isEmpty) {
      return null;
    }
    return {
      'apiKey': apiKey,
      'appId': appId,
      'messagingSenderId': senderId,
      'projectId': projectId,
      if ((map['authDomain'] ?? '').toString().trim().isNotEmpty)
        'authDomain': (map['authDomain'] ?? '').toString().trim(),
      if ((map['storageBucket'] ?? '').toString().trim().isNotEmpty)
        'storageBucket': (map['storageBucket'] ?? '').toString().trim(),
      if ((map['measurementId'] ?? '').toString().trim().isNotEmpty)
        'measurementId': (map['measurementId'] ?? '').toString().trim(),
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
    if (_memoryConfigs.containsKey(cleanCode)) return _memoryConfigs[cleanCode];
    try {
      final prefs = await SharedPreferences.getInstance();
      final cfg = normalizeConfig(prefs.getString('$_cachePrefix$cleanCode'));
      if (cfg != null) {
        _memoryConfigs[cleanCode] = cfg;
        return cfg;
      }
    } catch (_) {}
    return null;
  }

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

    final cfg = incoming ?? await getCachedSchoolConfig(cleanCode);
    if (cfg == null) return centralDb;
    final projectId = (cfg['projectId'] ?? '').toString().trim().toLowerCase();
    if (projectId.isEmpty || projectId == 'arjanho') return centralDb;

    final cached = _routedInstances[cleanCode];
    if (cached != null &&
        cached.app.options.projectId.toLowerCase() == projectId) {
      return cached;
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
      debugPrint('MultiProjectRouter fallback for $cleanCode: $e');
      return centralDb;
    }
  }
}

/// طابور المزامنة الآمنة عند انقطاع الإنترنت
class SafeSyncQueue {
  SafeSyncQueue._();

  static const String _queueKey = 'arjan_teacher_safe_sync_queue_v1';
  static bool _flushing = false;

  static Future<void> enqueue({
    required String kind,
    required Map<String, dynamic> payload,
    String? dedupKey,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey);
      final items = <Map<String, dynamic>>[];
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
        'kind': kind,
        'dedup_key': dedupKey ?? '',
        'payload': payload,
        'queued_at': DateTime.now().toIso8601String(),
      });
      await prefs.setString(_queueKey, jsonEncode(items));
    } catch (_) {}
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
          if (kind == 'feedback') {
            await MultiProjectFirestoreRouter.centralDb
                .collection('developer_feedback')
                .add({
              ...payload,
              'created_at': FieldValue.serverTimestamp(),
            }).timeout(const Duration(seconds: 6));
            ok = true;
          } else if (kind == 'teacher_rollup') {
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
          } else {
            ok = true;
          }
        } catch (_) {
          ok = false;
        }
        if (ok) {
          synced++;
        } else {
          remaining.add(item);
        }
      }
      await prefs.setString(_queueKey, jsonEncode(remaining));
    } finally {
      _flushing = false;
    }
    return synced;
  }
}

/// محرك الأرشيف الدائم والمضغوط للأستاذ والتلميذ (Zero-Loss Compact Roll-up)
class CompactArchiveService {
  CompactArchiveService._();

  static const int maxTargetBytes = 14800;
  static const int rollUpAgeDays = 30;

  static String currentSchoolYear([DateTime? ref]) {
    final dt = ref ?? DateTime.now();
    return dt.month >= 8 ? '${dt.year}/${dt.year + 1}' : '${dt.year - 1}/${dt.year}';
  }

  static DateTime? _parseDate(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return null;
    final direct = DateTime.tryParse(s);
    if (direct != null) return direct;
    final m = RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(s);
    if (m != null) {
      return DateTime.tryParse(
        '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}-${m.group(3)!.padLeft(2, '0')}',
      );
    }
    return null;
  }

  static String expandShortDate(String d) {
    if (d.length == 6 && RegExp(r'^\d{6}$').hasMatch(d)) {
      return '20${d.substring(0, 2)}/${d.substring(2, 4)}/${d.substring(4, 6)}';
    }
    return d;
  }

  static ({Map<String, dynamic> compact, List<Map<String, dynamic>> overflow})
      compactEntries(List<Map<String, dynamic>> entries) {
    final cutoff = DateTime.now().subtract(const Duration(days: rollUpAgeDays));
    final dict = <String>[];
    int idx(String s) {
      final v = s.trim();
      if (v.isEmpty) return -1;
      final existing = dict.indexOf(v);
      if (existing != -1) return existing;
      dict.add(v);
      return dict.length - 1;
    }

    final recent = <List<dynamic>>[];
    final rolled = <List<dynamic>>[];
    final overflow = <Map<String, dynamic>>[];

    final sorted = List<Map<String, dynamic>>.from(entries)
      ..sort((a, b) => ((b['timestamp'] as num?)?.toInt() ?? 0)
          .compareTo((a['timestamp'] as num?)?.toInt() ?? 0));

    final monthly = <String, int>{};
    for (final e in sorted) {
      final dt = _parseDate(e['date']);
      final dShort =
          dt != null ? DateFormat('yyMMdd').format(dt) : (e['date'] ?? '').toString();
      final mk = dt != null ? DateFormat('yy-MM').format(dt) : 'hist';
      monthly[mk] = (monthly[mk] ?? 0) + 1;

      final row = [
        dShort,
        idx((e['category'] ?? e['type'] ?? '').toString()),
        idx((e['channel'] ?? '').toString()),
        (e['message'] ?? e['title'] ?? '').toString().trim(),
        idx((e['class_name'] ?? '').toString()),
        idx((e['massar_code'] ?? '').toString()),
      ];
      if (dt != null && dt.isBefore(cutoff)) {
        rolled.add(row);
      } else {
        recent.add(row);
      }
    }

    final compact = <String, dynamic>{
      'v': 1,
      'sy': currentSchoolYear(),
      'u': DateTime.now().toIso8601String(),
      'm': monthly,
      'd': dict,
      'r': recent,
      'o': rolled,
    };

    while (utf8.encode(jsonEncode(compact)).length > maxTargetBytes &&
        rolled.isNotEmpty) {
      final moved = rolled.removeLast();
      final cIdx = moved[1] is int ? moved[1] as int : -1;
      final chIdx = moved[2] is int ? moved[2] as int : -1;
      final clIdx = moved[4] is int ? moved[4] as int : -1;
      final mcIdx = moved[5] is int ? moved[5] as int : -1;
      overflow.add({
        'date': expandShortDate((moved[0] ?? '').toString()),
        'category': (cIdx >= 0 && cIdx < dict.length) ? dict[cIdx] : '',
        'channel': (chIdx >= 0 && chIdx < dict.length) ? dict[chIdx] : '',
        'message': (moved[3] ?? '').toString(),
        'class_name': (clIdx >= 0 && clIdx < dict.length) ? dict[clIdx] : '',
        'massar_code': (mcIdx >= 0 && mcIdx < dict.length) ? dict[mcIdx] : '',
      });
      compact['o'] = rolled;
      compact['has_overflow'] = true;
    }

    return (compact: compact, overflow: overflow);
  }

  /// استرجاع أرشيف الأستاذ بالكامل بقراءة واحدة (1 Read)
  static Future<List<Map<String, dynamic>>> loadTeacherAnnualArchive({
    required String schoolCode,
    required String teacherId,
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final tid = teacherId
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF-]+'), '_');
    if (sc.isEmpty || sc == 'XYZ' || tid.isEmpty) return [];

    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final ref = db
          .collection('schools')
          .doc(sc)
          .collection('teacher_archives')
          .doc(tid);
      final snap = await ref.get().timeout(const Duration(seconds: 6));
      if (!snap.exists || snap.data() == null) return [];
      final arch = snap.data()!['annual_archive'];
      if (arch is! Map) return [];
      final dict = arch['d'] is List
          ? (arch['d'] as List).map((e) => e.toString()).toList()
          : <String>[];
      String getD(dynamic i) =>
          (i is int && i >= 0 && i < dict.length) ? dict[i] : '';
      final out = <Map<String, dynamic>>[];
      for (final b in ['r', 'o']) {
        final list = arch[b];
        if (list is! List) continue;
        for (final row in list) {
          if (row is! List || row.length < 4) continue;
          final dExp = expandShortDate((row[0] ?? '').toString());
          out.add({
            'id': 'arch_${b}_${out.length}_$dExp',
            'date': dExp,
            'category': getD(row[1]),
            'channel': getD(row[2]),
            'message': (row[3] ?? '').toString(),
            'title': (row[3] ?? '').toString(),
            'class_name': row.length > 4 ? getD(row[4]) : '',
            'massar_code': row.length > 5 ? getD(row[5]) : '',
            'type': getD(row[1]).contains('وثيقة') ? 'document' : 'notification',
            'archived_tier': b == 'o' ? 'compact_annual' : 'recent',
          });
        }
      }
      if (arch['has_overflow'] == true) {
        final ovSnap = await ref.collection('archive_overflow').get();
        for (final doc in ovSnap.docs) {
          final items = doc.data()['items'];
          if (items is List) {
            for (final it in items.whereType<Map>()) {
              out.add({
                ...Map<String, dynamic>.from(it),
                'id': 'ov_${doc.id}_${out.length}',
                'title': (it['message'] ?? '').toString(),
                'archived_tier': 'overflow',
              });
            }
          }
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveTeacherAnnualArchive({
    required String schoolCode,
    required String teacherId,
    required String teacherName,
    required List<Map<String, dynamic>> entries,
  }) async {
    final sc = schoolCode.trim().toUpperCase();
    final tid = teacherId
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF-]+'), '_');
    if (sc.isEmpty || sc == 'XYZ' || tid.isEmpty) return;

    final built = compactEntries(entries);
    final payload = <String, dynamic>{
      'teacher_id': tid,
      'teacher_name': teacherName,
      'school_code': sc,
      'annual_archive': built.compact,
      'total_records_retained': entries.length,
    };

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

/// حلقة التطوير الذاتي (Developer Feedback Loop) لتطبيق الأستاذ
class DeveloperFeedbackService {
  DeveloperFeedbackService._();

  static const String appName = 'arjan_madrassi_app';

  static ({String type, String summary})? detectFeedback({
    required String userMessage,
    required String aiReply,
  }) {
    final m = RegExp(r'\[\[FEEDBACK:(bug|feature|suggestion)\|([^\]]+)\]\]',
            caseSensitive: false)
        .firstMatch(aiReply);
    if (m != null) {
      return (type: m.group(1)!.toLowerCase(), summary: m.group(2)!.trim());
    }
    final l = userMessage.toLowerCase();
    const bugWords = [
      'خطأ', 'خطا', 'عطل', 'مشكل', 'لا يعمل', 'مكيخدمش', 'يتوقف', 'bug', 'erreur'
    ];
    const featWords = [
      'أقترح', 'اقترح', 'اقتراح', 'ميزة', 'أضيفوا', 'اضيفوا', 'بغينا', 'تحسين'
    ];
    if (bugWords.any((w) => l.contains(w))) {
      return (type: 'bug', summary: userMessage.trim());
    }
    if (featWords.any((w) => l.contains(w))) {
      return (type: 'feature', summary: userMessage.trim());
    }
    return null;
  }

  static String stripTags(String text) => text
      .replaceAll(
          RegExp(r'\[\[FEEDBACK:(?:bug|feature|suggestion)\|[^\]]+\]\]',
              caseSensitive: false),
          '')
      .trim();

  static Future<bool> submit({
    required String type,
    required String message,
    required String aiSummary,
    String schoolCode = '',
    String userRole = 'teacher',
  }) async {
    final payload = <String, dynamic>{
      'app_name': appName,
      'type': type,
      'message': message.trim(),
      'ai_summary': aiSummary.trim(),
      'school_code': schoolCode.trim().toUpperCase(),
      'user_role': userRole,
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

/// التحقق السحابي من الاشتراكات الموسمية (غشت - غشت) لتطبيق الأستاذ
class SeasonalSubscriptionService {
  SeasonalSubscriptionService._();

  static const String _subPrefsKey = 'arjan_teacher_subscription_v1';
  static const String _trialStartKey = 'arjan_teacher_trial_started_v1';
  static const int freeTrialDays = 7;

  static String currentSeason([DateTime? ref]) {
    final dt = ref ?? DateTime.now();
    return dt.month >= 8 ? '${dt.year}/${dt.year + 1}' : '${dt.year - 1}/${dt.year}';
  }

  static Future<
      ({
        bool valid,
        bool isPending,
        bool isOwner,
        String message,
        String schoolCode,
        String planType
      })> verifyActivationCode({
    required String code,
    required String schoolCode,
    required String deviceId,
    required String teacherName,
    required String phone,
  }) async {
    final cleanCode = code.trim().toUpperCase();
    final cleanSchool = schoolCode.trim().toUpperCase();
    final cleanDev = deviceId.trim().toUpperCase();
    if (cleanCode.isEmpty) {
      return (
        valid: false,
        isPending: false,
        isOwner: false,
        message: 'المرجو إدخال كود التفعيل.',
        schoolCode: cleanSchool,
        planType: '',
      );
    }

    try {
      final docRef = MultiProjectFirestoreRouter.centralDb
          .collection('activation_codes')
          .doc(cleanCode);
      final snap = await docRef.get(const GetOptions(source: Source.server));
      if (!snap.exists || snap.data() == null) {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: 'كود التفعيل غير مسجل في السحابة.',
          schoolCode: cleanSchool,
          planType: '',
        );
      }

      final data = snap.data()!;
      if ((data['status'] ?? 'active').toString().toLowerCase() != 'active') {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: '⛔ تم إيقاف هذا الكود عن بُعد من طرف المطور.',
          schoolCode: cleanSchool,
          planType: '',
        );
      }

      final allowed = (data['target_app'] ?? 'both').toString().toLowerCase();
      if (allowed != 'both' && allowed != 'arjan_madrassi_app') {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: 'هذا الكود مخصص لتطبيق آخر ($allowed).',
          schoolCode: cleanSchool,
          planType: '',
        );
      }

      final season = (data['season'] ?? currentSeason()).toString();
      DateTime? exp;
      if (data['expires_at'] is Timestamp) {
        exp = (data['expires_at'] as Timestamp).toDate();
      } else if (data['expires_at'] is String) {
        exp = DateTime.tryParse(data['expires_at'] as String);
      }
      if (exp != null && DateTime.now().isAfter(exp)) {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: '⌛ انتهت صلاحية الاشتراك ($season).',
          schoolCode: cleanSchool,
          planType: '',
        );
      }

      final planType = (data['plan_type'] ?? 'individual').toString().toLowerCase();
      final codeSchool =
          (data['school_code'] ?? '').toString().trim().toUpperCase();
      if (planType == 'institutional' &&
          codeSchool.isNotEmpty &&
          cleanSchool.isNotEmpty &&
          codeSchool != cleanSchool) {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: 'هذا الكود المؤسساتي مخصص للمؤسسة ($codeSchool).',
          schoolCode: codeSchool,
          planType: planType,
        );
      }

      final boundDev =
          (data['bound_device_id'] ?? '').toString().trim().toUpperCase();
      if (planType == 'individual' &&
          boundDev.isNotEmpty &&
          boundDev != cleanDev) {
        return (
          valid: false,
          isPending: false,
          isOwner: false,
          message: '⚠️ هذا الاشتراك الفردي (50 درهم) مفعل على جهاز آخر.',
          schoolCode: cleanSchool,
          planType: planType,
        );
      }

      final effectiveSchool = codeSchool.isNotEmpty ? codeSchool : cleanSchool;
      final existingOwner =
          (data['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
      final allowedDevices =
          SchoolDeviceAccessService.normalizeDeviceList(data['allowedDevices']);
      final pendingDevices =
          SchoolDeviceAccessService.normalizeDeviceList(data['pendingDevices']);
      bool isOwner = false;

      if (planType == 'institutional') {
        if (existingOwner.isEmpty && allowedDevices.isEmpty) {
          isOwner = true;
        } else if (existingOwner == cleanDev ||
            allowedDevices.contains(cleanDev)) {
          isOwner = existingOwner == cleanDev;
        } else {
          await docRef.set({
            'pendingDevices': FieldValue.arrayUnion([cleanDev]),
            'last_seen_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

          if (effectiveSchool.isNotEmpty) {
            await SchoolDeviceAccessService.registerOrJoinSchool(
              schoolCode: effectiveSchool,
              deviceId: cleanDev,
              userName: teacherName,
              userPhone: phone,
              activationCode: cleanCode,
            );
          }

          return (
            valid: false,
            isPending: true,
            isOwner: false,
            message: SchoolDeviceAccessService.kPendingJoinMessage,
            schoolCode: effectiveSchool,
            planType: planType,
          );
        }
      } else {
        isOwner = existingOwner.isEmpty || existingOwner == cleanDev;
      }

      final used = data['used_devices'] is List
          ? List<dynamic>.from(data['used_devices'] as List)
          : <dynamic>[];
      used.removeWhere((e) => e is Map && e['device_id'] == cleanDev);
      used.add({
        'device_id': cleanDev,
        'user_name': teacherName.trim(),
        'user_phone': phone.trim(),
        'app': 'arjan_madrassi_app',
        'activated_at': DateTime.now().toIso8601String(),
      });

      await docRef.set({
        if (planType == 'individual') 'bound_device_id': cleanDev,
        if (existingOwner.isEmpty) 'ownerDeviceId': cleanDev,
        'allowedDevices': FieldValue.arrayUnion([cleanDev]),
        if (pendingDevices.contains(cleanDev))
          'pendingDevices': FieldValue.arrayRemove([cleanDev]),
        'used_devices': used,
        'last_seen_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final fbCfg =
          MultiProjectFirestoreRouter.normalizeConfig(data['firebase_config']);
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
          'expires_at': exp?.toIso8601String() ?? '',
        }),
      );

      return (
        valid: true,
        isPending: false,
        isOwner: isOwner,
        message: '✅ تم التفعيل السحابي للموسم ($season).',
        schoolCode: effectiveSchool,
        planType: planType,
      );
    } catch (_) {
      return (
        valid: false,
        isPending: false,
        isOwner: false,
        message: 'تعذر التحقق السحابي حالياً، تحقق من اتصال الأنترنت.',
        schoolCode: cleanSchool,
        planType: '',
      );
    }
  }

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
    final rem = (freeTrialDays - DateTime.now().difference(started).inDays)
        .clamp(0, freeTrialDays);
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

  static Future<bool> isSavedCodeStillActive() async {
    final sub = await getSavedSubscription();
    if (sub == null) return true; // تفعيل قديم / أوفلاين
    final code = (sub['code'] ?? '').toString().trim().toUpperCase();
    if (code.isEmpty) return true;
    try {
      final snap = await MultiProjectFirestoreRouter.centralDb
          .collection('activation_codes')
          .doc(code)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      if (!snap.exists || snap.data() == null) return false;
      final data = snap.data()!;
      if ((data['status'] ?? 'active').toString().toLowerCase() != 'active') {
        return false;
      }
      if (data['firebase_config'] != null) {
        final sc = (sub['school_code'] ?? '').toString();
        if (sc.isNotEmpty) {
          await MultiProjectFirestoreRouter.saveSchoolConfig(
              sc, data['firebase_config']);
        }
      }
      DateTime? exp;
      if (data['expires_at'] is Timestamp) {
        exp = (data['expires_at'] as Timestamp).toDate();
      } else if (data['expires_at'] is String) {
        exp = DateTime.tryParse(data['expires_at'] as String);
      }
      if (exp != null && DateTime.now().isAfter(exp)) return false;
      return true;
    } catch (_) {
      return true; // عند انقطاع الشبكة لا نُغلق التطبيق على الأستاذ
    }
  }
}

/// خدمة توحيد إدارة الأجهزة متعددة المستخدمين (`tawassol`)
/// متوافقة تماماً مع وثائق `tawassol/{schoolCode}` و`schools/{schoolCode}/devices`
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

  static const String registryCollection = 'tawassol';
  static const String packageName = 'com.arjan.teacher_app';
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

  static bool isOwnerInMap(Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    final owner = (data['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
    return owner.isNotEmpty && owner == dev;
  }

  static bool isOwnerOrAllowedInMap(
      Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    if (isOwnerInMap(data, dev)) return true;
    return normalizeDeviceList(data['allowedDevices']).contains(dev);
  }

  static bool isPendingInMap(Map<String, dynamic>? data, String deviceId) {
    if (data == null) return false;
    final dev = deviceId.trim().toUpperCase();
    if (dev.isEmpty) return false;
    return normalizeDeviceList(data['pendingDevices']).contains(dev);
  }

  static String _defaultExpiryDate() {
    final now = DateTime.now();
    final endYear = now.month >= 8 ? now.year + 1 : now.year;
    return DateFormat('yyyy-MM-dd').format(DateTime(endYear, 8, 31));
  }

  static Future<SchoolDeviceAccessResult> registerOrJoinSchool({
    required String schoolCode,
    required String deviceId,
    required String userName,
    required String userPhone,
    String subjectName = '',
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
      if (!regExists) {
        await regRef.set({
          'activationCode': activationCode.trim().toUpperCase(),
          'schoolCode': code,
          'userName': userName.trim(),
          'userPhone': userPhone.trim(),
          'boundPackage': packageName,
          'ownerDeviceId': dev,
          'allowedDevices': [dev],
          'pendingDevices': <String>[],
          'isActive': true,
          'expiryDate': _defaultExpiryDate(),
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
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await devRef.set({
        'device_id': dev,
        'admin_phone': userPhone.trim(),
        'admin_name': userName.trim(),
        'teacher_name': userName.trim(),
        if (subjectName.trim().isNotEmpty) 'subject_name': subjectName.trim(),
        if (subjectName.trim().isNotEmpty) 'subject': subjectName.trim(),
        'user_role': 'أستاذ',
        'status': 'approved',
        'is_master': true,
        if (activationCode.trim().isNotEmpty)
          'activation_code': activationCode.trim().toUpperCase(),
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
        await regRef.set({
          'activationCode': activationCode.trim().toUpperCase(),
          'schoolCode': code,
          'userName': (schoolData?['creator_name'] ?? userName).toString(),
          'userPhone': (schoolData?['creator_phone'] ?? userPhone).toString(),
          'boundPackage': packageName,
          'ownerDeviceId': resolvedOwner.isNotEmpty ? resolvedOwner : dev,
          'allowedDevices': {
            if (resolvedOwner.isNotEmpty) resolvedOwner,
            dev,
          }.toList(),
          'pendingDevices': <String>[],
          'isActive': true,
          'expiryDate': _defaultExpiryDate(),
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
        if (userPhone.trim().isNotEmpty) 'admin_phone': userPhone.trim(),
        if (userName.trim().isNotEmpty) 'admin_name': userName.trim(),
        if (userName.trim().isNotEmpty) 'teacher_name': userName.trim(),
        if (subjectName.trim().isNotEmpty) 'subject_name': subjectName.trim(),
        if (subjectName.trim().isNotEmpty) 'subject': subjectName.trim(),
        'user_role': 'أستاذ',
        'status': 'approved',
        'is_master': isAlreadyOwner,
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

    // مؤسسة قائمة → إضافة الجهاز إلى pendingDevices
    if (!regExists) {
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
        'userName': (schoolData?['creator_name'] ?? '').toString(),
        'userPhone': (schoolData?['creator_phone'] ?? '').toString(),
        'boundPackage': packageName,
        'ownerDeviceId': resolvedOwner,
        'allowedDevices': seedAllowed,
        'pendingDevices': [dev],
        'isActive': true,
        'expiryDate': _defaultExpiryDate(),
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
      if (userPhone.trim().isNotEmpty) 'admin_phone': userPhone.trim(),
      if (userName.trim().isNotEmpty) 'admin_name': userName.trim(),
      if (userName.trim().isNotEmpty) 'teacher_name': userName.trim(),
      if (subjectName.trim().isNotEmpty) 'subject_name': subjectName.trim(),
      if (subjectName.trim().isNotEmpty) 'subject': subjectName.trim(),
      'user_role': 'أستاذ',
      'status': 'pending',
      'is_master': false,
      if (activationCode.trim().isNotEmpty)
        'activation_code': activationCode.trim().toUpperCase(),
      'requested_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final linkedCode = (regData?['activationCode'] ?? activationCode)
        .toString()
        .trim()
        .toUpperCase();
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

  static Future<SchoolDeviceAccessResult> requestChangeSchoolCode({
    required String newSchoolCode,
    required String oldSchoolCode,
    required String deviceId,
    required String userName,
    required String userPhone,
    String subjectName = '',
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
      userName: userName,
      userPhone: userPhone,
      subjectName: subjectName,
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
