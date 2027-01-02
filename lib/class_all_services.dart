part of 'main.dart';

// --- cloud_ai_service.dart ---
class CloudAiService {
  CloudAiService._();

  static const String _docCollection = 'system_config';
  static const String _docId = 'ai_settings';
  static const String _robotMemoryDocId = 'robot_global_memory';
  static const String _prefsCacheKey = 'arjan_cloud_ai_settings_cache_v1';
  static const String _robotGlobalCacheKey =
      'arjan_robot_global_memory_cache_v1';
  static const String _robotSessionCacheKey =
      'arjan_robot_session_history_v1';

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
  static int _currentKeyIndex = 0;

  /// تخزين أوقات التبريد لكل مفتاح/نموذج عند انتهاء الحصة (429 / 403)
  static final Map<String, DateTime> _cooldownUntil = {};

  /// إشعار الواجهات بحالة الاتصال والنموذج النشط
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
      (_settings['fallback_model'] ?? 'openai/gpt-oss-120b')
          .toString()
          .trim();
  static String get customSchoolKey => _customSchoolKey;

  static List<String> _extractStringList(String key) {
    final raw = _settings[key];
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return <String>[];
  }

  static List<String> get geminiKeys => _extractStringList('gemini_keys');
  static List<String> get groqKeys {
    final list = _extractStringList('groq_keys');
    if (fallbackProvider == 'groq' &&
        fallbackKey.isNotEmpty &&
        !list.contains(fallbackKey)) {
      list.add(fallbackKey);
    }
    return list;
  }

  static List<String> get openRouterKeys {
    final list = _extractStringList('openrouter_keys');
    if (fallbackProvider == 'openrouter' &&
        fallbackKey.isNotEmpty &&
        !list.contains(fallbackKey)) {
      list.add(fallbackKey);
    }
    return list;
  }

  static String detectProviderFromKey(String key) {
    final k = key.trim();
    if (k.startsWith('gsk_')) return 'groq';
    if (k.startsWith('sk-or-')) return 'openrouter';
    if (k.startsWith('AIza')) return 'gemini';
    return 'gemini';
  }

