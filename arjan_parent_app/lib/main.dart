import 'widgets/force_update_gate.dart';
import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'screens/parent_ai_mentor_tab.dart';
import 'screens/parent_appointments_tab.dart';
import 'services/cloud_ai_service.dart';
import 'services/parent_data_service.dart';
import 'services/theme_mode_service.dart';
import 'services/zero_cost_cloud_services.dart';

const String kParentAppVersion = '2.2.0';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeModeService.load();
  try {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) {
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      unawaited(CloudAiService.initialize());
      unawaited(SafeSyncQueue.flush());
    }
  } catch (e) {
    debugPrint('Firebase Init Error: $e');
  }
  runApp(const ParentPortalApp());
}

class ParentPortalApp extends StatelessWidget {
  const ParentPortalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeModeService.themeModeNotifier,
      builder: (context, mode, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'التواصل المدرسي',
          locale: const Locale('ar', 'MA'),
          supportedLocales: const [Locale('ar', 'MA'), Locale('fr', 'FR')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: mode,
          theme: ThemeData(
            brightness: Brightness.light,
            colorScheme:
                ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
            scaffoldBackgroundColor: const Color(0xFFF3F4F6),
            cardTheme: const CardThemeData(
              color: Colors.white,
              elevation: 2,
              margin: EdgeInsets.symmetric(vertical: 5),
            ),
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF14B8A6),
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF0F172A),
            cardTheme: const CardThemeData(
              color: Color(0xFF1E293B),
              elevation: 2,
              margin: EdgeInsets.symmetric(vertical: 5),
            ),
          ),
          home: const ForceUpdateGate(
            appKey: 'arjan_parent_app',
            child: ParentProfilesGate(),
          ),
        );
      },
    );
  }
}

/// نموذج بروفايل تلميذ محفوظ محلياً بشكل دائم (Persistent Session)
class LinkedChildProfile {
  final String schoolCode;
  final String massarCode;
  final String name;
  final String className;
  final String schoolName;
  final String guardianId;
  final int colorIndex;

  const LinkedChildProfile({
    required this.schoolCode,
    required this.massarCode,
    required this.name,
    required this.className,
    required this.schoolName,
    this.guardianId = '',
    required this.colorIndex,
  });

  Map<String, dynamic> toJson() => {
        'school_code': schoolCode,
        'massar_code': massarCode,
        'name': name,
        'class_name': className,
        'school_name': schoolName,
        'guardian_id': guardianId,
        'color_index': colorIndex,
      };

  factory LinkedChildProfile.fromJson(Map<String, dynamic> m) =>
      LinkedChildProfile(
        schoolCode: (m['school_code'] ?? '').toString(),
        massarCode: (m['massar_code'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        className: (m['class_name'] ?? '').toString(),
        schoolName: (m['school_name'] ?? '').toString(),
        guardianId: (m['guardian_id'] ?? '').toString(),
        colorIndex: (m['color_index'] as num?)?.toInt() ?? 0,
      );
}

const List<Color> _profileColors = [
  Color(0xFF0EA5E9),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFA855F7),
  Color(0xFFEF4444),
  Color(0xFF14B8A6),
];

/// بوابة البروفايلات (جلسة دائمة — تبديل سريع بين الأبناء عبر مختلف الثانويات التأهيلية)
class ParentProfilesGate extends StatefulWidget {
  const ParentProfilesGate({super.key});

