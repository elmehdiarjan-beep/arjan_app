import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// مدير مركزي موحد للذكاء الاصطناعي السحابي (Zero-Touch)
/// يقرأ الإعدادات لحظياً من وثيقة Firestore العامة: `system_config/ai_settings`
/// مع نسخة احتياطية محلية في SharedPreferences، وتناوب تلقائي بين مفاتيح Gemini
/// وتحويل صامت للمزود الاحتياطي عند نفاد الحصص أو حدوث أخطاء 429 / 403 / 503.
class CloudAiService {
  CloudAiService._();

  static const String _docCollection = 'system_config';
  static const String _docId = 'ai_settings';
  static const String _prefsCacheKey = 'arjan_cloud_ai_settings_cache_v1';

  static const Map<String, dynamic> _defaultSettings = {
    'enabled': true,
    'primary_provider': 'gemini',
    'vision_model': 'gemini-2.5-flash',
    'text_model': 'gemini-2.5-flash',
    'gemini_keys': <String>[],
    'fallback_provider': 'groq',
    'fallback_key': '',
    'fallback_model': 'meta-llama/llama-4-scout-17b-16e-instruct',
  };

  static Map<String, dynamic> _settings = Map<String, dynamic>.from(_defaultSettings);
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  static bool _initialized = false;
  static int _currentKeyIndex = 0;

  /// إشعار الواجهات بحالة الاتصال والنموذج النشط
  static final ValueNotifier<CloudAiStatus> statusNotifier = ValueNotifier<CloudAiStatus>(
    const CloudAiStatus(
      enabled: true,
      activeModel: 'gemini-2.5-flash',
      provider: 'gemini',
      keysCount: 0,
      hasFallback: false,
      syncedFromCloud: false,
    ),
  );

  static bool get enabled => _settings['enabled'] != false;
  static String get primaryProvider => (_settings['primary_provider'] ?? 'gemini').toString().trim();
  static String get visionModel => (_settings['vision_model'] ?? 'gemini-2.5-flash').toString().trim();
  static String get textModel => (_settings['text_model'] ?? 'gemini-2.5-flash').toString().trim();
  static String get fallbackProvider => (_settings['fallback_provider'] ?? 'groq').toString().trim().toLowerCase();
  static String get fallbackKey => (_settings['fallback_key'] ?? '').toString().trim();
  static String get fallbackModel =>
      (_settings['fallback_model'] ?? 'meta-llama/llama-4-scout-17b-16e-instruct').toString().trim();