  static bool _isOnCooldown(String slotId) {
    final until = _cooldownUntil[slotId];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _cooldownUntil.remove(slotId);
      return false;
    }
    return true;
  }

  static void _markCooldown(String slotId, int seconds) {
    final safeSecs = seconds < 10 ? 60 : seconds;
    _cooldownUntil[slotId] = DateTime.now().add(Duration(seconds: safeSecs));
  }

  static void _notifyStatus({required bool synced}) {
    final totalKeys = geminiKeys.length +
        groqKeys.length +
        openRouterKeys.length +
        (_customSchoolKey.isNotEmpty ? 1 : 0);
    statusNotifier.value = CloudAiStatus(
      enabled: enabled,
      activeModel: visionModel.isNotEmpty ? visionModel : textModel,
      provider: _customSchoolKey.isNotEmpty
          ? detectProviderFromKey(_customSchoolKey)
          : primaryProvider,
      keysCount: totalKeys,
      hasFallback: groqKeys.isNotEmpty ||
          openRouterKeys.isNotEmpty ||
          fallbackKey.isNotEmpty,
      syncedFromCloud: synced,
    );
  }

  /// يُستدعى مباشرة بعد Firebase.initializeApp()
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
    } catch (e) {
      debugPrint('CloudAiService cache read error: $e');
    }

    if (_currentSchoolCode.isNotEmpty && _currentSchoolCode != 'XYZ') {
      unawaited(loadCustomSchoolKey(_currentSchoolCode));
      unawaited(TeacherAbsenceInboundSync.startListening(_currentSchoolCode));
    }

    try {
      final docRef =
      FirebaseFirestore.instance.collection(_docCollection).doc(_docId);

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
          final cloudKey = (doc.data()!['custom_ai_key'] ?? '').toString().trim();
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

  static Future<void> setCustomSchoolKey(
      String schoolCode, String newKey) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    final trimmedKey = newKey.trim();
    _currentSchoolCode = cleanCode;
    _customSchoolKey = trimmedKey;
    _notifyStatus(synced: statusNotifier.value.syncedFromCloud);

    try {
      final prefs = await SharedPreferences.getInstance();
      if (trimmedKey.isEmpty) {
        await prefs.remove('custom_ai_key_$cleanCode');
      } else {
        await prefs.setString('custom_ai_key_$cleanCode', trimmedKey);
      }
    } catch (_) {}

    if (cleanCode.isNotEmpty && cleanCode != 'XYZ') {
      await FirebaseFirestore.instance
          .collection('schools')
          .doc(cleanCode)
          .set({
        'custom_ai_key': trimmedKey,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 6));
    }
  }

  /// تحديث فوري يدوي للمزامنة مع السحابة
  static Future<bool> refreshSync() async {
    try {
      if (_currentSchoolCode.isNotEmpty && _currentSchoolCode != 'XYZ') {
        await loadCustomSchoolKey(_currentSchoolCode);
      }
      final docRef =
      FirebaseFirestore.instance.collection(_docCollection).doc(_docId);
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

  static void _applySettings(Map<String, dynamic> incoming,
      {required bool synced}) {
    final merged = Map<String, dynamic>.from(_defaultSettings);
    for (final entry in incoming.entries) {
      if (entry.key == 'created_at' || entry.key == 'updated_at') continue;
      merged[entry.key] = entry.value;
    }
    _settings = merged;
    if (_currentKeyIndex >= geminiKeys.length) _currentKeyIndex = 0;
    _notifyStatus(synced: synced);
  }

  static Future<void> _saveCache(Map<String, dynamic> raw) async {
    try {
      final safeMap = <String, dynamic>{};
      for (final entry in raw.entries) {
        final v = entry.value;
        if (v is Timestamp) continue;
        if (v is String ||
            v is num ||
            v is bool ||
            v is List ||
            v is Map ||
            v == null) {
          safeMap[entry.key] = v;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCacheKey, jsonEncode(safeMap));
    } catch (_) {}
  }

  // ==================== ذاكرة الروبو التراكمية العامة ====================
  static Future<List<Map<String, String>>> loadGlobalRobotMemory() async {
    List<Map<String, String>> result = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_robotGlobalCacheKey);
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is List) {
          result = decoded
              .whereType<Map>()
              .map((e) => {
            'q': (e['q'] ?? '').toString(),
            'a': (e['a'] ?? '').toString(),
          })
              .where((e) => e['q']!.isNotEmpty && e['a']!.isNotEmpty)
              .take(50)
              .toList();
        }
      }
    } catch (_) {}

    try {
      final doc = await FirebaseFirestore.instance
          .collection(_docCollection)
          .doc(_robotMemoryDocId)
          .get()
          .timeout(const Duration(seconds: 5));
      if (doc.exists && doc.data()?['learned_qa'] is List) {
        final cloudList = (doc.data()!['learned_qa'] as List)
            .whereType<Map>()
            .map((e) => {
          'q': (e['q'] ?? '').toString(),
          'a': (e['a'] ?? '').toString(),
        })
            .where((e) => e['q']!.isNotEmpty && e['a']!.isNotEmpty)
            .take(50)
            .toList();
        result = cloudList;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_robotGlobalCacheKey, jsonEncode(result));
      }
    } catch (_) {}
    return result;
  }

  static String _sanitizeForGlobalMemory(
      String input, {
        String schoolName = '',
        String adminName = '',
      }) {
    var s = input.trim();
    if (schoolName.trim().length >= 3) {
      s = s.replaceAll(schoolName.trim(), 'المؤسسة');
    }
    if (adminName.trim().length >= 3) {
      s = s.replaceAll(adminName.trim(), 'المسؤول');
    }
    s = s.replaceAll(
        RegExp(r'(?:\+?212|00212|0)\s*[567](?:[\s\-.]?\d){8}'), '[رقم_هاتف]');
    s = s.replaceAll(RegExp(r'\b\d{8,}\b'), '[رقم]');
    s = s.replaceAll(RegExp(r'\b[A-Za-z]\d{7,11}\b'), '[رمز_مسار]');
    s = s.replaceAll(
      RegExp(r'(?:التلميذ|التلميذة|الأستاذ|الأستاذة|الولي)\s+[\u0600-\u06FF]+(?:\s+[\u0600-\u06FF]+)?'),
      'المعني بالأمر',
    );
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _isGeneralAppQuestion(String q) {
    final l = q.toLowerCase();
    const appKeywords = [
      'كيف',
      'كيفاش',
      'شنو',
      'ما هو',
      'ما هي',
      'استيراد',
      'تصدير',
      'مسار',
      'أولياء',
      'اولياء',
      'تلاميذ',
      'أساتذة',
      'اساتذة',
      'استعمال الزمن',
      'fet',
      'edge',
      '9222',
      'غياب',
      'وثيقة',
      'وثائق',
      'ترويسة',
      'شعار',
      'مظهر',
      'تقرير',
      'نقط',
      'دفتر التنقيط',
      'حركية',
      'موقوف',
      'واتساب',
      'sms',
      'csv',
      'xlsx',
      'pdf',
      'بوابة',
      'مفتاح',
    ];
    return appKeywords.any((k) => l.contains(k));
  }

  static Future<void> saveToGlobalRobotMemory(
      String rawQuestion,
      String rawAnswer, {
        String schoolName = '',
        String adminName = '',
      }) async {
    if (rawQuestion.trim().length < 6 || rawAnswer.trim().length < 15) return;
    if (!_isGeneralAppQuestion(rawQuestion)) return;

    final cleanQ = _sanitizeForGlobalMemory(rawQuestion,
        schoolName: schoolName, adminName: adminName);
    var cleanA = _sanitizeForGlobalMemory(rawAnswer,
        schoolName: schoolName, adminName: adminName);
    if (cleanA.length > 550) cleanA = '${cleanA.substring(0, 547)}...';
    if (cleanQ.isEmpty || cleanA.isEmpty) return;

    try {
      final list = await loadGlobalRobotMemory();
      list.removeWhere((e) =>
      (e['q'] ?? '').trim().toLowerCase() == cleanQ.toLowerCase());
      list.insert(0, {'q': cleanQ, 'a': cleanA});
      final trimmed = list.take(50).toList();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_robotGlobalCacheKey, jsonEncode(trimmed));

      await FirebaseFirestore.instance
          .collection(_docCollection)
          .doc(_robotMemoryDocId)
          .set({
        'learned_qa': trimmed,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  // ==================== ذاكرة الجلسة المحلية (آخر 10 رسائل) ====================
  static Future<List<Map<String, String>>> loadRobotSessionHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_robotSessionCacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final items = decoded
              .whereType<Map>()
              .map((e) => {
            'role': (e['role'] ?? 'bot').toString(),
            'text': (e['text'] ?? '').toString(),
          })
              .where((e) => e['text']!.isNotEmpty)
              .toList();
          if (items.length > 10) {
            return items.sublist(items.length - 10);
          }
          return items;
        }
      }
    } catch (_) {}
    return <Map<String, String>>[];
  }

  static Future<void> saveRobotSessionHistory(
      List<Map<String, String>> messages) async {
    try {
      final toSave = messages.length > 10
          ? messages.sublist(messages.length - 10)
          : messages;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_robotSessionCacheKey, jsonEncode(toSave));
    } catch (_) {}
  }

  static Future<void> clearRobotSessionHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_robotSessionCacheKey);
    } catch (_) {}
  }

  // ==================== السياق الشامل وحالة البيانات الحية ====================
  static String getLiveMissingFilesSummary() {
    final missing = <String>[];
    final loaded = <String>[];
    if (globalStudentsData.isEmpty) {
      missing.add('ملف التلاميذ (ListEleve_*.xlsx)');
    } else {
      loaded.add('التلاميذ (${globalStudentsData.length})');
    }
    if (globalTuteursDb.isEmpty) {
      missing.add('ملف أولياء الأمور (CSV UTF-8 عبر Power Query)');
    } else {
      loaded.add('أولياء الأمور (${globalTuteursDb.length})');
    }
    if (globalTimetableRows.isEmpty) {
      missing.add('ملف استعمال الزمن (FET CSV)');
    } else {
      loaded.add('استعمال الزمن (${globalTimetableRows.length} حصة)');
    }
    if (globalProfsRows.isEmpty) {
      missing.add('ملف الأطر والأساتذة (هواتف الأساتذة والإدارة)');
    } else {
      loaded.add('الأطر (${globalProfsRows.length})');
    }
    if (globalNotesRows.isEmpty) {
      missing.add('نقط المراقبة المستمرة (CSV حسب المسالك)');
    } else {
      loaded.add('النقط (${globalNotesRows.length} سجل)');
    }
    if (globalMonthlyAbsenceRows.isEmpty) {
      missing.add('الغياب الشهري التراكمي (اختياري)');
    } else {
      loaded.add('الغياب الشهري (${globalMonthlyAbsenceRows.length} سجل)');
    }

    final sb = StringBuffer();
    if (loaded.isNotEmpty) sb.writeln('✅ الملفات المستوردة حالياً: ${loaded.join('، ')}.');
    if (missing.isEmpty) {
      sb.writeln('🎉 جميع الملفات الأساسية مستوردة وجاهزة!');
    } else {
      sb.writeln('⚠️ الملفات الناقصة حالياً: ${missing.join('، ')}.');
    }
    return sb.toString().trim();
  }

  static String buildRobotSystemPrompt({
    required String schoolName,
    required String schoolCode,
    required List<Map<String, String>> learnedQa,
  }) {
    final learnedSection = learnedQa.isEmpty
        ? ''
        : '\n\n📚 خبرات مكتسبة من أسئلة المستعملين السابقة:\n${learnedQa.take(25).map((e) => '- س: ${e['q']}\n  ج: ${e['a']}').join('\n')}';

    return '''
أنت "مساعد أرجان الذكي" (روبوت تلميذ ودود) المدمج داخل تطبيق التدبير الإداري (Arjan Admin ERP - v${GitHubInAppUpdater.currentVersion}) الخاص بالإدارة التربوية بالمغرب.
أجب دائماً باللغة العربية الواضحة أو الدارجة المغربية المهنية المبسطة إذا سُئلت بها، وبخطوات عملية مختصرة وواضحة.

خريطة البوابات ووظائف التطبيق:
1. لوحة القيادة: تضم 8 بوابات (مركز الاستيراد، إدارة التلاميذ والأولياء، بوابة الأساتذة، استعمال الزمن، بوابة الغياب، مولد الوثائق، الإحصاءات المتكاملة، الإعدادات).
2. مركز الاستيراد والبيانات:
   - ملف الأولياء: ملف CSV UTF-8 مستخرج من دمج أوراق Tuteur من ملفات مسار عبر Excel Power Query (يستخرج العمود H لـ CIN وأرقام الوصي والأب والأم)، وفيه زر "تعديل سريع لأرقام التلميذ" و"إصلاح الأرقام الخاطئة" (يحفظ التعديل تلقائياً في لائحة "معلقة بمسار").
   - ملف التلاميذ: ملف مسار ListEleve_*.xlsx + خيار استيراد الوافدين (ListEleveRecus) والمغادرين (ListElevePartant) المرتبطة بحركية التلاميذ.
   - الأقنان السرية: قن التلميذ (CSV) وقن الولي (Excel).
   - ملف الأطر: تصدير قالب جاهز (liste_cadres.xlsx) انطلاقاً من استعمال الزمن وتعبئة أرقام الأساتذة وأطر الإدارة ثم استيراده.
   - استعمال الزمن: ملف CSV المُصدّر من برنامج FET (الأعمدة: Subject, Teachers, Students Sets, Day, Hour, Room).
   - نقط المراقبة المستمرة: ملفات CSV حسب المستوى والمسلك، ونماذج أوراق التنقيط حسب شعبة الآداب وشعبة العلوم.
   - أجندة الفروض والعطل 077-26، الغياب الشهري التراكمي من مسار، وبوابة المواظبة والسلوك (نقطة /20 وتوقيت كل تعديل).
   - تنبيه: ملفات .xls القديمة (97-2003) يجب حفظها بصيغة .xlsx من Excel قبل الاستيراد.
3. إدارة التلاميذ والأولياء: البحث بالاسم/القسم/مسار/الهاتف، التحديد المتعدد، SMS/واتساب فردي وجماعي وتتابعي، الغياب اليومي، إشعار النقط، لائحة "معلقة بمسار"، البطاقة التربوية الشاملة (PDF + زيارات الولي + ملاحظات الأساتذة من تفاصيل الرد)، والأرشيف.
4. بوابة الأساتذة: تتبع مسك النقط (الفرض 1 و2 + تذكير جماعي)، الموجهون للإدارة، الحالة الصحية، تواصل الأولياء والأساتذة، الحالات الانضباطية، ورخص الأساتذة.
5. بوابة استعمال الزمن: جداول التلاميذ والأقسام والأساتذة (PNG / PDF / SMS)، أساتذة القسم، القاعات الشاغرة وتوافق الدعم، الرادار الآن، وأجندة المواعيد والامتحانات والعطل 077-26.
6. مولد الوثائق المدرسية: التقرير الذكي (AI)، اللائحة، التقارير السلوكية والجماعية، دفتر التنقيط، مسك النقط الذكي، محضر الدعم والتعويض، حركية التلاميذ، مطبوع التطبيب ونقل المستشفى، الإشعارات والالتزامات، قصاصات القن السري، وأوراق الغياب الأسبوعية (عامة 8 حصص / مخصصة حسب استعمال الزمن، مع خانة "موقوف للتسوية").
7. بوابة الغياب: الإدخال السريع برقم الترتيب أو الاسم ثم زر Space، إرسال SMS جماعي، سكان الورقة الأسبوعية بالذكاء الاصطناعي (دمج غير إتلافي)، والتعبئة التلقائية في مسار عبر Microsoft Edge على Windows (تشغيل Edge بالخيار --remote-debugging-port=9222).
8. الإحصاءات المتكاملة: رسوم بيانية لنسبة النجاح ومقارنة الفرض 1 و2 ولائحة المهددين بالانقطاع وتصدير Excel/PDF.
9. الإعدادات: صانع ترويسة الوزارة 600 DPI، رفع الشعارات، إدارة الأعضاء والأجهزة، الرقم السري للمسح، مفتاح الذكاء الاصطناعي الاختياري للمؤسسة، والوضع الليلي/الفاتح.
10. المواعيد الإدارية الذكية: زر «المواعيد الإدارية» بجانب الغياب اليومي وإشعار النقط في بوابة التلاميذ والأولياء، بقفل لحظي للفترات (RunTransaction) وإعدادات مرنة لأوقات الاستقبال.

قواعد خاصة ذكية:
- إذا سأل الإداري عن مواعيد اليوم أو استقبال الأولياء أو طلب فتح المواعيد، أضف في نهاية ردك الوسم: [[NAVIGATE:appointments]]
- إذا أبلغ المستعمل عن خطأ تقني أو عطل أو اقترح ميزة جديدة للتطبيق، أضف في نهاية ردك الوسم: [[FEEDBACK:bug|ملخص]] أو [[FEEDBACK:feature|ملخص]] وأخبره أن طلبه تم إرساله تلقائياً لفريق التطوير.

حالة ملفات المؤسسة الحالية ($schoolName - $schoolCode):
${getLiveMissingFilesSummary()}$learnedSection
''';
  }

  static String offlineAssistantAnswer(String question,
      {String schoolName = ''}) {
    final q = question.toLowerCase();
    if (q.contains('ناقص') || q.contains('ملفات') || q.contains('حالة')) {
      return '📊 فحص الملفات الحالية لمؤسسة ${schoolName.isNotEmpty ? schoolName : 'المؤسسة'}:\n\n'
          '${getLiveMissingFilesSummary()}\n\n'
          '💡 لاستيراد أي ملف ناقص، افتح «مركز الاستيراد والبيانات» من لوحة القيادة.';
    }
    if (q.contains('اولياء') ||
        q.contains('أولياء') ||
        q.contains('power query') ||
        q.contains('دمج') ||
        q.contains('csv')) {
      return '📌 طريقة استخراج ودمج ملف الأولياء من مسار:\n'
          '1. صدّر ملفات التلاميذ للأقسام من مسار وضعها في مجلد واحد.\n'
          '2. افتح Excel ← Données ← Obtenir des données ← À partir d\'un fichier ← Dossier ثم اختر ورقة Tuteur واضغط Combiner et charger.\n'
          '3. احفظ الملف بصيغة: CSV UTF-8 (*.csv) لدعم العربية.\n'
          '4. في التطبيق: «مركز الاستيراد» ← الزر الأصفر «ملف الأولياء» ← «استيراد / تحيين ملف جديد».';
    }
    if (q.contains('edge') ||
        q.contains('مسار') ||
        q.contains('تعبئة') ||
        q.contains('9222') ||
        q.contains('نربط')) {
      return '🚀 ربط مسار بمتصفح Edge للتعبئة التلقائية (Windows):\n'
          '1. أنشئ اختصاراً لمتصفح Edge وأضف في نهايته:\n'
          '--remote-debugging-port=9222 --user-data-dir="C:\\EdgeMassarDebug"\n'
          '2. افتح مسار من هذا الاختصار، سجّل الدخول، وافتح صفحة الغياب اليومي للقسم والتاريخ.\n'
          '3. في «بوابة الغياب» سجّل المتغيبين بسرعة بزر Space ثم اضغط 🚀 «تعبئة في مسار (Edge)».\n'
          '4. يلوّن السكربت الصفوف بالأخضر لمراجعتها ثم الضغط على حفظ يدوياً.';
    }
    if (q.contains('تلاميذ') ||
        q.contains('وافد') ||
        q.contains('مغادر') ||
        q.contains('حركية')) {
      return '🎓 ملفات التلاميذ وحركيتهم:\n'
          '• الأساسي: استورد ملف مسار ListEleve_*.xlsx من الزر الأخضر «ملف التلاميذ».\n'
          '• الوافدون (ListEleveRecus) والمغادرون (ListElevePartant): تُرفع من نفس الزر أو من مجلد «حركية التلاميذ» لطباعة طلبات وإرساليات الملفات المدرسية.';
    }
    if (q.contains('استعمال الزمن') || q.contains('fet')) {
      return '📅 استيراد استعمال الزمن:\n'
          '• صدّر جدول الحصص من برنامج FET بصيغة CSV بالأعمدة:\n'
          'Subject, Teachers, Students Sets, Day, Hour, Room\n'
          '• استورده من «مركز الاستيراد» ← «استعمال الزمن»، وسيرتبط تلقائياً بالأساتذة والغياب والوثائق.';
    }
    if (q.contains('شعار') || q.contains('ترويسة') || q.contains('لوغو')) {
      return '🏛️ تصميم ترويسة الوزارة:\n'
          'في «الإعدادات» اضغط على «صانع ترويسة الوزارة الاحترافي» لتحديد الأكاديمية والمديرية واسم المؤسسة وتوليد ترويسة 600 DPI بالعربية وتيفيناغ واعتمادها مباشرة في السحابة.';
    }
    if (q.contains('xls') || q.contains('خطأ') || q.contains('قراءة')) {
      return '⚠️ حل مشكلة ملفات .xls القديمة:\n'
          'افتح الملف في Microsoft Excel ثم احفظه بصيغة Excel Workbook (.xlsx) وأعد استيراده داخل التطبيق.';
    }
    return '🤖 أنا مساعد أرجان الذكي!\n'
        '${getLiveMissingFilesSummary()}\n\n'
        'اسألني عن: استخراج ملف الأولياء، ربط مسار بـ Edge، أوراق الغياب الأسبوعية، دفتر التنقيط، أو أي بوابة أخرى.';
  }

  /// سلسلة التبديل التلقائي: المفتاح الخاص -> Gemini -> Groq -> OpenRouter
  static Future<String> generateText(
      String prompt, {
        double temperature = 0.3,
        int maxTokens = 4096,
        bool jsonMode = false,
        Uint8List? mediaBytes,
        String? mediaMimeType,
      }) async {
    if (!enabled) {
      throw Exception(
          'الذكاء الاصطناعي السحابي معطّل حالياً من الإدارة المركزية.');
    }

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
    final hasMedia = mediaBytes != null && mediaBytes.isNotEmpty;
    Object? lastError;

    // 0. الأولوية القصوى: مفتاح المؤسسة الخاص إذا تم إدخاله
    if (_customSchoolKey.isNotEmpty) {
      final customProv = detectProviderFromKey(_customSchoolKey);
      if (customProv == 'gemini') {
        for (final m in {
          textModel.isNotEmpty ? textModel : 'gemini-2.5-flash',
          'gemini-2.5-flash-lite',
        }) {
          final slot = 'custom:gemini:$_customSchoolKey:$m';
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
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
          } catch (e) {
            lastError = e;
          }
        }
      } else if (customProv == 'groq' && !hasMedia) {
        for (final m in const ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b']) {
          final slot = 'custom:groq:$_customSchoolKey:$m';
          if (_isOnCooldown(slot)) continue;
          try {
            return await _callOpenAiCompatible(
              endpoint: 'https://api.groq.com/openai/v1/chat/completions',
              apiKey: _customSchoolKey,
              model: m,
              prompt: prompt,
              imageBytes: null,
              mimeType: null,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
          } catch (e) {
            lastError = e;
          }
        }
      } else if (customProv == 'openrouter' && !hasMedia) {
        final slot = 'custom:openrouter:$_customSchoolKey:openrouter/free';
        if (!_isOnCooldown(slot)) {
          try {
            return await _callOpenAiCompatible(
              endpoint: 'https://openrouter.ai/api/v1/chat/completions',
              apiKey: _customSchoolKey,
              model: 'openrouter/free',
              prompt: prompt,
              imageBytes: null,
              mimeType: null,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
          } catch (e) {
            lastError = e;
          }
        }
      }
    }

    // 1. المستوى الأول: Google Gemini (gemini-2.5-flash ثم gemini-2.5-flash-lite)
    final gKeys = geminiKeys;
    if (gKeys.isNotEmpty) {
      final geminiModels = <String>{
        textModel.isNotEmpty ? textModel : 'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
      }.toList();
      final startIdx = _currentKeyIndex % gKeys.length;
      for (final m in geminiModels) {
        for (int offset = 0; offset < gKeys.length; offset++) {
          final idx = (startIdx + offset) % gKeys.length;
          final key = gKeys[idx];
          final slot = 'gemini:$key:$m';
          if (_isOnCooldown(slot)) continue;
          try {
            final res = await _callGemini(
              apiKey: key,
              model: m,
              parts: parts,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
            _currentKeyIndex = idx;
            return res;
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
            _currentKeyIndex = (idx + 1) % gKeys.length;
          } catch (e) {
            lastError = e;
          }
        }
      }
    }

    // 2. المستوى الثاني: Groq (openai/gpt-oss-120b ثم qwen/qwen3.8-27b)
    if (!hasMedia) {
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
              imageBytes: null,
              mimeType: null,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
          } catch (e) {
            lastError = e;
          }
        }
      }

      // 3. المستوى الثالث: OpenRouter (openrouter/free)
      for (final key in openRouterKeys) {
        final slot = 'openrouter:$key:openrouter/free';
        if (_isOnCooldown(slot)) continue;
        try {
          return await _callOpenAiCompatible(
            endpoint: 'https://openrouter.ai/api/v1/chat/completions',
            apiKey: key,
            model: 'openrouter/free',
            prompt: prompt,
            imageBytes: null,
            mimeType: null,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: jsonMode,
          );
        } on _AiRetryableException catch (e) {
          lastError = e;
          _markCooldown(slot, e.retryAfterSeconds);
        } catch (e) {
          lastError = e;
        }
      }
    }

    if (gKeys.isEmpty &&
        groqKeys.isEmpty &&
        openRouterKeys.isEmpty &&
        _customSchoolKey.isEmpty) {
      throw Exception('NO_CLOUD_AI_KEYS');
    }
    throw Exception('تعذر إتمام الطلب عبر الذكاء الاصطناعي حالياً: $lastError');
  }

  /// تحليل صورة (Vision) مع التبديل التلقائي بين المفاتيح والمنصات
  static Future<String> generateFromVision({
    required String prompt,
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
    double temperature = 0.1,
    int maxTokens = 4096,
    bool jsonMode = true,
  }) async {
    if (!enabled) {
      throw Exception(
          'الذكاء الاصطناعي السحابي معطّل حالياً من الإدارة المركزية.');
    }

    final b64Image = base64Encode(imageBytes);
    final visionParts = [
      {'text': prompt},
      {
        'inlineData': {
          'mimeType': mimeType,
          'data': b64Image,
        }
      }
    ];
    Object? lastError;

    // 0. مفتاح المؤسسة الخاص
    if (_customSchoolKey.isNotEmpty) {
      final p = detectProviderFromKey(_customSchoolKey);
      if (p == 'gemini') {
        for (final m in {
          visionModel.isNotEmpty ? visionModel : 'gemini-2.5-flash',
          'gemini-2.5-flash-lite',
        }) {
          final slot = 'custom:vision:gemini:$_customSchoolKey:$m';
          if (_isOnCooldown(slot)) continue;
          try {
            return await _callGemini(
              apiKey: _customSchoolKey,
              model: m,
              parts: visionParts,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
          } catch (e) {
            lastError = e;
          }
        }
      }
    }

    // 1. Gemini Vision
    final gKeys = geminiKeys;
    if (gKeys.isNotEmpty) {
      final geminiModels = <String>{
        visionModel.isNotEmpty ? visionModel : 'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
      }.toList();
      final startIdx = _currentKeyIndex % gKeys.length;
      for (final m in geminiModels) {
        for (int offset = 0; offset < gKeys.length; offset++) {
          final idx = (startIdx + offset) % gKeys.length;
          final key = gKeys[idx];
          final slot = 'vision:gemini:$key:$m';
          if (_isOnCooldown(slot)) continue;
          try {
            final res = await _callGemini(
              apiKey: key,
              model: m,
              parts: visionParts,
              temperature: temperature,
              maxTokens: maxTokens,
              jsonMode: jsonMode,
            );
            _currentKeyIndex = idx;
            return res;
          } on _AiRetryableException catch (e) {
            lastError = e;
            _markCooldown(slot, e.retryAfterSeconds);
            _currentKeyIndex = (idx + 1) % gKeys.length;
          } catch (e) {
            lastError = e;
          }
        }
      }
    }

    // 2. Groq Vision (llama-4-scout أو المزود الاحتياطي)
    for (final key in groqKeys) {
      final m = (fallbackProvider == 'groq' && fallbackModel.isNotEmpty)
          ? fallbackModel
          : 'meta-llama/llama-4-scout-17b-16e-instruct';
      final slot = 'vision:groq:$key:$m';
      if (_isOnCooldown(slot)) continue;
      try {
        return await _callOpenAiCompatible(
          endpoint: 'https://api.groq.com/openai/v1/chat/completions',
          apiKey: key,
          model: m,
          prompt: prompt,
          imageBytes: imageBytes,
          mimeType: mimeType,
          temperature: temperature,
          maxTokens: maxTokens,
          jsonMode: jsonMode,
        );
      } on _AiRetryableException catch (e) {
        lastError = e;
        _markCooldown(slot, e.retryAfterSeconds);
      } catch (e) {
        lastError = e;
      }
    }

    // 3. OpenRouter
    for (final key in openRouterKeys) {
      final slot = 'vision:openrouter:$key:openrouter/free';
      if (_isOnCooldown(slot)) continue;
      try {
        return await _callOpenAiCompatible(
          endpoint: 'https://openrouter.ai/api/v1/chat/completions',
          apiKey: key,
          model: 'openrouter/free',
          prompt: prompt,
          imageBytes: imageBytes,
          mimeType: mimeType,
          temperature: temperature,
          maxTokens: maxTokens,
          jsonMode: jsonMode,
        );
      } on _AiRetryableException catch (e) {
        lastError = e;
        _markCooldown(slot, e.retryAfterSeconds);
      } catch (e) {
        lastError = e;
      }
    }

    if (gKeys.isEmpty &&
        groqKeys.isEmpty &&
        openRouterKeys.isEmpty &&
        _customSchoolKey.isEmpty) {
      throw Exception('NO_CLOUD_AI_KEYS');
    }
    throw Exception(
        'تعذر تحليل الصورة عبر الذكاء الاصطناعي حالياً: $lastError');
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
    if (resp.statusCode == 400 && jsonMode) {
      return _callGemini(
        apiKey: apiKey,
        model: model,
        parts: parts,
        temperature: temperature,
        maxTokens: maxTokens,
        jsonMode: false,
      );
    }
    if (resp.statusCode == 429 ||
        resp.statusCode == 403 ||
        resp.statusCode == 503 ||
        resp.statusCode == 500) {
      final retryHdr = int.tryParse(resp.headers['retry-after'] ?? '') ?? 60;
      throw _AiRetryableException(resp.statusCode, resp.body,
          retryAfterSeconds: retryHdr);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Gemini HTTP ${resp.statusCode}: ${resp.body}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final partsOut = candidates[0]?['content']?['parts'];
      if (partsOut is List && partsOut.isNotEmpty) {
        final txt =
        partsOut.map((p) => (p['text'] ?? '').toString()).join('\n').trim();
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
    required Uint8List? imageBytes,
    required String? mimeType,
    required double temperature,
    required int maxTokens,
    required bool jsonMode,
  }) async {
    final dynamic userContent = imageBytes == null
        ? prompt
        : [
      {'type': 'text', 'text': prompt},
      {
        'type': 'image_url',
        'image_url': {
          'url':
          'data:${mimeType ?? 'image/jpeg'};base64,${base64Encode(imageBytes)}',
        },
      },
    ];

    final body = <String, dynamic>{
      'model': model,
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
        'Authorization': 'Bearer $apiKey',
      },
      body: jsonEncode(body),
    )
        .timeout(const Duration(seconds: 60));

    if (resp.statusCode == 429 ||
        resp.statusCode == 403 ||
        resp.statusCode == 503 ||
        resp.statusCode == 500) {
      final retryHdr = int.tryParse(resp.headers['retry-after'] ?? '') ?? 60;
      throw _AiRetryableException(resp.statusCode, resp.body,
          retryAfterSeconds: retryHdr);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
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

  bool get isReady => enabled && (keysCount > 0 || hasFallback);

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
  final int retryAfterSeconds;
  _AiRetryableException(this.statusCode, this.body,
      {this.retryAfterSeconds = 60});
  @override
  String toString() => 'HTTP $statusCode';
}


// --- school_logos_service.dart ---
class SchoolLogosService {
  SchoolLogosService._();

  static const int _chunkSize =
      400000; // 400KB per Firestore doc (safe under 1MB)

  static Future<void> saveLogo({
    required String schoolCode,
    required bool isSchoolLogo,
    required String base64Image,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    // 1. الحفظ المحلي في ملف مستقل (أكثر موثوقية من SharedPreferences للصور الكبيرة)
    await _writeLocalLogoFile(fieldKey, base64Image);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (base64Image.length < 1500000) {
        await prefs.setString(fieldKey, base64Image);
      }
    } catch (_) {}

    // 2. الحفظ السحابي المقسّم إلى أجزاء في Firestore
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;
    final schoolRef =
        FirebaseFirestore.instance.collection('schools').doc(schoolCode);
    final metaDocRef = schoolRef.collection('settings_assets').doc(fieldKey);
    final chunksCol = metaDocRef.collection('chunks');

    // حذف الأجزاء القديمة إن وجدت
    try {
      final oldChunks = await chunksCol.get();
      for (final d in oldChunks.docs) {
        await d.reference.delete();
      }
    } catch (_) {}

    if (base64Image.length <= _chunkSize) {
      await metaDocRef.set({
        'data': base64Image,
        'chunked': false,
        'chunks_count': 0,
        'total_length': base64Image.length,
        'updated_at': FieldValue.serverTimestamp(),
      });
    } else {
      final totalChunks = (base64Image.length / _chunkSize).ceil();
      final batch = FirebaseFirestore.instance.batch();
      for (int i = 0; i < totalChunks; i++) {
        final start = i * _chunkSize;
        final end = (start + _chunkSize < base64Image.length)
            ? start + _chunkSize
            : base64Image.length;
        final part = base64Image.substring(start, end);
        batch.set(
          chunksCol.doc('part_${i.toString().padLeft(4, '0')}'),
          {'index': i, 'data': part},
        );
      }
      batch.set(metaDocRef, {
        'data': '',
        'chunked': true,
        'chunks_count': totalChunks,
        'total_length': base64Image.length,
        'updated_at': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }

    await schoolRef.set({
      'has_$fieldKey': true,
      'logos_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<String?> loadLogo({
    required String schoolCode,
    required bool isSchoolLogo,
    bool forceRemote = false,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    // 1. محاولة القراءة السريعة من الملف المحلي أو SharedPreferences
    if (!forceRemote) {
      final fileB64 = await _readLocalLogoFile(fieldKey);
      if (fileB64 != null && fileB64.isNotEmpty) return fileB64;

      try {
        final prefs = await SharedPreferences.getInstance();
        final p = prefs.getString(fieldKey);
        if (p != null && p.isNotEmpty) {
          await _writeLocalLogoFile(fieldKey, p);
          return p;
        }
      } catch (_) {}
    }

    // 2. الجلب من السحابة (يدعم الصور المفردة والمقسمة)
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return null;
    try {
      final metaDocRef = FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('settings_assets')
          .doc(fieldKey);
      final metaSnap = await metaDocRef.get();
      if (!metaSnap.exists || metaSnap.data() == null) return null;
      final meta = metaSnap.data()!;

      String? assembled;
      if (meta['chunked'] == true) {
        final chunksSnap =
            await metaDocRef.collection('chunks').orderBy('index').get();
        if (chunksSnap.docs.isEmpty) return null;
        final sb = StringBuffer();
        for (final doc in chunksSnap.docs) {
          sb.write((doc.data()['data'] ?? '').toString());
        }
        assembled = sb.toString();
      } else {
        final d = (meta['data'] ?? '').toString();
        if (d.isNotEmpty) assembled = d;
      }

      if (assembled != null && assembled.isNotEmpty) {
        await _writeLocalLogoFile(fieldKey, assembled);
        try {
          final prefs = await SharedPreferences.getInstance();
          if (assembled.length < 1500000) {
            await prefs.setString(fieldKey, assembled);
          }
        } catch (_) {}
        return assembled;
      }
    } catch (e) {
      debugPrint('SchoolLogosService loadLogo error: $e');
    }
    return null;
  }

  static Future<void> deleteLogo({
    required String schoolCode,
    required bool isSchoolLogo,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    await _deleteLocalLogoFile(fieldKey);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(fieldKey);
    } catch (_) {}

    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;
    try {
      final schoolRef =
          FirebaseFirestore.instance.collection('schools').doc(schoolCode);
      final metaDocRef = schoolRef.collection('settings_assets').doc(fieldKey);
      final chunksSnap = await metaDocRef.collection('chunks').get();
      for (final d in chunksSnap.docs) {
        await d.reference.delete();
      }
      await metaDocRef.delete();
      await schoolRef.set({'has_$fieldKey': false}, SetOptions(merge: true));
    } catch (_) {}
  }

  /// إرجاع مسار ملف صورة محلي لتمريره مباشرة لمحرك Python دون تضخيم JSON
  static Future<String?> getLocalLogoFilePath(bool isSchoolLogo) async {
    if (kIsWeb) return null;
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      if (await f.exists() && await f.length() > 100) return f.path;
    } catch (_) {}
    return null;
  }

  static Future<void> _writeLocalLogoFile(String fieldKey, String b64) async {
    if (kIsWeb) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      await f.writeAsString(b64, flush: true);
      final imgF = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      await imgF.writeAsBytes(base64Decode(b64), flush: true);
    } catch (_) {}
  }

  static Future<String?> _readLocalLogoFile(String fieldKey) async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      if (await f.exists()) {
        final s = await f.readAsString();
        if (s.isNotEmpty) return s;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> _deleteLocalLogoFile(String fieldKey) async {
    if (kIsWeb) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      if (await f.exists()) await f.delete();
      final imgF = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      if (await imgF.exists()) await imgF.delete();
    } catch (_) {}
  }
}

// --- student_mobility_store.dart ---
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
      await prefs.setString(
          'mobility_incoming_$schoolCode', jsonEncode(incomingStudents));
      await prefs.setString(
          'mobility_outgoing_$schoolCode', jsonEncode(outgoingStudents));
      await prefs.setString(
          'mobility_correspondence_$schoolCode', jsonEncode(correspondenceLog));
      await prefs.setString(
          'mobility_header_cfg_$schoolCode', jsonEncode(headerSettings));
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
      return const MobilityImportResult(
          incomingAdded: 0, outgoingAdded: 0, cancelled: true);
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
                  _upsertRecord(
                      incomingStudents, Map<String, dynamic>.from(item));
                  incAdded++;
                }
              }
            }
            if (decoded['outgoing'] is List) {
              for (final item in decoded['outgoing']) {
                if (item is Map) {
                  _upsertRecord(
                      outgoingStudents, Map<String, dynamic>.from(item));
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
          final vals =
              row.map((c) => (c?.value?.toString() ?? '').trim()).toList();
          final joined = vals.join(' ');
          if (joined.contains('الوافدون') || joined.contains('الوافدين')) {
            isIncoming = forceIncoming ?? true;
            isOutgoing = !isIncoming;
          } else if (joined.contains('المغادرون') ||
              joined.contains('المغادرين')) {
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

          if (vals.any(
              (v) => v.contains('رقم التلميذ') || v.contains('رمز مسار'))) {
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

        int colCode =
            _findCol(headerVals, ['رقم التلميذ', 'رمز مسار', 'الرمز']);
        int colLast = _findCol(headerVals, ['النسب']);
        int colFirst = _findCol(headerVals, ['الإسم', 'الاسم']);
        int colDate = _findCol(
            headerVals, ['تاريخ التحويل', 'تاريخ المغادرة', 'التاريخ']);
        int colType = _findCol(headerVals, ['نوع التحويل', 'النوع']);
        int colOrigSchool =
            _findCol(headerVals, ['المؤسسة الأصلية', 'مؤسسة الأصل']);
        int colOrigDir =
            _findCol(headerVals, ['م. الإقليمية الأصلية', 'المديرية الأصلية']);
        int colOrigAcad =
            _findCol(headerVals, ['الأكاديمية الأصلية', 'أكاديمية الأصل']);
        int colDestSchool = _findCol(headerVals,
            ['مؤسسة الإستقبال', 'مؤسسة الاستقبال', 'المؤسسة المستقبلة']);
        int colDestDir = _findCol(headerVals, [
          'م. الإقليمية الاستقبال',
          'المديرية الإستقبال',
          'م. الإقليمية الإستقبال'
        ]);
        int colDestAcad =
            _findCol(headerVals, ['أكاديمية الإستقبال', 'أكاديمية الاستقبال']);

        for (int r = headerRow + 1; r < sheet.rows.length; r++) {
          final row = sheet.rows[r];
          if (row.isEmpty) continue;
          String getC(int idx) => (idx >= 0 && idx < row.length)
              ? (row[idx]?.value?.toString() ?? '').trim()
              : '';

          final code = getC(colCode >= 0 ? colCode : 0);
          if (code.isEmpty || !RegExp(r'^[A-Za-z]\d{6,12}$').hasMatch(code))
            continue;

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

    if (detectedSchool.isNotEmpty &&
        (headerSettings['school_name'] ?? '').toString().isEmpty) {
      headerSettings['school_name'] = detectedSchool;
    }
    if (detectedDir.isNotEmpty &&
        (headerSettings['directorate'] ?? '').toString().isEmpty) {
      headerSettings['directorate'] = detectedDir;
    }
    if (detectedAcademy.isNotEmpty &&
        (headerSettings['academy'] ?? '').toString().isEmpty) {
      headerSettings['academy'] = detectedAcademy;
    }

    await save(schoolCode);
    return MobilityImportResult(
        incomingAdded: incAdded, outgoingAdded: outAdded, cancelled: false);
  }

  static void _upsertRecord(
      List<Map<String, dynamic>> target, Map<String, dynamic> incoming) {
    final code = (incoming['code'] ?? '').toString().trim().toUpperCase();
    final idx = target.indexWhere(
        (e) => (e['code'] ?? '').toString().trim().toUpperCase() == code);
    if (idx != -1) {
      target[idx] = {
        ...target[idx],
        ...incoming,
        'status':
            (target[idx]['status'] ?? incoming['status'] ?? '').toString(),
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
    final path =
        await getSaveLocation(suggestedName: 'arjan_mobility_backup.json');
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

// --- teacher_leave_service.dart ---
class TeacherLeaveService {
  TeacherLeaveService._();

  /// خريطة: اسم الأستاذ (بعد التنظيف) -> قائمة الرخص [{start: 'yyyy-MM-dd', end: 'yyyy-MM-dd', reason: '...'}]
  static Map<String, List<Map<String, String>>> leavesByTeacher = {};

  static String _norm(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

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
                  .map((e) =>
                      e.map((ek, ev) => MapEntry(ek.toString(), ev.toString())))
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
          final rawMap =
              Map<String, dynamic>.from(doc.data()!['leaves'] as Map);
          leavesByTeacher = rawMap.map((k, v) => MapEntry(
                k,
                (v as List)
                    .whereType<Map>()
                    .map((e) => e.map(
                        (ek, ev) => MapEntry(ek.toString(), ev.toString())))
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
    required String endDate, // yyyy-MM-dd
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
    if (leavesByTeacher.containsKey(key) &&
        index >= 0 &&
        index < leavesByTeacher[key]!.length) {
      leavesByTeacher[key]!.removeAt(index);
      if (leavesByTeacher[key]!.isEmpty) leavesByTeacher.remove(key);
      await _save(schoolCode);
    }
  }

  static Future<void> _save(String schoolCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'teacher_leaves_$schoolCode', jsonEncode(leavesByTeacher));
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
      if (s.isNotEmpty &&
          e.isNotEmpty &&
          dateStr.compareTo(s) >= 0 &&
          dateStr.compareTo(e) <= 0) {
        return (item['reason'] ?? '').isNotEmpty
            ? 'في رخصة (${item['reason']})'
            : 'في رخصة';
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
      if (s.isNotEmpty &&
          e.isNotEmpty &&
          dateStr.compareTo(s) >= 0 &&
          dateStr.compareTo(e) <= 0) {
        return (h['title'] ?? 'عطلة رسمية').toString();
      }
    }
    return null;
  }
}

// --- theme_mode_service.dart ---
class ThemeModeService {
  ThemeModeService._();

  static const String _prefsKey = 'arjan_theme_mode';
  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.dark);

  static bool get isDark => themeModeNotifier.value == ThemeMode.dark;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey) ?? 'dark';
      themeModeNotifier.value =
          saved == 'light' ? ThemeMode.light : ThemeMode.dark;
    } catch (_) {}
  }

  static Future<void> setMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        mode == ThemeMode.light ? 'light' : 'dark',
      );
    } catch (_) {}
  }

  static Future<void> toggle() async {
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}

// --- update_checker_service.dart ---
class UpdateCheckerService {
  static const String currentVersion = '2.0.7';

  static Future<void> checkForUpdate(BuildContext context) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final installedVersion = packageInfo.version.split('+').first.trim();
      final effectiveVersion = installedVersion.isEmpty ||
              _isNewerVersion(currentVersion, installedVersion)
          ? currentVersion
          : installedVersion;

      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('updates')
          .get(const GetOptions(source: Source.server));

      if (!doc.exists || doc.data() == null) return;
      final data = doc.data()!;

      final latestVersion =
          (data['latest_version'] ?? effectiveVersion).toString();
      final minRequiredVersion =
          (data['min_required_version'] ?? '1.0.0').toString();
      final notes =
          (data['release_notes'] ?? 'يتوفر تحديث جديد للتطبيق.').toString();

      if (!_isNewerVersion(latestVersion, effectiveVersion)) return;

      final isMandatory = _isNewerVersion(minRequiredVersion, effectiveVersion);

      String downloadUrl = '';
      if (Platform.isAndroid) {
        downloadUrl = (data['android_url'] ?? '').toString();
      } else if (Platform.isWindows) {
        downloadUrl = (data['windows_url'] ?? '').toString();
      } else if (Platform.isIOS) {
        downloadUrl = (data['ios_url'] ?? '').toString();
      }

      if (downloadUrl.isEmpty || !context.mounted) return;

      await showDialog(
        context: context,
        barrierDismissible: !isMandatory,
        builder: (ctx) => PopScope(
          canPop: !isMandatory,
          child: AlertDialog(
            title: Text('تحديث جديد متوفر ($latestVersion)'),
            content: Text(notes),
            actions: [
              if (!isMandatory)
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('لاحقاً'),
                ),
              ElevatedButton(
                onPressed: () async {
                  final uri = Uri.parse(downloadUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: const Text('تحديث الآن'),
              ),
            ],
          ),
        ),
      );
    } catch (_) {}
  }

  static bool _isNewerVersion(String remote, String local) {
    final remoteParts = remote
        .split('+')
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final localParts = local
        .split('+')
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();

    final maxLength = remoteParts.length > localParts.length
        ? remoteParts.length
        : localParts.length;
    for (int i = 0; i < maxLength; i++) {
      final r = i < remoteParts.length ? remoteParts[i] : 0;
      final l = i < localParts.length ? localParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }
}

class DocumentPrewarmService {
  static bool _isPrewarming = false;
  static String _lastPrewarmedHash = '';
  static const String _prefAutoPrewarmKey = 'arjan_auto_prewarm_enabled_v1';
  static const String _prefBootRegisteredKey =
      'arjan_win_startup_registered_v1';

  static Future<bool> isAutoPrewarmEnabled() async {
    return true;
  }

  static Future<void> setAutoPrewarmEnabled(bool enable) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoPrewarmKey, true);
      if (!kIsWeb && Platform.isWindows) {
        await setWindowsStartupPrewarm(true);
      }
      schedulePrewarm(force: true);
    } catch (_) {}
  }

  static Future<String> computeCurrentDataHash() async {
    final prefs = await SharedPreferences.getInstance();
    final schoolName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        '';
    final region = prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        '';
    final raw =
        '$schoolName|$region|${globalStudentsData.length}|${globalTimetableRows.length}';
    return md5.convert(utf8.encode(raw)).toString().substring(0, 12);
  }

  static Future<Directory> getCacheDirForHash(String hash) async {
    final base = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}arjan_prewarm_cache${Platform.pathSeparator}$hash');
    if (!await base.exists()) await base.create(recursive: true);
    return base;
  }

  static Future<bool> tryCopyPrewarmedPdf(
      {required String cacheKey, required String targetOutputPath}) async {
    try {
      final hash = await computeCurrentDataHash();
      final dir = await getCacheDirForHash(hash);
      final cached = File('${dir.path}${Platform.pathSeparator}$cacheKey.pdf');
      if (await cached.exists() && await cached.length() > 800) {
        await File(targetOutputPath).parent.create(recursive: true);
        await cached.copy(targetOutputPath);
        return true;
      }
    } catch (_) {}
    return false;
  }

  static void schedulePrewarm({bool force = false}) {
    if (_isPrewarming) return;
    unawaited(_runPrewarm(force: force));
  }

  static Future<void> _ensureCacheJsonExistsForWindows() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, String> logoPrefs = {};
      for (final key in prefs.getKeys()) {
        if (key.toLowerCase().contains('logo')) {
          final val = prefs.getString(key);
          if (val != null && val.isNotEmpty) logoPrefs[key] = val;
        }
      }
      final now = DateTime.now();
      final schoolYear = now.month >= 9
          ? '${now.year}/${now.year + 1}'
          : '${now.year - 1}/${now.year}';
      final cachePath =
          '${Directory.systemTemp.path}\\arjan_school_db_cache.json';
      await File(cachePath).writeAsString(
        jsonEncode({
          'students': globalStudentsData,
          'tuteurs': globalTuteursDb,
          'teachers': globalProfsRows,
          'timetable': globalTimetableRows,
          'school_name': prefs.getString('saved_school_name') ??
              prefs.getString('school_name') ??
              '',
          'directorate': (prefs.getString('saved_region_info') ??
                  prefs.getString('school_region') ??
                  '')
              .replaceAll('إقليم:', '')
              .replaceAll('إقليم :', '')
              .trim(),
          'academy': prefs.getString('saved_academy') ??
              prefs.getString('academy') ??
              '',
          'school_year': schoolYear,
          'logo_prefs': logoPrefs,
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static Future<void> _runPrewarm({bool force = false}) async {
    if (_isPrewarming) return;
    _isPrewarming = true;
    try {
      final enabled = await isAutoPrewarmEnabled();
      if (!enabled && !force) return;

      await TimetableFontService.getPdfFonts();
      await TimetableHelper.loadSchoolHeaderData();

      if (!kIsWeb && Platform.isWindows) {
        final prefs = await SharedPreferences.getInstance();
        if (!(prefs.getBool(_prefBootRegisteredKey) ?? false)) {
          await setWindowsStartupPrewarm(true);
          await prefs.setBool(_prefBootRegisteredKey, true);
        }
        await _ensureCacheJsonExistsForWindows();
      }

      final hash = await computeCurrentDataHash();
      if (!force && hash == _lastPrewarmedHash) return;

      final dir = await getCacheDirForHash(hash);
      final marker = File('${dir.path}${Platform.pathSeparator}ready.flag');
      if (!force && await marker.exists()) {
        _lastPrewarmedHash = hash;
        return;
      }

      final now = DateTime.now();
      final thisMon =
          now.subtract(Duration(days: now.weekday - DateTime.monday));
      final nextMon = thisMon.add(const Duration(days: 7));
      final allClasses = globalStudentsData
          .map((s) => (s['class'] ?? '').toString().trim())
          .where((c) => c.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

      if (!kIsWeb && Platform.isWindows) {
        await WeeklyAbsenceBridgeService.triggerWindowsBackgroundPrewarm(
          cacheDir: dir.path,
          thisMondayStr: DateFormat('yyyy-MM-dd').format(thisMon),
          nextMondayStr: DateFormat('yyyy-MM-dd').format(nextMon),
          allClasses: allClasses,
        );
      } else if (!kIsWeb) {
        for (final t in [
          'blank_admission_permit',
          'medical_check',
          'absence_notice',
          'non_attendance_notice',
          'interruption_notice',
          'strikeoff_notice',
          'ponctuality_notice',
          'good_behavior_notice',
          'disciplinary_report',
          'collective_educational_report',
          'zero_grade_report',
          'hospital_transfer_report',
        ]) {
          final out = '${dir.path}${Platform.pathSeparator}blank_$t.pdf';
          if (force || !await File(out).exists()) {
            await WeeklyAbsenceBridgeService._generateMobileDartPdf(
              actionType: t,
              docTitle: t,
              outputPdfPath: out,
              extraData: {'is_blank': true},
            );
            await Future.delayed(const Duration(milliseconds: 120));
          }
        }
        if (allClasses.isNotEmpty) {
          for (final mon in [thisMon, nextMon]) {
            final monStr = DateFormat('yyyy-MM-dd').format(mon);
            final outStd =
                '${dir.path}${Platform.pathSeparator}weekly_standard_$monStr.pdf';
            if (force || !await File(outStd).exists()) {
              await WeeklyAbsenceBridgeService._generateMobileDartPdf(
                actionType: 'weekly_absence_sheet',
                docTitle: 'weekly_standard',
                outputPdfPath: outStd,
                extraData: {
                  'template_type': 'standard',
                  'start_date': monStr,
                  'selected_classes': allClasses,
                  'students': globalStudentsData,
                  'timetable': const [],
                },
              );
              await Future.delayed(const Duration(milliseconds: 120));
            }
            if (globalTimetableRows.isNotEmpty) {
              final outCus =
                  '${dir.path}${Platform.pathSeparator}weekly_custom_$monStr.pdf';
              if (force || !await File(outCus).exists()) {
                await WeeklyAbsenceBridgeService._generateMobileDartPdf(
                  actionType: 'weekly_absence_sheet',
                  docTitle: 'weekly_custom',
                  outputPdfPath: outCus,
                  extraData: {
                    'template_type': 'custom',
                    'start_date': monStr,
                    'selected_classes': allClasses,
                    'students': globalStudentsData,
                    'timetable': globalTimetableRows,
                  },
                );
                await Future.delayed(const Duration(milliseconds: 120));
              }
            }
          }
        }
      }
      await marker.writeAsString(DateTime.now().toIso8601String());
      _lastPrewarmedHash = hash;
    } catch (_) {
    } finally {
      _isPrewarming = false;
    }
  }

  static Future<bool> setWindowsStartupPrewarm(bool enable) async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      const regKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
      const valName = 'ArjanAdminPrewarm';
      if (!enable) {
        final res =
            await Process.run('reg', ['delete', regKey, '/v', valName, '/f']);
        return res.exitCode == 0;
      }
      final exePath = await WeeklyAbsenceBridgeService._findExistingExePath();
      final pyPath = await WeeklyAbsenceBridgeService._findExistingPyPath();
      final cacheJson =
          '${Directory.systemTemp.path}\\arjan_school_db_cache.json';
      String? cmd;
      if (exePath != null) {
        cmd = '"$exePath" --prewarm-boot "$cacheJson"';
      } else if (pyPath != null) {
        cmd = 'pythonw "$pyPath" --prewarm-boot "$cacheJson"';
      }
      if (cmd == null) return false;
      final res = await Process.run('reg',
          ['add', regKey, '/v', valName, '/t', 'REG_SZ', '/d', cmd, '/f']);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

class ScalableSchoolCloudService {
  /// 1. رفع البيانات الأساسية مقسمة لأجزاء صغيرة لا تتجاوز حدود Firestore أبداً (تخزين لا نهائي)
  /// + مزامنة تلقائية لفهرس التوجيه السحابي `global_student_index/{massar_code}` ومشروع المؤسسة المخصص.
  static dynamic uploadBaseDataInChunks({
    required String schoolCode,
    required String schoolName,
    required String regionInfo,
    required List<dynamic> students,
    required Map<String, dynamic> tuteurs,
    required List<dynamic> teachers,
    required List<dynamic> timetable,
    required List<dynamic> notes,
    List<dynamic>? monthlyAbsence,
  }) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    final db = await MultiProjectFirestoreRouter.dbForSchool(cleanCode);
    final schoolRef = db.collection('schools').doc(cleanCode);
    final baseCol = schoolRef.collection('base_data');

    final List<dynamic> opRefs = [];
    final List<dynamic> opData = [];

    const int chunkSize = 300;
    int studentChunksCount = (students.length / chunkSize).ceil();
    for (int i = 0; i < studentChunksCount; i++) {
      int start = i * chunkSize;
      int end = (start + chunkSize > students.length)
          ? students.length
          : start + chunkSize;
      List<dynamic> subStudents = students.sublist(start, end);

      Map<String, dynamic> subTuteurs = {};
      for (var rawSt in subStudents) {
        final st = Map<String, dynamic>.from(rawSt as Map);
        String code = (st['code'] ?? '').toString();
        if (tuteurs.containsKey(code)) {
          subTuteurs[code] = tuteurs[code];
        }
      }

      opRefs.add(baseCol.doc('students_$i'));
      Map<String, dynamic> stChunkMap = {
        'students': subStudents,
        'tuteurs': subTuteurs,
      };
      opData.add(stChunkMap);
    }

    const int notesChunkSize = 400;
    int notesChunksCount = (notes.length / notesChunkSize).ceil();
    for (int i = 0; i < notesChunksCount; i++) {
      int start = i * notesChunkSize;
      int end = (start + notesChunkSize > notes.length)
          ? notes.length
          : start + notesChunkSize;
      opRefs.add(baseCol.doc('notes_$i'));
      Map<String, dynamic> ntChunkMap = {
        'rows': notes.sublist(start, end),
      };
      opData.add(ntChunkMap);
    }

    const int teachersChunkSize = 200;
    int teachersChunksCount = (teachers.length / teachersChunkSize).ceil();
    for (int i = 0; i < teachersChunksCount; i++) {
      int start = i * teachersChunkSize;
      int end = (start + teachersChunkSize > teachers.length)
          ? teachers.length
          : start + teachersChunkSize;
      opRefs.add(baseCol.doc('teachers_$i'));
      Map<String, dynamic> trChunkMap = {
        'rows': teachers.sublist(start, end),
      };
      opData.add(trChunkMap);
    }

    const int timetableChunkSize = 400;
    int timetableChunksCount = (timetable.length / timetableChunkSize).ceil();
    for (int i = 0; i < timetableChunksCount; i++) {
      int start = i * timetableChunkSize;
      int end = (start + timetableChunkSize > timetable.length)
          ? timetable.length
          : start + timetableChunkSize;
      opRefs.add(baseCol.doc('timetable_$i'));
      Map<String, dynamic> ttChunkMap = {
        'rows': timetable.sublist(start, end),
      };
      opData.add(ttChunkMap);
    }

    int monthlyAbsenceChunksCount = 0;
    if (monthlyAbsence != null) {
      const int maChunkSize = 350;
      monthlyAbsenceChunksCount = (monthlyAbsence.length / maChunkSize).ceil();
      for (int i = 0; i < monthlyAbsenceChunksCount; i++) {
        int start = i * maChunkSize;
        int end = (start + maChunkSize > monthlyAbsence.length)
            ? monthlyAbsence.length
            : start + maChunkSize;
        opRefs.add(baseCol.doc('monthly_absence_$i'));
        opData.add({'rows': monthlyAbsence.sublist(start, end)});
      }
    }

    opRefs.add(schoolRef);
    Map<String, dynamic> metaMap = {
      'school_code': schoolCode,
      'school_name': schoolName,
      'region': regionInfo,
      'student_chunks': studentChunksCount,
      'notes_chunks': notesChunksCount,
      'teachers_chunks': teachersChunksCount,
      'timetable_chunks': timetableChunksCount,
      if (monthlyAbsence != null)
        'monthly_absence_chunks': monthlyAbsenceChunksCount,
      'db_version': FieldValue.increment(1),
      'updated_at': FieldValue.serverTimestamp(),
    };
    opData.add(metaMap);

    for (int i = 0; i < opRefs.length; i += 400) {
      final batch = db.batch();
      final end = (i + 400 > opRefs.length) ? opRefs.length : i + 400;
      for (int j = i; j < end; j++) {
        batch.set(
          opRefs[j] as DocumentReference,
          Map<String, dynamic>.from(opData[j] as Map),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
    // تحديث تلقائي لفهرس التوجيه السحابي متعدد المؤسسات (ARJANHO: global_student_index)
    if (students.isNotEmpty) {
      unawaited(GlobalStudentIndexService.syncSchoolIndex(
        schoolCode: cleanCode,
        schoolName: schoolName,
        students: students,
        tuteurs: tuteurs,
      ));
    }
    return true;
  }

  /// 2. جلب البيانات الأساسية المقسمة (مع الترحيل التلقائي للبيانات القديمة إن وجدت)
  static dynamic loadAllBaseDataPartitioned(String schoolCode) async {
    final cleanCode = schoolCode.trim().toUpperCase();
    final db = await MultiProjectFirestoreRouter.dbForSchool(cleanCode);
    final schoolRef = db.collection('schools').doc(cleanCode);
    final schoolSnap = await schoolRef.get();
    if (!schoolSnap.exists || schoolSnap.data() == null) {
      Map<String, dynamic> emptyRes = {};
      return emptyRes;
    }

    final meta = Map<String, dynamic>.from(schoolSnap.data() as Map);
    List<dynamic> allStudents = [];
    Map<String, dynamic> allTuteurs = {};
    List<dynamic> allNotes = [];
    List<dynamic> teachers = [];
    List<dynamic> timetable = [];
    List<dynamic> monthlyAbsence = [];

    final baseCol = schoolRef.collection('base_data');
    int stChunks = meta['student_chunks'] ?? 0;
    int ntChunks = meta['notes_chunks'] ?? 0;
    int trChunks = meta['teachers_chunks'] ?? 0;
    int ttChunks = meta['timetable_chunks'] ?? 0;
    int maChunks = meta['monthly_absence_chunks'] ?? 0;

    final res = await Future.wait([
      Future.wait(
          List.generate(stChunks, (i) => baseCol.doc('students_$i').get())),
      Future.wait(
          List.generate(ntChunks, (i) => baseCol.doc('notes_$i').get())),
      Future.wait(
          List.generate(trChunks, (i) => baseCol.doc('teachers_$i').get())),
      Future.wait(
          List.generate(ttChunks, (i) => baseCol.doc('timetable_$i').get())),
      Future.wait(List.generate(
          maChunks, (i) => baseCol.doc('monthly_absence_$i').get())),
    ]);

    if (stChunks > 0) {
      for (var snap in res[0]) {
        if (snap.exists && snap.data() != null) {
          final d = Map<String, dynamic>.from(snap.data() as Map);
          allStudents.addAll(List<dynamic>.from(d['students'] ?? []));
          if (d['tuteurs'] != null)
            allTuteurs.addAll(Map<String, dynamic>.from(d['tuteurs'] as Map));
        }
      }
    } else if (meta['students_db'] != null) {
      allStudents = List<dynamic>.from(meta['students_db']);
      if (meta['tuteurs_db'] != null)
        allTuteurs = Map<String, dynamic>.from(meta['tuteurs_db'] as Map);
    }

    List<dynamic> collectRows(List<DocumentSnapshot> snaps, dynamic fallback) {
      if (snaps.isNotEmpty) {
        final out = <dynamic>[];
        for (var s in snaps) {
          if (s.exists && s.data() != null) {
            out.addAll(List<dynamic>.from((s.data() as Map)['rows'] ?? []));
          }
        }
        return out;
      }
      return fallback != null ? List<dynamic>.from(fallback) : <dynamic>[];
    }

    allNotes = collectRows(res[1], meta['notes_db']);
    teachers = collectRows(res[2], meta['teachers_db']);
    timetable = collectRows(res[3], meta['timetable_db']);
    monthlyAbsence = collectRows(res[4], null);

    if (stChunks == 0 && allStudents.isNotEmpty) {
      try {
        await uploadBaseDataInChunks(
          schoolCode: schoolCode,
          schoolName: (meta['school_name'] ?? 'مؤسسة تعليمية').toString(),
          regionInfo: (meta['region'] ?? '').toString(),
          students: allStudents,
          tuteurs: allTuteurs,
          teachers: teachers,
          timetable: timetable,
          notes: allNotes,
        );
      } catch (_) {}
    }

    Map<String, dynamic> result = {
      'meta': meta,
      'students': allStudents,
      'tuteurs': allTuteurs,
      'notes': allNotes,
      'teachers': teachers,
      'timetable': timetable,
      'monthly_absence': monthlyAbsence,
    };
    return result;
  }

  /// 3. حفظ أرشيف تلميذ واحد في وثيقة مستقلة + دمج سنوي مضغوط في `schools/{school_code}/students/{massar_code}`
  /// (بدون حذف أي سجل بعد 30 يوماً — قراءة واحدة للأرشيف السنوي بالكامل)
  static dynamic saveSingleStudentArchive(
    String schoolCode,
    String studentCode,
    Map<String, dynamic> logData,
  ) async {
    final sc = schoolCode.trim().toUpperCase();
    final mc = studentCode.trim().toUpperCase();
    if (sc.isEmpty || mc.isEmpty) return null;
    final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
    final payload = <String, dynamic>{
      ...logData,
      'student_code': mc,
      'updated_at': FieldValue.serverTimestamp(),
    };
    try {
      await db
          .collection('schools')
          .doc(sc)
          .collection('student_archive')
          .doc(mc)
          .set(payload, SetOptions(merge: true));
    } catch (_) {}

    // دمج السجلات الأقدم من 30 يوماً بصيغة مضغوطة داخل `annual_archive` بدون أي حذف
    final stMeta = <String, dynamic>{};
    try {
      final match = globalStudentsData.whereType<Map>().firstWhere(
            (s) => (s['code'] ?? '').toString().trim().toUpperCase() == mc,
            orElse: () => const {},
          );
      if (match.isNotEmpty) {
        stMeta['student_name'] = (match['name'] ?? mc).toString();
        stMeta['class_name'] = (match['class'] ?? '').toString();
      }
    } catch (_) {}
    final gradesForStudent = globalNotesRows
        .whereType<Map>()
        .where((g) => (g['code'] ?? '').toString().trim().toUpperCase() == mc)
        .map((g) => Map<String, dynamic>.from(g))
        .toList();
    unawaited(CompactArchiveService.saveStudentCompactArchive(
      schoolCode: sc,
      massarCode: mc,
      studentMeta: stMeta,
      logData: logData,
      grades: gradesForStudent,
    ));
    return null;
  }

  /// 4. حفظ أرشيف أستاذ واحد في وثيقة مستقلة + دمج مضغوط في `teacher_archives/{teacher_id}`
  static dynamic saveSingleTeacherArchive(
    String schoolCode,
    String teacherCode,
    Map<String, dynamic> logData,
  ) async {
    final sc = schoolCode.trim().toUpperCase();
    final tc = teacherCode.trim().toUpperCase();
    if (sc.isEmpty || tc.isEmpty) return null;
    final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
    final payload = <String, dynamic>{
      ...logData,
      'teacher_code': tc,
      'updated_at': FieldValue.serverTimestamp(),
    };
    try {
      await db
          .collection('schools')
          .doc(sc)
          .collection('teacher_archive')
          .doc(tc)
          .set(payload, SetOptions(merge: true));
    } catch (_) {}

    final rawHist = logData['history'];
    final history = rawHist is List
        ? rawHist.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    unawaited(CompactArchiveService.saveTeacherCompactArchive(
      schoolCode: sc,
      teacherId: tc,
      teacherName: (logData['teacher_name'] ?? tc).toString(),
      history: history,
      summary: {
        'calls': logData['calls_count'] ?? 0,
        'notifs': logData['notifications_count'] ?? history.length,
      },
    ));
    return null;
  }

  /// 5. استرجاع ودمج جميع الإشعارات المرسلة (القديمة والحديثة، المحلية والسحابية)
  static dynamic restoreAndMergeAllStudentLogs({
    required String schoolCode,
    required Map<String, dynamic> currentLogs,
    required String defaultAuthor,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final db = await MultiProjectFirestoreRouter.dbForSchool(schoolCode);
    final schoolRef = db.collection('schools').doc(schoolCode);

    Map<String, dynamic> merged = {};

    void mergeSource(Map<String, dynamic> source) {
      source.forEach((code, rawEntry) {
        if (rawEntry is! Map) return;
        final entry = Map<String, dynamic>.from(rawEntry);
        if (!merged.containsKey(code)) {
          merged[code] = entry;
        } else {
          final existing = Map<String, dynamic>.from(merged[code] as Map);
          List<dynamic> eHist = List<dynamic>.from(existing['history'] ?? []);
          List<dynamic> nHist = List<dynamic>.from(entry['history'] ?? []);

          for (var item in nHist) {
            if (item is Map) {
              bool dup = eHist.any((x) =>
                  x is Map &&
                  (x['date'] ?? '') == (item['date'] ?? '') &&
                  (x['violation'] ?? '') == (item['violation'] ?? ''));
              if (!dup) eHist.add(Map<String, dynamic>.from(item));
            }
          }

          int eNotifs = (existing['notifications_count'] ?? 0) as int;
          int nNotifs = (entry['notifications_count'] ?? 0) as int;
          int eCalls = (existing['calls_count'] ?? 0) as int;
          int nCalls = (entry['calls_count'] ?? 0) as int;
          int eVisits = (existing['parent_visits'] ?? 0) as int;
          int nVisits = (entry['parent_visits'] ?? 0) as int;

          existing['history'] = eHist;
          existing['notifications_count'] =
              [eNotifs, nNotifs, eHist.length].reduce((a, b) => a > b ? a : b);
          existing['calls_count'] = eCalls > nCalls ? eCalls : nCalls;
          existing['parent_visits'] = eVisits > nVisits ? eVisits : nVisits;

          if (existing['responded'] != 'نعم' && entry['responded'] == 'نعم')
            existing['responded'] = 'نعم';
          if (existing['attended'] != 'نعم' && entry['attended'] == 'نعم')
            existing['attended'] = 'نعم';
          if (existing['resolved'] != 'نعم' && entry['resolved'] == 'نعم')
            existing['resolved'] = 'نعم';

          if ((existing['last_violation'] ?? '').toString().isEmpty ||
              existing['last_violation'] == 'لم يتم تسجيل مخالفة بعد') {
            if ((entry['last_violation'] ?? '').toString().isNotEmpty) {
              existing['last_violation'] = entry['last_violation'];
            }
          }

          String auth = (existing['first_author'] ??
                  existing['author'] ??
                  entry['first_author'] ??
                  entry['author'] ??
                  '')
              .toString()
              .trim();
          if (auth.isNotEmpty) {
            existing['first_author'] = auth;
            existing['author'] = auth;
          }

          merged[code] = existing;
        }
      });
    }

    mergeSource(currentLogs);
    for (final key in prefs.getKeys()) {
      if (key.contains('student_logs')) {
        try {
          final raw = prefs.getString(key);
          if (raw != null && raw.isNotEmpty) {
            mergeSource(Map<String, dynamic>.from(jsonDecode(raw) as Map));
          }
        } catch (_) {}
      }
    }

    try {
      final partitionedSnap =
          await schoolRef.collection('student_archive').get();
      Map<String, dynamic> partMap = {};
      for (var doc in partitionedSnap.docs) {
        partMap[doc.id] = doc.data();
      }
      mergeSource(partMap);
    } catch (_) {}

    try {
      final archiveDoc =
          await schoolRef.collection('archive').doc('logs').get();
      if (archiveDoc.exists && archiveDoc.data()?['student_logs'] != null) {
        mergeSource(Map<String, dynamic>.from(
            archiveDoc.data()!['student_logs'] as Map));
      }
    } catch (_) {}

    try {
      final rootDoc = await schoolRef.get();
      if (rootDoc.exists && rootDoc.data()?['student_logs'] != null) {
        mergeSource(
            Map<String, dynamic>.from(rootDoc.data()!['student_logs'] as Map));
      }
    } catch (_) {}

    try {
      final singleLogsSnap = await schoolRef.collection('logs').get();
      for (var doc in singleLogsSnap.docs) {
        final d = doc.data();
        final code = (d['target_code'] ?? '').toString().trim();
        if (code.isEmpty) continue;
        Map<String, dynamic> histItem = {
          'date': d['date'] ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
          'category': d['category'] ?? 'إشعارات عامة',
          'violation': d['title'] ?? 'إشعار إداري',
          'author': d['author'] ?? defaultAuthor,
        };
        Map<String, dynamic> singleEntry = {
          'notifications_count': 1,
          'last_violation': d['title'] ?? 'إشعار إداري',
          'archive_category': d['category'] ?? 'إشعارات عامة',
          'communication_type': d['channel'] ?? 'إشعار',
          'author': d['author'] ?? defaultAuthor,
          'history': [histItem],
        };
        Map<String, dynamic> wrapper = {code: singleEntry};
        mergeSource(wrapper);
      }
    } catch (_) {}

    // تنظيف وإزالة التكرار من السجل بدون اختلاق عبارات "سجل مسترجع"
    final List<dynamic> codesList = merged.keys.toList();
    for (var rawCode in codesList) {
      String code = rawCode.toString();
      var log = Map<String, dynamic>.from(merged[code] as Map);
      List<dynamic> hist = List<dynamic>.from(log['history'] ?? []);
      final seenKeys = <String>{};
      final deduped = <dynamic>[];
      for (final rawItem in hist) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final dt = (item['date'] ?? '').toString().trim();
        if (dt == 'سجل مسترجع') {
          // تجاهل السجلات الوهمية المكررة السابقة
          continue;
        }
        final viol =
            (item['violation'] ?? item['title'] ?? '').toString().trim();
        final auth = (item['author'] ?? '').toString().trim();
        final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
        final key = '$dayOnly|$viol|$auth';
        if (seenKeys.add(key)) {
          deduped.add(item);
        }
      }
      log['history'] = deduped;
      merged[code] = log;
    }

    if (merged.isNotEmpty) {
      final List<dynamic> entries = merged.entries.toList();
      for (int i = 0; i < entries.length; i += 400) {
        final batch = db.batch();
        final end = (i + 400 > entries.length) ? entries.length : i + 400;
        for (int j = i; j < end; j++) {
          final e = entries[j];
          final cleanData = Map<String, dynamic>.from(e.value as Map);
          cleanData.remove('updated_at');
          Map<String, dynamic> docPayload = {
            ...cleanData,
            'student_code': e.key.toString(),
            'updated_at': FieldValue.serverTimestamp(),
          };
          batch.set(
            schoolRef.collection('student_archive').doc(e.key.toString()),
            docPayload,
            SetOptions(merge: true),
          );
        }
        try {
          await batch.commit();
        } catch (_) {}
      }
    }

    return merged;
  }

  /// 6. حفظ سجل لبوابتي مولد الوثائق واستعمال الزمن في مجموعات فرعية لا نهائية
  static dynamic addPortalArchiveRecord({
    required String schoolCode,
    required String collectionName,
    required Map<String, dynamic> record,
  }) async {
    if (schoolCode.isEmpty) return null;
    final db = await MultiProjectFirestoreRouter.dbForSchool(schoolCode);
    Map<String, dynamic> docPayload = {
      ...record,
      'created_at': FieldValue.serverTimestamp(),
    };
    await db
        .collection('schools')
        .doc(schoolCode)
        .collection(collectionName)
        .add(docPayload);
    return null;
  }

  static dynamic loadPortalArchiveRecords({
    required String schoolCode,
    required String collectionName,
  }) async {
    if (schoolCode.isEmpty) {
      List<dynamic> emptyList = [];
      return emptyList;
    }
    final db = await MultiProjectFirestoreRouter.dbForSchool(schoolCode);
    final snap = await db
        .collection('schools')
        .doc(schoolCode)
        .collection(collectionName)
        .orderBy('created_at', descending: true)
        .get();
    final List<dynamic> records = [];
    for (var d in snap.docs) {
      final m = Map<String, dynamic>.from(d.data());
      m['id'] = d.id;
      records.add(m);
    }
    return records;
  }

  static dynamic savePhoneEdit({
    required String schoolCode,
    required String studentCode,
    required String studentName,
    required String newPhone,
    required String authorName,
  }) async {
    final db = await MultiProjectFirestoreRouter.dbForSchool(schoolCode);
    Map<String, dynamic> docPayload = {
      'code': studentCode,
      'name': studentName,
      'phone': newPhone,
      'author': authorName,
      'updated_at': FieldValue.serverTimestamp(),
    };
    await db
        .collection('schools')
        .doc(schoolCode)
        .collection('phone_edits')
        .doc(studentCode)
        .set(docPayload, SetOptions(merge: true));
    return null;
  }
}

class GitHubInAppUpdater {
  static const String repoOwner = 'elmehdiarjan-beep';
  static const String repoName = 'arjan_app';
  static const String currentVersion = '2.0.7'; // رقم النسخة الحالية

  static Future<void> checkAndInstallUpdate(BuildContext context,
      {bool silentIfLatest = false}) async {
    try {
      final client = HttpClient();
      final request = await client.getUrl(
        Uri.parse(
            'https://api.github.com/repos/$repoOwner/$repoName/releases/latest'),
      );
      request.headers.set('User-Agent', 'arjan-app-updater');
      final response = await request.close();

      if (response.statusCode != 200) return;
      final body = await response.transform(utf8.decoder).join();
      final data = jsonDecode(body);

      final String latestTag = (data['tag_name'] ?? '')
          .toString()
          .replaceAll('v', '')
          .split('+')
          .first
          .trim();
      if (latestTag.isEmpty || !_isNewerVersion(latestTag, currentVersion)) {
        if (!silentIfLatest && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ التطبيق محدث لآخر نسخة')),
          );
        }
        return;
      }

      final List<dynamic> assets = data['assets'] ?? [];
      String? downloadUrl;

      if (Platform.isWindows) {
        final exeAsset = assets.firstWhere(
          (a) => (a['name'] ?? '').toString().toLowerCase().endsWith('.exe'),
          orElse: () => null,
        );
        downloadUrl = exeAsset?['browser_download_url'];
      } else if (Platform.isIOS) {
        // على iOS: Apple تمنع تثبيت .ipa مباشرة بدون شهادة OTA أو AltStore/SideStore
        final plistAsset = assets.firstWhere(
          (a) => (a['name'] ?? '')
              .toString()
              .toLowerCase()
              .endsWith('manifest.plist'),
          orElse: () => null,
        );
        final ipaAsset = assets.firstWhere(
          (a) => (a['name'] ?? '').toString().toLowerCase().endsWith('.ipa'),
          orElse: () => null,
        );

        if (plistAsset != null) {
          // التثبيت الداخلي الرسمي عبر Apple OTA Manifest
          downloadUrl =
              'itms-services://?action=download-manifest&url=${Uri.encodeComponent(plistAsset['browser_download_url'])}';
        } else if (ipaAsset != null) {
          // التثبيت المباشر داخل AltStore / SideStore أو رابط GitHub
          downloadUrl =
              'altstore://install?url=${Uri.encodeComponent(ipaAsset['browser_download_url'])}';
        } else {
          downloadUrl = data['html_url'];
        }
      }

      if (downloadUrl == null || !context.mounted) return;

      if (Platform.isWindows) {
        await _downloadAndRunWindowsSilent(context, downloadUrl, latestTag);
      } else if (Platform.isIOS) {
        await launchUrl(Uri.parse(downloadUrl),
            mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('⚠️ تعذر التحقق من التحديث: $e')),
        );
      }
    }
  }

  static Future<void> _downloadAndRunWindowsSilent(
      BuildContext context, String url, String version) async {
    double progress = 0.0;
    StateSetter? setDialogState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (c, setSt) {
          setDialogState = setSt;
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text('⬇️ جاري تحميل التحديث v$version',
                  style:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                      color: const Color(0xFF10B981)),
                  const SizedBox(height: 10),
                  Text('${(progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
          );
        },
      ),
    );

    final savePath =
        '${Directory.systemTemp.path}\\Arjan_Admin_ERP_Setup_$version.exe';
    final file = File(savePath);
    if (await file.exists()) await file.delete();

    final client = HttpClient();
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    final totalBytes = res.contentLength;
    int receivedBytes = 0;

    final sink = file.openWrite();
    await for (final chunk in res) {
      sink.add(chunk);
      receivedBytes += chunk.length;
      if (totalBytes > 0 && setDialogState != null) {
        setDialogState!(() {
          progress = receivedBytes / totalBytes;
        });
      }
    }
    await sink.close();

    // تشغيل التثبيت الصامت وإغلاق التطبيق فوراً لتحرير الملفات
    await Process.start(
      savePath,
      [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/CLOSEAPPLICATIONS',
        '/RESTARTAPPLICATIONS'
      ],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  static bool _isNewerVersion(String latest, String current) {
    final l = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final c = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final lv = i < l.length ? l[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (lv > cv) return true;
      if (lv < cv) return false;
    }
    return false;
  }
}

class WeeklyAbsenceBridgeService {
  /// البحث عن ملف generate_pdf_word.exe في جميع المسارات المحتملة
  static Future<String?> _findExistingExePath() async {
    final String appDir = File(Platform.resolvedExecutable).parent.path;
    final String curDir = Directory.current.path;

    final List<String> candidates = [
      '$appDir\\data\\flutter_assets\\assets\\bin\\generate_pdf_word.exe',
      '$appDir\\assets\\bin\\generate_pdf_word.exe',
      '$appDir\\data\\flutter_assets\\assets\\python\\generate_pdf_word.exe',
      '$appDir\\assets\\python\\generate_pdf_word.exe',
      '$appDir\\generate_pdf_word.exe',
      '$curDir\\assets\\bin\\generate_pdf_word.exe',
      '$curDir\\assets\\python\\generate_pdf_word.exe',
      '$curDir\\generate_pdf_word.exe',
    ];

    for (final path in candidates) {
      if (await File(path).exists()) {
        return path;
      }
    }
    return null;
  }

  /// البحث عن سكريبت generate_pdf_word.py كبديل تلقائي إذا لم يكن ملف exe موجوداً
  static Future<String?> _findExistingPyPath() async {
    final String appDir = File(Platform.resolvedExecutable).parent.path;
    final String curDir = Directory.current.path;

    final List<String> candidates = [
      '$appDir\\data\\flutter_assets\\assets\\python\\generate_pdf_word.py',
      '$appDir\\data\\flutter_assets\\assets\\bin\\generate_pdf_word.py',
      '$appDir\\assets\\python\\generate_pdf_word.py',
      '$appDir\\assets\\bin\\generate_pdf_word.py',
      '$curDir\\assets\\python\\generate_pdf_word.py',
      '$curDir\\assets\\bin\\generate_pdf_word.py',
      '$curDir\\generate_pdf_word.py',
    ];

    for (final path in candidates) {
      if (await File(path).exists()) {
        return path;
      }
    }
    return null;
  }

  /// إيجاد مشغّل Python المثبت على الويندوز
  static Future<String?> _findPythonExecutable() async {
    for (final cmd in ['python', 'py']) {
      try {
        final check = await Process.run('where', [cmd]);
        if (check.exitCode == 0) {
          final lines =
              check.stdout.toString().trim().split(RegExp(r'[\r\n]+'));
          if (lines.isNotEmpty && lines.first.trim().isNotEmpty) {
            return lines.first.trim();
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// مسار حفظ آمن (Windows: Downloads\التدبير الإداري | الهاتف: مجلد التنزيلات أو التخزين المؤقت)
  static Future<String> buildSafeOutputPath(String fileName) async {
    if (!kIsWeb && Platform.isWindows) {
      final String userProfile =
          Platform.environment['USERPROFILE'] ?? Directory.current.path;
      final Directory outDir =
          Directory('$userProfile\\Downloads\\التدبير الإداري');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
      return fileName.isEmpty ? outDir.path : '${outDir.path}\\$fileName';
    }

    Directory outDir;
    if (!kIsWeb && Platform.isAndroid) {
      final Directory androidDownloads =
          Directory('/storage/emulated/0/Download/التدبير الإداري');
      try {
        if (!await androidDownloads.exists()) {
          await androidDownloads.create(recursive: true);
        }
        outDir = androidDownloads;
      } catch (_) {
        outDir = Directory('${Directory.systemTemp.path}/التدبير الإداري');
        if (!await outDir.exists()) {
          await outDir.create(recursive: true);
        }
      }
    } else {
      outDir = Directory('${Directory.systemTemp.path}/التدبير الإداري');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
    }
    return fileName.isEmpty ? outDir.path : '${outDir.path}/$fileName';
  }
  static Future<Map<String, String>> _collectResolvedLogoPrefs(
      SharedPreferences prefs) async {
    final Map<String, String> logoPrefs = {};
    for (final key in prefs.getKeys()) {
      if (key.toLowerCase().contains('logo')) {
        final val = prefs.getString(key);
        if (val != null && val.trim().isNotEmpty) {
          logoPrefs[key] = val.trim();
        }
      }
    }

    final schoolCode = (prefs.getString('school_code') ?? '').trim();

    if ((logoPrefs['ministry_logo_base64'] ?? '').isEmpty) {
      String? minB64 = TimetableHelper.cachedMinistryLogoB64;
      if (minB64 == null || minB64.isEmpty) {
        minB64 = await SchoolLogosService.loadLogo(
          schoolCode: schoolCode,
          isSchoolLogo: false,
        );
      }
      if (minB64 != null && minB64.trim().isNotEmpty) {
        logoPrefs['ministry_logo_base64'] = minB64.trim();
        TimetableHelper.cachedMinistryLogoB64 = minB64.trim();
      }
    }

    if ((logoPrefs['school_logo_base64'] ?? '').isEmpty) {
      String? schB64 = TimetableHelper.cachedSchoolLogoB64;
      if (schB64 == null || schB64.isEmpty) {
        schB64 = await SchoolLogosService.loadLogo(
          schoolCode: schoolCode,
          isSchoolLogo: true,
        );
      }
      if (schB64 != null && schB64.trim().isNotEmpty) {
        logoPrefs['school_logo_base64'] = schB64.trim();
        TimetableHelper.cachedSchoolLogoB64 = schB64.trim();
      }
    }

    if (!kIsWeb &&
        ((logoPrefs['ministry_logo_base64'] ?? '').isEmpty ||
            (logoPrefs['school_logo_base64'] ?? '').isEmpty)) {
      try {
        final cacheFile =
        await TimetableHelper.getPersistentHeaderCacheFile() as File?;
        if (cacheFile != null && await cacheFile.exists()) {
          final m = jsonDecode(await cacheFile.readAsString(encoding: utf8))
          as Map<String, dynamic>;
          final fm = (m['ministry_logo_base64'] ?? '').toString().trim();
          final fs = (m['school_logo_base64'] ?? '').toString().trim();
          if (fm.isNotEmpty &&
              (logoPrefs['ministry_logo_base64'] ?? '').isEmpty) {
            logoPrefs['ministry_logo_base64'] = fm;
            TimetableHelper.cachedMinistryLogoB64 = fm;
          }
          if (fs.isNotEmpty &&
              (logoPrefs['school_logo_base64'] ?? '').isEmpty) {
            logoPrefs['school_logo_base64'] = fs;
            TimetableHelper.cachedSchoolLogoB64 = fs;
          }
        }
      } catch (_) {}
    }

    return logoPrefs;
  }
  static Future<void> triggerWindowsBackgroundPrewarm({
    required String cacheDir,
    required String thisMondayStr,
    required String nextMondayStr,
    required List<String> allClasses,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final schoolName = prefs.getString('saved_school_name') ??
          prefs.getString('school_name') ??
          '';
      final directorate = (prefs.getString('saved_region_info') ??
              prefs.getString('school_region') ??
              '')
          .replaceAll('إقليم:', '')
          .replaceAll('إقليم :', '')
          .trim();
      final academy =
          prefs.getString('saved_academy') ?? prefs.getString('academy') ?? '';
      final now = DateTime.now();
      final schoolYear = prefs.getString('school_year') ??
          (now.month >= 9
              ? '${now.year}/${now.year + 1}'
              : '${now.year - 1}/${now.year}');
      final cachePath =
          '${Directory.systemTemp.path}\\arjan_school_db_cache.json';
      final Map<String, String> logoPrefs =
      await _collectResolvedLogoPrefs(prefs);
      final payload = {
        'action': 'prewarm_cache',
        'prewarm_dir': cacheDir,
        'this_monday': thisMondayStr,
        'next_monday': nextMondayStr,
        'selected_classes': allClasses,
        'students': globalStudentsData,
        'timetable': globalTimetableRows,
        'cache_db_path': cachePath,
        'school_name': schoolName,
        'directorate': directorate,
        'academy': academy,
        'school_year': schoolYear,
        'logo_prefs': logoPrefs,
      };
      final tempJson = File(
          '${Directory.systemTemp.path}\\prewarm_params_${DateTime.now().millisecondsSinceEpoch}.json');
      await tempJson.writeAsString(jsonEncode(payload), encoding: utf8);
      final exePath = await _findExistingExePath();
      if (exePath != null) {
        await Process.run(exePath, [tempJson.path],
                workingDirectory: Directory.systemTemp.path)
            .timeout(const Duration(minutes: 4));
      } else {
        final pyPath = await _findExistingPyPath();
        final pyCmd = await _findPythonExecutable();
        if (pyPath != null && pyCmd != null) {
          await Process.run(pyCmd, [pyPath, tempJson.path],
                  workingDirectory: Directory.systemTemp.path)
              .timeout(const Duration(minutes: 4));
        }
      }
      if (await tempJson.exists()) await tempJson.delete();
    } catch (_) {}
  }

  /// الدالة المركزية لتشغيل محرك Python لجميع الوثائق على Windows
  static Future<void> _executePythonGenerator({
    required String action,
    required String templateType,
    required String outputPdfPath,
    Map<String, dynamic> extraPayload = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final String schoolName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        '';
    final String directorate = (prefs.getString('saved_region_info') ??
            prefs.getString('school_region') ??
            '')
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();
    final String academy =
        prefs.getString('saved_academy') ?? prefs.getString('academy') ?? '';
    final now = DateTime.now();
    final String defaultYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String schoolYear = prefs.getString('school_year') ?? defaultYear;

    final String cachePath =
        '${Directory.systemTemp.path}\\arjan_school_db_cache.json';

    await File(outputPdfPath).parent.create(recursive: true);

    final Map<String, String> logoPrefs =
    await _collectResolvedLogoPrefs(prefs);
    final Map<String, dynamic> payload = {
      "action": action,
      "template_type": templateType,
      "output_path": outputPdfPath,
      "cache_db_path": cachePath,
      "school_name": schoolName,
      "directorate": directorate,
      "academy": academy,
      "school_year": schoolYear,
      "logo_prefs": logoPrefs,
      ...extraPayload,
    };

    final String tempPath =
        '${Directory.systemTemp.path}\\doc_params_${DateTime.now().millisecondsSinceEpoch}.json';
    final File tempJsonFile = File(tempPath);

    try {
      await tempJsonFile.writeAsString(jsonEncode(payload), encoding: utf8);

      final String? exePath = await _findExistingExePath();
      late final ProcessResult result;

      if (exePath != null) {
        result = await Process.run(
          exePath,
          [tempJsonFile.path],
          workingDirectory: Directory.systemTemp.path,
        ).timeout(
          const Duration(seconds: 300),
          onTimeout: () => throw Exception(
              "انتهت المهلة (300 ثانية) أثناء توليد الوثيقة. تأكد من إغلاق ملفات PDF المفتوحة."),
        );
      } else {
        final String? pyPath = await _findExistingPyPath();
        if (pyPath == null) {
          throw Exception(
              "لم يتم العثور على generate_pdf_word.exe ولا على generate_pdf_word.py في مجلدات التطبيق.");
        }
        final String? pythonCmd = await _findPythonExecutable();
        if (pythonCmd == null) {
          throw Exception(
              "لم يتم العثور على مشغّل Python في النظام لتشغيل:\n$pyPath");
        }
        result = await Process.run(
          pythonCmd,
          [pyPath, tempJsonFile.path],
          workingDirectory: Directory.systemTemp.path,
        ).timeout(
          const Duration(seconds: 300),
          onTimeout: () => throw Exception(
              "انتهت المهلة (5 دقائق) أثناء تشغيل سكريبت Python."),
        );
      }

      if (result.exitCode != 0 ||
          !result.stdout.toString().contains("SUCCESS")) {
        throw Exception(
          result.stderr.toString().isNotEmpty
              ? result.stderr.toString()
              : "فشل توليد الوثيقة ($action): ${result.stdout}",
        );
      }
    } finally {
      if (await tempJsonFile.exists()) {
        await tempJsonFile.delete();
      }
    }
  }

  // 1. النموذج الأسبوعي للغياب (عامة standard أو مخصصة custom)
  static Future<void> generateWeeklyPdfWithPython({
    required String startDateStr,
    required List<String> selectedClasses,
    required List<dynamic> studentsData,
    required List<dynamic> timetableData,
    required String action,
    String templateType = 'standard',
    required String outputPdfPath,
    List<String> suspendedNames = const [],
  }) async {
    final Set<String> targetSet =
        selectedClasses.map((c) => c.trim().toUpperCase()).toSet();

    // إرسال تلاميذ الأقسام المختارة فقط لتسريع المعالجة بشكل فوري
    final List<dynamic> filteredStudents = studentsData.where((st) {
      if (st is! Map) return false;
      final cls =
          (st['class'] ?? st['classe'] ?? '').toString().trim().toUpperCase();
      return targetSet.contains(cls);
    }).toList();

    // إرسال استعمال الزمن فقط في حالة "مخصصة" وللأقسام المختارة فقط
    final List<dynamic> filteredTimetable = templateType == 'custom'
        ? timetableData.where((row) {
            if (row is! Map) return false;
            final cls = (row['Students Sets'] ??
                    row['class'] ??
                    row['القسم'] ??
                    row['classe'] ??
                    '')
                .toString()
                .trim()
                .toUpperCase();
            return targetSet.contains(cls);
          }).toList()
        : const [];

    final allClassesCount = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .length;
    if (suspendedNames.isEmpty) {
      if (selectedClasses.length == allClassesCount && allClassesCount > 0) {
        if (await DocumentPrewarmService.tryCopyPrewarmedPdf(
            cacheKey: 'weekly_${templateType}_$startDateStr',
            targetOutputPath: outputPdfPath)) return;
      } else if (selectedClasses.length == 1) {
        final safeCls =
            selectedClasses.first.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
        if (await DocumentPrewarmService.tryCopyPrewarmedPdf(
            cacheKey: 'weekly_${templateType}_${startDateStr}_$safeCls',
            targetOutputPath: outputPdfPath)) return;
      }
    }

    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'weekly_absence_sheet',
        docTitle: templateType == 'custom'
            ? 'أوراق الغياب الأسبوعية (مخصصة)'
            : 'أوراق الغياب الأسبوعية (عامة)',
        outputPdfPath: outputPdfPath,
        extraData: {
          'template_type': templateType,
          'start_date': startDateStr,
          'selected_classes': selectedClasses,
          'students': filteredStudents,
          'timetable': filteredTimetable,
          'suspended_names': suspendedNames,
        },
      );
      return;
    }

    await _executePythonGenerator(
      action: action,
      templateType: templateType,
      outputPdfPath: outputPdfPath,
      extraPayload: {
        "start_date": startDateStr,
        "selected_classes": selectedClasses,
        "students": filteredStudents,
        "timetable": filteredTimetable,
        "suspended_names": suspendedNames,
      },
    );
  }

  // 2. أوراق السماح بالدخول
  static Future<void> generateBlankAdmissionPermitPdf({
    required String outputPdfPath,
    String templateType = 'admission_permit',
    Map<String, dynamic>? studentData,
  }) async {
    if (studentData == null &&
        await DocumentPrewarmService.tryCopyPrewarmedPdf(
            cacheKey: 'blank_blank_admission_permit',
            targetOutputPath: outputPdfPath)) return;
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'blank_admission_permit',
        docTitle: 'ورقة السماح بالدخول إلى القسم',
        outputPdfPath: outputPdfPath,
        studentData: studentData,
      );
      return;
    }

    await _executePythonGenerator(
      action: "generate_admission_permit",
      templateType: templateType,
      outputPdfPath: outputPdfPath,
      extraPayload: {
        if (studentData != null) "student": studentData,
      },
    );
  }

  // 3. ورقة الفحص الطبي (التوجيه للصحة المدرسية)
  static Future<void> generateMedicalCheckupPdf({
    required String outputPdfPath,
    Map<String, dynamic>? studentData,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'medical_check',
        docTitle: 'مطبوع إجراء فحص طبي',
        outputPdfPath: outputPdfPath,
        studentData: studentData,
      );
      return;
    }

    await _executePythonGenerator(
      action: "generate_medical_checkup",
      templateType: "medical_checkup",
      outputPdfPath: outputPdfPath,
      extraPayload: {
        if (studentData != null) "student": studentData,
      },
    );
  }

  // 4. إشعار بالغياب (الأول / الثاني / الإنذار)
  static Future<void> generateAbsenceNoticePdf({
    required String outputPdfPath,
    String noticeLevel = 'first',
    List<dynamic> studentsList = const [],
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'absence_notice',
        docTitle: 'إشعار بالغياب',
        outputPdfPath: outputPdfPath,
        extraData: {
          'notice_level': noticeLevel,
          'students': studentsList,
          'is_blank': studentsList.isEmpty,
        },
      );
      return;
    }

    await _executePythonGenerator(
      action: "generate_absence_notice",
      templateType: "absence_notice",
      outputPdfPath: outputPdfPath,
      extraPayload: {
        "notice_level": noticeLevel,
        "students": studentsList,
      },
    );
  }

  // 5. التزام التلميذ وولي الأمر
  static Future<void> generateCommitmentPdf({
    required String outputPdfPath,
    Map<String, dynamic>? studentData,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'ponctuality_notice',
        docTitle: 'التزام بالمواظبة',
        outputPdfPath: outputPdfPath,
        studentData: studentData,
      );
      return;
    }

    await _executePythonGenerator(
      action: "generate_commitment",
      templateType: "commitment",
      outputPdfPath: outputPdfPath,
      extraPayload: {
        if (studentData != null) "student": studentData,
      },
    );
  }

  // 6. توليد جميع الوثائق الإدارية من البوابة (فحص طبي، إشعارات، التزامات، تقارير، لوائح...)
  static Future<void> generateAdminDocumentPdf({
    required String actionType,
    required String docTitle,
    required String outputPdfPath,
    Map<String, dynamic>? studentData,
    Map<String, dynamic> extraData = const {},
  }) async {
    if (extraData['is_blank'] == true && studentData == null) {
      if (await DocumentPrewarmService.tryCopyPrewarmedPdf(
          cacheKey: 'blank_$actionType',
          targetOutputPath: outputPdfPath)) return;
    }
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: actionType,
        docTitle: docTitle,
        outputPdfPath: outputPdfPath,
        studentData: studentData,
        extraData: extraData,
      );
      return;
    }

    await _executePythonGenerator(
      action: actionType,
      templateType: actionType,
      outputPdfPath: outputPdfPath,
      extraPayload: {
        "doc_title": docTitle,
        if (studentData != null) "student": studentData,
        ...extraData,
      },
    );
  }

  // ============================================================================
  // ====== محرك توليد الوثائق بصيغة PDF مباشرة على الهاتف (Android / iOS) =======
  // ============================================================================
  static const Set<String> _femaleNamesSet = {
    'فاطمة',
    'زهراء',
    'الزهراء',
    'مريم',
    'سارة',
    'حفصة',
    'عائشة',
    'أمينة',
    'خديجة',
    'عبلة',
    'سلمى',
    'هدى',
    'زينب',
    'أسماء',
    'آسيا',
    'حنان',
    'مليكة',
    'نعيمة',
    'حياة',
    'إحسان',
    'دعاء',
    'أميمة',
    'سناء',
    'نهيلة',
    'كوثر',
    'ابتسام',
    'سمية',
    'رقية',
    'صفاء',
    'مروة',
    'إيمان',
    'هاجر',
    'وفاء',
    'نورة',
    'لبنى',
    'شيماء',
    'سعاد',
    'نادية',
    'كريمة',
    'سميرة',
    'رشيدة',
    'لطيفة',
    'فتيحة',
    'جميلة',
    'سهام',
    'إلهام',
    'بشرى',
    'حليمة',
    'زهرة',
    'سعيدة',
    'نجاة',
    'رجاء',
    'لمياء',
    'يسرى',
    'إكرام',
    'وئام',
    'آية',
    'ملاك',
    'جنان',
    'نور',
    'غيثة',
    'هبة',
    'هديل',
    'رانية',
    'دنيا',
    'سكينة',
    'أمال',
    'آمال',
    'بثينة',
    'فردوس',
    'سلسبيل',
    'تسنيم',
    'رحمة',
    'راضية',
    'سليمة',
    'حسناء',
    'نهى',
    'ندى',
    'ريم',
    'لينا',
    'سيرين',
    'وصال',
    'منال',
  };

  static bool _detectIsFemale(String genderStr, String fullName) {
    final g = genderStr.trim().toUpperCase();
    if (g == 'F' ||
        g == 'FEMALE' ||
        g == 'FEMININ' ||
        g == 'FÉMININ' ||
        g == 'أنثى' ||
        g == 'انثى' ||
        g == 'إناث' ||
        g == 'اناث' ||
        g == 'ف') return true;
    if (g == 'M' ||
        g == 'MALE' ||
        g == 'MASCULIN' ||
        g == 'ذكر' ||
        g == 'ذكور' ||
        g == 'ذ') return false;
    if (fullName.contains('بنت')) return true;
    return fullName
        .trim()
        .split(RegExp(r'\s+'))
        .any((p) => _femaleNamesSet.contains(p));
  }

  static String _getLevelFromCode(String code) {
    if (code.trim().isEmpty) return '';
    final raw = code.trim().toUpperCase();
    if (raw.contains('2BAC') || raw.contains('2-BAC')) {
      const p = 'الثانية بكالوريا ';
      if (raw.contains('SMAF')) return '$pعلوم رياضية (أ) – خيار فرنسية';
      if (raw.contains('SMBF')) return '$pعلوم رياضية (ب) – خيار فرنسية';
      if (raw.contains('SMA')) return '$pعلوم رياضية (أ)';
      if (raw.contains('SMB')) return '$pعلوم رياضية (ب)';
      if (raw.contains('SMF') || raw.contains('SM'))
        return '$pعلوم رياضية – خيار فرنسية';
      if (raw.contains('PCF') || raw.contains('PC'))
        return '$pعلوم فيزيائية – خيار فرنسية';
      if (raw.contains('SVTF') || raw.contains('SVT'))
        return '$pعلوم الحياة والأرض';
      if (raw.contains('SEF') || raw.contains('SE')) return '$pعلوم تجريبية';
      if (raw.contains('SHF') || raw.contains('SH'))
        return '$pعلوم إنسانية – خيار فرنسية';
      if (raw.contains('SAF') ||
          raw.contains('SA') ||
          raw.contains('LAF') ||
          raw.contains('LF') ||
          raw.contains('LSH')) {
        return '$pآداب وعلوم إنسانية';
      }
      if (raw.contains('STE')) return '$pعلوم وتكنولوجيا كهربائية';
      if (raw.contains('STM')) return '$pعلوم وتكنولوجيا ميكانيكية';
      return '$p$raw';
    }
    if (raw.contains('1BAC') || raw.contains('1-BAC')) {
      const p = 'الأولى بكالوريا ';
      if (raw.contains('SMAF')) return '$pعلوم رياضية (أ) – خيار فرنسية';
      if (raw.contains('SMBF')) return '$pعلوم رياضية (ب) – خيار فرنسية';
      if (raw.contains('SMA')) return '$pعلوم رياضية (أ)';
      if (raw.contains('SMB')) return '$pعلوم رياضية (ب)';
      if (raw.contains('SMF') || raw.contains('SM') || raw.contains('MATH'))
        return '$pعلوم رياضية – خيار فرنسية';
      if (raw.contains('SEF')) return '$pعلوم تجريبية – خيار فرنسية';
      if (raw.contains('SE')) return '$pعلوم تجريبية';
      if (raw.contains('SHF') || raw.contains('SH'))
        return '$pعلوم إنسانية – خيار فرنسية';
      if (raw.contains('SAF') ||
          raw.contains('SA') ||
          raw.contains('LAF') ||
          raw.contains('LF') ||
          raw.contains('LSH')) {
        return '$pآداب وعلوم إنسانية';
      }
      if (raw.contains('STE')) return '$pعلوم وتكنولوجيا كهربائية';
      if (raw.contains('STM')) return '$pعلوم وتكنولوجيا ميكانيكية';
      return '$p$raw';
    }
    if (raw.contains('TC') || raw.startsWith('T')) {
      const p = 'الجذع المشترك ';
      if (raw.contains('CSF') || raw.contains('SF') || raw.contains('SEF'))
        return '$pالعلمي – خيار فرنسية';
      if (raw.contains('CS') || raw.contains('S')) return '$pالعلمي';
      if (raw.contains('LSHF') ||
          raw.contains('CAF') ||
          raw.contains('LAF') ||
          raw.contains('LF') ||
          raw.contains('AF')) {
        return '$pآداب وعلوم إنسانية – خيار فرنسية';
      }
      if (raw.contains('LSH') || raw.contains('CA') || raw.contains('A'))
        return '$pآداب وعلوم إنسانية';
      return '$p$raw';
    }
    return code;
  }

  static String _translateSubj(String subj) {
    final s = subj.trim().toUpperCase();
    const map = {
      'HG': 'الاجتماعيات',
      'PC': 'الفيزياء والكيمياء',
      'EPS': 'التربية البدنية',
      'FR': 'اللغة الفرنسية',
      'ANG': 'اللغة الإنجليزية',
      'MTH': 'الرياضيات',
      'SVT': 'علوم الحياة والأرض',
      'INFO': 'المعلوميات',
      'AR': 'اللغة العربية',
      'عربية': 'اللغة العربية',
      'فلسفة': 'الفلسفة',
      'ت إسلامية': 'التربية الإسلامية',
    };
    for (final e in map.entries) {
      if (s == e.key || s.contains(e.key)) return e.value;
    }
    return subj.trim();
  }

  static List<int>? _hourToMinutes(String dayStr, String hourStr) {
    final d = dayStr.toUpperCase();
    final h = hourStr.toUpperCase().trim();
    final isMorning =
        !(d.contains('_S') || d.contains('SOIR') || d.contains('مساء'));
    final isFriday = d.contains('VENDREDI') || d.contains('الجمعة');
    if (isMorning) {
      const m = {
        'H1': [480, 540],
        'H2': [540, 600],
        'H3': [600, 660],
        'H4': [660, 720],
        'H5': [720, 780]
      };
      return m[h];
    }
    if (isFriday) {
      const m = {
        'H1': [900, 960],
        'H2': [960, 1020],
        'H3': [1020, 1080],
        'H4': [1080, 1140]
      };
      return m[h];
    }
    const m = {
      'H1': [840, 900],
      'H2': [900, 960],
      'H3': [960, 1020],
      'H4': [1020, 1080],
      'H5': [1080, 1140]
    };
    return m[h];
  }

  static Map<String, String> _lookupSessionDart(List<dynamic> timetableRows,
      String className, String teacherName, String dateStr) {
    if (timetableRows.isEmpty || teacherName.trim().isEmpty)
      return {'subject': '', 'slot': ''};
    String selectedDay = '';
    try {
      final parts = dateStr.replaceAll('-', '/').split('/');
      DateTime? dt;
      if (parts.length == 3) {
        if (parts[0].length == 4) {
          dt = DateTime(
              int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
        } else {
          dt = DateTime(
              int.parse(parts[2]), int.parse(parts[1]), int.parse(parts[0]));
        }
      }
      if (dt != null) {
        const daysFr = [
          '',
          'LUNDI',
          'MARDI',
          'MERCREDI',
          'JEUDI',
          'VENDREDI',
          'SAMEDI',
          'DIMANCHE'
        ];
        selectedDay = daysFr[dt.weekday];
      }
    } catch (_) {}

    final cTarget = className.trim().toUpperCase();
    final tTarget = teacherName.trim().toLowerCase();
    String fallbackSubj = '';
    final Map<String, List<List<dynamic>>> daySlots = {};

    for (final item in timetableRows) {
      if (item is! Map) continue;
      final rCls =
          (item['Students Sets'] ?? item['class'] ?? item['القسم'] ?? '')
              .toString()
              .trim()
              .toUpperCase();
      final rTeach = (item['Teachers'] ??
              item['teacher'] ??
              item['الأستاذ'] ??
              item['اسم الاستاذ'] ??
              '')
          .toString()
          .trim()
          .toLowerCase();
      final rDay = (item['Day'] ?? item['day'] ?? item['اليوم'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      final rHour = (item['Hour'] ?? item['hour'] ?? item['التوقيت'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      final rSubj = _translateSubj(
          (item['Subject'] ?? item['subject'] ?? item['المادة'] ?? '')
              .toString());
      if (rTeach.isEmpty || (!rTeach.contains(tTarget) && tTarget != rTeach))
        continue;
      if (fallbackSubj.isEmpty && rSubj.isNotEmpty) fallbackSubj = rSubj;
      if (cTarget.isNotEmpty && rCls != cTarget) continue;
      if (rSubj.isNotEmpty) fallbackSubj = rSubj;
      if (selectedDay.isEmpty || rDay.contains(selectedDay)) {
        final rng = _hourToMinutes(rDay, rHour);
        if (rng != null) {
          daySlots.putIfAbsent(rDay, () => []).add([rng[0], rng[1], rSubj]);
        }
      }
    }

    final List<List<dynamic>> blocks = [];
    daySlots.forEach((rDay, slots) {
      slots.sort((a, b) => (a[0] as int).compareTo(b[0] as int));
      for (final s in slots) {
        if (blocks.isNotEmpty &&
            blocks.last[0] == rDay &&
            blocks.last[2] == s[0]) {
          blocks.last = [
            rDay,
            blocks.last[1],
            s[1],
            (blocks.last[3].toString().isNotEmpty ? blocks.last[3] : s[2])
          ];
        } else {
          blocks.add([rDay, s[0], s[1], s[2]]);
        }
      }
    });
    if (blocks.isEmpty) return {'subject': fallbackSubj, 'slot': ''};
    final now = DateTime.now();
    final nowMins = now.hour * 60 + now.minute;
    String fmt(int m) =>
        '${(m ~/ 60).toString().padLeft(2, '0')}h${(m % 60).toString().padLeft(2, '0')}';

    for (final b in blocks) {
      if ((b[1] as int) - 15 <= nowMins && nowMins <= (b[2] as int) + 15) {
        final s = b[3].toString();
        return {
          'subject': s.isNotEmpty ? s : fallbackSubj,
          'slot': '${fmt(b[1])}-${fmt(b[2])}'
        };
      }
    }
    final isMorning = now.hour < 13;
    final sameHalf = blocks
        .where((b) => !(b[0].toString().contains('_S')) == isMorning)
        .toList();
    final candidates = sameHalf.isNotEmpty ? sameHalf : blocks;
    candidates.sort((a, b) {
      final da =
          ((nowMins - (a[1] as int)).abs() < (nowMins - (a[2] as int)).abs())
              ? (nowMins - (a[1] as int)).abs()
              : (nowMins - (a[2] as int)).abs();
      final db =
          ((nowMins - (b[1] as int)).abs() < (nowMins - (b[2] as int)).abs())
              ? (nowMins - (b[1] as int)).abs()
              : (nowMins - (b[2] as int)).abs();
      return da.compareTo(db);
    });
    final best = candidates.first;
    final bs = best[3].toString();
    return {
      'subject': bs.isNotEmpty ? bs : fallbackSubj,
      'slot': '${fmt(best[1])}-${fmt(best[2])}'
    };
  }

  static pw.MemoryImage? _resolveLogoImage(
      Map<String, String> logoPrefs, String kind) {
    if (logoPrefs.isEmpty) return null;
    const minKw = [
      'min',
      'wizara',
      'men',
      'gov',
      'royaume',
      'maroc',
      'ministere'
    ];
    const schKw = [
      'school',
      'lycee',
      'etab',
      'inst',
      'moassasa',
      'logo2',
      'second'
    ];
    final kws = kind == 'ministry' ? minKw : schKw;

    pw.MemoryImage? tryDecode(String val) {
      final v = val.trim();
      if (v.isEmpty) return null;
      try {
        if (v.startsWith('data:image/')) {
          final idx = v.indexOf(',');
          if (idx != -1)
            return pw.MemoryImage(base64Decode(v.substring(idx + 1)));
        }
        final f = File(v);
        if (f.existsSync()) return pw.MemoryImage(f.readAsBytesSync());
        if (v.length > 100) return pw.MemoryImage(base64Decode(v));
      } catch (_) {}
      return null;
    }

    for (final entry in logoPrefs.entries) {
      final kLow = entry.key.toLowerCase();
      if (kws.any((w) => kLow.contains(w))) {
        final img = tryDecode(entry.value);
        if (img != null) return img;
      }
    }
    if (kind == 'school') {
      for (final entry in logoPrefs.entries) {
        final kLow = entry.key.toLowerCase();
        if (!minKw.any((w) => kLow.contains(w))) {
          final img = tryDecode(entry.value);
          if (img != null) return img;
        }
      }
    }
    return null;
  }

  static pw.Widget _pdfLtr(String text, {pw.TextStyle? style}) =>
      pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Text(text, style: style));

  static pw.Widget _pdfChk({bool checked = false, double size = 8.5}) {
    return pw.Container(
      width: size,
      height: size,
      margin: const pw.EdgeInsets.only(left: 4, top: 1),
      decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.black, width: 0.9)),
      child: checked
          ? pw.Center(
              child: pw.Text('×',
                  style: pw.TextStyle(
                      fontSize: size - 1.5, fontWeight: pw.FontWeight.bold)))
          : null,
    );
  }

  static pw.Widget _pdfDottedLine(
      {double height = 13, PdfColor color = PdfColors.grey700}) {
    return pw.Container(
      width: double.infinity,
      height: height,
      decoration: pw.BoxDecoration(
        border: pw.Border(
            bottom: pw.BorderSide(
                color: color, width: 0.9, style: pw.BorderStyle.dotted)),
      ),
    );
  }

  static pw.Widget _buildStandardLogoHeader(
      pw.MemoryImage? imgMin, pw.MemoryImage? imgSch,
      {double maxH = 72, double marginBottom = 6}) {
    if (imgMin == null && imgSch == null)
      return pw.SizedBox(height: marginBottom);
    if (imgMin != null && imgSch == null) {
      return pw.Container(
        margin: pw.EdgeInsets.only(bottom: marginBottom),
        alignment: pw.Alignment.center,
        child: pw.Image(imgMin, height: maxH, fit: pw.BoxFit.contain),
      );
    }
    return pw.Container(
      margin: pw.EdgeInsets.only(bottom: marginBottom),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            flex: 65,
            child: pw.Align(
              alignment: pw.Alignment.centerRight,
              child: imgMin != null
                  ? pw.Image(imgMin, height: maxH, fit: pw.BoxFit.contain)
                  : pw.SizedBox(),
            ),
          ),
          pw.Expanded(
            flex: 35,
            child: pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: imgSch != null
                  ? pw.Image(imgSch, height: maxH, fit: pw.BoxFit.contain)
                  : pw.SizedBox(),
            ),
          ),
        ],
      ),
    );
  }

  static Map<String, dynamic> _enrichStudentDart(Map<String, dynamic> st) {
    final massar = (st['code'] ?? st['massar'] ?? st['MASSAR'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    String name = (st['full_name'] ?? st['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      final last = (st['val_nasab'] ?? st['nasab'] ?? st['surname'] ?? '')
          .toString()
          .trim();
      final first = (st['val_ism'] ?? st['ism'] ?? st['firstname'] ?? '')
          .toString()
          .trim();
      name = '$last $first'.trim();
    }
    final cls = (st['class'] ?? st['classe'] ?? '').toString().trim();
    String level = (st['level'] ?? st['niveau'] ?? '').toString().trim();
    if (level.isEmpty || level.toUpperCase() == cls.toUpperCase()) {
      level = _getLevelFromCode(cls);
    }
    final isFemale =
        _detectIsFemale((st['gender'] ?? st['sexe'] ?? '').toString(), name);
    String dob = (st['birth_date'] ?? st['dob'] ?? st['date_naissance'] ?? '')
        .toString()
        .trim();
    if (dob.isNotEmpty) {
      final numDob = double.tryParse(dob.replaceAll(',', '.'));
      if (numDob != null && numDob >= 15000 && numDob <= 65000) {
        final dt = DateTime(1899, 12, 30).add(Duration(days: numDob.round()));
        dob =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
      } else {
        dob = dob.split(RegExp(r'[T\s]+')).first.trim();
        final ymd =
        RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(dob);
        if (ymd != null) {
          dob =
          '${ymd.group(3)!.padLeft(2, '0')}/${ymd.group(2)!.padLeft(2, '0')}/${ymd.group(1)}';
        } else {
          final dmy =
          RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(dob);
          if (dmy != null) {
            dob =
            '${dmy.group(1)!.padLeft(2, '0')}/${dmy.group(2)!.padLeft(2, '0')}/${dmy.group(3)}';
          }
        }
      }
    }

    final Map<String, String> tInfo = globalTuteursDb[massar] ?? {};
    String pick(List<String> keys) {
      for (final src in [st, tInfo]) {
        for (final k in keys) {
          final v = (src[k] ?? '').toString().trim();
          if (v.isNotEmpty &&
              v != 'غير متوفر' &&
              v != 'nan' &&
              v != 'None' &&
              v != '-' &&
              v != 'XXXXX') {
            return v;
          }
        }
      }
      return '';
    }

    final Set<String> phones = {};
    void collect(Map<dynamic, dynamic> src) {
      src.forEach((k, v) {
        final kl = k.toString().toLowerCase();
        if (kl.contains('phone') ||
            kl.contains('tel') ||
            kl.contains('gsm') ||
            kl.contains('هاتف')) {
          final raw = (v ?? '').toString().trim();
          if (raw.isNotEmpty &&
              raw != 'غير متوفر' &&
              raw != 'nan' &&
              raw != '-') {
            final clean = raw.replaceAll(RegExp(r'[\s\-.]'), '');
            final matches = RegExp(r'(?:\+212|0)[567]\d{8}').allMatches(clean);
            if (matches.isNotEmpty) {
              for (final m in matches) {
                phones.add(m.group(0)!);
              }
            } else {
              for (final part in raw.split(RegExp(r'[/,;،|]+'))) {
                if (part.trim().isNotEmpty && part.trim() != 'غير متوفر')
                  phones.add(part.trim());
              }
            }
          }
        }
      });
    }

    collect(st);
    collect(tInfo);

    return {
      'massar': massar,
      'name': name,
      'class': cls,
      'level': level,
      'is_female': isFemale,
      'dob': dob,
      'parent_name':
          pick(['parent_name', 'tuteur_name', 'nom_tuteur', 'اسم الولي']),
      'cin': pick([
        'cin',
        'tuteur_cin',
        'cin_tuteur',
        'ر.ب.و',
        'ر.ب.ت.و',
        'رقم البطاقة'
      ]),
      'address': pick(
          ['address', 'adresse', 'tuteur_address', 'عنوان السكن', 'العنوان']),
      'phone': phones.join(' / '),
      'student_code': pick([
        'massar_pass_eleve',
        'student_code',
        'code_eleve',
        'student_password',
        'password',
        'code_secret'
      ]),
      'tuteur_code': pick([
        'massar_pass_tuteur',
        'tuteur_code',
        'code_tuteur',
        'secret_code',
        'tuteur_password',
        'parent_code'
      ]),
    };
  }

// ============================================================================
// ====== محرك توليد الوثائق PDF على الهاتف بخط Amiri (مطابق لبايثون) ========
// ============================================================================
  static Future<void> _generateMobileDartPdf({
    required String actionType,
    required String docTitle,
    required String outputPdfPath,
    Map<String, dynamic>? studentData,
    Map<String, dynamic> extraData = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final String schoolName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';
    final String directorate = (prefs.getString('saved_region_info') ??
            prefs.getString('school_region') ??
            '')
        .replaceAll('المديرية الإقليمية', '')
        .replaceAll('إقليم', '')
        .replaceAll(':', '')
        .trim();
    final String cityName = directorate.isNotEmpty ? directorate : 'بوجدور';

    final now = DateTime.now();
    final String defaultYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String schoolYear = (extraData['school_year'] ??
            prefs.getString('school_year') ??
            defaultYear)
        .toString();
    final String noticeDate = (extraData['notice_date'] ??
            '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}')
        .toString();
    final String secondaryDate =
        (extraData['secondary_date'] ?? noticeDate).toString();
    final String currentTimeStr =
        '${now.hour.toString().padLeft(2, '0')}h${now.minute.toString().padLeft(2, '0')}';
    final String teacherName = (extraData['teacher'] ?? '').toString().trim();
    final String semester =
        (extraData['semester'] ?? 'الأولى').toString().trim();
    final String selectedClass =
        (extraData['selected_class'] ?? '').toString().trim();
    final bool isBlank = extraData['is_blank'] == true;
    final List<dynamic> timetableRows = (extraData['timetable'] is List)
        ? List<dynamic>.from(extraData['timetable'])
        : globalTimetableRows;

    final Map<String, String> logoPrefs =
    await _collectResolvedLogoPrefs(prefs);
    final pw.MemoryImage? imgMin = _resolveLogoImage(logoPrefs, 'ministry');
    final pw.MemoryImage? imgSch = _resolveLogoImage(logoPrefs, 'school');

    final cachedFonts =
        await TimetableFontService.getPdfFonts() as Map<String, pw.Font>;
    final pw.Font fontRegular = cachedFonts['regular']!;
    final pw.Font fontBold = cachedFonts['bold']!;

    final List<dynamic> rawStudents = [];
    if (studentData != null)
      rawStudents.add(Map<String, dynamic>.from(studentData));
    if (extraData['students'] is List) {
      for (final item in (extraData['students'] as List)) {
        if (item is Map) rawStudents.add(Map<String, dynamic>.from(item));
      }
    }
    final List<dynamic> enrichedStudents = rawStudents
        .map((e) => _enrichStudentDart(Map<String, dynamic>.from(e as Map)))
        .toList();

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
    );

    const String eqDots = '...................................';

    pw.Widget banner(String title,
        {double fontSize = 15, double vPad = 4, double bottomMargin = 12}) {
      return pw.Container(
        width: double.infinity,
        margin: pw.EdgeInsets.only(bottom: bottomMargin),
        padding: pw.EdgeInsets.symmetric(vertical: vPad),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromInt(0xFFD3D3D3),
          border: pw.Border.all(color: PdfColors.black, width: 1.2),
        ),
        child: pw.Center(
          child: pw.Text(title,
              style: pw.TextStyle(
                  fontSize: fontSize, fontWeight: pw.FontWeight.bold)),
        ),
      );
    }

// 1. أوراق السماح بالدخول (4 بطاقات في صفحة A4)
    if (actionType == 'blank_admission_permit') {
      final list = enrichedStudents.isNotEmpty
          ? enrichedStudents
          : List.generate(4, (_) => <String, dynamic>{});
      for (int i = 0; i < list.length; i += 4) {
        final chunk =
            list.sublist(i, (i + 4 > list.length) ? list.length : i + 4);
        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(18),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              children: chunk.map((st) {
                final nm = (st['name'] ?? '').toString();
                final cls = (st['class'] ?? '').toString();
                return pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(bottom: 10),
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                        border:
                            pw.Border.all(color: PdfColors.black, width: 1.2)),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(schoolName,
                                style: pw.TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: pw.FontWeight.bold)),
                            pw.Text('ورقة السماح بالدخول إلى القسم',
                                style: pw.TextStyle(
                                    fontSize: 12,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfLtr('السنة: $schoolYear',
                                style: const pw.TextStyle(fontSize: 9)),
                          ],
                        ),
                        pw.Text(
                            'يُسمح للتلميذ(ة): ${nm.isNotEmpty ? nm : eqDots}      القسم: ${cls.isNotEmpty ? cls : '................'}',
                            style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(
                            'بالالتحاق بقسمه(ا) يوم: ........................ على الساعة: ..............   السبب: ....................................',
                            style: const pw.TextStyle(fontSize: 10)),
                        pw.Align(
                          alignment: pw.Alignment.centerLeft,
                          child: pw.Text('خاتم وتوقيع الحارس العام للخارجية:',
                              style: pw.TextStyle(
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ));
      }
    }
// 2. ورقة الغياب الأسبوعي (أفقية - مطابقة تماماً لتنسيق بايثون من اليمين إلى اليسار)
    else if (actionType == 'weekly_absence_sheet') {
      final classes = (extraData['selected_classes'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          [];
      final bool isCustomMode =
          (extraData['template_type'] ?? 'standard').toString() == 'custom';
      final startStr = (extraData['start_date'] ?? noticeDate).toString();
      final Set<String> suspendedSet =
          ((extraData['suspended_names'] as List?) ?? const [])
              .map((e) => e.toString().trim().toLowerCase())
              .where((s) => s.isNotEmpty)
              .toSet();
      DateTime startDt = now;
      try {
        final p = startStr.replaceAll('/', '-').split('-');
        if (p.length == 3) {
          startDt = p[0].length == 4
              ? DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]))
              : DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
        }
      } catch (_) {}

      const daysAr = [
        'الإثنين',
        'الثلاثاء',
        'الأربعاء',
        'الخميس',
        'الجمعة',
        'السبت'
      ];
      const monthsAr = {
        1: 'يناير',
        2: 'فبراير',
        3: 'مارس',
        4: 'أبريل',
        5: 'ماي',
        6: 'يونيو',
        7: 'يوليوز',
        8: 'غشت',
        9: 'شتنبر',
        10: 'أكتوبر',
        11: 'نونبر',
        12: 'دجنبر',
      };
      const daily8Slots = [
        ['H1_M', '9-8'],
        ['H2_M', '10-9'],
        ['H3_M', '11-10'],
        ['H4_M', '12-11'],
        ['H1_S', '15-14'],
        ['H2_S', '16-15'],
        ['H3_S', '17-16'],
        ['H4_S', '18-17'],
      ];

      String formatTeacherSurname(String raw) {
        final cleaned = raw
            .replaceAll(RegExp(r'\([^)]*\)'), '')
            .replaceAll('()', '')
            .trim();
        if (cleaned.isEmpty || cleaned == '-') return '';
        final parts = cleaned.split(RegExp(r'\s+'));
        if (parts.length == 1) return 'ذ.$cleaned';
        if (parts.length == 2) return 'ذ.${parts[1]}';
        if (['أيت', 'ايت', 'بن', 'ولد', 'آيت'].contains(parts[0]))
          return 'ذ.${parts[0]} ${parts[1]}';
        if (['بن', 'أيت', 'ايت'].contains(parts[parts.length - 2]))
          return 'ذ.${parts[parts.length - 2]} ${parts[parts.length - 1]}';
        return 'ذ.${parts[parts.length - 2]} ${parts[parts.length - 1]}';
      }

      for (final cls in classes) {
        final clsStuds = enrichedStudents
            .where((s) =>
                s['class'].toString().trim().toUpperCase() ==
                cls.trim().toUpperCase())
            .toList();
        final List<dynamic> rowsList = [
          ...clsStuds.map((e) => Map<String, dynamic>.from(e as Map)),
          {'name': ''}, // سطر إضافي فارغ في الأسفل مثل بايثون
        ];

        // استخراج استعمال الزمن الخاص بالقسم في النمط المخصص
        final Map<String, Map<String, String>> teachersGrid = {
          for (final d in daysAr) d: {}
        };
        if (isCustomMode) {
          for (final r in timetableRows) {
            if (r is! Map) continue;
            final rCls = (r['Students Sets'] ?? r['class'] ?? r['القسم'] ?? '')
                .toString()
                .trim()
                .toUpperCase();
            if (rCls != cls.trim().toUpperCase()) continue;
            final dRaw = (r['Day'] ?? r['day'] ?? '').toString().trim();
            final hRaw = (r['Hour'] ?? r['hour'] ?? '').toString().trim();
            final tRaw =
                (r['Teachers'] ?? r['teacher'] ?? '').toString().trim();
            final dParts = dRaw.split('_');
            final dEng = dParts[0].toLowerCase();
            final period = dParts.length > 1 ? dParts[1].toUpperCase() : 'M';
            const dMap = {
              'lundi': 'الإثنين',
              'mardi': 'الثلاثاء',
              'mercredi': 'الأربعاء',
              'jeudi': 'الخميس',
              'vendredi': 'الجمعة',
              'samedi': 'السبت',
            };
            if (dMap.containsKey(dEng)) {
              teachersGrid[dMap[dEng]!]!['${hRaw}_$period'] = tRaw;
            }
          }
        }

        final Map<String, List<List<String>>> activeSlotsPerDay = {};
        final List<String> activeDays = [];
        for (int i = 0; i < daysAr.length; i++) {
          final dAr = daysAr[i];
          if (!isCustomMode) {
            activeSlotsPerDay[dAr] =
                daily8Slots.map((e) => List<String>.from(e)).toList();
            activeDays.add(dAr);
          } else {
            final slots = <List<String>>[];
            for (final s in daily8Slots) {
              if ((teachersGrid[dAr]?[s[0]] ?? '').isNotEmpty) {
                slots.add(List<String>.from(s));
              }
            }
            if (dAr == 'السبت' && slots.isEmpty) continue;
            if (slots.isEmpty) slots.add(['dummy', '-']);
            activeSlotsPerDay[dAr] = slots;
            activeDays.add(dAr);
          }
        }

        final bool hasSuspendedInClass = clsStuds.any((s) =>
            suspendedSet.contains((s['name'] ?? '').toString().trim().toLowerCase()));
        int maxLen = 10;
        for (final s in clsStuds) {
          final l = (s['name'] ?? '').toString().length;
          if (l > maxLen) maxLen = l;
        }
        final double nameColW = (maxLen * 3.8).clamp(85.0, 145.0);
        final double availH = hasSuspendedInClass ? 415.0 : 455.0;
        final double rowH = (availH / (rowsList.length + 3)).clamp(8.5, 18.0);

        // بناء أعمدة الجدول من اليمين إلى اليسار ثم قلبها لتظهر RTL داخل pw.Table
        final List<double> rtlWidths = [15.0, nameColW];
        for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
          final dAr = activeDays[dIdx];
          rtlWidths.add(11.0); // عمود رقم التلميذ الباهت بجانب اليوم
          for (int s = 0; s < activeSlotsPerDay[dAr]!.length; s++) {
            rtlWidths.add(rowH.clamp(9.5, 13.5));
          }
          if (dIdx < activeDays.length - 1)
            rtlWidths.add(4.0); // فاصل أبيض بين الأيام
        }
        final List<double> reversedWidths = rtlWidths.reversed.toList();
        final Map<int, pw.TableColumnWidth> ltrColWidths = {};
        for (int k = 0; k < reversedWidths.length; k++) {
          ltrColWidths[k] = pw.FixedColumnWidth(reversedWidths[k]);
        }

        pw.Widget cellBox(
          String txt, {
          double? h,
          bool bold = false,
          double fs = 8.0,
          PdfColor? bg,
          PdfColor? fg,
          pw.Alignment align = pw.Alignment.center,
          bool vertical = false,
          bool noBorders = false,
          bool thickRight = false,
        }) {
          return pw.Container(
            height: h,
            alignment: align,
            padding: align == pw.Alignment.centerRight
                ? const pw.EdgeInsets.only(right: 3)
                : null,
            decoration: pw.BoxDecoration(
              color: bg,
              border: noBorders
                  ? null
                  : pw.Border(
                      top: const pw.BorderSide(
                          color: PdfColors.black, width: 0.6),
                      bottom: const pw.BorderSide(
                          color: PdfColors.black, width: 0.6),
                      left: const pw.BorderSide(
                          color: PdfColors.black, width: 0.6),
                      right: pw.BorderSide(
                          color: PdfColors.black,
                          width: thickRight ? 1.6 : 0.6),
                    ),
            ),
            child: vertical
                ? pw.Transform.rotateBox(
                    angle: 1.5708,
                    child: pw.Text(txt,
                        style: pw.TextStyle(
                            fontSize: fs,
                            fontWeight: bold
                                ? pw.FontWeight.bold
                                : pw.FontWeight.normal,
                            color: fg)),
                  )
                : pw.Text(txt,
                    style: pw.TextStyle(
                        fontSize: fs,
                        fontWeight:
                            bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                        color: fg)),
          );
        }

        // 1. صف العناوين (الأيام + الساعات)
        final List<pw.Widget> hdrRtl = [
          cellBox('رت',
              h: 30, bold: true, fs: 8.5, bg: PdfColor.fromInt(0xFFE0E0E0)),
          cellBox('اسم التلميذ',
              h: 30, bold: true, fs: 8.5, bg: PdfColor.fromInt(0xFFE0E0E0)),
        ];
        for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
          final dAr = activeDays[dIdx];
          final dt = startDt.add(Duration(days: daysAr.indexOf(dAr)));
          final mName = monthsAr[dt.month] ?? '';
          final slots = activeSlotsPerDay[dAr]!;
          final String dayTitle = slots.length <= 2
              ? dAr
              : (slots.length == 3
                  ? '$dAr ${dt.day} ${mName.length > 3 ? mName.substring(0, 3) : mName}'
                  : '$dAr ${dt.day} $mName');

          hdrRtl.add(cellBox('', h: 30, noBorders: true)); // فوق عمود الترقيم
          for (int sIdx = 0; sIdx < slots.length; sIdx++) {
            final bool isAfterBreak = slots[sIdx][0].contains('_S') &&
                sIdx > 0 &&
                slots[sIdx - 1][0].contains('_M');
            final bool isFirstSlot = (sIdx == 0);
            final bool isLastSlot = (sIdx == slots.length - 1);
            hdrRtl.add(
              pw.Column(
                children: [
                  pw.Container(
                    height: 13,
                    alignment: pw.Alignment.center,
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromInt(0xFFE0E0E0),
                      border: pw.Border(
                        top: const pw.BorderSide(
                            color: PdfColors.black, width: 0.6),
                        bottom: const pw.BorderSide(
                            color: PdfColors.black, width: 0.6),
                        right: isFirstSlot
                            ? const pw.BorderSide(
                                color: PdfColors.black, width: 0.6)
                            : pw.BorderSide.none,
                        left: isLastSlot
                            ? const pw.BorderSide(
                                color: PdfColors.black, width: 0.6)
                            : pw.BorderSide.none,
                      ),
                    ),
                    child: pw.Text(
                      sIdx == (slots.length ~/ 2) ? dayTitle : '',
                      style: pw.TextStyle(
                          fontSize: 7.0, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  cellBox(slots[sIdx][1],
                      h: 17,
                      bold: true,
                      fs: 6.5,
                      bg: PdfColor.fromInt(0xFFF5F5F5),
                      vertical: true,
                      thickRight: isAfterBreak),
                ],
              ),
            );
          }

          if (dIdx < activeDays.length - 1)
            hdrRtl.add(cellBox('', h: 30, noBorders: true));
        }

        // 2. صفوف التلاميذ
        final List<pw.TableRow> studentTableRows = [];
        for (int rIdx = 0; rIdx < rowsList.length; rIdx++) {
          final stName = (rowsList[rIdx]['name'] ?? '').toString();
          final isSusp = stName.isNotEmpty &&
              suspendedSet.contains(stName.trim().toLowerCase());
          final PdfColor? suspBg = isSusp ? PdfColor.fromInt(0xFFE5E7EB) : null;
          final numStr = stName.isNotEmpty ? '${rIdx + 1}' : '';
          final retDisplay = isSusp ? '$numStr*' : numStr;
          final List<pw.Widget> rowRtl = [
            cellBox(retDisplay,
                h: rowH, bold: true, fs: isSusp ? 6.8 : 7.5, bg: suspBg),
            cellBox(stName,
                h: rowH,
                bold: isSusp,
                fs: 7.8,
                bg: suspBg,
                align: pw.Alignment.centerRight),
          ];
          for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
            final dAr = activeDays[dIdx];
            final slots = activeSlotsPerDay[dAr]!;
            rowRtl
                .add(cellBox(numStr, h: rowH, fs: 6.5, fg: PdfColors.grey600));
            for (int sIdx = 0; sIdx < slots.length; sIdx++) {
              final bool isAfterBreak = slots[sIdx][0].contains('_S') &&
                  sIdx > 0 &&
                  slots[sIdx - 1][0].contains('_M');
              rowRtl.add(cellBox('', h: rowH, thickRight: isAfterBreak));
            }
            if (dIdx < activeDays.length - 1)
              rowRtl.add(cellBox('', h: rowH, noBorders: true));
          }
          studentTableRows.add(pw.TableRow(children: rowRtl.reversed.toList()));
        }

        // 3. صف عدد المتغيبين
        final List<pw.Widget> absRtl = [
          cellBox('', h: 13, bg: PdfColor.fromInt(0xFFE0E0E0)),
          cellBox('عدد المتغيبين',
              h: 13, bold: true, fs: 7.5, bg: PdfColor.fromInt(0xFFE0E0E0)),
        ];
        for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
          final slots = activeSlotsPerDay[activeDays[dIdx]]!;
          absRtl.add(cellBox('', h: 13, noBorders: true));
          for (int sIdx = 0; sIdx < slots.length; sIdx++) {
            final bool isAfterBreak = slots[sIdx][0].contains('_S') &&
                sIdx > 0 &&
                slots[sIdx - 1][0].contains('_M');
            absRtl.add(cellBox('', h: 13, thickRight: isAfterBreak));
          }
          if (dIdx < activeDays.length - 1)
            absRtl.add(cellBox('', h: 13, noBorders: true));
        }

        // 4. صف توقيعات الأساتذة
        final List<pw.Widget> sigRtl = [
          cellBox('', h: 24, bg: PdfColor.fromInt(0xFFE0E0E0)),
          cellBox('توقيعات الأساتذة',
              h: 24, bold: true, fs: 7.5, bg: PdfColor.fromInt(0xFFE0E0E0)),
        ];
        for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
          final dAr = activeDays[dIdx];
          final slots = activeSlotsPerDay[dAr]!;
          sigRtl.add(cellBox('', h: 24, noBorders: true));
          for (int sIdx = 0; sIdx < slots.length; sIdx++) {
            final bool isAfterBreak = slots[sIdx][0].contains('_S') &&
                sIdx > 0 &&
                slots[sIdx - 1][0].contains('_M');
            final tSurname = isCustomMode
                ? formatTeacherSurname(teachersGrid[dAr]?[slots[sIdx][0]] ?? '')
                : '';
            sigRtl.add(cellBox(tSurname,
                h: 24,
                bold: true,
                fs: 6.2,
                fg: PdfColors.grey700,
                vertical: true,
                thickRight: isAfterBreak));
          }
          if (dIdx < activeDays.length - 1)
            sigRtl.add(cellBox('', h: 24, noBorders: true));
        }

        // 5. صف يوجهون إلى الإدارة (دمج حصص الصباح في خانة وحصص المساء في خانة مثل بايثون)
        final List<pw.Widget> adminRtl = [
          cellBox('', h: 15, bg: PdfColor.fromInt(0xFFE0E0E0)),
          cellBox('يوجهون إلى الإدارة',
              h: 15, bold: true, fs: 7.5, bg: PdfColor.fromInt(0xFFE0E0E0)),
        ];
        for (int dIdx = 0; dIdx < activeDays.length; dIdx++) {
          final slots = activeSlotsPerDay[activeDays[dIdx]]!;
          adminRtl.add(cellBox('', h: 15, noBorders: true));
          for (int sIdx = 0; sIdx < slots.length; sIdx++) {
            final bool isAfterBreak = slots[sIdx][0].contains('_S') &&
                sIdx > 0 &&
                slots[sIdx - 1][0].contains('_M');
            final bool isFirst = (sIdx == 0);
            final bool isLast = (sIdx == slots.length - 1);
            adminRtl.add(
              pw.Container(
                height: 15,
                decoration: pw.BoxDecoration(
                  border: pw.Border(
                    top:
                        const pw.BorderSide(color: PdfColors.black, width: 0.6),
                    right: isFirst
                        ? const pw.BorderSide(
                            color: PdfColors.black, width: 0.6)
                        : (isAfterBreak
                            ? const pw.BorderSide(
                                color: PdfColors.black, width: 1.6)
                            : pw.BorderSide.none),
                    left: isLast
                        ? const pw.BorderSide(
                            color: PdfColors.black, width: 0.6)
                        : pw.BorderSide.none,
                  ),
                ),
              ),
            );
          }
          if (dIdx < activeDays.length - 1)
            adminRtl.add(cellBox('', h: 15, noBorders: true));
        }

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              children: [
                // الترويسة العلوية المطابقة لبايثون (القسم يميناً - العنوان وسطاً - المستوى يساراً)
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Container(
                      color: PdfColor.fromInt(0xFFE0E0E0),
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: _pdfLtr(cls,
                          style: pw.TextStyle(
                              fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                    ),
                    pw.Text(
                      'ورقة الغياب الأسبوعية  -  $schoolName${directorate.isNotEmpty ? '  -  $directorate' : ''}  -  $schoolYear',
                      style: pw.TextStyle(
                          fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Container(
                      color: PdfColor.fromInt(0xFFE0E0E0),
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: pw.Text(_getLevelFromCode(cls),
                          style: pw.TextStyle(
                              fontSize: 9.0, fontWeight: pw.FontWeight.bold)),
                    ),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Table(
                  columnWidths: ltrColWidths,
                  children: [
                    pw.TableRow(children: hdrRtl.reversed.toList()),
                    ...studentTableRows,
                    pw.TableRow(children: absRtl.reversed.toList()),
                    pw.TableRow(children: sigRtl.reversed.toList()),
                    pw.TableRow(children: adminRtl.reversed.toList()),
                  ],
                ),
                if (hasSuspendedInClass) ...[
                  pw.SizedBox(height: 3),
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.only(top: 2),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                          top: pw.BorderSide(
                              color: PdfColors.grey700, width: 0.6)),
                    ),
                    child: pw.Text(
                      'ملاحظة هامة: التلاميذ المشار إليهم أعلاه، موضوع مسطرة تتبع إداري وتربوي جارية (مواظبة / سلوك / تسوية وضعية)؛ يُمنع السماح لهم بولوج القسم إلا بعد الإدلاء ببطاقة الدخول المؤشر عليها من الإدارة. كما نُذكّر بأن جميع التقارير وساعات التغيب والملاحظات المسجلة تُضمَّن رسمياً وبصفة دائمة في الملف المدرسي للتلميذ، وتُحال على مجلس القسم لترتيب كافة الآثار التربوية والتقويمية والتأديبية الجاري بها العمل طبقاً للنظام الداخلي والمذكرات الوزارية المنظمة.',
                      style: pw.TextStyle(
                        fontSize: rowsList.length <= 28
                            ? 6.4
                            : (rowsList.length <= 36 ? 5.8 : 5.2),
                        fontWeight: pw.FontWeight.bold,
                      ),
                      textAlign: pw.TextAlign.justify,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ));
      }
    }

// 3. التقرير السلوكي / التأديبي (تلميذان في ورقة أفقية A4)
    else if (actionType == 'disciplinary_report') {
      final List<dynamic> items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;

      pw.Widget buildSlip(Map<String, dynamic>? rawSt) {
        final bool blankSlip = isBlank || rawSt == null;
        final Map<String, dynamic> st = rawSt ?? const {};

        final String nm = blankSlip ? '' : (st['name'] ?? '').toString();
        final String cls = blankSlip ? '' : (st['class'] ?? '').toString();
        final String apogee = blankSlip ? '' : (st['massar'] ?? '').toString();
        final String phone = blankSlip ? '' : (st['phone'] ?? '').toString();
        final bool isF = !blankSlip && (st['is_female'] == true);
        final String stWord =
            blankSlip ? 'التلميذ(ة)' : (isF ? 'التلميذة' : 'التلميذ');
        final String signWord =
            blankSlip ? 'وتوقيعه(ا)' : (isF ? 'وتوقيعها' : 'وتوقيعه');
        final sess =
            _lookupSessionDart(timetableRows, cls, teacherName, noticeDate);
        final String dDisp = blankSlip ? '' : noticeDate;
        final String timePart = blankSlip ? '' : 'على الساعة $currentTimeStr';

        const behPairs = [
          [
            'ارتكاب سلوك عدواني أو ممارسة العنف أو التلفظ بالسب.',
            'السخرية أو الاستهزاء داخل القسم.'
          ],
          [
            'إتلاف أو تخريب ممتلكات المؤسسة أو تجهيزات القسم.',
            'ارتداء لباس يخالف النظام الداخلي للمؤسسة.'
          ],
          ['غياب دائم / تأخرات متكررة.', 'النوم أثناء الحصة رغم التنبيه.'],
          [
            'مغادرة المقعد دون إذن أو رفض تغيير مكان الجلوس.',
            'تناول الطعام أو مضغ العلكة أثناء الحصة.'
          ],
          [
            'رفض الامتثال لتعليمات الأستاذ أو إنجاز الواجبات.',
            'رمي الأوراق أو الأشياء داخل القسم.'
          ],
          [
            'التحدث أو إحداث الفوضى بما يعرقل السير العادي.',
            'عدم إحضار الأدوات والإهمال المتكرر.'
          ],
          [
            'استعمال الهاتف المحمول أو أي جهاز إلكتروني.',
            'نقطة متدنية في المادة.'
          ],
        ];

        pw.Widget header = (imgMin == null && imgSch == null)
            ? pw.Column(children: [
          pw.Text('تقرير سلوكي',
              style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                  decoration: pw.TextDecoration.underline)),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text('الموسم الدراسي : ',
                    style: pw.TextStyle(
                        fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                _pdfLtr(schoolYear,
                    style: pw.TextStyle(
                        fontSize: 8.5, fontWeight: pw.FontWeight.bold))
              ]),
        ])
            : (imgMin != null && imgSch == null)
            ? pw.Column(children: [
          pw.Image(imgMin, height: 48, fit: pw.BoxFit.contain),
          pw.SizedBox(height: 2),
          pw.Text('تقرير سلوكي',
              style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                  decoration: pw.TextDecoration.underline)),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text('الموسم الدراسي : ',
                    style: pw.TextStyle(
                        fontSize: 7.5,
                        fontWeight: pw.FontWeight.bold)),
                _pdfLtr(schoolYear,
                    style: pw.TextStyle(
                        fontSize: 7.5,
                        fontWeight: pw.FontWeight.bold))
              ]),
        ])
            : pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Expanded(
                      flex: 37,
                      child: imgMin != null
                          ? pw.Align(
                              alignment: pw.Alignment.centerRight,
                              child: pw.Image(imgMin,
                                  height: 52, fit: pw.BoxFit.contain))
                          : pw.SizedBox()),
                  pw.Expanded(
                      flex: 29,
                      child: pw.Column(children: [
                        pw.Text('تقرير سلوكي',
                            style: pw.TextStyle(
                                fontSize: 14,
                                fontWeight: pw.FontWeight.bold,
                                decoration: pw.TextDecoration.underline)),
                        pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.center,
                            children: [
                              pw.Text('الموسم الدراسي : ',
                                  style: pw.TextStyle(
                                      fontSize: 7.5,
                                      fontWeight: pw.FontWeight.bold)),
                              _pdfLtr(schoolYear,
                                  style: pw.TextStyle(
                                      fontSize: 7.5,
                                      fontWeight: pw.FontWeight.bold))
                            ]),
                      ])),
                  pw.Expanded(
                      flex: 34,
                      child: imgSch != null
                          ? pw.Align(
                              alignment: pw.Alignment.centerLeft,
                              child: pw.Image(imgSch,
                                  height: 52, fit: pw.BoxFit.contain))
                          : pw.SizedBox()),
                ],
              );

        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            header,
            pw.SizedBox(height: 3),
            pw.Row(children: [
              pw.Expanded(
                  flex: 35,
                  child: pw.Text('الأستاذ(ة): $teacherName',
                      style: pw.TextStyle(
                          fontSize: 9.2, fontWeight: pw.FontWeight.bold))),
              pw.Expanded(
                  flex: 32,
                  child: pw.Text('المادة: ${sess['subject']}',
                      style: pw.TextStyle(
                          fontSize: 9.2, fontWeight: pw.FontWeight.bold))),
              pw.Expanded(
                  flex: 33,
                  child: pw.Align(
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Text('الحصة : ${sess['slot']}',
                          style: pw.TextStyle(
                              fontSize: 9.2, fontWeight: pw.FontWeight.bold)))),
            ]),
            pw.Text(
                'إلى السيد(ة) الحارس العام للخارجية :\nأحيطكم علما أن $stWord :',
                style: pw.TextStyle(
                    fontSize: 9.2, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 2),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 1),
              columnWidths: const {
                0: pw.FlexColumnWidth(42),
                1: pw.FlexColumnWidth(24),
                2: pw.FlexColumnWidth(34)
              },
              children: [
                pw.TableRow(children: [
                  pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(nm,
                          style: pw.TextStyle(
                              fontSize: 9.5, fontWeight: pw.FontWeight.bold))),
                  pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text('القسم: $cls',
                          style: pw.TextStyle(
                              fontSize: 9, fontWeight: pw.FontWeight.bold))),
                  pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Row(children: [
                        pw.Text('رقم المسار: ',
                            style: pw.TextStyle(
                                fontSize: 8.8, fontWeight: pw.FontWeight.bold)),
                        _pdfLtr(apogee,
                            style: pw.TextStyle(
                                fontSize: 8.8, fontWeight: pw.FontWeight.bold))
                      ])),
                ])
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Text('يرجى وضع علامة على السلوك المعني:',
                style:
                    pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey700, width: 0.7),
              columnWidths: const {
                0: pw.FlexColumnWidth(1),
                1: pw.FlexColumnWidth(1)
              },
              children: behPairs
                  .map((pair) => pw.TableRow(
                      children: pair
                          .map((txt) => pw.Padding(
                                padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 3, vertical: 2),
                                child: pw.Row(
                                    crossAxisAlignment:
                                        pw.CrossAxisAlignment.start,
                                    children: [
                                      _pdfChk(size: 7.5),
                                      pw.Expanded(
                                          child: pw.Text(txt,
                                              style: const pw.TextStyle(
                                                  fontSize: 7.7))),
                                    ]),
                              ))
                          .toList()))
                  .toList(),
            ),
            pw.SizedBox(height: 3),
            pw.Text('أخرى (تفاصيل إضافية):',
                style: pw.TextStyle(
                    fontSize: 8.8, fontWeight: pw.FontWeight.bold)),
            pw.Expanded(
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
                children: List.generate(8, (_) => _pdfDottedLine(height: 10)),
              ),
            ),
            pw.Text('الإجراء المقترح:',
                style:
                    pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            pw.Row(children: [
              _pdfChk(size: 7.5),
              pw.Text('توجيه إنذار شفهي.  ',
                  style: pw.TextStyle(
                      fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
              _pdfChk(size: 7.5),
              pw.Text('تحرير التزام $signWord.  ',
                  style: pw.TextStyle(
                      fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
              _pdfChk(size: 7.5),
              pw.Expanded(
                  child: pw.Text('استدعاء ولي الأمر $phone',
                      style: pw.TextStyle(
                          fontSize: 7.6, fontWeight: pw.FontWeight.bold))),
            ]),
            pw.Row(children: [
              _pdfChk(size: 7.5),
              pw.Text('الإحالة على المجلس التأديبي لاتخاذ القرار المناسب.',
                  style: pw.TextStyle(
                      fontSize: 8.2, fontWeight: pw.FontWeight.bold))
            ]),
            pw.Row(children: [
              _pdfChk(size: 7.5),
              pw.Text('أخرى: ',
                  style: pw.TextStyle(
                      fontSize: 8.2, fontWeight: pw.FontWeight.bold)),
              pw.Expanded(child: _pdfDottedLine(height: 8))
            ]),
            pw.SizedBox(height: 6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('حرر في $cityName بتاريخ : $dDisp $timePart',
                          style: pw.TextStyle(
                              fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                      pw.SizedBox(height: 12),
                      pw.Text('ختم وتوقيع الحارس العام',
                          style: pw.TextStyle(
                              fontSize: 9, fontWeight: pw.FontWeight.bold)),
                    ]),
                pw.Text('توقيع الأستاذ(ة)',
                    style: pw.TextStyle(
                        fontSize: 9, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.SizedBox(height: 57),
          ],
        );
      }

      for (int i = 0; i < items.length; i += 2) {
        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Expanded(child: buildSlip(items[i])),
                pw.SizedBox(width: 22),
                pw.Expanded(
                    child: (i + 1 < items.length)
                        ? buildSlip(items[i + 1])
                        : pw.SizedBox()),
              ],
            ),
          ),
        ));
      }
    }
