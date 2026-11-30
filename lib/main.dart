
import 'dart:async';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:file_selector/file_selector.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:open_file/open_file.dart';
import 'firebase_options.dart';

class UniversalUpdateChecker {
  // 🟢 الرابط المباشر المحدث لـ Gist
  static const String jsonConfigUrl = 'https://gist.githubusercontent.com/elmehdiarjan-beep/1c83f58751e78c6f002a2527567edafe/raw/version.json';

  static Future<void> checkForUpdate(BuildContext context) async {
    try {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      int currentBuildNumber = int.tryParse(packageInfo.buildNumber) ?? 0;

      final response = await http.get(Uri.parse(jsonConfigUrl));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        int latestBuildNumber = data['latest_build_number'] ?? 0;
        String latestVersion = data['latest_version'] ?? '';

        if (currentBuildNumber < latestBuildNumber) {
          if (!context.mounted) return;

          String targetUrl = _getPlatformUrl(data['urls']);

          if (targetUrl.isNotEmpty) {
            _showUpdateDialog(context, latestVersion, targetUrl);
          }
        }
      }
    } catch (e) {
      debugPrint('Universal Update Check Error: $e');
    }
  }

  static String _getPlatformUrl(Map<String, dynamic> urls) {
    if (kIsWeb) {
      return urls['github_release'] ?? '';
    } else if (Platform.isAndroid) {
      return urls['android_play_store'] ?? urls['github_release'] ?? '';
    } else if (Platform.isIOS) {
      return urls['ios_app_store'] ?? '';
    } else if (Platform.isWindows) {
      return urls['windows_store'] ?? urls['github_release'] ?? '';
    } else if (Platform.isMacOS) {
      return urls['github_release'] ?? '';
    }
    return urls['github_release'] ?? '';
  }

  static void _showUpdateDialog(BuildContext context, String version, String targetUrl) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.system_update_rounded, color: Color(0xFF38BDF8), size: 28),
                SizedBox(width: 10),
                Text(
                  'تحديث جديد متوفر',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            content: Text(
              'يتوفر إصدار جديد ($version) من التطبيق. هل ترغب في التحديث الآن؟',
              style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'لاحقاً',
                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: () async {
                  Navigator.pop(context);
                  final Uri uri = Uri.parse(targetUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: const Text(
                  'تحديث الآن',
                  style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
String getGeneratorPath() {
  String appDir = File(Platform.resolvedExecutable).parent.path;
  return '$appDir\\data\\flutter_assets\\assets\\bin\\generate_pdf_word.exe';
}

List<dynamic> globalStudentsData = [];
Map<String, Map<String, String>> globalTuteursDb = {};

String globalGardien1Phone = '';
String globalGardien2Phone = '';
String globalNatirPhone = '';
String globalDirecteurPhone = '';

List<dynamic> globalPendingMassarEdits = [];
List<dynamic> globalTimetableRows = [];
List<dynamic> globalProfsRows = [];
List<dynamic> globalNotesRows = [];

bool isTeachersImported = false;
int importedTeachersCount = 0;

bool isTimetableImported = false;
int importedTimetableCount = 0;

String cleanPdfText(String text) {
  if (text.isEmpty) return text;
  return text.replaceAll(RegExp(r'[^\x20-\x7E\u0600-\u06FF\u0750-\u077F]'), '').trim();
}

bool _areSubjectsMatching(String s1, String s2) {
  String a = s1.trim().toLowerCase();
  String b = s2.trim().toLowerCase();
  if (a == b) return true;

  Map<String, List<String>> synonyms = {
    'eps': ['التربية البدنية', 'ت بدنية', 'ت.بدنية', 'رياضية', 'eps', 'sport', 'physique', 'ed physique'],
    'fr': ['فرنسية', 'فرنسيه', 'اللغة الفرنسية', 'fr', 'french', 'français', 'francais'],
    'pc': ['فيزياء', 'كيمياء', 'الفيزياء والكيمياء', 'pc', 'physique', 'chimie', 'phys'],
    'mth': ['الرياضيات', 'مات', 'math', 'mth', 'mathématiques', 'mathematics', 'maths'],
    'svt': ['علوم الحياة والأرض', 'أرض', 'سفط', 'svt', 'science', 'naturelles', 'sn'],
    'info': ['إعلاميات', 'المعلوميات', 'حسبان', 'info', 'informatique'],
    'hg': ['الاجتماعيات', 'تاريخ', 'جغرافيا', 'hg', 'hist', 'histoire', 'géographie', 'geo'],
    'phil': ['الفلسفة', 'فلسفه', 'phil', 'philosophie', 'philo'],
    'ar': ['عربية', 'عربيه', 'اللغة العربية', 'arabe', 'arabic'],
    'ei': ['إسلامية', 'التربية الإسلامية', 'إسلاميات', 'ei', 'isl', 'islamique', 'islam'],
    'eng': ['إنجليزية', 'انجلزية', 'انكليزية', 'eng', 'ang', 'anglais', 'english'],
    'trad': ['ترجمة', 'traduction', 'trad'],
  };

  String getStandardKey(String input) {
    for (var entry in synonyms.entries) {
      if (input == entry.key) return entry.key;
      for (var syn in entry.value) {
        if (input == syn) return entry.key;
        if (input.contains(syn)) {
          if (syn.length <= 2) continue;
          return entry.key;
        }
      }
    }
    return input;
  }

  return getStandardKey(a) == getStandardKey(b);
}

Future<void> _launchContactAction(String phone, String action) async {
  if (phone.isEmpty) return;
  String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
  Uri? uri;
  if (action == 'call') uri = Uri(scheme: 'tel', path: cleanPhone);
  if (action == 'sms') uri = Uri(scheme: 'sms', path: cleanPhone);
  if (action == 'whatsapp') {
    if (cleanPhone.startsWith('0')) cleanPhone = '+212${cleanPhone.substring(1)}';
    uri = Uri.parse('https://wa.me/$cleanPhone');
  }
  if (uri != null && await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

Future<void> showAdministrationContactsDialog(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;

  String schoolCode = prefs.getString('school_code') ?? '';
  if (schoolCode.isNotEmpty) {
    try {
      var doc = await FirebaseFirestore.instance.collection('schools').doc(schoolCode).get();
      if (doc.exists && doc.data()?['admin_contacts'] != null) {
        Map<String, dynamic> cloudContacts = doc.data()!['admin_contacts'];
        cloudContacts.forEach((key, val) {
          prefs.setString(key, val.toString());
        });
      }
    } catch (_) {}
  }

  if (!context.mounted) return;

  final TextEditingController dirController = TextEditingController(text: prefs.getString('admin_dir') ?? '');
  final TextEditingController nazirController = TextEditingController(text: prefs.getString('admin_nazir') ?? '');
  final TextEditingController admin1Controller = TextEditingController(text: prefs.getString('admin_ext_1') ?? '');
  final TextEditingController admin2Controller = TextEditingController(text: prefs.getString('admin_ext_2') ?? '');
  final TextEditingController adminAst1Controller = TextEditingController(text: prefs.getString('admin_ast_1') ?? '');
  final TextEditingController adminAst2Controller = TextEditingController(text: prefs.getString('admin_ast_2') ?? '');
  final TextEditingController ecoController = TextEditingController(text: prefs.getString('admin_eco') ?? '');
  final TextEditingController secController = TextEditingController(text: prefs.getString('admin_sec') ?? '');
  final TextEditingController labController = TextEditingController(text: prefs.getString('admin_lab') ?? '');
  final TextEditingController secIn1Controller = TextEditingController(text: prefs.getString('admin_secin_1') ?? '');
  final TextEditingController secIn2Controller = TextEditingController(text: prefs.getString('admin_secin_2') ?? '');

  showDialog(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: const Color(0xFF1F2937),
        title: const Row(
          children: [
            Icon(Icons.admin_panel_settings, color: Color(0xFFFDE047), size: 22),
            SizedBox(width: 8),
            Text('🏢 أرقام هواتف الإدارة التربوية', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
          ],
        ),
        content: SizedBox(
          width: 450,
          height: 400,
          child: ListView(
            children: [
              buildAdminContactItem('المدير', dirController),
              const SizedBox(height: 10),
              buildAdminContactItem('الناظر', nazirController),
              const SizedBox(height: 10),
              buildAdminContactItem('الحارس العام 1', admin1Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('الحارس العام 2', admin2Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('مساعد الحارس العام 1', adminAst1Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('مساعد الحارس العام 2', adminAst2Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('المقتصد', ecoController),
              const SizedBox(height: 10),
              buildAdminContactItem('الكاتب', secController),
              const SizedBox(height: 10),
              buildAdminContactItem('محضر المختبر', labController),
              const SizedBox(height: 10),
              buildAdminContactItem('الأمن الداخلي 1', secIn1Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('الأمن الداخلي 2', secIn2Controller),
              const SizedBox(height: 10),
              buildAdminContactItem('ARJAN (رقم المطور)', TextEditingController(text: '0706438755'), isReadOnly: true),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              try {
                const XTypeGroup excelGroup = XTypeGroup(label: 'Excel Files', extensions: <String>['xlsx', 'xls']);
                final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
                if (file == null) return;

                Uint8List bytes = await file.readAsBytes();
                var excel = Excel.decodeBytes(bytes);

                for (var table in excel.tables.keys) {
                  var sheet = excel.tables[table];
                  if (sheet == null) continue;

                  for (var row in sheet.rows) {
                    if (row.length > 6) {
                      String task = row[5]?.value?.toString().trim() ?? '';
                      String phone = row[6]?.value?.toString().trim() ?? '';

                      if (phone.endsWith('.0')) {
                        phone = phone.substring(0, phone.length - 2);
                      }
                      if (!phone.startsWith('0') && phone.length == 9) phone = '0$phone';

                      if (task == 'المدير') dirController.text = phone;
                      if (task == 'الناظر') nazirController.text = phone;
                      if (task == 'الحارس العام 1') admin1Controller.text = phone;
                      if (task == 'الحارس العام 2') admin2Controller.text = phone;
                      if (task == 'مساعد الحارس العام 1') adminAst1Controller.text = phone;
                      if (task == 'مساعد الحارس العام 2') adminAst2Controller.text = phone;
                      if (task == 'المقتصد') ecoController.text = phone;
                      if (task == 'الكاتب') secController.text = phone;
                      if (task == 'محضر المختبر') labController.text = phone;
                      if (task == 'الأمن الداخلي 1') secIn1Controller.text = phone;
                      if (task == 'الأمن الداخلي 2') secIn2Controller.text = phone;
                    }
                  }
                }
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('✅ تم استيراد أرقام الإدارة بنجاح'), backgroundColor: Colors.green));
              } catch (e) {
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('❌ خطأ في قراءة ملف الإكسل'), backgroundColor: Colors.red));
              }
            },
            icon: const Icon(Icons.file_upload, size: 13, color: Colors.white),
            label: const Text('استيراد', style: TextStyle(color: Colors.white, fontSize: 12)),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await prefs.setString('admin_dir', dirController.text.trim());
              await prefs.setString('admin_nazir', nazirController.text.trim());
              await prefs.setString('admin_ext_1', admin1Controller.text.trim());
              await prefs.setString('admin_ext_2', admin2Controller.text.trim());
              await prefs.setString('admin_ast_1', adminAst1Controller.text.trim());
              await prefs.setString('admin_ast_2', adminAst2Controller.text.trim());
              await prefs.setString('admin_eco', ecoController.text.trim());
              await prefs.setString('admin_sec', secController.text.trim());
              await prefs.setString('admin_lab', labController.text.trim());
              await prefs.setString('admin_secin_1', secIn1Controller.text.trim());
              await prefs.setString('admin_secin_2', secIn2Controller.text.trim());

              String schoolCode = prefs.getString('school_code') ?? '';
              if (schoolCode.isNotEmpty) {
                Map<String, String> adminContacts = {
                  'admin_dir': dirController.text.trim(),
                  'admin_nazir': nazirController.text.trim(),
                  'admin_ext_1': admin1Controller.text.trim(),
                  'admin_ext_2': admin2Controller.text.trim(),
                  'admin_ast_1': adminAst1Controller.text.trim(),
                  'admin_ast_2': adminAst2Controller.text.trim(),
                  'admin_eco': ecoController.text.trim(),
                  'admin_sec': secController.text.trim(),
                  'admin_lab': labController.text.trim(),
                  'admin_secin_1': secIn1Controller.text.trim(),
                  'admin_secin_2': secIn2Controller.text.trim(),
                };
                await FirebaseFirestore.instance.collection('schools').doc(schoolCode).set({
                  'admin_contacts': adminContacts,
                  'updated_at': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true));
              }

              if (!ctx.mounted) return;
              Navigator.pop(ctx);

              messenger.showSnackBar(
                  const SnackBar(content: Text('✅ تم حفظ وتحديث أرقام الإدارة بنجاح'))
              );
            },
            icon: const Icon(Icons.save, size: 13, color: Colors.white),
            label: const Text('حفظ', style: TextStyle(color: Colors.white, fontSize: 12)),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
          ),
        ],
      ),
    ),
  );
}

// 🟢 التصميم الجديد لحقل الإدخال مع الأزرار الثلاثة
Widget buildAdminContactItem(String title, TextEditingController controller, {bool isReadOnly = false}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        // حقل الإدخال (على اليمين)
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 🟢 تغيير لون العنوان إلى أزرق مميز
              Text(title, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              TextField(
                controller: controller,
                readOnly: isReadOnly,
                style: TextStyle(color: isReadOnly ? const Color(0xFFFDE047) : Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  hintText: 'أدخل رقم الهاتف...',
                  hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // الأزرار الثلاثة (على اليسار)
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.only(top: 18.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'call'),
                  child: CircleAvatar(radius: 14, backgroundColor: Colors.blue[800], child: const Icon(Icons.phone, size: 13, color: Colors.white)),
                ),
                // 🟢 زر الواتساب بلون أخضر مميز وأيقونة مختلفة لتفادي التشابه
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'whatsapp'),
                  child: const CircleAvatar(radius: 14, backgroundColor: Color(0xFF25D366), child: Icon(Icons.wechat, size: 16, color: Colors.white)),
                ),
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'sms'),
                  child: CircleAvatar(radius: 14, backgroundColor: Colors.blue[800], child: const Icon(Icons.sms, size: 13, color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase Init Error: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'أرجان للتدبير المدرسي',
      locale: const Locale('ar', 'MA'),
      supportedLocales: const [
        Locale('ar', 'MA'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF111827),
        primarySwatch: Colors.blue,
      ),
      home: const ActivationWrapper(),
    );
  }
}

class ActivationWrapper extends StatefulWidget {
  const ActivationWrapper({super.key});

  @override
  State<ActivationWrapper> createState() => _ActivationWrapperState();
}

class _ActivationWrapperState extends State<ActivationWrapper> {
  bool _isActivated = false;
  bool _isLoading = true;
  StreamSubscription<DocumentSnapshot>? _deviceSubscription;

  @override
  void initState() {
    super.initState();
    _checkCloudActivation();
  }

  @override
  void dispose() {
    _deviceSubscription?.cancel();
    super.dispose();
  }

  // 🟢 دالة لجلب أو إنشاء معرّف جهاز فريد محلياً
  Future<String> _getUniqueDeviceId(SharedPreferences prefs) async {
    String? savedDeviceId = prefs.getString('custom_device_id');
    if (savedDeviceId != null && savedDeviceId.isNotEmpty) {
      return savedDeviceId;
    }

    String deviceId = 'PC-ARJAN-01';
    try {
      final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
      if (kIsWeb) {
        deviceId = 'WEB-${DateTime.now().millisecondsSinceEpoch}';
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        deviceId = androidInfo.id.toUpperCase();
      } else if (defaultTargetPlatform == TargetPlatform.windows) {
        WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        deviceId = winInfo.deviceId.toUpperCase();
      }
    } catch (_) {
      deviceId = 'DEV-${DateTime.now().millisecondsSinceEpoch}';
    }

    await prefs.setString('custom_device_id', deviceId);
    return deviceId;
  }

  Future<void> _checkCloudActivation() async {
    final prefs = await SharedPreferences.getInstance();
    bool localActivated = prefs.getBool('is_app_activated') ?? false;
    String schoolCode = prefs.getString('school_code') ?? '';

    if (localActivated && schoolCode.isNotEmpty) {
      try {
        String currentDeviceId = await _getUniqueDeviceId(prefs);

        // 🟢 الاستماع اللحظي لتغييرات Firestore
        _deviceSubscription = FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('devices')
            .doc(currentDeviceId)
            .snapshots()
            .listen((deviceDoc) async {
          if (deviceDoc.exists && deviceDoc.data()?['status'] == 'approved') {
            if (mounted) {
              setState(() {
                _isActivated = true;
                _isLoading = false;
              });
            }
          } else {
            // 🚨 عند حذف الجهاز أو رفض التفعيل: مسح الذاكرة والخروج لصفحة التفعيل فوراً
            await prefs.clear();

            if (mounted) {
              setState(() {
                _isActivated = false;
                _isLoading = false;
              });

              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (context) => const ActivationPage()),
                    (route) => false,
              );
            }
          }
        }, onError: (error) async {
          await prefs.setBool('is_app_activated', false);
          if (mounted) {
            setState(() {
              _isActivated = false;
              _isLoading = false;
            });
          }
        });
        return;
      } catch (_) {
        setState(() {
          _isActivated = localActivated;
          _isLoading = false;
        });
        return;
      }
    }

    setState(() {
      _isActivated = false;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8))),
      );
    }
    return _isActivated ? const DashboardPage() : const ActivationPage();
  }
}

// ==================== 2. ActivationPage (محدثة لربط معرف الجهاز) ====================

class ActivationPage extends StatefulWidget {
  const ActivationPage({super.key});

  @override
  State<ActivationPage> createState() => _ActivationPageState();
}

class _ActivationPageState extends State<ActivationPage> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _schoolCodeController = TextEditingController();
  final TextEditingController _adminNameController = TextEditingController();

  String _errorMessage = '';
  String _deviceId = 'جاري الجلب...';

  @override
  void initState() {
    super.initState();
    _getDeviceUniqueId();
  }

  @override
  void dispose() {
    _codeController.dispose();
    _phoneController.dispose();
    _schoolCodeController.dispose();
    _adminNameController.dispose();
    super.dispose();
  }
// 🟢 دالة توليد كود التفعيل الجديدة
  Future<String> generateExpectedCode({
    required String schoolCode,
    required String adminName,
    required String adminPhone,
  }) async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    String packageName = packageInfo.packageName;

    String cleanSchool = schoolCode.trim().toUpperCase();
    String cleanName = adminName.trim().toLowerCase();
    String cleanPhone = adminPhone.trim().replaceAll(' ', '');
    const String secretKey = "ARJAN_SECRET_KEY";

    // 🟢 إزالة deviceId لتوليد نفس كود التفعيل على الأندرويد و Windows
    String baseString = "$packageName-$cleanSchool-$cleanPhone-$cleanName-$secretKey";

    var bytes = utf8.encode(baseString);
    var digest = md5.convert(bytes);
    String fullHash = digest.toString().toUpperCase();

    return "ARJAN-${fullHash.substring(0, 4)}-${fullHash.substring(4, 8)}";
  }

  // 🟢 جلب نفس معرف الجهاز المحفوظ لضمان التطابق مع ActivationWrapper
  Future<void> _getDeviceUniqueId() async {
    final prefs = await SharedPreferences.getInstance();
    String? savedDeviceId = prefs.getString('custom_device_id');

    if (savedDeviceId != null && savedDeviceId.isNotEmpty) {
      setState(() => _deviceId = savedDeviceId);
      return;
    }

    String deviceId = 'PC-ARJAN-01';
    try {
      final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
      if (kIsWeb) {
        deviceId = 'WEB-${DateTime.now().millisecondsSinceEpoch}';
      } else if (Platform.isAndroid) {
        final AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        deviceId = androidInfo.id.toUpperCase();
      } else if (Platform.isWindows) {
        final WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        deviceId = winInfo.deviceId.toUpperCase();
      }
    } catch (_) {
      deviceId = 'DEV-${DateTime.now().millisecondsSinceEpoch}';
    }

    await prefs.setString('custom_device_id', deviceId);
    setState(() => _deviceId = deviceId);
  }



  // 2. دالة تسجيل الجهاز في Firestore
  Future<void> _registerDeviceInFirebase(String schoolCode, String phone, String adminName) async {
    try {
      var schoolDocRef = FirebaseFirestore.instance.collection('schools').doc(schoolCode);
      var schoolDoc = await schoolDocRef.get();
      bool schoolExists = schoolDoc.exists;

      var devicesSnapshot = await schoolDocRef.collection('devices').get();
      bool isFirstDevice = !schoolExists || devicesSnapshot.docs.isEmpty;

      if (!schoolExists) {
        await schoolDocRef.set({
          'school_code': schoolCode,
          'school_name': 'مؤسسة تعليمية',
          'region': '',
          'master_device_id': _deviceId,
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      String initialStatus = isFirstDevice ? 'approved' : 'pending';

      await schoolDocRef.collection('devices').doc(_deviceId).set({
        'device_id': _deviceId,
        'admin_phone': phone,
        'admin_name': adminName,
        'user_role': 'إداري',
        'subject': 'إدارة',
        'status': initialStatus,
        'is_master': isFirstDevice,
        'activated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (initialStatus == 'pending') {
        setState(() {
          _errorMessage = '⏳ تم إرسال طلب التفعيل بنجاح. في انتظار موافقة المشرف الرئيسي.';
        });
      }
    } catch (e) {
      debugPrint('Registration Error: $e');
    }
  }

  // 3. دالة التفعيل والتحقق
  Future<void> _verifyAndActivateApp() async {
    String code = _schoolCodeController.text.trim();
    String phone = _phoneController.text.trim();
    String adminName = _adminNameController.text.trim();
    String enteredCode = _codeController.text.trim();

    if (code.isEmpty) {
      setState(() => _errorMessage = '⚠️ المرجو إدخال كود المؤسسة');
      return;
    }

    // 🚨 حماية ضد ثغرة نسخ معرف الهاتف ولصقه في مكان كود التفعيل
    if (enteredCode.isNotEmpty && enteredCode.trim() == _deviceId.trim()) {
      setState(() => _errorMessage = '❌ كود التفعيل غير صحيح (لا يمكن استخدام معرف الهاتف ككود تفعيل)');
      return;
    }

    try {
      String expectedCode = await generateExpectedCode(
        schoolCode: code,
        adminName: adminName,
        adminPhone: phone,
      );

      // 🟢 استخدام المتغير المقارن المحدث
      bool isCodeValid = (enteredCode.isNotEmpty && enteredCode == expectedCode);

      var devDoc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(code)
          .collection('devices')
          .doc(_deviceId)
          .get();

      if (!mounted) return; // 🟢 فحص سياق البناء بعد الاتصال الأول

      if (!devDoc.exists) {
        if (phone.isNotEmpty && adminName.isNotEmpty) {
          await _registerDeviceInFirebase(code, phone, adminName);
          if (!mounted) return;

          devDoc = await FirebaseFirestore.instance
              .collection('schools')
              .doc(code)
              .collection('devices')
              .doc(_deviceId)
              .get();
          if (!mounted) return;
        } else {
          setState(() => _errorMessage = '⚠️ المرجو إدخال اسم المسؤول ورقم الهاتف للتسجيل.');
          return;
        }
      }

      if (devDoc.exists) {
        String status = devDoc.data()?['status'] ?? 'pending';
        bool isMaster = devDoc.data()?['is_master'] ?? false;

        // 🟢 استخدام isCodeValid في شرط التفعيل
        if (isCodeValid || status == 'approved' || isMaster) {
          final prefs = await SharedPreferences.getInstance();

          await prefs.setBool('is_app_activated', true);
          await prefs.setString('school_code', code);
          await prefs.setString('admin_name', adminName);
          await prefs.setString('admin_phone', phone);
          await prefs.setString('user_role', 'إداري');
          await prefs.setString('user_subject', 'إدارة');

          if (!mounted) return; // 🟢 حماية Navigation و ScaffoldMessenger بعد عمليات await

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('✅ تمت الموافقة وتفعيل التطبيق بنجاح! جاري الدخول...'),
              backgroundColor: Colors.green,
            ),
          );

          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (context) => const DashboardPage()),
          );
        } else {
          setState(() {
            _errorMessage = '⏳ طلبك ما زال قيد الانتظار. المرجو من المشرف الضغط على "موافقة" أولاً.';
          });
        }
      } else {
        setState(() {
          _errorMessage = '❌ لم يتم العثور على طلب تفعيل لهذا الجهاز. المرجو إعادة التسجيل.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = '❌ خطأ أثناء الاتصال: $e');
    }
  }

  Future<void> _openLinkTree() async {
    final Uri url = Uri.parse('https://linktr.ee/arjan.pc');
    try {
      bool launched = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(url, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          padding: const EdgeInsets.all(14.0),
          child: Center(
            child: SingleChildScrollView(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 10, offset: const Offset(0, 5))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_person, size: 45, color: Color(0xFFFDE047)),
                    const SizedBox(height: 8),
                    const Text(
                      'تفعيل النسخة الرسمية للمؤسسة',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF374151),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('📌 خطوات التفعيل الآمن:', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 11)),
                          const SizedBox(height: 2),
                          const Text('1. أدخل كود المؤسسة المتفق عليه (مثال: XYZ).', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          const Text('2. أدخل اسم المسؤول ورقم هاتفه الشخصي.', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          const Text('3. انسخ "معرف الهاتف" وتواصل معنا عبر الرابط أدناه.', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          const SizedBox(height: 4),
                          Center(
                            child: ElevatedButton.icon(
                              onPressed: _openLinkTree,
                              icon: const Icon(Icons.link, color: Colors.white, size: 12),
                              label: const Text('https://linktr.ee/arjan.pc', style: TextStyle(color: Colors.white, fontSize: 10)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0088cc),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('🏫 كود المؤسسة (School Code):', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _schoolCodeController,
                      decoration: InputDecoration(
                        hintText: 'أدخل كود المؤسسة (مثال: XYZ)...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('👤 اسم المسؤول:', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _adminNameController,
                      decoration: InputDecoration(
                        hintText: 'أدخل الاسم الكامل...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📞 رقم الهاتف الشخصي للمسؤول:', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        hintText: 'أدخل هاتفك (مثال: 07XXXXXXXX)...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📱 معرف الهاتف (انقر للنسخ):', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _deviceId));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('✅ تم نسخ معرف الهاتف بنجاح!', textDirection: TextDirection.rtl),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF38BDF8)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _deviceId,
                              style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8), fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.copy, size: 12, color: Color(0xFF38BDF8)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('🔑 أدخل كود التفعيل هنا:', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _codeController,
                      decoration: InputDecoration(
                        hintText: 'أدخل الكود (مثال: ARJAN-XXXX-XXXX)...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    if (_errorMessage.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(_errorMessage, style: const TextStyle(color: Colors.redAccent, fontSize: 10), textAlign: TextAlign.center),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _verifyAndActivateApp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        ),
                        child: const Text(
                          'تحقق وتفعيل التطبيق',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    )
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  @override
  void initState() {
    super.initState();
    _loadGlobalDataToMemory();
  }


// 1. نافذة الانتظار (محدثة لتقبل عنوان ورسالة مخصصة لكل ملف)
  void showLoadingDialog(
      BuildContext context,
      VoidCallback onCancel, {
        String message = 'جاري توليد الملف...',
        String subMessage = 'سيتم حفظ الملف في مجلد Downloads/التدبير المدرسي',
      }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF15803D)),
                ),
                const SizedBox(height: 20),
                Text(
                  message,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  subMessage,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 15),
                TextButton.icon(
                  onPressed: () {
                    onCancel();
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                  },
                  icon: const Icon(Icons.cancel, color: Colors.redAccent, size: 18),
                  label: const Text('إلغاء العملية', style: TextStyle(color: Colors.redAccent)),
                )
              ],
            ),
          ),
        );
      },
    );
  }

// داخل دالة _showWeeklyAbsenceDialog في ملف Flutter
  void _showWeeklyAbsenceDialog(BuildContext context) {
    DateTime selectedDate = DateTime.now();
    int daysToMonday = selectedDate.weekday - DateTime.monday;
    DateTime mondayDate = selectedDate.subtract(
      Duration(days: daysToMonday >= 0 ? daysToMonday : 7 + daysToMonday),
    );

    String selectedModelType = 'standard';

    List<String> allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    List<String> selectedClasses = List.from(allClasses);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Row(
                children: [
                  Icon(Icons.calendar_view_week, color: Color(0xFF38BDF8), size: 24),
                  SizedBox(width: 8),
                  Text(
                    'إعدادات النموذج الأسبوعي',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 470,
                height: 500,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1. نوع ورقة الغياب:',
                      style: TextStyle(
                        color: Color(0xFFFDE047),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: Column(
                        children: [
                          RadioListTile<String>(
                            title: const Text(
                              'ورقة شاملة عادية (8 حصص يومياً - لجميع الأقسام)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: const Text(
                              'تعتمد على لائحة التلاميذ فقط (4 حصص صباحية + 4 مسائية)',
                              style: TextStyle(color: Colors.grey, fontSize: 10),
                            ),
                            value: 'standard',
                            // ignore: deprecated_member_use
                            groupValue: selectedModelType,
                            // ignore: deprecated_member_use
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => selectedModelType = val);
                              }
                            },
                            activeColor: const Color(0xFF38BDF8),
                          ),
                          const Divider(height: 1, color: Color(0xFF374151)),
                          RadioListTile<String>(
                            title: const Text(
                              'ورقة مخصصة (تعتمد على استعمال الزمن)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: const Text(
                              'تتضمن أسماء الأساتذة والحصص الفعلية المسجلة',
                              style: TextStyle(color: Colors.grey, fontSize: 10),
                            ),
                            value: 'custom',
                            // ignore: deprecated_member_use
                            groupValue: selectedModelType,
                            // ignore: deprecated_member_use
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => selectedModelType = val);
                              }
                            },
                            activeColor: const Color(0xFF38BDF8),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '2. تاريخ بداية الأسبوع (يوم الإثنين):',
                      style: TextStyle(
                        color: Color(0xFFFDE047),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        DateTime? picked = await showDatePicker(
                          context: context,
                          initialDate: mondayDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                          locale: const Locale('ar', 'MA'),
                        );
                        if (picked != null) {
                          setDialogState(() {
                            mondayDate = picked;
                          });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF38BDF8)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('yyyy-MM-dd').format(mondayDate),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Icon(
                              Icons.edit_calendar,
                              color: Color(0xFF38BDF8),
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '3. تحديد الأقسام (${selectedClasses.length}/${allClasses.length}):',
                          style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: () => setDialogState(
                                    () => selectedClasses = List.from(allClasses),
                              ),
                              child: const Text(
                                'تحديد الكل',
                                style: TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setDialogState(
                                    () => selectedClasses.clear(),
                              ),
                              child: const Text(
                                'إلغاء الكل',
                                style: TextStyle(
                                  color: Color(0xFFF87171),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListView.builder(
                          itemCount: allClasses.length,
                          itemBuilder: (c, index) {
                            String cls = allClasses[index];
                            bool isChecked = selectedClasses.contains(cls);
                            return CheckboxListTile(
                              title: Text(
                                cls,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              value: isChecked,
                              activeColor: const Color(0xFF0EA5E9),
                              dense: true,
                              onChanged: (val) {
                                setDialogState(() {
                                  if (val == true) {
                                    selectedClasses.add(cls);
                                  } else {
                                    selectedClasses.remove(cls);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'إلغاء',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    if (selectedClasses.isEmpty) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('⚠️ يرجى اختيار قسم واحد على الأقل'),
                          ),
                        );
                      }
                      return;
                    }

                    Navigator.pop(ctx);

                    bool isCancelled = false;

                    showLoadingDialog(
                      context,
                          () { isCancelled = true; },
                      message: 'جاري توليد ملف الغياب الأسبوعي...',
                    );

                    final String userHeader =
                        Platform.environment['USERPROFILE'] ??
                            'C:\\Users\\Default';
                    final String targetDirectory =
                        '$userHeader\\Downloads\\التدبير المدرسي';

                    final dir = Directory(targetDirectory);
                    if (!dir.existsSync()) {
                      dir.createSync(recursive: true);
                    }

                    final String outputPath =
                        '$targetDirectory\\Toutes_les_Grilles_Absence.pdf';

                    try {
                      await WeeklyAbsenceBridgeService.generateWeeklyPdfWithPython(
                        startDateStr: DateFormat('yyyy-MM-dd').format(mondayDate),
                        selectedClasses: selectedClasses,
                        studentsData: globalStudentsData,
                        timetableData: globalTimetableRows,
                        action: 'generate',
                        templateType: selectedModelType,
                        outputPdfPath: outputPath,
                      );

                      if (!isCancelled && context.mounted) {
                        Navigator.of(context, rootNavigator: true).pop();
                      }

                      if (!isCancelled && await File(outputPath).exists()) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('تم توليد ملف الغياب الأسبوعي بنجاح'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                        await OpenFile.open(outputPath);
                      }
                    } catch (e) {
                      if (!isCancelled) {
                        if (context.mounted) {
                          Navigator.of(context, rootNavigator: true).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('⚠️ حدث خطأ أثناء التوليد: $e'),
                            ),
                          );
                        }
                      }
                    }
                  },
                  icon: const Icon(
                    Icons.picture_as_pdf,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'توليد وحفظ الملف',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadGlobalDataToMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = prefs.getString('school_code') ?? 'XYZ';
    String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
    String storageKey = '${schoolCode}_$adminPhone';

    // 1️⃣ التحميل المحلي أولاً
    String? studentsJson = prefs.getString('saved_students_db_$storageKey');
    if (studentsJson != null) {
      try { globalStudentsData = jsonDecode(studentsJson); } catch (_) {}
    }
    String? tuteursJson = prefs.getString('saved_tuteurs_db_$storageKey');
    if (tuteursJson != null) {
      try {
        var decoded = jsonDecode(tuteursJson) as Map<String, dynamic>;
        globalTuteursDb = decoded.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
      } catch (_) {}
    }
    String? teachersJson = prefs.getString('saved_teachers_data');
    if (teachersJson != null) {
      try { globalProfsRows = jsonDecode(teachersJson); } catch (_) {}
    }
    String? timetableJson = prefs.getString('saved_timetable_data');
    if (timetableJson != null) {
      try { globalTimetableRows = jsonDecode(timetableJson); } catch (_) {}
    }
    String? notesJson = prefs.getString('saved_notes_data_$storageKey');
    if (notesJson != null) {
      try { globalNotesRows = jsonDecode(notesJson); } catch (_) {}
    }

    // 2️⃣ التحميل والمزامنة مع السحابة (Firestore) لضمان العمل بالبيانات السحابية والمحلية معا
    if (schoolCode.isNotEmpty) {
      try {
        var doc = await FirebaseFirestore.instance.collection('schools').doc(schoolCode).get();
        if (doc.exists && doc.data() != null) {
          var data = doc.data()!;
          if (data['students_db'] != null) {
            globalStudentsData = List<dynamic>.from(data['students_db']);
            await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));
          }
          if (data['tuteurs_db'] != null) {
            var decoded = Map<String, dynamic>.from(data['tuteurs_db']);
            globalTuteursDb = decoded.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
            await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
          }
          if (data['teachers_db'] != null) {
            globalProfsRows = List<dynamic>.from(data['teachers_db']);
            await prefs.setString('saved_teachers_data', jsonEncode(globalProfsRows));
          }
          if (data['timetable_db'] != null) {
            globalTimetableRows = List<dynamic>.from(data['timetable_db']);
            await prefs.setString('saved_timetable_data', jsonEncode(globalTimetableRows));
          }
          if (data['notes_db'] != null) {
            globalNotesRows = List<dynamic>.from(data['notes_db']);
            await prefs.setString('saved_notes_data_$storageKey', jsonEncode(globalNotesRows));
          }
        }
      } catch (_) {}
    }
  }

  Widget _buildDashboardItem(BuildContext context, {required String title, required IconData icon, required Color color, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: color),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  void _showLogoutConfirmationDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('تأكيد الخروج', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            content: const Text('هل أنت متأكد أنك تريد تسجيل الخروج؟', style: TextStyle(color: Colors.white70)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إلغاء', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('is_app_activated', false);
                  if (!mounted) return;
                  navigator.pushAndRemoveUntil(
                    MaterialPageRoute(builder: (context) => const ActivationWrapper()),
                        (Route<dynamic> route) => false,
                  );
                },
                child: const Text('خروج', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      },
    );
  }
  void _showDocumentGeneratorDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.folder_copy_rounded, color: Color(0xFF38BDF8), size: 26),
              SizedBox(width: 10),
              Text('📁 بوابة مولد الوثائق المدرسية', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 500,
            height: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // ----------------- قسم مطبوع التطبيب -----------------
                  _buildSectionHeader('🩺 مطبوع التطبيب', const Color(0xFF0288D1)),
                  const SizedBox(height: 8),
                  _buildPortalButton(
                    context,
                    ctx,
                    title: '📋 مطبوع إجراء فحص طبي',
                    color: const Color(0xFF0288D1),
                    actionType: 'medical_check',
                  ),
                  const SizedBox(height: 14),

                  // ----------------- قسم الإشعارات -----------------
                  _buildSectionHeader('🔔 الإشعارات', const Color(0xFFE65100)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📌 إشعار بالغياب',
                        color: const Color(0xFFE65100),
                        actionType: 'absence_notice',
                      ),
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📌 إشعار بعدم الالتحاق',
                        color: const Color(0xFFD84315),
                        actionType: 'non_attendance_notice',
                      ),
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📌 إشعار بالانقطاع',
                        color: const Color(0xFFC62828),
                        actionType: 'interruption_notice',
                      ),
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📌 إشعار بالتشطيب',
                        color: const Color(0xFF8E24AA),
                        actionType: 'strikeoff_notice',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ----------------- قسم الالتزامات -----------------
                  _buildSectionHeader('📜 الالتزامات', const Color(0xFF2E7D32)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📜 التزام بالمواظبة',
                        color: const Color(0xFF2E7D32),
                        actionType: 'ponctuality_notice',
                      ),
                      _buildPortalButton(
                        context,
                        ctx,
                        title: '📜 التزام بحسن السلوك',
                        color: const Color(0xFF1B5E20),
                        actionType: 'good_behavior_notice',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ----------------- قسم مطبوعات الغياب -----------------
                  _buildSectionHeader('📋 مطبوعات أوراق الغياب', const Color(0xFF0EA5E9)),
                  const SizedBox(height: 8),
                  Card(
                    color: const Color(0xFF15803D),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    child: ListTile(
                      leading: const Icon(Icons.picture_as_pdf, color: Colors.white),
                      title: const Text('1. النموذج الأسبوعي', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: const Text('جاهز للاستخراج والطباعة 🟢', style: TextStyle(color: Colors.white70, fontSize: 10)),
                      trailing: const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 14),
                      onTap: () {
                        Navigator.pop(ctx);
                        _showWeeklyAbsenceDialog(context);
                      },
                    ),
                  ),
                  const SizedBox(height: 4),
                  Card(
                    color: const Color(0xFF15803D),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    child: ListTile(
                      leading: const Icon(Icons.print, color: Colors.white),
                      title: const Text('2. أوراق السماح بالدخول (مطبوع يدوية)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: const Text('طباعة نماذج فارغة للتعبئة اليدوية 🖨️', style: TextStyle(color: Colors.white70, fontSize: 10)),
                      trailing: const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 14),
                      onTap: () async {
                        Navigator.pop(ctx);
                        bool isCancelled = false;
                        showLoadingDialog(context, () { isCancelled = true; }, message: 'جاري توليد أوراق السماح بالدخول...');
                        try {
                          final String outputPath = '${Directory.current.path}\\أوراق_السماح_بالدخول.pdf';
                          await WeeklyAbsenceBridgeService.generateBlankAdmissionPermitPdf(outputPdfPath: outputPath);
                          if (!isCancelled && context.mounted) {
                            Navigator.of(context, rootNavigator: true).pop();
                          }
                          if (!isCancelled && await File(outputPath).exists()) {
                            await OpenFile.open(outputPath);
                          }
                        } catch (e) {
                          if (!isCancelled && context.mounted) {
                            Navigator.of(context, rootNavigator: true).pop();
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('⚠️ خطأ أثناء توليد الورقة: $e')));
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }

  // 🟢 ودجت مخصصة لعناوين الأقسام
  Widget _buildSectionHeader(String title, Color borderColor) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Text(
        title,
        style: TextStyle(color: borderColor, fontWeight: FontWeight.bold, fontSize: 13),
      ),
    );
  }

  // 🟢 ودجت مخصصة للأزرار التفاعلية للمستندات
  Widget _buildPortalButton(BuildContext mainContext, BuildContext dialogContext, {required String title, required Color color, required String actionType}) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: () {
        Navigator.pop(dialogContext);
        _handleDocumentAction(mainContext, actionType, title);
      },
      child: Text(
        title,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }

  // 🟢 دالة التوجيه والاستدعاء لكل وثيقة
  void _handleDocumentAction(BuildContext context, String actionType, String docTitle) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('⚡ جاري فتح واستخراج: $docTitle...'),
        backgroundColor: const Color(0xFF0EA5E9),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('لوحة التحكم الرئيسية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          elevation: 0,
          actions: [
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: () => _showLogoutConfirmationDialog(context),
              tooltip: 'تسجيل الخروج',
            ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              children: [
                _buildDashboardItem(
                  context,
                  title: 'مركز الاستيراد والبيانات',
                  icon: Icons.move_to_inbox,
                  color: const Color(0xFF8B5CF6),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const ImportCenterPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'إدارة التلاميذ والأولياء',
                  icon: Icons.family_restroom,
                  color: const Color(0xFF3B82F6),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const SearchPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'بوابة الأساتذة',
                  icon: Icons.school,
                  color: const Color(0xFFF59E0B),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const TeachersPortalPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'استعمال الزمن',
                  icon: Icons.calendar_month,
                  color: const Color(0xFF10B981),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⏳ هذه الميزة قيد التطوير...')));
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'الغياب والتأخرات',
                  icon: Icons.access_time_filled,
                  color: const Color(0xFFEF4444),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⏳ هذه الميزة قيد التطوير...')));
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'مُولّد الوثائق',
                  icon: Icons.description,
                  color: const Color(0xFF0EA5E9),
                  onTap: () {
                    _showDocumentGeneratorDialog(context);
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'الإحصاءات',
                  icon: Icons.bar_chart,
                  color: const Color(0xFF15803D),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⏳ هذه الميزة قيد التطوير...')));
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'الإعدادات',
                  icon: Icons.settings,
                  color: const Color(0xFF4B5563),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const SettingsPage()),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
// ==================== 1. نموذج بيانات التعديلات المعلقة بمسار ====================

class PendingMassarEdit {
  final String studentCode;
  final String studentName;
  final String fieldName;
  final String oldValue;
  final String newValue;
  final DateTime timestamp;

  PendingMassarEdit({
    required this.studentCode,
    required this.studentName,
    required this.fieldName,
    required this.oldValue,
    required this.newValue,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'studentCode': studentCode,
    'studentName': studentName,
    'fieldName': fieldName,
    'oldValue': oldValue,
    'newValue': newValue,
    'timestamp': timestamp.toIso8601String(),
  };

  factory PendingMassarEdit.fromJson(Map<String, dynamic> json) => PendingMassarEdit(
    studentCode: json['studentCode'] ?? '',
    studentName: json['studentName'] ?? '',
    fieldName: json['fieldName'] ?? '',
    oldValue: json['oldValue'] ?? '',
    newValue: json['newValue'] ?? '',
    timestamp: DateTime.tryParse(json['timestamp'] ?? '') ?? DateTime.now(),
  );
}

List<String> extractPhoneNumbers(String rawInput) {
  if (rawInput.isEmpty || rawInput == 'غير متوفر') return [];
  RegExp regExp = RegExp(r'(0[567]\d{8})');
  Iterable<Match> matches = regExp.allMatches(rawInput.replaceAll(' ', ''));
  return matches.map((m) => m.group(0)!).toList();
}


class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> with WidgetsBindingObserver {
  bool isSelectionMode = false;
  Set<String> selectedIds = {};
  bool _isSelectionMode = false;
  Set<String> _selectedStudentCodes = {};
  String _tuteurStatus = '📁 الأولياء: لم يتم الاختيار';
  String _eleveStatus = '📁 التلاميذ: لم يتم الاختيار';
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  String _schoolCode = 'XYZ';
  String _adminPhone = '';
  int _devicesCount = 1;

  Map<String, dynamic> _globalTuteurDatabase = {};
  List<dynamic> _allStudentsData = [];
  List<dynamic> _searchResults = [];

  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _selectedStudentDetails;
  bool _showingNoPhoneOnly = false;

  Map<String, dynamic> _studentLogs = {};
  String? _pendingWhatsAppStudentCode;
  StreamSubscription<DocumentSnapshot>? _schoolDocSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _loadSchoolInfo();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeDeviceInfoAndData();

      if (globalStudentsData.isNotEmpty) {
        setState(() {
          _allStudentsData = List<dynamic>.from(globalStudentsData);
          _searchResults = List<dynamic>.from(globalStudentsData);
          _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
        });
      }
      if (globalTuteursDb.isNotEmpty) {
        setState(() {
          _globalTuteurDatabase = Map<String, dynamic>.from(globalTuteursDb);
          _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
        });
      }
    });
  }
  Future<void> _startBatchTeacherWhatsAppSendingWithCustomMessage(List<dynamic> recipients, String message) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      var recipient = recipients[i];
      String cleanPhone = '';
      String name = '';

      if (recipient is Map) {
        cleanPhone = recipient['phone'].toString().replaceAll(RegExp(r'\D'), '');
        name = recipient['name']?.toString() ?? '';
      } else {
        cleanPhone = recipient.toString().replaceAll(RegExp(r'\D'), '');
      }

      if (cleanPhone.startsWith('0')) {
        cleanPhone = '+212${cleanPhone.substring(1)}';
      }

      String personalizedMsg = message.replaceAll(r'$studentName', name);
      final Uri waUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(personalizedMsg)}');

      try {
        await launchUrl(waUri, mode: LaunchMode.externalApplication);
      } catch (_) {}

      if (i < recipients.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('الطابور التتابعي', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
              content: Text('التقدم: (${i + 1} من ${recipients.length})\nاضغط "التالي" للمستلم الموالي.', style: const TextStyle(color: Colors.white, fontSize: 13)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إيقاف', style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
  }
  Future<void> _initializeDeviceInfoAndData() async {
    await _loadSavedDataFromCloudAndLocal();
    _listenToCloudRealtimeChanges();
  }

  Future<void> _loadSchoolInfo() async {
    final prefs = await SharedPreferences.getInstance();

    String savedName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';

    String rawRegion = prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ??
        '';

    String cleanedRegion = rawRegion
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();

    if (!mounted) return;
    setState(() {
      if (savedName.isNotEmpty) {
        _schoolName = savedName;
      }
      _regionInfo = cleanedRegion;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _schoolDocSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingWhatsAppStudentCode != null) {
      _showWhatsAppConfirmationDialog(_pendingWhatsAppStudentCode!);
      _pendingWhatsAppStudentCode = null;
    }
  }
// 🟢 دالة معالجة وإرسال رسائل الغياب اليومي الموحدة
  void _processDailyAbsenceSms(List<dynamic> selectedStudents) {
    Set<String> uniquePhones = {};

    for (var student in selectedStudents) {
      // استخراج الأرقام وتنظيفها من المسافات
      String tuteur = (student['tuteur_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String father = (student['father_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String mother = (student['mother_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');

      // إضافة الأرقام الصحيحة للـ Set (الـ Set يمنع التكرار تلقائياً)
      if (tuteur.isNotEmpty && tuteur.length >= 9) uniquePhones.add(tuteur);
      if (father.isNotEmpty && father.length >= 9) uniquePhones.add(father);
      if (mother.isNotEmpty && mother.length >= 9) uniquePhones.add(mother);
    }

    List<String> finalPhonesList = uniquePhones.toList();

    if (finalPhonesList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم العثور على أرقام هواتف صالحة للتلاميذ المحددين')));
      return;
    }

    // تحويل الأرقام للصيغة التي تقبلها دالة الإرسال الجماعي
    List<dynamic> recipientsForBulk = finalPhonesList.map((phone) => {'phone': phone}).toList();

    // رسالة موحدة للجميع
    String message = 'السلام عليكم، نخبركم بتسجيل غياب ابنكم/ابنتكم عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';

    _sendBulkSmsMessage(recipientsForBulk, message);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم تجهيز الإشعار لـ ${finalPhonesList.length} رقم هاتف (بدون تكرار)')));
  }

  // 🟢 نافذة اختيار التلاميذ الغائبين (نسخة مطورة من الموجهون للإدارة)
  void _showDailyAbsenceSelectionDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    // استخراج جميع الأقسام المتاحة
    List<String> allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    String? selectedClass = allClasses.isNotEmpty ? allClasses.first : null;
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    void updateClassList() {
      if (selectedClass != null) {
        classStudents = globalStudentsData
            .where((s) => (s['class'] ?? '').toString().trim() == selectedClass)
            .toList()
          ..sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
      } else {
        classStudents = [];
      }
      localSearchList = List.from(classStudents);
    }

    updateClassList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📝 إشعار الغياب اليومي (إرسال للأولياء)', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 15, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 450,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedClass,
                          dropdownColor: const Color(0xFF1F2937),
                          isExpanded: true,
                          icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF38BDF8)),
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          items: allClasses.map((cls) => DropdownMenuItem(value: cls, child: Text(cls))).toList(),
                          onChanged: (val) {
                            setDialogState(() {
                              selectedClass = val;
                              updateClassList();
                              searchPopupController.clear();
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث بالاسم أو حدد بالأرقام (مثال: 2, 5)',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') || val.endsWith('،') || val.endsWith('.') || val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null) {
                                // اختيار عبر إدخال الرقم
                                if (targetNum > 0 && targetNum <= classStudents.length) {
                                  var student = classStudents[targetNum - 1];
                                  if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                                }
                              } else {
                                // 🟢 اختيار عبر الاسم (الكلمات الأولى) بمجرد الضغط على مساحة Espace
                                if (localSearchList.isNotEmpty) {
                                  var student = localSearchList.first;
                                  if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }
                          String textQuery = val.replaceAll(RegExp(r'\d+'), '').trim().toLowerCase();
                          localSearchList = classStudents.where((s) => (s['name'] ?? '').toString().toLowerCase().contains(textQuery)).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(child: Text('لا يوجد تلاميذ', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          int originalIndex = classStudents.indexOf(student) + 1;
                          bool isChecked = selectedStudents.any((s) => s['code'] == student['code']);

                          return CheckboxListTile(
                            title: Text('$originalIndex - ${student['name']}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text(student['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFFF59E0B),
                            onChanged: (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedStudents.add(student);
                                } else {
                                  selectedStudents.removeWhere((s) => s['code'] == student['code']);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _processDailyAbsenceSms(selectedStudents);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('تجهيز SMS (${selectedStudents.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }



  Future<void> _startGradesSequentialQueue(List<dynamic> students, String className, String subject, bool isWhatsApp) async {
    // جلب الأستاذ المعني بتلك المادة في ذلك القسم من استعمال الزمن
    String teacherName = '';
    String teacherPhone = '';
    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      String sub = (row['subject'] ?? row['Subject'] ?? '').toString().trim();
      if (cls == className && _areSubjectsMatching(sub, subject)) {
        teacherName = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        break;
      }
    }
    if (teacherName.isNotEmpty) {
      var prof = globalProfsRows.firstWhere(
            (p) => (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '').toString().trim() == teacherName,
        orElse: () => <String, dynamic>{},
      );
      if (prof.isNotEmpty) {
        teacherPhone = (prof['رقم الهاتف'] ?? prof['phone'] ?? '').toString();
      }
    }

    for (int i = 0; i < students.length; i++) {
      var student = students[i];
      String studentCode = student['code'];
      String name = student['name'];

      // جلب النقطة الحقيقية
      var noteData = globalNotesRows.firstWhere(
            (n) => n['code'] == studentCode && (n['subject'] ?? '').toString().trim() == subject,
        orElse: () => <String, dynamic>{},
      );

      if (noteData.isEmpty) continue;

      double? grade = double.tryParse(noteData['note'].toString().replaceAll(',', '.'));
      if (grade == null) continue;

      // تحديد الرسالة حسب النقطة كما طلبت
      String msg = '';
      if (grade == 0) {
        msg = 'السلام عليكم، نخبركم بأسف أن التلميذ(ة) ($name) قد حصل(ت) على نقطة 0 في فرض مادة ($subject). المرجو الحضور للمؤسسة لمعرفة الأسباب أو متابعة الأمر بجدية.';
      } else if (grade > 0 && grade < 10) {
        msg = 'السلام عليكم، نخبركم أن التلميذ(ة) ($name) حصل(ت) على نقطة $grade في فرض مادة ($subject). المرجو مراقبة مساره الدراسي ومواكبته في المنزل لبذل المزيد من الجهد وتحسين مستواه.';
      } else if (grade > 18) {
        msg = 'السلام عليكم، نهنئكم بحصول التلميذ(ة) ($name) على نقطة $grade في فرض مادة ($subject). نحن فخورون بهذا المستوى الجيد، ونتمنى له(ا) المزيد من التألق والنجاح المستمر.';
      }

      // البحث عن رقم ولي الأمر
      String parentPhone = (student['tuteur_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      if (parentPhone.isEmpty || parentPhone.length < 9) {
        parentPhone = (student['father_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      }
      if (parentPhone.isEmpty || parentPhone.length < 9) {
        parentPhone = (student['mother_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      }

      if (parentPhone.isNotEmpty && parentPhone.length >= 9) {
        if (parentPhone.startsWith('0') && isWhatsApp) {
          parentPhone = '+212${parentPhone.substring(1)}';
        }

        Uri uri;
        if (isWhatsApp) {
          uri = Uri.parse('https://wa.me/$parentPhone?text=${Uri.encodeComponent(msg)}');
        } else {
          uri = Uri(scheme: 'sms', path: parentPhone, queryParameters: {'body': msg});
        }

        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {}
      }

      // إذا كانت النقطة 0، نرسل تقرير الصفر للأستاذ عبر نافذة منفصلة لضمان فتح الواتساب
      if (grade == 0 && teacherPhone.isNotEmpty && teacherPhone != 'غير متوفر') {
        if (!mounted) break;
        bool? continueTeacher = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.assignment_late, color: Color(0xFFEF4444)),
                  SizedBox(width: 8),
                  Text('إرسال تقرير الصفر للأستاذ', style: TextStyle(color: Color(0xFFEF4444), fontSize: 15)),
                ],
              ),
              content: Text('التلميذ ($name) حصل على 0.\nاضغط "إرسال للأستاذ" لتوجيه إشعار إعداد تقرير الصفر للأستاذ $teacherName.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تخطي', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: Icon(isWhatsApp ? Icons.chat : Icons.sms, size: 14, color: Colors.white),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  label: const Text('إرسال للأستاذ', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );

        if (continueTeacher == true) {
          String cleanTeacherPhone = teacherPhone.replaceAll(RegExp(r'\D'), '');
          if (cleanTeacherPhone.length >= 9) {
            if (cleanTeacherPhone.startsWith('0') && isWhatsApp) {
              cleanTeacherPhone = '+212${cleanTeacherPhone.substring(1)}';
            }
            String teacherMsg = 'السلام عليكم الأستاذ(ة) المحترم(ة) $teacherName، المرجو إعداد تقرير النقطة صفر (0) الخاص بالتلميذ(ة) $name في قسم $className مادة $subject، وذلك لإرفاقه مع أوراق تحرير الفروض. شكراً لتعاونكم.';

            Uri tUri;
            if (isWhatsApp) {
              tUri = Uri.parse('https://wa.me/$cleanTeacherPhone?text=${Uri.encodeComponent(teacherMsg)}');
            } else {
              tUri = Uri(scheme: 'sms', path: cleanTeacherPhone, queryParameters: {'body': teacherMsg});
            }

            try {
              await launchUrl(tUri, mode: LaunchMode.externalApplication);
            } catch (_) {}
          }
        }
      }

      // الانتقال للمستلم الموالي في الطابور التتابعي
      if (i < students.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.assessment, color: Color(0xFFFDE047)),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لإشعار النقط', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text('تم توجيه رسالة نقطة ($grade) لولي أمر ($name).\n\nالتقدم: (${i + 1} من ${students.length})\n\nاضغط "التالي" للمستلم الموالي.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إيقاف', style: TextStyle(color: Colors.red))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.navigate_next, size: 16, color: Colors.white),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  label: const Text('التالي', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم الانتهاء من إرسال إشعارات النقط بنجاح!')));
  }

  void _showGradesNotificationSelectionDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    List<String> allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    String? selectedClass = allClasses.isNotEmpty ? allClasses.first : null;
    String? selectedSubject;
    List<String> availableSubjects = [];
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    void updateSubjects() {
      if (selectedClass != null) {
        availableSubjects = globalNotesRows
            .where((n) {
          String noteClass = (n['class'] ?? '').toString().trim();
          if (noteClass.isEmpty) {
            String code = (n['code'] ?? '').toString().trim();
            var st = globalStudentsData.firstWhere((s) => s['code'] == code, orElse: () => <String, dynamic>{});
            if (st.isNotEmpty) noteClass = (st['class'] ?? '').toString().trim();
          }
          return noteClass == selectedClass;
        })
            .map((n) => (n['subject'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()..sort();
        selectedSubject = availableSubjects.isNotEmpty ? availableSubjects.first : null;
      } else {
        availableSubjects = [];
        selectedSubject = null;
      }
    }

    void updateClassList() {
      if (selectedClass != null) {
        classStudents = globalStudentsData
            .where((s) => (s['class'] ?? '').toString().trim() == selectedClass)
            .toList()
          ..sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
      } else {
        classStudents = [];
      }
      localSearchList = List.from(classStudents);
    }

    updateSubjects();
    updateClassList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📊 إشعار النقط الفردي والذكي', style: TextStyle(color: Color(0xFF8B5CF6), fontSize: 15, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 500,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF374151)),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedClass,
                                dropdownColor: const Color(0xFF1F2937),
                                isExpanded: true,
                                icon: const Icon(Icons.class_, color: Color(0xFF38BDF8), size: 16),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                items: allClasses.map((cls) => DropdownMenuItem(value: cls, child: Text(cls))).toList(),
                                onChanged: (val) {
                                  setDialogState(() {
                                    selectedClass = val;
                                    updateSubjects();
                                    updateClassList();
                                    selectedStudents.clear();
                                    searchPopupController.clear();
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF374151)),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedSubject,
                                hint: const Text('اختر المادة', style: TextStyle(color: Colors.grey, fontSize: 11)),
                                dropdownColor: const Color(0xFF1F2937),
                                isExpanded: true,
                                icon: const Icon(Icons.book, color: Color(0xFFF59E0B), size: 16),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                items: availableSubjects.map((subj) => DropdownMenuItem(value: subj, child: Text(subj))).toList(),
                                onChanged: (val) {
                                  setDialogState(() {
                                    selectedSubject = val;
                                    selectedStudents.clear();
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث بالاسم أو حدد بالأرقام (مثال: 2, 5)',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') || val.endsWith('،') || val.endsWith('.') || val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null && targetNum > 0 && targetNum <= classStudents.length) {
                                var student = classStudents[targetNum - 1];
                                if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                              } else if (localSearchList.isNotEmpty) {
                                var student = localSearchList.first;
                                if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }
                          String textQuery = val.replaceAll(RegExp(r'\d+'), '').trim().toLowerCase();
                          localSearchList = classStudents.where((s) => (s['name'] ?? '').toString().toLowerCase().contains(textQuery)).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          setDialogState(() {
                            if (selectedStudents.length == localSearchList.length) {
                              selectedStudents.clear();
                            } else {
                              selectedStudents = List.from(localSearchList);
                            }
                          });
                        },
                        icon: const Icon(Icons.checklist, color: Color(0xFF38BDF8), size: 16),
                        label: Text(selectedStudents.length == localSearchList.length ? 'إلغاء الكل' : 'تحديد الكل', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
                      ),
                    ),
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(child: Text('لا يوجد تلاميذ', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          int originalIndex = classStudents.indexOf(student) + 1;
                          bool isChecked = selectedStudents.any((s) => s['code'] == student['code']);

                          double? grade;
                          if (selectedSubject != null) {
                            var noteData = globalNotesRows.firstWhere(
                                  (n) => n['code'] == student['code'] && (n['subject'] ?? '').toString().trim() == selectedSubject,
                              orElse: () => <String, dynamic>{},
                            );
                            if (noteData.isNotEmpty) {
                              grade = double.tryParse(noteData['note'].toString().replaceAll(',', '.'));
                            }
                          }

                          Color nameColor = Colors.white;
                          String gradeText = 'لم يتم المسك';
                          if (grade != null) {
                            gradeText = grade.toString();
                            if (grade == 0) {
                              nameColor = const Color(0xFFEF4444); // أحمر
                            } else if (grade > 0 && grade < 10) {
                              nameColor = const Color(0xFFF97316); // برتقالي
                            } else if (grade >= 10) {
                              nameColor = const Color(0xFF10B981); // أخضر
                            }
                          }

                          return CheckboxListTile(
                            title: Text('$originalIndex- ${student['name']}', style: TextStyle(color: nameColor, fontSize: 13, fontWeight: FontWeight.bold)),
                            subtitle: Text('النقطة: $gradeText', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                            value: isChecked,
                            activeColor: const Color(0xFF8B5CF6),
                            onChanged: (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedStudents.add(student);
                                } else {
                                  selectedStudents.removeWhere((s) => s['code'] == student['code']);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    if (selectedSubject == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى اختيار المادة')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _startGradesSequentialQueue(selectedStudents, selectedClass!, selectedSubject!, false);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: const Text('SMS تتابعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    if (selectedSubject == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى اختيار المادة')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _startGradesSequentialQueue(selectedStudents, selectedClass!, selectedSubject!, true);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: const Text('واتساب تتابعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }



  // ==========================================================
  void _showPendingMassarEditsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStateDialog) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF111827),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('📌 المعلقة بمسار (${globalPendingMassarEdits.length})', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold)),
                  if (globalPendingMassarEdits.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.copy_all, color: Color(0xFF38BDF8), size: 20),
                      tooltip: 'نسخ الكل',
                      onPressed: () {
                        String textToCopy = globalPendingMassarEdits.map((e) => "مسار: ${e['code']} | ${e['name']} (${e['class']}) -> وصي: ${e['tuteur_phone']} | أب: ${e['father_phone']} | أم: ${e['mother_phone']}").join('\n');
                        Clipboard.setData(ClipboardData(text: textToCopy));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم نسخ التعديلات للذاكرة')));
                      },
                    ),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: 400,
                child: globalPendingMassarEdits.isEmpty
                    ? const Center(
                  child: Text('✅ لا توجد تعديلات معلقة حالياً!\nجميع الأرقام المحدثة تم تحيينها في مسار.', style: TextStyle(color: Colors.grey, fontSize: 12), textAlign: TextAlign.center),
                )
                    : ListView.builder(
                  itemCount: globalPendingMassarEdits.length,
                  itemBuilder: (c, index) {
                    var edit = globalPendingMassarEdits[index];
                    return Card(
                      color: const Color(0xFF1F2937),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(10.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(edit['name'] ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                Text(edit['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            InkWell(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: edit['code'] ?? ''));
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📋 تم نسخ رمز مسار')));
                              },
                              child: Text('رمز مسار: ${edit['code']} 📋 | 📅 ${edit['date']}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                            ),
                            const Divider(color: Color(0xFF374151), height: 12),
                            InkWell(
                              onTap: () {
                                String phone = edit['tuteur_phone'] ?? '';
                                if (phone.isNotEmpty && phone != 'غير متوفر') {
                                  Clipboard.setData(ClipboardData(text: phone));
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📋 تم نسخ رقم الوصي')));
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                child: Text('📞 الوصي: ${edit['tuteur_phone']} 📋', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                              ),
                            ),
                            InkWell(
                              onTap: () {
                                String phone = edit['father_phone'] ?? '';
                                if (phone.isNotEmpty && phone != 'غير متوفر') {
                                  Clipboard.setData(ClipboardData(text: phone));
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📋 تم نسخ رقم الأب')));
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                child: Text('👨 الأب: ${edit['father_phone']} 📋', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                              ),
                            ),
                            InkWell(
                              onTap: () {
                                String phone = edit['mother_phone'] ?? '';
                                if (phone.isNotEmpty && phone != 'غير متوفر') {
                                  Clipboard.setData(ClipboardData(text: phone));
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📋 تم نسخ رقم الأم')));
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                child: Text('👩 الأم: ${edit['mother_phone']} 📋', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  setStateDialog(() {
                                    globalPendingMassarEdits.removeAt(index);
                                  });
                                  setState(() {}); // تحديث الصفحة الرئيسية لإعادة رسم الشريط التنبيهي
                                  _syncDataToCloudAndMemory();

                                  if (globalPendingMassarEdits.isEmpty) {
                                    Navigator.pop(ctx); // إغلاق النافذة تلقائياً عند انتهاء العناصر
                                  }
                                },
                                icon: const Icon(Icons.check_circle, size: 14, color: Colors.white),
                                label: const Text('تم التحديث في مسار 🟢', style: TextStyle(color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _listenToCloudRealtimeChanges() {
    if (_schoolCode.isEmpty) return;
    _schoolDocSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(_schoolCode)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data() != null) {
        var data = snapshot.data()!;
        if (!mounted) return;
        setState(() {

          String cloudName = (data['school_name'] ?? '').toString().trim();
          String cloudRegion = (data['region'] ?? '').toString().replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

          if (cloudName.isNotEmpty && cloudName != 'null' && cloudName != 'مؤسسة تعليمية') {
            _schoolName = cloudName;
          }
          if (cloudRegion.isNotEmpty && cloudRegion != 'null') {
            _regionInfo = cloudRegion;
          }

          if (data['tuteurs_db'] != null) {
            _globalTuteurDatabase = Map<String, dynamic>.from(data['tuteurs_db']);
            if (_globalTuteurDatabase.isNotEmpty) {
              _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
            }
          }
          if (data['students_db'] != null) {
            _allStudentsData = List<dynamic>.from(data['students_db']);
            if (_searchController.text.trim().isEmpty) {
              _searchResults = List<dynamic>.from(_allStudentsData);
            }
            if (_allStudentsData.isNotEmpty) {
              _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
            }
          }
          if (data['student_logs'] != null) {
            _studentLogs = Map<String, dynamic>.from(data['student_logs']);
          }
          if (data['timetable_db'] != null) {
            globalTimetableRows = List<dynamic>.from(data['timetable_db']);
          }
          if (data['teachers_db'] != null) {
            globalProfsRows = List<dynamic>.from(data['teachers_db']);
          }
        });
      }
    });
  }

  Future<void> _loadSavedDataFromCloudAndLocal() async {
    final prefs = await SharedPreferences.getInstance();
    _schoolCode = prefs.getString('school_code') ?? 'XYZ';
    _adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';

    String? localTuteurStatus = prefs.getString('saved_tuteur_status_${_schoolCode}_$_adminPhone');
    String? localEleveStatus = prefs.getString('saved_eleve_status_${_schoolCode}_$_adminPhone');

    String localSchoolName = prefs.getString('saved_school_name_${_schoolCode}_$_adminPhone') ??
        prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';

    String rawRegionInfo = prefs.getString('saved_region_info_${_schoolCode}_$_adminPhone') ??
        prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ??
        '';

    String? localTuteursDb = prefs.getString('saved_tuteurs_db_${_schoolCode}_$_adminPhone');
    String? localStudentsDb = prefs.getString('saved_students_db_${_schoolCode}_$_adminPhone');
    String? localStudentLogs = prefs.getString('saved_student_logs_${_schoolCode}_$_adminPhone');
    String? localPendingMassar = prefs.getString('saved_pending_massar_${_schoolCode}_$_adminPhone');

    if (mounted) {
      setState(() {
        if (localTuteurStatus != null) {
          _tuteurStatus = localTuteurStatus;
        }
        if (localEleveStatus != null) {
          _eleveStatus = localEleveStatus;
        }
        if (localSchoolName.isNotEmpty) {
          _schoolName = localSchoolName;
        }

        _regionInfo = rawRegionInfo
            .replaceAll('إقليم:', '')
            .replaceAll('إقليم :', '')
            .trim();

        try {
          if (localTuteursDb != null) {
            _globalTuteurDatabase = Map<String, dynamic>.from(jsonDecode(localTuteursDb));
            globalTuteursDb = _globalTuteurDatabase.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
          }
          if (localStudentsDb != null) {
            _allStudentsData = List<dynamic>.from(jsonDecode(localStudentsDb));
            _searchResults = List<dynamic>.from(_allStudentsData);
            globalStudentsData = _allStudentsData;
          }
          if (localStudentLogs != null) {
            _studentLogs = Map<String, dynamic>.from(jsonDecode(localStudentLogs));
          }
          if (localPendingMassar != null) {
            globalPendingMassarEdits = List<dynamic>.from(jsonDecode(localPendingMassar));
          }
        } catch (_) {}
      });
    }

    try {
      var schoolDoc = await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).get();
      if (schoolDoc.exists && schoolDoc.data() != null) {
        var data = schoolDoc.data()!;
        if (mounted) {
          setState(() {
            String cloudName = (data['school_name'] ?? '').toString().trim();
            String cloudRegion = (data['region'] ?? '').toString().replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

            if (cloudName.isNotEmpty && cloudName != 'null' && cloudName != 'مؤسسة تعليمية') {
              _schoolName = cloudName;
            }
            if (cloudRegion.isNotEmpty && cloudRegion != 'null') {
              _regionInfo = cloudRegion;
            }

            if (data['tuteurs_db'] != null) {
              _globalTuteurDatabase = Map<String, dynamic>.from(data['tuteurs_db']);
              globalTuteursDb = _globalTuteurDatabase.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
              if (_globalTuteurDatabase.isNotEmpty) {
                _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
              }
            }
            if (data['students_db'] != null) {
              _allStudentsData = List<dynamic>.from(data['students_db']);
              globalStudentsData = _allStudentsData;
              if (_searchController.text.trim().isEmpty) {
                _searchResults = List<dynamic>.from(_allStudentsData);
              }
              if (_allStudentsData.isNotEmpty) {
                _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
              }
            }
            if (data['student_logs'] != null) {
              _studentLogs = Map<String, dynamic>.from(data['student_logs']);
            }
            if (data['pending_massar'] != null) {
              globalPendingMassarEdits = List<dynamic>.from(data['pending_massar']);
            }

            // 🟢 التعديل: جلب استعمال الزمن والأساتذة مباشرة عند فتح الصفحة
            if (data['timetable_db'] != null) {
              globalTimetableRows = List<dynamic>.from(data['timetable_db']);
            }
            if (data['teachers_db'] != null) {
              globalProfsRows = List<dynamic>.from(data['teachers_db']);
            }
          });
        }
      }

      var devicesSnapshot = await FirebaseFirestore.instance
          .collection('schools')
          .doc(_schoolCode)
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();

      if (mounted) {
        setState(() {
          _devicesCount = devicesSnapshot.docs.where((d) => d.data()['status'] == 'approved').length;
          if (_devicesCount == 0) _devicesCount = 1;
        });
      }
    } catch (_) {}
  }

  Future<void> _syncDataToCloudAndMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String storageKey = '${_schoolCode}_$_adminPhone';
    prefs.setString('saved_tuteur_status_$storageKey', _tuteurStatus);
    prefs.setString('saved_eleve_status_$storageKey', _eleveStatus);
    prefs.setString('saved_school_name_$storageKey', _schoolName);
    prefs.setString('saved_region_info_$storageKey', _regionInfo);
    prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(_globalTuteurDatabase));
    prefs.setString('saved_students_db_$storageKey', jsonEncode(_allStudentsData));
    prefs.setString('saved_student_logs_$storageKey', jsonEncode(_studentLogs));
    prefs.setString('saved_pending_massar_$storageKey', jsonEncode(globalPendingMassarEdits));

    FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
      'school_code': _schoolCode,
      'school_name': _schoolName,
      'region': _regionInfo,
      'tuteurs_db': _globalTuteurDatabase,
      'students_db': _allStudentsData,
      'teachers_db': globalProfsRows,        // 👈 إضافة ملف الأطر
      'timetable_db': globalTimetableRows,    // 👈 إضافة استعمال الزمن
      'notes_db': globalNotesRows,            // 👈 إضافة النقط
      'student_logs': _studentLogs,
      'pending_massar': globalPendingMassarEdits,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Map<String, dynamic> _getStudentLog(String code) {
    if (!_studentLogs.containsKey(code)) {
      _studentLogs[code] = {
        'calls_count': 0,
        'notifications_count': 0,
        'parent_visits': 0,
        'violation_type': 'سلوك',
        'violation_count': 1,
        'last_violation': 'لم يتم تسجيل مخالفة بعد',
        'communication_type': 'لم يتم التواصل',
        'responded': 'لا',
        'attended': 'لا',
        'resolved': 'لا',
        'author': '',
        'archive_category': 'ملف المواظبة والسلوك',
        'history': [],
      };
    }
    return _studentLogs[code]!;
  }

  Future<void> _sendSmsMessage(String phoneNumber, String messageContent) async {
    String cleanPhone = phoneNumber.replaceAll(RegExp(r'\s+'), '');
    final Uri smsUri = Uri(
      scheme: 'sms',
      path: cleanPhone,
      queryParameters: <String, String>{'body': messageContent},
    );
    try {
      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('❌ تعذر فتح تطبيق الرسائل النصية')),
          );
        }
      }
    } catch (_) {}
  }

  // 2. الـ SMS الجماعي (يقبل List<dynamic>)
  Future<void> _sendBulkSmsMessage(List<dynamic> recipients, String messageContent) async {
    if (recipients.isEmpty) return;

    List<String> cleanPhones = recipients.map((item) {
      Map<String, dynamic> rec = item as Map<String, dynamic>;
      return rec['phone'].toString().replaceAll(RegExp(r'\s+'), '');
    }).toList();

    String separator = Platform.isIOS ? ',' : ';';
    String joinedPhones = cleanPhones.join(separator);

    String genericMsg = messageContent
        .replaceAll(r'$studentName', 'ابنكم/ابنتكم')
        .replaceAll(r'$studentCode', 'المعني بالأمر')
        .replaceAll(r'$son', 'ابنكم/ابنتكم')
        .replaceAll(r'$caught', 'متلبسا(ة)')
        .replaceAll(r'$him', 'ه(ا)')
        .replaceAll(r'$absent', 'يتخلف(تتخلف)')
        .replaceAll(r'$didnt', 'لم يقم (لم تقم)')
        .replaceAll(r'$passTuteur', 'الخاص بكم')
        .replaceAll(r'$passEleve', 'الخاص به');

    final Uri smsUri = Uri(
      scheme: 'sms',
      path: joinedPhones,
      queryParameters: <String, String>{'body': genericMsg},
    );

    try {
      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
      }
    } catch (_) {}
  }

  Future<void> _makePhoneCallWithCounter(String phoneNumber, String studentCode) async {
    if (phoneNumber == 'غير متوفر') return;

    var log = _getStudentLog(studentCode);
    log['calls_count'] = (log['calls_count'] ?? 0) + 1;
    log['communication_type'] = 'اتصال هاتفي مباشر 📞';
    setState(() {});
    _syncDataToCloudAndMemory();

    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
    try {
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      }
    } catch (_) {}
  }

  final TextEditingController _customBulkMessageController = TextEditingController(
    text: 'السلام عليكم، نربط الاتصال بكم بخصوص تتبع مسار ابنتكم/ابنكم المدرسي. المرجو التواصل مع الإدارة. شكراً.',
  );
// --- دالة جديدة: الطابور التتابعي للـ SMS (للرسائل المتغيرة) ---
  Future<void> _startBatchSmsSendingWithQueue(List<dynamic> recipients, String message) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      Map<String, dynamic> recipient = recipients[i] as Map<String, dynamic>;
      String cleanPhone = recipient['phone'].toString().replaceAll(RegExp(r'\D'), '');

      String name = recipient['name']?.toString() ?? '';
      String code = recipient['code']?.toString() ?? '';
      String gender = recipient['gender']?.toString().trim() ?? 'ذكر';
      bool isFemale = gender == 'انثى' || gender == 'أنثى';
      String passTuteur = recipient['massar_pass_tuteur']?.toString() ?? 'XXXXX';
      String passEleve = recipient['massar_pass_eleve']?.toString() ?? 'XXXXX';

      // تعويض المتغيرات
      String personalizedMsg = message
          .replaceAll(r'$studentName', name)
          .replaceAll(r'$studentCode', code)
          .replaceAll(r'$son', isFemale ? 'ابنتكم' : 'ابنكم')
          .replaceAll(r'$caught', isFemale ? 'متلبسة' : 'متلبساً')
          .replaceAll(r'$him', isFemale ? 'ها' : 'ه')
          .replaceAll(r'$absent', isFemale ? 'تتخلف' : 'يتخلف')
          .replaceAll(r'$didnt', isFemale ? 'لم تقم' : 'لم يقم')
          .replaceAll(r'$passTuteur', passTuteur)
          .replaceAll(r'$passEleve', passEleve);

      final Uri smsUri = Uri(
        scheme: 'sms',
        path: cleanPhone,
        queryParameters: <String, String>{'body': personalizedMsg},
      );

      try {
        if (await canLaunchUrl(smsUri)) await launchUrl(smsUri);
      } catch (_) {}

      if (i < recipients.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.sms, color: Color(0xFF38BDF8), size: 22),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لـ SMS', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text('تم تجهيز رسالة SMS لـ ($name).\n\nالتقدم: (${i + 1} من ${recipients.length})\n\nاضغط "التالي" للموالي.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إيقاف', style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم الانتهاء من إرسال رسائل SMS بنجاح!')));
  }

  Future<void> _startBatchWhatsAppSendingWithCustomMessage(List<dynamic> recipients, String message) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      Map<String, dynamic> recipient = recipients[i] as Map<String, dynamic>;
      String cleanPhone = recipient['phone'].toString().replaceAll(RegExp(r'\D'), '');
      if (cleanPhone.startsWith('0')) {
        cleanPhone = '+212${cleanPhone.substring(1)}';
      }

      String name = recipient['name']?.toString() ?? '';
      String code = recipient['code']?.toString() ?? '';
      String gender = recipient['gender']?.toString().trim() ?? 'ذكر';
      bool isFemale = gender == 'انثى' || gender == 'أنثى';
      String passTuteur = recipient['massar_pass_tuteur']?.toString() ?? 'XXXXX';
      String passEleve = recipient['massar_pass_eleve']?.toString() ?? 'XXXXX';

      // تعويض المتغيرات الذكية حسب الجنس وبيانات مسار
      String personalizedMsg = message
          .replaceAll(r'$studentName', name)
          .replaceAll(r'$studentCode', code)
          .replaceAll(r'$son', isFemale ? 'ابنتكم' : 'ابنكم')
          .replaceAll(r'$caught', isFemale ? 'متلبسة' : 'متلبساً')
          .replaceAll(r'$him', isFemale ? 'ها' : 'ه')
          .replaceAll(r'$absent', isFemale ? 'تتخلف' : 'يتخلف')
          .replaceAll(r'$didnt', isFemale ? 'لم تقم' : 'لم يقم')
          .replaceAll(r'$passTuteur', passTuteur)
          .replaceAll(r'$passEleve', passEleve);

      String encodedMsg = Uri.encodeComponent(personalizedMsg);
      final Uri waUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMsg');

      try {
        await launchUrl(waUri, mode: LaunchMode.externalApplication);
      } catch (_) {}

      if (i < recipients.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.mark_chat_read, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لـ WhatsApp', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text('تم توجيه رسالة لـ ($name).\n\nالتقدم: (${i + 1} من ${recipients.length})\n\nاضغط "التالي" للإرسال للموالي.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إيقاف', style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم الانتهاء من إرسال جميع الرسائل بنجاح!')));
  }

  void _showBulkActionDialog(BuildContext context) {
    if (_selectedStudentCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم اختيار أي تلميذ!')));
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext context) {
        bool sendToTuteur = true;
        bool sendToFather = false;
        bool sendToMother = false;

        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setStateSheet) {

              // الدالة المحدثة لجلب الأرقام مع بيانات مسار
              List<dynamic> getSelectedPhones() {
                List<dynamic> validRecipients = [];
                for (var code in _selectedStudentCodes) {
                  var student = _allStudentsData.firstWhere((s) => s['code'] == code, orElse: () => <String, dynamic>{});
                  if (student.isNotEmpty) {
                    String sName = student['name'] ?? '';
                    Map<String, dynamic> recipientData = {
                      'name': sName,
                      'code': student['code'], // 🟢 ضفنا هاد السطر
                      'gender': student['gender'],
                      'massar_pass_tuteur': student['massar_pass_tuteur'],
                      'massar_pass_eleve': student['massar_pass_eleve']
                    };

                    if (sendToTuteur && student['tuteur_phone'] != 'غير متوفر' && student['tuteur_phone'] != null) {
                      validRecipients.add({'phone': student['tuteur_phone'], ...recipientData});
                    }
                    if (sendToFather && student['father_phone'] != 'غير متوفر' && student['father_phone'] != null) {
                      validRecipients.add({'phone': student['father_phone'], ...recipientData});
                    }
                    if (sendToMother && student['mother_phone'] != 'غير متوفر' && student['mother_phone'] != null) {
                      validRecipients.add({'phone': student['mother_phone'], ...recipientData});
                    }
                  }
                }
                return validRecipients;
              }

              return Padding(
                padding: EdgeInsets.only(
                  left: 16.0, right: 16.0, top: 16.0,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 16.0,
                ),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.9,
                  child: ListView(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('💬 إجراء جماعي لـ (${_selectedStudentCodes.length}) تلاميذ', style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 14)),
                          IconButton(icon: const Icon(Icons.close, color: Colors.grey), onPressed: () => Navigator.pop(context)),
                        ],
                      ),

                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFBBF24)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('🎯 تحديد المستلمين (يمكن اختيار أكثر من واحد):', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                            Row(
                              children: [
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الوصي', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    value: sendToTuteur,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(() => sendToTuteur = val!),
                                  ),
                                ),
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الأب', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    value: sendToFather,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(() => sendToFather = val!),
                                  ),
                                ),
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الأم', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    value: sendToMother,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(() => sendToMother = val!),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      Card(
                        color: const Color(0xFF111827),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFF3B82F6))),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('✍️ كتابة رسالة موحدة مخصصة:', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 12)),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _customBulkMessageController,
                                maxLines: 3,
                                style: const TextStyle(color: Colors.white, fontSize: 12),
                                decoration: InputDecoration(
                                  hintText: 'اكتب نص الرسالة هنا...',
                                  filled: true,
                                  fillColor: const Color(0xFF1F2937),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      List<dynamic> phones = getSelectedPhones();
                                      if (phones.isEmpty) {
                                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم العثور على أرقام صحيحة للمستلمين المحددين!')));
                                        return;
                                      }
                                      String msg = _customBulkMessageController.text.trim();
                                      if (msg.isEmpty) return;
                                      Navigator.pop(context);
                                      _startBatchWhatsAppSendingWithCustomMessage(phones, msg);
                                    },
                                    icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                                    label: const Text('واتساب جماعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      List<dynamic> phones = getSelectedPhones();
                                      if (phones.isEmpty) {
                                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم العثور على أرقام صحيحة للمستلمين المحددين!')));
                                        return;
                                      }
                                      String msg = _customBulkMessageController.text.trim();
                                      if (msg.isEmpty) return;
                                      Navigator.pop(context);

                                      // فحص هل الرسالة تحتوي على متغيرات (رسالة متغيرة)
                                      bool isDynamic = msg.contains(r'$studentName') ||
                                          msg.contains(r'$studentCode') ||
                                          msg.contains(r'$son') ||
                                          msg.contains(r'$caught') ||
                                          msg.contains(r'$him') ||
                                          msg.contains(r'$absent') ||
                                          msg.contains(r'$didnt') ||
                                          msg.contains(r'$passTuteur') ||
                                          msg.contains(r'$passEleve');

                                      if (isDynamic) {
                                        // رسالة متغيرة -> نستخدم الطابور التتابعي
                                        _startBatchSmsSendingWithQueue(phones, msg);
                                      } else {
                                        // رسالة موحدة -> نرسلها دفعة واحدة بدون طابور
                                        _sendBulkSmsMessage(phones, msg);
                                      }
                                    },
                                    icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                                    label: const Text('SMS جماعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF38BDF8)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),
                      // داخل _showBulkActionDialog... قم بتبديل الجزء السفلي بهذا:

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔴 1. ملف المواظبة و السلوك:', style: TextStyle(color: Color(0xFFF87171), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '📱 حيازة الهاتف النقال', r'السلام عليكم، نلفت انتباهكم الكريم إلى أن $son التلميذ(ة): $studentName تم ضبط$him $caught بحيازة واستخدام الهاتف النقال داخل المؤسسة. الهاتف محجوز لدى الإدارة، ونطلب منكم الحضور الشخصي لمعالجة الأمر.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '🔇 التشويش وإثارة الفوضى', r'السلام عليكم، نلفت انتباهكم إلى قيام $son التلميذ(ة): $studentName بالتشويش وإثارة الفوضى المتعمدة. نطلب منكم الحضور للمؤسسة لاتخاذ الإجراءات التأديبية.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '⏰ التماطل والاختباء', r'السلام عليكم، نخبركم بأن $son التلميذ(ة): $studentName $absent بصفة متكررة عن الدخول للقسم ويلجأ للتماطل والاختباء. نرجو حضوركم لمعالجة الوضع.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '🧢 مخالفة الهندام (عامة)', r'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام التلميذ(ة): $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة. نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '📚 الأدوات والواجبات', r'السلام عليكم، نلفت انتباهكم إلى أن $son التلميذ(ة): $studentName $didnt بإحضار الأدوات الدراسية أو إنجاز الواجبات. نطلب منكم الحضور للتواصل معنا.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '✍️ عدم كتابة الدروس', r'السلام عليكم، نود إخباركم بأن $son التلميذ(ة): $studentName لا يقوم بكتابة الدروس. نطلب منكم الحضور للمؤسسة لمناقشة الأمر.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟡 2. ملف الغياب و التاخر المتكرر:', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '⚠️ إشعار بالتأخر المتكرر', r'السلام عليكم، نلفت انتباهكم الكريم بخصوص التأخر المتكرر للتلميذ(ة): $studentName. نرجو منكم تتبع المواظبة.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '📝 إشعار بالغياب اليومي', r'السلام عليكم، نخبركم بتسجيل غياب التلميذ(ة): $studentName عن الحصص الدراسية لهذا اليوم. نرجو منكم تبرير الغياب.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('📄 3. ملف الالتزامات و الاشعارات:', style: TextStyle(color: Color(0xFF60A5FA), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '🤝 التزام بحسن السلوك', r'السلام عليكم، نظراً للتجاوزات السلوكية للتلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بحسن السلوك.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '⏰ التزام بالمواظبة', r'السلام عليكم، نظراً لتكرار غياب وتأخر التلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بالمواظبة.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '🚨 إشعار بعدم الالتحاق', r'السلام عليكم، نخبركم بأن التلميذ(ة): $studentName لم يلتحق بالدراسة بعد. نرجو منكم الحضور للوقوف على الأسباب.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '⚠️ إشعار بالانقطاع', r'السلام عليكم، نظراً لتخلف وانقطاع التلميذ(ة): $studentName، نبلغكم بتسجيل حالة انقطاع مؤقت. يرجى الحضور لتسوية الوضعية.'),
                      _buildBulkProxyOption(context, getSelectedPhones, '❌ إشعار بالتشطيب', r'السلام عليكم، نظراً للغياب المتكرر واستنفاد المساطر، تم إصدار إشعار بالتشطيب من اللوائح المدرسية للتلميذ(ة): $studentName.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟢 4. ملف الحالات الصحية و الطارئة:', style: TextStyle(color: Color(0xFF34D399), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '📋 تحديث الملف الصحي', r'السلام عليكم. في إطار حرص المؤسسة على أبنائكم، نرجو من أولياء أمور التلاميذ الذين يعانون من حالة صحية (إعاقة، مرض مزمن...) التواصل مع الإدارة لإيداع الوثائق الطبية لتحيين ملفاتهم.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔵 5. ملف التسجيل و اداء الواجبات:', style: TextStyle(color: Color(0xFFC084FC), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '📋 تذكير بوثائق التسجيل والخلاص', r'السلام عليكم، المرجو التأكد من استكمال ملف وثائق التسجيل والتأمين للتلميذ(ة): $studentName في أقرب الآجال.'),

                      const Divider(color: Color(0xFF374151)),
                      // 🟢 الجزء الجديد (معدل بإضافة زر الواتساب والـ SMS التتابعي بنفس تنسيق باقي الإشعارات):
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔑 6. ملف القن السري (مسار):', style: TextStyle(color: Color(0xFFFDE047), fontSize: 13, fontWeight: FontWeight.bold))),

// خيار بيانات ولوج الولي
                      Card(
                        color: const Color(0xFF374151),
                        child: ListTile(
                          title: const Text('🔒 بيانات ولوج الولي', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          subtitle: const Text('إرسال القن السري للولي عبر الطابور التتابعي', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // زر واتساب تتابعي
                              IconButton(
                                icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                                tooltip: 'واتساب (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg = '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بك لتتبع مسار ابنكم(تكم):

🔗 الرابط: https://moutamadris.men.gov.ma/waliye/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passTuteur

المرجو الاحتفاظ بهذه البيانات سرا وعدم مشاركتها.''';
                                  _startBatchWhatsAppSendingWithCustomMessage(phones, msg);
                                },
                              ),
                              // زر SMS تتابعي
                              IconButton(
                                icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
                                tooltip: 'SMS (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg = '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بك لتتبع مسار ابنكم(تكم):

🔗 الرابط: https://moutamadris.men.gov.ma/waliye/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passTuteur

المرجو الاحتفاظ بهذه البيانات سرا وعدم مشاركتها.''';
                                  _startBatchSmsSendingWithQueue(phones, msg);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),

// خيار بيانات ولوج التلميذ
                      Card(
                        color: const Color(0xFF374151),
                        child: ListTile(
                          title: const Text('🔒 بيانات ولوج التلميذ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          subtitle: const Text('إرسال القن السري للتلميذ عبر الطابور التتابعي', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // زر واتساب تتابعي
                              IconButton(
                                icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                                tooltip: 'واتساب (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg = '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بالتلميذ(ة):

🔗 الرابط: https://moutamadris.men.gov.ma/moutamadris/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passEleve

المرجو الاحتفاظ بهذه البيانات سرا.''';
                                  _startBatchWhatsAppSendingWithCustomMessage(phones, msg);
                                },
                              ),
                              // زر SMS تتابعي
                              IconButton(
                                icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
                                tooltip: 'SMS (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg = '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بالتلميذ(ة):

🔗 الرابط: https://moutamadris.men.gov.ma/moutamadris/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passEleve

المرجو الاحتفاظ بهذه البيانات سرا.''';
                                  _startBatchSmsSendingWithQueue(phones, msg);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🌟 7. تقارير المواكبة والمردودية:', style: TextStyle(color: Color(0xFFF472B6), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, '📈 شكر على تحسن المردودية', r'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في مسار التلميذ(ة): $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.'),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBulkProxyOption(BuildContext context, List<dynamic> Function() getSelectedPhones, String title, String messageContent) {
    return Card(
      color: const Color(0xFF374151),
      child: ListTile(
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
        subtitle: Text(messageContent, style: const TextStyle(color: Colors.white70, fontSize: 10), maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // زر واتساب -> طابور تتابعي
            IconButton(
              icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
              tooltip: 'واتساب (طابور تتابعي)',
              onPressed: () {
                List<dynamic> phones = getSelectedPhones();
                if (phones.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                  return;
                }
                Navigator.pop(context);
                _startBatchWhatsAppSendingWithCustomMessage(phones, messageContent);
              },
            ),
            // زر SMS -> إرسال جماعي نيشان
            IconButton(
              icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
              tooltip: 'SMS (إرسال جماعي نيشان)',
              onPressed: () {
                List<dynamic> phones = getSelectedPhones();
                if (phones.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                  return;
                }
                Navigator.pop(context);
                _sendBulkSmsMessage(phones, messageContent);
              },
            ),
          ],
        ),
      ),
    );
  }


  void _showManualCounterDialog(BuildContext context, String studentCode) {
    var log = _getStudentLog(studentCode);
    final TextEditingController callController = TextEditingController(text: log['calls_count'].toString());
    final TextEditingController notifController = TextEditingController(text: log['notifications_count'].toString());
    final TextEditingController visitController = TextEditingController(text: (log['parent_visits'] ?? 0).toString());

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('⚙️ تعديل العدادات يدوياً', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: callController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'عدد الاتصالات 📞', isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notifController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'عدد الإشعارات 💬', isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: visitController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'عدد زيارات ولي الأمر 🏫', isDense: true),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                onPressed: () {
                  log['calls_count'] = int.tryParse(callController.text.trim()) ?? log['calls_count'];
                  log['notifications_count'] = int.tryParse(notifController.text.trim()) ?? log['notifications_count'];
                  log['parent_visits'] = int.tryParse(visitController.text.trim()) ?? (log['parent_visits'] ?? 0);
                  setState(() {});
                  _syncDataToCloudAndMemory();
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم تحديث العدادات بنجاح')));
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                child: const Text('حفظ', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showWhatsAppConfirmationDialog(String studentCode) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('💬 تأكيد حالة الإرسال عبر واتساب', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: const Text('هل تم إرسال الرسالة بنجاح عبر الواتساب إلى ولي الأمر؟', style: TextStyle(color: Colors.white, fontSize: 13)),
            actions: [
              ElevatedButton.icon(
                onPressed: () {
                  var log = _getStudentLog(studentCode);
                  log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
                  log['communication_type'] = 'واتساب 🟢';
                  setState(() {});
                  _syncDataToCloudAndMemory();
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم تسجيل إرسال الإشعار بنجاح')));
                },
                icon: const Icon(Icons.check, size: 14, color: Colors.white),
                label: const Text('نعم، تم الإرسال ✅', style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  var log = _getStudentLog(studentCode);
                  log['responded'] = 'لا';
                  setState(() {});
                  _syncDataToCloudAndMemory();
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ تم تسجيل عدم إرسال الرسالة أو أن الرقم غير مسجل')));
                },
                icon: const Icon(Icons.close, size: 14, color: Colors.white),
                label: const Text('لا، الرقم غير مسجل ❌', style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendWhatsAppMessage(String phoneNumber, String messageContent, String studentCode, String category) async {
    String cleanPhone = phoneNumber.replaceAll(RegExp(r'\s+'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '+212${cleanPhone.substring(1)}';
    }

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        // التحقق من الحالات الأربعة بناءً على الكلمات الموجودة فعلياً في نص الرسالة
        if (messageContent.contains('الهاتف النقال') ||
            messageContent.contains('الأدوات الدراسية') ||
            messageContent.contains('إنجاز الدروس') ||
            messageContent.contains('التشويش وإثارة الفوضى')) {

          // تمرير studentCode فقط (بدون category)
          _showSpecificTeacherNotificationDialog(studentCode);

        }
        // تم مسح جزء "المواظبة" لأننا قمنا بحذف النافذة القديمة بالكامل
      }
    });
    var log = _getStudentLog(studentCode);
    log['last_violation'] = messageContent;
    log['archive_category'] = category;
    log['violation_count'] = (log['violation_count'] ?? 1) + 1;

    List<dynamic> history = log['history'] ?? [];
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    history.add({
      'date': currentDate,
      'category': category,
      'violation': messageContent,
      'author': '',
    });
    log['history'] = history;

    if (category.contains('المواظبة')) {
      log['violation_type'] = 'سلوك';
    } else if (category.contains('الغياب')) {
      log['violation_type'] = 'غياب';
    } else if (category.contains('الصحية')) {
      log['violation_type'] = 'صحي';
    } else if (category.contains('التسجيل')) {
      log['violation_type'] = 'تسجيلي';
    }
    setState(() {});
    _syncDataToCloudAndMemory();
    _pendingWhatsAppStudentCode = studentCode;

    String encodedMessage = Uri.encodeComponent(messageContent);
    final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
    try {
      bool launched = await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(whatsappUri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  void _showStudentCardDialog(BuildContext context, Map<String, dynamic> student, Map<String, dynamic> log) {
    int totalIssues = (log['notifications_count'] ?? 0) + (log['calls_count'] ?? 0);
    String evaluationText;
    Color evaluationColor;

    if (totalIssues == 0) {
      evaluationText = 'ممتاز / منضبط جداً 🟢';
      evaluationColor = const Color(0xFF34D399);
    } else if (totalIssues <= 2) {
      evaluationText = 'حسن / انضباط متوسط 🟡';
      evaluationColor = const Color(0xFFFDE047);
    } else if (totalIssues <= 4) {
      evaluationText = 'ضعيف / يحتاج متابعة 🟠';
      evaluationColor = const Color(0xFFF97316);
    } else {
      evaluationText = 'غير منضبط / إنذار تأديبي 🔴';
      evaluationColor = const Color(0xFFEF4444);
    }

    String currentSchoolYear = '2026/2027';
    List<dynamic> history = log['history'] ?? [];

    if (history.isEmpty && log['last_violation'] != 'لم يتم تسجيل مخالفة بعد') {
      history.add({'date': 'سابق', 'category': log['archive_category'], 'violation': log['last_violation'], 'author': ''});
    }

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF111827),
                contentPadding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFF374151))),
                content: Container(
                  width: 400,
                  padding: const EdgeInsets.all(16),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Icon(Icons.account_box, size: 40, color: Color(0xFF38BDF8)),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text('البطاقة التربوية الشاملة', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                                Text('الموسم الدراسي: $currentSchoolYear', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                              ],
                            ),
                          ],
                        ),
                        const Divider(color: Color(0xFF374151), height: 20, thickness: 1),

                        _buildCardRow('اسم التلميذ:', student['name'], isBold: true),
                        _buildCardRow('المستوى/القسم:', student['class']),
                        _buildCardRow('رمز مسار:', student['code']),

                        const Divider(color: Color(0xFF374151), height: 20),

                        _buildCardRow('التقييم التربوي والانضباط:', evaluationText, valueColor: evaluationColor, isBold: true),
                        _buildCardRow('مجموع الإشعارات:', '${log['notifications_count'] ?? 0} إشعار'),
                        _buildCardRow('مجموع الاتصالات:', '${log['calls_count'] ?? 0} مكالمة'),
                        _buildCardRow('زيارات ولي الأمر:', '${log['parent_visits'] ?? 0} زيارة'),

                        const Divider(color: Color(0xFF374151), height: 20),

                        const Text('سجل التقارير والمخالفات (يمكنك حذف الخطأ 🗑️):', style: TextStyle(color: Color(0xFF93C5FD), fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),

                        if (history.isEmpty)
                          const Text('لا توجد مخالفات أو تقارير مسجلة.', style: TextStyle(color: Colors.white70, fontSize: 11))
                        else
                          ...history.asMap().entries.map((entry) {
                            int index = entry.key;
                            var item = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6.0),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(color: const Color(0xFF1F2937), borderRadius: BorderRadius.circular(6)),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '📅 [${item['date']}] - ${item['violation']} (${item['category']})',
                                        style: const TextStyle(color: Colors.white70, fontSize: 10, height: 1.4),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444), size: 18),
                                      tooltip: 'حذف هذا التقرير بالخطأ',
                                      onPressed: () {
                                        setStateDialog(() {
                                          history.removeAt(index);
                                          log['history'] = history;
                                          if ((log['notifications_count'] ?? 0) > 0) {
                                            log['notifications_count'] = (log['notifications_count'] as int) - 1;
                                          }
                                        });
                                        setState(() {});
                                        _syncDataToCloudAndMemory();
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('🗑️ تم حذف الإشعار بنجاح وتحديث السجل')),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _exportSingleStudentPDF(student, log, evaluationText, currentSchoolYear, history),
                    icon: const Icon(Icons.print, size: 14, color: Colors.white),
                    label: const Text('استخراج وطباعة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCardRow(String title, String value, {Color? valueColor, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(title, style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12))),
          Expanded(flex: 3, child: Text(value, style: TextStyle(
              color: valueColor ?? Colors.white,
              fontSize: 12,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal
          ))),
        ],
      ),
    );
  }

  Future<void> _exportSingleStudentPDF(Map<String, dynamic> student, Map<String, dynamic> log, String evaluationText, String schoolYear, List<dynamic> history) async {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.cairoRegular();
    final boldFont = await PdfGoogleFonts.cairoBold();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            pw.Container(
              padding: const pw.EdgeInsets.all(20),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black, width: 1.5)),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Center(child: pw.Text('المملكة المغربية', style: const pw.TextStyle(fontSize: 12))),
                  pw.Center(child: pw.Text('وزارة التربية الوطنية والتعليم الأولي والرياضة', style: const pw.TextStyle(fontSize: 12))),
                  pw.SizedBox(height: 5),
                  pw.Center(child: pw.Text(cleanPdfText(_schoolName), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold))),
                  pw.SizedBox(height: 10),
                  pw.Divider(thickness: 1.5),
                  pw.SizedBox(height: 15),

                  pw.Center(child: pw.Text('البطاقة التربوية الشاملة للتلميذ', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold))),
                  pw.Center(child: pw.Text('الموسم الدراسي: $schoolYear (طبعة بتاريخ: ${DateFormat('yyyy-MM-dd').format(DateTime.now())})', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700))),
                  pw.SizedBox(height: 20),

                  _buildPdfRow('الاسم الكامل للتلميذ(ة):', cleanPdfText(student['name']), boldFont),
                  _buildPdfRow('المستوى والقسم:', cleanPdfText(student['class']), boldFont),
                  _buildPdfRow('رقم مسار:', cleanPdfText(student['code']), boldFont),
                  pw.SizedBox(height: 15),
                  pw.Divider(thickness: 1, color: PdfColors.grey500),
                  pw.SizedBox(height: 15),

                  pw.Text('الإحصائيات العامة:', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  _buildPdfRow('التقييم التربوي والانضباط:', cleanPdfText(evaluationText), boldFont),
                  _buildPdfRow('مجموع الإشعارات المرسلة:', '${log['notifications_count'] ?? 0} إشعار', boldFont),
                  _buildPdfRow('مجموع الاتصالات الهاتفية:', '${log['calls_count'] ?? 0} مكالمة', boldFont),
                  _buildPdfRow('عدد زيارات ولي الأمر:', '${log['parent_visits'] ?? 0} زيارة', boldFont),

                  pw.SizedBox(height: 15),
                  pw.Divider(thickness: 1, color: PdfColors.grey500),
                  pw.SizedBox(height: 15),

                  pw.Text('سجل التقارير والمخالفات بالتفصيل:', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 10),

                  if (history.isEmpty)
                    pw.Text('لا توجد تقارير أو مخالفات مسجلة في ملف هذا التلميذ.', style: const pw.TextStyle(fontSize: 12))
                  else
                    ...history.map((item) => pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 8),
                        child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('[${cleanPdfText(item['date'])}] ', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                            pw.Expanded(child: pw.Text('- ${cleanPdfText(item['violation'])} (${cleanPdfText(item['category'])})', style: const pw.TextStyle(fontSize: 11))),
                          ],
                        )
                    )),

                  pw.SizedBox(height: 40),
                  pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('توقيع الإدارة التربوية:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
                        pw.Text('توقيع ولي الأمر (عِلم وخبر):', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
                      ]
                  ),
                  pw.SizedBox(height: 40),
                ],
              ),
            )
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'البطاقة_التربوية_${student['name'].replaceAll(' ', '_')}.pdf',
    );
  }

  pw.Widget _buildPdfRow(String label, String value, pw.Font boldFont) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Row(
        children: [
          pw.Expanded(flex: 2, child: pw.Text(label, style: const pw.TextStyle(fontSize: 11))),
          pw.Expanded(flex: 3, child: pw.Text(value, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold))),
        ],
      ),
    );
  }

  void _showUserGuide(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Row(
              children: [
                Icon(Icons.menu_book, color: Color(0xFF38BDF8)),
                SizedBox(width: 8),
                Text('دليل الاستخدام وطريقة دمج الملفات', style: TextStyle(color: Colors.white, fontSize: 15)),
              ],
            ),
            content: const SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'بعد تفعيل التطبيق، يُرجى من شخص واحد فقط من المؤسسة (المشرف الرئيسي) إدخال الملفات المطلوبة، حيث سيتم حفظ البيانات وربطها برمز المؤسسة، وذلك باتباع الخطوات التالية:\n\n'
                        'اولا : ملف الأولياء (زر الاصفر)\n'
                        'خطوات دمج ملفات أقسام أولياء الأمور واستخراجها بصيغة CSV (عبر Excel و Power Query):\n'
                        '- الخطوة الأولى (تجميع الملفات في مجلد):\n'
                        'قم بوضع جميع ملفات إكسل الخاصة بأولياء أمور الأقسام داخل مجلد واحد على حاسوبك.\n'
                        'ـ الخطوة الثانية (فتح ملف إكسل جديد):\n'
                        'ابحث في نظام الويندوز عن تطبيق Excel وافتحه واختار Nouveau classeur.\n'
                        '- الخطوة الثالثة (جلب البيانات من المجلد):\n'
                        'من القائمة العلوية، انقر على تبويب Données (بيانات) ثم Obtenir des données ثم À partir d\'un fichier ثم Dossier.\n'
                        '- الخطوة الرابعة (تحديد المجلد والدمج):\n'
                        'اختر المجلد واضغط على فتح، ثم اختر Combiner et transformer في القائمة، ثم اختر ورقة Tuteur واضغط OK.\n'
                        '- الخطوة الخامسة (إغلاق محرر الباور كويري):\n'
                        'اضغط في أعلى اليسار على Fermer et charger لكي تظهر البيانات مجتمعة في جدول الإكسل.\n'
                        'الخطوة السهلة والأخيرة (الحفظ بصيغة CSV المتوافقة UTF-8):\n'
                        'انقر على قائمة Fichier ثم Enregistrer sous، وفي نوع الملف اختر:\n'
                        '👉 CSV UTF-8 (délimité par des virgules) (*.csv) لضمان دعم الحروف العربية، ثم احفظ الملف واستخدمه في التطبيق!\n\n'
                        'ثانيا : ملف التلاميذ (الزر الأخضر)\n'
                        'ملف التلاميذ (ListEleve_*.xlsx) يكون جاهزاً بصيغة إكسل رسمية من مسار، ويتم تحميله مباشرة بالضغط على الزر الأخضر.\n\n'
                        '💡 ملاحظة: تحميل الملفات والمسح مقتصر حصرياً على المشرف الرئيسي للأمان.',
                    style: TextStyle(color: Color(0xFF93C5FD), fontSize: 12, height: 1.4),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showArchiveReports(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Row(
              children: [
                Icon(Icons.folder_shared, color: Color(0xFFFDE047)),
                SizedBox(width: 8),
                Text('📁 الأرشيف الإداري والتقارير الرسمية', style: TextStyle(color: Colors.white, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 420, // زيادة الطول قليلاً لاستيعاب الفئات
              child: ListView(
                children: [
                  _buildArchiveCategoryTile(context, 'ملف المواظبة و السلوك', 'الهاتف، التشويش، الهندام، الواجبات...'),
                  _buildArchiveCategoryTile(context, 'ملف الغياب و التاخر المتكرر', 'التأخرات الصباحية والمسائية والغياب اليومي'),
                  _buildArchiveCategoryTile(context, 'ملف الالتزامات و الاشعارات', 'الالتزامات، عدم الالتحاق، الانقطاع والتشطيب'),
                  _buildArchiveCategoryTile(context, 'ملف الحالات الصحية و الطارئة', 'الحوادث المدرسية والحالات المرضية الطارئة'),
                  _buildArchiveCategoryTile(context, 'ملف التسجيل و اداء الواجبات', 'تذكير بوثائق التسجيل والواجبات'),
                  const Divider(color: Color(0xFF4B5563)),
                  _buildArchiveCategoryTile(context, 'الملف الإحصائي الشامل', 'ملخص إحصائي كامل لجميع الإشعارات'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArchiveCategoryTile(BuildContext context, String categoryTitle, String subtitle) {
    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(categoryTitle, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF38BDF8)),
        onTap: () {
          _showSpreadsheetTableDialog(context, categoryTitle);
        },
      ),
    );
  }

  void _showSpreadsheetTableDialog(BuildContext context, String categoryTitle) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            List<dynamic> items = [];

            _studentLogs.forEach((code, log) {
              var student = _allStudentsData.firstWhere((s) => s['code'] == code, orElse: () => {'name': code, 'class': 'غير محدد'});
              List<dynamic> history = log['history'] ?? [];

              if (history.isNotEmpty) {
                for (var item in history) {
                  if (categoryTitle == 'الملف الإحصائي الشامل' || item['category'] == categoryTitle) {
                    items.add({
                      'code': code,
                      'name': student['name'],
                      'class': student['class'],
                      'log': log,
                      'date': item['date'],
                      'category': item['category'],
                      'violation': item['violation'],
                      'author': item['author'] ?? '',
                      'is_history': true,
                      'history_item': item,
                    });
                  }
                }
              } else if (log['communication_type'] != 'لم يتم التواصل' || (log['calls_count'] ?? 0) > 0 || (log['notifications_count'] ?? 0) > 0) {
                if (categoryTitle == 'الملف الإحصائي الشامل' || log['archive_category'] == categoryTitle) {
                  items.add({
                    'code': code,
                    'name': student['name'],
                    'class': student['class'],
                    'log': log,
                    'date': 'سابق',
                    'category': log['archive_category'] ?? categoryTitle,
                    'violation': log['last_violation'] ?? 'بدون تفاصيل',
                    'author': log['author'] ?? '',
                    'is_history': false,
                  });
                }
              }
            });

            items = items.reversed.toList();

            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF111827),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('📊 $categoryTitle', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 16, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                    ),
                    InkWell(
                      onTap: items.isEmpty ? null : () => _exportToPDF(categoryTitle, items),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: items.isEmpty ? Colors.grey : const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.picture_as_pdf, size: 20, color: Colors.white),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.98,
                  height: MediaQuery.of(context).size.height * 0.8,
                  child: items.isEmpty
                      ? const Center(child: Text('لا توجد سجلات مطابقة في هذا الملف حالياً.', style: TextStyle(color: Colors.grey, fontSize: 14)))
                      : Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFF374151)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Scrollbar(
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(const Color(0xFF1F2937)),
                            dataRowColor: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
                              if (states.contains(WidgetState.selected)) return const Color(0xFF374151);
                              return const Color(0xFF111827);
                            }),
                            border: TableBorder.all(color: const Color(0xFF374151), width: 1),
                            columnSpacing: 15,
                            columns: const [
                              DataColumn(label: Text('اسم التلميذ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('المستوى/القسم', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('نوع الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('تفاصيل الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('تاريخ الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('صاحب الإشعار', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('تم رد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('حضور ولي الأمر', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('تمت تسوية الملف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('مجموع التقارير', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                            ],
                            rows: items.map((e) {
                              var log = e['log'];
                              return DataRow(cells: [
                                DataCell(Text(e['name'], style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                                DataCell(Text(e['class'], style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12))),
                                DataCell(Text(e['category'], style: const TextStyle(color: Colors.white70, fontSize: 11))),
                                DataCell(SizedBox(
                                  width: 250,
                                  child: Text(e['violation'], style: const TextStyle(color: Colors.white, fontSize: 11), overflow: TextOverflow.ellipsis, maxLines: 2),
                                )),
                                DataCell(
                                  InkWell(
                                    onTap: () async {
                                      DateTime? picked = await showDatePicker(
                                        context: context,
                                        initialDate: DateTime.tryParse(e['date'].toString().replaceAll('سابق', '')) ?? DateTime.now(),
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2030),
                                        builder: (context, child) {
                                          return Theme(
                                            data: Theme.of(context).copyWith(
                                              colorScheme: const ColorScheme.dark(
                                                primary: Color(0xFFFDE047),
                                                onPrimary: Colors.black,
                                                surface: Color(0xFF1F2937),
                                                onSurface: Colors.white,
                                              ),
                                            ),
                                            child: child!,
                                          );
                                        },
                                      );

                                      if (picked != null) {
                                        if (!context.mounted) return; // 🟢 حماية السياق بعد اختيار التاريخ
                                        String newDate = DateFormat('yyyy-MM-dd').format(picked);
                                        setStateDialog(() {
                                          if (e['is_history'] == true) {
                                            e['history_item']['date'] = newDate;
                                          } else {
                                            e['log']['history'] = [{'date': newDate, 'category': e['category'], 'violation': e['violation'], 'author': e['author']}];
                                            e['is_history'] = true;
                                            e['history_item'] = e['log']['history'][0];
                                          }
                                          e['date'] = newDate;
                                        });
                                        _syncDataToCloudAndMemory();
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF374151),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: const Color(0xFF4B5563)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(e['date'], style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11)),
                                          const SizedBox(width: 4),
                                          const Icon(Icons.edit_calendar, size: 12, color: Colors.grey),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(SizedBox(
                                  width: 120,
                                  child: TextFormField(
                                    initialValue: e['author'] ?? '',
                                    style: const TextStyle(color: Colors.white, fontSize: 11),
                                    decoration: const InputDecoration(
                                      hintText: 'اكتب الاسم...',
                                      hintStyle: TextStyle(color: Colors.grey, fontSize: 10),
                                      border: InputBorder.none,
                                      isDense: true,
                                    ),
                                    onChanged: (val) {
                                      if (e['is_history'] == true) {
                                        e['history_item']['author'] = val;
                                      } else {
                                        e['log']['author'] = val;
                                      }
                                      _syncDataToCloudAndMemory();
                                    },
                                  ),
                                )),
                                DataCell(_buildTableDropdown(log['responded'], (val) {
                                  setStateDialog(() => log['responded'] = val!);
                                  _syncDataToCloudAndMemory();
                                })),
                                DataCell(_buildTableDropdown(log['attended'], (val) {
                                  setStateDialog(() => log['attended'] = val!);
                                  _syncDataToCloudAndMemory();
                                })),
                                DataCell(_buildTableDropdown(log['resolved'], (val) {
                                  setStateDialog(() => log['resolved'] = val!);
                                  _syncDataToCloudAndMemory();
                                })),
                                DataCell(Center(child: Text('${log['history']?.length ?? log['violation_count'] ?? 1}', style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 13)))),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 14)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTableDropdown(String currentValue, Function(String?) onChanged) {
    return DropdownButtonHideUnderline(
      child: DropdownButtonFormField<String>(
        initialValue: currentValue, // 🟢 تم التغيير هنا من value إلى initialValue
        dropdownColor: const Color(0xFF1F2937),
        style: TextStyle(
            color: currentValue == 'نعم' ? const Color(0xFF34D399) : const Color(0xFFF87171),
            fontSize: 12,
            fontWeight: FontWeight.bold
        ),
        decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
        items: ['نعم', 'لا'].map((val) => DropdownMenuItem(value: val, child: Text(val))).toList(),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _exportToPDF(String title, List<dynamic> items) async {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.cairoRegular();
    final boldFont = await PdfGoogleFonts.cairoBold();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            pw.Header(
                level: 0,
                child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('سجل الأرشيف: $title', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                      pw.Text('${cleanPdfText(_schoolName)} | التاريخ: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
                    ]
                )
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: PdfColors.grey400),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignment: pw.Alignment.centerRight,
              headers: [
                'مجموع التقارير', 'تمت التسوية', 'حضور الولي', 'تم الرد', 'صاحب الإشعار', 'تاريخ الإشعار', 'تفاصيل الإشعار', 'نوع الإشعار', 'القسم', 'اسم التلميذ'
              ].reversed.toList(),
              data: items.map((e) {
                var log = e['log'];
                return [
                  cleanPdfText(e['name']),
                  cleanPdfText(e['class']),
                  cleanPdfText(e['category']),
                  cleanPdfText(e['violation']),
                  cleanPdfText(e['date']),
                  cleanPdfText(e['author']),
                  cleanPdfText(log['responded']),
                  cleanPdfText(log['attended']),
                  cleanPdfText(log['resolved']),
                  '${log['history']?.length ?? log['violation_count'] ?? 1}'
                ];
              }).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: '${title.replaceAll(' ', '_')}.pdf',
    );
  }
// --- النوافذ التفاعلية الجديدة ---

  // 1. نافذة المردودية التربوية (تقييم المواكبة)
  void _showPerformanceDialog(BuildContext context, String phoneNumber, String studentName, String studentCode) {
    String selectedOption = 'تحسن الغياب';
    List<String> options = ['تحسن الغياب', 'تحسن المواظبة والسلوك', 'تحسن المردودية الدراسية'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, setDialogState) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('📈 تقارير التتبع والمردودية', style: TextStyle(color: Color(0xFF34D399), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('اختر نوع التحسن الملحوظ بفضل مواكبة ولي الأمر:', style: TextStyle(color: Colors.white, fontSize: 12)),
                const SizedBox(height: 10),
                DropdownButton<String>(
                  value: selectedOption,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: options.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                  onChanged: (val) => setDialogState(() => selectedOption = val!),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String msg = 'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في ($selectedOption) الخاص بالتلميذ(ة): $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.';
                  _sendSmsMessage(phoneNumber, msg);
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String msg = 'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في ($selectedOption) الخاص بالتلميذ(ة): $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.';
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode, 'تقارير التتبع والمردودية');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label: const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }

  void _showHealthEmergencyDialog(BuildContext context, String phoneNumber, String studentName, String studentCode) {
    TextEditingController dateController = TextEditingController(text: DateFormat('yyyy/MM/dd').format(DateTime.now()));
    TextEditingController timeController = TextEditingController();
    TextEditingController escortController = TextEditingController();
    bool ambulanceCalled = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, setDialogState) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('🏥 تفاصيل الحالة الطارئة', style: TextStyle(color: Color(0xFFEF4444), fontSize: 15)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: dateController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(labelText: 'تاريخ الحادثة (اليوم)', labelStyle: TextStyle(color: Colors.grey))
                  ),
                  const SizedBox(height: 8),
                  // 🟢 إضافة خاصية اختيار الوقت بسهولة
                  TextField(
                    controller: timeController,
                    readOnly: true, // يمنع الكتابة اليدوية
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'وقت الخروج (اضغط للاختيار)',
                      labelStyle: TextStyle(color: Colors.grey),
                      suffixIcon: Icon(Icons.access_time, color: Color(0xFF38BDF8)),
                    ),
                    onTap: () async {
                      TimeOfDay? pickedTime = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.now(),
                      );
                      if (pickedTime != null) {
                        setDialogState(() {
                          timeController.text = pickedTime.format(context);
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: escortController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(labelText: 'اسم وصفة المرافق (اختياري)', labelStyle: TextStyle(color: Colors.grey))
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    title: const Text('هل تم استدعاء سيارة الإسعاف؟', style: TextStyle(color: Colors.white, fontSize: 11)),
                    value: ambulanceCalled,
                    activeColor: Colors.red,
                    onChanged: (val) => setDialogState(() => ambulanceCalled = val!),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              // 🟢 إضافة زر SMS
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String dateTxt = dateController.text.trim();
                  String timeTxt = timeController.text.isNotEmpty ? 'على الساعة ${timeController.text}' : '';
                  String escortTxt = escortController.text.isNotEmpty ? 'وقد غادر المؤسسة برفقة: (${escortController.text})' : 'نرجو منكم الحضور الفوري للمؤسسة';
                  String ambTxt = ambulanceCalled ? 'نعلمكم أنه تم استدعاء سيارة الإسعاف لضمان التدخل الطبي السريع.' : '';

                  String msg = 'السلام عليكم، نخبركم بوقوع حالة صحية طارئة لابنكم/ابنتكم: $studentName، يوم $dateTxt $timeTxt. $escortTxt. $ambTxt';

                  _sendSmsMessage(phoneNumber, msg); // إرسال SMS
                  // تسجيل في الأرشيف
                  var log = _getStudentLog(studentCode);
                  log['last_violation'] = msg;
                  log['archive_category'] = 'ملف الحالات الصحية و الطارئة';
                  setState(() {});
                  _syncDataToCloudAndMemory();
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
              // 🟢 زر واتساب
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String dateTxt = dateController.text.trim();
                  String timeTxt = timeController.text.isNotEmpty ? 'على الساعة ${timeController.text}' : '';
                  String escortTxt = escortController.text.isNotEmpty ? 'وقد غادر المؤسسة برفقة: (${escortController.text})' : 'نرجو منكم الحضور الفوري للمؤسسة';
                  String ambTxt = ambulanceCalled ? 'نعلمكم أنه تم استدعاء سيارة الإسعاف لضمان التدخل الطبي السريع.' : '';

                  String msg = 'السلام عليكم، نخبركم بوقوع حالة صحية طارئة لابنكم/ابنتكم: $studentName، يوم $dateTxt $timeTxt. $escortTxt. $ambTxt';
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode, 'ملف الحالات الصحية و الطارئة');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label: const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }

  // 3. نافذة مخالفة الهندام
  void _showUniformViolationDialog(BuildContext context, String phoneNumber, String studentName, String studentCode, bool isFemale) {
    String selectedUniform = 'عدم ارتداء الطابلية البيضاء';
    List<String> options = [
      'عدم ارتداء الطابلية البيضاء',
      'ارتداء لباس غير محتشم أو غير لائق',
      'وضع الماكياج / مساحيق التجميل',
      'ارتداء الكاسكيطة / السراويل القصيرة',
      'عدم ارتداء الهندام الرياضي',
      'حلاقة القزع أو مظهر شعر مخالف'
    ];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, setDialogState) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('🧢 تحديد مخالفة الهندام', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: options.map((opt) => InkWell(
                onTap: () => setDialogState(() => selectedUniform = opt),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                  child: Row(
                    children: [
                      Icon(
                        selectedUniform == opt ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: const Color(0xFF38BDF8),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(opt, style: const TextStyle(color: Colors.white, fontSize: 11))),
                    ],
                  ),
                ),
              )).toList(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              // 🟢 زر SMS
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String him = isFemale ? 'ها' : 'ه';
                  String msg = 'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام التلميذ(ة): $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة (المخالفة: $selectedUniform). نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.';
                  _sendSmsMessage(phoneNumber, msg); // إرسال SMS

                  // تسجيل في الأرشيف
                  var log = _getStudentLog(studentCode);
                  log['last_violation'] = msg;
                  log['archive_category'] = 'ملف المواظبة والسلوك';
                  setState(() {});
                  _syncDataToCloudAndMemory();
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
              // 🟢 زر واتساب
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String him = isFemale ? 'ها' : 'ه';
                  String msg = 'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام التلميذ(ة): $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة (المخالفة: $selectedUniform). نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.';
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode, 'ملف المواظبة والسلوك');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label: const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }
  void _showWhatsAppTemplates(BuildContext context, String phoneNumber, String studentName, String studentCode) {
    if (phoneNumber == 'غير متوفر') return;

    // 🟢 الكود الجديد للتحكم بالرسالة الحرة:
    final TextEditingController freeMsgController = TextEditingController();

    // استخراج بيانات التلميذ من القائمة العامة لمعرفة الجنس والقن السري
    var student = _allStudentsData.firstWhere((s) => s['code'] == studentCode, orElse: () => {});
    String gender = student['gender']?.toString().trim() ?? 'ذكر';
    bool isFemale = gender == 'انثى' || gender == 'أنثى';
    String passTuteur = student['massar_pass_tuteur']?.toString() ?? 'XXXXX';
    String passEleve = student['massar_pass_eleve']?.toString() ?? 'XXXXX';

    String son = isFemale ? 'ابنتكم' : 'ابنكم';
    String him = isFemale ? 'ها' : 'ه';
    String caught = isFemale ? 'متلبسة' : 'متلبساً';
    String absent = isFemale ? 'تتخلف' : 'يتخلف';
    String didnt = isFemale ? 'لم تقم' : 'لم يقم';

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: ListView(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(icon: const Icon(Icons.close, color: Colors.grey), onPressed: () => Navigator.pop(context)),
                      const Text('اختر صيغة الاشعار ...', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 14)),
                    ],
                  ),
                  const SizedBox(height: 10),

                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔴 1. ملف المواظبة و السلوك:', style: TextStyle(color: Color(0xFFF87171), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف المواظبة و السلوك', '📱 حيازة الهاتف النقال', 'السلام عليكم، نلفت انتباهكم الكريم إلى أن $son التلميذ(ة): $studentName تم ضبط$him $caught بحيازة واستخدام الهاتف النقال داخل المؤسسة. الهاتف محجوز لدى الإدارة، ونطلب منكم الحضور الشخصي لمعالجة الأمر.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف المواظبة و السلوك', '🔇 التشويش وإثارة الفوضى', 'السلام عليكم، نلفت انتباهكم إلى قيام $son التلميذ(ة): $studentName بالتشويش وإثارة الفوضى المتعمدة. نطلب منكم الحضور للمؤسسة لاتخاذ الإجراءات التأديبية.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف المواظبة و السلوك', '⏰ التماطل والاختباء', 'السلام عليكم، نخبركم بأن $son التلميذ(ة): $studentName $absent بصفة متكررة عن الدخول للقسم ويلجأ للتماطل والاختباء. نرجو حضوركم لمعالجة الوضع.'),
                  ListTile(
                    title: const Text('🧢 مخالفة الهندام (تحديد نوع المخالفة)', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار نوع المخالفة وإرسال الإشعار', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.checkroom, color: Color(0xFF38BDF8)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    onTap: () { Navigator.pop(context); _showUniformViolationDialog(context, phoneNumber, studentName, studentCode, isFemale); },
                  ),
                  const SizedBox(height: 4),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف المواظبة و السلوك', '📚 الأدوات والواجبات', 'السلام عليكم، نلفت انتباهكم إلى أن $son التلميذ(ة): $studentName $didnt بإحضار الأدوات الدراسية أو إنجاز الواجبات. نطلب منكم الحضور للتواصل معنا.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف المواظبة و السلوك', '✍️ عدم كتابة الدروس', 'السلام عليكم، نود إخباركم بأن $son التلميذ(ة): $studentName لا يقوم بكتابة الدروس. نطلب منكم الحضور للمؤسسة لمناقشة الأمر.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟡 2. ملف الغياب و التاخر المتكرر:', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الغياب و التاخر المتكرر', '⚠️ إشعار بالتأخر المتكرر', 'السلام عليكم، نلفت انتباهكم الكريم بخصوص التأخر المتكرر للتلميذ(ة): $studentName. نرجو منكم تتبع المواظبة.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الغياب و التاخر المتكرر', '📝 إشعار بالغياب اليومي', 'السلام عليكم، نخبركم بتسجيل غياب التلميذ(ة): $studentName عن الحصص الدراسية لهذا اليوم. نرجو منكم تبرير الغياب.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('📄 3. ملف الالتزامات و الاشعارات:', style: TextStyle(color: Color(0xFF60A5FA), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الالتزامات و الاشعارات', '🤝 التزام بحسن السلوك', 'السلام عليكم، نظراً للتجاوزات السلوكية للتلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بحسن السلوك.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الالتزامات و الاشعارات', '⏰ التزام بالمواظبة', 'السلام عليكم، نظراً لتكرار غياب وتأخر التلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بالمواظبة.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الالتزامات و الاشعارات', '🚨 إشعار بعدم الالتحاق', 'السلام عليكم، نخبركم بأن التلميذ(ة): $studentName لم يلتحق بالدراسة بعد. نرجو منكم الحضور للوقوف على الأسباب.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الالتزامات و الاشعارات', '⚠️ إشعار بالانقطاع', 'السلام عليكم، نظراً لتخلف وانقطاع التلميذ(ة): $studentName، نبلغكم بتسجيل حالة انقطاع مؤقت. يرجى الحضور لتسوية الوضعية.'),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف الالتزامات و الاشعارات', '❌ إشعار بالتشطيب', 'السلام عليكم، نظراً للغياب المتكرر واستنفاد المساطر، تم إصدار إشعار بالتشطيب من اللوائح المدرسية للتلميذ(ة): $studentName.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟢 4. ملف الحالات الصحية و الطارئة:', style: TextStyle(color: Color(0xFF34D399), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏥 استفسار حالة مرضية / صحية طارئة', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لتوثيق التفاصيل (وقت، مرافق، إسعاف)', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.local_hospital, color: Color(0xFF34D399)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    onTap: () { Navigator.pop(context); _showHealthEmergencyDialog(context, phoneNumber, studentName, studentCode); },
                  ),
                  const SizedBox(height: 4),
                  // إشعار تحديث الملف الصحي يُصنف كـ إشعارات عامة لكي لا يظهر في الأرشيف الفردي للمخالفات
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'إشعارات عامة', '📋 تحديث الملف الصحي', 'السلام عليكم. في إطار حرص المؤسسة على أبنائكم، نرجو من أولياء أمور التلاميذ الذين يعانون من حالة صحية (إعاقة، مرض مزمن...) التواصل مع الإدارة لإيداع الوثائق الطبية لتحيين ملفاتهم.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔵 5. ملف التسجيل و اداء الواجبات:', style: TextStyle(color: Color(0xFFC084FC), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'ملف التسجيل و اداء الواجبات', '📋 تذكير بوثائق التسجيل والخلاص', 'السلام عليكم، المرجو التأكد من استكمال ملف وثائق التسجيل والتأمين للتلميذ(ة): $studentName في أقرب الآجال.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔑 6. ملف القن السري (مسار):', style: TextStyle(color: Color(0xFFFDE047), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'إشعارات عامة', '🔒 بيانات ولوج الولي', '''السلام عليكم، ولي أمر التلميذ(ة): $studentName. 
إليك معلومات الولوج الخاصة بك لتتبع مسار ابنكم(تكم):

🔗 الرابط: https://moutamadris.men.gov.ma/waliye/Account

👤 اسم المستخدم:
$studentCode@taalim.ma

🔑 القن السري:
$passTuteur

المرجو الاحتفاظ بهذه البيانات سرا وعدم مشاركتها.'''),
                  _buildWhatsAppOption(context, phoneNumber, studentName, studentCode, 'إشعارات عامة', '🔒 بيانات ولوج التلميذ', '''السلام عليكم، ولي أمر التلميذ(ة): $studentName. 
إليك معلومات الولوج الخاصة بالتلميذ(ة):

🔗 الرابط: https://moutamadris.men.gov.ma/moutamadris/Account

👤 اسم المستخدم:
$studentCode@taalim.ma

🔑 القن السري:
$passEleve

المرجو الاحتفاظ بهذه البيانات سرا.'''),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🌟 7. تقارير المواكبة والمردودية:', style: TextStyle(color: Color(0xFFF472B6), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('📈 إرسال تقرير تحسن الأداء', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار نوع التحسن وإرسال رسالة شكر للولي', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.trending_up, color: Color(0xFFF472B6)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    onTap: () { Navigator.pop(context); _showPerformanceDialog(context, phoneNumber, studentName, studentCode); },
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Text(
                      '✍️ رسالة حرة مخصصة لولي الأمر:',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: freeMsgController,
                          maxLines: 2,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب رسالتك الحرة هنا...',
                            hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendSmsMessage(phoneNumber, fullFormattedMessage);
                              },
                              icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                              label: const Text('SMS', style: TextStyle(color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendWhatsAppMessage(phoneNumber, fullFormattedMessage, studentCode, 'إشعارات عامة');
                              },
                              icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                              label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }


  Widget _buildWhatsAppOption(BuildContext context, String phoneNumber, String studentName, String studentCode, String category, String title, String messageContent) {
    String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(messageContent, style: const TextStyle(color: Colors.white70, fontSize: 10), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendSmsMessage(phoneNumber, fullFormattedMessage);
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS', style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendWhatsAppMessage(phoneNumber, fullFormattedMessage, studentCode, category);
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showSpecificTeacherNotificationDialog(String studentCode) {
    var student = _allStudentsData.firstWhere((s) => s['code'] == studentCode, orElse: () => <String, dynamic>{});
    if (student.isEmpty) return;

    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم حصرياً من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    // جلب بيانات الأساتذة المطابقين مع إصلاح جلب الأرقام من globalProfsRows
    List<dynamic> classTeachersData = classTeachers.map((tName) {
      var prof = globalProfsRows.firstWhere(
              (p) => (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '').toString().trim() == tName,
          orElse: () => <String, dynamic>{}
      );
      String phone = prof.isNotEmpty ? (prof['رقم الهاتف'] ?? prof['phone'] ?? 'غير متوفر').toString() : 'غير متوفر';
      String subject = prof.isNotEmpty ? (prof['المادة المدرسة'] ?? prof['المادة المدرّسة'] ?? prof['subject'] ?? 'غير محدد').toString() : 'غير محدد';

      return {'name': tName, 'subject': subject, 'phone': phone};
    }).toList();

    List<dynamic> filteredTeachers = List.from(classTeachersData);

    // تحديد أرقام الأساتذة الذين يملكون هواتف صالحة افتراضياً
    List<String> selectedTeacherPhones = classTeachersData
        .where((t) {
      String p = (t['phone'] ?? '').toString();
      return p != 'غير متوفر' && p.isNotEmpty && p != 'null';
    })
        .map((t) => (t['phone'] ?? '').toString())
        .toList();

    TextEditingController searchTeacherController = TextEditingController();

    // إضافة اللائحة المنسدلة
    List<String> violationTypes = [
      'حيازة الهاتف',
      'التشويش و عدم الانضباط',
      'عدم كتابة الدروس',
      'الادوات و الواجبات'
    ];
    String selectedViolation = violationTypes[0];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.campaign, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('📢 إخبار الأستاذ الذي أرسل التقرير', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 480,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    const Text('نوع المخالفة المؤكدة:', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),

                    // اللائحة المنسدلة بدلا من النص الثابت
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedViolation,
                          dropdownColor: const Color(0xFF1F2937),
                          style: const TextStyle(color: Color(0xFFF87171), fontSize: 13, fontWeight: FontWeight.bold),
                          isExpanded: true,
                          items: violationTypes.map((String val) {
                            return DropdownMenuItem<String>(
                              value: val,
                              child: Text(val),
                            );
                          }).toList(),
                          onChanged: (newValue) {
                            setDialogState(() {
                              selectedViolation = newValue!;
                            });
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('أساتذة القسم المعنيين (${filteredTeachers.length}):', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                        TextButton(
                          onPressed: () {
                            setDialogState(() {
                              List<String> validPhones = filteredTeachers
                                  .where((t) {
                                String p = (t['phone'] ?? '').toString();
                                return p != 'غير متوفر' && p.isNotEmpty && p != 'null';
                              })
                                  .map((t) => (t['phone'] ?? '').toString())
                                  .toList();

                              if (selectedTeacherPhones.length == validPhones.length) {
                                selectedTeacherPhones.clear();
                              } else {
                                selectedTeacherPhones = validPhones;
                              }
                            });
                          },
                          child: Text(
                            selectedTeacherPhones.length == filteredTeachers.length ? 'إلغاء تحديد الكل' : 'تحديد الكل',
                            style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: searchTeacherController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الأستاذ أو المادة...',
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 16),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          filteredTeachers = classTeachersData.where((t) {
                            String tName = (t['name'] ?? '').toString().toLowerCase();
                            String tSubj = (t['subject'] ?? '').toString().toLowerCase();
                            return tName.contains(q) || tSubj.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filteredTeachers.isEmpty
                          ? const Center(child: Text('لا يوجد أساتذة متاحين مطابِقين.', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: filteredTeachers.length,
                        itemBuilder: (c, i) {
                          var t = filteredTeachers[i];
                          String tName = t['name'] ?? '';
                          String tSubj = t['subject'] ?? 'غير محدد';
                          String phone = (t['phone'] ?? '').toString();
                          bool hasPhone = phone != 'غير متوفر' && phone.isNotEmpty && phone != 'null';
                          bool isChecked = hasPhone && selectedTeacherPhones.contains(phone);

                          return CheckboxListTile(
                            title: Text(tName, style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text('$tSubj | ${hasPhone ? '📱 $phone' : '❌ بدون هاتف'}', style: TextStyle(color: hasPhone ? const Color(0xFF34D399) : Colors.red, fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFF10B981),
                            // إضافة زر الاتصال الجانبي
                            secondary: hasPhone ? IconButton(
                              icon: const Icon(Icons.phone, color: Color(0xFF38BDF8), size: 20),
                              tooltip: 'اتصال مباشر',
                              onPressed: () => _launchContactAction(phone, 'call'),
                            ) : null,
                            onChanged: hasPhone ? (val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedTeacherPhones.add(phone);
                                } else {
                                  selectedTeacherPhones.remove(phone);
                                }
                              });
                            } : null,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء', style: TextStyle(color: Colors.grey))
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () {
                    Navigator.pop(ctx);
                    String msg = 'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation.';
                    for (var p in selectedTeacherPhones) {
                      _sendSmsMessage(p, msg);
                    }
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () {
                    Navigator.pop(ctx);
                    String msg = 'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation. المرجو المتابعة.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(
                        selectedTeacherPhones.toList(),
                        msg
                    );
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _filterSearch(String query) {
    setState(() {
      _showingNoPhoneOnly = false;
      if (query.trim().isEmpty) {
        _searchResults = List.from(_allStudentsData);
      } else {
        final String searchLower = query.trim().toLowerCase();
        _searchResults = _allStudentsData.where((student) {
          final String name = (student['name'] ?? '').toString().toLowerCase();
          final String code = (student['code'] ?? '').toString().toLowerCase();
          final String cls = (student['class'] ?? '').toString().toLowerCase();
          return name.contains(searchLower) || code.contains(searchLower) || cls.contains(searchLower);
        }).toList();
      }
    });
  }

  void _toggleNoPhoneFilter() {
    setState(() {
      _showingNoPhoneOnly = !_showingNoPhoneOnly;
      if (_showingNoPhoneOnly) {
        _searchResults = _allStudentsData.where((student) {
          bool noTuteurPhone = student['tuteur_phone'] == 'غير متوفر' || student['tuteur_phone'].toString().trim().isEmpty;
          bool noFatherPhone = student['father_phone'] == 'غير متوفر' || student['father_phone'].toString().trim().isEmpty;
          bool noMotherPhone = student['mother_phone'] == 'غير متوفر' || student['mother_phone'].toString().trim().isEmpty;
          return noTuteurPhone && noFatherPhone && noMotherPhone;
        }).toList();
      } else {
        _searchResults = List<dynamic>.from(_allStudentsData);
      }
    });
  }


  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              children: [
                // 1️⃣ الهيدر الرئيسي للصفحة (أولياء الأمور)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 4))
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () {
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context);
                            } else {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(builder: (context) => const DashboardPage()),
                              );
                            }
                          },
                          tooltip: 'الرجوع للرئيسية',
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('أولياء الأمور', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 3),
                          Text(
                            _regionInfo.isNotEmpty ? '$_schoolName\n$_regionInfo' : _schoolName,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11, color: Color(0xFFE0E7FF), height: 1.1),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.white),
                          onPressed: () {
                            _loadSavedDataFromCloudAndLocal();
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('🔄 تم تحديث البيانات بنجاح')));
                          },
                          tooltip: 'تحديث البيانات',
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 6),

                // 3️⃣ بداية صف حقل البحث والأزرار التالية
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: _filterSearch,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'ابحث باسم التلميذ أو النسب...',
                          labelStyle: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          prefixIcon: const Icon(Icons.search, color: Color(0xFF15803D), size: 18),
                          filled: true,
                          fillColor: const Color(0xFF1F2937),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          _isSelectionMode = !_isSelectionMode;
                          if (!_isSelectionMode) _selectedStudentCodes.clear();
                        });
                      },
                      icon: Icon(
                        _isSelectionMode ? Icons.close : Icons.checklist,
                        color: Colors.white,
                        size: 20,
                      ),
                      tooltip: _isSelectionMode ? 'إلغاء التحديد' : 'تحديد متعدد',
                      style: IconButton.styleFrom(
                        backgroundColor: _isSelectionMode ? Colors.red : Colors.blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (_isSelectionMode) ...[
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            if (_selectedStudentCodes.length == _searchResults.length) {
                              _selectedStudentCodes.clear();
                            } else {
                              _selectedStudentCodes = _searchResults.map((s) => s['code'].toString()).toSet();
                            }
                          });
                        },
                        icon: const Icon(Icons.done_all, size: 14, color: Colors.white),
                        label: const Text('الكل', style: TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: _selectedStudentCodes.isEmpty ? null : () => _showBulkActionDialog(context),
                        icon: const Icon(Icons.send, size: 14, color: Colors.white),
                        label: Text('(${_selectedStudentCodes.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),

                // 🟢 الأزرار الأربعة تحت خانة البحث (بشكل بوابة الأساتذة)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    IconButton(
                      onPressed: () => _showDailyAbsenceSelectionDialog(context),
                      icon: const Icon(Icons.event_busy, color: Colors.white, size: 20),
                      tooltip: 'الغياب اليومي',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    // 🟢 الزر الجديد ديال إشعار النقط
                    IconButton(
                      onPressed: () => _showGradesNotificationSelectionDialog(context),
                      icon: const Icon(Icons.grading, color: Colors.white, size: 20),
                      tooltip: 'إشعار النقط للأولياء',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF8B5CF6), // لون بنفسجي مميز
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showPendingMassarEditsDialog(),
                      icon: Badge(
                        label: Text('${globalPendingMassarEdits.length}'),
                        isLabelVisible: globalPendingMassarEdits.isNotEmpty,
                        child: const Icon(Icons.pending_actions, color: Colors.white, size: 20),
                      ),
                      tooltip: 'التعديلات المعلقة بمسار',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: _toggleNoPhoneFilter,
                      icon: Icon(
                        _showingNoPhoneOnly ? Icons.phone_disabled : Icons.phone_disabled_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                      tooltip: _showingNoPhoneOnly ? 'عرض الكل' : 'تصفية التلاميذ بدون هاتف',
                      style: IconButton.styleFrom(
                        backgroundColor: _showingNoPhoneOnly ? const Color(0xFFB45309) : const Color(0xFFEF4444),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ListView.builder(
                            itemCount: _searchResults.length,
                            itemBuilder: (context, index) {
                              final student = _searchResults[index];
                              var log = _getStudentLog(student['code'] ?? '');
                              int totalNotifs = log['notifications_count'] ?? 0;
                              int totalCalls = log['calls_count'] ?? 0;

                              final bool isSelected = _selectedStudentCodes.contains(student['code']);

                              return Card(
                                color: isSelected ? const Color(0xFF15803D) : const Color(0xFF374151),
                                child: Stack(
                                  children: [
                                    ListTile(
                                      leading: null,
                                      title: Text(
                                        student['name'] ?? '',
                                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                      ),
                                      subtitle: Text(
                                        student['class'] ?? '',
                                        style: TextStyle(
                                          color: isSelected ? Colors.white70 : const Color(0xFF38BDF8),
                                          fontSize: 10,
                                        ),
                                      ),
                                      onTap: () {
                                        if (_isSelectionMode) {
                                          setState(() {
                                            if (isSelected) {
                                              _selectedStudentCodes.remove(student['code']);
                                            } else {
                                              _selectedStudentCodes.add(student['code']);
                                            }
                                          });
                                        } else {
                                          setState(() {
                                            _selectedStudentDetails = student;
                                          });
                                        }
                                      },
                                    ),
                                    if (totalNotifs > 0 || totalCalls > 0)
                                      Positioned(
                                        bottom: 6,
                                        left: 6,
                                        child: Container(
                                          padding: const EdgeInsets.all(5),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFD97706),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Text(
                                            '${totalNotifs + totalCalls}',
                                            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      Expanded(
                        flex: 7,
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: _selectedStudentDetails == null
                              ? const Center(child: Text('اختر تلميذاً لعرض أرقام الهواتف ولوحة التحكم الميدانية', style: TextStyle(color: Colors.grey, fontSize: 12), textAlign: TextAlign.center))
                              : Builder(
                            builder: (context) {
                              var log = _getStudentLog(_selectedStudentDetails!['code'] ?? '');
                              return ListView(
                                children: [
                                  const Text('📌 معلومات التلميذ والمتابعة اليومية', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 14)),
                                  const Divider(color: Color(0xFF374151)),

                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('• التلميذ: ${_selectedStudentDetails!['name'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                                            Text('• القسم: ${_selectedStudentDetails!['class'] ?? ''}', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () => _showStudentCardDialog(context, _selectedStudentDetails!, log),
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF8B5CF6),
                                            borderRadius: BorderRadius.circular(8),
                                            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))],
                                          ),
                                          child: const Icon(Icons.badge, size: 24, color: Colors.white),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text('• آخر إشعار مرسل: ${log['last_violation']}', style: const TextStyle(color: Color(0xFFF43F5E), fontSize: 11)),

                                  const Divider(color: Color(0xFF374151)),

                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text('👤 الوصي: ${_selectedStudentDetails!['tuteur_name'] ?? 'غير محدد'}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ),
                                      if (_selectedStudentDetails!['tuteur_phone'] != 'غير متوفر')
                                        ElevatedButton.icon(
                                          onPressed: () => _showWhatsAppTemplates(context, _selectedStudentDetails!['tuteur_phone'], _selectedStudentDetails!['name'], _selectedStudentDetails!['code']),
                                          icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                                          label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF25D366),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: const Size(0, 24),
                                          ),
                                        ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: () => _makePhoneCallWithCounter(_selectedStudentDetails!['tuteur_phone'] ?? '', _selectedStudentDetails!['code'] ?? ''),
                                    onLongPress: () {
                                      String phone = _selectedStudentDetails!['tuteur_phone'] ?? '';
                                      if (phone.isNotEmpty && phone != 'غير متوفر') {
                                        Clipboard.setData(ClipboardData(text: phone));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('📋 تم نسخ رقم هاتف الوصي بنجاح')),
                                        );
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 2.0),
                                      child: Row(
                                        children: [
                                          const Text('📞 هاتف الوصي: ', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                          Text(
                                            _selectedStudentDetails!['tuteur_phone'] ?? 'غير متوفر',
                                            style: TextStyle(
                                                color: _selectedStudentDetails!['tuteur_phone'] == 'غير متوفر' ? Colors.grey : const Color(0xFF38BDF8),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                decoration: _selectedStudentDetails!['tuteur_phone'] == 'غير متوفر' ? TextDecoration.none : TextDecoration.underline
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          if (_selectedStudentDetails!['tuteur_phone'] != 'غير متوفر')
                                            const Icon(Icons.phone, size: 12, color: Color(0xFF38BDF8)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Text('💼 المهنة: ${_selectedStudentDetails!['profession'] ?? 'غير محدد'}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                                  Text('🏠 العنوان: ${_selectedStudentDetails!['address'] ?? 'غير محدد'}', style: const TextStyle(color: Colors.white, fontSize: 12)),

                                  const Divider(color: Color(0xFF374151)),

                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text('👨 الأب: ${_selectedStudentDetails!['father_name'] ?? 'غير محدد'}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ),
                                      if (_selectedStudentDetails!['father_phone'] != 'غير متوفر')
                                        ElevatedButton.icon(
                                          onPressed: () => _showWhatsAppTemplates(context, _selectedStudentDetails!['father_phone'], _selectedStudentDetails!['name'], _selectedStudentDetails!['code']),
                                          icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                                          label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF25D366),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: const Size(0, 24),
                                          ),
                                        ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: () => _makePhoneCallWithCounter(_selectedStudentDetails!['father_phone'] ?? '', _selectedStudentDetails!['code'] ?? ''),
                                    onLongPress: () {
                                      String phone = _selectedStudentDetails!['father_phone'] ?? '';
                                      if (phone.isNotEmpty && phone != 'غير متوفر') {
                                        Clipboard.setData(ClipboardData(text: phone));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('📋 تم نسخ رقم هاتف الأب بنجاح')),
                                        );
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 2.0),
                                      child: Row(
                                        children: [
                                          const Text('📞 هاتف الأب: ', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                          Text(
                                            _selectedStudentDetails!['father_phone'] ?? 'غير متوفر',
                                            style: TextStyle(
                                                color: _selectedStudentDetails!['father_phone'] == 'غير متوفر' ? Colors.grey : const Color(0xFF38BDF8),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                decoration: _selectedStudentDetails!['father_phone'] == 'غير متوفر' ? TextDecoration.none : TextDecoration.underline
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          if (_selectedStudentDetails!['father_phone'] != 'غير متوفر')
                                            const Icon(Icons.phone, size: 12, color: Color(0xFF38BDF8)),
                                        ],
                                      ),
                                    ),
                                  ),

                                  const Divider(color: Color(0xFF374151)),

                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text('👩 الأم: ${_selectedStudentDetails!['mother_name'] ?? 'غير محدد'}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ),
                                      if (_selectedStudentDetails!['mother_phone'] != 'غير متوفر')
                                        ElevatedButton.icon(
                                          onPressed: () => _showWhatsAppTemplates(context, _selectedStudentDetails!['mother_phone'], _selectedStudentDetails!['name'], _selectedStudentDetails!['code']),
                                          icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                                          label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF25D366),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: const Size(0, 24),
                                          ),
                                        ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: () => _makePhoneCallWithCounter(_selectedStudentDetails!['mother_phone'] ?? '', _selectedStudentDetails!['code'] ?? ''),
                                    onLongPress: () {
                                      String phone = _selectedStudentDetails!['mother_phone'] ?? '';
                                      if (phone.isNotEmpty && phone != 'غير متوفر') {
                                        Clipboard.setData(ClipboardData(text: phone));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('📋 تم نسخ رقم هاتف الأم بنجاح')),
                                        );
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 2.0),
                                      child: Row(
                                        children: [
                                          const Text('📞 هاتف الأم: ', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                          Text(
                                            _selectedStudentDetails!['mother_phone'] ?? 'غير متوفر',
                                            style: TextStyle(
                                                color: _selectedStudentDetails!['mother_phone'] == 'غير متوفر' ? Colors.grey : const Color(0xFF38BDF8),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                decoration: _selectedStudentDetails!['mother_phone'] == 'غير متوفر' ? TextDecoration.none : TextDecoration.underline
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          if (_selectedStudentDetails!['mother_phone'] != 'غير متوفر')
                                            const Icon(Icons.phone, size: 12, color: Color(0xFF38BDF8)),
                                        ],
                                      ),
                                    ),
                                  ),

                                  const Divider(color: Color(0xFF374151)),

                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF374151),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text('📞 اتصالات: ${log['calls_count']} | 💬 إشعارات: ${log['notifications_count']} | 🏫 زيارات: ${log['parent_visits'] ?? 0}', style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 11)),
                                            ),
                                            InkWell(
                                              onTap: () => _showManualCounterDialog(context, _selectedStudentDetails!['code']),
                                              child: const Icon(Icons.edit, size: 18, color: Color(0xFFFDE047)),
                                            ),
                                          ],
                                        ),
                                        const Divider(color: Color(0xFF4B5563)),
                                        const Text('📋 تتبع الحالة والتسوية الإدارية:', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 12)),
                                        const SizedBox(height: 6),

                                        Row(
                                          children: [
                                            const Expanded(flex: 3, child: Text('• هل تجاوب ولي الأمر؟', style: TextStyle(fontSize: 11, color: Colors.white70))),
                                            Expanded(
                                              flex: 2,
                                              child: DropdownButtonFormField<String>(
                                                initialValue: log['responded'] == 'نعم' ? 'نعم' : 'لا',
                                                dropdownColor: const Color(0xFF374151),
                                                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                                                items: ['نعم', 'لا'].map((val) => DropdownMenuItem(value: val, child: Text(val, style: const TextStyle(fontSize: 11)))).toList(),
                                                onChanged: (val) {
                                                  log['responded'] = val!;
                                                  setState(() {});
                                                  _syncDataToCloudAndMemory();
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            const Expanded(flex: 3, child: Text('• هل حضر للمؤسسة؟', style: TextStyle(fontSize: 11, color: Colors.white70))),
                                            Expanded(
                                              flex: 2,
                                              child: DropdownButtonFormField<String>(
                                                initialValue: log['attended'] == 'نعم' ? 'نعم' : 'لا',
                                                dropdownColor: const Color(0xFF374151),
                                                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                                                items: ['نعم', 'لا'].map((val) => DropdownMenuItem(value: val, child: Text(val, style: const TextStyle(fontSize: 11)))).toList(),
                                                onChanged: (val) {
                                                  log['attended'] = val!;
                                                  setState(() {});
                                                  _syncDataToCloudAndMemory();
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            const Expanded(flex: 3, child: Text('• هل تم حل المشكل؟', style: TextStyle(fontSize: 11, color: Colors.white70))),
                                            Expanded(
                                              flex: 2,
                                              child: DropdownButtonFormField<String>(
                                                initialValue: log['resolved'] == 'نعم' ? 'نعم' : 'لا',
                                                dropdownColor: const Color(0xFF374151),
                                                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                                                items: ['نعم', 'لا'].map((val) => DropdownMenuItem(value: val, child: Text(val, style: const TextStyle(fontSize: 11)))).toList(),
                                                onChanged: (val) {
                                                  log['resolved'] = val!;
                                                  setState(() {});
                                                  _syncDataToCloudAndMemory();
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _showArchiveReports(context),
                        icon: const Icon(Icons.folder_shared, size: 14, color: Colors.white),
                        label: const Text('الأرشيف', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),

                    Expanded(
                      child: GestureDetector(
                        onTap: () => showAdministrationContactsDialog(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF3B82F6), width: 1),
                          ),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'ARJAN',
                                    style: TextStyle(color: Color(0xFFFDE047), fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                  SizedBox(width: 3),
                                  Icon(Icons.phone_in_talk, size: 10, color: Color(0xFF34D399)),
                                ],
                              ),
                              SizedBox(height: 1),
                              Text(
                                '0706438755',
                                style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _showUserGuide(context),
                        icon: const Icon(Icons.menu_book, size: 14, color: Colors.white),
                        label: const Text('الدليل', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}



class ImportCenterPage extends StatefulWidget {
  const ImportCenterPage({super.key});

  @override
  State<ImportCenterPage> createState() => _ImportCenterPageState();
}

class _ImportCenterPageState extends State<ImportCenterPage> {
  bool _isLoading = false;
  final bool _isMasterDevice = true; // 🟢 إضافة متغير التحكم
  String _tuteurStatus = 'ملف الأولياء';
  String _eleveStatus = 'ملف التلاميذ';
  String _profStatus = 'ملف الأطر';
  String _timetableStatus = 'استعمال الزمن';
  // 🟢 إضافة حالات أقنان مسار لكي تظهر مثل باقي الملفات
  String _codeEleveStatus = 'لم يتم الاستيراد بعد';
  String _codeWalyeStatus = 'لم يتم الاستيراد بعد';
  String _notesStatus = 'لم يتم الاستيراد بعد';
  final Map<String, String> _notesTracksStatus = {
    'tc_sci': 'لم يتم الاستيراد بعد',
    'tc_lit': 'لم يتم الاستيراد بعد',
    '1bac_exp': 'لم يتم الاستيراد بعد',
    '1bac_math': 'لم يتم الاستيراد بعد',
    '1bac_lit': 'لم يتم الاستيراد بعد',
    '2bac_pc': 'لم يتم الاستيراد بعد',
    '2bac_sma': 'لم يتم الاستيراد بعد',
    '2bac_lit_hum': 'لم يتم الاستيراد بعد',
    '2bac_lit': 'لم يتم الاستيراد بعد',
  };

  String _schoolName = 'مؤسسة تعليمية';

  String _regionInfo = '';
  String _schoolCode = 'XYZ';
  String _adminPhone = '';
  // 🟢 زدنا (XFile file) باش الدالة تاخد الملف اللي ختاريناه من الزر نيشان
  Future<void> _importCodeEleveFile(XFile file) async {
    if (!_isMasterDevice) return;
    try {
      setState(() => _isLoading = true);

      Uint8List bytes = await file.readAsBytes();
      String content;

      try {
        content = utf8.decode(bytes, allowMalformed: true);
      } catch (e) {
        content = latin1.decode(bytes);
      }

      if (content.startsWith('\ufeff')) {
        content = content.substring(1);
      }

      int matchCount = 0;

      // 🟢 قراءة الملف بشكل صحيح لتفادي مشاكل الفواصل وعلامات التنصيص داخل الأسماء
      String delimiter = content.contains(';') ? ';' : ',';
      List<List<dynamic>> rows = CsvToListConverter(
        fieldDelimiter: delimiter,
        shouldParseNumbers: false,
      ).convert(content);

      for (var row in rows) {
        if (row.length < 2) continue; // تخطي الأسطر الفارغة

        String code = '';
        String password = '';

        // 🟢 البحث الذكي عن كود مسار في جميع الأعمدة (لأن مكانه يختلف حسب الملف)
        for (int i = 0; i < row.length; i++) {
          String cell = row[i].toString().replaceAll('"', '').replaceAll("'", '').trim();

          // التحقق هل الحقل يطابق صيغة كود مسار (حرف يتبعه أرقام)
          if (cell.length >= 8 && RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(cell)) {
            code = cell;

            // 🟢 القن السري في ملفات مسار يكون دائما هو آخر حقل مملوء في السطر
            for (int j = row.length - 1; j > i; j--) {
              String passCell = row[j].toString().replaceAll('"', '').replaceAll("'", '').trim();
              if (passCell.isNotEmpty) {
                password = passCell;
                break; // وجدنا القن السري، نوقف البحث الخلفي
              }
            }
            break; // وجدنا كود مسار، نوقف البحث في الأعمدة
          }
        }

        // إذا تم العثور على الكود والقن السري، نقوم بتحديث بيانات التلميذ
        if (code.isNotEmpty && password.isNotEmpty) {
          var studentIndex = globalStudentsData.indexWhere((s) => s['code'] == code);
          if (studentIndex != -1) {
            globalStudentsData[studentIndex]['massar_pass_eleve'] = password;
            matchCount++;
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));

      try {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'students_db': globalStudentsData,
        }, SetOptions(merge: true));
      } catch (_) {}

      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeEleveStatus = '✅ تم الاستيراد ($matchCount تلميذ)';
        }
      });

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد قن التلاميذ بنجاح ($matchCount تلميذ)')));
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('❌ خطأ في قراءة ملف CSV')));
    }
  }

  Future<void> _importCodeWalyeFile() async {
    if (!_isMasterDevice) return;
    try {
      const XTypeGroup excelGroup = XTypeGroup(
        label: 'Excel Files',
        extensions: <String>['xlsx', 'xls'],
      );
      final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
      if (file == null) return;

      setState(() => _isLoading = true);

      Uint8List bytes = await file.readAsBytes();
      var excel = Excel.decodeBytes(bytes);

      int matchCount = 0;
      for (var table in excel.tables.keys) {
        for (var row in excel.tables[table]!.rows) {
          if (row.length >= 5) {
            String studentName = row[2]?.value?.toString().trim() ?? '';
            String password = row[4]?.value?.toString().trim() ?? '';

            if (studentName.isNotEmpty && password.isNotEmpty && !studentName.contains('اسم و نسب')) {

              // 🟢 دالة التطابق الذكية والتنبئية (Smart Match)
              bool isSmartMatch(String nameA, String nameB) {
                // 1. تنظيف الحروف المتشابهة
                String clean(String n) => n.replaceAll(RegExp(r'[أإآ]'), 'ا')
                    .replaceAll('ة', 'ه')
                    .replaceAll('ي', 'ى')
                    .replaceAll(RegExp(r'\s+'), ' ')
                    .trim();

                List<String> wordsA = clean(nameA).split(' ');
                List<String> wordsB = clean(nameB).split(' ');

                // 2. التحقق بدون اعتبار الترتيب (يحل مشكل: واشرار سميرة = سميرة واشرار)
                int matchingWords = 0;
                for (String word in wordsA) {
                  if (wordsB.contains(word)) matchingWords++;
                }

                // نعتبره نفس التلميذ إذا تطابقت كلمتان على الأقل (الاسم والنسب)
                // أو إذا كان أحد الاسمين يحتوي على الآخر بالكامل
                return matchingWords >= 2 || matchingWords == wordsA.length || matchingWords == wordsB.length;
              }

              var studentIndex = globalStudentsData.indexWhere((s) {
                String dbStudentName = (s['name'] ?? '').toString();
                return isSmartMatch(studentName, dbStudentName);
              });

              if (studentIndex != -1) {
                globalStudentsData[studentIndex]['massar_pass_tuteur'] = password;
                matchCount++;
              } else {
                // إذا لم يجده نهائياً رغم الذكاء، اطبعه لنعرف السبب
                debugPrint('تأكد من هذا الاسم: $studentName');
              }
            }
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));

      try {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'students_db': globalStudentsData,
        }, SetOptions(merge: true));
      } catch (_) {}

      // 🟢 تحديث الواجهة بالعلامة والعدد
      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeWalyeStatus = '✅ تم الاستيراد ($matchCount ولي أمر)';
        }
      });

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد قن الأولياء بنجاح ($matchCount ولي)')));
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('❌ خطأ في قراءة ملف إكسل')));
    }
  }

  Future<dynamic> _pickFile() async {
    try {
      // تحديد أنواع الملفات المسموح بها (ملفات الإكسل والـ CSV)
      const XTypeGroup excelGroup = XTypeGroup(
        label: 'Excel & CSV Files',
        extensions: <String>['xlsx', 'xls', 'csv'],
        mimeTypes: <String>[
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'application/vnd.ms-excel',
          'text/csv',
          'text/comma-separated-values',
          'application/csv',
          'text/plain' // يضاف لأن بعض هواتف أندرويد تقرأ الـ CSV كنص عادي
        ],
      );

      // فتح نافذة اختيار الملف باستخدام file_selector
      final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);

      if (file != null) {
        return file; // سيقوم بإرجاع كائن XFile
      }
    } catch (e) {
      debugPrint('Error picking file: $e');
    }
    return null;
  }


  // 🟢 1. حوار خيارات الأولياء
  void _showTuteursOptionsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('⚙️ إدارة ملف وأرقام أولياء الأمور', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.file_upload, color: Color(0xFF38BDF8)),
                title: const Text('استيراد / تحيين ملف جديد (CSV)', style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('تجميع واستيراد ملفات الإكسل من الحاسوب', style: TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmAndImportTuteurFiles();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const Icon(Icons.edit_note, color: Color(0xFF34D399)),
                title: const Text('تعديل سريع لأرقام التلميذ 📝', style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('البحث بالاسم وتعديل هاتف الوصي، الأب، أو الأم مباشرة', style: TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _showQuickPhoneEditSearchDialog();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              // 🟢 زر رادار الأخطاء
              ListTile(
                leading: const Icon(Icons.build_circle, color: Color(0xFFFBBF24)),
                title: const Text('إصلاح الأرقام الخاطئة 🛠️', style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('رصد وإصلاح الأرقام التي تحتوي على رموز (@) أو ملتصقة', style: TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMalformedPhonesListDialog();
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }

  // 🟢 2. دالة التحقق: واش الرقم فيه رموز (@, حروف) أو ملتصق (طويل بزاف)
  bool _isMalformed(String phone) {
    if (phone == 'غير متوفر' || phone.trim().isEmpty) return false;
    // إذا كان يحتوي على رموز غريبة أو حروف
    if (RegExp(r'[a-zA-Z@_#*&$!؟?]').hasMatch(phone)) return true;
    // إذا كان الرقم طويل جداً (رقمين ملتصقين) أو قصير جداً
    String digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 15 || (digits.length < 9 && digits.isNotEmpty)) return true;

    return false;
  }

// 🟢 3. عرض لائحة التلاميذ اللي عندهم أرقام خاطئة لإصلاحها
  void _showMalformedPhonesListDialog() {
    List<dynamic> malformedStudents = globalStudentsData.where((s) {
      return _isMalformed(s['tuteur_phone']?.toString() ?? '') ||
          _isMalformed(s['father_phone']?.toString() ?? '') ||
          _isMalformed(s['mother_phone']?.toString() ?? '');
    }).toList();

    malformedStudents.sort((a, b) => (a['class'] ?? '').compareTo(b['class'] ?? ''));

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF111827),
          title: Row(
            children: [
              const Icon(Icons.build_circle, color: Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              Text('تلاميذ بأرقام خاطئة (${malformedStudents.length})', style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 15)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 400,
            child: malformedStudents.isEmpty
                ? const Center(child: Text('✅ جميع الأرقام تبدو سليمة ولا توجد أخطاء واضحة.', style: TextStyle(color: Colors.grey, fontSize: 13)))
                : ListView.builder(
              itemCount: malformedStudents.length,
              itemBuilder: (c, i) {
                var st = malformedStudents[i];
                return Card(
                  color: const Color(0xFF1F2937),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    title: Text(st['name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${st['class']} | مسار: ${st['code']}\nالوصي: ${st['tuteur_phone']}\nالأب: ${st['father_phone']}\nالأم: ${st['mother_phone']}',
                        style: const TextStyle(color: Color(0xFFF87171), fontSize: 11, height: 1.3)
                    ),
                    trailing: const Icon(Icons.edit, color: Color(0xFFFDE047), size: 18),
                    isThreeLine: true,
                    onTap: () {
                      Navigator.pop(ctx);
                      _showThreePhonesEditDialog(st); // تفتح نفس نافذة التعديل السريع
                    },
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }

  // 🟢 نافذة البحث السريع لتعديل أرقام الهواتف الثلاثة
  void _showQuickPhoneEditSearchDialog() {
    TextEditingController searchEditController = TextEditingController();
    List<dynamic> searchResultsEdit = List.from(globalStudentsData);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStateDialog) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF111827),
              title: const Text('🔍 تعديل أرقام هاتف تلميذ', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
              content: SizedBox(
                width: double.maxFinite,
                height: 420,
                child: Column(
                  children: [
                    TextField(
                      controller: searchEditController,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'اكتب اسم التلميذ، النسب، أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 12),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF1F2937),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      ),
                      onChanged: (val) {
                        setStateDialog(() {
                          String q = val.trim().toLowerCase();
                          if (q.isEmpty) {
                            searchResultsEdit = List.from(globalStudentsData);
                          } else {
                            searchResultsEdit = globalStudentsData.where((s) {
                              String name = (s['name'] ?? '').toString().toLowerCase();
                              String code = (s['code'] ?? '').toString().toLowerCase();
                              String cls = (s['class'] ?? '').toString().toLowerCase();
                              return name.contains(q) || code.contains(q) || cls.contains(q);
                            }).toList();
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: searchResultsEdit.isEmpty
                          ? const Center(child: Text('لا يوجد تلميذ بهذا الاسم', style: TextStyle(color: Colors.grey, fontSize: 12)))
                          : ListView.builder(
                        itemCount: searchResultsEdit.length,
                        itemBuilder: (c, i) {
                          var st = searchResultsEdit[i];
                          return Card(
                            color: const Color(0xFF1F2937),
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            child: ListTile(
                              title: Text(st['name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                              subtitle: Text('${st['class']} | ${st['code']}', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
                              trailing: const Icon(Icons.edit, color: Color(0xFFFDE047), size: 18),
                              onTap: () {
                                Navigator.pop(ctx);
                                _showThreePhonesEditDialog(st);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // 🟢 4. نافذة تعديل الأرقام الثلاثة (الوصي، الأب، الأم) وتسجيلها فالمعلقة
  void _showThreePhonesEditDialog(Map<String, dynamic> student) {
    // 🟢 إضافة السطرين لجلب كود مسار ورقم الوصي المحين
    String code = student['code'] ?? student['massar'] ?? '';
    String tuteurPhone = globalTuteursDb[code]?['tuteur_phone'] ?? student['tuteur_phone'] ?? 'غير متوفر';

    final tuteurController = TextEditingController(text: tuteurPhone == 'غير متوفر' ? '' : tuteurPhone);
    final fatherController = TextEditingController(text: student['father_phone'] == 'غير متوفر' ? '' : (student['father_phone'] ?? ''));
    final motherController = TextEditingController(text: student['mother_phone'] == 'غير متوفر' ? '' : (student['mother_phone'] ?? ''));

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('📱 تعديل أرقام: ${student['name']}', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 14, fontWeight: FontWeight.bold)),
              Text('القسم: ${student['class']} | رمز مسار: ${student['code']}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: tuteurController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(labelText: '📞 رقم هاتف الوصي (Tuteur)', labelStyle: TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fatherController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(labelText: '👨 رقم هاتف الأب', labelStyle: TextStyle(color: Color(0xFF34D399), fontSize: 12)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: motherController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(labelText: '👩 رقم هاتف الأم', labelStyle: TextStyle(color: Color(0xFFF472B6), fontSize: 12)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () async {
                // 1️⃣ جلب القيم المدخلة في الخانات وتحديد كود التلميذ
                String studentCode = student['code'] ?? student['massar'] ?? '';
                String finalTuteur = tuteurController.text.trim().isEmpty ? 'غير متوفر' : tuteurController.text.trim();
                String finalFather = fatherController.text.trim().isEmpty ? 'غير متوفر' : fatherController.text.trim();
                String finalMother = motherController.text.trim().isEmpty ? 'غير متوفر' : motherController.text.trim();

                try {
                  // 2️⃣ تحديث البيانات في القائمة العامة والأولياء
                  int mainIndex = globalStudentsData.indexWhere(
                        (s) => (s['code'] ?? s['massar'] ?? s['cne']) == studentCode,
                  );
                  if (mainIndex != -1) {
                    globalStudentsData[mainIndex]['tuteur_phone'] = finalTuteur;
                    globalStudentsData[mainIndex]['father_phone'] = finalFather;
                    globalStudentsData[mainIndex]['mother_phone'] = finalMother;
                  }

                  if (!globalTuteursDb.containsKey(studentCode)) {
                    globalTuteursDb[studentCode] = {};
                  }
                  globalTuteursDb[studentCode]!['tuteur_phone'] = finalTuteur;
                  globalTuteursDb[studentCode]!['father_phone'] = finalFather;
                  globalTuteursDb[studentCode]!['mother_phone'] = finalMother;

                  // 3️⃣ إدراج التعديل ضمن التعديلات المعلقة بمسار
                  globalPendingMassarEdits.add({
                    'code': studentCode,
                    'name': student['name'] ?? '',
                    'class': student['class'] ?? '',
                    'tuteur_phone': finalTuteur,
                    'father_phone': finalFather,
                    'mother_phone': finalMother,
                    'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  });

                  // 4️⃣ الحفظ الموحد والمباشر سحابياً لجميع الأجهزة
                  final prefs = await SharedPreferences.getInstance();
                  String storageKey = '${_schoolCode}_$_adminPhone';
                  await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));
                  await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
                  await prefs.setString('saved_pending_massar_$storageKey', jsonEncode(globalPendingMassarEdits));

                  // التحديث المباشر برمز المؤسسة العام
                  if (_schoolCode.isNotEmpty) {
                    await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
                      'students_db': globalStudentsData,
                      'tuteurs_db': globalTuteursDb,
                      'pending_massar': globalPendingMassarEdits,
                      'updated_at': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true));
                  }

                  // 5️⃣ الإغلاق الآمن وتحديث الشاشة
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();

                  if (mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('✅ تم حفظ وتحديث الأرقام بنجاح')),
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('❌ حدث خطأ أثناء الحفظ: $e')),
                    );
                  }
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmAndImportTuteurFiles() {
    if (!_isMasterDevice) return;
    showDialog(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      backgroundColor: const Color(0xFF1F2937),
      title: const Text('📁 تأكيد تحميل الأولياء', style: TextStyle(color: Color(0xFFFDE047))),
      content: const Text('هل أنت متأكد أنك تريد تحميل ملف الأولياء؟', style: TextStyle(color: Colors.white)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إغلاق')),
        ElevatedButton(onPressed: () { Navigator.of(ctx).pop(); _importMultipleTuteurFiles(); }, child: const Text('تأكيد التحميل')),
      ],
    )));
  }

  void _confirmAndImportEleveFile() {
    if (!_isMasterDevice) return;
    showDialog(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      backgroundColor: const Color(0xFF1F2937),
      title: const Text('📁 تأكيد تحميل التلاميذ', style: TextStyle(color: Color(0xFFFDE047))),
      content: const Text('هل أنت متأكد أنك تريد تحميل ملف التلاميذ؟', style: TextStyle(color: Colors.white)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إغلاق')),
        ElevatedButton(onPressed: () { Navigator.of(ctx).pop(); _importEleveFile(); }, child: const Text('تأكيد التحميل')),
      ],
    )));
  }

  void _confirmAndClearData() {
    if (!_isMasterDevice) return;
    showDialog(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      backgroundColor: const Color(0xFF1F2937),
      title: const Text('⚠️ تأكيد مسح الكل', style: TextStyle(color: Color(0xFFFDE047))),
      content: const Text('هل أنت متأكد من مسح جميع البيانات؟', style: TextStyle(color: Colors.white)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إغلاق')),
        ElevatedButton(onPressed: () { Navigator.of(ctx).pop(); _clearData(); }, child: const Text('تأكيد المسح')),
      ],
    )));
  }

  @override
  void initState() {
    super.initState();
    _loadSavedLocalData();
  }

  Future<void> _loadSavedLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    _schoolCode = prefs.getString('school_code') ?? 'XYZ';
    _adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
    String storageKey = '${_schoolCode}_$_adminPhone';

    // 🟢 1. جلب تلقائي شامل لجميع البيانات من Firestore (لتنزيل استعمال الزمن، الأساتذة، التلاميذ، الأولياء والنقط فور فتح التطبيق من أي هاتف)
    try {
      var schoolDoc = await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).get();
      if (schoolDoc.exists && schoolDoc.data() != null) {
        var data = schoolDoc.data()!;

        if (data['school_name'] != null && data['school_name'].toString().trim().isNotEmpty) {
          _schoolName = data['school_name'];
          await prefs.setString('saved_school_name', _schoolName);
        }
        if (data['region'] != null) {
          _regionInfo = data['region'];
          await prefs.setString('saved_region_info', _regionInfo);
        }

        if (data['students_db'] != null) {
          globalStudentsData = List<dynamic>.from(data['students_db']);
          await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));
        }
        if (data['tuteurs_db'] != null) {
          var decoded = Map<String, dynamic>.from(data['tuteurs_db']);
          globalTuteursDb = decoded.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
          await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
        }
        if (data['teachers_db'] != null) {
          globalProfsRows = List<dynamic>.from(data['teachers_db']);
          await prefs.setString('saved_teachers_data', jsonEncode(globalProfsRows));
        }
        if (data['timetable_db'] != null) {
          globalTimetableRows = List<dynamic>.from(data['timetable_db']);
          await prefs.setString('saved_timetable_data', jsonEncode(globalTimetableRows));
        }
        if (data['notes_db'] != null) {
          globalNotesRows = List<dynamic>.from(data['notes_db']);
          await prefs.setString('saved_notes_data_$storageKey', jsonEncode(globalNotesRows));
        }
      }
    } catch (e) {
      // 🟢 2. في حالة غياب الأنترنيت يتم الاعتماد على التخزين المحلي
      String? studentsJson = prefs.getString('saved_students_db_$storageKey');
      if (studentsJson != null) globalStudentsData = jsonDecode(studentsJson);

      String? tuteursJson = prefs.getString('saved_tuteurs_db_$storageKey');
      if (tuteursJson != null) {
        var decoded = jsonDecode(tuteursJson) as Map<String, dynamic>;
        globalTuteursDb = decoded.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
      }

      String? teachersJson = prefs.getString('saved_teachers_data');
      if (teachersJson != null) globalProfsRows = jsonDecode(teachersJson);

      String? timetableJson = prefs.getString('saved_timetable_data');
      if (timetableJson != null) globalTimetableRows = jsonDecode(timetableJson);

      String? notesJson = prefs.getString('saved_notes_data_$storageKey');
      if (notesJson != null) globalNotesRows = jsonDecode(notesJson);
    }

    if (mounted) {
      setState(() {});
      _checkExistingData();
    }
  }

  void _checkExistingData() {
    int codeEleveCount = 0;
    int codeWalyeCount = 0;

    // 🟢 إضافة: حساب عدد التلاميذ والأولياء اللي عندهم القن السري
    if (globalStudentsData.isNotEmpty) {
      for (var s in globalStudentsData) {
        if (s['massar_pass_eleve'] != null && s['massar_pass_eleve'] != 'XXXXX') {
          codeEleveCount++;
        }
        if (s['massar_pass_tuteur'] != null && s['massar_pass_tuteur'] != 'XXXXX') {
          codeWalyeCount++;
        }
      }
    }
    if (globalNotesRows.isNotEmpty) {
      _notesStatus = '✅ تم استيراد النقط (${globalNotesRows.length})';

      // 💡 الكود الجديد: توزيع النقط المحفوظة مسبقاً على أزرار المسالك في الواجهة
      Map<String, int> trackCounts = {};
      for (var note in globalNotesRows) {
        String cls = (note['class'] ?? '').toString().replaceAll(' ', '').toUpperCase();
        String trackKey = '';

        // 🟢 إضافة التثبت من الجذع المشترك العلمي (tc_sci) ليتعرف النظام على ملفاته المستوردة سحابياً
        if (cls.contains('TCS') || cls.contains('TCSF') || (cls.contains('جذع') && cls.contains('علوم'))) {
          trackKey = 'tc_sci';
        } else if (cls.contains('TCL') || cls.contains('TCA') || (cls.contains('جذع') && cls.contains('آداب'))) {
          trackKey = 'tc_lit';
        } else if (cls.contains('1BACSE') || cls.contains('1SE') || cls.contains('1EX')) {
          trackKey = '1bac_exp';
        } else if (cls.contains('1BACSM') || cls.contains('1SM')) {
          trackKey = '1bac_math';
        } else if (cls.contains('1BACSH') || cls.contains('1L')) {
          trackKey = '1bac_lit';
        } else if (cls.contains('2BACSP') || cls.contains('2PC')) {
          trackKey = '2bac_pc';
        } else if (cls.contains('2BACSM') || cls.contains('2SM')) {
          trackKey = '2bac_sma';
        } else if (cls.contains('2BACSH') && !cls.contains('2BACSHF')) {
          trackKey = '2bac_lit_hum';
        } else if (cls.contains('2BACL') || cls.contains('2L') || cls.contains('2BACSHF')) {
          trackKey = '2bac_lit';
        }

        if (trackKey.isNotEmpty) {
          trackCounts[trackKey] = (trackCounts[trackKey] ?? 0) + 1;
        }
      }

      // تحديث حالة الأزرار
      trackCounts.forEach((key, trackCount) {
        _notesTracksStatus[key] = '✅ تم الاستيراد ($trackCount سجل)';
      });
    }

    setState(() {
      if (globalStudentsData.isNotEmpty) {
        _eleveStatus = '✅ التلاميذ (${globalStudentsData.length})';
      }
      if (globalTuteursDb.isNotEmpty) {
        _tuteurStatus = '✅ الأولياء (${globalTuteursDb.length})';
      }
      if (globalProfsRows.isNotEmpty) {
        _profStatus = '✅ ملف الأطر (${globalProfsRows.length})';
      }
      if (globalTimetableRows.isNotEmpty) {
        _timetableStatus = '✅ استعمال الزمن (${globalTimetableRows.length})';
      }

      // 🟢 إضافة: إرجاع علامة الصح إذا كانوا الأقنان موجودين
      if (codeEleveCount > 0) {
        _codeEleveStatus = '✅ تم الاستيراد ($codeEleveCount تلميذ)';
      }
      if (codeWalyeCount > 0) {
        _codeWalyeStatus = '✅ تم الاستيراد ($codeWalyeCount ولي أمر)';
      }
    });
  }

  void _importTeachersFile() {
    if (globalTimetableRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ يجب إدخال ملف استعمال الزمن أولاً لاستخراج الأسماء والمواد!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    Map<String, String> extractedTeachers = {};
    for (var row in globalTimetableRows) {
      String teacher = (row['teacher'] ?? row['Teachers'] ?? row['اسم الاستاذ'] ?? '').toString().trim();
      String subject = (row['subject'] ?? row['Subject'] ?? row['المادة المدرسة'] ?? '').toString().trim();

      if (teacher.isNotEmpty && teacher != 'null' && !extractedTeachers.containsKey(teacher)) {
        extractedTeachers[teacher] = subject.isNotEmpty ? subject : 'غير محدد';
      }
    }

    if (extractedTeachers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ لم يتم العثور على أي أساتذة في ملف استعمال الزمن الحالي.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    _showTeachersPhoneInputDialog(extractedTeachers);
  }

  void _showTeachersPhoneInputDialog(Map<String, String> teachersMap) {
    Map<String, TextEditingController> phoneControllers = {};
    final TextEditingController searchController = TextEditingController();
    List<String> filteredTeachersKeys = teachersMap.keys.toList();

    teachersMap.forEach((teacher, subject) {
      String existingPhone = '';
      var existingProf = globalProfsRows.firstWhere(
            (p) => (p['اسم الاستاذ'] ?? p['name'] ?? '').toString().trim() == teacher,
        orElse: () => {},
      );
      if (existingProf.isNotEmpty) {
        existingPhone = existingProf['رقم الهاتف'] ?? existingProf['phone'] ?? '';
      }
      phoneControllers[teacher] = TextEditingController(text: existingPhone);
    });

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF1F2937),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('📋 جدول أرقام هاتف الأساتذة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
                        Text('(${teachersMap.length} أستاذ)', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 1. خانة البحث
                    TextField(
                      controller: searchController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: '🔍 ابحث باسم الأستاذ أو المادة...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 18),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      onChanged: (query) {
                        setStateDialog(() {
                          String q = query.trim().toLowerCase();
                          if (q.isEmpty) {
                            filteredTeachersKeys = teachersMap.keys.toList();
                          } else {
                            filteredTeachersKeys = teachersMap.keys.where((teacher) {
                              String name = teacher.toLowerCase();
                              String subject = (teachersMap[teacher] ?? '').toLowerCase();
                              return name.contains(q) || subject.contains(q);
                            }).toList();
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),

                    // 2. زري التصدير والاستيراد من الإكسل
                    Row(
                      children: [
                        // زر تصدير القالب الفارغ
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              var excel = Excel.createExcel();
                              var sheet = excel['Sheet1'];
                              excel.setDefaultSheet('Sheet1');

                              // رؤوس الأعمدة
                              sheet.cell(CellIndex.indexByString("A1")).value = TextCellValue("اسم الاستاذ");
                              sheet.cell(CellIndex.indexByString("B1")).value = TextCellValue("المادة المدرسة");
                              sheet.cell(CellIndex.indexByString("C1")).value = TextCellValue("رقم الهاتف");

                              sheet.cell(CellIndex.indexByString("F1")).value = TextCellValue("المهمة");
                              sheet.cell(CellIndex.indexByString("G1")).value = TextCellValue("رقم الهاتف");

                              // ملء بيانات الأساتذة
                              int rowIndex = 2;
                              teachersMap.forEach((teacher, subject) {
                                sheet.cell(CellIndex.indexByString("A$rowIndex")).value = TextCellValue(teacher);
                                sheet.cell(CellIndex.indexByString("B$rowIndex")).value = TextCellValue(subject);
                                rowIndex++;
                              });

                              // ملء مهام الإدارة الثابتة
                              List<String> admins = ['المدير', 'الناظر', 'الحارس العام 1', 'الحارس العام 2', 'مساعد الحارس العام 1', 'مساعد الحارس العام 2', 'المقتصد', 'الكاتب', 'محضر المختبر', 'الأمن الداخلي 1', 'الأمن الداخلي 2'];
                              int adminRow = 2;
                              for (var admin in admins) {
                                sheet.cell(CellIndex.indexByString("F$adminRow")).value = TextCellValue(admin);
                                adminRow++;
                              }

                              var fileBytes = excel.save();
                              if (fileBytes != null) {
                                try {
                                  // الحفظ في مسار التنزيلات (Downloads)
                                  String path = Platform.isWindows ? 'C:\\Users\\Public\\Downloads\\liste_cadres.xlsx' : 'liste_cadres.xlsx';
                                  File(path)
                                    ..createSync(recursive: true)
                                    ..writeAsBytesSync(fileBytes);

                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم تصدير الملف بنجاح: $path'), backgroundColor: Colors.green));
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('❌ خطأ في الحفظ، تأكد من الصلاحيات'), backgroundColor: Colors.red));
                                  }
                                }
                              }
                            },
                            icon: const Icon(Icons.download, size: 14, color: Colors.white),
                            label: const Text('تصدير القالب', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFD97706),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),

                        // زر استيراد الملف بعد الملء
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final dynamic fileResult = await _pickFile();
                              if (fileResult == null) return;

                              try {
                                Uint8List bytes = await fileResult.readAsBytes();
                                var excel = Excel.decodeBytes(bytes);
                                int matchedCount = 0;

                                for (var table in excel.tables.keys) {
                                  var sheet = excel.tables[table];
                                  if (sheet == null) continue;

                                  for (int i = 0; i < sheet.rows.length; i++) {
                                    var row = sheet.rows[i];
                                    if (row.length < 2) continue;

                                    String excelTeacher = row[0]?.value?.toString().trim() ?? '';
                                    String excelPhone = '';

                                    for (int c = 1; c < row.length; c++) {
                                      String val = row[c]?.value?.toString().trim() ?? '';
                                      if (val.startsWith('0') || (val.length >= 9 && double.tryParse(val) != null)) {
                                        excelPhone = val;
                                        if (excelPhone.endsWith('.0')) {
                                          excelPhone = excelPhone.substring(0, excelPhone.length - 2);
                                        }
                                        break;
                                      }
                                    }

                                    if (excelTeacher.isNotEmpty && phoneControllers.containsKey(excelTeacher) && excelPhone.isNotEmpty) {
                                      phoneControllers[excelTeacher]!.text = excelPhone;
                                      matchedCount++;
                                    }
                                  }
                                }
                                setStateDialog(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم مطابقة واستيراد $matchedCount رقم هاتف بنجاح!'), backgroundColor: Colors.green));
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('❌ خطأ في قراءة ملف إكسل'), backgroundColor: Colors.red));
                                }
                              }
                            },
                            icon: const Icon(Icons.file_upload, size: 14, color: Colors.white),
                            label: const Text('استيراد الأرقام', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                content: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.8,
                  height: MediaQuery.of(context).size.height * 0.6,
                  child: ListView.builder(
                    itemCount: filteredTeachersKeys.length,
                    itemBuilder: (context, index) {
                      String teacherName = filteredTeachersKeys[index];
                      String subjectName = teachersMap[teacherName]!;

                      return Card(
                        color: const Color(0xFF374151),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: Text(teacherName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(subjectName, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                              ),
                              Expanded(
                                flex: 4,
                                child: TextField(
                                  controller: phoneControllers[teacherName],
                                  keyboardType: TextInputType.phone,
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                  decoration: InputDecoration(
                                    hintText: 'أدخل رقم الهاتف...',
                                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 10),
                                    filled: true,
                                    fillColor: const Color(0xFF111827),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                  ),
                                  onTap: () {
                                    if (phoneControllers[teacherName]!.text == 'غير متوفر') {
                                      phoneControllers[teacherName]!.clear();
                                    }
                                  },
                                  onEditingComplete: () {
                                    if (phoneControllers[teacherName]!.text.trim().isEmpty) {
                                      phoneControllers[teacherName]!.text = 'غير متوفر';
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () async {
                      // 🟢 1. اجتثاث القائمة القديمة للأساتذة بالكامل
                      globalProfsRows.clear();
                      phoneControllers.forEach((teacher, controller) {
                        globalProfsRows.add({
                          'اسم الاستاذ': teacher,
                          'المادة المدرسة': teachersMap[teacher],
                          'رقم الهاتف': controller.text.trim().isNotEmpty ? controller.text.trim() : 'غير متوفر',
                        });
                      });

                      // 🟢 2. الحفظ المحلي والسحابي المباشر فـ Firestore
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('saved_teachers_data', jsonEncode(globalProfsRows));

                      if (_schoolCode.isNotEmpty) {
                        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
                          'teachers_db': globalProfsRows,
                          'updated_at': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true));
                      }

                      setState(() {
                        _profStatus = '✅ الأساتذة (${globalProfsRows.length})';
                      });
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('✅ تم استبدال وتحديث أرقام الأساتذة محلياً وسحابياً!'), backgroundColor: Colors.green),
                      );
                    },
                    icon: const Icon(Icons.save, size: 16, color: Colors.white),
                    label: const Text('حفظ وإغلاق', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }


  Future<void> _importEmploiDuTempsFile(XFile file) async {
    try {
      // 💡 التعديل هنا: قراءة الملف كـ Bytes من كائن file بدلاً من pickedFile.bytes
      final fileBytes = await file.readAsBytes();

      // تم تغيير الشرط لأن readAsBytes ترجع بيانات غير فارغة إذا كان الملف موجوداً
      if (fileBytes.isEmpty) {
        debugPrint("لا يمكن قراءة الملف أو أن الملف فارغ");
        return;
      }

      String csvString = utf8.decode(fileBytes);
      if (csvString.startsWith('\ufeff')) {
        csvString = csvString.substring(1);
      }

      List<List<dynamic>> rows = const CsvToListConverter(
        fieldDelimiter: ',',
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(csvString);

      if (rows.isEmpty) return;

      List headers = rows[0].map((e) => e.toString().trim()).toList();

      int subjectIndex = headers.indexOf('Subject');
      int teacherIndex = headers.indexOf('Teachers');
      int classIndex = headers.indexOf('Students Sets');
      int dayIndex = headers.indexOf('Day');
      int hourIndex = headers.indexOf('Hour');
      int roomIndex = headers.indexOf('Room');

      if (subjectIndex == -1 || teacherIndex == -1 || classIndex == -1) return;

      var parsedTimetable = [];

      for (int i = 1; i < rows.length; i++) {
        var row = rows[i];
        if (row.length <= teacherIndex) continue;

        String teacherName = row[teacherIndex].toString().trim();
        String subject = row[subjectIndex].toString().trim();
        String className = row[classIndex].toString().trim();
        String day = dayIndex != -1 ? row[dayIndex].toString().trim() : '';
        String hour = hourIndex != -1 ? row[hourIndex].toString().trim() : '';
        String room = roomIndex != -1 ? row[roomIndex].toString().trim() : '';

        if (teacherName.isEmpty) continue;

        parsedTimetable.add({
          'teacher': teacherName,
          'subject': subject,
          'class': className,
          'day': day,
          'hour': hour,
          'room': room,
        });
      }

      // 🟢 1. اجتثاث ومسح الكلي لاستعمال الزمن القديم من الذاكرة
      globalTimetableRows.clear();
      globalTimetableRows = List.from(parsedTimetable);

      // 🟢 2. التخزين المحلي وفي Firestore سحابياً في نفس الوقت
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_timetable_data', jsonEncode(globalTimetableRows));

      if (_schoolCode.isNotEmpty) {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'timetable_db': globalTimetableRows,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم استبدال وتحديث استعمال الزمن محلياً وسحابياً (${globalTimetableRows.length} حصة)'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
        setState(() {
          _timetableStatus = '✅ استعمال الزمن (${globalTimetableRows.length})';
        });
      }
    } catch (e) {
      debugPrint("خطأ: $e");
    }
  }

  Future<void> _importNotesFile(XFile file, {String? trackKey}) async {
    try {
      setState(() => _isLoading = true);

      Uint8List bytes = await file.readAsBytes();
      String content;

      try {
        content = utf8.decode(bytes, allowMalformed: true);
      } catch (e) {
        content = latin1.decode(bytes);
      }

      if (content.startsWith('\ufeff')) {
        content = content.substring(1);
      }

      String delimiter = content.contains(';') ? ';' : ',';
      List<List<dynamic>> rows = CsvToListConverter(
        fieldDelimiter: delimiter,
        shouldParseNumbers: false,
      ).convert(content);

      if (rows.isEmpty) {
        setState(() => _isLoading = false);
        return;
      }

      List<dynamic> parsedNotes = [];
      int matchCount = 0;
      String currentClass = '';
      Map<int, String> subjectColumns = {}; // خريطة: مؤشر العمود -> اسم المادة
      int classColumnIndex = -1; // مؤشر عمود القسم إذا كان موجوداً داخل الجدول

      // قائمة التسميات والأعمدة غير المعنية بالنقط المستثناة ديناميكياً
      final List<String> ignoredHeaders = [
        'source.name', 'ر.ت', 'رقم التلميذ', 'رمز مسار', 'اسم التلميذ',
        'النسب', 'الاسم', 'المواظبة', 'السلوك', 'المعدل', 'النتيجة',
        'الرتبة', 'ملاحظات', 'الرقم', 'id', 'cne', 'code', 'القسم', 'classe',
        'تاريخ', 'date', 'عدد التلاميذ', 'الرقم الوطني', 'رقم مسار',
        'الاسم والنسب', 'الاسم والنسبة', 'nom', 'prenom', 'tuteur'
      ];

      for (int i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.isEmpty) continue;

        // 🟢 1. التقاط اسم القسم بدقة من ملف مسار الأصلي (البحث عن "القسم" أو "Classe" فقط واستبعاد كلمة "مستوى")
        for (int j = 0; j < row.length; j++) {
          String cell = row[j].toString().replaceAll('"', '').replaceAll("'", '').trim();
          String cellLower = cell.toLowerCase();

          if (cellLower.contains('القسم') || cellLower.contains('classe')) {
            String cleanCell = cell.replaceAll(RegExp(r'(القسم|Classe|:|=|\|)', caseSensitive: false), '').trim();
            if (cleanCell.isNotEmpty && !cleanCell.contains('عدد') && !cleanCell.contains('تلميذ') && !cleanCell.contains('مستوى') && !cleanCell.contains('المستوى')) {
              currentClass = cleanCell;
              break;
            }
            for (int k = j + 1; k < row.length && k <= j + 3; k++) {
              String nextVal = row[k].toString().replaceAll('"', '').replaceAll("'", '').replaceAll(':', '').trim();
              if (nextVal.isNotEmpty && !nextVal.toLowerCase().contains('القسم') && !nextVal.toLowerCase().contains('عدد') && !nextVal.toLowerCase().contains('مستوى') && !nextVal.toLowerCase().contains('المستوى')) {
                currentClass = nextVal;
                break;
              }
            }
            if (currentClass.isNotEmpty) break;
          }
        }

        // 🟢 2. الكشف عن سطر العناوين وتحديد أعمدة المواد وعمود القسم الديناميكي
        bool isHeaderRow = row.any((c) {
          String cell = c.toString().trim().toLowerCase();
          return cell.contains('رقم التلميذ') ||
              cell.contains('اسم التلميذ') ||
              cell.contains('رمز مسار') ||
              cell == 'ر.ت' ||
              cell == 'cne' ||
              cell == 'code';
        });

        if (isHeaderRow) {
          subjectColumns.clear();
          for (int colIdx = 0; colIdx < row.length; colIdx++) {
            String colHeader = row[colIdx].toString().replaceAll('"', '').replaceAll("'", '').trim();
            String lowerHeader = colHeader.toLowerCase();

            if (lowerHeader == 'القسم' || lowerHeader == 'classe') {
              classColumnIndex = colIdx;
              continue;
            }

            // أي عمود ليس ضمن القائمة المستثناة يُعتبر مادة دراسية مهما كان موقعه
            bool isIgnored = ignoredHeaders.any((ignored) => lowerHeader == ignored || lowerHeader.contains(ignored));
            if (colHeader.isNotEmpty && !isIgnored) {
              subjectColumns[colIdx] = colHeader;
            }
          }
          continue;
        }

        // 🟢 3. التقاط كود مسار التلميذ (حرف + 8 إلى 10 أرقام) من أي خلية بالسطر
        String code = '';
        for (var cell in row) {
          String cellStr = cell.toString().replaceAll('"', '').replaceAll("'", '').trim();
          if (cellStr.length >= 8 && RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(cellStr)) {
            code = cellStr;
            break;
          }
        }

        // 🟢 4. استنتاج القسم: إما من عمود القسم المحدد، أو من السطر العلوي، أو بالربط مع قاعدة بيانات التلاميذ
        String studentClass = currentClass;
        if (classColumnIndex != -1 && classColumnIndex < row.length) {
          String cellClass = row[classColumnIndex].toString().replaceAll('"', '').replaceAll("'", '').trim();
          if (cellClass.isNotEmpty && cellClass != 'القسم' && cellClass != 'Classe') {
            studentClass = cellClass;
          }
        }

        if ((studentClass.isEmpty || studentClass == 'غير محدد') && code.isNotEmpty && globalStudentsData.isNotEmpty) {
          var st = globalStudentsData.firstWhere(
                (s) => (s['code'] ?? '').toString().trim() == code,
            orElse: () => {},
          );
          if (st.isNotEmpty) {
            studentClass = (st['class'] ?? '').toString().trim();
          }
        }

        // 🟢 5. استخراج النقط من جميع أعمدة المواد المحددة ديناميكياً
        if (code.isNotEmpty && studentClass.isNotEmpty && subjectColumns.isNotEmpty) {
          subjectColumns.forEach((colIdx, subjName) {
            if (colIdx < row.length) {
              String cellVal = row[colIdx].toString().replaceAll('"', '').replaceAll("'", '').trim();
              String cleanVal = cellVal.replaceAll(',', '.');
              double? valNum = double.tryParse(cleanVal);

              if (valNum != null && valNum >= 0 && valNum <= 20) {
                parsedNotes.add({
                  'code': code,
                  'class': studentClass,
                  'subject': subjName,
                  'note': cellVal,
                  'imported_at': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                });
                matchCount++;
              }
            }
          });
        }
      }

      // 🟢 دمج النقط الجديدة مع الحفاظ على النقط السابقة ومنع التكرار
      for (var newNote in parsedNotes) {
        globalNotesRows.removeWhere((oldNote) =>
        (oldNote['code'] ?? '').toString() == (newNote['code'] ?? '').toString() &&
            (oldNote['subject'] ?? '').toString() == (newNote['subject'] ?? '').toString()
        );
        globalNotesRows.add(newNote);
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString('saved_notes_data_$storageKey', jsonEncode(globalNotesRows));

      try {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'notes_db': globalNotesRows,
        }, SetOptions(merge: true));
      } catch (_) {}

      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _notesStatus = '✅ تم استيراد النقط (الإجمالي: ${globalNotesRows.length})';
          if (trackKey != null) {
            _notesTracksStatus[trackKey] = '✅ تم الاستيراد ($matchCount سجل)';
          }
        } else {
          _notesStatus = '⚠️ لم يتم العثور على نقط صالحة';
          if (trackKey != null) {
            _notesTracksStatus[trackKey] = '⚠️ لا توجد نقط صالحة';
          }
        }
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم استيراد نقط المراقبة المستمرة بنجاح ($matchCount سجل)'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ خطأ في قراءة ملف CSV الخاص بالنقط'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showNotesImportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.assignment, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('استيراد نقط الفروض حسب المستوى والمسلك',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 480,
                child: ListView(
                  children: [
                    _buildNotesCategoryGroup(
                      title: '➕ ملف نقط الجذع المشترك',
                      color: const Color(0xFF38BDF8),
                      items: [
                        _buildTrackTile('ملف نقط الجذع المشترك العلمي', 'tc_sci', setDialogState),
                        _buildTrackTile('ملف نقط الجذع المشترك الآداب والعلوم الإنسانية', 'tc_lit', setDialogState),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildNotesCategoryGroup(
                      title: '➕ ملف نقط الأولى باكالوريا',
                      color: const Color(0xFFF59E0B),
                      items: [
                        _buildTrackTile('ملف نقط الأولى باكالوريا علوم تجريبية', '1bac_exp', setDialogState),
                        _buildTrackTile('ملف نقط الأولى باكالوريا علوم رياضية', '1bac_math', setDialogState),
                        _buildTrackTile('ملف نقط الأولى باكالوريا آداب وعلوم إنسانية', '1bac_lit', setDialogState),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildNotesCategoryGroup(
                      title: '➕ ملف نقط الثانية باكالوريا',
                      color: const Color(0xFF10B981),
                      items: [
                        _buildTrackTile('ملف نقط الثانية باكالوريا علوم فيزيائية', '2bac_pc', setDialogState),
                        _buildTrackTile('ملف نقط الثانية باكالوريا علوم رياضية أ', '2bac_sma', setDialogState),
                        _buildTrackTile('ملف نقط الثانية باكالوريا آداب وعلوم إنسانية', '2bac_lit_hum', setDialogState),
                        _buildTrackTile('ملف نقط الثانية باكالوريا آداب', '2bac_lit', setDialogState),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildNotesCategoryGroup({required String title, required Color color, required List<Widget> items}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)), // تم استبدال withOpacity بـ withValues
      ),
      child: ExpansionTile(
        initiallyExpanded: true,
        iconColor: color,
        collapsedIconColor: color,
        title: Text(title, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)),
        children: items,
      ),
    );
  }

  Widget _buildTrackTile(String label, String trackKey, StateSetter setDialogState) {
    String status = _notesTracksStatus[trackKey] ?? 'لم يتم الاستيراد بعد';
    bool isDone = status.contains('✅');

    return ListTile(
      dense: true,
      title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
      subtitle: Text(status, style: TextStyle(color: isDone ? const Color(0xFF34D399) : Colors.grey, fontSize: 10)),
      trailing: ElevatedButton.icon(
        onPressed: () async {
          const XTypeGroup csvGroup = XTypeGroup(
            label: 'CSV Files',
            extensions: <String>['csv'],
            mimeTypes: <String>[
              'text/csv',
              'text/comma-separated-values',
              'application/csv',
              'text/plain'
            ],
          );
          final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[csvGroup]);
          if (file != null) {
            await _importNotesFile(file, trackKey: trackKey);
            setDialogState(() {});
          }
        },
        icon: const Icon(Icons.file_upload, size: 12, color: Colors.white),
        label: const Text('استيراد', style: TextStyle(color: Colors.white, fontSize: 10)),
        style: ElevatedButton.styleFrom(
          backgroundColor: isDone ? const Color(0xFF059669) : const Color(0xFF2563EB),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          minimumSize: const Size(0, 26),
        ),
      ),
    );
  }

  Widget _buildActionCard({required String title, required String subtitle, required IconData icon, required Color color, required VoidCallback onTap}) {
    return Card(
      color: const Color(0xFF1F2937),
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.2), child: Icon(icon, color: color)),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.white54),
        onTap: onTap,
      ),
    );
  }

  Future<void> _importMultipleTuteurFiles() async {
    try {
      final dynamic fileResult = await _pickFile();
      if (fileResult == null) return;

      // ✅ هاهو السطر اللي تبدل
      Uint8List bytes = await fileResult.readAsBytes();

      setState(() {
        _isLoading = true;
        _tuteurStatus = '⏳ جاري القراءة...'; // (أو _eleveStatus على حساب الدالة)
      });

      int totalCount = 0;
      String content = utf8.decode(bytes, allowMalformed: true);
      List<String> lines = content.split(RegExp(r'\r\n|\n|\r'));

      Map<String, Map<String, String>> tempTuteurDb = {};

      for (var line in lines) {
        try {
          if (line.trim().isEmpty) continue;
          List<String> row = line.split(line.contains(';') ? ';' : ',');
          if (row.length < 15) continue;
          List<String> r = row.map((v) => v.trim().replaceAll('"', '').replaceAll("'", '')).toList();

          String studentCode = '';
          for (var val in r) {
            if (val.length >= 8 && RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(val)) {
              studentCode = val;
              break;
            }
          }
          if (studentCode.isEmpty) continue;

          String tuteurFirst = r.length > 8 ? r[8] : '';
          String tuteurLast = r.length > 9 ? r[9] : '';
          String tuteurName = "$tuteurFirst $tuteurLast".trim();
          if (tuteurName.isEmpty) tuteurName = 'غير متوفر';

          String profession = r.length > 12 && r[12].isNotEmpty ? r[12] : 'غير متوفر';
          String tuteurPhone = r.length > 13 && r[13].startsWith('0') ? r[13] : 'غير متوفر';
          String address = r.length > 14 && r[14].isNotEmpty ? r[14] : 'غير متوفر';
          String dadFirst = r.length > 16 && r[16].isNotEmpty ? r[16] : '';
          String dadLast = r.length > 17 && r[17].isNotEmpty ? r[17] : '';
          String fatherName = "$dadFirst $dadLast".trim();
          if (fatherName.isEmpty) fatherName = 'غير متوفر';
          String fatherPhone = r.length > 21 && r[21].startsWith('0') ? r[21] : 'غير متوفر';
          String momFirst = r.length > 24 && r[24].isNotEmpty ? r[24] : '';
          String momLast = r.length > 25 && r[25].isNotEmpty ? r[25] : '';
          String motherName = "$momFirst $momLast".trim();
          if (motherName.isEmpty) motherName = 'غير متوفر';
          String motherPhone = (r.length > 29 && r[29].startsWith('0')) ? r[29] : 'غير متوفر';

          tempTuteurDb[studentCode] = {
            'tuteur_name': tuteurName,
            'tuteur_phone': tuteurPhone,
            'father_name': fatherName,
            'father_phone': fatherPhone,
            'mother_name': motherName,
            'mother_phone': motherPhone,
            'profession': profession,
            'address': address,
          };
          totalCount++;
        } catch (_) {}
      }

      // 🟢 1. مسح قاعدة الأولياء القديمة كلياً واجتثاثها
      globalTuteursDb.clear();
      globalTuteursDb = Map.from(tempTuteurDb);

      // 🟢 2. تحيين بيانات الأرقام في القائمة الرئيسية للتلاميذ
      for (var i = 0; i < globalStudentsData.length; i++) {
        String code = globalStudentsData[i]['code'];
        var info = globalTuteursDb[code] ?? {};
        globalStudentsData[i]['tuteur_name'] = info['tuteur_name'] ?? 'غير متوفر';
        globalStudentsData[i]['tuteur_phone'] = info['tuteur_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['father_name'] = info['father_name'] ?? 'غير متوفر';
        globalStudentsData[i]['father_phone'] = info['father_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['mother_name'] = info['mother_name'] ?? 'غير متوفر';
        globalStudentsData[i]['mother_phone'] = info['mother_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['profession'] = info['profession'] ?? 'غير متوفر';
        globalStudentsData[i]['address'] = info['address'] ?? 'غير متوفر';
      }

      // 🟢 3. الحفظ المباشر محلياً وسحابياً فـ Firestore
      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
      await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));

      if (_schoolCode.isNotEmpty) {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'tuteurs_db': globalTuteursDb,
          'students_db': globalStudentsData,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      setState(() {
        _tuteurStatus = '✅ الأولياء ($totalCount)';
        _isLoading = false;
      });

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد ملف الأولياء بنجاح ($totalCount سجل)')));
    } catch (e) {
      setState(() {
        _isLoading = false;
        _tuteurStatus = '❌ خطأ';
      });
    }
  }

  Future<void> _importEleveFile() async {
    try {
      final dynamic fileResult = await _pickFile();
      if (fileResult == null) return;

      Uint8List bytes = await fileResult.readAsBytes();

      setState(() {
        _isLoading = true;
        _eleveStatus = '⏳ جاري القراءة...';
      });

      List loadedData = [];
      String extractedSchoolName = 'مؤسسة تعليمية';
      String extractedRegion = '';

      var excel = Excel.decodeBytes(bytes);

      for (var sheetName in excel.tables.keys) {
        if (sheetName.toLowerCase().contains('tuteur') || ['Mère', 'Elève', 'data'].contains(sheetName)) continue;
        var sheet = excel.tables[sheetName];
        if (sheet == null) continue;

        for (var row in sheet.rows) {
          try {
            if (row.isEmpty) continue;

            for (int c = 0; c < row.length; c++) {
              var cell = row[c];
              if (cell != null && cell.value != null) {
                String val = cell.value.toString().trim();

                if (val.contains('المؤسسة:')) {
                  if (c + 1 < row.length && row[c + 1] != null && row[c + 1]?.value != null) {
                    String sName = row[c + 1]!.value.toString().trim();
                    if (sName.isNotEmpty) extractedSchoolName = sName;
                  }
                } else if ((val.contains('الثانوية') || val.contains('الإعدادية') || val.contains('مدرسة') || val.contains('مجموعة مدارس')) && !val.contains('المؤسسة:')) {
                  extractedSchoolName = val.replaceAll('مؤسسة', '').replaceAll(':', '').trim();
                }

                if (val.contains('المديرية الإقليمية') || val.contains('إقليم:')) {
                  if (c + 1 < row.length && row[c + 1] != null && row[c + 1]?.value != null) {
                    String rInfo = row[c + 1]!.value.toString().trim();
                    if (rInfo.isNotEmpty) extractedRegion = rInfo;
                  } else if (val.contains('إقليم:')) {
                    extractedRegion = val;
                  }
                }
              }
            }

            if (row.length > 2) {
              String getVal(int index) => (index < row.length && row[index] != null && row[index]?.value != null) ? row[index]!.value.toString().trim() : '';
              String code = getVal(1);
              String col2 = getVal(2);
              String col3 = getVal(3);

              if (code.isEmpty || code.length < 5 || !RegExp(r'^[A-Za-z]').hasMatch(code)) {
                for (var cell in row) {
                  String val = (cell != null && cell.value != null) ? cell.value.toString().trim() : '';
                  if (val.length >= 6 && RegExp(r'[A-Za-z]').hasMatch(val) && RegExp(r'\d').hasMatch(val)) {
                    code = val;
                    break;
                  }
                }
              }

              if (code.isEmpty || col2.isEmpty || col3.isEmpty) continue;
              if (col3.contains('الإسم') || col2.contains('النسب') || col3.contains('النوع')) continue;

              String fullName = "$col3 $col2".trim();
              var info = globalTuteursDb[code] ?? {};

              String gender = (row.length > 4 && row[4] != null) ? row[4]!.value.toString().trim() : 'ذكر'; // افترضنا أن النوع في العمود 4

              loadedData.add({
                'name': fullName,
                'surname': col2,
                'firstname': col3,
                'gender': gender, // 👈 إضافة خانة الجنس
                'massar_pass_tuteur': info['massar_pass_tuteur'] ?? 'XXXXX', // 👈 القن السري الولي
                'massar_pass_eleve': info['massar_pass_eleve'] ?? 'XXXXX',   // 👈 القن السري التلميذ
                'class': sheetName,
                'code': code,
                'tuteur_name': info['tuteur_name'] ?? 'غير متوفر',
                'tuteur_phone': info['tuteur_phone'] ?? 'غير متوفر',
                'father_name': info['father_name'] ?? 'غير متوفر',
                'father_phone': info['father_phone'] ?? 'غير متوفر',
                'mother_name': info['mother_name'] ?? 'غير متوفر',
                'mother_phone': info['mother_phone'] ?? 'غير متوفر',
                'profession': info['profession'] ?? 'غير متوفر',
                'address': info['address'] ?? 'غير متوفر',
              });
            }
          } catch (_) {}
        }
      }

      // 🟢 1. مسح واجتثاث لائحة التلاميذ القديمة كلياً
      globalStudentsData.clear();
      globalStudentsData = List.from(loadedData);
      _schoolName = extractedSchoolName;
      _regionInfo = extractedRegion;

      // 🟢 2. التخزين الموحد الفوري (محلي + سحابي)
      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';

      await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));
      await prefs.setString('saved_school_name_$storageKey', _schoolName);
      await prefs.setString('saved_region_info_$storageKey', _regionInfo);
      await prefs.setString('saved_school_name', _schoolName);
      await prefs.setString('saved_region_info', _regionInfo);

      if (_schoolCode.isNotEmpty) {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'school_name': _schoolName,
          'region': _regionInfo,
          'students_db': globalStudentsData,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      setState(() {
        _isLoading = false;
        _eleveStatus = '✅ التلاميذ (${loadedData.length})';
      });

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد ملف التلاميذ بنجاح (${loadedData.length} تلميذ)')));
    } catch (e) {
      setState(() {
        _isLoading = false;
        _eleveStatus = '❌ خطأ في القراءة';
      });
    }
  }

  Future<void> _clearData() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();

      globalStudentsData.clear();
      globalTuteursDb.clear();
      globalProfsRows.clear();
      globalTimetableRows.clear();

      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.remove('saved_students_db_$storageKey');
      await prefs.remove('saved_tuteurs_db_$storageKey');
      await prefs.remove('saved_teachers_data');
      await prefs.remove('saved_timetable_data');
      await prefs.remove('saved_student_logs_$storageKey');
      await prefs.remove('saved_students_db');
      await prefs.remove('saved_tuteurs_db');
      await prefs.remove('saved_school_name');
      await prefs.remove('saved_region_info');
      await prefs.remove('saved_school_name_$storageKey');
      await prefs.remove('saved_region_info_$storageKey');

      try {
        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
          'school_name': 'مؤسسة تعليمية',
          'region': '',
          'students_db': [],
          'tuteurs_db': {},
          'teachers_db': [],
          'timetable_db': [],
          'student_logs': {},
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: false));
      } catch (_) {}

      setState(() {
        _schoolName = 'مؤسسة تعليمية';
        _regionInfo = '';
        _eleveStatus = 'ملف التلاميذ';
        _tuteurStatus = 'ملف الأولياء';
        _profStatus = 'ملف الأطر';
        _timetableStatus = 'استعمال الزمن';
        _isLoading = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('🗑️ تم مسح جميع البيانات محلياً وسحابياً بنجاح!'), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('مركز الاستيراد والبيانات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          elevation: 0,
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF1E1B4B), Color(0xFF111827)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
          ),
          child: ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              ElevatedButton.icon(
                onPressed: _confirmAndClearData,
                icon: const Icon(Icons.delete_forever, color: Colors.white),
                label: const Text('مسح جميع بيانات المؤسسة (إعادة ضبط)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
              const SizedBox(height: 24),
              const Text('البيانات الأساسية (التلاميذ والأولياء)', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 10),

              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(color: const Color(0xFF1F2937), borderRadius: BorderRadius.circular(10)),
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8)))
                    : Row(
                  children: [
                    // 🟢 الزر الأصفر الخاص بإدارة واستيراد/تعديل الأولياء
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: ElevatedButton.icon(
                          onPressed: _showTuteursOptionsDialog, // 👈 استدعاء مباشر بدون أقواس زايدة
                          icon: const Icon(Icons.upload_file, color: Colors.black, size: 18),
                          label: Text(
                            _tuteurStatus,
                            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFDE047),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: ElevatedButton(
                          onPressed: _confirmAndImportEleveFile,
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), padding: const EdgeInsets.symmetric(vertical: 12)),
                          child: Text(_eleveStatus, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              const Text('استيراد ملفات القن السري (مسار)', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 10),

              _buildActionCard(
                title: 'القن السري للتلاميذ (ملف CSV)',
                subtitle: _codeEleveStatus,
                icon: Icons.key,
                color: Colors.blue,
                onTap: () async {
                  const XTypeGroup csvGroup = XTypeGroup(
                    label: 'CSV Files',
                    extensions: <String>['csv'],
                    mimeTypes: <String>[
                      'text/csv',
                      'text/comma-separated-values',
                      'application/csv',
                      'text/plain'
                    ],
                  );

                  // فتح نافذة اختيار الملف
                  final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[csvGroup]);

                  if (file != null) {
                    // 🟢 هنا صيفطنا الملف (file) للدالة باش ماتبقاش تعاود تحل النافذة بوحدها
                    await _importCodeEleveFile(file);
                  }
                },
              ),
              _buildActionCard(
                title: 'القن السري للأولياء (ملف Excel)',
                subtitle: _codeWalyeStatus,
                icon: Icons.vpn_key,
                color: Colors.indigo,
                onTap: () {
                  _importCodeWalyeFile();
                },
              ),


              const SizedBox(height: 14),
              const Text('استيراد الشؤون التربوية', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 10),

              _buildActionCard(
                title: 'ملف الأطر (أساتذة وإدارة)',
                subtitle: _profStatus,
                icon: Icons.person_add_alt_1,
                color: _profStatus.contains('✅') ? Colors.green : Colors.orange,
                onTap: () {
                  _importTeachersFile(); // 👈 هنا يتم استدعاء الاستيراد
                },
              ),
              _buildActionCard(
                title: 'فروض المراقبة المستمرة (حسب المسالك)',
                subtitle: _notesStatus,
                icon: Icons.assignment_turned_in,
                color: _notesStatus.contains('✅') ? Colors.green : Colors.teal,
                onTap: () {
                  _showNotesImportDialog();
                },
              ),

              _buildActionCard(
                title: 'استعمال الزمن',
                subtitle: _timetableStatus,
                icon: Icons.calendar_month,
                color: _timetableStatus.contains('✅') ? Colors.green : Colors.purple,
                onTap: () async {
                  const XTypeGroup csvGroup = XTypeGroup(
                    label: 'CSV Files',
                    extensions: <String>['csv'],
                    mimeTypes: <String>[
                      'text/csv',
                      'text/comma-separated-values',
                      'application/csv',
                      'text/plain'
                    ],
                  );

                  // فتح نافذة اختيار الملف
                  final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[csvGroup]);

                  if (file != null) {
                    // تنبيه: تأكد أن دالة _importEmploiDuTempsFile تستقبل متغير من نوع XFile وليس PlatformFile
                    await _importEmploiDuTempsFile(file);
                  }
                },
              ),
              _buildActionCard(
                title: 'الغياب الشهري (مسار)',
                subtitle: 'بيانات الغياب لاطلاع ولي الأمر عليها',
                icon: Icons.co_present,
                color: Colors.redAccent,
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⏳ سيتم برمجة استيراد الغياب قريباً')));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TeachersPortalPage extends StatefulWidget {
  const TeachersPortalPage({super.key});

  @override
  State<TeachersPortalPage> createState() => _TeachersPortalPageState();
}

class _TeachersPortalPageState extends State<TeachersPortalPage> with WidgetsBindingObserver {

  Map<String, int> _getTeacherNotesCounts(Map<String, dynamic> teacher) {
    String teacherName = (teacher['name'] ?? teacher['Teachers'] ?? '').toString().trim();
    int entered = 0;
    int notEntered = 0;

    // استخراج جميع الأقسام والمواد التي يدرسها هذا الأستاذ من استعمال الزمن
    List<dynamic> teacherClassesSubjects = [];
    for (var r in globalTimetableRows) {
      String tName = (r['teacher'] ?? r['Teachers'] ?? '').toString().trim();
      if (tName == teacherName) {
        String cls = (r['class'] ?? r['Students Sets'] ?? '').toString().trim();
        String subj = (r['subject'] ?? r['Subject'] ?? '').toString().trim();
        if (cls.isNotEmpty && subj.isNotEmpty) {
          bool exists = teacherClassesSubjects.any((item) =>
          item['class'] == cls && _areSubjectsMatching(item['subject']!, subj));
          if (!exists) {
            teacherClassesSubjects.add({'class': cls, 'subject': subj});
          }
        }
      }
    }

    // فحص هل تم مسك نقط الفروض لكل قسم ومادة معنية
    for (var item in teacherClassesSubjects) {
      if (_isSubjectNotesEnteredForClass(item['class']!, item['subject']!)) {
        entered++;
      } else {
        notEntered++;
      }
    }

    return {'entered': entered, 'notEntered': notEntered};
  }

  Future<void> _refreshTeachersData({bool showSnackBar = false}) async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = prefs.getString('school_code') ?? 'XYZ';

    // 1. جلب البيانات من السحابة (Firestore)
    try {
      var doc = await FirebaseFirestore.instance.collection('schools').doc(schoolCode).get();
      if (doc.exists && doc.data() != null) {
        var data = doc.data()!;
        if (data['teachers_db'] != null) {
          globalProfsRows = List<dynamic>.from(data['teachers_db']);
        }
        if (data['timetable_db'] != null) {
          globalTimetableRows = List<dynamic>.from(data['timetable_db']);
        }
      }
    } catch (_) {}

    // 2. الاحتياط المحلي في حال عدم وجود إنترنت أو بيانات فارغة
    if (globalProfsRows.isEmpty) {
      String? teachersJson = prefs.getString('saved_teachers_data');
      if (teachersJson != null) {
        try {
          globalProfsRows = jsonDecode(teachersJson);
        } catch (_) {}
      }
    }

    // 3. معالجة البيانات وتحديث الواجهة
    if (mounted) {
      setState(() {
        _allTeachersData = generateTeachersPortalData(globalTimetableRows, globalProfsRows);
        _searchResults = List.from(_allTeachersData);
      });

      if (showSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🔄 تم تحديث القائمة: ${_allTeachersData.length} أستاذ(ة)'),
            backgroundColor: Colors.blue,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }
  Widget _buildTeacherTileItem(Map<String, dynamic> teacher) {
    final bool isSelected = _selectedTeacherCodes.contains(teacher['code']);
    final bool isNotesFilled = _isTeacherNotesFilled(teacher);
    final bool isConcerned = _isTeacherConcernedWithExam1(teacher);
    final bool needsReminder = isConcerned && !isNotesFilled;

    // تحديد لون بطاقة الأستاذ (محدد بالأخضر / محتاج تذكير بالأحمر / عادي)
    final Color cardColor = isSelected
        ? const Color(0xFF15803D)
        : (needsReminder ? const Color(0xFF7F1D1D) : const Color(0xFF374151));

    // جلب أعداد الأقسام/المواد الممسوكة وغير الممسوكة
    var counts = _getTeacherNotesCounts(teacher);
    int enteredCount = counts['entered']!;
    int notEnteredCount = counts['notEntered']!;

    return Card(
      color: cardColor,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Stack(
        children: [
          // حقل معلومات الأستاذ والتفاعل عند الضغط والضغط المطول للنسخ
          ListTile(
            contentPadding: const EdgeInsets.only(right: 12, left: 36, top: 4, bottom: 4),
            title: Text(
              teacher['name'] ?? '',
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${teacher['subject'] ?? ''}',
              style: TextStyle(
                color: isSelected ? Colors.white70 : const Color(0xFF38BDF8),
                fontSize: 10,
              ),
            ),
            onTap: () {
              if (_isSelectionMode) {
                setState(() {
                  if (isSelected) {
                    _selectedTeacherCodes.remove(teacher['code']);
                  } else {
                    _selectedTeacherCodes.add(teacher['code']);
                  }
                });
              } else {
                setState(() {
                  _selectedTeacherDetails = teacher;
                });
              }
            },
            // 🟢 ميزة نسخ رقم الأستاذ فور الضغط المطول على بطاقته
            onLongPress: () {
              String phone = (teacher['رقم الهاتف'] ?? teacher['phone'] ?? teacher['الهاتف'] ?? '').toString();
              if (phone.isNotEmpty && phone != 'غير متوفر' && phone != 'null') {
                Clipboard.setData(ClipboardData(text: phone));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('📋 تم نسخ رقم هاتف الأستاذ بنجاح')),
                );
              }
            },
          ),

          // 🟠 النقطة البرتقالية أعلى اليسار (تم تصغير الحجم لتطابق بوابة أولياء الأمور)
          if (notEnteredCount > 0)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Color(0xFFD97706),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$notEnteredCount',
                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                ),
              ),
            ),

          // 🟢 النقطة الخضراء أسفل اليسار (تم تصغير الحجم لتطابق بوابة أولياء الأمور)
          if (enteredCount > 0)
            Positioned(
              bottom: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$enteredCount',
                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // 🟢 إضافة دالة تحديد المواد المعنية بنجمة
  bool _isSubjectConcerned(String className, String subject) {
    String cls = className.toUpperCase().replaceAll(' ', '').trim();
    String subj = subject.toUpperCase().trim();

    List<String> validSubjects = [];

    if (cls.contains('TCSF')) {
      validSubjects = ['FR', 'PC', 'INFO', 'فرنسية', 'فيزياء', 'إعلاميات'];
    } else if (cls.contains('TCLSHF')) {
      validSubjects = ['FR', 'INFO', 'فرنسية', 'إعلاميات'];
    } else if (cls.contains('1BACSM')) {
      validSubjects = ['EPS', 'MTH', 'MATH', 'تربية بدنية', 'ت بدنية', 'رياضيات'];
    } else if (cls.contains('1BACSEF')) {
      validSubjects = ['FR', 'PC', 'MTH', 'MATH', 'فرنسية', 'فيزياء', 'رياضيات'];
    } else if (cls.contains('1BACSHF')) {
      validSubjects = ['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية'];
    } else if (cls.contains('2BACSPF')) {
      validSubjects = ['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات'];
    } else if (cls.contains('2BACSHF')) {
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACLF')) {
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACSMAF')) {
      validSubjects = ['FR', 'MTH', 'MATH', 'SVT', 'فرنسية', 'رياضيات', 'علوم الحياة'];
    }

    if (validSubjects.isEmpty) return false;
    return validSubjects.any((v) => subj.contains(v) || v.contains(subj));
  }


  bool _isSelectionMode = false;
  List<String> _selectedTeacherCodes = [];
  List<dynamic> _allTeachersData = [];
  List<dynamic> _searchResults = [];
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _selectedTeacherDetails;
  final Map<String, Map<String, dynamic>> _teacherLogs = {};
  bool _showingNoPhoneOnly = false;

  final TextEditingController _bulkCustomMessageController = TextEditingController(
    text: 'السلام عليكم الأستاذ(ة) المحترم(ة)، نرجو تفقد الإدارة لضرورة ملحة. شكراً لتعاونكم.',
  );

  @override
  void initState() {
    super.initState();
    _loadTeachersSchoolInfo();
    _loadNotesDataFromMemory(); // 🟢 تحميل نقط المراقبة المستمرة المخزنة
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshTeachersData(showSnackBar: false);
    });
  }

  // 🟢 دالة استرجاع النقط المخزنة للتعرف على الأساتذة الذين أدخلوا النقط فعلياً
  Future<void> _loadNotesDataFromMemory() async {
    if (globalNotesRows.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      String schoolCode = prefs.getString('school_code') ?? 'XYZ';
      String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
      String storageKey = '${schoolCode}_$adminPhone';
      String? notesJson = prefs.getString('saved_notes_data_$storageKey');
      if (notesJson != null) {
        try {
          setState(() {
            globalNotesRows = jsonDecode(notesJson);
          });
        } catch (_) {}
      }
    }
  }

// 🟢 1. تفعيل الإشعار التلقائي يوم 15 نونبر (الدورة 1) ويوم 15 مارس (الدورة 2)
  bool _isNotesReminderDateActive() {
    DateTime now = DateTime.now();
    bool isSem1 = (now.month == 11 && now.day >= 15) || now.month == 12 || now.month == 1;
    bool isSem2 = (now.month == 3 && now.day >= 15) || now.month == 4 || now.month == 5;
    return isSem1 || isSem2;
  }

  final Set<String> _manualNotesFilledTeachers = {};

  bool _isSubjectNotesEnteredForClass(String className, String subject) {
    if (globalNotesRows.isEmpty) return false;
    String cleanClass = className.trim().toLowerCase();
    int notesCount = 0; // عداد للتأكد من أن المسك حقيقي

    for (var n in globalNotesRows) {
      String noteClass = (n['class'] ?? '').toString().trim().toLowerCase();

      if (noteClass.isEmpty) {
        String code = (n['code'] ?? '').toString().trim();
        if (code.isNotEmpty && globalStudentsData.isNotEmpty) {
          var st = globalStudentsData.firstWhere(
                (s) => (s['code'] ?? '').toString().trim() == code,
            orElse: () => {},
          );
          if (st.isNotEmpty) noteClass = (st['class'] ?? '').toString().trim().toLowerCase();
        }
      }

      String noteSubj = (n['subject'] ?? n['المادة'] ?? '').toString().trim();
      bool classMatch = noteClass == cleanClass || noteClass.contains(cleanClass) || cleanClass.contains(noteClass);

      if (classMatch && _areSubjectsMatching(subject, noteSubj)) {
        notesCount++;
        // يكفي وجود نقطتين لاعتبار المادة ممسوكة (لتفادي الأخطاء الفردية كوجود نقطة واحدة فقط)
        if (notesCount >= 2) return true;
      }
    }
    return false;
  }

// 🟢 2. الربط التلقائي للأساتذة المعنيين بالفرض الأول بمطابقة مواد وأقسام ملف استعمال الزمن
  bool _isTeacherConcernedWithExam1(Map<String, dynamic> teacher) {
    String teacherSubject = (teacher['subject'] ?? teacher['Subject'] ?? '').toString().toUpperCase().trim();
    // إزالة الفراغات من اسم القسم ليطابق 1 BAC SH مع 1BACSH
    String teacherClasses = (teacher['classes'] ?? teacher['Students Sets'] ?? '').toString().toUpperCase().replaceAll(' ', '').trim();
    List<String> firstExamSubjects = [];

    // 1. TCSF (جذع مشترك علمي)
    if (teacherClasses.contains('TCSF') || teacherClasses.contains('TCS') || (teacherClasses.contains('جذع') && teacherClasses.contains('علوم'))) {
      firstExamSubjects.addAll(['PC', 'INFO', 'FR', 'فيزياء', 'إعلاميات', 'فرنسية']);
    }

    // 2. TCLSHF (جذع مشترك آداب وعلوم إنسانية)
    if (teacherClasses.contains('TCLSHF') || teacherClasses.contains('TCL') || teacherClasses.contains('TCA') || (teacherClasses.contains('جذع') && teacherClasses.contains('آداب'))) {
      firstExamSubjects.addAll(['INFO', 'FR', 'إعلاميات', 'فرنسية']);
    }

    // 3. 1BACSEF (أولى باك علوم تجريبية)
    if (teacherClasses.contains('1BACSEF') || teacherClasses.contains('1BACSE') || teacherClasses.contains('1SE') || teacherClasses.contains('1EX')) {
      firstExamSubjects.addAll(['PC', 'FR', 'MTH', 'MATH', 'فيزياء', 'فرنسية', 'رياضيات']);
    }

    // 4. 1BACSMF (أولى باك علوم رياضية)
    if (teacherClasses.contains('1BACSMF') || teacherClasses.contains('1BACSM') || teacherClasses.contains('1SM')) {
      firstExamSubjects.addAll(['EPS', 'MTH', 'MATH', 'تربية بدنية', 'ت بدنية', 'رياضيات']);
    }

    // 5. 1BACSHF (أولى باك آداب وعلوم إنسانية)
    if (teacherClasses.contains('1BACSHF') || teacherClasses.contains('1BACSH') || teacherClasses.contains('1L')) {
      firstExamSubjects.addAll(['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية']);
    }

    // 6. 2BACSPF (ثانية باك علوم فيزيائية)
    if (teacherClasses.contains('2BACSPF') || teacherClasses.contains('2BACSP') || teacherClasses.contains('2PC')) {
      firstExamSubjects.addAll(['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات']);
    }

    // 7. 2BACSMAF (ثانية باك علوم رياضية)
    if (teacherClasses.contains('2BACSMAF') || teacherClasses.contains('2BACSM') || teacherClasses.contains('2SM')) {
      firstExamSubjects.addAll(['MTH', 'MATH', 'FR', 'SVT', 'رياضيات', 'فرنسية', 'علوم الحياة']);
    }

    // 8. 2BACSHF (ثانية باك علوم إنسانية)
    if (teacherClasses.contains('2BACSHF') || (teacherClasses.contains('2BACSH') && !teacherClasses.contains('2BACSHF'))) {
      firstExamSubjects.addAll(['FR', 'فرنسية']);
    }

    // 9. 2BACLF (ثانية باك آداب)
    if (teacherClasses.contains('2BACLF') || teacherClasses.contains('2BACL') || teacherClasses.contains('2L')) {
      firstExamSubjects.addAll(['FR', 'فرنسية']);
    }

    return firstExamSubjects.any((subj) {
      String target = subj.toUpperCase().trim();
      return teacherSubject.contains(target) || target.contains(teacherSubject);
    });
  }

// 🟢 3. التحقق هل النقط ممسوكة من ملف المستورد أو تم التأكيد يدويًا
  bool _isTeacherNotesFilled(Map<String, dynamic> teacher) {
    String code = (teacher['code'] ?? teacher['Teachers'] ?? teacher['name'] ?? '').toString();
    if (_manualNotesFilledTeachers.contains(code)) return true;

    if (globalNotesRows.isEmpty) return false;

    String teacherSubject = (teacher['subject'] ?? teacher['Subject'] ?? '').toString().trim().toLowerCase();
    String teacherClassesStr = (teacher['classes'] ?? '').toString().toLowerCase();
    List<String> teacherClasses = teacherClassesStr.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    return globalNotesRows.any((n) {
      String studentCode = (n['code'] ?? '').toString();
      String noteSubj = (n['subject'] ?? n['المادة'] ?? '').toString().trim().toLowerCase();

      var st = globalStudentsData.firstWhere(
            (s) => (s['code'] ?? '').toString() == studentCode,
        orElse: () => {},
      );

      bool subjMatch = noteSubj.isEmpty || noteSubj == 'غير محدد' ||
          _areSubjectsMatching(teacherSubject, noteSubj);

      bool classMatch = false;
      if (st.isNotEmpty) {
        String stClass = (st['class'] ?? '').toString().trim().toLowerCase();
        classMatch = teacherClasses.any((tc) => stClass.contains(tc) || tc.contains(stClass));
      }

      return subjMatch || classMatch;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _bulkCustomMessageController.dispose();
    super.dispose();
  }

  Future<void> _loadTeachersSchoolInfo() async {
    final prefs = await SharedPreferences.getInstance();

    String savedName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';

    String rawRegion = prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ??
        '';

    String cleanedRegion = rawRegion
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();

    if (!mounted) return;
    setState(() {
      if (savedName.isNotEmpty) {
        _schoolName = savedName;
      }
      _regionInfo = cleanedRegion;
    });
  }

  void _toggleNoPhoneFilter() {
    setState(() {
      _showingNoPhoneOnly = !_showingNoPhoneOnly;
      if (_showingNoPhoneOnly) {
        _searchResults = _allTeachersData.where((teacher) {
          final String rawPhone = (teacher['رقم الهاتف'] ?? teacher['phone'] ?? teacher['الهاتف'] ?? '').toString().trim().toLowerCase();
          return rawPhone.isEmpty || rawPhone == 'null' || rawPhone == 'nan' || rawPhone == '-' || rawPhone == '0' || rawPhone.contains('غير متوفر');
        }).toList();
      } else {
        _searchResults = List.from(_allTeachersData);
      }
    });
  }

  // دالة لتحديد اليوم الحالي لتصفية الأساتذة في استعمال الزمن
  List<String> _getTodayNamesForTimetable() {
    int weekday = DateTime.now().weekday;
    switch (weekday) {
      case 1: return ['الاثنين', 'lundi', 'monday', 'lun'];
      case 2: return ['الثلاثاء', 'mardi', 'tuesday', 'mar'];
      case 3: return ['الأربعاء', 'mercredi', 'wednesday', 'mer'];
      case 4: return ['الخميس', 'jeudi', 'thursday', 'jeu'];
      case 5: return ['الجمعة', 'vendredi', 'friday', 'ven'];
      case 6: return ['السبت', 'samedi', 'saturday', 'sam'];
      default: return ['الأحد', 'dimanche', 'sunday', 'dim'];
    }
  }

  bool isSubjectConcernedWithExam1(String className, String subject) {
    // إزالة الفراغات لضمان التطابق
    String cls = className.toUpperCase().replaceAll(' ', '').trim();
    String subj = subject.toUpperCase().trim();

    List<String> validSubjects = [];

    if (cls.contains('TCSF') || cls.contains('TCS') || (cls.contains('جذع') && cls.contains('علوم'))) {
      // الجذع المشترك العلمي: فيزياء، فرنسية، إعلاميات
      validSubjects = ['PC', 'INFO', 'FR', 'فيزياء', 'إعلاميات', 'فرنسية', 'PHYSIC'];
    } else if (cls.contains('TCLSHF') || cls.contains('TCL') || cls.contains('TCA') || (cls.contains('جذع') && cls.contains('آداب'))) {
      // الجذع المشترك آداب: فرنسية، إعلاميات فقط في الفرض 1
      validSubjects = ['FR', 'INFO', 'فرنسية', 'إعلاميات'];
    } else if (cls.contains('1BACSEF') || cls.contains('1BACSE') || cls.contains('1SE') || cls.contains('1EX')) {
      // 1 باك علوم تجريبية: فيزياء، رياضيات، فرنسية
      validSubjects = ['PC', 'FR', 'MTH', 'MATH', 'فيزياء', 'فرنسية', 'رياضيات'];
    } else if (cls.contains('1BACSMF') || cls.contains('1BACSM') || cls.contains('1SM')) {
      // 1 باك علوم رياضية: رياضيات، تربية بدنية
      validSubjects = ['EPS', 'MTH', 'MATH', 'تربية بدنية', 'ت بدنية', 'رياضيات'];
    } else if (cls.contains('1BACSHF') || cls.contains('1BACSH') || cls.contains('1L')) {
      // 1 باك آداب: فرنسية، تربية بدنية
      validSubjects = ['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية'];
    } else if (cls.contains('2BACSPF') || cls.contains('2BACSP') || cls.contains('2PC')) {
      // 2 باك علوم فيزيائية: رياضيات، فرنسية
      validSubjects = ['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات'];
    } else if (cls.contains('2BACSMAF') || cls.contains('2BACSM') || cls.contains('2SM')) {
      // 2 باك علوم رياضية: رياضيات، فرنسية، علوم الحياة والأرض
      validSubjects = ['MTH', 'MATH', 'FR', 'SVT', 'رياضيات', 'فرنسية', 'علوم الحياة'];
    } else if (cls.contains('2BACSHF') || (cls.contains('2BACSH') && !cls.contains('2BACSHF'))) {
      // 2 باك علوم إنسانية: فرنسية
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACLF') || cls.contains('2BACL') || cls.contains('2L')) {
      // 2 باك آداب: فرنسية
      validSubjects = ['FR', 'فرنسية'];
    }

    if (validSubjects.isEmpty) return false; // عدم إظهار المواد أو الأقسام غير المعنية بالفرض 1

    return validSubjects.any((v) => subj.contains(v) || v.contains(subj));
  }

  void _showParentsTeachersCombinedOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '👥 تواصل الأولياء والأساتذة',
                    style: TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF0284C7),
                  child: Icon(Icons.person_search, color: Colors.white, size: 20),
                ),
                title: const Text(
                  '👨‍🏫 إشعار أستاذ بحضور ولي الأمر',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'إرسال إشعار فوري للأستاذ عند توجد ولي الأمر بالإدارة',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showParentVisitNotificationWizard(context);
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF10B981),
                  child: Icon(Icons.supervisor_account, color: Colors.white, size: 20),
                ),
                title: const Text(
                  '💬 تواصل أولياء الأمور مع أساتذة القسم',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'تجميع ملاحظات السلوك والمشاركة والنقط من جميع أساتذة القسم',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showParentsTeacherCommunicationDialog(context);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  void _showNotesRemindersDialog(BuildContext context) {
    Set<String> classSet = {};

    if (globalStudentsData.isNotEmpty) {
      for (var s in globalStudentsData) {
        String cls = (s['class'] ?? '').toString().trim();
        if (cls.isNotEmpty) classSet.add(cls);
      }
    }
    if (globalTimetableRows.isNotEmpty) {
      for (var r in globalTimetableRows) {
        String cls = (r['class'] ?? r['Students Sets'] ?? '').toString().trim();
        if (cls.isNotEmpty) classSet.add(cls);
      }
    }

    List<String> sortedClasses = classSet.toList()..sort();

    // تجميع الأقسام حسَب المستوى الرئيسي
    Map<String, List<String>> groupedClasses = {
      'الجذع المشترك': [],
      'الأولى باك': [],
      'الثانية باك': [],
      'مستويات أخرى': [],
    };

    for (String cls in sortedClasses) {
      String upperCls = cls.toUpperCase();
      if (upperCls.contains('TC') || upperCls.contains('جذع')) {
        groupedClasses['الجذع المشترك']!.add(cls);
      } else if (upperCls.contains('1BAC') || upperCls.contains('1SE') || upperCls.contains('1SM') || upperCls.contains('1L') || upperCls.contains('1EX') || upperCls.startsWith('1')) {
        groupedClasses['الأولى باك']!.add(cls);
      } else if (upperCls.contains('2BAC') || upperCls.contains('2PC') || upperCls.contains('2SM') || upperCls.contains('2L') || upperCls.contains('2SE') || upperCls.startsWith('2')) {
        groupedClasses['الثانية باك']!.add(cls);
      } else {
        groupedClasses['مستويات أخرى']!.add(cls);
      }
    }

    groupedClasses.removeWhere((key, value) => value.isEmpty);
    List<String> tabTitles = groupedClasses.keys.toList();

    showDialog(
      context: context,
      builder: (ctx) => DefaultTabController(
        length: tabTitles.length,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF111827),
            contentPadding: EdgeInsets.zero,
            titlePadding: const EdgeInsets.all(16),
            title: const Row(
              children: [
                Icon(Icons.assessment, color: Color(0xFFFDE047), size: 22),
                SizedBox(width: 8),
                Text('متابعة مسك نقط الفروض (حسب المستويات)', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 500,
              height: 550,
              child: tabTitles.isEmpty
                  ? const Center(child: Text('⚠️ لم يتم استيراد أي أقسام بعد', style: TextStyle(color: Colors.grey)))
                  : Column(
                children: [
                  TabBar(
                    isScrollable: true,
                    indicatorColor: const Color(0xFFFDE047),
                    labelColor: const Color(0xFFFDE047),
                    unselectedLabelColor: Colors.grey,
                    tabs: tabTitles.map((title) => Tab(text: title)).toList(),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: tabTitles.map((title) {
                        List<String> levelClasses = groupedClasses[title]!;
                        return ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: levelClasses.length,
                          itemBuilder: (c, idx) {
                            String className = levelClasses[idx];
                            Map<String, String> subjectTeacherMap = {};

                            if (globalTimetableRows.isNotEmpty) {
                              for (var r in globalTimetableRows) {
                                String rClass = (r['class'] ?? r['Students Sets'] ?? '').toString().trim();
                                if (rClass == className) {
                                  String subj = (r['subject'] ?? r['Subject'] ?? '').toString().trim();
                                  String teacherName = (r['teacher'] ?? r['Teachers'] ?? 'غير محدد').toString().trim();
                                  if (subj.isNotEmpty) {
                                    bool alreadyExists = false;
                                    for (var existingSubj in subjectTeacherMap.keys) {
                                      if (_areSubjectsMatching(existingSubj, subj)) {
                                        alreadyExists = true;
                                        break;
                                      }
                                    }
                                    if (!alreadyExists) {
                                      subjectTeacherMap[subj] = teacherName;
                                    }
                                  }
                                }
                              }
                            }

                            int enteredCount = 0;
                            subjectTeacherMap.forEach((subj, teacher) {
                              if (_isSubjectNotesEnteredForClass(className, subj)) {
                                enteredCount++;
                              }
                            });

                            return Card(
                              color: const Color(0xFF1F2937),
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              child: ExpansionTile(
                                collapsedIconColor: const Color(0xFF38BDF8),
                                iconColor: const Color(0xFFFDE047),
                                title: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('🏫 $className', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                                    Text(
                                      '$enteredCount من ${subjectTeacherMap.length} مادة',
                                      style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                                children: subjectTeacherMap.isEmpty
                                    ? [const Padding(padding: EdgeInsets.all(8.0), child: Text('لا توجد مواد مسجلة لهذا القسم في استعمال الزمن', style: TextStyle(color: Colors.grey, fontSize: 11)))]
                                    : subjectTeacherMap.entries.map((entry) {
                                  String subj = entry.key;
                                  String teacherName = entry.value;
                                  bool isFilled = _isSubjectNotesEnteredForClass(className, subj);

                                  // 🟢 التحقق إذا كانت المادة معنية لإضافة النجمة
                                  bool isConcerned = _isSubjectConcerned(className, subj);
                                  String star = isConcerned ? ' ⭐' : '';

                                  String teacherPhone = 'غير متوفر';
                                  if (teacherName != 'غير محدد') {
                                    var prof = globalProfsRows.firstWhere(
                                          (p) => (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '').toString().trim() == teacherName,
                                      orElse: () => {},
                                    );
                                    if (prof.isNotEmpty) {
                                      teacherPhone = (prof['رقم الهاتف'] ?? prof['phone'] ?? 'غير متوفر').toString();
                                    }
                                  }

                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    margin: const EdgeInsets.only(bottom: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF374151), // 🟢 تمت إزالة الألوان البرتقالية والخضراء
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '$subj$star: $teacherName',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          isFilled ? '🟢 تم المسك' : '🔴 لم يتم المسك',
                                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                        ),
                                        if (!isFilled) ...[
                                          const SizedBox(width: 6),
                                          ElevatedButton.icon(
                                            onPressed: teacherPhone == 'غير متوفر'
                                                ? null
                                                : () => _showTeacherReminderOptions(context, teacherPhone, teacherName, className, subj),
                                            icon: const Icon(Icons.notifications_active, color: Colors.white, size: 12),
                                            label: const Text('تذكير', style: TextStyle(color: Colors.white, fontSize: 10)),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFFD97706),
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                              minimumSize: const Size(0, 26),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 🟢 دالة عرض خيارات التذكير لمادة محددة وأستاذ محدد
  void _showTeacherReminderOptions(BuildContext context, String phone, String teacherName, String className, String subject) {
    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة) $teacherName، نذكركم بضرورة مسك نقط المراقبة المستمرة لمادة ($subject) بقسم ($className) في منظومة مسار. شكراً لتعاونكم.';

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Text('إرسال تذكير لـ $teacherName', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 14, fontWeight: FontWeight.bold)),
          content: Text('تذكير بمسك نقط مادة ($subject) - قسم ($className):\nاختر طريقة الإرسال:', style: const TextStyle(color: Colors.white, fontSize: 12)),
          actions: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendSmsMessage(phone, msg);
              },
              icon: const Icon(Icons.sms, size: 14, color: Colors.white),
              label: const Text('SMS', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendTeacherWhatsApp(phone, teacherName, '', 'مسار', msg);
              },
              icon: const Icon(Icons.chat, size: 14, color: Colors.white),
              label: const Text('واتساب', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
            ),
          ],
        ),
      ),
    );
  }

  // 🚶‍♂️ نافذة اختيار التلاميذ الموجهين للإدارة (توضع في أسفل كلاس _TeachersPortalPageState كدالة مستقلة)
  void _showDirectedStudentsSelectionDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    // 🟢 استخراج جميع الأقسام المتاحة بدون تكرار وترتيبها أبجدياً
    List<String> allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    String? selectedClass = allClasses.isNotEmpty ? allClasses.first : null;
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    // دالة لتحديث لائحة التلاميذ بناءً على القسم المختار
    void updateClassList() {
      if (selectedClass != null) {
        classStudents = globalStudentsData
            .where((s) => (s['class'] ?? '').toString().trim() == selectedClass)
            .toList()
          ..sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
      } else {
        classStudents = [];
      }
      localSearchList = List.from(classStudents);
    }

    // تهيئة اللائحة الأولية للقسم الأول
    updateClassList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('🚶‍♂️ تحديد التلاميذ الموجهين للإدارة', style: TextStyle(color: Color(0xFFEC4899), fontSize: 15, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 450,
                child: Column(
                  children: [
                    // 1️⃣ القائمة المنسدلة لاختيار القسم
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedClass,
                          dropdownColor: const Color(0xFF1F2937),
                          isExpanded: true,
                          hint: const Text('اختر القسم...', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF38BDF8)),
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          items: allClasses.map((cls) {
                            return DropdownMenuItem(value: cls, child: Text(cls));
                          }).toList(),
                          onChanged: (val) {
                            setDialogState(() {
                              selectedClass = val;
                              updateClassList();
                              searchPopupController.clear();
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 2️⃣ خانة البحث الذكي والتوجيه
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث بالاسم أو الأرقام (مثال: 2, 5 أو 2 5)',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') || val.endsWith('،') || val.endsWith('.') || val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null) {
                                // اختيار عبر إدخال الرقم
                                if (targetNum > 0 && targetNum <= classStudents.length) {
                                  var student = classStudents[targetNum - 1];
                                  if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                                }
                              } else {
                                // 🟢 اختيار عبر الاسم (الكلمات الأولى) بمجرد الضغط على مساحة Espace
                                if (localSearchList.isNotEmpty) {
                                  var student = localSearchList.first;
                                  if (!selectedStudents.any((s) => s['code'] == student['code'])) selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }

                          String textQuery = val.replaceAll(RegExp(r'\d+'), '').trim().toLowerCase();
                          localSearchList = classStudents.where((s) {
                            String name = (s['name'] ?? '').toString().toLowerCase();
                            return textQuery.isEmpty || name.contains(textQuery);
                          }).toList();
                        });
                      },
                      onSubmitted: (val) {
                        if (val.trim().isNotEmpty) {
                          setDialogState(() {
                            List<String> inputNumbers = val
                                .split(RegExp(r'[,،.\s]+'))
                                .where((s) => s.isNotEmpty)
                                .toList();

                            for (String numStr in inputNumbers) {
                              int? targetNum = int.tryParse(numStr);
                              if (targetNum != null && targetNum > 0 && targetNum <= classStudents.length) {
                                var student = classStudents[targetNum - 1];
                                if (!selectedStudents.any((s) => s['code'] == student['code'])) {
                                  selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),

                    // 3️⃣ لائحة تلاميذ القسم المختار
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(child: Text('لا يوجد تلاميذ في هذا القسم', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          int originalIndex = classStudents.indexOf(student) + 1;
                          bool isChecked = selectedStudents.any((s) => s['code'] == student['code']);

                          return CheckboxListTile(
                            title: Text('$originalIndex - ${student['name'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text(student['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFFEC4899),
                            onChanged: (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedStudents.add(student);
                                } else {
                                  selectedStudents.removeWhere((s) => s['code'] == student['code']);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _showDirectedStudentsTeachersDialog(context, selectedStudents);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: Text('التالي (${selectedStudents.length})', style: const TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // 🟢 دالة فتح نافذة تواصل أولياء الأمور مع أساتذة القسم وتجميع الملاحظات
  void _showParentsTeacherCommunicationDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.supervisor_account, color: Color(0xFF38BDF8), size: 22),
                  SizedBox(width: 8),
                  Text('تواصل أولياء الأمور مع أساتذة القسم', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 14, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('اختر التلميذ(ة) المعني لتجميع تقارير أساتذته:', style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name = (s['name'] ?? '').toString().toLowerCase();
                            String cls = (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null && selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected ? const Color(0xFF15803D) : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(() => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق', style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: selectedStudent == null ? null : () {
                    Navigator.pop(ctx);
                    _showStudentTeachersCollectionDialog(context, selectedStudent!);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي (عرض الأساتذة)', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // نافذة عرض أساتذة التلميذ وإرسال طلب تجميع الملاحظات (السلوك، المشاركة، النقط)
  void _showStudentTeachersCollectionDialog(BuildContext context, Map<String, dynamic> student) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData.where((t) => classTeachers.contains(t['name'])).toList();
    List<String> selectedTeacherPhones = classTeachersData
        .where((t) => t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty)
        .map((t) => t['phone'].toString())
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📋 إرسال طلب ملاحظات للأساتذة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    Text('أساتذة القسم المعنيين (${classTeachersData.length}):', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(child: Text('لم يتم العثور على أساتذة لهذا القسم.', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: classTeachersData.length,
                        itemBuilder: (c, i) {
                          var t = classTeachersData[i];
                          bool hasPhone = t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty;
                          bool isChecked = selectedTeacherPhones.contains(t['phone']);

                          return CheckboxListTile(
                            title: Text(t['name'], style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text('${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}', style: TextStyle(color: hasPhone ? const Color(0xFF34D399) : Colors.red, fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFF0284C7),
                            onChanged: hasPhone ? (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedTeacherPhones.add(t['phone']);
                                } else {
                                  selectedTeacherPhones.remove(t['phone']);
                                }
                              });
                            } : null,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              // ✅ الجزء الجديد (مكان actions القديمة)
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';

                    String separator = Platform.isIOS ? ',' : ';';
                    String joinedPhones = selectedTeacherPhones
                        .map((p) => p.replaceAll(RegExp(r'\D'), ''))
                        .where((p) => p.isNotEmpty)
                        .join(separator);

                    final Uri smsUri = Uri(
                      scheme: 'sms',
                      path: joinedPhones,
                      queryParameters: <String, String>{'body': msg},
                    );
                    launchUrl(smsUri);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(selectedTeacherPhones, msg);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showTeacherNotificationWizard(BuildContext context, {required bool isHealth}) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(isHealth ? '🏥 إشعار الحالة الصحية السري' : '⚖️ تتبع الحالات الانضباطية', style: TextStyle(color: isHealth ? const Color(0xFF10B981) : const Color(0xFFEF4444), fontSize: 15, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('اختر التلميذ(ة) المعني من اللائحة:', style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name = (s['name'] ?? '').toString().toLowerCase();
                            String cls = (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null && selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected ? const Color(0xFF15803D) : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(() => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  onPressed: selectedStudent == null
                      ? null
                      : () {
                    Navigator.pop(ctx);
                    _showConditionAndTeachersSelection(context, selectedStudent!, isHealth);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showConditionAndTeachersSelection(BuildContext context, Map<String, dynamic> student, bool isHealth) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData.where((t) => classTeachers.contains(t['name'])).toList();
    List<String> selectedTeacherPhones = classTeachersData.where((t) => t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty).map((t) => t['phone'].toString()).toList();

    List<String> healthConditions = ['إعفاء من التربية البدنية', 'ضعف البصر', 'ضعف السمع', 'اضطراب الحركة وضعف الانتباه', 'مرض السكري', 'أزمة تنفسية/ربو', 'أخرى...'];
    String selectedCondition = healthConditions[0];
    TextEditingController customConditionController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(isHealth ? '🏥 تفاصيل الحالة والأساتذة المعنيين' : '⚖️ تفاصيل التقرير والأساتذة المعنيين', style: TextStyle(color: isHealth ? const Color(0xFF10B981) : const Color(0xFFEF4444), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 450,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    if (isHealth) ...[
                      const Text('حدد نوع الحالة الصحية:', style: TextStyle(color: Colors.white, fontSize: 12)),
                      const SizedBox(height: 5),
                      DropdownButton<String>(
                        value: healthConditions.contains(selectedCondition) ? selectedCondition : healthConditions.last,
                        dropdownColor: const Color(0xFF111827),
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        isExpanded: true,
                        items: healthConditions.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                        onChanged: (val) {
                          setDialogState(() => selectedCondition = val!);
                        },
                      ),
                      if (selectedCondition == 'أخرى...') ...[
                        const SizedBox(height: 5),
                        TextField(
                          controller: customConditionController,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب الحالة الصحية بدقة...',
                            hintStyle: const TextStyle(color: Colors.grey),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                          ),
                        ),
                      ]
                    ],
                    const SizedBox(height: 10),
                    Text('أساتذة القسم المعنيين (${classTeachersData.length}):', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 5),
// إضافة حقل البحث الذكي
                    TextField(
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الأستاذ أو المادة...',
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 16),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          classTeachersData = _allTeachersData.where((t) {
                            String tName = (t['name'] ?? '').toString().trim();
                            // الاعتماد على لائحة (classTeachers) المستخرجة من استعمال الزمن في بداية الدالة
                            bool isMyClass = classTeachers.contains(tName);
                            String tNameLower = tName.toLowerCase();
                            String tSubj = (t['subject'] ?? '').toString().toLowerCase();
                            return isMyClass && (tNameLower.contains(q) || tSubj.contains(q));
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 5),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(child: Text('لم يتم العثور على أساتذة لهذا القسم في استعمال الزمن.', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: classTeachersData.length,
                        itemBuilder: (c, i) {
                          var t = classTeachersData[i];
                          bool hasPhone = t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty;
                          bool isChecked = selectedTeacherPhones.contains(t['phone']);

                          return CheckboxListTile(
                            title: Text(t['name'], style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text('${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}', style: TextStyle(color: hasPhone ? const Color(0xFF34D399) : Colors.red, fontSize: 10)),
                            value: isChecked,
                            activeColor: isHealth ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            onChanged: hasPhone ? (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedTeacherPhones.add(t['phone']);
                                } else {
                                  selectedTeacherPhones.remove(t['phone']);
                                }
                              });
                            } : null,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String condition = selectedCondition == 'أخرى...' ? customConditionController.text.trim() : selectedCondition;

                    // 🟢 إضافة القسم (class) إلى الرسالة
                    String msg = isHealth
                        ? 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو مراعاة حالته بسرية تامة.'
                        : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة. نرجو إفادتنا بملاحظاتكم حول سلوكه.';

                    // 🟢 إرسال SMS جماعي دفعة واحدة لجميع الأرقام المحددة لتفادي مشكلة الإرسال لرقم واحد
                    String separator = Platform.isIOS ? ',' : ';';
                    String joinedPhones = selectedTeacherPhones.join(separator);
                    final Uri smsUri = Uri(scheme: 'sms', path: joinedPhones, queryParameters: {'body': msg});
                    try {
                      await launchUrl(smsUri);
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String condition = selectedCondition == 'أخرى...' ? customConditionController.text.trim() : selectedCondition;

                    // 🟢 ترتيب الرسالة ليظهر القسم بجانب الاسم مباشرة ليكون أوضح
                    String msg = isHealth
                        ? 'الأستاذ(ة) الكريم(ة)، في إطار المواكبة التربوية وبسرية تامة حفاظاً على نفسية التلميذ(ة)، نحيطكم علماً أن ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو منكم أخذ هذه الحالة بعين الاعتبار في تدبيركم للفصل، والتعامل معها بتكتم تام ودون إحراج للمعني(ة) بالأمر. شكراً لتعاونكم وتفهمكم.'
                        : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة الإدارية بسبب تقارير تأديبية. المرجو إفادتنا بأي ملاحظات حول سلوكه داخل حصتكم. شكراً لتعاونكم.';

                    _startBatchTeacherWhatsAppSendingWithCustomMessage(selectedTeacherPhones, msg);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
  void _showDirectedStudentsTeachersDialog(BuildContext context, List<dynamic> selectedStudents) {
    Set<String> involvedClasses = selectedStudents.map((s) => (s['class'] ?? '').toString().trim()).toSet();
    List<String> todayNames = _getTodayNamesForTimetable();

    Set<String> classTeachersAllDays = {};
    Set<String> todayTeachersForClasses = {};

    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (involvedClasses.contains(cls)) {
        String teacher = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty) {
          classTeachersAllDays.add(teacher); // الأستاذ يدرس هذا القسم بشكل عام

          String day = (row['day'] ?? row['Day'] ?? row['يوم'] ?? '').toString().toLowerCase();
          bool isToday = todayNames.any((d) => day.contains(d));
          if (isToday) {
            todayTeachersForClasses.add(teacher); // الأستاذ يدرس هذا القسم هذا اليوم بالذات
          }
        }
      }
    }

    // تصفية اللائحة لتظهر فقط أساتذة الأقسام المعنية
    List<dynamic> filteredTeachersForClasses = _allTeachersData.where((t) {
      return classTeachersAllDays.contains(t['name']);
    }).toList();

    List<String> selectedTeacherPhones = [];

    // التحديد التلقائي لأساتذة اليوم فقط
    for (var t in filteredTeachersForClasses) {
      if (todayTeachersForClasses.contains(t['name'])) {
        if (t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty) {
          selectedTeacherPhones.add(t['phone']);
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('👨‍🏫 اختيار أساتذة الأقسام المعنية', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('هؤلاء هم أساتذة الأقسام (${involvedClasses.join(', ')}). تم تحديد أساتذة اليوم تلقائياً، يمكنك التعديل:', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    const SizedBox(height: 10),
                    Expanded(
                      child: filteredTeachersForClasses.isEmpty
                          ? const Center(child: Text('لم يتم العثور على أساتذة لهذه الأقسام في ملف استعمال الزمن.', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: filteredTeachersForClasses.length,
                        itemBuilder: (c, i) {
                          var t = filteredTeachersForClasses[i];
                          bool hasPhone = t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty;
                          bool isChecked = selectedTeacherPhones.contains(t['phone']);
                          bool isTodayTeacher = todayTeachersForClasses.contains(t['name']);

                          return CheckboxListTile(
                            title: Text(t['name'], style: TextStyle(color: isTodayTeacher ? const Color(0xFFFDE047) : Colors.white, fontSize: 12, fontWeight: isTodayTeacher ? FontWeight.bold : FontWeight.normal)),
                            subtitle: Text('${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}', style: TextStyle(color: hasPhone ? const Color(0xFF34D399) : Colors.red, fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFF15803D),
                            onChanged: hasPhone ? (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedTeacherPhones.add(t['phone']);
                                } else {
                                  selectedTeacherPhones.remove(t['phone']);
                                }
                              });
                            } : null,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String names = selectedStudents.map((s) => "- ${s['name']} (${s['class']})").join('\n');
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نخبركم أن التلاميذ الموجَّهين إلى الإدارة:\n$names\nلا يُسمح لهم بولوج القسم إلا بعد تسوية وضعيتهم والإدلاء بورقة الدخول. شكراً لتعاونكم.';

                    // دمج جميع الأرقام في طلب SMS جماعي واحد مفصول بحاسبة النظام
                    String separator = Platform.isIOS ? ',' : ';';
                    String joinedPhones = selectedTeacherPhones
                        .map((p) => p.replaceAll(RegExp(r'\D'), ''))
                        .where((p) => p.isNotEmpty)
                        .join(separator);

                    final Uri smsUri = Uri(
                      scheme: 'sms',
                      path: joinedPhones,
                      queryParameters: <String, String>{'body': msg},
                    );

                    try {
                      if (await canLaunchUrl(smsUri)) {
                        await launchUrl(smsUri);
                      }
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    // 🟢 إضافة القسم إلى جانب اسم التلميذ
                    String names = selectedStudents.map((s) => "- ${s['name']} (${s['class']})").join('\n');
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نخبركم أن التلاميذ الموجَّهين إلى الإدارة:\n$names\nلا يُسمح لهم بولوج القسم إلا بعد تسوية وضعيتهم والإدلاء بورقة الدخول. شكراً لتعاونكم.';

                    // تحويل الإرسال إلى الطابور التتابعي لتفادي التشنج وبلوك الواتساب
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(selectedTeacherPhones, msg);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<DateTime?> _pickMeetingDate(BuildContext context) async {
    return await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime(2030),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFFFDE047),
              onPrimary: Colors.black,
              surface: Color(0xFF1F2937),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
  }

  void _showManagementOfficeDialog(BuildContext context, String teacherName, Function(String, bool) onSend) {
    String selectedOfficial = 'السيد الناظر';
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('🏢 التوجيه لمكتب الإدارة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('اختر المسؤول المعني بالاستقبال:', style: TextStyle(color: Colors.white, fontSize: 12)),
                  const SizedBox(height: 10),
                  DropdownButton<String>(
                    value: selectedOfficial,
                    dropdownColor: const Color(0xFF111827),
                    style: const TextStyle(color: Colors.white),
                    isExpanded: true,
                    items: ['السيد الناظر', 'السيد المدير', 'السيد الكاتب العام']
                        .map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 12))))
                        .toList(),
                    onChanged: (val) {
                      setStateDialog(() => selectedOfficial = val!);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () {
                    String msg = 'حضرة الأستاذ(ة) المحترم(ة)، المرجو التفضل بالالتحاق بمكتب [$selectedOfficial] خلال أوقات الاستراحة. شكراً.';
                    Navigator.pop(ctx);
                    onSend(msg, false); // false يعني SMS
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS', style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    String msg = 'حضرة الأستاذ(ة) المحترم(ة)، المرجو التفضل بالالتحاق بمكتب [$selectedOfficial] خلال أوقات الاستراحة. شكراً.';
                    Navigator.pop(ctx);
                    onSend(msg, true); // true يعني واتساب
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // 🟢 أضف هذه الدالة الجديدة تحتها مباشرة (خاصة بالاجتماع لتدعم SMS/WhatsApp):
  Future<void> _handleMeetingAction(List<String> phones) async {
    DateTime? pickedDate = await _pickMeetingDate(context);
    if (pickedDate != null) {
      String dateStr = DateFormat('yyyy/MM/dd').format(pickedDate);
      String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بحضور الاجتماع المقرر عقده يوم $dateStr. المرجو الحضور في الموعد المحدد. شكراً لتعاونكم.';

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('إرسال الاستدعاء', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
            content: const Text('اختر طريقة إرسال استدعاء الاجتماع:', style: TextStyle(color: Colors.white, fontSize: 12)),
            actions: [
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  for (var p in phones) { // ✅ التصحيح
                    _sendSmsMessage(p, msg);
                  }
                },
                icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _startBatchTeacherWhatsAppSendingWithCustomMessage(phones, msg);
                },
                icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                label: const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        ),
      );
    }
  }


  Future<void> _sendTeacherWhatsApp(String phone, String name, String code, String category, String messageContent) async {
    String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.isEmpty || phone.contains('غير متوفر')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ رقم الهاتف غير متوفر لهذا الأستاذ')));
      return;
    }

    _teacherLogs.putIfAbsent(code, () => {'calls_count': 0, 'notifications_count': 0});
    setState(() {
      _teacherLogs[code]!['notifications_count'] = (_teacherLogs[code]!['notifications_count'] ?? 0) + 1;
    });

    if (cleanPhone.length == 9 && !cleanPhone.startsWith('0')) {
      cleanPhone = '0$cleanPhone';
    }
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '+212${cleanPhone.substring(1)}';
    }

    String encodedMessage = Uri.encodeComponent(messageContent);
    final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');

    try {
      await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _sendSmsMessage(String phone, String messageContent, {String? code}) async {
    String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.isEmpty || phone.contains('غير متوفر')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ رقم الهاتف غير متوفر')));
      return;
    }

    // زيادة العداد عند إرسال SMS إذا تم تمرير كود الأستاذ
    if (code != null && code.isNotEmpty) {
      _teacherLogs.putIfAbsent(code, () => {'calls_count': 0, 'notifications_count': 0});
      setState(() {
        _teacherLogs[code]!['notifications_count'] = (_teacherLogs[code]!['notifications_count'] ?? 0) + 1;
      });
    }

    final Uri smsUri = Uri(scheme: 'sms', path: cleanPhone, queryParameters: {'body': messageContent});
    try {
      await launchUrl(smsUri);
    } catch (_) {}
  }

  // 🟢 تم حذف BuildContext context من هنا
  Future<void> _startBatchTeacherWhatsAppSendingWithCustomMessage(List<String> phones, String message) async {
    if (phones.isEmpty) return;

    for (int i = 0; i < phones.length; i++) {
      String phone = phones[i];
      String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');

      if (cleanPhone.length == 9 && !cleanPhone.startsWith('0')) {
        cleanPhone = '0$cleanPhone';
      }
      if (cleanPhone.startsWith('0')) {
        cleanPhone = '+212${cleanPhone.substring(1)}';
      }

      final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}');
      try {
        await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      } catch (_) {}

      if (i < phones.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.mark_chat_read, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لـ WhatsApp', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text('تم توجيه رسالة للرقم: ($phone).\n\nالتقدم: (${i + 1} من ${phones.length})\n\nاضغط "التالي" لفتح محادثة الأستاذ الموالي.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إيقاف', style: TextStyle(color: Colors.red))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.navigate_next, size: 18, color: Colors.white),
                  label: const Text('التالي', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      } else {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تم الانتهاء من الإرسال لجميع الأساتذة بنجاح!')));
      }
    }
  }

  // 🟢 دالة إشعار الأستاذ برغبة ولي أمر التلميذ في التواصل
  void _showParentVisitNotificationWizard(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.person_search, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('إشعار أستاذ بحضور ولي الأمر', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('ابحث عن التلميذ لإرسال إشعار لأساتذته:', style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name = (s['name'] ?? '').toString().toLowerCase();
                            String cls = (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null && selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected ? const Color(0xFF15803D) : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(() => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: selectedStudent == null ? null : () {
                    Navigator.pop(ctx);
                    _showParentVisitTeachersDialog(context, selectedStudent!);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي (اختيار الأستاذ)', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showParentVisitTeachersDialog(BuildContext context, Map<String, dynamic> student) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    for (var row in globalTimetableRows) {
      String cls = (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher = (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData.where((t) => classTeachers.contains(t['name'])).toList();
    List<String> selectedTeacherPhones = classTeachersData.where((t) => t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty).map((t) => t['phone'].toString()).toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('👨‍🏫 إشعار الأستاذ بحضور ولي الأمر', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    const Text('اختر الأساتذة المعنيين بالإشعار:', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(child: Text('لم يتم العثور على أساتذة لهذا القسم.', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                        itemCount: classTeachersData.length,
                        itemBuilder: (c, i) {
                          var t = classTeachersData[i];
                          bool hasPhone = t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty;
                          bool isChecked = selectedTeacherPhones.contains(t['phone']);

                          return CheckboxListTile(
                            title: Text(t['name'], style: const TextStyle(color: Colors.white, fontSize: 12)),
                            subtitle: Text('${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}', style: TextStyle(color: hasPhone ? const Color(0xFF34D399) : Colors.red, fontSize: 10)),
                            value: isChecked,
                            activeColor: const Color(0xFF0284C7),
                            onChanged: hasPhone ? (bool? val) {
                              setDialogState(() {
                                if (val == true) {
                                  selectedTeacherPhones.add(t['phone']);
                                } else {
                                  selectedTeacherPhones.remove(t['phone']);
                                }
                              });
                            } : null,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';

                    String separator = Platform.isIOS ? ',' : ';';
                    String joinedPhones = selectedTeacherPhones
                        .map((p) => p.replaceAll(RegExp(r'\D'), ''))
                        .where((p) => p.isNotEmpty)
                        .join(separator);

                    final Uri smsUri = Uri(
                      scheme: 'sms',
                      path: joinedPhones,
                      queryParameters: <String, String>{'body': msg},
                    );
                    launchUrl(smsUri);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(selectedTeacherPhones, msg);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showWhatsAppTemplates(BuildContext context, String phone, String name, String code) {
    if (phone == 'غير متوفر' || phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ رقم هاتف الأستاذ غير متوفر!')));
      return;
    }

    final List<String> validPhones = [phone];
    // 🟢 تعريف Controller هنا يمنع مسح الكلمات المكتوبة
    final TextEditingController freeMsgController = TextEditingController();

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: ListView(
                children: [
                  const Text('💬 إشعارات الأساتذة الفردية:', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 10),

                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('📈 منظومة مسار:', style: TextStyle(color: Color(0xFF60A5FA), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildTeacherWhatsAppOption(context, phone, name, code, 'مسار', 'تذكير مسك النقط', 'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بضرورة مسك نقط المراقبة المستمرة في منظومة مسار قبل الآجال المحددة. شكراً لتعاونكم.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('📑 التقارير التربوية:', style: TextStyle(color: Color(0xFFF87171), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildTeacherWhatsAppOption(context, phone, name, code, 'التقارير', 'تقرير الصفر (0)', 'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو موافاتنا بتقرير مفصل حول النقطة صفر (0) الممنوحة، وذلك لإرفاقها بالملف الإداري. تقبلوا تحياتنا.'),
                  _buildTeacherWhatsAppOption(context, phone, name, code, 'التقارير', 'تقرير الغش', 'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو إيداع تقرير حالة الغش التي تم ضبطها بالإدارة لاتخاذ الاجراءات المناسبة.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('🗓️ الاجتماعات والمجالس:', style: TextStyle(color: Color(0xFF34D399), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🗓️ استدعاء اجتماع (اختيار التاريخ)', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار التاريخ وإرسال الإشعار', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.calendar_month, color: Color(0xFF34D399)),
                    onTap: () {
                      Navigator.pop(context);
                      _handleMeetingAction(validPhones);
                    },
                  ),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('🏢 التوجيه لمكتب الإدارة:', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏢 التوجيه لمكتب المسؤول', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('اختيار المسؤول (الناظر / المدير / الكاتب العام)', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.business, color: Color(0xFFFBBF24)),
                    onTap: () {
                      Navigator.pop(context);
                      _showManagementOfficeDialog(context, '', (msg, isWhatsApp) {
                        if (isWhatsApp) {
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(validPhones, msg);
                        } else {
                          for (var p in validPhones) {
                            {
                              _sendSmsMessage(p, msg);
                            }
                          }
                        }
                      });
                    },
                  ),


            const Divider(color: Color(0xFF374151)),
          const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('⏰ الحراسة والتنسيق:', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 13, fontWeight: FontWeight.bold))),
          _buildTeacherBulkProxyOption(context, validPhones, 'الالتحاق بالحراسة العامة', 'حضرة الأستاذ(ة) المحترم(ة), المرجو الالتحاق بمكتب الحراسة العامة خلال أوقات الاستراحة. بارك الله في جهودكم.'),

          const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('✍️ رسالة حرة مخصصة للأستاذ:', style: TextStyle(color: Color(0xFFFDE047), fontSize: 13, fontWeight: FontWeight.bold))),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: freeMsgController,
                          maxLines: 2,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب رسالتك الحرة هنا...',
                            hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendSmsMessage(phone, fullFormattedMessage, code: code);
                              },
                              icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                              label: const Text('SMS', style: TextStyle(color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendTeacherWhatsApp(phone, name, code, 'رسالة حرة', fullFormattedMessage);
                              },
                              icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                              label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

          const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }


  Widget _buildTeacherWhatsAppOption(BuildContext context, String phone, String name, String code, String category, String title, String messageContent) {
    String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 3),
            Text(messageContent, style: const TextStyle(color: Colors.white70, fontSize: 10), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendSmsMessage(phone, fullFormattedMessage);
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS', style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendTeacherWhatsApp(phone, name, code, category, fullFormattedMessage);
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _getTeacherLog(String code) {
    return _teacherLogs[code] ?? {'calls_count': 0, 'notifications_count': 0};
  }


  void _filterSearch(String query) {
    setState(() {
      _showingNoPhoneOnly = false;
      if (query.trim().isEmpty) {
        _searchResults = List.from(_allTeachersData);
      } else {
        final String searchLower = query.trim().toLowerCase();
        _searchResults = _allTeachersData.where((teacher) {
          final String name = (teacher['name'] ?? '').toString().toLowerCase();
          final String subject = (teacher['subject'] ?? '').toString().toLowerCase();
          final String classes = (teacher['classes'] ?? teacher['Students Sets'] ?? '').toString().toLowerCase();
          return name.contains(searchLower) || subject.contains(searchLower) || classes.contains(searchLower);
        }).toList();
      }
    });
  }

  void _showTeachersBulkActionDialog(BuildContext dialogContext) {
    final List<String> validPhones = [];
    for (final code in _selectedTeacherCodes) {
      final teacher = _allTeachersData.firstWhere((t) => t['code'] == code, orElse: () => {});
      if (teacher.isNotEmpty && teacher['phone'] != 'غير متوفر' && teacher['phone'] != null) {
        validPhones.add(teacher['phone']);
      }
    }

    if (validPhones.isEmpty) {
      ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم اختيار أي رقم هاتف صحيح للأساتذة!')));
      return;
    }

    showModalBottomSheet(
      context: dialogContext,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16.0,
              right: 16.0,
              top: 16.0,
              bottom: MediaQuery.of(context).viewInsets.bottom + 16.0,
            ),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: ListView(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('💬 إجراء جماعي لـ (${validPhones.length}) أستاذ(ة)', style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 14)),
                      IconButton(icon: const Icon(Icons.close, color: Colors.grey), onPressed: () => Navigator.pop(context)),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF4B5563)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('✍️ كتابة رسالة موحدة مخصصة:', style: TextStyle(color: Color(0xFFFDE047), fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _bulkCustomMessageController,
                          maxLines: 3,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            hintText: 'اكتب الرسالة هنا...',
                            hintStyle: const TextStyle(color: Colors.grey),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  for (var p in validPhones) {
                                    String msg = _bulkCustomMessageController.text.trim();
                                    _sendSmsMessage(p, msg);
                                  }
                                },
                                icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                                label: const Text('SMS جماعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  _startBatchTeacherWhatsAppSendingWithCustomMessage(validPhones, _bulkCustomMessageController.text);
                                },
                                icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                                label: const Text('واتساب جماعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 15),
                  const Divider(color: Color(0xFF4B5563)),
                  const Text('📌 إشعارات جاهزة (جماعية):', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),

                  const Padding(padding: EdgeInsets.symmetric(vertical: 4.0), child: Text('📈 منظومة مسار:', style: TextStyle(color: Color(0xFF60A5FA), fontSize: 12, fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(context, validPhones, 'تذكير مسك النقط', 'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بضرورة مسك نقط المراقبة المستمرة في منظومة مسار قبل الآجال المحددة. شكراً لتعاونكم.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 4.0), child: Text('📑 التقارير التربوية:', style: TextStyle(color: Color(0xFFF87171), fontSize: 12, fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(context, validPhones, 'تقرير الصفر (0)', 'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو موافاتنا بتقرير مفصل حول النقطة صفر (0) الممنوحة، وذلك لإرفاقها بالملف الإداري. تقبلوا تحياتنا.'),
                  _buildTeacherBulkProxyOption(context, validPhones, 'تقرير الغش', 'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو إيداع تقرير حالة الغش التي تم ضبطها بالإدارة لاتخاذ الاجراءات المناسبة.'),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('🗓️ الاجتماعات والمجالس:', style: TextStyle(color: Color(0xFF34D399), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🗓️ استدعاء اجتماع (اختيار التاريخ)', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار التاريخ وإرسال الإشعار', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.calendar_month, color: Color(0xFF34D399)),
                    onTap: () {
                      Navigator.pop(context);
                      _handleMeetingAction(validPhones);
                    },
                  ),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('🏢 التوجيه لمكتب الإدارة:', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏢 التوجيه لمكتب المسؤول', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: const Text('اختيار المسؤول (الناظر / المدير / الكاتب العام)', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.business, color: Color(0xFFFBBF24)),
                    onTap: () {
                      Navigator.pop(context);
                      _showManagementOfficeDialog(context, '', (msg, isWhatsApp) {
                        if (isWhatsApp) {
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(validPhones, msg);
                        } else {
                          for (var p in validPhones) {
                            {
                              _sendSmsMessage(p, msg);
                            }
                          }
                        }
                      });
                    },
                  ),

                  const Divider(color: Color(0xFF374151)),
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6.0), child: Text('⏰ الحراسة والتنسيق:', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 13, fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(context, validPhones, 'الالتحاق بالحراسة العامة', 'حضرة الأستاذ(ة) المحترم(ة)، المرجو الالتحاق بمكتب الحراسة العامة خلال أوقات الاستراحة. بارك الله في جهودكم.'),

                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTeacherBulkProxyOption(BuildContext context, List<String> phones, String title, String messageContent) {
    String fullFormattedMessage = "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
        subtitle: Text(messageContent, style: const TextStyle(color: Colors.white70, fontSize: 10), maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
              tooltip: 'واتساب',
              onPressed: () {
                Navigator.pop(context);
                _startBatchTeacherWhatsAppSendingWithCustomMessage(phones, fullFormattedMessage);
              },
            ),
            IconButton(
              icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
              tooltip: 'SMS',
              onPressed: () {
                Navigator.pop(context);
                for (var p in phones) {
                  _sendSmsMessage(p, fullFormattedMessage);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _makePhoneCallWithCounter(String phone, String code) {
    if (phone == 'غير متوفر' || phone.isEmpty) return;

    _teacherLogs.putIfAbsent(code, () => {'calls_count': 0, 'notifications_count': 0});
    setState(() {
      _teacherLogs[code]!['calls_count'] = (_teacherLogs[code]!['calls_count'] ?? 0) + 1;
    });
    final Uri launchUri = Uri(scheme: 'tel', path: phone);
    launchUrl(launchUri);
  }

  void _showUserGuide(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('دليل استخدام بوابة الأساتذة', style: TextStyle(color: Color(0xFF38BDF8))),
          content: const Text('يمكنك التواصل المباشر مع الأساتذة عبر واتساب أو الاتصال، واستخراج تقارير التكليفات واستعمالات الزمن.', style: TextStyle(color: Colors.white, fontSize: 12)),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ),
      ),
    );
  }

  void _showArchiveReports(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('أرشيف إشعارات الأساتذة', style: TextStyle(color: Color(0xFFFDE047))),
          content: const Text('سجل كامل بالإشعارات والاتصالات الصادرة للأساتذة.', style: TextStyle(color: Colors.white, fontSize: 12)),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        bottomNavigationBar: Container(
          padding: const EdgeInsets.all(10),
          color: const Color(0xFF111827),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showUserGuide(context),
                  icon: const Icon(Icons.menu_book, size: 14, color: Colors.white),
                  label: const Text('الدليل', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  onTap: () => showAdministrationContactsDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F2937),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF3B82F6), width: 1),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('ARJAN', style: TextStyle(color: Color(0xFFFDE047), fontSize: 10, fontWeight: FontWeight.bold)),
                            SizedBox(width: 3),
                            Icon(Icons.phone_in_talk, size: 10, color: Color(0xFF34D399)),
                          ],
                        ),
                        SizedBox(height: 1),
                        Text('0706438755', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showArchiveReports(context),
                  icon: const Icon(Icons.folder_shared, size: 14, color: Colors.white),
                  label: const Text('الأرشيف', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669), padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            ],
          ),
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF1E1B4B), Color(0xFF111827)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () {
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context);
                            } else {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(builder: (context) => const DashboardPage()),
                              );
                            }
                          },
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('بوابة الأساتذة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 3),
                          Text(
                            _regionInfo.isNotEmpty ? '$_schoolName\n$_regionInfo' : _schoolName,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11, color: Color(0xFFE0E7FF), height: 1.1),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.white),
                          onPressed: () => _refreshTeachersData(showSnackBar: true),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // 🟢 خانة البحث مع أزرار التحديد المتعدد في نفس السطر
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: _filterSearch,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'ابحث باسم الأستاذ أو المادة أو القسم...',
                          labelStyle: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          prefixIcon: const Icon(Icons.search, color: Color(0xFF15803D), size: 18),
                          filled: true,
                          fillColor: const Color(0xFF1F2937),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          _isSelectionMode = !_isSelectionMode;
                          if (!_isSelectionMode) _selectedTeacherCodes.clear();
                        });
                      },
                      icon: Icon(_isSelectionMode ? Icons.close : Icons.checklist, color: Colors.white, size: 20),
                      tooltip: _isSelectionMode ? 'إلغاء التحديد' : 'تحديد متعدد',
                      style: IconButton.styleFrom(
                        backgroundColor: _isSelectionMode ? Colors.red : Colors.blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (_isSelectionMode) ...[
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            if (_selectedTeacherCodes.length == _searchResults.length) {
                              _selectedTeacherCodes.clear();
                            } else {
                              _selectedTeacherCodes = _searchResults.map((t) => t['code'].toString()).toList();
                            }
                          });
                        },
                        icon: const Icon(Icons.done_all, size: 14, color: Colors.white),
                        label: const Text('الكل', style: TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10)),
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: _selectedTeacherCodes.isEmpty ? null : () => _showTeachersBulkActionDialog(context),
                        icon: const Icon(Icons.send, size: 14, color: Colors.white),
                        label: Text('إجراء (${_selectedTeacherCodes.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                // 🟢 2. الأزرار المتبقية تحت خانة البحث (للحفاظ على المساحة)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    IconButton(
                      onPressed: () => _showNotesRemindersDialog(context),
                      icon: Badge(
                        isLabelVisible: globalNotesRows.isEmpty || _isNotesReminderDateActive(),
                        backgroundColor: Colors.red,
                        label: const Text('!', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        child: const Icon(Icons.edit_note, color: Colors.white, size: 20),
                      ),
                      tooltip: globalNotesRows.isEmpty
                          ? '🚨 لم يتم مسك النقط بعد! اضغط لتذكير ومتابعة الأساتذة'
                          : (_isNotesReminderDateActive() ? '🚨 حان موعد تذكير ومتابعة مسك النقط!' : 'تذكير ومتابعة مسك النقط'),
                      style: IconButton.styleFrom(
                        backgroundColor: (globalNotesRows.isEmpty || _isNotesReminderDateActive()) ? const Color(0xFFDC2626) : const Color(0xFF8B5CF6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showDirectedStudentsSelectionDialog(context),
                      icon: const Icon(Icons.directions_walk, color: Colors.white, size: 20),
                      tooltip: 'الموجهون إلى الإدارة',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showTeacherNotificationWizard(context, isHealth: true),
                      icon: const Icon(Icons.health_and_safety, color: Colors.white, size: 20),
                      tooltip: 'الحالة الصحية للتلميذ',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF10B981), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                    ),
                    // 🟢 الزر الجديد: تواصل أولياء الأمور مع أساتذة القسم (تجميع ملاحظات السلوك والمشاركة والنقط)
                    // الزر الموحد الجديد
                    IconButton(
                      onPressed: () => _showParentsTeachersCombinedOptions(context),
                      icon: const Icon(Icons.supervisor_account, color: Colors.white, size: 20),
                      tooltip: 'تواصل الأولياء مع الأساتذة',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showTeacherNotificationWizard(context, isHealth: false),
                      icon: const Icon(Icons.gavel, color: Colors.white, size: 20),
                      tooltip: 'تتبع الحالات الانضباطية',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFFEF4444), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                    ),
                    IconButton(
                      onPressed: _toggleNoPhoneFilter,
                      icon: Icon(
                        _showingNoPhoneOnly ? Icons.phone_disabled : Icons.phone_disabled_outlined,
                        color: _showingNoPhoneOnly ? const Color(0xFFFDE047) : Colors.white70,
                        size: 20,
                      ),
                      tooltip: _showingNoPhoneOnly ? 'عرض الكل' : 'تصفية الأساتذة بدون هاتف',
                      style: IconButton.styleFrom(
                        backgroundColor: _showingNoPhoneOnly ? const Color(0xFFB45309) : const Color(0xFF374151),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.all(8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: _searchResults.isEmpty
                              ? const Center(
                            child: Text(
                              'لا توجد بيانات أساتذة\nاضغط زر التحديث 🔄',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54, fontSize: 12),
                            ),
                          )
                              : ListView.builder(
                            itemCount: _searchResults.length,
                            itemBuilder: (context, index) {
                              return _buildTeacherTileItem(_searchResults[index]);
                            },
                          ),
                        ),
                      ), // إغلاق Expanded (flex: 3) فقط
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 7,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xFF1F2937), borderRadius: BorderRadius.circular(10)),
                          child: _selectedTeacherDetails == null
                              ? const Center(child: Text('اختر أستاذاً لعرض التفاصيل ولوحة الإشعارات', style: TextStyle(color: Colors.grey, fontSize: 12)))
                              : ListView(
                            children: [
                              const Text('📌 معلومات الأستاذ(ة) والمتابعة الإدارية', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 14)),
                              const Divider(color: Color(0xFF374151)),

                              Row(
                                children: [
                                  const Text('• المادة: ', style: TextStyle(color: Colors.white70, fontSize: 12)),
                                  Text(_selectedTeacherDetails!['subject'] ?? 'غير محدد', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 8),

                              const Text('• الأقسام المسندة:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6.0,
                                runSpacing: 6.0,
                                children: (_selectedTeacherDetails!['classes'] ?? 'غير محدد').toString().split(',').map((cls) {
                                  String cleanCls = cls.trim();
                                  if (cleanCls.isEmpty) return const SizedBox.shrink();
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(color: const Color(0xFF374151), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFF4B5563))),
                                    child: Text(cleanCls, style: const TextStyle(color: Color(0xFFE5E7EB), fontSize: 10, fontWeight: FontWeight.w600)),
                                  );
                                }).toList(),
                              ),

                              const Divider(color: Color(0xFF374151), height: 25),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text('👤 الأستاذ(ة): ${_selectedTeacherDetails!['name']}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                                  ),
                                  if (_selectedTeacherDetails!['phone'] != 'غير متوفر' && _selectedTeacherDetails!['phone'].toString().trim().isNotEmpty)
                                    ElevatedButton.icon(
                                      onPressed: () => _showWhatsAppTemplates(context, _selectedTeacherDetails!['phone'], _selectedTeacherDetails!['name'], _selectedTeacherDetails!['code']),
                                      icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                                      label: const Text('واتساب', style: TextStyle(color: Colors.white, fontSize: 9)),
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 24)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),

                              InkWell(
                                onTap: () => _makePhoneCallWithCounter(_selectedTeacherDetails!['phone'], _selectedTeacherDetails!['code']),
                                onLongPress: () {
                                  String phone = (_selectedTeacherDetails!['رقم الهاتف'] ?? _selectedTeacherDetails!['phone'] ?? '').toString();
                                  if (phone.isNotEmpty && phone != 'غير متوفر' && phone != 'null') {
                                    Clipboard.setData(ClipboardData(text: phone));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('📋 تم نسخ رقم هاتف الأستاذ بنجاح')),
                                    );
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2.0),
                                  child: Row(
                                    children: [
                                      const Text('📞 هاتف الأستاذ(ة): ', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                      Text(
                                        _selectedTeacherDetails!['phone'] ?? 'غير متوفر',
                                        style: TextStyle(
                                          color: (_selectedTeacherDetails!['phone'] == 'غير متوفر' || _selectedTeacherDetails!['phone'].toString().trim().isEmpty) ? Colors.grey : const Color(0xFF38BDF8),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          decoration: (_selectedTeacherDetails!['phone'] == 'غير متوفر' || _selectedTeacherDetails!['phone'].toString().trim().isEmpty) ? TextDecoration.none : TextDecoration.underline,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      if (_selectedTeacherDetails!['phone'] != 'غير متوفر' && _selectedTeacherDetails!['phone'].toString().trim().isNotEmpty)
                                        const Icon(Icons.phone, size: 12, color: Color(0xFF38BDF8)),
                                    ],
                                  ),
                                ),
                              ),

                              const Divider(color: Color(0xFF374151), height: 25),

                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0xFF374151), borderRadius: BorderRadius.circular(8)),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  children: [
                                    Text('📞 مكالمات صادرة: ${_getTeacherLog(_selectedTeacherDetails!['code'])['calls_count']}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                                    Text('💬 إشعارات مرسلة: ${_getTeacherLog(_selectedTeacherDetails!['code'])['notifications_count']}', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ), // إغلاق Expanded (flex: 7)
                    ], // إغلاق قائمة عناصر Row
                  ), // إغلاق Row
                ), // إغلاق Expanded الخارجي
              ],
            ), // إغلاق Column
          ), // إغلاق Padding
        ), // إغلاق Container (الخاص بالـ body)
      ), // إغلاق Scaffold (تمت إضافته لرفع الخطأ)
    ); // إغلاق Directionality وتصريح return
  }
}

// 1. دالة توليد بيانات الأساتذة
List generateTeachersPortalData(List timetableRows, List profsRows) {
  Map<String, Set<String>> teacherClassesMap = {};
  Map<String, String> teacherSubjectMap = {};

  for (var row in timetableRows) {
    String teacher = row['Teachers']?.toString().trim() ?? row['teacher']?.toString().trim() ?? '';
    String className = row['Students Sets']?.toString().trim() ?? row['class']?.toString().trim() ?? '';
    String subject = row['Subject']?.toString().trim() ?? row['subject']?.toString().trim() ?? '';

    if (teacher.isNotEmpty && teacher != 'null') {
      teacherClassesMap.putIfAbsent(teacher, () => {});
      if (className.isNotEmpty && className != 'null') teacherClassesMap[teacher]!.add(className);
      if (subject.isNotEmpty && subject != 'null') teacherSubjectMap[teacher] = subject;
    }
  }

  List finalTeachersList = [];
  int idCounter = 1;
  Set<String> processedNames = {};

  for (var prof in profsRows) {
    String profName = (prof['اسم الاستاذ'] ?? prof['اسم الأستاذ'] ?? prof['name'] ?? prof['المدرس'] ?? '').toString().trim();
    if (profName.isEmpty || processedNames.contains(profName)) continue;

    processedNames.add(profName);

    String codeSubject = (prof['المادة'] ?? '').toString().trim();
    if (codeSubject.isEmpty || codeSubject == 'null' || codeSubject == 'nan') {
      codeSubject = '';
    }

    String profSubject = (prof['المادة المدرّسة'] ?? prof['المادة المدرسة'] ?? prof['المادة_المدرسة'] ?? prof['subject'] ?? prof['المادة'])?.toString().trim() ?? '';
    if (profSubject.isEmpty || profSubject == 'null' || profSubject == 'nan') {
      profSubject = 'غير محدد';
    }

    Set<String> matchedClasses = {};
    teacherClassesMap.forEach((tName, cSet) {
      if (tName == profName || tName.contains(profName) || profName.contains(tName)) {
        matchedClasses.addAll(cSet);
        if (profSubject == 'غير محدد' && teacherSubjectMap.containsKey(tName)) {
          profSubject = teacherSubjectMap[tName]!;
        }
      }
    });

    String rawPhone = (prof['رقم الهاتف'] ?? prof['phone'] ?? prof['الهاتف'])?.toString().trim() ?? '';
    if (rawPhone.endsWith('.0')) {
      rawPhone = rawPhone.substring(0, rawPhone.length - 2);
    }

    String lowerPhone = rawPhone.toLowerCase();
    bool isNoPhone = rawPhone.isEmpty || lowerPhone == 'null' || lowerPhone == 'nan' || lowerPhone == '0' || rawPhone == '-' || rawPhone.contains('غير متوفر');

    String finalPhone;
    if (isNoPhone) {
      finalPhone = 'غير متوفر';
    } else {
      if (rawPhone.length == 9 && !rawPhone.startsWith('0')) {
        rawPhone = '0$rawPhone';
      }
      finalPhone = rawPhone;
    }

    finalTeachersList.add({
      'code': 'T${idCounter.toString().padLeft(3, '0')}',
      'name': profName,
      'code_subject': codeSubject,
      'subject': profSubject,
      'classes': matchedClasses.isEmpty ? 'غير محدد' : matchedClasses.join(', '),
      'phone': finalPhone,
      'رقم الهاتف': finalPhone,
    });
    idCounter++;
  }

  teacherClassesMap.forEach((teacherName, classesSet) {
    String cleanName = teacherName.trim();
    if (!processedNames.any((p) => p == cleanName || p.contains(cleanName) || cleanName.contains(p))) {
      processedNames.add(cleanName);
      finalTeachersList.add({
        'code': 'T${idCounter.toString().padLeft(3, '0')}',
        'name': cleanName,
        'code_subject': '',
        'subject': teacherSubjectMap[cleanName] ?? 'غير محدد',
        'classes': classesSet.join(', '),
        'phone': 'غير متوفر',
        'رقم الهاتف': 'غير متوفر',
      });
      idCounter++;
    }
  });

  return finalTeachersList;
}


class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _schoolCode = 'XYZ';
  bool _isMasterDevice = false;
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  String? _schoolLogoBase64;
  String? _ministryLogoBase64;
  String _currentDeviceId = 'PC-ARJAN-01';
  StreamSubscription<DocumentSnapshot>? _deviceStatusSubscription; // 👈 الآن أصبح مستخدماً

  @override
  void initState() {
    super.initState();
    _loadSettingsData().then((_) {
      _listenToDeviceActivationStatus(); // 👈 تفعيل المراقبة هنا
    });
  }

  @override
  void dispose() {
    _deviceStatusSubscription?.cancel(); // 👈 إلغاء الاشتراك عند إغلاق الصفحة (مهم جداً لتفادي تسريب الذاكرة)
    super.dispose();
  }
  void showPendingDevicesDialog(BuildContext context, String schoolCode) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('📋 طلبات الأجهزة المعلقة', style: TextStyle(color: Colors.white, fontSize: 16)),
          content: SizedBox(
            width: 400,
            height: 300,
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('schools')
                  .doc(schoolCode)
                  .collection('devices')
                  .where('status', isEqualTo: 'pending')
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                var docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return const Center(child: Text('لا توجد طلبات معلقة حالياً', style: TextStyle(color: Colors.white54)));
                }

                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    var device = docs[index].data() as Map<String, dynamic>;
                    String devId = docs[index].id;

                    return ListTile(
                      title: Text(device['admin_name'] ?? 'بدون اسم', style: const TextStyle(color: Colors.white)),
                      subtitle: Text('${device['admin_phone']} | $devId', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                        onPressed: () async {
                          // تحديث حالة الجهاز إلى approved
                          await FirebaseFirestore.instance
                              .collection('schools')
                              .doc(schoolCode)
                              .collection('devices')
                              .doc(devId)
                              .update({'status': 'approved'});

                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('✅ تم قبول الجهاز بنجاح!')),
                            );
                          }
                        },
                        child: const Text('موافقة', style: TextStyle(color: Colors.white)),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildMemberTile(Map<String, dynamic> deviceData) {
    String name = deviceData['admin_name'] ?? 'مستخدم';
    String role = deviceData['user_role'] ?? '';
    String subject = deviceData['subject'] ?? '';

    // 🟢 تحديد المهمة مباشرة: إذا دخل من تطبيق التدبير تكون "إداري"، وإذا كان من تطبيق التواصل تكون مادته (مثلاً PC) مباشرة
    String taskDisplay = (role == 'إداري' || subject == 'إدارة' || subject.isEmpty)
        ? 'إداري'
        : subject;

    return ListTile(
      leading: const Icon(Icons.person, color: Color(0xFF38BDF8)),
      title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      subtitle: Text(
        taskDisplay, // 🟢 تظهر "إداري" أو "PC" مباشرة بدون إلحاق كلمة (المهمة)
        style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
      ),
      trailing: Text(
        deviceData['status'] == 'approved' ? '🟢 مفعّل' : '⏳ قيد الانتظار',
        style: TextStyle(color: deviceData['status'] == 'approved' ? Colors.green : Colors.orange, fontSize: 11),
      ),
    );
  }

  Future<void> _loadSettingsData() async {
    final prefs = await SharedPreferences.getInstance();
    _schoolCode = prefs.getString('school_code') ?? 'XYZ';

    String savedName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';

    String rawRegion = prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ?? '';

    String cleanedRegion = rawRegion
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();

    if (mounted) {
      setState(() {
        if (savedName.isNotEmpty) _schoolName = savedName;
        _regionInfo = cleanedRegion;
        _schoolLogoBase64 = prefs.getString('school_logo_base64');
        _ministryLogoBase64 = prefs.getString('ministry_logo_base64');
      });
    }

    final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    try {
      if (kIsWeb) {
        _currentDeviceId = 'WEB-ARJAN-01';
      } else if (Platform.isAndroid) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        _currentDeviceId = androidInfo.id.toUpperCase();
      } else if (Platform.isWindows) {
        WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        _currentDeviceId = winInfo.deviceId.toUpperCase();
      }
    } catch (_) {}

    try {
      var devicesSnapshot = await FirebaseFirestore.instance
          .collection('schools')
          .doc(_schoolCode)
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();

      if (mounted) {
        setState(() {
          if (devicesSnapshot.docs.isNotEmpty && devicesSnapshot.docs.first.id == _currentDeviceId) {
            _isMasterDevice = true;
          } else {
            _isMasterDevice = false;
          }
        });
      }
    } catch (_) {}

    _listenToDeviceActivationStatus();
  }

  Future<void> _pickLogo(bool isSchoolLogo) async {
    try {
      const XTypeGroup imageGroup = XTypeGroup(
        label: 'Images',
        extensions: <String>['jpg', 'jpeg', 'png', 'gif', 'webp'],
      );

      // اختيار الصورة
      final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[imageGroup]);

      if (file != null) {
        // قراءة الصورة كـ Bytes (تعمل بنجاح على الويندوز والويب والأندرويد)
        Uint8List fileBytes = await file.readAsBytes();

        String base64Image = base64Encode(fileBytes);
        final prefs = await SharedPreferences.getInstance();

        if (isSchoolLogo) {
          await prefs.setString('school_logo_base64', base64Image);
          setState(() => _schoolLogoBase64 = base64Image);
        } else {
          await prefs.setString('ministry_logo_base64', base64Image);
          setState(() => _ministryLogoBase64 = base64Image);
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isSchoolLogo ? '✅ تم تحميل لوغو المؤسسة بنجاح' : '✅ تم تحميل لوغو الوزارة بنجاح'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ خطأ أثناء اختيار الصورة: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showIncomingInviteDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('🔔 دعوة انضمام للمؤسسة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: Text('لقد قام المشرف على مؤسسة $_schoolName بدعوتك للانضمام كمشارك في إدارة المؤسسة. هل توافق على الانضمام؟', style: const TextStyle(color: Colors.white, fontSize: 13)),
            actions: [
              ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('devices')
                      .doc(_currentDeviceId)
                      .update({'status': 'approved'});

                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString('school_code', _schoolCode);
                  await prefs.setBool('is_app_activated', true);

                  if (context.mounted) Navigator.of(context).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تمت الموافقة على الانضمام بنجاح')));
                  }
                  setState(() {});
                },
                icon: const Icon(Icons.check, size: 14, color: Colors.white),
                label: const Text('موافق ✅', style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('devices')
                      .doc(_currentDeviceId)
                      .delete();
                  if (!context.mounted) return;
                  Navigator.of(context).pop();

                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('is_app_activated', false);

// 👈 التغيير هنا: كنستعملو context.mounted عوض mounted بوحدها
                  if (context.mounted) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (context) => const DashboardPage()),
                    );
                  }
                },
                icon: const Icon(Icons.close, size: 14, color: Colors.white),
                label: const Text('رفض ❌', style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _listenToDeviceActivationStatus() {
    if (_schoolCode.isEmpty || _currentDeviceId.isEmpty) return;
    _deviceStatusSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(_schoolCode)
        .collection('devices')
        .doc(_currentDeviceId)
        .snapshots()
        .listen((docSnapshot) {
      if (docSnapshot.exists && docSnapshot.data() != null) {
        String status = docSnapshot.data()!['status'] ?? 'approved';
        if (status == 'pending_invite') {
          _showIncomingInviteDialog();
        }
      }
    });
  }

  void _showActiveDevicesListDialog(BuildContext context) {
    final TextEditingController searchMemberController = TextEditingController();
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF1F2937),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('👥 الأعضاء المشتركين في المؤسسة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold)),
                    if (_isMasterDevice)
                      IconButton(
                        onPressed: () {
                          _showAdminInviteDialog(context, searchMemberController.text.trim());
                        },
                        icon: const Icon(Icons.person_add, color: Color(0xFF25D366), size: 22),
                        tooltip: 'دعوة عضو جديد (واتساب)',
                      ),
                  ],
                ),
                content: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.95,
                  height: MediaQuery.of(context).size.height * 0.65,
                  child: Column(
                    children: [
                      if (_isMasterDevice) ...[
                        TextField(
                          controller: searchMemberController,
                          onChanged: (_) => setStateDialog(() {}),
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: '🔍 ابحث بالاسم أو رقم الهاتف لدعوة عضو...',
                            hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child: StreamBuilder<QuerySnapshot>(
                          stream: FirebaseFirestore.instance
                              .collection('schools')
                              .doc(_schoolCode)
                              .collection('devices')
                              .orderBy('activated_at', descending: false)
                              .snapshots(),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8)));
                            }
                            var docs = snapshot.data!.docs;

                            if (_isMasterDevice && searchMemberController.text.trim().isNotEmpty) {
                              String query = searchMemberController.text.trim().toLowerCase();
                              docs = docs.where((doc) {
                                var data = doc.data() as Map<String, dynamic>;
                                String name = (data['admin_name'] ?? '').toString().toLowerCase();
                                String phone = (data['admin_phone'] ?? '').toString().toLowerCase();
                                return name.contains(query) || phone.contains(query);
                              }).toList();
                            }

                            if (docs.isEmpty) {
                              return Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Text('لا يوجد أعضاء مسجلين أو مطابقين للبحث.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                                    const SizedBox(height: 10),
                                    if (_isMasterDevice)
                                      ElevatedButton.icon(
                                        onPressed: () {
                                          _showAdminInviteDialog(context, searchMemberController.text.trim());
                                        },
                                        icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                                        label: const Text('إرسال دعوة انضمام (واتساب)', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF25D366),
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            }
                            return ListView.builder(
                              itemCount: docs.length,
                              itemBuilder: (context, index) {
                                var dData = docs[index].data() as Map<String, dynamic>;
                                String devId = docs[index].id;
                                String adminName = dData['admin_name'] ?? 'مسؤول المؤسسة';
                                String adminPhone = dData['admin_phone'] ?? 'غير متوفر';
                                String deviceStatus = dData['status'] ?? 'approved';
                                bool isMaster = index == 0;

                                return Card(
                                  color: const Color(0xFF374151),
                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Row(
                                      children: [
                                        Icon(isMaster ? Icons.star : Icons.person, color: isMaster ? const Color(0xFFFDE047) : const Color(0xFF38BDF8), size: 22),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '$adminName ${isMaster ? '(المشرف الرئيسي)' : '(عضو مشترك)'}',
                                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                              ),
                                              const SizedBox(height: 2),
                                              Text('الهاتف: $adminPhone', style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 11)),
                                            ],
                                          ),
                                        ),
                                        // أزرار التحكم وحذف العضو للمشرف الرئيسي
                                        if (_isMasterDevice && !isMaster) ...[
                                          if (deviceStatus == 'pending_invite')
                                            const Text('⏳ بانتظار الرد', style: TextStyle(color: Colors.orange, fontSize: 10))
                                          else if (deviceStatus != 'approved')
                                            ElevatedButton(
                                              onPressed: () async {
                                                await FirebaseFirestore.instance
                                                    .collection('schools')
                                                    .doc(_schoolCode)
                                                    .collection('devices')
                                                    .doc(devId)
                                                    .update({'status': 'pending_invite'});
                                                setStateDialog(() {});
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📤 تم إرسال طلب الانضمام لعضو المؤسسة بنجاح')));
                                                }
                                              },
                                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
                                              child: const Text('طلب الانضمام', style: TextStyle(color: Colors.white, fontSize: 10)),
                                            ),
                                          const SizedBox(width: 4),
                                          // 🗑️ زر حذف العضو المشترك
                                          IconButton(
                                            onPressed: () => _confirmDeleteMemberDialog(context, devId, adminName),
                                            icon: const Icon(Icons.delete_forever, color: Color(0xFFEF4444), size: 22),
                                            tooltip: 'حذف العضو من المؤسسة',
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 13)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
  void _confirmDeleteMemberDialog(BuildContext context, String devId, String memberName) {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('⚠️ تأكيد حذف عضو مشترك', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Text('هل أنت متأكد من إلغاء تفعيل وحذف العضو ($memberName) من المؤسسة؟', style: const TextStyle(color: Colors.white, fontSize: 12)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('إلغاء', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  try {
                    await FirebaseFirestore.instance
                        .collection('schools')
                        .doc(_schoolCode)
                        .collection('devices')
                        .doc(devId)
                        .delete();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('🗑️ تم حذف العضو ($memberName) بنجاح')));
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('❌ تعذر الحذف: $e')));
                    }
                  }
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                child: const Text('تأكيد الحذف', style: TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ],
          ),
        );
      },
    );
  }
  void _showPendingDevicesDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('📱 طلبات الأجهزة الجديدة (قيد الانتظار)', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: SizedBox(
              width: MediaQuery.of(context).size.width * 0.95,
              height: MediaQuery.of(context).size.height * 0.7,
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('schools')
                    .doc(_schoolCode)
                    .collection('devices')
                    .where('status', isEqualTo: 'pending')
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  var docs = snapshot.data!.docs;
                  if (docs.isEmpty) {
                    return const Center(child: Text('لا توجد أي طلبات أجهزة معلقة حالياً.', style: TextStyle(color: Colors.grey, fontSize: 13)));
                  }
                  return ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      var dData = docs[index].data() as Map<String, dynamic>;
                      String devId = docs[index].id;
                      String adminName = dData['admin_name'] ?? 'بدون اسم';
                      String adminPhone = dData['admin_phone'] ?? 'غير متوفر';

                      return Card(
                        color: const Color(0xFF374151),
                        child: Padding(
                          padding: const EdgeInsets.all(10.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('الاسم: $adminName', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 2),
                              Text('رقم الهاتف: $adminPhone', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () async {
                                        await FirebaseFirestore.instance
                                            .collection('schools')
                                            .doc(_schoolCode)
                                            .collection('devices')
                                            .doc(devId)
                                            .update({'status': 'approved'});
                                        if (context.mounted) Navigator.pop(context);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ تمت الموافقة على الجهاز بنجاح!')));
                                        }
                                      },
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), padding: const EdgeInsets.symmetric(vertical: 6)),
                                      child: const Text('موافقة', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () async {
                                        await FirebaseFirestore.instance
                                            .collection('schools')
                                            .doc(_schoolCode)
                                            .collection('devices')
                                            .doc(devId)
                                            .delete();
                                        if (context.mounted) Navigator.pop(context);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('❌ تم رفض طلب الجهاز بنجاح')));
                                        }
                                      },
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), padding: const EdgeInsets.symmetric(vertical: 6)),
                                      child: const Text('رفض', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 14)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showAdminInviteDialog(BuildContext context, String initialQuery) {
    final TextEditingController phoneController = TextEditingController();
    if (RegExp(r'^\d+$').hasMatch(initialQuery)) {
      phoneController.text = initialQuery;
    }

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('📥 دعوة عضو جديد عبر الواتساب', style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('أدخل رقم هاتف العضو لإرسال دعوة الانضمام وكود المؤسسة مباشرة عبر الواتساب:', style: TextStyle(color: Colors.white, fontSize: 12)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: 'مثال: 06XXXXXXXX',
                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    isDense: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  if (phoneController.text.trim().isNotEmpty) {
                    _sendAdminWhatsAppInvite(phoneController.text.trim());
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
                icon: const Icon(Icons.send, size: 14, color: Colors.white),
                label: const Text('إرسال الدعوة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendAdminWhatsAppInvite(String phoneNumber) async {
    String cleanPhone = phoneNumber.replaceAll(RegExp(r'\s+'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '+212${cleanPhone.substring(1)}';
    }
    String message = 'السلام عليكم، تمت دعوتك للانضمام إلى إدارة مؤسستنا في تطبيق (أرجان للتدبير المدرسي).\nالمرجو فتح التطبيق وإدخال كود المؤسسة التالي لتفعيل حسابك:\n*$_schoolCode*';
    String encodedMessage = Uri.encodeComponent(message);
    final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
    try {
      bool launched = await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(whatsappUri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('الإعدادات وإدارة المؤسسة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          elevation: 0,
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              const Text('إدارة الحساب والمؤسسة', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 10),

              Card(
                color: const Color(0xFF1F2937),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.school, color: Color(0xFFFDE047)),
                      title: const Text('اسم المؤسسة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          _regionInfo.isNotEmpty ? '$_schoolName\n$_regionInfo' : _schoolName,
                          style: const TextStyle(color: Colors.white70, height: 1.3)
                      ),
                    ),
                    const Divider(color: Colors.grey),
                    ListTile(
                      leading: const Icon(Icons.image, color: Colors.blue),
                      title: const Text('شعارات المؤسسة والوزارة', style: TextStyle(color: Colors.white)),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _pickLogo(true),
                                icon: const Icon(Icons.upload, size: 16, color: Colors.white),
                                label: Text(_schoolLogoBase64 != null ? 'تم رفع الشعار' : 'لوغو المؤسسة', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _schoolLogoBase64 != null ? const Color(0xFF059669) : Colors.blueGrey,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _pickLogo(false),
                                icon: const Icon(Icons.upload, size: 16, color: Colors.white),
                                label: Text(_ministryLogoBase64 != null ? 'تم رفع الشعار' : 'لوغو الوزارة', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _ministryLogoBase64 != null ? const Color(0xFF059669) : Colors.blueGrey,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // كارت إدارة الأعضاء المشتركين مع إظهار عدد الحسابات المفعلة حياً من Firebase
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('schools')
                    .doc(_schoolCode)
                    .collection('devices')
                    .snapshots(),
                builder: (context, snapshot) {
                  int activeCount = 0;
                  if (snapshot.hasData) {
                    activeCount = snapshot.data!.docs.where((d) => (d.data() as Map<String, dynamic>)['status'] == 'approved').length;
                  }
                  return Card(
                    color: const Color(0xFF1F2937),
                    child: ListTile(
                      leading: const Icon(Icons.people, color: Color(0xFF3B82F6)),
                      title: const Text('الأعضاء المشتركين والأجهزة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text('الأعضاء المفعّلون حالياً: ($activeCount هاتف مفعل)', style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.white54),
                      onTap: () => _showActiveDevicesListDialog(context),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),

              // كارت الطلبات المعلقة للأجهزة الجديدة
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('schools')
                    .doc(_schoolCode)
                    .collection('devices')
                    .where('status', isEqualTo: 'pending')
                    .snapshots(),
                builder: (context, snapshot) {
                  int pendingCount = (snapshot.hasData) ? snapshot.data!.docs.length : 0;
                  return Card(
                    color: const Color(0xFF1F2937),
                    child: ListTile(
                      leading: Icon(Icons.devices, color: pendingCount > 0 ? Colors.orange : Colors.grey),
                      title: const Text('طلبات الأجهزة الجديدة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        pendingCount > 0 ? '⚠️ توجد طلبات معلقة بانتظار موافقتك ($pendingCount)' : 'لا توجد طلبات معلقة حالياً',
                        style: TextStyle(color: pendingCount > 0 ? const Color(0xFFFDE047) : Colors.white70, fontSize: 12),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.white54),
                      onTap: () => _showPendingDevicesDialog(context),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}



class WeeklyAbsenceBridgeService {

  /// دالة مساعدة لجلب مسار ملف exe بشكل ديناميكي (سواء أثناء التطوير أو بعد التثبيت)
  static Future<String> _getExePath() async {
    final String appDir = File(Platform.resolvedExecutable).parent.path;

    // الخيار 1: المسار بعد بناء التطبيق وتثبيته (داخل flutter_assets)
    String exePath = '$appDir\\data\\flutter_assets\\assets\\bin\\generate_pdf_word.exe';

    // الخيار 2: المسار المباشر بجهة الملف التنفيذي
    if (!await File(exePath).exists()) {
      exePath = '$appDir\\assets\\bin\\generate_pdf_word.exe';
    }

    // الخيار 3: المسار الاحتياطي أثناء التطوير (Development Mode)
    if (!await File(exePath).exists()) {
      exePath = '${Directory.current.path}\\assets\\bin\\generate_pdf_word.exe';
    }

    return exePath;
  }

  static Future<void> generateWeeklyPdfWithPython({
    required String startDateStr,
    required List<String> selectedClasses,
    required List<dynamic> studentsData,
    required List<dynamic> timetableData,
    required String action,
    String templateType = 'standard',
    required String outputPdfPath,
  }) async {
    try {
      final Map<String, dynamic> payload = {
        "start_date": startDateStr,
        "selected_classes": selectedClasses,
        "students": studentsData,
        "timetable": timetableData,
        "action": action,
        "template_type": templateType,
        "output_path": outputPdfPath,
      };

      // 🟢 الحفظ في مجلد النظام المؤقت
      final String tempPath = '${Directory.systemTemp.path}\\temp_params.json';
      final tempJsonFile = File(tempPath);
      await tempJsonFile.writeAsString(jsonEncode(payload), encoding: utf8);

      // 🟢 جلب المسار الصحيح لـ exe
      final String exePath = await _getExePath();

      if (!await File(exePath).exists()) {
        throw Exception("لم يتم العثور على ملف generate_pdf_word.exe في المسار:\n$exePath");
      }

      final ProcessResult result = await Process.run(exePath, [tempJsonFile.path]);

      if (await tempJsonFile.exists()) {
        await tempJsonFile.delete();
      }

      if (result.exitCode != 0 || !result.stdout.toString().contains("SUCCESS")) {
        throw Exception(result.stderr.toString().isNotEmpty ? result.stderr.toString() : "فشل تشغيل ملف التوليد");
      }
    } catch (e) {
      rethrow;
    }
  }

  // دالة توليد أوراق السماح بالدخول الفارغة عبر ملف Python/Exe
  static Future<void> generateBlankAdmissionPermitPdf({
    required String outputPdfPath,
    String templateType = 'admission_permit',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String schoolName = prefs.getString('saved_school_name') ?? prefs.getString('school_name') ?? '';
      final String directorate = (prefs.getString('saved_region_info') ?? prefs.getString('school_region') ?? '')
          .replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

      final Map<String, dynamic> payload = {
        "action": "generate_admission_permit",
        "template_type": templateType,
        "output_path": outputPdfPath,
        "school_name": schoolName,
        "directorate": directorate,
      };

      // 🟢 الحفظ في مجلد النظام المؤقت
      final String tempPath = '${Directory.systemTemp.path}\\temp_params.json';
      final tempJsonFile = File(tempPath);
      await tempJsonFile.writeAsString(jsonEncode(payload), encoding: utf8);

      // 🟢 جلب المسار الصحيح لـ exe
      final String exePath = await _getExePath();

      if (!await File(exePath).exists()) {
        throw Exception("لم يتم العثور على ملف generate_pdf_word.exe في المسار:\n$exePath");
      }

      final ProcessResult result = await Process.run(exePath, [tempJsonFile.path]);

      if (await tempJsonFile.exists()) {
        await tempJsonFile.delete();
      }

      if (result.exitCode != 0 || !result.stdout.toString().contains("SUCCESS")) {
        throw Exception(result.stderr.toString().isNotEmpty ? result.stderr.toString() : "فشل تشغيل ملف التوليد");
      }
    } catch (e) {
      rethrow;
    }
  }
}