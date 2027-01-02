import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// الموجه الديناميكي لمشاريع Firebase المتعددة (Multi-Project Sharding)
class MultiProjectFirestoreRouter {
  MultiProjectFirestoreRouter._();

  static const String _cachePrefix = 'arjan_parent_fb_cfg_v1_';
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

    final existing = _routedInstances[cleanCode];
    if (existing != null &&
        existing.app.options.projectId.toLowerCase() == projectId) {
      return existing;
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

  static FirebaseFirestore dbForSchoolSync(String schoolCode) {
    final cleanCode = schoolCode.trim().toUpperCase();
    return _routedInstances[cleanCode] ?? centralDb;
  }
}

/// طابور المزامنة الآمنة لتطبيق ولي الأمر
class SafeSyncQueue {
  SafeSyncQueue._();

  static const String _queueKey = 'arjan_parent_safe_sync_queue_v1';
  static bool _flushing = false;

  static Future<void> enqueue({
    required String kind,
    required Map<String, dynamic> payload,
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
      items.add({
        'kind': kind,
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
        bool ok = false;
        try {
          if (item['kind'] == 'feedback' && item['payload'] is Map) {
            await MultiProjectFirestoreRouter.centralDb
                .collection('developer_feedback')
                .add({
              ...Map<String, dynamic>.from(item['payload'] as Map),
              'created_at': FieldValue.serverTimestamp(),
            }).timeout(const Duration(seconds: 6));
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

/// فك ضغط الأرشيف السنوي المضغوط (`annual_archive`) بقراءة واحدة (1 Read) بدون أي فقدان
class CompactArchiveService {
  CompactArchiveService._();

  static String expandShortDate(String d) {
    if (d.length == 6 && RegExp(r'^\d{6}$').hasMatch(d)) {
      return '20${d.substring(0, 2)}/${d.substring(2, 4)}/${d.substring(4, 6)}';
    }
    return d;
  }

  static ({
    Map<String, dynamic> summary,
    List<Map<String, dynamic>> history,
    List<Map<String, dynamic>> grades,
    List<Map<String, dynamic>> absences,
  }) unpackStudentAnnualArchive(dynamic annualArchive) {
    if (annualArchive is! Map) {
      return (summary: {}, history: [], grades: [], absences: []);
    }
    final dict = annualArchive['d'] is List
        ? (annualArchive['d'] as List).map((e) => e.toString()).toList()
        : <String>[];
    String lookup(dynamic i) =>
        (i is int && i >= 0 && i < dict.length) ? dict[i] : '';

    final summary = annualArchive['s'] is Map
        ? Map<String, dynamic>.from(annualArchive['s'] as Map)
        : <String, dynamic>{};

    final history = <Map<String, dynamic>>[];
    for (final bucket in ['r', 'o']) {
      final list = annualArchive[bucket];
      if (list is! List) continue;
      for (final row in list) {
        if (row is! List || row.length < 4) continue;
        history.add({
          'date': expandShortDate((row[0] ?? '').toString()),
          'category': lookup(row[1]),
          'communication_type': lookup(row[2]),
          'violation': (row[3] ?? '').toString(),
          'archived_tier': bucket == 'o' ? 'compact_annual' : 'recent',
        });
      }
    }

    final grades = <Map<String, dynamic>>[];
    if (annualArchive['g'] is List) {
      for (final row in annualArchive['g'] as List) {
        if (row is! List || row.length < 3) continue;
        grades.add({
          'subject': lookup(row[0]),
          'exam_number': row[1],
          'note': (row[2] ?? '').toString(),
          'source': row.length > 3 && row[3] == 't' ? 'teacher_mark_sheet' : 'admin',
          'imported_at': 'annual_archive',
        });
      }
    }

    final absences = <Map<String, dynamic>>[];
    if (annualArchive['a'] is List) {
      for (final row in annualArchive['a'] as List) {
        if (row is! List || row.length < 3) continue;
        absences.add({
          'date': (row[0] ?? '').toString(),
          'hours': row[1],
          'justifie': row[2] == 1,
        });
      }
    }

    return (
      summary: summary,
      history: history,
      grades: grades,
      absences: absences,
    );
  }
}

/// فك وتحقق كود QR للبطاقة التربوية (`ARJQR1:...`)
class QrCardCodec {
  QrCardCodec._();

  static const String qrPrefix = 'ARJQR1:';

  static String computeExpectedToken({
    required String schoolCode,
    required String massarCode,
    String studentPin = '',
    String guardianPin = '',
  }) {
    final seed =
        'ARJAN_QR_V1|${schoolCode.trim().toUpperCase()}|${massarCode.trim().toUpperCase()}|$studentPin|$guardianPin|ARJANHO';
    return sha256
        .convert(utf8.encode(seed))
        .toString()
        .substring(0, 16)
        .toUpperCase();
  }

  static Map<String, dynamic>? decode(String raw) {
    final s = raw.trim();
    if (!s.startsWith(qrPrefix)) return null;
    try {
      final b64 = s.substring(qrPrefix.length);
      final normalized = base64Url.normalize(b64);
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final dec = jsonDecode(jsonStr);
      if (dec is! Map) return null;
      final m = Map<String, dynamic>.from(dec);
      final sc = (m['sc'] ?? '').toString().trim().toUpperCase();
      final mc = (m['mc'] ?? '').toString().trim().toUpperCase();
      final tk = (m['tk'] ?? '').toString().trim().toUpperCase();
      if (sc.isEmpty || mc.isEmpty || tk.isEmpty) return null;
      return {
        'school_code': sc,
        'school_name': (m['sn'] ?? 'المؤسسة التعليمية').toString().trim(),
        'massar_code': mc,
        'student_name': (m['nm'] ?? mc).toString().trim(),
        'class_name': (m['cl'] ?? '').toString().trim(),
        'qr_token': tk,
        if (m['fc'] is Map) 'firebase_config': m['fc'],
      };
    } catch (_) {
      return null;
    }
  }
}

/// حلقة التطوير الذاتي (Developer Feedback Loop) لتطبيق ولي الأمر
class DeveloperFeedbackService {
  DeveloperFeedbackService._();

  static const String appName = 'arjan_parent_app';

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
      .replaceAll(RegExp(r'\[\[NAVIGATE:[a-z0-9_]+\]\]', caseSensitive: false), '')
      .trim();

  static Future<bool> submit({
    required String type,
    required String message,
    required String aiSummary,
    String schoolCode = '',
    String userRole = 'parent',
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