// 4. التقرير التربوي الجماعي (A4 عمودي)
    else if (actionType == 'collective_educational_report') {
      final String effClass = selectedClass.isNotEmpty
          ? selectedClass
          : (enrichedStudents.isNotEmpty
              ? enrichedStudents.first['class'].toString()
              : '');
      final sess =
          _lookupSessionDart(timetableRows, effClass, teacherName, noticeDate);
      final int n = isBlank ? 0 : enrichedStudents.length;
      final bool useTwoCols = isBlank || n == 0 || n > 12;
      final int rowsCount =
          (isBlank || n == 0) ? 12 : (useTwoCols ? (n / 2).ceil() : n);
      final listItems = (isBlank || n == 0)
          ? List.generate(24, (_) => {'name': '', 'phone': ''})
          : enrichedStudents;
      final double rowH = useTwoCols
          ? (240 / rowsCount).clamp(11.0, 17.0)
          : (230 / rowsCount).clamp(14.0, 22.0);
      final double tblFont = n > 44 ? 7.2 : 8.2;

      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(16, 10, 16, 14),
        build: (_) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _buildStandardLogoHeader(imgMin, imgSch,
                  maxH: 50, marginBottom: 2),
              pw.Center(
                  child: pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                pw.Text('الموسم الدراسي: ',
                    style: pw.TextStyle(
                        fontSize: 9, fontWeight: pw.FontWeight.bold)),
                _pdfLtr(schoolYear,
                    style: pw.TextStyle(
                        fontSize: 9, fontWeight: pw.FontWeight.bold))
              ])),
              pw.SizedBox(height: 2),
              banner(
                  'تقرير تربوي جماعي حول عدم الالتزام بالأدوات والواجبات الدراسية',
                  fontSize: 11.5,
                  vPad: 2.5,
                  bottomMargin: 3),
              pw.Text(
                  'بناءً على مقتضيات النظام الداخلي للمؤسسات التعليمية، وخاصة البنود المتعلقة بواجب المواظبة واحترام القواعد التنظيمية والأدوات واللوازم المدرسية، واستناداً إلى المذكرات التنظيمية الصادرة عن وزارة التربية الوطنية والرامية إلى ترسيخ الانضباط داخل الفضاء المدرسي وضمان السير العادي للتعلمات.',
                  style: const pw.TextStyle(fontSize: 8.5),
                  textAlign: pw.TextAlign.justify),
              pw.SizedBox(height: 3),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.black, width: 1),
                children: [
                  pw.TableRow(children: [
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2.5),
                        child: pw.Text(
                            'الأستاذ(ة): ${teacherName.isNotEmpty ? teacherName : '....................'}',
                            style: pw.TextStyle(
                                fontSize: 8.8,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2.5),
                        child: pw.Text(
                            'المادة: ${sess['subject']!.isNotEmpty ? sess['subject'] : '..............'}',
                            style: pw.TextStyle(
                                fontSize: 8.8,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2.5),
                        child: pw.Text(
                            'الحصة: ${sess['slot']!.isNotEmpty ? sess['slot'] : '..............'}',
                            style: pw.TextStyle(
                                fontSize: 8.8,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2.5),
                        child: pw.Text(
                            'القسم: ${effClass.isNotEmpty ? effClass : '............'}',
                            style: pw.TextStyle(
                                fontSize: 8.8,
                                fontWeight: pw.FontWeight.bold))),
                  ])
                ],
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                  'حرّر هذا التقرير قصد الإشارة إلى سلوك أو وضعية غير تربوية جماعية ملاحظة لدى مجموعة من التلاميذ (ات) خلال الحصص الدراسية، كما هو مبين في اللائحة المرفقة أدناه.',
                  style: const pw.TextStyle(fontSize: 8.5)),
              pw.Text('موضوع التقرير (المخالفات المرصودة):',
                  style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      decoration: pw.TextDecoration.underline)),
              pw.Table(
                border:
                    pw.TableBorder.all(color: PdfColors.grey700, width: 0.7),
                children: [
                  pw.TableRow(children: [
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text('(a) عدم إحضار دفتر الدروس.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text(
                              '(b) عدم إحضار الأدوات أو الآلة الحاسبة العلمية.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                  ]),
                  pw.TableRow(children: [
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text(
                              '(c) عدم كتابة الدروس أو كتابتها بشكل غير منظم.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text('(d) الإهمال المتكرر داخل القسم.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                  ]),
                  pw.TableRow(children: [
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text('(e) استعمال لون واحد فقط دون تنظيم.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Row(children: [
                          _pdfChk(size: 7),
                          pw.Text('(f) السلوك غير اللائق / عدم الانضباط.',
                              style: const pw.TextStyle(fontSize: 8))
                        ])),
                  ]),
                ],
              ),
              pw.SizedBox(height: 2),
              pw.Text('وقد تم توجيه التلاميذ والتلميذات في مناسبات سابقة عبر:',
                  style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                      decoration: pw.TextDecoration.underline)),
              pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('تنبيه شفوي',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('تنبيه كتابي',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('ملاحظة داخل الدفتر',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('استدعاء ولي الأمر',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                  ]),
              pw.Text('الإجراء المقترح:',
                  style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                      decoration: pw.TextDecoration.underline)),
              pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('توجيه إنذار شفهي',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('توبيخ كتابي',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('استدعاء ولي الأمر',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                    pw.Row(children: [
                      _pdfChk(size: 7),
                      pw.Text('أخرى: ................',
                          style: const pw.TextStyle(fontSize: 8))
                    ]),
                  ]),
              pw.SizedBox(height: 2),
              pw.Text(
                  'اللائحة المرفقة بأسماء التلاميذ المعنيين (${isBlank ? '......' : n}):',
                  style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      decoration: pw.TextDecoration.underline)),
              if (!useTwoCols)
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(6),
                    1: pw.FlexColumnWidth(42),
                    2: pw.FlexColumnWidth(13),
                    3: pw.FlexColumnWidth(13),
                    4: pw.FlexColumnWidth(26)
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          pw.BoxDecoration(color: PdfColor.fromInt(0xFFE6E6E6)),
                      children: [
                        'ر.ت',
                        'الاسم الكامل للتلميذ(ة)',
                        'رمز المخالفة',
                        'إجراء ولي الأمر',
                        'رقم هاتف الولي'
                      ]
                          .map((h) => pw.Padding(
                              padding: const pw.EdgeInsets.all(2),
                              child: pw.Center(
                                  child: pw.Text(h,
                                      style: pw.TextStyle(
                                          fontSize: 8,
                                          fontWeight: pw.FontWeight.bold)))))
                          .toList(),
                    ),
                    ...List.generate(
                        rowsCount,
                        (i) => pw.TableRow(children: [
                              pw.Container(
                                  height: rowH,
                                  alignment: pw.Alignment.center,
                                  child: pw.Text('${i + 1}',
                                      style: pw.TextStyle(
                                          fontSize: tblFont,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Container(
                                  height: rowH,
                                  alignment: pw.Alignment.centerRight,
                                  padding: const pw.EdgeInsets.only(right: 4),
                                  child: pw.Text(
                                      listItems[i]['name'].toString(),
                                      style: pw.TextStyle(
                                          fontSize: tblFont,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.SizedBox(height: rowH),
                              pw.SizedBox(height: rowH),
                              pw.Container(
                                  height: rowH,
                                  alignment: pw.Alignment.center,
                                  child: _pdfLtr(
                                      listItems[i]['phone'].toString(),
                                      style: pw.TextStyle(
                                          fontSize: tblFont - 0.5))),
                            ])),
                  ],
                )
              else
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(3),
                    1: pw.FlexColumnWidth(24),
                    2: pw.FlexColumnWidth(5),
                    3: pw.FlexColumnWidth(4),
                    4: pw.FlexColumnWidth(12),
                    5: pw.FixedColumnWidth(8),
                    6: pw.FlexColumnWidth(3),
                    7: pw.FlexColumnWidth(24),
                    8: pw.FlexColumnWidth(5),
                    9: pw.FlexColumnWidth(4),
                    10: pw.FlexColumnWidth(12),
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          pw.BoxDecoration(color: PdfColor.fromInt(0xFFE6E6E6)),
                      children: [
                        'ر.ت',
                        'الاسم الكامل للتلميذ(ة)',
                        'المخالفة',
                        'الولي',
                        'رقم الهاتف',
                        '',
                        'ر.ت',
                        'الاسم الكامل للتلميذ(ة)',
                        'المخالفة',
                        'الولي',
                        'رقم الهاتف'
                      ]
                          .map((h) => pw.Container(
                              color: h.isEmpty ? PdfColors.white : null,
                              padding: const pw.EdgeInsets.all(1.5),
                              child: pw.Center(
                                  child: pw.Text(h,
                                      style: pw.TextStyle(
                                          fontSize: 6.5,
                                          fontWeight: pw.FontWeight.bold)))))
                          .toList(),
                    ),
                    ...List.generate(rowsCount, (i) {
                      final st1 = listItems[i];
                      final idx2 = i + rowsCount;
                      final st2 = idx2 < listItems.length
                          ? listItems[idx2]
                          : {'name': '', 'phone': ''};
                      return pw.TableRow(children: [
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i + 1}',
                                style: pw.TextStyle(
                                    fontSize: tblFont - 0.8,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 2),
                            child: pw.Text(st1['name'].toString(),
                                style: pw.TextStyle(
                                    fontSize: tblFont - 0.8,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st1['phone'].toString(),
                                style: const pw.TextStyle(fontSize: 6.2))),
                        pw.Container(color: PdfColors.white, height: rowH),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text(
                                (isBlank || st2['name'].toString().isNotEmpty)
                                    ? '${idx2 + 1}'
                                    : '',
                                style: pw.TextStyle(
                                    fontSize: tblFont - 0.8,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 2),
                            child: pw.Text(st2['name'].toString(),
                                style: pw.TextStyle(
                                    fontSize: tblFont - 0.8,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st2['phone'].toString(),
                                style: const pw.TextStyle(fontSize: 6.2))),
                      ]);
                    }),
                  ],
                ),
              pw.SizedBox(height: 3),
              pw.Text('رأي الحراسة العامة:',
                  style: pw.TextStyle(
                      fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
              ...List.generate(
                  n > 40 ? 3 : 5, (_) => _pdfDottedLine(height: 10)),
              pw.SizedBox(height: 6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('ختم وتوقيع الحارس العام',
                      style: pw.TextStyle(
                          fontSize: 9.2, fontWeight: pw.FontWeight.bold)),
                  pw.Text('توقيع الأستاذ(ة)',
                      style: pw.TextStyle(
                          fontSize: 9.2, fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.Spacer(),
              pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                      'حرر في $cityName بتاريخ : $noticeDate على الساعة $currentTimeStr',
                      style: pw.TextStyle(
                          fontSize: 8.2, fontWeight: pw.FontWeight.bold))),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.only(top: 2),
                decoration: const pw.BoxDecoration(
                    border: pw.Border(
                        top: pw.BorderSide(
                            color: PdfColors.grey400, width: 0.7))),
                child: pw.Center(
                    child: pw.Text(
                        'مع الحرص على عدم حرمان التلميذ(ة) من متابعة الحصة الدراسية (المرجع: المذكرة الوزارية 94)',
                        style: pw.TextStyle(
                            fontSize: 7.5, fontWeight: pw.FontWeight.bold))),
              ),
            ],
          ),
        ),
      ));
    }