  @override
  State<ParentProfilesGate> createState() => _ParentProfilesGateState();
}

class _ParentProfilesGateState extends State<ParentProfilesGate> {
  static const String _profilesKey = 'arjan_parent_linked_children_v1';
  List<LinkedChildProfile> _profiles = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        _profiles = list
            .whereType<Map>()
            .map((e) =>
                LinkedChildProfile.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesKey,
      jsonEncode(_profiles.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _mergeProfiles(List<LinkedChildProfile> incoming) async {
    setState(() {
      for (final profile in incoming) {
        _profiles.removeWhere(
          (p) =>
              p.massarCode.toUpperCase() == profile.massarCode.toUpperCase() &&
              p.schoolCode.toUpperCase() == profile.schoolCode.toUpperCase(),
        );
        _profiles.add(profile);
      }
    });
    await _saveProfiles();
  }

  Future<void> _openAddChildLogin() async {
    final added = await Navigator.push<List<LinkedChildProfile>>(
      context,
      MaterialPageRoute(
        builder: (_) => ParentChildLoginScreen(nextColorIndex: _profiles.length),
      ),
    );
    if (added != null && added.isNotEmpty) {
      await _mergeProfiles(added);
    }
  }

  void _openSettings() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الإعدادات',
              style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeModeService.themeModeNotifier,
                builder: (_, mode, __) {
                  final isLight = mode == ThemeMode.light;
                  return SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode, size: 18),
                        label: Text('فاتح'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode, size: 18),
                        label: Text('ليلي'),
                      ),
                    ],
                    selected: {isLight ? ThemeMode.light : ThemeMode.dark},
                    onSelectionChanged: (s) => ThemeModeService.setMode(s.first),
                  );
                },
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<CloudAiStatus>(
                valueListenable: CloudAiService.statusNotifier,
                builder: (_, st, __) => ListTile(
                  dense: true,
                  leading:
                      const Icon(Icons.psychology, color: Color(0xFF10B981)),
                  title: Text(st.isReady
                      ? 'المربي الذكي السحابي: متصل ✅'
                      : 'المربي الذكي المحلي: جاهز دائماً 🟠'),
                  subtitle: Text('النموذج: ${st.activeModel}'),
                ),
              ),
              const SizedBox(height: 6),
              const Text('التواصل المدرسي — الإصدار v$kParentAppVersion',
                  style: TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_profiles.isEmpty) {
      return ParentChildLoginScreen(
        nextColorIndex: 0,
        isFirstOnboarding: true,
        onLoggedIn: (list) async {
          await _mergeProfiles(list);
        },
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          foregroundColor: Colors.white,
          title: const Text('التواصل المدرسي — فضاء الأبناء',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          centerTitle: true,
          actions: [
            IconButton(
                icon: const Icon(Icons.settings), onPressed: _openSettings),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.verified_outlined,
                          color: Color(0xFF0F766E), size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'تشمل المنظومة حالياً الثانويات التأهيلية المنخرطة في شبكة أرجان. جلستك محفوظة دائماً على هذا الجهاز.',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'من تودّ متابعة مساره اليوم؟',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'اختر ملف ابنك/ابنتك للاطلاع اللحظي على النقط، الغياب، المواعيد والمربي الذكي',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 18,
                  runSpacing: 18,
                  alignment: WrapAlignment.center,
                  children: [
                    ..._profiles.map((p) {
                      final color =
                          _profileColors[p.colorIndex % _profileColors.length];
                      final initial = p.name.trim().isNotEmpty
                          ? p.name.trim().characters.first
                          : 'ت';
                      return InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChildDashboardScreen(
                                profile: p,
                                allProfiles: _profiles,
                              ),
                            ),
                          );
                        },
                        onLongPress: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: const Text('إزالة الملف'),
                                content: Text(
                                    'هل تريد إزالة ملف ${p.name} من هذا الجهاز؟'),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('إلغاء')),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.red),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('إزالة',
                                        style: TextStyle(color: Colors.white)),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (ok == true) {
                            setState(() => _profiles.remove(p));
                            await _saveProfiles();
                          }
                        },
                        child: SizedBox(
                          width: 140,
                          child: Column(
                            children: [
                              Container(
                                width: 108,
                                height: 108,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      color,
                                      color.withValues(alpha: 0.72)
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(24),
                                  boxShadow: [
                                    BoxShadow(
                                      color: color.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 44,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                p.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${p.className} • ${p.schoolName}',
                                style: const TextStyle(
                                    color: Colors.grey, fontSize: 10.5),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: _openAddChildLogin,
                      child: SizedBox(
                        width: 140,
                        child: Column(
                          children: [
                            Container(
                              width: 108,
                              height: 108,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                    color: Colors.grey.withValues(alpha: 0.6),
                                    width: 2),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(Icons.add,
                                  size: 44, color: Colors.grey),
                            ),
                            const SizedBox(height: 10),
                            const Text('إضافة ابن(ة)',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5)),
                            const Text('قن سري أو QR',
                                style: TextStyle(
                                    color: Colors.grey, fontSize: 10.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
                const Text(
                  'ملاحظة: اضغط مطوّلاً على أي ملف لإزالته • الإصدار v$kParentAppVersion',
                  style: TextStyle(color: Colors.grey, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// شاشة دخول بدون رقم هاتف:
/// أ) القن السري للتلميذ (رقم مسار + القن السري للتلميذ)
/// ب) القن السري للولي (أي رقم مسار لأحد الأبناء + القن السري للولي -> جلب كل الأبناء عبر الثانويات المنخرطة)
/// ج) مسح البطاقة التربوية (QR) بالكاميرا
class ParentChildLoginScreen extends StatefulWidget {
  final int nextColorIndex;
  final bool isFirstOnboarding;
  final ValueChanged<List<LinkedChildProfile>>? onLoggedIn;

  const ParentChildLoginScreen({
    super.key,
    required this.nextColorIndex,
    this.isFirstOnboarding = false,
    this.onLoggedIn,
  });

  @override
  State<ParentChildLoginScreen> createState() => _ParentChildLoginScreenState();
}

class _ParentChildLoginScreenState extends State<ParentChildLoginScreen> {
  final _massarCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  String _loginMode = 'guardian_pin'; // 'guardian_pin' | 'student_pin'
  bool _loading = false;
  bool _obscurePin = true;
  String _error = '';

  @override
  void dispose() {
    _massarCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  List<LinkedChildProfile> _toProfiles(List<VerifiedStudentItem> items) {
    return List.generate(
      items.length,
      (i) => LinkedChildProfile(
        schoolCode: items[i].schoolCode,
        massarCode: items[i].massarCode,
        name: items[i].studentName,
        className: items[i].className,
        schoolName: items[i].schoolName,
        guardianId: items[i].guardianId,
        colorIndex: widget.nextColorIndex + i,
      ),
    );
  }

  Future<void> _finishLogin(StudentLoginResult result) async {
    if (!mounted) return;
    if (!result.success || result.students.isEmpty) {
      setState(() {
        _loading = false;
        _error = result.errorMessage;
      });
      return;
    }

    final profiles = _toProfiles(result.students);
    setState(() => _loading = false);
    if (widget.onLoggedIn != null) {
      widget.onLoggedIn!(profiles);
    } else if (mounted) {
      Navigator.pop(context, profiles);
    }
  }

  Future<void> _verifyLogin() async {
    setState(() {
      _loading = true;
      _error = '';
    });

    final result = _loginMode == 'student_pin'
        ? await ParentDataService.loginWithStudentPin(
            massarCode: _massarCtrl.text,
            studentPin: _pinCtrl.text,
          )
        : await ParentDataService.loginWithGuardianPin(
            massarCode: _massarCtrl.text,
            guardianPin: _pinCtrl.text,
          );

    await _finishLogin(result);
  }

  Future<void> _openQrScanner() async {
    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _QrScannerScreen()),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    final res = await ParentDataService.loginWithQrPayload(raw);
    await _finishLogin(res);
  }

  @override
  Widget build(BuildContext context) {
    final isGuardian = _loginMode == 'guardian_pin';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: widget.isFirstOnboarding
            ? null
            : AppBar(
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                title: const Text('إضافة ابن(ة)'),
              ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22)),
                elevation: 6,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircleAvatar(
                        radius: 36,
                        backgroundColor: Color(0xFF0F766E),
                        child: Icon(Icons.family_restroom,
                            color: Colors.white, size: 38),
                      ),
                      const SizedBox(height: 12),
                      const Text('التواصل المدرسي',
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      const Text(
                        'تشمل المنظومة حالياً الثانويات التأهيلية المنخرطة في شبكة أرجان',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Color(0xFF0F766E),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'guardian_pin',
                            icon: Icon(Icons.groups, size: 17),
                            label: Text('القن السري للولي',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                          ButtonSegment(
                            value: 'student_pin',
                            icon: Icon(Icons.school, size: 17),
                            label: Text('القن السري للتلميذ',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                        ],
                        selected: {_loginMode},
                        onSelectionChanged: (s) =>
                            setState(() => _loginMode = s.first),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isGuardian
                              ? 'أدخل رقم مسار أي ابن من أبنائك + القن السري للولي لجلب جميع الأبناء تلقائياً عبر الثانويات التأهيلية المنخرطة.'
                              : 'أدخل رقم مسار التلميذ + القن السري للتلميذ لمتابعة ملفه مباشرة.',
                          style: const TextStyle(fontSize: 11.5),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _massarCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: isGuardian
                              ? 'رقم مسار أحد الأبناء'
                              : 'رقم المسار للتلميذ',
                          prefixIcon: const Icon(Icons.badge),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pinCtrl,
                        obscureText: _obscurePin,
                        decoration: InputDecoration(
                          labelText: isGuardian
                              ? 'القن السري للولي'
                              : 'القن السري للتلميذ',
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePin
                                ? Icons.visibility
                                : Icons.visibility_off),
                            onPressed: () =>
                                setState(() => _obscurePin = !_obscurePin),
                          ),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onSubmitted: (_) => _verifyLogin(),
                      ),
                      if (_error.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(_error,
                            style: const TextStyle(
                                color: Colors.redAccent, fontSize: 12),
                            textAlign: TextAlign.center),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _loading ? null : _verifyLogin,
                          icon: _loading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.login),
                          label: Text(
                            _loading ? 'جاري التحقق...' : 'تفعيل ودخول دائم',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Row(
                        children: [
                          Expanded(child: Divider()),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: Text('أو بضغطة واحدة',
                                style:
                                    TextStyle(color: Colors.grey, fontSize: 11)),
                          ),
                          Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F766E),
                            side: const BorderSide(
                                color: Color(0xFF0F766E), width: 1.5),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _loading ? null : _openQrScanner,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text(
                            'مسح البطاقة التربوية (QR)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '🔒 تُحفظ جلستك محلياً بشكل دائم ولن تتأثر بتوقف موقع مسار أو تغيير كلمة المرور فيه.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// شاشة ماسح كود QR للبطاقة التربوية
class _QrScannerScreen extends StatefulWidget {
  const _QrScannerScreen();

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          foregroundColor: Colors.white,
          title: const Text('مسح البطاقة التربوية (QR)'),
        ),
        body: Stack(
          children: [
            MobileScanner(
              onDetect: (capture) {
                if (_handled) return;
                for (final barcode in capture.barcodes) {
                  final raw = barcode.rawValue;
                  if (raw != null && raw.trim().isNotEmpty) {
                    _handled = true;
                    Navigator.pop(context, raw.trim());
                    return;
                  }
                }
              },
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.all(20),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'وجّه الكاميرا نحو رمز QR الموجود في البطاقة التربوية للتلميذ',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// لوحة تتبع الابن(ة) اللحظية عبر StreamBuilder مع 6 تبويبات تشمل المواعيد الإدارية والمربي الذكي
class ChildDashboardScreen extends StatefulWidget {
  final LinkedChildProfile profile;
  final List<LinkedChildProfile> allProfiles;

  const ChildDashboardScreen({
    super.key,
    required this.profile,
    required this.allProfiles,
  });

  @override
  State<ChildDashboardScreen> createState() => _ChildDashboardScreenState();
}

class _ChildDashboardScreenState extends State<ChildDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  late Stream<ChildDataBundle> _stream;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    unawaited(CloudAiService.bindSchoolCode(widget.profile.schoolCode));
    _stream = ParentDataService.watchChildData(
      schoolCode: widget.profile.schoolCode,
      massarCode: widget.profile.massarCode,
      className: widget.profile.className,
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _stream = ParentDataService.watchChildData(
        schoolCode: widget.profile.schoolCode,
        massarCode: widget.profile.massarCode,
        className: widget.profile.className,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.name,
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.bold)),
              Text('${p.className} • ${p.schoolName}',
                  style: const TextStyle(fontSize: 11, color: Colors.white70)),
            ],
          ),
          actions: [
            if (widget.allProfiles.length > 1)
              PopupMenuButton<LinkedChildProfile>(
                tooltip: 'تبديل الابن(ة)',
                icon: const Icon(Icons.switch_account),
                onSelected: (next) {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChildDashboardScreen(
                        profile: next,
                        allProfiles: widget.allProfiles,
                      ),
                    ),
                  );
                },
                itemBuilder: (_) => widget.allProfiles
                    .map((cp) => PopupMenuItem(
                        value: cp,
                        child: Text(
                            '${cp.name} (${cp.className} - ${cp.schoolName})')))
                    .toList(),
              ),
            IconButton(
              tooltip: 'الوضع الفاتح / الليلي',
              icon: Icon(ThemeModeService.isDark
                  ? Icons.light_mode
                  : Icons.dark_mode),
              onPressed: ThemeModeService.toggle,
            ),
            IconButton(
                tooltip: 'تحديث لحظي',
                icon: const Icon(Icons.refresh),
                onPressed: _refresh),
          ],
          bottom: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: const [
              Tab(text: 'الرئيسية'),
              Tab(text: 'النقط'),
              Tab(text: 'ملاحظات الأساتذة'),
              Tab(text: 'الغياب والتقارير'),
              Tab(text: 'المواعيد الإدارية'),
              Tab(text: 'المربي الذكي ✨'),
            ],
          ),
        ),
        body: StreamBuilder<ChildDataBundle>(
          stream: _stream,
          builder: (context, snap) {
            final d = snap.data;
            if (d == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final avg = d.averageGrade;

            return TabBarView(
              controller: _tabCtrl,
              children: [
                // 1. الرئيسية
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (d.loadedFromCompactArchive)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: const [
                            Icon(Icons.bolt,
                                size: 15, color: Color(0xFF10B981)),
                            SizedBox(width: 4),
                            Text(
                              'مزامنة لحظية نشطة • أرشيف سنوي كامل متاح بدون أنترنت',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF10B981)),
                            ),
                          ],
                        ),
                      ),
                    Card(
                      color: const Color(0xFF0F766E),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Colors.white24,
                          child: Icon(Icons.psychology, color: Colors.white),
                        ),
                        title: const Text(
                          'المربي الذكي — أستاذ ومستشار توجيه 🌟',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14),
                        ),
                        subtitle: Text(
                          d.needsAdminAppointment
                              ? 'ينصحك المربي بحجز موعد قريب مع الإدارة — اضغط للاستشارة'
                              : 'اضغط لتحليل النقط والغياب وخطة المواكبة الدراسية',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.arrow_back_ios,
                            color: Colors.white, size: 16),
                        onTap: () => _tabCtrl.animateTo(5),
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView.count(
                      crossAxisCount:
                          MediaQuery.of(context).size.width > 700 ? 4 : 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1.45,
                      children: [
                        _statCard(
                          'غياب غير مبرر',
                          '${d.totalUnjustifiedDisplay.toStringAsFixed(0)} س',
                          Icons.schedule,
                          const Color(0xFFEF4444),
                        ),
                        _statCard(
                          'غياب مبرر',
                          '${d.justifiedHours.toStringAsFixed(0)} س',
                          Icons.verified,
                          const Color(0xFF10B981),
                        ),
                        _statCard(
                          'معدل النقط',
                          avg == null
                              ? '—'
                              : '${avg.toStringAsFixed(2)} / 20',
                          Icons.grade,
                          const Color(0xFF0EA5E9),
                        ),
                        _statCard(
                          'التقارير التأديبية',
                          '${d.totalReports}',
                          Icons.warning_amber,
                          const Color(0xFFF59E0B),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _tabCtrl.animateTo(4),
                      icon: const Icon(Icons.calendar_month),
                      label: const Text(
                        'طلب موعد مع الإدارة / الحراسة العامة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('آخر الإشعارات المرسلة:',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    if (d.notifications.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد إشعارات مسجلة حالياً.'),
                        ),
                      )
                    else
                      ...d.notifications.take(6).map(
                            (n) => Card(
                              child: ListTile(
                                leading: const Icon(
                                    Icons.notifications_active,
                                    color: Color(0xFF0F766E)),
                                title: Text(
                                  '${n['category']} • ${n['channel']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                                subtitle: Text(
                                  '${n['text']}\n${n['date']}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ),
                  ],
                ),

                // 2. النقط
                d.grades.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'لم يتم نشر نقط الفروض بعد.\nستظهر هنا فور تحيين الإدارة أو ورقة تنقيط الأستاذ.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: d.grades.length,
                        itemBuilder: (_, i) {
                          final g = d.grades[i];
                          final val = double.tryParse(
                                  '${g['note']}'.replaceAll(',', '.')) ??
                              -1;
                          final color = val == 0
                              ? Colors.red
                              : (val > 0 && val < 10
                                  ? Colors.orange
                                  : const Color(0xFF10B981));
                          final exNum =
                              int.tryParse('${g['exam_number'] ?? 1}') ?? 1;
                          final examLabel = exNum == 0
                              ? 'الأنشطة المندمجة'
                              : 'الفرض $exNum';
                          final isFromTeacher =
                              g['source'] == 'teacher_mark_sheet';
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: color.withValues(alpha: 0.15),
                                child: Icon(Icons.menu_book, color: color),
                              ),
                              title: Text('${g['subject']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              subtitle: Text(isFromTeacher
                                  ? '$examLabel • محيّنة لحظياً من ورقة التنقيط'
                                  : examLabel),
                              trailing: Text(
                                '${g['note']} / 20',
                                style: TextStyle(
                                    color: color,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          );
                        },
                      ),

                // 3. ملاحظات الأساتذة
                d.teacherRemarks.isEmpty
                    ? const Center(
                        child: Text('لا توجد ملاحظات مسجلة حالياً.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: d.teacherRemarks.length,
                        itemBuilder: (_, i) {
                          final r = d.teacherRemarks[i];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.rate_review,
                                  color: Color(0xFF0EA5E9)),
                              title: Text('${r['text']}',
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                'ملاحظة تربوية عامة (هيئة التدريس) • ${r['date']} • ${r['channel']}',
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey),
                              ),
                            ),
                          );
                        },
                      ),

                // 4. الغياب والتقارير التأديبية والإشعارات
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('ملخص المواظبة والتقارير التأديبية',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15)),
                            const Divider(),
                            Text(
                                'ساعات الغياب غير المبررة: ${d.totalUnjustifiedDisplay.toStringAsFixed(0)} س'
                                '${d.liveTeacherAbsentHours > 0 ? ' (منها ${d.liveTeacherAbsentHours.toStringAsFixed(0)} س مرصودة مباشرة من الحصص)' : ''}'),
                            Text(
                                'ساعات الغياب المبررة: ${d.justifiedHours.toStringAsFixed(0)} س'),
                            Text('عدد التأخرات: ${d.tardinessCount}'),
                            const SizedBox(height: 6),
                            Text(
                              'التقارير التأديبية (${d.totalReports}): '
                              'فردية ${d.reportsIndividual} | جماعية ${d.reportsCollective} | تنظيمية ${d.reportsOrg} | جسيمة ${d.reportsSevere}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            if (d.commitmentsCount > 0)
                              Text('عدد الالتزامات: ${d.commitmentsCount}'),
                          ],
                        ),
                      ),
                    ),
                    if (d.disciplinaryItems.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('تفاصيل التقارير التأديبية والسلوكية:',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      ...d.disciplinaryItems.map(
                        (item) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.gavel,
                                color: Color(0xFFF59E0B)),
                            title: Text('${item['category']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text(
                                '${item['text']}\nالتاريخ: ${item['date']}'),
                          ),
                        ),
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                          'الأرشيف السنوي الكامل للإشعارات (بدون حذف):',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    if (d.notifications.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: Text('لا توجد إشعارات مرسلة حالياً.'),
                        ),
                      )
                    else
                      ...d.notifications.map(
                        (n) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.mark_chat_read,
                                color: Color(0xFF0F766E)),
                            title: Text('${n['category']} • ${n['channel']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text(
                                '${n['text']}\nالتاريخ: ${n['date']}'),
                          ),
                        ),
                      ),
                  ],
                ),

                // 5. المواعيد الإدارية الذكية (قفل لحظي)
                ParentAppointmentsTab(
                  schoolCode: p.schoolCode,
                  schoolName: p.schoolName,
                  massarCode: p.massarCode,
                  studentName: p.name,
                  className: p.className,
                  data: d,
                ),

                // 6. المربي الذكي (أستاذ ومربي ومستشار توجيه)
                ParentAiMentorTab(
                  schoolCode: p.schoolCode,
                  studentName: p.name,
                  className: p.className,
                  schoolName: p.schoolName,
                  data: d,
                  onNavigateToAppointments: () => _tabCtrl.animateTo(4),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _statCard(String label, String val, IconData icon, Color color) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 6),
            Text(val,
                style: TextStyle(
                    color: color, fontSize: 18, fontWeight: FontWeight.bold)),
            Text(label,
                style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
