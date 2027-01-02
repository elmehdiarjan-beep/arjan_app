import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// خدمة الذكاء الاصطناعي السحابي الموحدة (متطابقة مع arjan_idari_erp)
/// تدعم مفاتيح Gemini + Groq + OpenRouter + مفتاح المؤسسة الخاص + التناوب التلقائي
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
    'groq_keys': <String>[],
    'openrouter_keys': <String>[],
    'fallback_provider': 'groq',
    'fallback_key': '',
    'fallback_model': 'openai/gpt-oss-120b',
  };

  static Map<String, dynamic> _settings =
      Map<String, dynamic>.from(_defaultSettings);
  static String _customSchoolKey = '';
  static String _currentSchoolCode = '';
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _subscription;
  static bool _initialized = false;
  static final Map<String, DateTime> _cooldownUntil = {};

  static final ValueNotifier<CloudAiStatus> statusNotifier =
      ValueNotifier<CloudAiStatus>(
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
  static String get primaryProvider =>
      (_settings['primary_provider'] ?? 'gemini').toString().trim();
  static String get visionModel =>
      (_settings['vision_model'] ?? 'gemini-2.5-flash').toString().trim();
  static String get textModel =>
      (_settings['text_model'] ?? 'gemini-2.5-flash').toString().trim();
  static String get fallbackProvider =>
      (_settings['fallback_provider'] ?? 'groq')
          .toString()
          .trim()
          .toLowerCase();
  static String get fallbackKey =>
      (_settings['fallback_key'] ?? '').toString().trim();
  static String get fallbackModel =>
      (_settings['fallback_model'] ?? 'openai/gpt-oss-120b').toString().trim();

  static List<String> _list(String key) {
    final raw = _settings[key];
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return <String>[];
  }

  static List<String> get geminiKeys => _list('gemini_keys');
  static List<String> get groqKeys {
    final list = _list('groq_keys');
    if (fallbackProvider == 'groq' &&
        fallbackKey.isNotEmpty &&
        !list.contains(fallbackKey)) {
      list.add(fallbackKey);
    }
    return list;
  }

  static List<String> get openRouterKeys {
    final list = _list('openrouter_keys');
    if (fallbackProvider == 'openrouter' &&
        fallbackKey.isNotEmpty &&
        !list.contains(fallbackKey)) {
      list.add(fallbackKey);
    }
    return list;
  }

  static String _detectProvider(String key) {
    final k = key.trim();
    if (k.startsWith('gsk_')) return 'groq';
    if (k.startsWith('sk-or-')) return 'openrouter';
    return 'gemini';
  }

  static bool _isOnCooldown(String slot) {
    final until = _cooldownUntil[slot];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _cooldownUntil.remove(slot);
      return false;
    }
    return true;
  }

  static void _markCooldown(String slot, int seconds) {
    _cooldownUntil[slot] =
        DateTime.now().add(Duration(seconds: seconds < 10 ? 60 : seconds));
  }

  static void _notifyStatus({required bool synced}) {
    final total = geminiKeys.length +
        groqKeys.length +
        openRouterKeys.length +
        (_customSchoolKey.isNotEmpty ? 1 : 0);
    statusNotifier.value = CloudAiStatus(
      enabled: enabled,
      activeModel: textModel.isNotEmpty ? textModel : visionModel,
      provider: _customSchoolKey.isNotEmpty
          ? _detectProvider(_customSchoolKey)
          : primaryProvider,
      keysCount: total,
      hasFallback: groqKeys.isNotEmpty || openRouterKeys.isNotEmpty,
      syncedFromCloud: synced,
    );
  }

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      _currentSchoolCode =
          (prefs.getString('school_code') ?? '').trim().toUpperCase();
      if (_currentSchoolCode.isNotEmpty) {
        _customSchoolKey =
            (prefs.getString('custom_ai_key_$_currentSchoolCode') ?? '').trim();
      }
      final cachedJson = prefs.getString(_prefsCacheKey);
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map<String, dynamic>) {
          _applySettings(decoded, synced: false);
        }
      }
    } catch (_) {}

    if (_currentSchoolCode.isNotEmpty && _currentSchoolCode != 'XYZ') {
      unawaited(loadCustomSchoolKey(_currentSchoolCode));
    }

    try {
      final docRef =
          FirebaseFirestore.instance.collection(_docCollection).doc(_docId);
      _subscription?.cancel();
      _subscription = docRef.snapshots().listen(
        (snapshot) async {
          if (!snapshot.exists || snapshot.data() == null) return;
          final data = snapshot.data()!;
          _applySettings(data, synced: true);
          await _saveCache(data);
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  static Future<String> loadCustomSchoolKey(String schoolCode) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    if (cleanCode.isEmpty) return '';
    _currentSchoolCode = cleanCode;
    try {
      final prefs = await SharedPreferences.getInstance();
      final localKey =
          (prefs.getString('custom_ai_key_$cleanCode') ?? '').trim();
      if (localKey.isNotEmpty) {
        _customSchoolKey = localKey;
        _notifyStatus(synced: statusNotifier.value.syncedFromCloud);
      }
      if (cleanCode != 'XYZ') {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(cleanCode)
            .get()
            .timeout(const Duration(seconds: 5));
        if (doc.exists && doc.data() != null) {
          final cloudKey =
              (doc.data()!['custom_ai_key'] ?? '').toString().trim();
          if (cloudKey != _customSchoolKey) {
            _customSchoolKey = cloudKey;
            if (cloudKey.isEmpty) {
              await prefs.remove('custom_ai_key_$cleanCode');
            } else {
              await prefs.setString('custom_ai_key_$cleanCode', cloudKey);
            }
            _notifyStatus(synced: true);
          }
        }
      }
    } catch (_) {}
    return _customSchoolKey;
  }

  static Future<bool> refreshSync() async {
    try {
      if (_currentSchoolCode.isNotEmpty && _currentSchoolCode != 'XYZ') {
        await loadCustomSchoolKey(_currentSchoolCode);
      }
      final snap = await FirebaseFirestore.instance
          .collection(_docCollection)
          .doc(_docId)
          .get(const GetOptions(source: Source.server));
      if (!snap.exists || snap.data() == null) return false;
      _applySettings(snap.data()!, synced: true);
      await _saveCache(snap.data()!);
      return true;
    } catch (_) {
      return false;
    }
  }

  static void _applySettings(Map<String, dynamic> incoming,
      {required bool synced}) {
    final merged = Map<String, dynamic>.from(_defaultSettings);
    for (final entry in incoming.entries) {
      if (entry.key == 'created_at' || entry.key == 'updated_at') continue;
      merged[entry.key] = entry.value;
    }
    _settings = merged;
    _notifyStatus(synced: synced);
  }

  static Future<void> _saveCache(Map<String, dynamic> raw) async {
    try {
      final safe = <String, dynamic>{};
      for (final e in raw.entries) {
        final v = e.value;
        if (v is Timestamp) continue;
        if (v is String ||
            v is num ||
            v is bool ||
            v is List ||
            v is Map ||
            v == null) {
          safe[e.key] = v;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCacheKey, jsonEncode(safe));
    } catch (_) {}
  }

  static Future<String> generateText(
    String prompt, {
    double temperature = 0.35,
    int maxTokens = 4096,
    bool jsonMode = false,
  }) async {
    if (!enabled) {
      throw Exception('الذكاء الاصطناعي السحابي معطّل حالياً.');
    }
    final parts = [
      {'text': prompt}
    ];
    Object? lastErr;

    if (_customSchoolKey.isNotEmpty) {
      final p = _detectProvider(_customSchoolKey);
      if (p == 'gemini') {
        for (final m in {
          textModel.isNotEmpty ? textModel : 'gemini-2.5-flash',
          'gemini-2.5-flash-lite'
        }) {
          final slot = 'custom:gemini:$m';
          if (_isOnCooldown(slot)) continue;
          try {
            return await _callGemini(
              apiKey: _customSchoolKey,
              model: m,
              parts: parts,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
          } on _AiRetryableException catch (e) {
            lastErr = e;
            _markCooldown(slot, 60);
          } catch (e) {
            lastErr = e;
          }
        }
      } else {
        final endpoint = p == 'openrouter'
            ? 'https://openrouter.ai/api/v1/chat/completions'
            : 'https://api.groq.com/openai/v1/chat/completions';
        final model = p == 'openrouter'
            ? 'meta-llama/llama-3.3-70b-instruct:free'
            : 'openai/gpt-oss-120b';
        try {
          return await _callOpenAiCompatible(
            endpoint: endpoint,
            apiKey: _customSchoolKey,
            model: model,
            prompt: prompt,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
        } catch (e) {
          lastErr = e;
        }
      }
    }

    for (final m in {
      textModel.isNotEmpty ? textModel : 'gemini-2.5-flash',
      'gemini-2.5-flash-lite'
    }) {
      for (final key in geminiKeys) {
        final slot = 'gemini:$key:$m';
        if (_isOnCooldown(slot)) continue;
        try {
          return await _callGemini(
            apiKey: key,
            model: m,
            parts: parts,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
        } on _AiRetryableException catch (e) {
          lastErr = e;
          _markCooldown(slot, 90);
        } catch (e) {
          lastErr = e;
        }
      }
    }

    for (final key in groqKeys) {
      for (final m in const ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b']) {
        final slot = 'groq:$key:$m';
        if (_isOnCooldown(slot)) continue;
        try {
          return await _callOpenAiCompatible(
            endpoint: 'https://api.groq.com/openai/v1/chat/completions',
            apiKey: key,
            model: m,
            prompt: prompt,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
        } on _AiRetryableException catch (e) {
          lastErr = e;
          _markCooldown(slot, 90);
        } catch (e) {
          lastErr = e;
        }
      }
    }

    for (final key in openRouterKeys) {
      final slot = 'or:$key';
      if (_isOnCooldown(slot)) continue;
      try {
        return await _callOpenAiCompatible(
          endpoint: 'https://openrouter.ai/api/v1/chat/completions',
          apiKey: key,
          model: fallbackProvider == 'openrouter' && fallbackModel.isNotEmpty
              ? fallbackModel
              : 'meta-llama/llama-3.3-70b-instruct:free',
          prompt: prompt,
          temperature: temperature,
          maxTokens: maxTokens,
          jsonMode: jsonMode,
        );
      } on _AiRetryableException catch (e) {
        lastErr = e;
        _markCooldown(slot, 90);
      } catch (e) {
        lastErr = e;
      }
    }

    if (geminiKeys.isEmpty &&
        groqKeys.isEmpty &&
        openRouterKeys.isEmpty &&
        _customSchoolKey.isEmpty) {
      throw Exception('NO_CLOUD_AI_KEYS');
    }
    throw Exception('تعذر إتمام الطلب عبر الذكاء الاصطناعي حالياً: $lastErr');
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
    final resp = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {'parts': parts}
            ],
            'generationConfig': {
              'temperature': temperature,
              'maxOutputTokens': maxTokens,
              if (jsonMode) 'responseMimeType': 'application/json',
            },
          }),
        )
        .timeout(const Duration(seconds: 45));

    if (resp.statusCode == 404 && model != 'gemini-2.0-flash') {
      return _callGemini(
        apiKey: apiKey,
        model: 'gemini-2.0-flash',
        parts: parts,
        temperature: temperature,
        maxTokens: maxTokens,
        jsonMode: jsonMode,
      );
    }
    if (resp.statusCode == 429 ||
        resp.statusCode == 403 ||
        resp.statusCode == 503 ||
        resp.statusCode == 500) {
      throw _AiRetryableException(resp.statusCode);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Gemini HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final cands = decoded['candidates'];
    if (cands is List && cands.isNotEmpty) {
      final outParts = cands[0]?['content']?['parts'];
      if (outParts is List && outParts.isNotEmpty) {
        final txt =
            outParts.map((p) => (p['text'] ?? '').toString()).join('\n').trim();
        if (txt.isNotEmpty) return txt;
      }
    }
    throw Exception('لم يُرجع الذكاء الاصطناعي أي نص.');
  }

  static Future<String> _callOpenAiCompatible({
    required String endpoint,
    required String apiKey,
    required String model,
    required String prompt,
    required double temperature,
    required int maxTokens,
    required bool jsonMode,
  }) async {
    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': model,
            'messages': [
              {'role': 'user', 'content': prompt}
            ],
            'temperature': temperature,
            'max_tokens': maxTokens,
            if (jsonMode) 'response_format': {'type': 'json_object'},
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (resp.statusCode == 429 ||
        resp.statusCode == 403 ||
        resp.statusCode == 503 ||
        resp.statusCode == 500) {
      throw _AiRetryableException(resp.statusCode);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Fallback HTTP ${resp.statusCode}');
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

  bool get isReady => enabled && (keysCount > 0 || hasFallback);
}

class _AiRetryableException implements Exception {
  final int statusCode;
  _AiRetryableException(this.statusCode);
  @override
  String toString() => 'HTTP $statusCode';
}