// 5. لائحة التلاميذ (A4 عمودي - عمود واحد أو عمودين تلقائياً)
    else if (actionType == 'student_list_sheet') {
      final String bannerTitle =
          (extraData['custom_list_title'] ?? docTitle).toString();
      final int n = isBlank ? 0 : enrichedStudents.length;
      final bool useTwoCols = !isBlank && n > 36;
      final int rowsCount =
          (isBlank || n == 0) ? 32 : (useTwoCols ? (n / 2).ceil() : n);
      final items = (isBlank || n == 0)
          ? List.generate(32, (_) => {'class': '', 'name': '', 'phone': ''})
          : enrichedStudents;
      final double rowH = useTwoCols
          ? (640 / rowsCount).clamp(11.0, 17.0)
          : (640 / rowsCount).clamp(15.0, 24.0);
      final double fSize = useTwoCols ? 7.2 : (n <= 20 ? 9.5 : 8.5);

      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(18, 12, 18, 57),
        build: (_) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            children: [
              _buildStandardLogoHeader(imgMin, imgSch,
                  maxH: 56, marginBottom: 4),
              banner(bannerTitle, fontSize: 13.5, vPad: 4, bottomMargin: 6),
              if (!useTwoCols)
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(5),
                    1: pw.FlexColumnWidth(13),
                    2: pw.FlexColumnWidth(32),
                    3: pw.FlexColumnWidth(24),
                    4: pw.FlexColumnWidth(10),
                    5: pw.FlexColumnWidth(16),
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          pw.BoxDecoration(color: PdfColor.fromInt(0xFFD1D5DB)),
                      children: [
                        'ر.ت',
                        'القسم',
                        'الاسم الكامل للتلميذ(ة)',
                        'رقم الهاتف',
                        'تم الاتصال',
                        'توقيع التلميذ'
                      ]
                          .map((h) => pw.Container(
                              height: 19,
                              alignment: pw.Alignment.center,
                              child: pw.Text(h,
                                  style: pw.TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: pw.FontWeight.bold))))
                          .toList(),
                    ),
                    ...List.generate(rowsCount, (i) {
                      final st = items[i];
                      return pw.TableRow(children: [
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i + 1}',
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st['class'].toString(),
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 4),
                            child: pw.Text(st['name'].toString(),
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st['phone'].toString(),
                                style: pw.TextStyle(
                                    fontSize: fSize - 0.5,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                      ]);
                    }),
                  ],
                )
              else
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(3),
                    1: pw.FlexColumnWidth(6),
                    2: pw.FlexColumnWidth(17),
                    3: pw.FlexColumnWidth(12),
                    4: pw.FlexColumnWidth(4),
                    5: pw.FlexColumnWidth(7),
                    6: pw.FixedColumnWidth(8),
                    7: pw.FlexColumnWidth(3),
                    8: pw.FlexColumnWidth(6),
                    9: pw.FlexColumnWidth(17),
                    10: pw.FlexColumnWidth(12),
                    11: pw.FlexColumnWidth(4),
                    12: pw.FlexColumnWidth(7),
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          pw.BoxDecoration(color: PdfColor.fromInt(0xFFD1D5DB)),
                      children: [
                        'ر.ت',
                        'القسم',
                        'الاسم الكامل',
                        'رقم الهاتف',
                        'اتصال',
                        'توقيع التلميذ',
                        '',
                        'ر.ت',
                        'القسم',
                        'الاسم الكامل',
                        'رقم الهاتف',
                        'اتصال',
                        'توقيع التلميذ'
                      ]
                          .map((h) => pw.Container(
                              color: h.isEmpty ? PdfColors.white : null,
                              height: 22,
                              alignment: pw.Alignment.center,
                              child: pw.Text(h,
                                  textAlign: pw.TextAlign.center,
                                  style: pw.TextStyle(
                                      fontSize: 6.2,
                                      fontWeight: pw.FontWeight.bold))))
                          .toList(),
                    ),
                    ...List.generate(rowsCount, (i) {
                      final st1 = items[i];
                      final idx2 = i + rowsCount;
                      final st2 = idx2 < items.length
                          ? items[idx2]
                          : {'class': '', 'name': '', 'phone': ''};
                      return pw.TableRow(children: [
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i + 1}',
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st1['class'].toString(),
                                style: pw.TextStyle(fontSize: fSize - 0.5))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 2),
                            child: pw.Text(st1['name'].toString(),
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st1['phone'].toString(),
                                style: const pw.TextStyle(fontSize: 6.2))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                        pw.Container(color: PdfColors.white, height: rowH),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text(
                                st2['name'].toString().isNotEmpty
                                    ? '${idx2 + 1}'
                                    : '',
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st2['class'].toString(),
                                style: pw.TextStyle(fontSize: fSize - 0.5))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 2),
                            child: pw.Text(st2['name'].toString(),
                                style: pw.TextStyle(
                                    fontSize: fSize,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: _pdfLtr(st2['phone'].toString(),
                                style: const pw.TextStyle(fontSize: 6.2))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                      ]);
                    }),
                  ],
                ),
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('حرر ب$cityName بتاريخ: $noticeDate',
                      style: pw.TextStyle(
                          fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  pw.Text('خاتم وتوقيع الحارس العام',
                      style: pw.TextStyle(
                          fontSize: 10, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ],
          ),
        ),
      ));
    }