  static List<String> get geminiKeys {
    final raw = _settings['gemini_keys'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    return <String>[];
  }

  /// يُستدعى مباشرة بعد Firebase.initializeApp()
  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    // 1. تحميل النسخة الاحتياطية المحلية للعمل الفوري دون انتظار الشبكة
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(_prefsCacheKey);
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map<String, dynamic>) {
          _applySettings(decoded, synced: false);
        }
      }
    } catch (e) {
      debugPrint('CloudAiService cache read error: $e');
    }

    // 2. الاشتراك اللحظي في وثيقة Firestore العامة وإنشاؤها تلقائياً إذا لم توجد
    try {
      final docRef = FirebaseFirestore.instance.collection(_docCollection).doc(_docId);

      unawaited(_ensureDefaultDocumentExists(docRef));

      _subscription?.cancel();
      _subscription = docRef.snapshots().listen(
        (snapshot) async {
          if (!snapshot.exists || snapshot.data() == null) {
            await _ensureDefaultDocumentExists(docRef);
            return;
          }
          final data = snapshot.data()!;
          _applySettings(data, synced: true);
          await _saveCache(data);
        },
        onError: (e) {
          debugPrint('CloudAiService snapshot error: $e');
        },
      );
    } catch (e) {
      debugPrint('CloudAiService init error: $e');
    }
  }

  /// تحديث فوري يدوي للمزامنة مع السحابة
  static Future<bool> refreshSync() async {
    try {
      final docRef = FirebaseFirestore.instance.collection(_docCollection).doc(_docId);
      final snap = await docRef.get(const GetOptions(source: Source.server));
      if (!snap.exists || snap.data() == null) {
        await _ensureDefaultDocumentExists(docRef);
        return true;
      }
      final data = snap.data()!;
      _applySettings(data, synced: true);
      await _saveCache(data);
      return true;
    } catch (e) {
      debugPrint('CloudAiService refresh error: $e');
      return false;
    }
  }

  static Future<void> _ensureDefaultDocumentExists(
    DocumentReference<Map<String, dynamic>> docRef,
  ) async {
    try {
      final snap = await docRef.get();
      if (!snap.exists) {
        await docRef.set({
          ..._defaultSettings,
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('CloudAiService ensureDefault error: $e');
    }
  }

  static void _applySettings(Map<String, dynamic> incoming, {required bool synced}) {
    final merged = Map<String, dynamic>.from(_defaultSettings);
    for (final entry in incoming.entries) {
      if (entry.key == 'created_at' || entry.key == 'updated_at') continue;
      merged[entry.key] = entry.value;
    }
    _settings = merged;
    if (_currentKeyIndex >= geminiKeys.length) _currentKeyIndex = 0;

    statusNotifier.value = CloudAiStatus(
      enabled: enabled,
      activeModel: visionModel.isNotEmpty ? visionModel : textModel,
      provider: primaryProvider,
      keysCount: geminiKeys.length,
      hasFallback: fallbackKey.isNotEmpty,
      syncedFromCloud: synced,
    );
  }

  static Future<void> _saveCache(Map<String, dynamic> raw) async {
    try {
      final safeMap = <String, dynamic>{};
      for (final entry in raw.entries) {
        final v = entry.value;
        if (v is Timestamp) continue;
        if (v is String || v is num || v is bool || v is List || v is Map || v == null) {
          safeMap[entry.key] = v;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCacheKey, jsonEncode(safeMap));
    } catch (_) {}
  }

  /// توليد نص باستخدام التناوب الذكي بين مفاتيح Gemini ثم المزود الاحتياطي
  /// يدعم إرفاق ملف صوتي أو وسيط اختياري (mediaBytes + mediaMimeType)
  static Future<String> generateText(
    String prompt, {
    double temperature = 0.3,
    int maxTokens = 4096,
    bool jsonMode = false,
    Uint8List? mediaBytes,
    String? mediaMimeType,
  }) async {
    if (!enabled) {
      throw Exception('الذكاء الاصطناعي السحابي معطّل حالياً من الإدارة المركزية.');
    }

    final keys = geminiKeys;
    Object? lastError;
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      if (mediaBytes != null && mediaBytes.isNotEmpty)
        {
          'inlineData': {
            'mimeType': mediaMimeType ?? 'audio/mp4',
            'data': base64Encode(mediaBytes),
          }
        },
    ];

    // 1. تجربة جميع مفاتيح Gemini بالتناوب الصامت
    if (keys.isNotEmpty) {
      final startIdx = _currentKeyIndex % keys.length;
      for (int offset = 0; offset < keys.length; offset++) {
        final idx = (startIdx + offset) % keys.length;
        final key = keys[idx];
        try {
          final result = await _callGemini(
            apiKey: key,
            model: textModel.isNotEmpty ? textModel : 'gemini-2.5-flash',
            parts: parts,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
          _currentKeyIndex = idx;
          return result;
        } on _AiRetryableException catch (e) {
          lastError = e;
          _currentKeyIndex = (idx + 1) % keys.length;
          debugPrint('CloudAiService Gemini key #$idx rotated (${e.statusCode})');
          continue;
        } catch (e) {
          lastError = e;
          continue;
        }
      }
    }

    // 2. التحويل التلقائي إلى المزود الاحتياطي (Groq / OpenRouter / OpenAI-compatible)
    if (fallbackKey.isNotEmpty) {
      return _callOpenAiCompatible(
        prompt: prompt,
        imageBytes: null,
        mimeType: null,
        temperature: temperature,
        maxTokens: maxTokens,
        jsonMode: jsonMode,
      );
    }

    if (keys.isEmpty) {
      throw Exception(
        'الذكاء الاصطناعي السحابي بانتظار إضافة مفاتيح التشغيل في Firestore (system_config/ai_settings).',
      );
    }
    throw Exception('تعذر إتمام الطلب عبر الذكاء الاصطناعي حالياً: $lastError');
  }

  /// تحليل صورة (Vision) مع تناوب مفاتيح Gemini ثم المزود الاحتياطي
  static Future<String> generateFromVision({
    required String prompt,
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
    double temperature = 0.1,
    int maxTokens = 4096,
    bool jsonMode = true,
  }) async {
    if (!enabled) {
      throw Exception('الذكاء الاصطناعي السحابي معطّل حالياً من الإدارة المركزية.');
    }

    final b64Image = base64Encode(imageBytes);
    final keys = geminiKeys;
    Object? lastError;

    // 1. تجربة جميع مفاتيح Gemini بالتناوب الصامت
    if (keys.isNotEmpty) {
      final startIdx = _currentKeyIndex % keys.length;
      for (int offset = 0; offset < keys.length; offset++) {
        final idx = (startIdx + offset) % keys.length;
        final key = keys[idx];
        try {
          final result = await _callGemini(
            apiKey: key,
            model: visionModel.isNotEmpty ? visionModel : 'gemini-2.5-flash',
            parts: [
              {'text': prompt},
              {
                'inlineData': {
                  'mimeType': mimeType,
                  'data': b64Image,
                }
              }
            ],
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
          _currentKeyIndex = idx;
          return result;
        } on _AiRetryableException catch (e) {
          lastError = e;
          _currentKeyIndex = (idx + 1) % keys.length;
          debugPrint('CloudAiService Gemini Vision key #$idx rotated (${e.statusCode})');
          continue;
        } catch (e) {
          lastError = e;
          continue;
        }
      }
    }

    // 2. التحويل التلقائي إلى المزود الاحتياطي (Groq / OpenRouter)
    if (fallbackKey.isNotEmpty) {
      return _callOpenAiCompatible(
        prompt: prompt,
        imageBytes: imageBytes,
        mimeType: mimeType,
        temperature: temperature,
        maxTokens: maxTokens,
        jsonMode: jsonMode,
      );
    }

    if (keys.isEmpty) {
      throw Exception(
        'الذكاء الاصطناعي السحابي بانتظار إضافة مفاتيح التشغيل في Firestore (system_config/ai_settings).',
      );
    }
    throw Exception('تعذر تحليل الصورة عبر الذكاء الاصطناعي حالياً: $lastError');
  }

  static Future<String> _callGemini({
    required String apiKey,
    required String model,
    required List<Map<String, dynamic>> parts,
    required double temperature,
    required int maxTokens,
    required bool jsonMode,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );
    final generationConfig = <String, dynamic>{
      'temperature': temperature,
      'maxOutputTokens': maxTokens,
      if (jsonMode) 'responseMimeType': 'application/json',
    };
    final resp = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {'parts': parts}
            ],
            'generationConfig': generationConfig,
          }),
        )
        .timeout(const Duration(seconds: 60));

    if (resp.statusCode == 429 || resp.statusCode == 403 || resp.statusCode == 503 || resp.statusCode == 500) {
      throw _AiRetryableException(resp.statusCode, resp.body);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Gemini HTTP ${resp.statusCode}: ${resp.body}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final partsOut = candidates[0]?['content']?['parts'];
      if (partsOut is List && partsOut.isNotEmpty) {
        final txt = partsOut.map((p) => (p['text'] ?? '').toString()).join('\n').trim();
        if (txt.isNotEmpty) return txt;
      }
    }
    throw Exception('لم يُرجع الذكاء الاصطناعي أي نص.');
  }

  static Future<String> _callOpenAiCompatible({
    required String prompt,
    required Uint8List? imageBytes,
    required String? mimeType,
    required double temperature,
    required int maxTokens,
    required bool jsonMode,
  }) async {
    final endpoint = fallbackProvider == 'openrouter'
        ? 'https://openrouter.ai/api/v1/chat/completions'
        : 'https://api.groq.com/openai/v1/chat/completions';

    final dynamic userContent = imageBytes == null
        ? prompt
        : [
            {'type': 'text', 'text': prompt},
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:${mimeType ?? 'image/jpeg'};base64,${base64Encode(imageBytes)}',
              },
            },
          ];

    final body = <String, dynamic>{
      'model': fallbackModel.isNotEmpty ? fallbackModel : 'meta-llama/llama-4-scout-17b-16e-instruct',
      'messages': [
        {'role': 'user', 'content': userContent}
      ],
      'temperature': temperature,
      'max_tokens': maxTokens,
      if (jsonMode) 'response_format': {'type': 'json_object'},
    };

    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $fallbackKey',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 60));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Fallback ($fallbackProvider) HTTP ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = decoded['choices'];
    if (choices is List && choices.isNotEmpty) {
      final msg = choices[0]?['message']?['content'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString().trim();
      }
    }
    throw Exception('لم يُرجع المزود الاحتياطي أي رد.');
  }

  static void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}

class CloudAiStatus {
  final bool enabled;
  final String activeModel;
  final String provider;
  final int keysCount;
  final bool hasFallback;
  final bool syncedFromCloud;

  const CloudAiStatus({
    required this.enabled,
    required this.activeModel,
    required this.provider,
    required this.keysCount,
    required this.hasFallback,
    required this.syncedFromCloud,
  });
}

class _AiRetryableException implements Exception {
  final int statusCode;
  final String body;
  _AiRetryableException(this.statusCode, this.body);
  @override
  String toString() => 'HTTP $statusCode';
}