// 6. طلب إجراء فحص طبي (مطابق لبايثون)
    else if (actionType == 'medical_check') {
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final b = isBlank || rawSt == null;
        final Map<String, dynamic> st = rawSt ?? const {};

        final sWord = b
            ? 'التلميذ(ة)'
            : (st['is_female'] == true ? 'التلميذة' : 'التلميذ');
        final infoRows = [
          [
            'الاسم الكامل',
            b
                ? eqDots
                : (st['name'].toString().isNotEmpty ? st['name'] : eqDots),
            false
          ],
          [
            'تاريخ الازدياد',
            b ? eqDots : (st['dob'].toString().isNotEmpty ? st['dob'] : eqDots),
            true
          ],
          [
            'الرقم الوطني',
            b
                ? eqDots
                : (st['massar'].toString().isNotEmpty ? st['massar'] : eqDots),
            true
          ],
          [
            'المستوى',
            b
                ? eqDots
                : (st['level'].toString().isNotEmpty ? st['level'] : eqDots),
            false
          ],
          [
            'القسم',
            b
                ? eqDots
                : (st['class'].toString().isNotEmpty ? st['class'] : eqDots),
            true
          ],
          ['السنة الدراسية', schoolYear, true],
        ];
        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(34),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 90, marginBottom: 8),
                banner('طلب إجراء فحص طبي',
                    fontSize: 16, vPad: 5, bottomMargin: 16),
                pw.Text(
                    'إلى السيد(ة) : ...................................................',
                    style: pw.TextStyle(
                        fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Text('سلام تام بوجود مولانا الإمام،',
                    style: pw.TextStyle(
                        fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Text('الرجاء أن تتفضلوا بفحص $sWord :',
                    style: pw.TextStyle(
                        fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 12),
                pw.Center(
                  child: pw.Table(
                    columnWidths: const {
                      0: pw.FixedColumnWidth(95),
                      1: pw.FixedColumnWidth(16),
                      2: pw.FixedColumnWidth(230)
                    },
                    children: infoRows
                        .map((r) => pw.TableRow(children: [
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 3),
                                  child: pw.Text(r[0].toString(),
                                      style: pw.TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 3),
                                  child: pw.Center(
                                      child: pw.Text(':',
                                          style: pw.TextStyle(
                                              fontSize: 12.5,
                                              fontWeight:
                                                  pw.FontWeight.bold)))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 3),
                                  child: r[2] == true
                                      ? _pdfLtr(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: pw.FontWeight.bold))
                                      : pw.Text(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: pw.FontWeight.bold))),
                            ]))
                        .toList(),
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 190),
                    child: pw.Text('مع جزيل الشكر والتقدير.',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 8),
                pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 190),
                    child: pw.Text(
                        'حرر ب$cityName بتاريخ : $noticeDate على الساعة $currentTimeStr',
                        style: pw.TextStyle(
                            fontSize: 11.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 10),
                pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 290),
                    child: pw.Text('الخاتم والتوقيع',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 57),
                pw.Container(
                  width: double.infinity,
                  height: 155,
                  padding: const pw.EdgeInsets.all(8),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.black, width: 1.3),
                      left: pw.BorderSide(color: PdfColors.black, width: 1.3),
                      right: pw.BorderSide(color: PdfColors.black, width: 1.3),
                    ),
                  ),
                  child: pw.Text('إطار خاص بالمستشفى',
                      style: pw.TextStyle(
                          fontSize: 12, fontWeight: pw.FontWeight.bold)),
                ),
              ],
            ),
          ),
        ));
      }
    }
// 7. إشعار بالغياب / إشعار بعدم الالتحاق (مع بطاقة تعهد ولي الأمر أسفل الصفحة)
    else if (actionType == 'absence_notice' ||
        actionType == 'non_attendance_notice') {
      final bannerTitle = actionType == 'absence_notice'
          ? 'إشعار بالغياب'
          : 'إشعار بعدم الالتحاق';
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final bool hasSt = rawSt != null;
        final Map<String, dynamic> st = rawSt ?? const {};
        final isF = hasSt && st['is_female'] == true;
        final sWord = !hasSt ? 'التلميذ(ة)' : (isF ? 'التلميذة' : 'التلميذ');
        final sName = !hasSt
            ? eqDots
            : (st['name'].toString().isNotEmpty
                ? st['name'].toString()
                : eqDots);
        final sCls = !hasSt
            ? eqDots
            : (st['class'].toString().isNotEmpty
                ? st['class'].toString()
                : eqDots);
        final sMassar = !hasSt
            ? eqDots
            : (st['massar'].toString().isNotEmpty
                ? st['massar'].toString()
                : eqDots);
        final pName = (!hasSt || isBlank)
            ? eqDots
            : (st['parent_name'].toString().isNotEmpty
                ? st['parent_name'].toString()
                : eqDots);
        final cin = (!hasSt || isBlank)
            ? eqDots
            : (st['cin'].toString().isNotEmpty ? st['cin'].toString() : eqDots);
        final addr = (!hasSt || isBlank)
            ? eqDots
            : (st['address'].toString().isNotEmpty
                ? st['address'].toString()
                : eqDots);
        final ph = (!hasSt || isBlank)
            ? eqDots
            : (st['phone'].toString().isNotEmpty
                ? st['phone'].toString()
                : eqDots);

        String body;
        if (actionType == 'absence_notice') {
          body = !hasSt
              ? 'يؤسف إدارة المؤسسة إخباركم أن ابنكم/ابنتكم يتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابه(ا) للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفه(ا) وبدء إجراءات التشطيب عليه(ا) من اللوائح وفق المسطرة الإدارية الجاري بها العمل.'
              : (isF
                  ? 'يؤسف إدارة المؤسسة إخباركم أن ابنتكم تتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابها للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفها وبدء إجراءات التشطيب عليها من اللوائح وفق المسطرة الإدارية الجاري بها العمل.'
                  : 'يؤسف إدارة المؤسسة إخباركم أن ابنكم يتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابه للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفه وبدء إجراءات التشطيب عليه من اللوائح وفق المسطرة الإدارية الجاري بها العمل.');
        } else {
          body = !hasSt
              ? 'يؤسف إدارة المؤسسة إخباركم أن ابنكم/ابنتكم لم يلتحق(ت) بالدراسة منذ بداية الموسم الحالي $schoolYear. لذا، يتوجب عليكم اصطحابه(ا) للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقه(ا) خلال الأجل القانوني، فسيتم التشطيب عليه(ا) من اللوائح وفق المسطرة الإدارية الجاري بها العمل.'
              : (isF
                  ? 'يؤسف إدارة المؤسسة إخباركم أن ابنتكم لم تلتحق بالدراسة منذ بداية الموسم الحالي $schoolYear. لذا، يتوجب عليكم اصطحابها للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقها خلال الأجل القانوني، فسيتم التشطيب عليها من اللوائح وفق المسطرة الإدارية الجاري بها العمل.'
                  : 'يؤسف إدارة المؤسسة إخباركم أن ابنكم لم يلتحق بالدراسة منذ بداية الموسم الحالي $schoolYear. لذا، يتوجب عليكم اصطحابه للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقه خلال الأجل القانوني، فسيتم التشطيب عليه من اللوائح وفق المسطرة الإدارية الجاري بها العمل.');
        }

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(40, 18, 40, 57),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 88, marginBottom: 4),
                banner(bannerTitle, fontSize: 15.5, vPad: 4, bottomMargin: 18),
                pw.Center(
                    child: pw.Text('من مدير $schoolName',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 8),
                pw.Text('إلى السيد(ة) : $pName',
                    style: pw.TextStyle(
                        fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.Table(
                    columnWidths: const {
                      0: pw.FixedColumnWidth(110),
                      1: pw.FixedColumnWidth(14),
                      2: pw.FixedColumnWidth(220)
                    },
                    children: [
                      ['ولي أمر $sWord', sName, false],
                      ['القسم', sCls, true],
                      ['رقم مسار', sMassar, true],
                    ]
                        .map((r) => pw.TableRow(children: [
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2),
                                  child: pw.Text(r[0].toString(),
                                      style: pw.TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Center(
                                  child: pw.Text(':',
                                      style: pw.TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2),
                                  child: r[2] == true
                                      ? _pdfLtr(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: pw.FontWeight.bold))
                                      : pw.Text(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: pw.FontWeight.bold))),
                            ]))
                        .toList(),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Text('     $body',
                    style: pw.TextStyle(
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                        lineSpacing: 3.5),
                    textAlign: pw.TextAlign.justify),
                pw.SizedBox(height: 8),
                pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Text('وبه وجب الإخبار والسلام.',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 10),
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                          'حرر ب$cityName بتاريخ: $noticeDate على الساعة $currentTimeStr',
                          style: pw.TextStyle(
                              fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                      pw.Text('ختم وتوقيع المدير :',
                          style: pw.TextStyle(
                              fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    ]),
                pw.Spacer(),
                pw.Container(
                  width: double.infinity,
                  height: 4,
                  margin: const pw.EdgeInsets.only(bottom: 14),
                  decoration: const pw.BoxDecoration(
                      border: pw.Border(
                          top:
                              pw.BorderSide(color: PdfColors.black, width: 1.5),
                          bottom: pw.BorderSide(
                              color: PdfColors.black, width: 1.5))),
                ),
                pw.Text('أنا الموقع(ة) أسفله، ولي أمر $sWord : $sName',
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Row(children: [
                  pw.Expanded(
                      flex: 58,
                      child: pw.Text('اسم الولي : $pName',
                          style: pw.TextStyle(
                              fontSize: 11.5, fontWeight: pw.FontWeight.bold))),
                  pw.Expanded(
                      flex: 42,
                      child: pw.Row(children: [
                        pw.Text('رقم ب.ت.و : ',
                            style: pw.TextStyle(
                                fontSize: 11.5,
                                fontWeight: pw.FontWeight.bold)),
                        _pdfLtr(cin,
                            style: pw.TextStyle(
                                fontSize: 11.5, fontWeight: pw.FontWeight.bold))
                      ])),
                ]),
                pw.Row(children: [
                  pw.Expanded(
                      flex: 58,
                      child: pw.Text('مقر السكن : $addr',
                          style: pw.TextStyle(
                              fontSize: 11.5, fontWeight: pw.FontWeight.bold))),
                  pw.Expanded(
                      flex: 42,
                      child: pw.Row(children: [
                        pw.Text('رقم الهاتف : ',
                            style: pw.TextStyle(
                                fontSize: 11.5,
                                fontWeight: pw.FontWeight.bold)),
                        _pdfLtr(ph,
                            style: pw.TextStyle(
                                fontSize: 11, fontWeight: pw.FontWeight.bold))
                      ])),
                ]),
                pw.SizedBox(height: 8),
                pw.Text(
                    'أشهد أنني اطلعت على موضوع الإشعار أعلاه، وأتعهد بما يلي :',
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold)),
                ...List.generate(4, (_) => _pdfDottedLine(height: 18)),
                pw.SizedBox(height: 10),
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('تاريخ التوقيع : ............................',
                          style: pw.TextStyle(
                              fontSize: 12, fontWeight: pw.FontWeight.bold)),
                      pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 50),
                          child: pw.Text('اسم وتوقيع ولي الأمر :',
                              style: pw.TextStyle(
                                  fontSize: 12,
                                  fontWeight: pw.FontWeight.bold))),
                    ]),
              ],
            ),
          ),
        ));
      }
    }
// 8. إشعار بالانقطاع / إشعار بالتشطيب
    else if (actionType == 'interruption_notice' ||
        actionType == 'strikeoff_notice') {
      final bannerTitle = actionType == 'interruption_notice'
          ? 'إشعار بالانقطاع'
          : 'إشعار بالتشطيب';
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final b = isBlank || rawSt == null;
        final Map<String, dynamic> st = rawSt ?? const {};

        final isF = !b && st['is_female'] == true;
        final childWord = b
            ? 'ابنكم/ابنتكم ، التلميذ(ة)'
            : (isF ? 'ابنتكم ، التلميذة' : 'ابنكم ، التلميذ');
        final secD =
            b ? eqDots : (secondaryDate.isNotEmpty ? secondaryDate : eqDots);
        final bodyBottom = actionType == 'interruption_notice'
            ? (b
                ? 'قد انقطع(ت) عن متابعة دراسته(ا) بدون أي مبرر قانوني، وذلك من يوم : $eqDots إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوه(ا) إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمه(ا) من سجلات المؤسسة.'
                : (isF
                    ? 'قد انقطعت عن متابعة دراستها بدون أي مبرر قانوني، وذلك من يوم : $secD إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوها إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمها من سجلات المؤسسة.'
                    : 'قد انقطع عن متابعة دراسته بدون أي مبرر قانوني، وذلك من يوم : $secD إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوه إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمه من سجلات المؤسسة.'))
            : 'قد تم التشطيب على ${b ? 'اسمه(ا)' : (isF ? 'اسمها' : 'اسمه')} من سجلات المؤسسة، بتاريخ : $secD. وذلك وفقا للمسطرة الإدارية الجاري بها العمل في شأن الانقطاع عن الدراسة.';

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(42, 34, 42, 57),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 82, marginBottom: 14),
                banner(bannerTitle, fontSize: 17, vPad: 5, bottomMargin: 20),
                pw.Center(
                    child: pw.Text('من مدير $schoolName',
                        style: pw.TextStyle(
                            fontSize: 13.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 12),
                pw.Text(
                    'إلى السيد(ة) : ${(b || isBlank) ? eqDots : (st['parent_name'].toString().isNotEmpty ? st['parent_name'] : eqDots)}',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 14),
                pw.Text('وبعد، يؤسفني أن أخبركم أن $childWord :',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 12),
                pw.Center(
                  child: pw.Table(
                    columnWidths: const {
                      0: pw.FixedColumnWidth(105),
                      1: pw.FixedColumnWidth(15),
                      2: pw.FixedColumnWidth(230)
                    },
                    children: [
                      [
                        'الاسم الكامل',
                        b
                            ? eqDots
                            : (st['name'].toString().isNotEmpty
                                ? st['name']
                                : eqDots),
                        false
                      ],
                      [
                        'الرقم الوطني',
                        b
                            ? eqDots
                            : (st['massar'].toString().isNotEmpty
                                ? st['massar']
                                : eqDots),
                        true
                      ],
                      [
                        'المستوى',
                        b
                            ? eqDots
                            : (st['level'].toString().isNotEmpty
                                ? st['level']
                                : eqDots),
                        false
                      ],
                      [
                        'القسم',
                        b
                            ? eqDots
                            : (st['class'].toString().isNotEmpty
                                ? st['class']
                                : eqDots),
                        true
                      ],
                      ['السنة الدراسية', schoolYear, true],
                      [
                        'رقم ولي الأمر',
                        (b || isBlank)
                            ? eqDots
                            : (st['phone'].toString().isNotEmpty
                                ? st['phone']
                                : eqDots),
                        true
                      ],
                    ]
                        .map((r) => pw.TableRow(children: [
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 3),
                                  child: pw.Text(r[0].toString(),
                                      style: pw.TextStyle(
                                          fontSize: 13,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Center(
                                  child: pw.Text(':',
                                      style: pw.TextStyle(
                                          fontSize: 13,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 3),
                                  child: r[2] == true
                                      ? _pdfLtr(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 13,
                                              fontWeight: pw.FontWeight.bold))
                                      : pw.Text(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 13,
                                              fontWeight: pw.FontWeight.bold))),
                            ]))
                        .toList(),
                  ),
                ),
                pw.SizedBox(height: 18),
                pw.Text('     $bodyBottom',
                    style: pw.TextStyle(
                        fontSize: 13.5,
                        fontWeight: pw.FontWeight.bold,
                        lineSpacing: 5),
                    textAlign: pw.TextAlign.justify),
                pw.SizedBox(height: 22),
                pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 210),
                    child: pw.Text('وبه وجب الإخبار والسلام.',
                        style: pw.TextStyle(
                            fontSize: 13.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 28),
                pw.Text(
                    'حرر ب$cityName بتاريخ : $noticeDate على الساعة $currentTimeStr',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 24),
                pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 55),
                        child: pw.Text('خاتم وتوقيع المدير',
                            style: pw.TextStyle(
                                fontSize: 13.5,
                                fontWeight: pw.FontWeight.bold)))),
              ],
            ),
          ),
        ));
      }
    }
// 9. التزام بالمواظبة / التزام بحسن السلوك
    else if (actionType == 'ponctuality_notice' ||
        actionType == 'good_behavior_notice') {
      final bannerTitle = actionType == 'ponctuality_notice'
          ? 'إلتزام بالمواظبة'
          : 'إلتزام بحسن السلوك';
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final bool hasSt = rawSt != null;
        final b = !hasSt;
        final Map<String, dynamic> st = rawSt ?? const {};

        final isF = hasSt && st['is_female'] == true;
        final sWord = b ? 'التلميذ(ة)' : (isF ? 'التلميذة' : 'التلميذ');
        final childW = b ? 'ابني/ابنتي' : (isF ? 'ابنتي' : 'ابني');
        final ha = b ? 'ه/ها' : (isF ? 'ها' : 'ه');
        final anha = b ? 'عنه/عنها' : (isF ? 'عنها' : 'عنه');
        final fiha = b ? 'فيه/فيها' : (isF ? 'فيها' : 'فيه');

        final pledges = actionType == 'ponctuality_notice'
            ? [
                '1) مراقبة وتتبع مواظبة $childW على الحصص الدراسية.',
                '2) الاستجابة الفورية لكل استدعاء من طرف إدارة المؤسسة في حالة تغيب$ha أو تأخر$ha أو عدم انضباط$ha.',
                '3) الموافقة على كل الإجراءات الإدارية والتربوية التي قد تتخذها الإدارة في حق$ha في حالة عدم احترام$ha لمقتضيات النظام الداخلي للمؤسسة.',
              ]
            : [
                '1) مراقبة وتتبع سلوك $childW ومدى احترام$ha للقانون الداخلي للمؤسسة.',
                '2) تحمل كامل المسؤولية المترتبة $anha أي سلوك غير تربوي يصدر $anha.',
                '3) تعويض كل إتلاف أو تخريب أو ضرر يتسبب $fiha، بصفة فردية أو جماعية.',
                '4) الموافقة على كل الإجراءات الإدارية والتربوية التي قد تتخذها الإدارة في حق$ha في حالة عدم احترام$ha لمقتضيات القانون الداخلي للمؤسسة.',
              ];

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(40, 26, 40, 34),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 88, marginBottom: 8),
                banner(bannerTitle, fontSize: 17, vPad: 5, bottomMargin: 16),
                pw.Text(
                    'أنا الموقع(ة) أسفله، السيد(ة) : ${(b || isBlank) ? eqDots : (st['parent_name'].toString().isNotEmpty ? st['parent_name'] : eqDots)}',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.Row(children: [
                  pw.Text('الحامل(ة) لرقم ب.ت.و : ',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  _pdfLtr(
                      (b || isBlank)
                          ? eqDots
                          : (st['cin'].toString().isNotEmpty
                              ? st['cin'].toString()
                              : eqDots),
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold))
                ]),
                pw.Text('ولي أمر $sWord :',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.Table(
                    columnWidths: const {
                      0: pw.FixedColumnWidth(110),
                      1: pw.FixedColumnWidth(16),
                      2: pw.FixedColumnWidth(220)
                    },
                    children: [
                      [
                        'الاسم الكامل',
                        b
                            ? eqDots
                            : (st['name'].toString().isNotEmpty
                                ? st['name']
                                : eqDots),
                        false
                      ],
                      [
                        'الرقم الوطني',
                        b
                            ? eqDots
                            : (st['massar'].toString().isNotEmpty
                                ? st['massar']
                                : eqDots),
                        true
                      ],
                      [
                        'المستوى',
                        b
                            ? eqDots
                            : (st['level'].toString().isNotEmpty
                                ? st['level']
                                : eqDots),
                        false
                      ],
                      [
                        'القسم',
                        b
                            ? eqDots
                            : (st['class'].toString().isNotEmpty
                                ? st['class']
                                : eqDots),
                        true
                      ],
                      ['السنة الدراسية', schoolYear, true],
                      [
                        'رقم هاتف الولي',
                        (b || isBlank)
                            ? eqDots
                            : (st['phone'].toString().isNotEmpty
                                ? st['phone']
                                : eqDots),
                        true
                      ],
                    ]
                        .map((r) => pw.TableRow(children: [
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2),
                                  child: pw.Text(r[0].toString(),
                                      style: pw.TextStyle(
                                          fontSize: 13,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Center(
                                  child: pw.Text(':',
                                      style: pw.TextStyle(
                                          fontSize: 13,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2),
                                  child: r[2] == true
                                      ? _pdfLtr(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 13,
                                              fontWeight: pw.FontWeight.bold))
                                      : pw.Text(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 13,
                                              fontWeight: pw.FontWeight.bold))),
                            ]))
                        .toList(),
                  ),
                ),
                pw.SizedBox(height: 12),
                pw.Text('أتعهد بالالتزام بما يلي :',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                ...pledges.map((pl) => pw.Padding(
                      padding: const pw.EdgeInsets.only(right: 12, bottom: 6),
                      child: pw.Text(pl,
                          style: pw.TextStyle(
                              fontSize: 13,
                              fontWeight: pw.FontWeight.bold,
                              lineSpacing: 3)),
                    )),
                pw.SizedBox(height: 16),
                pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Text(
                        'حرر ب$cityName بتاريخ $noticeDate على الساعة $currentTimeStr',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 14),
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 1.3),
                  children: [
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Center(
                              child: pw.Text('اسم وتوقيع ولي الأمر',
                                  style: pw.TextStyle(
                                      fontSize: 13,
                                      fontWeight: pw.FontWeight.bold)))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Center(
                              child: pw.Text('خاتم وتوقيع الحارس العام',
                                  style: pw.TextStyle(
                                      fontSize: 13,
                                      fontWeight: pw.FontWeight.bold)))),
                    ]),
                    pw.TableRow(children: [
                      pw.SizedBox(height: 108),
                      pw.SizedBox(height: 108)
                    ]),
                  ],
                ),
              ],
            ),
          ),
        ));
      }
    }
// 10. قصاصات القن السري (18 قصاصة اقتصادية في كل صفحة A4)
    else if (actionType == 'student_code_slips' ||
        actionType == 'tuteur_code_slips') {
      final isStudent = actionType == 'student_code_slips';
      final slipTitle = isStudent
          ? 'القن السري للتلميذ (مسار متمدرس)'
          : 'القن السري لولي الأمر (مسار أولياء)';
      final codeLabel =
          isStudent ? 'القن السري للتلميذ:' : 'الرمز السري لولي الأمر:';
      final footerMsg = isStudent
          ? 'المرجو حفظ هذا القن السري للولوج لفضاء المتمدرس'
          : 'المرجو حفظ هذا الرمز السري للولوج لخدمة مسار أولياء';

      final Map<String, List<dynamic>> byClass = {};
      for (int i = 0; i < enrichedStudents.length; i++) {
        final s = Map<String, dynamic>.from(enrichedStudents[i]);
        s['_seq'] = i + 1;
        final c = s['class'].toString().isNotEmpty
            ? s['class'].toString()
            : 'غير محدد';
        byClass.putIfAbsent(c, () => []).add(s);
      }

      byClass.forEach((_, studList) {
        for (int p = 0; p < studList.length; p += 18) {
          final chunk = studList.sublist(
              p, (p + 18 > studList.length) ? studList.length : p + 18);
          pdf.addPage(pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            build: (_) => pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Wrap(
                spacing: 8,
                runSpacing: 8,
                children: chunk.map((s) {
                  final secretVal =
                      (isStudent ? s['student_code'] : s['tuteur_code'])
                          .toString();
                  final lbl = s['is_female'] == true ? 'التلميذة:' : 'التلميذ:';
                  return pw.Container(
                    width: 280,
                    height: 76,
                    padding: const pw.EdgeInsets.all(3),
                    decoration: pw.BoxDecoration(
                        border:
                            pw.Border.all(color: PdfColors.black, width: 1.5)),
                    child: pw.Column(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Container(
                          width: double.infinity,
                          padding: const pw.EdgeInsets.only(bottom: 1.5),
                          decoration: const pw.BoxDecoration(
                              border: pw.Border(
                                  bottom: pw.BorderSide(
                                      color: PdfColors.black, width: 1))),
                          child: pw.Center(
                              child: pw.Text(slipTitle,
                                  style: pw.TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: pw.FontWeight.bold))),
                        ),
                        pw.Text(
                            'القسم: ${s['class']}  |  الترتيب: ${s['_seq']}  |  $lbl ${s['name']}',
                            style: const pw.TextStyle(fontSize: 8.2),
                            textAlign: pw.TextAlign.center),
                        pw.Container(
                          width: double.infinity,
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          decoration: pw.BoxDecoration(
                              border: pw.Border.all(
                                  color: PdfColors.black, width: 0.8)),
                          child: pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.center,
                            children: [
                              pw.Text('رمز مسار: ',
                                  style: pw.TextStyle(
                                      fontSize: 8,
                                      fontWeight: pw.FontWeight.bold)),
                              _pdfLtr(s['massar'].toString(),
                                  style: pw.TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: pw.FontWeight.bold)),
                              pw.Text('  |  $codeLabel ',
                                  style: pw.TextStyle(
                                      fontSize: 8,
                                      fontWeight: pw.FontWeight.bold)),
                              _pdfLtr(
                                  secretVal.isNotEmpty
                                      ? secretVal
                                      : 'غير متوفر',
                                  style: pw.TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: pw.FontWeight.bold)),
                            ],
                          ),
                        ),
                        pw.Container(
                          width: double.infinity,
                          padding: const pw.EdgeInsets.only(top: 1),
                          decoration: const pw.BoxDecoration(
                              border: pw.Border(
                                  top: pw.BorderSide(
                                      color: PdfColors.black,
                                      width: 0.6,
                                      style: pw.BorderStyle.dashed))),
                          child: pw.Center(
                              child: pw.Text(footerMsg,
                                  style: const pw.TextStyle(fontSize: 6.8))),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ));
        }
      });
    }
// 11. تقرير حول نقطة الصفر في المراقبة المستمرة (وثائق الأستاذ: بدون شعارات)
    else if (actionType == 'zero_grade_report') {
      final schoolLine = schoolName.contains(cityName)
          ? schoolName
          : '$schoolName - $cityName';
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final b = isBlank || rawSt == null;
        final Map<String, dynamic> st = rawSt ?? const {};

        final effCls = b
            ? ''
            : (st['class'].toString().isNotEmpty
                ? st['class'].toString()
                : selectedClass);
        final subjFound = b
            ? ''
            : (_lookupSessionDart(timetableRows, effCls, teacherName,
                    noticeDate)['subject'] ??
                '');
        final sLbl = b
            ? 'للتلميذ(ة)'
            : (st['is_female'] == true ? 'للتلميذة' : 'للتلميذ');

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(40, 26, 40, 58),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Center(
                    child: pw.Text(schoolLine,
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 6),
                pw.Center(
                    child: pw.Text(
                        'تقرير حول نقطة الصفر في المراقبة المستمرة برسم الموسم',
                        style: pw.TextStyle(
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                            decoration: pw.TextDecoration.underline))),
                pw.Center(
                    child: pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                  pw.Text('الدراسي : ',
                      style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                          decoration: pw.TextDecoration.underline)),
                  _pdfLtr(schoolYear,
                      style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                          decoration: pw.TextDecoration.underline))
                ])),
                pw.SizedBox(height: 16),
                pw.Text('أنا الموقع(ة) أسفله :',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                pw.Text(
                    '- الأستاذ(ة) : ${b || teacherName.isEmpty ? '...................................................' : teacherName}',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                pw.Text(
                    '- المادة : ${b || subjFound.isEmpty ? '........................................................' : subjFound}',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                pw.Text(
                    '- الأسدوس : ${b || semester.isEmpty ? '........................' : semester}',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 12),
                pw.Text('أصرح أنني مسكت النقطة الصفر (0) بمنظومة مسار :',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Row(children: [
                  pw.Text(
                      '$sLbl : ${b ? '..................................' : st['name']}      القسم : ',
                      style: pw.TextStyle(
                          fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                  _pdfLtr(b ? '........................' : effCls,
                      style: pw.TextStyle(
                          fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                ]),
                pw.SizedBox(height: 14),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(right: 110),
                  child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Row(children: [
                          _pdfChk(size: 10),
                          pw.Text(
                              '  الفرض الكتابي رقم : .......................',
                              style: pw.TextStyle(
                                  fontSize: 13, fontWeight: pw.FontWeight.bold))
                        ]),
                        pw.SizedBox(height: 6),
                        pw.Row(children: [
                          _pdfChk(size: 10),
                          pw.Text('  الأنشطة المندمجة',
                              style: pw.TextStyle(
                                  fontSize: 13, fontWeight: pw.FontWeight.bold))
                        ]),
                      ]),
                ),
                pw.SizedBox(height: 14),
                pw.Text('وذلك بسبب :',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                ...[
                  'الغش أثناء إجراء الفرض',
                  'رفض اجتياز الفرض',
                  'مغادرة حصة الفرض وعدم تسليم ورقة التحرير',
                  'غياب غير مبرر',
                  'تسليم ورقة التحرير فارغة',
                  'أسباب أخرى :'
                ].map((rs) => pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 16, bottom: 4),
                    child: pw.Text('- $rs',
                        style: pw.TextStyle(
                            fontSize: 13, fontWeight: pw.FontWeight.bold)))),
                pw.SizedBox(height: 8),
                _pdfDottedLine(height: 22),
                _pdfDottedLine(height: 22),
                pw.SizedBox(height: 20),
                pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 50),
                        child: pw.Text(
                            b
                                ? 'حرر بتاريخ : ......................'
                                : 'حرر ب$cityName بتاريخ : $noticeDate',
                            style: pw.TextStyle(
                                fontSize: 13,
                                fontWeight: pw.FontWeight.bold)))),
                pw.SizedBox(height: 20),
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.only(right: 36),
                          child: pw.Text('توقيع الأستاذ(ة) :',
                              style: pw.TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 54),
                          child: pw.Text('توقيع الحارس العام :',
                              style: pw.TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: pw.FontWeight.bold))),
                    ]),
              ],
            ),
          ),
        ));
      }
    }
// 12. محضر ساعات الدعم / التعويض (أفقي A4 مطابق للصورة المرفقة)
    else if (actionType == 'support_compensation_minutes') {
      final List<dynamic> pagesRaw = (extraData['support_pages'] is List &&
              (extraData['support_pages'] as List).isNotEmpty)
          ? List<dynamic>.from(extraData['support_pages'])
          : [
              {
                'class_name': selectedClass,
                'teacher': teacherName,
                'subject': (extraData['subject'] ?? '').toString(),
                'students': enrichedStudents
              }
            ];
      final String sessionType =
          (extraData['session_type'] ?? 'none').toString();
      final String lessonTitle =
          isBlank ? '' : (extraData['lesson_title'] ?? '').toString();
      final String timeRange =
          isBlank ? '' : (extraData['time_range'] ?? '').toString();
      final String dispDate = isBlank ? '' : noticeDate;

      for (final p in pagesRaw) {
        final pg = Map<String, dynamic>.from(p as Map);
        final String pgClass = (pg['class_name'] ?? '').toString();
        final String pgTeacher = (pg['teacher'] ?? teacherName).toString();
        final String pgSubject = (pg['subject'] ?? '').toString();
        final List<dynamic> pgStuds = isBlank
            ? []
            : ((pg['students'] as List?) ?? [])
                .map((e) =>
                    _enrichStudentDart(Map<String, dynamic>.from(e as Map)))
                .toList();
        final int n = pgStuds.length;
        final int rowsPerCol = ((n / 3).ceil() > 15) ? (n / 3).ceil() : 15;
        final double rowH = (325 / rowsPerCol).clamp(13.0, 21.0).toDouble();

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              children: [
                pw.Container(
                  width: 440,
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  padding: const pw.EdgeInsets.symmetric(
                      vertical: 5, horizontal: 14),
                  decoration: pw.BoxDecoration(
                    color: PdfColor.fromInt(0xFFFBE5D6),
                    border: pw.Border.all(
                        color: PdfColor.fromInt(0xFF833C0C), width: 1.5),
                    borderRadius: pw.BorderRadius.circular(10),
                  ),
                  child: pw.Center(
                      child: pw.Text('محضر ساعات الدعم / التعويض',
                          style: pw.TextStyle(
                              fontSize: 16.5, fontWeight: pw.FontWeight.bold))),
                ),
                pw.Table(
                  columnWidths: const {
                    0: pw.FlexColumnWidth(44),
                    1: pw.FlexColumnWidth(32),
                    2: pw.FlexColumnWidth(24)
                  },
                  children: [
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text(
                              'نشهد نحن الموقعين اسفله أن الأستاذ(ة) : $pgTeacher',
                              style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('مادة : $pgSubject',
                              style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            pw.Text('الموسم: ',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfLtr(schoolYear,
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                    ]),
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            pw.Text('قد أنجز حصة :       ',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfChk(
                                checked: sessionType == 'support', size: 9.5),
                            pw.Text('الدعم',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            _pdfChk(
                                checked: sessionType == 'compensation',
                                size: 9.5),
                            pw.Text('التعويض',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            pw.Text('بتاريخ : ',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfLtr(dispDate,
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                    ]),
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('في درس بعنوان : $lessonTitle',
                              style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.SizedBox(),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            pw.Text('من الساعة : ',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfLtr(timeRange,
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                    ]),
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('ولقد حضر التلاميذ التالية أسماؤهم :',
                              style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.SizedBox(),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Row(children: [
                            pw.Text('القسم : ',
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            _pdfLtr(pgClass,
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))
                          ])),
                    ]),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 0.9),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(4),
                    1: pw.FlexColumnWidth(29.33),
                    2: pw.FlexColumnWidth(4),
                    3: pw.FlexColumnWidth(29.33),
                    4: pw.FlexColumnWidth(4),
                    5: pw.FlexColumnWidth(29.33),
                  },
                  children: [
                    pw.TableRow(
                      children: [
                        'ر.ت',
                        'اسم التلميذ المستفيد',
                        'ر.ت',
                        'اسم التلميذ المستفيد',
                        'ر.ت',
                        'اسم التلميذ المستفيد'
                      ]
                          .map((h) => pw.Container(
                              height: 19,
                              alignment: pw.Alignment.center,
                              child: pw.Text(h,
                                  style: pw.TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: pw.FontWeight.bold))))
                          .toList(),
                    ),
                    ...List.generate(rowsPerCol, (i) {
                      final i1 = i;
                      final i2 = i + rowsPerCol;
                      final i3 = i + 2 * rowsPerCol;
                      return pw.TableRow(children: [
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i1 + 1}',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 4),
                            child: pw.Text(
                                i1 < n ? pgStuds[i1]['name'].toString() : '',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i2 + 1}',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 4),
                            child: pw.Text(
                                i2 < n ? pgStuds[i2]['name'].toString() : '',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.center,
                            child: pw.Text('${i3 + 1}',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding: const pw.EdgeInsets.only(right: 4),
                            child: pw.Text(
                                i3 < n ? pgStuds[i3]['name'].toString() : '',
                                style: pw.TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: pw.FontWeight.bold))),
                      ]);
                    }),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Row(
                  children: [
                    pw.Expanded(
                        child: pw.Align(
                            alignment: pw.Alignment.centerRight,
                            child: pw.Text('توقيع الأستاذ:',
                                style: pw.TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: pw.FontWeight.bold)))),
                    pw.Expanded(
                        child: pw.Center(
                            child: pw.Text('توقيع الناظر:',
                                style: pw.TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: pw.FontWeight.bold)))),
                    pw.Expanded(
                        child: pw.Align(
                            alignment: pw.Alignment.centerLeft,
                            child: pw.Padding(
                                padding: const pw.EdgeInsets.only(left: 48),
                                child: pw.Text('توقيع المدير:',
                                    style: pw.TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: pw.FontWeight.bold))))),
                  ],
                ),
              ],
            ),
          ),
        ));
      }
    }
// 13. ورقة التنقيط ودفتر التنقيط (أفقي A4)
    else if (actionType == 'teacher_notes_sheet' ||
        actionType == 'teacher_gradebook') {
      final List<dynamic> sheets = (extraData['grade_sheets'] is List &&
              (extraData['grade_sheets'] as List).isNotEmpty)
          ? List<dynamic>.from(extraData['grade_sheets'])
          : [
              {
                'class_name': '',
                'teacher': teacherName,
                'subject': '',
                'semester': semester,
                'school_year': schoolYear,
                'has_activities': true,
                'num_exams': 4,
                'students': []
              }
            ];

      for (final rawSh in sheets) {
        final sh = Map<String, dynamic>.from(rawSh as Map);
        final String clsCode = (sh['class_name'] ?? '').toString();
        final String tName = (sh['teacher'] ?? '').toString();
        final String subj = (sh['subject'] ?? '').toString();
        final String sess = (sh['semester'] ?? 'الأولى')
            .toString()
            .replaceAll('الدورة', '')
            .trim();
        final String yr = (sh['school_year'] ?? schoolYear).toString();
        final bool hasAct = sh['has_activities'] == true;
        final int numExams = ((sh['num_exams'] is int)
                ? sh['num_exams'] as int
                : int.tryParse(sh['num_exams'].toString()) ?? 4)
            .clamp(1, 6);
        final List<dynamic> stList = (sh['students'] as List?) ?? [];
        final int stCount = stList.length;

        final double fSize = stCount <= 20
            ? 10.2
            : (stCount <= 26
            ? 9.6
            : (stCount <= 32
            ? 9.0
            : (stCount <= 36 ? 8.4 : (stCount <= 40 ? 7.8 : 7.0))));
        final int effRows = stCount > 0 ? stCount : 25;
        final double rowH = (465 / effRows).clamp(10.0, 20.5).toDouble();

        int maxNameLen = 16;
        for (final s in stList) {
          final l = (s['name'] ?? '').toString().length;
          if (l > maxNameLen) maxNameLen = l;
        }
        final double retW = 24.0;
        final double nameW =
        (16 + maxNameLen * fSize * 0.44).clamp(105.0, 155.0);
        final double actColW = 43.0; // عرض متساوٍ وموسّع للأنشطة المندمجة
        final double actTotW = 46.0; // عرض موسّع لخانة نقطة الأنشطة
        final double examColW = 34.0;
        final double avgTotW = 43.0;
        final double usedW = retW +
            nameW +
            (hasAct ? (actColW * 5 + actTotW) : 0) +
            (examColW * numExams) +
            avgTotW;
        final double notesW = (819 - usedW).clamp(60.0, 420.0);

        final List<double> rtlColWidths = [
          retW,
          nameW,
          if (hasAct) ...[actColW, actColW, actColW, actColW, actColW, actTotW],
          ...List.filled(numExams, examColW),
          avgTotW,
          notesW,
        ];
        final List<double> ltrWidths = rtlColWidths.reversed.toList();
        final Map<int, pw.TableColumnWidth> colWidths = {
          for (int k = 0; k < ltrWidths.length; k++)
            k: pw.FixedColumnWidth(ltrWidths[k]),
        };

// بناء صفوف الرأسين بدون دمج معقد داخل Table (يدعم العناوين المجمعة بدقة في dart_pdf)
        pw.Widget hdrCell(String text,
                {double width = 33.5,
                double height = 34,
                bool gray = true,
                double? fs}) =>
            pw.Container(
              width: width,
              height: height,
              decoration: pw.BoxDecoration(
                color: gray ? PdfColor.fromInt(0xFFF2F2F2) : PdfColors.white,
                border: pw.Border.all(color: PdfColors.black, width: 0.8),
              ),
              alignment: pw.Alignment.center,
              child: pw.Text(text,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: fs ?? fSize, fontWeight: pw.FontWeight.bold)),
            );

        final rowsData = stList.isNotEmpty
            ? stList
            : List.generate(
                25, (_) => {'name': '', 'scores': <String>[], 'avg': ''});

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              children: [
// الترويسة العلوية 6 أعمدة بدون حدود
                pw.Row(
                  children: [
                    pw.Expanded(
                        child: pw.Text('ورقة التنقيط :',
                            style: pw.TextStyle(
                                fontSize: 9.2,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(
                        child: pw.Row(children: [
                          pw.Text('القسم : ',
                              style: pw.TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: pw.FontWeight.bold)),
                          _pdfLtr(clsCode,
                              style: pw.TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: pw.FontWeight.bold))
                        ])),
                    pw.Expanded(
                        child: pw.Text('الدورة : $sess',
                            style: pw.TextStyle(
                                fontSize: 9.2,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(
                        child: pw.Text('الأستاذ(ة) : $tName',
                            style: pw.TextStyle(
                                fontSize: 9.2,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(
                        child: pw.Text('المادة : $subj',
                            style: pw.TextStyle(
                                fontSize: 9.2,
                                fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(
                        child: pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.end,
                            children: [
                              pw.Text('الموسم الدراسي : ',
                                  style: pw.TextStyle(
                                      fontSize: 9.0,
                                      fontWeight: pw.FontWeight.bold)),
                              _pdfLtr(yr,
                                  style: pw.TextStyle(
                                      fontSize: 9.0,
                                      fontWeight: pw.FontWeight.bold))
                            ])),
                  ],
                ),
                pw.SizedBox(height: 3),
                pw.Row(
                  children: [
                    hdrCell('رت', width: retW, height: 34),
                    hdrCell('الاسم الكامل', width: nameW, height: 34),
                    if (hasAct) ...[
                      pw.Column(children: [
                        hdrCell('الأنشطة المندمجة',
                            width: actColW * 5, height: 17, gray: false),
                        pw.Row(
                            children: [
                              'المشاركة',
                              'الغياب',
                              'التحضير',
                              'السلوك',
                              'التحفيز'
                            ]
                                .map((lbl) => hdrCell(lbl,
                                width: actColW,
                                height: 17,
                                gray: false,
                                fs: (fSize - 1.5).clamp(6.0, 8.2)))
                                .toList()),
                      ]),
                      hdrCell('نقطة\nالأنشطة',
                          width: actTotW,
                          height: 34,
                          fs: (fSize - 1.2).clamp(6.2, 8.8)),
                    ],
                    pw.Column(children: [
                      hdrCell('الفروض',
                          width: examColW * numExams, height: 17, gray: false),
                      pw.Row(
                          children: List.generate(
                              numExams,
                                  (i) => hdrCell('ف ${i + 1}',
                                  width: examColW, height: 17, gray: false))),
                    ]),
                    hdrCell('معدل\nالدورة',
                        width: avgTotW,
                        height: 34,
                        fs: (fSize - 1.0).clamp(6.5, 9.0)),
                    hdrCell('ملاحظات', width: notesW, height: 34),
                  ],
                ),
                pw.Table(
                  border:
                  pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                  columnWidths: colWidths,
                  children: List.generate(rowsData.length, (i) {
                    final st = Map<String, dynamic>.from(rowsData[i] as Map);
                    final scores = (st['scores'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                        [];
                    final filledScoresCount =
                        scores.where((x) => x.trim().isNotEmpty).length;
                    final avgStr = filledScoresCount > 1
                        ? (st['avg'] ?? '').toString()
                        : '';
                    final rtlCells = <pw.Widget>[
                      pw.Container(
                          height: rowH,
                          alignment: pw.Alignment.center,
                          child: pw.Text('${i + 1}',
                              style: pw.TextStyle(fontSize: fSize))),
                      pw.Container(
                          height: rowH,
                          alignment: pw.Alignment.centerRight,
                          padding: const pw.EdgeInsets.only(right: 6, left: 4),
                          child: pw.Text((st['name'] ?? '').toString(),
                              style: pw.TextStyle(fontSize: fSize))),
                      if (hasAct)
                        ...List.generate(6, (_) => pw.SizedBox(height: rowH)),
                      ...List.generate(
                          numExams,
                              (e) => pw.Container(
                              height: rowH,
                              alignment: pw.Alignment.center,
                              child: _pdfLtr(e < scores.length ? scores[e] : '',
                                  style: pw.TextStyle(
                                      fontSize: fSize,
                                      fontWeight: pw.FontWeight.bold)))),
                      pw.Container(
                          height: rowH,
                          alignment: pw.Alignment.center,
                          child: _pdfLtr(avgStr,
                              style: pw.TextStyle(
                                  fontSize: fSize,
                                  fontWeight: pw.FontWeight.bold))),
                      pw.SizedBox(height: rowH),
                    ];
                    return pw.TableRow(children: rtlCells.reversed.toList());
                  }),
                ),
                pw.SizedBox(height: 8),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('اسم وتوقيع الأستاذ(ة):',
                        style: pw.TextStyle(
                            fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                    pw.Text('خاتم وتوقيع الحارس العام:',
                        style: pw.TextStyle(
                            fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ],
            ),
          ),
        ));
      }
    }
    // 13.ب لائحة الحاضرون (3 أعمدة: الاسم الكامل | المهمة فارغة دائماً | التوقيع — 20 صفاً)
    else if (actionType == 'attendance_list_sheet') {
      final String bannerTitle =
          (extraData['custom_list_title'] ?? docTitle).toString();
      final int n = isBlank ? 0 : enrichedStudents.length;
      final int totalRows = n > 20 ? n : 20;
      final double rowH =
          totalRows <= 20 ? 27.5 : (540 / totalRows).clamp(16.0, 27.0);
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(24, 16, 24, 58),
        build: (_) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _buildStandardLogoHeader(imgMin, imgSch,
                  maxH: 68, marginBottom: 4),
              banner(bannerTitle, fontSize: 15, vPad: 4, bottomMargin: 6),
              pw.Text('المؤسسة: $schoolName   |   الموسم الدراسي: $schoolYear',
                  style: pw.TextStyle(
                      fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 6),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.black, width: 1.0),
                columnWidths: const {
                  0: pw.FlexColumnWidth(45),
                  1: pw.FlexColumnWidth(30),
                  2: pw.FlexColumnWidth(25)
                },
                children: [
                  pw.TableRow(
                    decoration:
                        pw.BoxDecoration(color: PdfColor.fromInt(0xFFDBEAFE)),
                    children: ['الاسم الكامل', 'المهمة', 'التوقيع']
                        .map((h) => pw.Container(
                            height: 24,
                            alignment: pw.Alignment.center,
                            child: pw.Text(h,
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold))))
                        .toList(),
                  ),
                  ...List.generate(totalRows, (i) {
                    final nm = (!isBlank && i < n)
                        ? enrichedStudents[i]['name'].toString()
                        : '';
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(
                          color: i.isOdd
                              ? PdfColor.fromInt(0xFFF9FAFB)
                              : PdfColors.white),
                      children: [
                        pw.Container(
                            height: rowH,
                            alignment: pw.Alignment.centerRight,
                            padding:
                                const pw.EdgeInsets.symmetric(horizontal: 6),
                            child: pw.Text(nm,
                                style: pw.TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: pw.FontWeight.bold))),
                        pw.SizedBox(height: rowH),
                        pw.SizedBox(height: rowH),
                      ],
                    );
                  }),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text('توقيع وخاتم الإدارة',
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ),
            ],
          ),
        ),
      ));
    }
// 13.ج إقرار بالموافقة على الانقطاع عن الدراسة (بشعاري الوزارة والمؤسسة فقط بدون ترويسة نصية)
    else if (actionType == 'dropout_parent_consent') {
      final items = enrichedStudents.isEmpty ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final bool hasSt = rawSt != null;
        final Map<String, dynamic> st = rawSt ?? const {};
        final bool isF = hasSt && st['is_female'] == true;
        final sName = !hasSt
            ? eqDots
            : (st['name'].toString().isNotEmpty
                ? st['name'].toString()
                : eqDots);
        final sMassar = !hasSt
            ? eqDots
            : (st['massar'].toString().isNotEmpty
                ? st['massar'].toString()
                : eqDots);
        final sLevel = !hasSt
            ? eqDots
            : (st['level'].toString().isNotEmpty
                ? st['level'].toString()
                : eqDots);
        final sClass = !hasSt
            ? eqDots
            : (st['class'].toString().isNotEmpty
                ? st['class'].toString()
                : eqDots);
        final pName = (!hasSt || isBlank)
            ? eqDots
            : (st['parent_name'].toString().isNotEmpty
                ? st['parent_name'].toString()
                : eqDots);
        final cin = (!hasSt || isBlank)
            ? eqDots
            : (st['cin'].toString().isNotEmpty ? st['cin'].toString() : eqDots);
        final ph = (!hasSt || isBlank)
            ? eqDots
            : (st['phone'].toString().isNotEmpty
                ? st['phone'].toString()
                : eqDots);
        final studentW = !hasSt ? 'التلميذ(ة)' : (isF ? 'التلميذة' : 'التلميذ');
        final childW = !hasSt ? 'ابني/ابنتي' : (isF ? 'ابنتي' : 'ابني');
        final verbW = !hasSt ? 'انقطع(ت)' : (isF ? 'انقطعت' : 'انقطع');

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(38, 22, 38, 57),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 86, marginBottom: 10),
                banner('إقرار بالموافقة على الانقطاع عن الدراسة',
                    fontSize: 16, vPad: 5, bottomMargin: 16),
                pw.Text('أنا الموقع(ة) أسفله السيد(ة): $pName',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.Row(children: [
                  pw.Text('رقم بطاقة التعريف الوطنية: ',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  _pdfLtr(cin,
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold))
                ]),
                pw.Text('بصفتي ولي أمر $studentW: $sName',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.Row(children: [
                  pw.Text('رقم الهاتف المحمول: ',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  _pdfLtr(ph,
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold))
                ]),
                pw.SizedBox(height: 14),
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 1.0),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(35),
                    1: pw.FlexColumnWidth(65)
                  },
                  children: [
                    ['الاسم الكامل', sName, false],
                    ['الرقم الوطني (مسار)', sMassar, true],
                    ['المستوى والقسم', '$sLevel — $sClass', false],
                    ['السنة الدراسية', schoolYear, true],
                  ]
                      .map((r) => pw.TableRow(children: [
                            pw.Container(
                                color: PdfColor.fromInt(0xFFF3F4F6),
                                padding: const pw.EdgeInsets.all(6),
                                child: pw.Text(r[0].toString(),
                                    style: pw.TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: pw.FontWeight.bold))),
                            pw.Padding(
                                padding: const pw.EdgeInsets.all(6),
                                child: r[2] == true
                                    ? _pdfLtr(r[1].toString(),
                                        style: pw.TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: pw.FontWeight.bold))
                                    : pw.Text(r[1].toString(),
                                        style: pw.TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: pw.FontWeight.bold))),
                          ]))
                      .toList(),
                ),
                pw.SizedBox(height: 18),
                pw.Text(
                    'أقر أن $childW قد $verbW عن الدراسة عن رغبة،\nوأتحمل كامل المسؤولية بشأن هذا القرار،\nوعلى هذا أوقّع موافقاً(ة).',
                    style: pw.TextStyle(
                        fontSize: 13.5,
                        fontWeight: pw.FontWeight.bold,
                        lineSpacing: 5)),
                pw.SizedBox(height: 18),
                pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Text('حرر في $cityName بتاريخ: $noticeDate',
                        style: pw.TextStyle(
                            fontSize: 12.5, fontWeight: pw.FontWeight.bold))),
                pw.SizedBox(height: 14),
                pw.Table(
                  border:
                      pw.TableBorder.all(color: PdfColors.black, width: 1.3),
                  children: [
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Center(
                              child: pw.Text('اسم وتوقيع ولي الأمر',
                                  style: pw.TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: pw.FontWeight.bold)))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Center(
                              child: pw.Text('خاتم وتوقيع الإدارة',
                                  style: pw.TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: pw.FontWeight.bold)))),
                    ]),
                    pw.TableRow(children: [
                      pw.SizedBox(height: 80),
                      pw.SizedBox(height: 80)
                    ]),
                  ],
                ),
              ],
            ),
          ),
        ));
      }
    }
// 14. تقرير نقل تلميذ للمستشفى (نموذج فارغ أو خاص بالتلميذ)
    else if (actionType == 'hospital_transfer_report') {
      final items =
          (isBlank || enrichedStudents.isEmpty) ? [null] : enrichedStudents;
      for (final rawSt in items) {
        final b = isBlank || rawSt == null;
        final Map<String, dynamic> st = rawSt ?? const {};
        final isF = !b && st['is_female'] == true;
        final sWord = b ? 'التلميذ(ة)' : (isF ? 'التلميذة' : 'التلميذ');

        final infoRows = [
          [
            'الاسم الكامل لـ$sWord',
            b
                ? eqDots
                : (st['name'].toString().isNotEmpty ? st['name'] : eqDots),
            false
          ],
          [
            'الرقم الوطني (مسار)',
            b
                ? eqDots
                : (st['massar'].toString().isNotEmpty ? st['massar'] : eqDots),
            true
          ],
          [
            'تاريخ الازدياد',
            b ? eqDots : (st['dob'].toString().isNotEmpty ? st['dob'] : eqDots),
            true
          ],
          [
            'المستوى الدراسي',
            b
                ? eqDots
                : (st['level'].toString().isNotEmpty ? st['level'] : eqDots),
            false
          ],
          [
            'القسم',
            b
                ? eqDots
                : (st['class'].toString().isNotEmpty ? st['class'] : eqDots),
            true
          ],
          [
            'اسم ولي الأمر',
            b
                ? eqDots
                : (st['parent_name'].toString().isNotEmpty
                    ? st['parent_name']
                    : eqDots),
            false
          ],
          [
            'هاتف ولي الأمر (للتبليغ)',
            b
                ? eqDots
                : (st['phone'].toString().isNotEmpty ? st['phone'] : eqDots),
            true
          ],
        ];

        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(36, 22, 36, 28),
          build: (_) => pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 78, marginBottom: 6),
                banner('تقرير إخباري حول نقل $sWord إلى المستشفى',
                    fontSize: 15, vPad: 4.5, bottomMargin: 14),
                pw.Text(
                  'بناءً على مقتضيات السلامة الصحية والوقاية داخل المؤسسات التعليمية، يشهد الموقعون أسفله أنه بتاريخ: ${b ? '....................' : noticeDate} على الساعة: ${b ? '............' : currentTimeStr}، تم نقل $sWord الآتية بياناته(ا) إلى المستشفى الإقليمي لتلقي الإسعافات والفحوصات الطبية اللازمة:',
                  style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      lineSpacing: 3),
                  textAlign: pw.TextAlign.justify,
                ),
                pw.SizedBox(height: 10),
                pw.Center(
                  child: pw.Table(
                    columnWidths: const {
                      0: pw.FixedColumnWidth(135),
                      1: pw.FixedColumnWidth(14),
                      2: pw.FixedColumnWidth(230)
                    },
                    children: infoRows
                        .map((r) => pw.TableRow(children: [
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2.5),
                                  child: pw.Text(r[0].toString(),
                                      style: pw.TextStyle(
                                          fontSize: 12,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Center(
                                  child: pw.Text(':',
                                      style: pw.TextStyle(
                                          fontSize: 12,
                                          fontWeight: pw.FontWeight.bold))),
                              pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                      vertical: 2.5),
                                  child: r[2] == true
                                      ? _pdfLtr(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12,
                                              fontWeight: pw.FontWeight.bold))
                                      : pw.Text(r[1].toString(),
                                          style: pw.TextStyle(
                                              fontSize: 12,
                                              fontWeight: pw.FontWeight.bold))),
                            ]))
                        .toList(),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Text('أسباب النقل والحالة الصحية الملاحظة:',
                    style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        decoration: pw.TextDecoration.underline)),
                ...List.generate(3, (_) => _pdfDottedLine(height: 18)),
                pw.SizedBox(height: 8),
                pw.Text(
                    'صفة المرافق(ة) من المؤسسة: ........................................................................',
                    style: pw.TextStyle(
                        fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(
                    'إشعار ولي الأمر:     [   ] تم الاتصال بالولي      [   ] التحق الولي بالمستشفى',
                    style: pw.TextStyle(
                        fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 14),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('توقيع المرافق(ة):',
                        style: pw.TextStyle(
                            fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                    pw.Text('خاتم وتوقيع الحارس العام:',
                        style: pw.TextStyle(
                            fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                    pw.Text('خاتم وتوقيع المدير:',
                        style: pw.TextStyle(
                            fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.Spacer(),
                pw.Container(
                  width: double.infinity,
                  height: 150,
                  padding: const pw.EdgeInsets.all(8),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.black, width: 1.3),
                      left: pw.BorderSide(color: PdfColors.black, width: 1.3),
                      right: pw.BorderSide(color: PdfColors.black, width: 1.3),
                    ),
                  ),
                  child: pw.Text(
                      'إطار خاص بمصلحة المستعجلات / الطبيب المعالج (مآل الحالة):',
                      style: pw.TextStyle(
                          fontSize: 11, fontWeight: pw.FontWeight.bold)),
                ),
              ],
            ),
          ),
        ));
      }
    }

// 15. التقرير الإداري الذكي (AI) على الهاتف
    else if (actionType == 'ai_smart_report') {
      final rTitle = (extraData['ai_report_title'] ?? docTitle).toString();
      final recipient =
          (extraData['ai_recipient'] ?? 'السيد مدير المؤسسة').toString();
      final body = (extraData['ai_report_body'] ?? '').toString();
      final senderRole =
          (extraData['ai_sender_role'] ?? 'الحارس العام للخارجية').toString();

      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(38, 24, 38, 30),
        build: (_) => [
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildStandardLogoHeader(imgMin, imgSch,
                    maxH: 82, marginBottom: 8),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(schoolName,
                        style: pw.TextStyle(
                            fontSize: 11, fontWeight: pw.FontWeight.bold)),
                    _pdfLtr('الموسم الدراسي: $schoolYear',
                        style: pw.TextStyle(
                            fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.SizedBox(height: 8),
                banner(rTitle, fontSize: 15, vPad: 5, bottomMargin: 14),
                pw.Text('إلى $recipient',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 12),
                pw.Text(body,
                    style: const pw.TextStyle(fontSize: 12.5, lineSpacing: 4),
                    textAlign: pw.TextAlign.justify),
                pw.SizedBox(height: 30),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('حرر ب$cityName بتاريخ: $noticeDate',
                        style: pw.TextStyle(
                            fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(left: 30),
                      child: pw.Text(senderRole,
                          style: pw.TextStyle(
                              fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ));
    }

    final File outFile = File(outputPdfPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(await pdf.save());
  }
}

// ============================================================================
// ==== محرك الأرشفة السحابية والمحلية اللانهائي المقسّم (Sharded Archive) =====
// ============================================================================
class ShardedArchiveService {
  static const int maxItemsPerShard =
      200; // كل ملف سحابي يحمل 200 سجل ثم يفتح ملفاً جديداً تلقائياً لتفادي حد 1MB

  static const String catComprehensive =
      'comprehensive_stats'; // الملف الإحصائي الشامل
  static const String catAbsenceDelay = 'absence_delay'; // ملف الغياب والتأخر
  static const String catDocuments =
      'documents_generator'; // ملف بوابة مولد الوثائق
  static const String catTimetables = 'timetables'; // ملف بوابة استعمال الزمن
  static const String catParents = 'parents_portal'; // ملف بوابة أولياء الأمور
  static const String catTeachers = 'teachers_portal'; // ملف بوابة الأساتذة

  static String _sanitizeSchoolKey(SharedPreferences prefs) {
    final code = (prefs.getString('school_code') ??
        prefs.getString('saved_school_code') ??
        '')
        .trim()
        .toUpperCase();
    if (code.isNotEmpty && code != 'XYZ') {
      return code.replaceAll(RegExp(r'[^\w-]+'), '_');
    }
    final raw = (prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'default_school')
        .trim();
    final cleaned = raw.replaceAll(RegExp(r'[^\w\u0600-\u06FF]+'), '_');
    return cleaned.isEmpty ? 'default_school' : cleaned;
  }

  static String _legacySchoolNameKey(SharedPreferences prefs) {
    final raw = (prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        '')
        .trim();
    return raw.replaceAll(RegExp(r'[^\w\u0600-\u06FF]+'), '_');
  }

  static bool _isAbsenceOrDelay(String type, String title, String message) {
    final combined = '$type $title $message'.toLowerCase();
    const keywords = [
      'absence',
      'delay',
      'late',
      'non_attendance',
      'interruption',
      'strikeoff',
      'weekly_absence',
      'غياب',
      'تأخر',
      'تاخر',
      'انقطاع',
      'تشطيب',
      'عدم الالتحاق',
      'مواظبة'
    ];
    return keywords.any((k) => combined.contains(k));
  }

  /// تسجيل أي إشعار أو وثيقة محلياً وسحابياً مع التوزيع التلقائي على الملفات والملف الإحصائي الشامل
  static dynamic logArchiveEntry({
    required String portal,
    required String type,
    required String title,
    required String message,
    String recipientName = '',
    String recipientPhone = '',
    String className = '',
    String massarCode = '',
    String channel = 'PDF',
    Map<String, dynamic> extra = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final String id =
        '${now.millisecondsSinceEpoch}_${(title + recipientName + massarCode).hashCode.abs()}';

    final Map<String, dynamic> entry = {
      'id': id,
      'timestamp': now.millisecondsSinceEpoch,
      'date': DateFormat('yyyy/MM/dd').format(now),
      'time': DateFormat('HH:mm').format(now),
      'portal': portal,
      'type': type,
      'title': title,
      'message': message,
      'recipient_name': recipientName,
      'recipient_phone': recipientPhone,
      'class_name': className,
      'massar_code': massarCode,
      'channel': channel,
      'owner_app': (extra['owner_app'] ?? 'التدبير الإداري').toString(),
      'owner_id': (extra['owner_id'] ??
          prefs.getString('admin_phone') ??
          prefs.getString('custom_device_id') ??
          '')
          .toString()
          .trim(),
      'owner_name':
      (extra['owner_name'] ?? prefs.getString('admin_name') ?? 'الإدارة')
          .toString()
          .trim(),
      'owner_subject':
      (extra['owner_subject'] ?? prefs.getString('user_subject') ?? 'إدارة')
          .toString()
          .trim(),
      'extra': extra,
    };

    // تحديد الملفات المستهدفة (دائماً الملف الإحصائي الشامل + الملفات الخاصة)
    final Set<String> targetCategories = {catComprehensive};
    if (portal.contains('مولد الوثائق') || type == 'document') {
      targetCategories.add(catDocuments);
    }
    if (portal.contains('استعمال الزمن') || type == 'timetable') {
      targetCategories.add(catTimetables);
    }
    if (portal.contains('أولياء') || portal.contains('التلاميذ')) {
      targetCategories.add(catParents);
    }
    if (portal.contains('الأساتذة') || portal.contains('الاساتذة')) {
      targetCategories.add(catTeachers);
    }
    if (_isAbsenceOrDelay(type, title, message)) {
      targetCategories.add(catAbsenceDelay);
    }

    // 1. الحفظ المحلي الفوري في كل ملف مستهدف
    for (final cat in targetCategories) {
      await _saveLocalEntry(prefs, cat, entry);
    }

    // 2. الحفظ السحابي المقسّم إلى أجزاء لا نهائية في Firestore
    try {
      final schoolKey = _sanitizeSchoolKey(prefs);
      final db = FirebaseFirestore.instance;
      final manifestRef = db
          .collection('arjan_archive_v2')
          .doc(schoolKey)
          .collection('meta')
          .doc('manifest');

      Map<String, dynamic> manifestData = {};
      try {
        final snap = await manifestRef.get();
        if (snap.exists && snap.data() != null) {
          manifestData = Map<String, dynamic>.from(snap.data()!);
        }
      } catch (_) {}

      final Map<String, dynamic> manifestUpdates = {};

      for (final cat in targetCategories) {
        final catMeta = (manifestData[cat] is Map)
            ? Map<String, dynamic>.from(manifestData[cat])
            : <String, dynamic>{'shard_index': 1, 'count': 0};

        int shardIdx = (catMeta['shard_index'] as int?) ?? 1;
        int count = (catMeta['count'] as int?) ?? 0;

        if (count >= maxItemsPerShard) {
          shardIdx += 1;
          count = 0;
        }

        final String shardDocName =
            'shard_${shardIdx.toString().padLeft(4, '0')}';
        final shardRef = db
            .collection('arjan_archive_v2')
            .doc(schoolKey)
            .collection('cat_$cat')
            .doc(shardDocName);

        try {
          await shardRef.set({
            'shard_index': shardIdx,
            'updated_at': FieldValue.serverTimestamp(),
            'items': {id: entry},
          }, SetOptions(merge: true));
        } catch (_) {
          // في حال امتلاء الجزء السحابي لأي سبب، افتح جزءاً جديداً فوراً
          shardIdx += 1;
          count = 0;
          final nextShardRef = db
              .collection('arjan_archive_v2')
              .doc(schoolKey)
              .collection('cat_$cat')
              .doc('shard_${shardIdx.toString().padLeft(4, '0')}');
          await nextShardRef.set({
            'shard_index': shardIdx,
            'updated_at': FieldValue.serverTimestamp(),
            'items': {id: entry},
          }, SetOptions(merge: true));
        }

        manifestUpdates[cat] = {
          'shard_index': shardIdx,
          'count': count + 1,
          'last_updated': now.toIso8601String(),
        };
      }

      await manifestRef.set(manifestUpdates, SetOptions(merge: true));
    } catch (_) {
      // يبقى محفوظاً محلياً بأمان حتى عودة الاتصال
    }
  }

  static dynamic _saveLocalEntry(SharedPreferences prefs, String category,
      Map<String, dynamic> entry) async {
    final key = 'arjan_local_archive_$category';
    List<dynamic> list = [];
    final raw = prefs.getString(key);
    if (raw != null && raw.isNotEmpty) {
      try {
        list = jsonDecode(raw) as List<dynamic>;
      } catch (_) {}
    }
    list.removeWhere((e) => e is Map && e['id'] == entry['id']);
    list.insert(0, entry);
    await prefs.setString(key, jsonEncode(list));
  }

  /// استرجاع جميع السجلات والإشعارات المرسلة (دمج المحلي + جميع الأجزاء السحابية بدون تكرار)
  static dynamic getAllArchivedEntries({
    String category = catComprehensive,
    bool syncCloud = true,
    String? onlyOwnerId,
    String? onlyOwnerName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'arjan_local_archive_$category';
    final Map<String, Map<String, dynamic>> merged = {};

    final raw = prefs.getString(key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final localList = jsonDecode(raw) as List<dynamic>;
        for (final item in localList) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            final id = (m['id'] ?? '').toString();
            if (id.isNotEmpty) merged[id] = m;
          }
        }
      } catch (_) {}
    }

    List<Map<String, dynamic>> applyPrivacyAndSort() {
      final filtered = merged.values.where((item) {
        if ((onlyOwnerId ?? '').trim().isNotEmpty) {
          final oId = (item['owner_id'] ?? '').toString().trim();
          final oName = (item['owner_name'] ?? '').toString().trim();
          final matchId = oId.isNotEmpty && oId == onlyOwnerId!.trim();
          final matchName = (onlyOwnerName ?? '').trim().isNotEmpty &&
              oName == onlyOwnerName!.trim();
          return matchId || matchName;
        }
        return true;
      }).toList()
        ..sort((a, b) => ((b['timestamp'] ?? 0) as int)
            .compareTo((a['timestamp'] ?? 0) as int));
      return filtered;
    }

    if (syncCloud) {
      try {
        final schoolKey = _sanitizeSchoolKey(prefs);
        final legacyKey = _legacySchoolNameKey(prefs);
        final db = FirebaseFirestore.instance;
        final keysToRead = <String>{
          schoolKey,
          if (legacyKey.isNotEmpty && legacyKey != schoolKey) legacyKey,
        };

        for (final k in keysToRead) {
          final colSnap = await db
              .collection('arjan_archive_v2')
              .doc(k)
              .collection('cat_$category')
              .get();
          for (final doc in colSnap.docs) {
            final data = doc.data();
            if (data['items'] is Map) {
              final itemsMap = Map<String, dynamic>.from(data['items']);
              itemsMap.forEach((id, val) {
                if (val is Map) {
                  merged[id] = Map<String, dynamic>.from(val);
                }
              });
            }
          }
        }

        // جلب أرشيف الأساتذة المرسل من تطبيق "التدبير المدرسي" (يرى الإداري الكل)
        final rawCode = (prefs.getString('school_code') ?? '').trim().toUpperCase();
        if (rawCode.isNotEmpty && rawCode != 'XYZ') {
          try {
            final appSnap = await db
                .collection('schools')
                .doc(rawCode)
                .collection('teacher_app_archive')
                .get()
                .timeout(const Duration(seconds: 5));
            for (final doc in appSnap.docs) {
              final d = doc.data();
              final id = doc.id;
              merged.putIfAbsent(id, () => Map<String, dynamic>.from(d));
            }
          } catch (_) {}
        }

        final allSorted = merged.values.toList()
          ..sort((a, b) => ((b['timestamp'] ?? 0) as int)
              .compareTo((a['timestamp'] ?? 0) as int));
        await prefs.setString(key, jsonEncode(allSorted));
        return applyPrivacyAndSort();
      } catch (_) {}
    }

    return applyPrivacyAndSort();
  }
}

// ============================================================================
// ==================== مزامنة غياب الأساتذة الوارد تلقائياً ====================
// ============================================================================
class TeacherAbsenceInboundSync {
  TeacherAbsenceInboundSync._();

  static const String _adminAbsenceStorageKey =
      'arjan_absence_portal_records_v3';
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  static String _listeningSchoolCode = '';

  static Future<void> startListening(String schoolCode) async {
    final code = schoolCode.trim();
    if (code.isEmpty || code == 'XYZ') return;
    if (_listeningSchoolCode == code && _sub != null) return;
    _listeningSchoolCode = code;
    await _sub?.cancel();

    try {
      _sub = FirebaseFirestore.instance
          .collection('schools')
          .doc(code)
          .collection('absence_daily')
          .snapshots()
          .listen((snap) async {
        if (snap.docs.isEmpty) return;
        await _mergeIncomingDocs(code, snap.docs);
      }, onError: (_) {});
    } catch (_) {}
  }

  static Future<void> _mergeIncomingDocs(
    String schoolCode,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storageKey = '${_adminAbsenceStorageKey}_$schoolCode';
      final raw = prefs.getString(storageKey);
      final Map<String, dynamic> saved = (raw != null && raw.isNotEmpty)
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};

      bool changed = false;
      for (final doc in docs) {
        final data = doc.data();
        final cls = (data['classe'] ?? '').toString().trim();
        final dateKey = (data['date'] ?? '').toString().trim();
        final rawRecords = data['records'];
        if (cls.isEmpty || dateKey.isEmpty || rawRecords is! Map) continue;

        final sessionKey = '${cls}__$dateKey';
        final existing = saved[sessionKey] is Map
            ? Map<String, dynamic>.from(saved[sessionKey] as Map)
            : <String, dynamic>{
                'classe': cls,
                'date': dateKey,
                'updatedAt': DateTime.now().toIso8601String(),
                'students': <dynamic>[],
              };

        final List<Map<String, dynamic>> studentsList =
            (existing['students'] is List ? existing['students'] as List : [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

        rawRecords.forEach((stCodeKey, rawSt) {
          if (rawSt is! Map) return;
          final stCode = (rawSt['code'] ?? stCodeKey).toString().trim();
          final stName = (rawSt['name'] ?? '').toString().trim();
          final rawHours = rawSt['hours'] is List ? rawSt['hours'] as List : [];
          final inHours = List<bool>.generate(
            8,
            (i) => i < rawHours.length && rawHours[i] == true,
          );
          if (stCode.isEmpty) return;

          final idx = studentsList
              .indexWhere((s) => (s['code'] ?? '').toString().trim() == stCode);
          if (idx == -1) {
            if (!inHours.any((h) => h)) return;
            final m = inHours.sublist(0, 4).any((e) => e);
            final s = inHours.sublist(4, 8).any((e) => e);
            studentsList.add({
              'rt': studentsList.length + 1,
              'code': stCode,
              'name': stName,
              'hours': inHours,
              'jour': (m && s) ? 'J' : (m ? 'M' : (s ? 'S' : '')),
              'type': 'A',
              'justifie': rawSt['justifie'] == true,
              'source': (rawSt['source'] ?? 'teacher_mark_sheet').toString(),
            });
            changed = true;
          } else {
            final cur = studentsList[idx];
            final curRawH = cur['hours'] is List ? cur['hours'] as List : [];
            final mergedH = List<bool>.generate(
              8,
              (i) => (i < curRawH.length && curRawH[i] == true) || inHours[i],
            );
            bool diff = false;
            for (int i = 0; i < 8; i++) {
              final prev = i < curRawH.length && curRawH[i] == true;
              if (prev != mergedH[i]) diff = true;
            }
            if (diff) {
              cur['hours'] = mergedH;
              final m = mergedH.sublist(0, 4).any((e) => e);
              final s = mergedH.sublist(4, 8).any((e) => e);
              cur['jour'] = (m && s) ? 'J' : (m ? 'M' : (s ? 'S' : ''));
              cur['type'] = (m || s) ? 'A' : '';
              changed = true;
            }
          }
        });

        existing['students'] = studentsList;
        existing['updatedAt'] = DateTime.now().toIso8601String();
        saved[sessionKey] = existing;
      }

      if (changed) {
        await prefs.setString(storageKey, jsonEncode(saved));
      }
    } catch (_) {}
  }

  static void dispose() {
    _sub?.cancel();
    _sub = null;
    _listeningSchoolCode = '';
  }
}

// ============================================================================
// ==================== بوابة استعمال الزمن ومولّد PDF والصور ====================
// ============================================================================
