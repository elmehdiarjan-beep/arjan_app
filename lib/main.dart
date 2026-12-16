import 'services/update_checker_service.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'dart:async';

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
  final messenger = ScaffoldMessenger.of(context);
  final prefs = await SharedPreferences.getInstance();

  String schoolCode = (prefs.getString('school_code') ??
      prefs.getString('activated_school_code') ??
      '')
      .trim();

  if (schoolCode.isNotEmpty) {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .get();
      if (doc.exists && doc.data()?['admin_contacts'] != null) {
        final Map<String, dynamic> cloudContacts =
        Map<String, dynamic>.from(doc.data()!['admin_contacts'] as Map);
        for (final entry in cloudContacts.entries) {
          await prefs.setString(entry.key, entry.value.toString());
        }
      }
    } catch (e) {
      debugPrint('Cloud Admin Contacts Load Error: $e');
    }
  }

  if (!context.mounted) return;

  final dirController =
  TextEditingController(text: prefs.getString('admin_dir') ?? '');
  final nazirController =
  TextEditingController(text: prefs.getString('admin_nazir') ?? '');
  final admin1Controller =
  TextEditingController(text: prefs.getString('admin_ext_1') ?? '');
  final admin2Controller =
  TextEditingController(text: prefs.getString('admin_ext_2') ?? '');
  final adminAst1Controller =
  TextEditingController(text: prefs.getString('admin_ast_1') ?? '');
  final adminAst2Controller =
  TextEditingController(text: prefs.getString('admin_ast_2') ?? '');
  final ecoController =
  TextEditingController(text: prefs.getString('admin_eco') ?? '');
  final secController =
  TextEditingController(text: prefs.getString('admin_sec') ?? '');
  final labController =
  TextEditingController(text: prefs.getString('admin_lab') ?? '');
  final secIn1Controller =
  TextEditingController(text: prefs.getString('admin_secin_1') ?? '');
  final secIn2Controller =
  TextEditingController(text: prefs.getString('admin_secin_2') ?? '');

  showDialog(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: const Color(0xFF1F2937),
        title: Row(
          children: [
            const Icon(Icons.admin_panel_settings,
                color: Color(0xFFFDE047), size: 22),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('🏢 أرقام هواتف الإدارة التربوية',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            ),
            Icon(
              schoolCode.isNotEmpty ? Icons.cloud_done : Icons.cloud_off,
              color: schoolCode.isNotEmpty
                  ? const Color(0xFF34D399)
                  : Colors.orangeAccent,
              size: 18,
            ),
          ],
        ),
        content: SizedBox(
          width: 450,
          height: 400,
          child: ListView(
            children: [
              buildAdminContactItem('المدير', dirController),
              buildAdminContactItem('الناظر', nazirController),
              buildAdminContactItem('الحارس العام 1', admin1Controller),
              buildAdminContactItem('الحارس العام 2', admin2Controller),
              buildAdminContactItem('مساعد الحارس العام 1', adminAst1Controller),
              buildAdminContactItem('مساعد الحارس العام 2', adminAst2Controller),
              buildAdminContactItem('المقتصد', ecoController),
              buildAdminContactItem('الكاتب', secController),
              buildAdminContactItem('محضر المختبر', labController),
              buildAdminContactItem('الأمن الداخلي 1', secIn1Controller),
              buildAdminContactItem('الأمن الداخلي 2', secIn2Controller),
              buildAdminContactItem('ARJAN (رقم المطور)',
                  TextEditingController(text: '0706438755'),
                  isReadOnly: true),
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
              final dialogMessenger = ScaffoldMessenger.of(ctx);
              try {
                const XTypeGroup excelGroup = XTypeGroup(
                    label: 'Excel Files',
                    extensions: <String>['xlsx', 'xls']);
                final XFile? file = await openFile(
                    acceptedTypeGroups: <XTypeGroup>[excelGroup]);
                if (file == null) return;

                final Uint8List bytes = await file.readAsBytes();
                final excel = Excel.decodeBytes(bytes);

                for (final table in excel.tables.keys) {
                  final sheet = excel.tables[table];
                  if (sheet == null) continue;

                  for (final row in sheet.rows) {
                    if (row.length > 6) {
                      final String task =
                          row[5]?.value?.toString().trim() ?? '';
                      String phone = row[6]?.value?.toString().trim() ?? '';

                      if (phone.endsWith('.0')) {
                        phone = phone.substring(0, phone.length - 2);
                      }
                      if (!phone.startsWith('0') && phone.length == 9) {
                        phone = '0$phone';
                      }

                      if (task == 'المدير') dirController.text = phone;
                      if (task == 'الناظر') nazirController.text = phone;
                      if (task == 'الحارس العام 1') {
                        admin1Controller.text = phone;
                      }
                      if (task == 'الحارس العام 2') {
                        admin2Controller.text = phone;
                      }
                      if (task == 'مساعد الحارس العام 1') {
                        adminAst1Controller.text = phone;
                      }
                      if (task == 'مساعد الحارس العام 2') {
                        adminAst2Controller.text = phone;
                      }
                      if (task == 'المقتصد') ecoController.text = phone;
                      if (task == 'الكاتب') secController.text = phone;
                      if (task == 'محضر المختبر') labController.text = phone;
                      if (task == 'الأمن الداخلي 1') {
                        secIn1Controller.text = phone;
                      }
                      if (task == 'الأمن الداخلي 2') {
                        secIn2Controller.text = phone;
                      }
                    }
                  }
                }
                dialogMessenger.showSnackBar(const SnackBar(
                    content: Text(
                        '✅ تم الاستيراد — اضغط على "حفظ" لتأكيد الرفع السحابي'),
                    backgroundColor: Colors.green));
              } catch (e) {
                dialogMessenger.showSnackBar(const SnackBar(
                    content: Text('❌ خطأ في قراءة ملف الإكسل'),
                    backgroundColor: Colors.red));
              }
            },
            icon: const Icon(Icons.file_upload, size: 13, color: Colors.white),
            label: const Text('استيراد',
                style: TextStyle(color: Colors.white, fontSize: 12)),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final Map<String, String> adminContacts = {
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

              for (final entry in adminContacts.entries) {
                await prefs.setString(entry.key, entry.value);
              }

              bool cloudSaved = false;
              if (schoolCode.isNotEmpty) {
                try {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(schoolCode)
                      .set({
                    'admin_contacts': adminContacts,
                    'updated_at': FieldValue.serverTimestamp(),
                  }, SetOptions(merge: true));
                  cloudSaved = true;
                } catch (e) {
                  debugPrint('Cloud Admin Contacts Save Error: $e');
                }
              }

              if (!ctx.mounted) return;
              Navigator.pop(ctx);

              messenger.showSnackBar(
                SnackBar(
                  content: Text(cloudSaved
                      ? '✅ تم حفظ أرقام الإدارة محلياً وسحابياً ☁️ بنجاح'
                      : '✅ تم الحفظ محلياً (تحقق من كود المؤسسة أو الأنترنت للمزامنة السحابية)'),
                  backgroundColor:
                  cloudSaved ? Colors.green : Colors.orange[800],
                ),
              );
            },
            icon: const Icon(Icons.save, size: 13, color: Colors.white),
            label: const Text('حفظ',
                style: TextStyle(color: Colors.white, fontSize: 12)),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF15803D)),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateCheckerService.checkForUpdate(context);
    });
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
    await _saveLocalSchoolCache(prefs);
  }

// 🆕 حساب الموسم الدراسي تلقائياً (ينطلق الموسم في شهر شتنبر 9)
  String _getCurrentSchoolYear([DateTime? refDate]) {
    final dt = refDate ?? DateTime.now();
    if (dt.month >= 9) {
      return '${dt.year}/${dt.year + 1}';
    }
    return '${dt.year - 1}/${dt.year}';
  }

  Future<void> _saveLocalSchoolCache(SharedPreferences prefs) async {
    try {
      final Map<String, String> logoPrefs = {};
      for (final key in prefs.getKeys()) {
        if (key.toLowerCase().contains('logo')) {
          final val = prefs.getString(key);
          if (val != null && val.isNotEmpty) {
            logoPrefs[key] = val;
          }
        }
      }

      final String cachePath = '${Directory.systemTemp.path}\\arjan_school_db_cache.json';
      final Map<String, dynamic> cachePayload = {
        'students': globalStudentsData,
        'tuteurs': globalTuteursDb,
        'teachers': globalProfsRows,
        'timetable': globalTimetableRows,
        'school_name': prefs.getString('saved_school_name') ?? prefs.getString('school_name') ?? '',
        'directorate': (prefs.getString('saved_region_info') ?? prefs.getString('school_region') ?? '')
            .replaceAll('إقليم:', '')
            .replaceAll('إقليم :', '')
            .trim(),
        'academy': prefs.getString('saved_academy') ?? prefs.getString('academy') ?? '',
        'school_year': _getCurrentSchoolYear(),
        'logo_prefs': logoPrefs,
      };
      await File(cachePath).writeAsString(jsonEncode(cachePayload), encoding: utf8);
    } catch (_) {}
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
                    if (globalTimetableRows.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('⚠️ المرجو استيراد ملف استعمال الزمن أولاً من مركز الاستيراد'),
                          backgroundColor: Colors.orange,
                        ),
                      );
                      return;
                    }
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const TimetablePortalPage()),
                    );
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
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const DocumentGeneratorPortalPage(),
                      ),
                    );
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
  String _currentAdminName = 'الإدارة';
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

  Future<void> _recordNotificationInArchive({
    required String studentCode,
    required String messageContent,
    required String category,
    required String communicationType,
  }) async {
    if (studentCode.isEmpty) return;
    var log = _getStudentLog(studentCode);
    log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
    log['communication_type'] = communicationType;
    log['last_violation'] = messageContent;
    log['archive_category'] = category;
    log['violation_count'] = (log['violation_count'] ?? 0) + 1;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String defaultAuthor = _currentAdminName;

    history.add({
      'date': currentDate,
      'category': category,
      'violation': messageContent,
      'author': defaultAuthor,
    });
    log['history'] = history;
    log['author'] = defaultAuthor;

    if (category.contains('المواظبة')) {
      log['violation_type'] = 'سلوك';
    } else if (category.contains('الغياب')) {
      log['violation_type'] = 'غياب';
    } else if (category.contains('الصحية')) {
      log['violation_type'] = 'صحي';
    } else if (category.contains('التسجيل')) {
      log['violation_type'] = 'تسجيلي';
    }

    if (mounted) setState(() {});
    _syncDataToCloudAndMemory();
  }

// 🟢 دالة معالجة وإرسال رسائل الغياب اليومي الموحدة + التسجيل في الأرشيف
  Future<void> _processDailyAbsenceSms(List<dynamic> selectedStudents) async {
    Set<String> uniquePhones = {};
    String message = 'السلام عليكم، نخبركم بتسجيل غياب ابنكم/ابنتكم عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';

    for (var student in selectedStudents) {
      String tuteur = (student['tuteur_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String father = (student['father_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String mother = (student['mother_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');

      bool hasValidPhone = false;
      if (tuteur.isNotEmpty && tuteur.length >= 9) { uniquePhones.add(tuteur); hasValidPhone = true; }
      if (father.isNotEmpty && father.length >= 9) { uniquePhones.add(father); hasValidPhone = true; }
      if (mother.isNotEmpty && mother.length >= 9) { uniquePhones.add(mother); hasValidPhone = true; }

      // تسجيل التلميذ في ملف الغياب بالأرشيف الإداري
      if (hasValidPhone) {
        await _recordNotificationInArchive(
          studentCode: (student['code'] ?? '').toString(),
          messageContent: message,
          category: 'ملف الغياب و التاخر المتكرر',
          communicationType: 'SMS الغياب اليومي 📱',
        );
      }
    }

    List<String> finalPhonesList = uniquePhones.toList();

    if (finalPhonesList.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ لم يتم العثور على أرقام هواتف صالحة للتلاميذ المحددين')));
      }
      return;
    }

    List<dynamic> recipientsForBulk = finalPhonesList.map((phone) => {'phone': phone}).toList();
    _sendBulkSmsMessage(recipientsForBulk, message);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم تجهيز الإشعار لـ ${finalPhonesList.length} رقم هاتف وتسجيله بالأرشيف')));
    }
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


      // تحديد الرسالة حسب النقطة
      String msg = '';
      if (grade == 0) {
        msg = 'السلام عليكم، نخبركم بأسف أن التلميذ(ة) ($name) قد حصل(ت) على نقطة 0 في فرض مادة ($subject). المرجو الحضور للمؤسسة لمعرفة الأسباب أو متابعة الأمر بجدية.';
      } else if (grade > 0 && grade < 10) {
        msg = 'السلام عليكم، نخبركم أن التلميذ(ة) ($name) حصل(ت) على نقطة $grade في فرض مادة ($subject). المرجو مراقبة مساره الدراسي ومواكبته في المنزل لبذل المزيد من الجهد وتحسين مستواه.';
      } else if (grade > 18) {
        msg = 'السلام عليكم، نهنئكم بحصول التلميذ(ة) ($name) على نقطة $grade في فرض مادة ($subject). نحن فخورون بهذا المستوى الجيد، ونتمنى له(ا) المزيد من التألق والنجاح المستمر.';
      } else {
        msg = 'السلام عليكم، نخبركم أن التلميذ(ة) ($name) حصل(ت) على نقطة $grade في فرض مادة ($subject). نشكركم على تتبعكم المستمر لمساره الدراسي.';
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
        // تسجيل إشعار النقط في الأرشيف الإداري
        await _recordNotificationInArchive(
          studentCode: studentCode,
          messageContent: msg,
          category: 'تقارير التتبع والمردودية',
          communicationType: isWhatsApp ? 'واتساب (نقط) 🟢' : 'SMS (نقط) 📱',
        );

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

// 🟢 تحديث رمز المؤسسة ورقم هاتف المشرف من الذاكرة المحلية قبل أي عملية جلب أو مزامنة
String savedCode = (prefs.getString('school_code') ??
prefs.getString('saved_school_code') ??
'')
.trim();
if (savedCode.isNotEmpty) {
_schoolCode = savedCode;
}

String savedPhone = (prefs.getString('admin_phone') ??
prefs.getString('saved_admin_phone') ??
prefs.getString('user_phone') ??
prefs.getString('phone') ??
'')
.trim();
if (savedPhone.isNotEmpty) {
_adminPhone = savedPhone;
}

String savedAdminName = prefs.getString('admin_name') ??
prefs.getString('supervisor_name') ??
prefs.getString('user_name') ??
prefs.getString('saved_admin_name') ??
'';
if (savedAdminName.trim().isNotEmpty && savedAdminName != 'الإدارة') {
_currentAdminName = savedAdminName.trim();
}

String? localTuteurStatus = prefs.getString('saved_tuteur_status_${_schoolCode}_$_adminPhone');
// ... أكمل باقي الدالة كما هي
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
              List<dynamic> cloudPending = List<dynamic>.from(data['pending_massar']);
              if (cloudPending.isNotEmpty) {
                globalPendingMassarEdits = cloudPending;
              } else if (globalPendingMassarEdits.isNotEmpty) {
                // إعادة رفع القائمة المحلية المحفوظة إذا مسحها مركز الاستيراد بالخطأ
                FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
                  'pending_massar': globalPendingMassarEdits,
                }, SetOptions(merge: true));
              }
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

      String resolvedDeviceOwner = _currentAdminName;
      for (var d in devicesSnapshot.docs) {
        var dData = d.data();
        String dPhone = (dData['phone'] ?? dData['admin_phone'] ?? '').toString().trim();
        String dName = (dData['name'] ?? dData['admin_name'] ?? dData['owner_name'] ?? '').toString().trim();
        if (dName.isNotEmpty && (dPhone == _adminPhone || resolvedDeviceOwner == 'الإدارة')) {
          resolvedDeviceOwner = dName;
        }
      }
      if (resolvedDeviceOwner.isNotEmpty && resolvedDeviceOwner != 'الإدارة') {
        prefs.setString('admin_name', resolvedDeviceOwner);
      }

      if (mounted) {
        setState(() {
          _currentAdminName = resolvedDeviceOwner;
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
    if (globalPendingMassarEdits.isNotEmpty) {
      prefs.setString('saved_pending_massar_$storageKey', jsonEncode(globalPendingMassarEdits));
      prefs.setString('backup_pending_massar_$_schoolCode', jsonEncode(globalPendingMassarEdits));
    }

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

  Future<void> _sendSmsMessage(String phoneNumber, String messageContent, {String? studentCode, String? category}) async {
    String cleanPhone = phoneNumber.replaceAll(RegExp(r'\s+'), '');

    // احتساب الإشعار وتوثيقه في العداد والأرشيف عند الإرسال عبر SMS
    if (studentCode != null && studentCode.isNotEmpty) {
      var log = _getStudentLog(studentCode);
      log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
      log['communication_type'] = 'SMS 📱';
      log['last_violation'] = messageContent;
      log['archive_category'] = category ?? 'إشعارات عامة';
      log['violation_count'] = (log['violation_count'] ?? 0) + 1;

      List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
      String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
      String defaultAuthor = _currentAdminName;

      history.add({
        'date': currentDate,
        'category': category ?? 'إشعارات عامة',
        'violation': messageContent,
        'author': defaultAuthor,
      });
      log['history'] = history;
      log['author'] = defaultAuthor;

      setState(() {});
      _syncDataToCloudAndMemory();
    }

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

  // 2. الـ SMS الجماعي + التسجيل في الأرشيف
  Future<void> _sendBulkSmsMessage(List<dynamic> recipients, String messageContent, {String category = 'إشعارات عامة'}) async {
    if (recipients.isEmpty) return;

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

    Set<String> loggedCodes = {};
    List<String> cleanPhones = [];
    for (var item in recipients) {
      Map<String, dynamic> rec = item as Map<String, dynamic>;
      cleanPhones.add(rec['phone'].toString().replaceAll(RegExp(r'\s+'), ''));
      String code = (rec['code'] ?? '').toString();
      if (code.isNotEmpty && !loggedCodes.contains(code)) {
        loggedCodes.add(code);
        await _recordNotificationInArchive(
          studentCode: code,
          messageContent: genericMsg,
          category: category,
          communicationType: 'SMS جماعي 📱',
        );
      }
    }

    String separator = Platform.isIOS ? ',' : ';';
    String joinedPhones = cleanPhones.join(separator);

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
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String callDetail = 'اتصال هاتفي مباشر بولي الأمر ($phoneNumber) 📞';

    log['calls_count'] = (log['calls_count'] ?? 0) + 1;
    log['communication_type'] = 'اتصال هاتفي مباشر 📞';
    log['last_violation'] = callDetail;
    log['author'] = _currentAdminName;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    history.add({
      'date': currentDate,
      'category': log['archive_category'] ?? 'ملف المواظبة و السلوك',
      'violation': callDetail,
      'author': _currentAdminName,
    });
    log['history'] = history;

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
  Future<void> _startBatchSmsSendingWithQueue(List<dynamic> recipients, String message, {String category = 'إشعارات عامة'}) async {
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

      if (code.isNotEmpty) {
        await _recordNotificationInArchive(
          studentCode: code,
          messageContent: personalizedMsg,
          category: category,
          communicationType: 'SMS تتابعي 📱',
        );
      }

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

  Future<void> _startBatchWhatsAppSendingWithCustomMessage(List<dynamic> recipients, String message, {String category = 'إشعارات عامة'}) async {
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

      if (code.isNotEmpty) {
        await _recordNotificationInArchive(
          studentCode: code,
          messageContent: personalizedMsg,
          category: category,
          communicationType: 'واتساب جماعي 🟢',
        );
      }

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
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '📱 حيازة الهاتف النقال', r'السلام عليكم، نلفت انتباهكم الكريم إلى أن $son التلميذ(ة): $studentName تم ضبط$him $caught بحيازة واستخدام الهاتف النقال داخل المؤسسة. الهاتف محجوز لدى الإدارة، ونطلب منكم الحضور الشخصي لمعالجة الأمر.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '🔇 التشويش وإثارة الفوضى', r'السلام عليكم، نلفت انتباهكم إلى قيام $son التلميذ(ة): $studentName بالتشويش وإثارة الفوضى المتعمدة. نطلب منكم الحضور للمؤسسة لاتخاذ الإجراءات التأديبية.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '⏰ التماطل والاختباء', r'السلام عليكم، نخبركم بأن $son التلميذ(ة): $studentName $absent بصفة متكررة عن الدخول للقسم ويلجأ للتماطل والاختباء. نرجو حضوركم لمعالجة الوضع.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '🧢 مخالفة الهندام (عامة)', r'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام التلميذ(ة): $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة. نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '📚 الأدوات والواجبات', r'السلام عليكم، نلفت انتباهكم إلى أن $son التلميذ(ة): $studentName $didnt بإحضار الأدوات الدراسية أو إنجاز الواجبات. نطلب منكم الحضور للتواصل معنا.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف المواظبة و السلوك', '✍️ عدم كتابة الدروس', r'السلام عليكم، نود إخباركم بأن $son التلميذ(ة): $studentName لا يقوم بكتابة الدروس. نطلب منكم الحضور للمؤسسة لمناقشة الأمر.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟡 2. ملف الغياب و التاخر المتكرر:', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الغياب و التاخر المتكرر', '⚠️ إشعار بالتأخر المتكرر', r'السلام عليكم، نلفت انتباهكم الكريم بخصوص التأخر المتكرر للتلميذ(ة): $studentName. نرجو منكم تتبع المواظبة.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الغياب و التاخر المتكرر', '📝 إشعار بالغياب اليومي', r'السلام عليكم، نخبركم بتسجيل غياب التلميذ(ة): $studentName عن الحصص الدراسية لهذا اليوم. نرجو منكم تبرير الغياب.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('📄 3. ملف الالتزامات و الاشعارات:', style: TextStyle(color: Color(0xFF60A5FA), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الالتزامات و الاشعارات', '🤝 التزام بحسن السلوك', r'السلام عليكم، نظراً للتجاوزات السلوكية للتلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بحسن السلوك.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الالتزامات و الاشعارات', '⏰ التزام بالمواظبة', r'السلام عليكم، نظراً لتكرار غياب وتأخر التلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بالمواظبة.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الالتزامات و الاشعارات', '🚨 إشعار بعدم الالتحاق', r'السلام عليكم، نخبركم بأن التلميذ(ة): $studentName لم يلتحق بالدراسة بعد. نرجو منكم الحضور للوقوف على الأسباب.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الالتزامات و الاشعارات', '⚠️ إشعار بالانقطاع', r'السلام عليكم، نظراً لتخلف وانقطاع التلميذ(ة): $studentName، نبلغكم بتسجيل حالة انقطاع مؤقت. يرجى الحضور لتسوية الوضعية.'),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف الالتزامات و الاشعارات', '❌ إشعار بالتشطيب', r'السلام عليكم، نظراً للغياب المتكرر واستنفاد المساطر، تم إصدار إشعار بالتشطيب من اللوائح المدرسية للتلميذ(ة): $studentName.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🟢 4. ملف الحالات الصحية و الطارئة:', style: TextStyle(color: Color(0xFF34D399), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, 'إشعارات عامة', '📋 تحديث الملف الصحي', r'السلام عليكم. في إطار حرص المؤسسة على أبنائكم، نرجو من أولياء أمور التلاميذ الذين يعانون من حالة صحية (إعاقة، مرض مزمن...) التواصل مع الإدارة لإيداع الوثائق الطبية لتحيين ملفاتهم.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text('🔵 5. ملف التسجيل و اداء الواجبات:', style: TextStyle(color: Color(0xFFC084FC), fontSize: 13, fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(context, getSelectedPhones, 'ملف التسجيل و اداء الواجبات', '📋 تذكير بوثائق التسجيل والخلاص', r'السلام عليكم، المرجو التأكد من استكمال ملف وثائق التسجيل والتأمين للتلميذ(ة): $studentName في أقرب الآجال.'),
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
                      _buildBulkProxyOption(context, getSelectedPhones, 'تقارير التتبع والمردودية', '📈 شكر على تحسن المردودية', r'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في مسار التلميذ(ة): $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.'),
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

  Widget _buildBulkProxyOption(BuildContext context, List<dynamic> Function() getSelectedPhones, String category, String title, String messageContent) {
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
                _startBatchWhatsAppSendingWithCustomMessage(phones, messageContent, category: category);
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
                _sendBulkSmsMessage(phones, messageContent, category: category);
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

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String defaultAuthor = _currentAdminName;

    history.add({
      'date': currentDate,
      'category': category,
      'violation': messageContent, // حفظ نص الرسالة كاملاً (واتساب/SMS/رسالة حرة)
      'author': defaultAuthor,
    });
    log['history'] = history;
    log['author'] = defaultAuthor;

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
    // تغيير الخط إلى Amiri لتفادي مشكل الياء والنقطتين
    final font = await PdfGoogleFonts.amiriRegular();
    final boldFont = await PdfGoogleFonts.amiriBold();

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
    TextEditingController tableSearchController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            List<dynamic> allItems = [];

            _studentLogs.forEach((code, log) {
              var student = _allStudentsData.firstWhere((s) => s['code'] == code, orElse: () => {'name': code, 'class': 'غير محدد'});
              List<dynamic> history = log['history'] ?? [];

              if (history.isNotEmpty) {
                for (var item in history) {
                  if (categoryTitle == 'الملف الإحصائي الشامل' || item['category'] == categoryTitle) {
                    allItems.add({
                      'code': code,
                      'name': student['name'],
                      'class': student['class'],
                      'log': log,
                      'date': item['date'],
                      'category': item['category'],
                      'violation': item['violation'],
                      'author': (item['author'] != null && item['author'].toString().trim().isNotEmpty) ? item['author'] : _currentAdminName,
                      'is_history': true,
                      'history_item': item,
                    });
                  }
                }
              } else if (log['communication_type'] != 'لم يتم التواصل' || (log['calls_count'] ?? 0) > 0 || (log['notifications_count'] ?? 0) > 0) {
                if (categoryTitle == 'الملف الإحصائي الشامل' || log['archive_category'] == categoryTitle) {
                  String fallbackDetail = (log['last_violation'] ?? '').toString();
                  if (fallbackDetail.isEmpty || fallbackDetail == 'لم يتم تسجيل مخالفة بعد') {
                    fallbackDetail = (log['calls_count'] ?? 0) > 0
                        ? 'اتصال هاتفي إداري بولي الأمر 📞'
                        : 'إشعار إداري مرسل لولي الأمر';
                  }
                  String fallbackAuthor = (log['author'] ?? '').toString().trim();
                  if (fallbackAuthor.isEmpty) fallbackAuthor = _currentAdminName;

                  allItems.add({
                    'code': code,
                    'name': student['name'],
                    'class': student['class'],
                    'log': log,
                    'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                    'category': log['archive_category'] ?? categoryTitle,
                    'violation': fallbackDetail,
                    'author': fallbackAuthor,
                    'is_history': false,
                  });
                }
              }
            });

            // ترتيب الإشعارات حسب المستوى والقسم أولاً ثم اسم التلميذ
            allItems.sort((a, b) {
              int cmpClass = (a['class'] as String).compareTo(b['class'] as String);
              if (cmpClass != 0) return cmpClass;
              return (a['name'] as String).compareTo(b['name'] as String);
            });

            // تصفية البحث الذكي
            String searchQuery = tableSearchController.text.trim().toLowerCase();
            List<dynamic> items = allItems.where((item) {
              if (searchQuery.isEmpty) return true;
              String name = (item['name'] ?? '').toString().toLowerCase();
              String code = (item['code'] ?? '').toString().toLowerCase();
              String cls = (item['class'] ?? '').toString().toLowerCase();
              String violation = (item['violation'] ?? '').toString().toLowerCase();
              String author = (item['author'] ?? '').toString().toLowerCase();
              return name.contains(searchQuery) ||
                  code.contains(searchQuery) ||
                  cls.contains(searchQuery) ||
                  violation.contains(searchQuery) ||
                  author.contains(searchQuery);
            }).toList();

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
                  child: Column(
                    children: [
                      // خانة البحث الذكي في الملف الإحصائي الشامل والأرشيف
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: TextField(
                          controller: tableSearchController,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: '🔍 بحث ذكي (باسم التلميذ، القسم، تفاصيل الإشعار، صاحب الإشعار)...',
                            hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                          ),
                          onChanged: (val) {
                            setStateDialog(() {});
                          },
                        ),
                      ),
                      Expanded(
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
                                    DataColumn(label: Text('مجموع الإشعارات', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                  ],
                                  rows: items.map((e) {
                                    var log = e['log'];
                                    return DataRow(cells: [
                                      DataCell(Text(e['name'], style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                                      DataCell(Text(e['class'], style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12))),
                                      DataCell(Text(e['category'], style: const TextStyle(color: Colors.white70, fontSize: 11))),
                                      DataCell(
                                        InkWell(
                                          onTap: () {
                                            showDialog(
                                              context: context,
                                              builder: (ctx) => Directionality(
                                                textDirection: TextDirection.rtl,
                                                child: AlertDialog(
                                                  backgroundColor: const Color(0xFF1F2937),
                                                  title: const Text('📋 تفاصيل الإشعار المرسل', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14, fontWeight: FontWeight.bold)),
                                                  content: SingleChildScrollView(
                                                    child: Text(
                                                      e['violation'],
                                                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
                                                    ),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () => Navigator.pop(ctx),
                                                      child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8))),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                          child: SizedBox(
                                            width: 280,
                                            child: Text(
                                              e['violation'],
                                              style: const TextStyle(color: Colors.white, fontSize: 11),
                                              overflow: TextOverflow.ellipsis,
                                              maxLines: 4,
                                            ),
                                          ),
                                        ),
                                      ),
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
                                              if (!context.mounted) return;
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
                                        width: 140,
                                        child: RawAutocomplete<String>(
                                          initialValue: TextEditingValue(text: e['author'] ?? ''),
                                          optionsBuilder: (TextEditingValue textEditingValue) {
                                            if (textEditingValue.text.isEmpty) {
                                              return const Iterable<String>.empty();
                                            }
                                            List<String> teachers = globalProfsRows
                                                .map((p) => (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '').toString())
                                                .where((n) => n.toLowerCase().contains(textEditingValue.text.toLowerCase()))
                                                .toList();
                                            return teachers;
                                          },
                                          onSelected: (String selection) {
                                            if (e['is_history'] == true) {
                                              e['history_item']['author'] = selection;
                                            } else {
                                              e['log']['author'] = selection;
                                            }
                                            _syncDataToCloudAndMemory();
                                          },
                                          fieldViewBuilder: (context, controller, focusNode, onEditingComplete) {
                                            return TextField(
                                              controller: controller,
                                              focusNode: focusNode,
                                              style: const TextStyle(color: Colors.white, fontSize: 11),
                                              decoration: const InputDecoration(
                                                hintText: 'اسم الأستاذ/المكلف...',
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
                                            );
                                          },
                                          optionsViewBuilder: (context, onSelected, options) {
                                            return Align(
                                              alignment: Alignment.topRight,
                                              child: Material(
                                                color: const Color(0xFF1F2937),
                                                elevation: 4.0,
                                                child: SizedBox(
                                                  width: 180,
                                                  height: 120,
                                                  child: ListView.builder(
                                                    padding: EdgeInsets.zero,
                                                    itemCount: options.length,
                                                    itemBuilder: (BuildContext context, int index) {
                                                      final option = options.elementAt(index);
                                                      return ListTile(
                                                        dense: true,
                                                        title: Text(option, style: const TextStyle(color: Colors.white, fontSize: 11)),
                                                        onTap: () => onSelected(option),
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ),
                                            );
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
                    ], // إغلاق children للـ Column
                  ), // إغلاق Column
                ), // إغلاق SizedBox (content)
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
    // تغيير الخط إلى Amiri لتفادي مشكل الياء والنقطتين
    final font = await PdfGoogleFonts.amiriRegular();
    final boldFont = await PdfGoogleFonts.amiriBold();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape, // اتجاه الصفحة العرضي Paysage
        textDirection: pw.TextDirection.rtl, // الاتجاه من اليمين إلى اليسار
        margin: const pw.EdgeInsets.all(15),
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(cleanPdfText(_schoolName), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text('سجل الأرشيف الإداري: $title', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now()), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              tableWidth: pw.TableWidth.max,
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
              cellStyle: const pw.TextStyle(fontSize: 7),
              cellAlignment: pw.Alignment.centerRight,
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              columnWidths: {
                0: const pw.FlexColumnWidth(0.9), // مجموع الإشعارات
                1: const pw.FlexColumnWidth(0.8), // التسوية
                2: const pw.FlexColumnWidth(0.8), // حضور الولي
                3: const pw.FlexColumnWidth(0.8), // تم الرد
                4: const pw.FlexColumnWidth(1.5), // صاحب الإشعار
                5: const pw.FlexColumnWidth(1.2), // تاريخ الإشعار
                6: const pw.FlexColumnWidth(3.5), // تفاصيل الإشعار
                7: const pw.FlexColumnWidth(1.5), // نوع الإشعار
                8: const pw.FlexColumnWidth(1.2), // المستوى/القسم
                9: const pw.FlexColumnWidth(2.0), // اسم التلميذ
              },
              headers: [
                'مجموع الإشعارات',
                'التسوية',
                'حضور الولي',
                'تم الرد',
                'صاحب الإشعار',
                'تاريخ الإشعار',
                'تفاصيل الإشعار',
                'نوع الإشعار',
                'المستوى/القسم',
                'اسم التلميذ',
              ],
              data: items.map((e) {
                var log = e['log'];
                return [
                  '${log['history']?.length ?? log['violation_count'] ?? 1}',
                  cleanPdfText(log['resolved'] ?? 'لا'),
                  cleanPdfText(log['attended'] ?? 'لا'),
                  cleanPdfText(log['responded'] ?? 'لا'),
                  cleanPdfText(e['author'] != null && e['author'].toString().isNotEmpty ? e['author'] : 'الإدارة'),
                  cleanPdfText(e['date']),
                  cleanPdfText(e['violation']),
                  cleanPdfText(e['category']),
                  cleanPdfText(e['class']),
                  cleanPdfText(e['name']),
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
                  _sendSmsMessage(phoneNumber, msg, studentCode: studentCode, category: 'تقارير التتبع والمردودية');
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

                  _sendSmsMessage(phoneNumber, msg, studentCode: studentCode, category: 'ملف الحالات الصحية و الطارئة');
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
                  _sendSmsMessage(phoneNumber, msg, studentCode: studentCode, category: 'ملف المواظبة و السلوك');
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
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode, 'ملف المواظبة و السلوك');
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
                                _sendSmsMessage(phoneNumber, fullFormattedMessage, studentCode: studentCode, category: 'إشعارات عامة');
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
                    _sendSmsMessage(phoneNumber, fullFormattedMessage, studentCode: studentCode, category: category);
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
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation.';
                    for (var p in selectedTeacherPhones) {
                      _sendSmsMessage(p, msg);
                      await _saveTeacherLogFromParentsPortal(p, msg, 'ملف تتبع الحالات الانضباطية', 'SMS 📱');
                    }
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation. المرجو المتابعة.';
                    for (var p in selectedTeacherPhones) {
                      await _saveTeacherLogFromParentsPortal(p, msg, 'ملف تتبع الحالات الانضباطية', 'واتساب 🟢');
                    }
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
  Future<void> _saveTeacherLogFromParentsPortal(String phone, String msg, String category, String commType) async {
    String cleanTarget = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanTarget.length > 9) cleanTarget = cleanTarget.substring(cleanTarget.length - 9);
    if (cleanTarget.isEmpty) return;

    var allTeachers = generateTeachersPortalData(globalTimetableRows, globalProfsRows);
    var found = allTeachers.firstWhere((t) {
      String tp = (t['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      if (tp.length > 9) tp = tp.substring(tp.length - 9);
      return tp == cleanTarget;
    }, orElse: () => {});

    if (found.isEmpty) return;
    String tCode = found['code'];
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());

    var doc = await FirebaseFirestore.instance.collection('schools').doc(_schoolCode.trim()).get();
    Map<String, dynamic> tLogs = (doc.exists && doc.data()?['teacher_logs'] != null)
        ? Map<String, dynamic>.from(doc.data()!['teacher_logs'])
        : {};

    Map<String, dynamic> log = tLogs[tCode] != null
        ? Map<String, dynamic>.from(tLogs[tCode])
        : {'calls_count': 0, 'notifications_count': 0, 'responded': 'لا', 'followed_up': 'لا', 'history': []};

    log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
    log['communication_type'] = commType;
    log['last_notification'] = msg;
    log['archive_category'] = category;
    log['author'] = _currentAdminName;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    history.add({
      'date': currentDate,
      'category': category,
      'details': msg,
      'communication_type': commType,
      'author': _currentAdminName,
    });
    log['history'] = history;
    tLogs[tCode] = log;

    await FirebaseFirestore.instance.collection('schools').doc(_schoolCode.trim()).set({
      'teacher_logs': tLogs,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
  String _normalizePhoneForSearch(String raw) {
    String digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00212')) {
      digits = digits.substring(5);
    } else if (digits.startsWith('212')) {
      digits = digits.substring(3);
    } else if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return digits;
  }

  void _filterSearch(String query) {
    setState(() {
      _showingNoPhoneOnly = false;
      if (query.trim().isEmpty) {
        _searchResults = List.from(_allStudentsData);
      } else {
        final String searchLower = query.trim().toLowerCase();
        final String normalizedPhoneQuery = _normalizePhoneForSearch(query);
        final bool isPhoneSearch = normalizedPhoneQuery.length >= 4;

        _searchResults = _allStudentsData.where((student) {
          final String name = (student['name'] ?? '').toString().toLowerCase();
          final String code = (student['code'] ?? '').toString().toLowerCase();
          final String cls = (student['class'] ?? '').toString().toLowerCase();

          bool textMatch = name.contains(searchLower) ||
              code.contains(searchLower) ||
              cls.contains(searchLower);

          bool phoneMatch = false;
          if (isPhoneSearch) {
            String tPhone = _normalizePhoneForSearch((student['tuteur_phone'] ?? '').toString());
            String fPhone = _normalizePhoneForSearch((student['father_phone'] ?? '').toString());
            String mPhone = _normalizePhoneForSearch((student['mother_phone'] ?? '').toString());
            phoneMatch = (tPhone.isNotEmpty && tPhone.contains(normalizedPhoneQuery)) ||
                (fPhone.isNotEmpty && fPhone.contains(normalizedPhoneQuery)) ||
                (mPhone.isNotEmpty && mPhone.contains(normalizedPhoneQuery));
          }

          return textMatch || phoneMatch;
        }).toList();

        // فتح بطاقة التلميذ تلقائياً إذا تطابق رقم الهاتف مع تلميذ واحد
        if (isPhoneSearch && _searchResults.length == 1) {
          _selectedStudentDetails = _searchResults.first;
        }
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
                          labelText: 'ابحث بالاسم، القسم، مسار، أو الهاتف...',
                          labelStyle: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          prefixIcon: const Icon(Icons.search, color: Color(0xFF15803D), size: 18),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_searchController.text.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.clear, color: Colors.grey, size: 16),
                                  tooltip: 'مسح البحث',
                                  onPressed: () {
                                    _searchController.clear();
                                    _filterSearch('');
                                  },
                                ),
                              IconButton(
                                icon: const Icon(Icons.content_paste, color: Color(0xFF38BDF8), size: 16),
                                tooltip: 'لصق رقم الهاتف المنسوخ',
                                onPressed: () async {
                                  ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
                                  if (data != null && data.text != null && data.text!.trim().isNotEmpty) {
                                    _searchController.text = data.text!.trim();
                                    _filterSearch(data.text!.trim());
                                  }
                                },
                              ),
                            ],
                          ),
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

      String csvString = utf8.decode(fileBytes, allowMalformed: true);
      if (csvString.startsWith('\ufeff')) {
        csvString = csvString.substring(1);
      }

      // معالجة أسطر CSV المغلفة بعلامات تنصيص خارجية مثل ملفات FET
      final normalizedLines = csvString.split(RegExp(r'\r\n|\n|\r')).map((line) {
        String l = line.trim();
        if (l.startsWith('"') && l.endsWith('"') && l.contains('","')) {
          l = l.substring(1, l.length - 1).replaceAll('""', '"');
        }
        return l;
      }).where((l) => l.isNotEmpty).join('\n');

      List<List<dynamic>> rows = const CsvToListConverter(
        fieldDelimiter: ',',
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(normalizedLines);

      if (rows.isEmpty) return;

      List headers = rows[0].map((e) => e.toString().replaceAll('"', '').trim()).toList();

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
        if (data['teacher_logs'] != null) {
          _teacherLogs = Map<String, dynamic>.from(data['teacher_logs']);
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
  Map<String, dynamic> _teacherLogs = {};
  bool _showingNoPhoneOnly = false;
  StreamSubscription<DocumentSnapshot>? _teachersDocSubscription;

  final TextEditingController _bulkCustomMessageController = TextEditingController(
    text: 'السلام عليكم الأستاذ(ة) المحترم(ة)، نرجو تفقد الإدارة لضرورة ملحة. شكراً لتعاونكم.',
  );

  @override
  void initState() {
    super.initState();
    _loadTeachersSchoolInfo();
    _loadNotesDataFromMemory();
    _loadTeacherLogsFromLocalAndCloud();
    _listenToTeachersCloudRealtimeChanges();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshTeachersData(showSnackBar: false);
    });
  }

  Future<void> _listenToTeachersCloudRealtimeChanges() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    if (schoolCode.isEmpty) return;

    _teachersDocSubscription?.cancel();
    _teachersDocSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolCode)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data() != null && mounted) {
        var data = snapshot.data()!;
        if (data['teacher_logs'] != null) {
          setState(() {
            _teacherLogs = Map<String, dynamic>.from(data['teacher_logs']);
          });
        }
      }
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
    _teachersDocSubscription?.cancel();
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
                _sendSmsMessage(phone, msg, category: 'ملف متابعة مسك نقط الفروض');
              },
              icon: const Icon(Icons.sms, size: 14, color: Colors.white),
              label: const Text('SMS', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendTeacherWhatsApp(phone, teacherName, '', 'ملف متابعة مسك نقط الفروض', msg);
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
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';
                    await _sendBulkTeacherSmsWithArchive(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف تواصل الاولياء و الاساتذة',
                    );
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف تواصل الاولياء و الاساتذة',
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
                    String archiveCat = isHealth ? 'ملف الحالة الصحية' : 'ملف تتبع الحالات الانضباطية';

                    String msg = isHealth
                        ? 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو مراعاة حالته بسرية تامة.'
                        : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة. نرجو إفادتنا بملاحظاتكم حول سلوكه.';

                    await _sendBulkTeacherSmsWithArchive(
                      selectedTeacherPhones,
                      msg,
                      category: archiveCat,
                    );
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String condition = selectedCondition == 'أخرى...' ? customConditionController.text.trim() : selectedCondition;
                    String archiveCat = isHealth ? 'ملف الحالة الصحية' : 'ملف تتبع الحالات الانضباطية';

                    String msg = isHealth
                        ? 'الأستاذ(ة) الكريم(ة)، في إطار المواكبة التربوية وبسرية تامة حفاظاً على نفسية التلميذ(ة)، نحيطكم علماً أن ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو منكم أخذ هذه الحالة بعين الاعتبار في تدبيركم للفصل، والتعامل معها بتكتم تام ودون إحراج للمعني(ة) بالأمر. شكراً لتعاونكم وتفهمكم.'
                        : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة الإدارية بسبب تقارير تأديبية. المرجو إفادتنا بأي ملاحظات حول سلوكه داخل حصتكم. شكراً لتعاونكم.';

                    _startBatchTeacherWhatsAppSendingWithCustomMessage(
                      selectedTeacherPhones,
                      msg,
                      category: archiveCat,
                    );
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
                    await _sendBulkTeacherSmsWithArchive(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف التلاميذ الموجهين للادارة',
                    );
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String names = selectedStudents.map((s) => "- ${s['name']} (${s['class']})").join('\n');
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نخبركم أن التلاميذ الموجَّهين إلى الإدارة:\n$names\nلا يُسمح لهم بولوج القسم إلا بعد تسوية وضعيتهم والإدلاء بورقة الدخول. شكراً لتعاونكم.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف التلاميذ الموجهين للادارة',
                    );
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

    await _recordTeacherNotificationInArchive(
      teacherCode: code,
      phone: phone,
      messageContent: messageContent,
      category: category,
      communicationType: 'واتساب 🟢',
    );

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

  Future<void> _sendSmsMessage(
      String phone,
      String messageContent, {
        String? code,
        String category = 'رسائل حرة وإشعارات عامة',
      }) async {
    String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.isEmpty || phone.contains('غير متوفر')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ رقم الهاتف غير متوفر')));
      return;
    }

    await _recordTeacherNotificationInArchive(
      teacherCode: code,
      phone: phone,
      messageContent: messageContent,
      category: category,
      communicationType: 'SMS 📱',
    );

    final Uri smsUri = Uri(scheme: 'sms', path: cleanPhone, queryParameters: {'body': messageContent});
    try {
      await launchUrl(smsUri);
    } catch (_) {}
  }

  Future<void> _startBatchTeacherWhatsAppSendingWithCustomMessage(
      List<String> phones,
      String message, {
        String category = 'رسائل حرة وإشعارات عامة',
      }) async {
    if (phones.isEmpty) return;

    for (int i = 0; i < phones.length; i++) {
      String phone = phones[i];
      String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');

      await _recordTeacherNotificationInArchive(
        phone: phone,
        messageContent: message,
        category: category,
        communicationType: 'واتساب جماعي 🟢',
      );

      if (cleanPhone.length == 9 && !cleanPhone.startsWith('0')) {
        cleanPhone = '0$cleanPhone';
      }
      if (cleanPhone.startsWith('0')) {
        cleanPhone = '+212${cleanPhone.substring(1)}';
      }

      final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}');try {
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
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';
                    await _sendBulkTeacherSmsWithArchive(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف تواصل الاولياء و الاساتذة',
                    );
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty ? null : () async {
                    Navigator.pop(ctx);
                    String msg = 'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';
                    _startBatchTeacherWhatsAppSendingWithCustomMessage(
                      selectedTeacherPhones,
                      msg,
                      category: 'ملف تواصل الاولياء و الاساتذة',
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
    if (!_teacherLogs.containsKey(code)) {
      _teacherLogs[code] = {
        'calls_count': 0,
        'notifications_count': 0,
        'last_notification': 'لم يتم تسجيل إشعار بعد',
        'communication_type': 'لم يتم التواصل',
        'archive_category': 'رسائل حرة وإشعارات عامة',
        'responded': 'لا',
        'followed_up': 'لا',
        'author': '',
        'history': [],
      };
    }
    return Map<String, dynamic>.from(_teacherLogs[code]);
  }

  Map<String, dynamic> _getTeacherArchiveLogRef(String code) {
    if (!_teacherLogs.containsKey(code)) {
      _teacherLogs[code] = {
        'calls_count': 0,
        'notifications_count': 0,
        'last_notification': 'لم يتم تسجيل إشعار بعد',
        'communication_type': 'لم يتم التواصل',
        'archive_category': 'رسائل حرة وإشعارات عامة',
        'responded': 'لا',
        'followed_up': 'لا',
        'author': '',
        'history': [],
      };
    }
    return _teacherLogs[code]!;
  }

  Map<String, dynamic>? _findTeacherByPhone(String phone) {
    String cleanTarget = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanTarget.length > 9) {
      cleanTarget = cleanTarget.substring(cleanTarget.length - 9);
    }
    if (cleanTarget.isEmpty) return null;

    for (var t in _allTeachersData) {
      String tPhone = (t['phone'] ?? t['رقم الهاتف'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      if (tPhone.length > 9) {
        tPhone = tPhone.substring(tPhone.length - 9);
      }
      if (tPhone.isNotEmpty && tPhone == cleanTarget) {
        return Map<String, dynamic>.from(t);
      }
    }
    return null;
  }

  Future<void> _loadTeacherLogsFromLocalAndCloud() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = prefs.getString('school_code') ?? 'XYZ';
    String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
    String storageKey = '${schoolCode}_$adminPhone';

    String? localLogs = prefs.getString('saved_teacher_logs_$storageKey');
    if (localLogs != null && mounted) {
      try {
        setState(() {
          _teacherLogs = Map<String, dynamic>.from(jsonDecode(localLogs));
        });
      } catch (_) {}
    }

    try {
      var doc = await FirebaseFirestore.instance.collection('schools').doc(schoolCode).get();
      if (doc.exists && doc.data() != null && doc.data()!['teacher_logs'] != null && mounted) {
        setState(() {
          _teacherLogs = Map<String, dynamic>.from(doc.data()!['teacher_logs']);
        });
      }
    } catch (_) {}
  }

  Future<void> _syncTeacherLogsToCloudAndMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = prefs.getString('school_code') ?? 'XYZ';
    String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
    String storageKey = '${schoolCode}_$adminPhone';

    await prefs.setString('saved_teacher_logs_$storageKey', jsonEncode(_teacherLogs));

    FirebaseFirestore.instance.collection('schools').doc(schoolCode).set({
      'teacher_logs': _teacherLogs,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _recordTeacherNotificationInArchive({
    String? teacherCode,
    String? phone,
    required String messageContent,
    required String category,
    required String communicationType,
  }) async {
    String resolvedCode = (teacherCode ?? '').trim();
    if (resolvedCode.isEmpty && phone != null && phone.isNotEmpty) {
      var found = _findTeacherByPhone(phone);
      if (found != null) {
        resolvedCode = (found['code'] ?? '').toString().trim();
      }
    }
    if (resolvedCode.isEmpty) return;

    var log = _getTeacherArchiveLogRef(resolvedCode);
    log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
    log['communication_type'] = communicationType;
    log['last_notification'] = messageContent;
    log['archive_category'] = category;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final prefs = await SharedPreferences.getInstance();
    String defaultAuthor = prefs.getString('admin_name') ?? 'الإدارة';

    history.add({
      'date': currentDate,
      'category': category,
      'details': messageContent,
      'communication_type': communicationType,
      'author': defaultAuthor,
    });
    log['history'] = history;
    log['author'] = defaultAuthor;

    if (mounted) setState(() {});
    await _syncTeacherLogsToCloudAndMemory();
  }

  Future<void> _sendBulkTeacherSmsWithArchive(
      List<String> phones,
      String messageContent, {
        required String category,
      }) async {
    if (phones.isEmpty) return;
    List<String> cleanPhones = [];

    for (var p in phones) {
      String clean = p.replaceAll(RegExp(r'\D'), '');
      if (clean.isNotEmpty) {
        cleanPhones.add(clean);
        await _recordTeacherNotificationInArchive(
          phone: p,
          messageContent: messageContent,
          category: category,
          communicationType: 'SMS جماعي 📱',
        );
      }
    }

    if (cleanPhones.isEmpty) return;
    String separator = Platform.isIOS ? ',' : ';';
    final Uri smsUri = Uri(
      scheme: 'sms',
      path: cleanPhones.join(separator),
      queryParameters: <String, String>{'body': messageContent},
    );
    try {
      await launchUrl(smsUri);
    } catch (_) {}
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

  Future<void> _showArchiveReports(BuildContext context) async {
    await _loadTeacherLogsFromLocalAndCloud();
    if (!context.mounted) return;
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
                Text('📁 الأرشيف الإداري لبوابة الأساتذة', style: TextStyle(color: Colors.white, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 440,
              child: ListView(
                children: [
                  _buildTeacherArchiveCategoryTile(context, 'ملف تتبع الحالات الانضباطية', 'إشعارات مراقبة سلوك التلاميذ وتقارير الانضباط'),
                  _buildTeacherArchiveCategoryTile(context, 'ملف تواصل الاولياء و الاساتذة', 'إشعار حضور ولي الأمر وتجميع ملاحظات الأساتذة'),
                  _buildTeacherArchiveCategoryTile(context, 'ملف الحالة الصحية', 'الإشعارات السرية المتعلقة بالحالات الصحية والإعفاءات'),
                  _buildTeacherArchiveCategoryTile(context, 'ملف التلاميذ الموجهين للادارة', 'إشعارات منع ولوج القسم بدون ورقة الدخول'),
                  _buildTeacherArchiveCategoryTile(context, 'ملف متابعة مسك نقط الفروض', 'تذكيرات مسك نقط المراقبة المستمرة في مسار'),
                  const Divider(color: Color(0xFF4B5563)),
                  _buildTeacherArchiveCategoryTile(context, 'الملف الاحصائي الشامل', 'ملخص إحصائي عام لجميع الإشعارات والرسائل الحرة'),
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

  Widget _buildTeacherArchiveCategoryTile(BuildContext context, String categoryTitle, String subtitle) {
    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(categoryTitle, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF38BDF8)),
        onTap: () {
          _showTeachersSpreadsheetTableDialog(context, categoryTitle);
        },
      ),
    );
  }

  void _showTeachersSpreadsheetTableDialog(BuildContext context, String categoryTitle) {
    TextEditingController tableSearchController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            List<dynamic> allItems = [];

            _teacherLogs.forEach((code, rawLog) {
              Map<String, dynamic> log = Map<String, dynamic>.from(rawLog);
              var teacher = _allTeachersData.firstWhere(
                    (t) => t['code'] == code,
                orElse: () => {'name': code, 'subject': 'غير محدد', 'classes': 'غير محدد'},
              );
              List<dynamic> history = log['history'] ?? [];

              if (history.isNotEmpty) {
                for (var item in history) {
                  if (categoryTitle == 'الملف الاحصائي الشامل' || item['category'] == categoryTitle) {
                    allItems.add({
                      'code': code,
                      'name': teacher['name'] ?? code,
                      'subject': teacher['subject'] ?? 'غير محدد',
                      'classes': teacher['classes'] ?? 'غير محدد',
                      'log': rawLog,
                      'date': item['date'] ?? '',
                      'category': item['category'] ?? categoryTitle,
                      'details': item['details'] ?? '',
                      'communication_type': item['communication_type'] ?? log['communication_type'] ?? '',
                      'author': item['author'] ?? '',
                      'is_history': true,
                      'history_item': item,
                    });
                  }
                }
              } else if ((log['notifications_count'] ?? 0) > 0 || (log['calls_count'] ?? 0) > 0) {
                if (categoryTitle == 'الملف الاحصائي الشامل' || log['archive_category'] == categoryTitle) {
                  allItems.add({
                    'code': code,
                    'name': teacher['name'] ?? code,
                    'subject': teacher['subject'] ?? 'غير محدد',
                    'classes': teacher['classes'] ?? 'غير محدد',
                    'log': rawLog,
                    'date': 'سابق',
                    'category': log['archive_category'] ?? categoryTitle,
                    'details': log['last_notification'] ?? 'بدون تفاصيل',
                    'communication_type': log['communication_type'] ?? '',
                    'author': log['author'] ?? '',
                    'is_history': false,
                  });
                }
              }
            });

            allItems.sort((a, b) {
              String dA = (a['date'] ?? '').toString();
              String dB = (b['date'] ?? '').toString();
              if (dA == 'سابق' && dB != 'سابق') return 1;
              if (dB == 'سابق' && dA != 'سابق') return -1;
              int cmpDate = dB.compareTo(dA);
              if (cmpDate != 0) return cmpDate;

              int cmpCat = (a['category'] ?? '').toString().compareTo((b['category'] ?? '').toString());
              if (cmpCat != 0) return cmpCat;

              int cmpTopic = (a['details'] ?? '').toString().compareTo((b['details'] ?? '').toString());
              if (cmpTopic != 0) return cmpTopic;

              return (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
            });

            String searchQuery = tableSearchController.text.trim().toLowerCase();
            List<dynamic> items = allItems.where((item) {
              if (searchQuery.isEmpty) return true;
              String name = (item['name'] ?? '').toString().toLowerCase();
              String subject = (item['subject'] ?? '').toString().toLowerCase();
              String classes = (item['classes'] ?? '').toString().toLowerCase();
              String cat = (item['category'] ?? '').toString().toLowerCase();
              String details = (item['details'] ?? '').toString().toLowerCase();
              String author = (item['author'] ?? '').toString().toLowerCase();
              return name.contains(searchQuery) ||
                  subject.contains(searchQuery) ||
                  classes.contains(searchQuery) ||
                  cat.contains(searchQuery) ||
                  details.contains(searchQuery) ||
                  author.contains(searchQuery);
            }).toList();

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
                      onTap: items.isEmpty ? null : () => _exportTeachersArchiveToPDF(categoryTitle, items),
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
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: TextField(
                          controller: tableSearchController,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: '🔍 بحث ذكي (باسم الأستاذ، المادة، القسم، تفاصيل الإشعار، صاحب الإشعار)...',
                            hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                          ),
                          onChanged: (val) {
                            setStateDialog(() {});
                          },
                        ),
                      ),
                      Expanded(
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
                                    DataColumn(label: Text('اسم الأستاذ(ة)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('المادة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('نوع الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('تفاصيل الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('وسيلة التواصل', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('تاريخ الإشعار', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('صاحب الإشعار', style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('تم الرد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('تمت المتابعة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('مجموع الإشعارات', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                                  ],
                                  rows: items.map((e) {
                                    var log = e['log'];
                                    return DataRow(cells: [
                                      DataCell(Text(e['name'], style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                                      DataCell(Text(e['subject'], style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12))),
                                      DataCell(Text(e['category'], style: const TextStyle(color: Colors.white70, fontSize: 11))),
                                      DataCell(
                                        InkWell(
                                          onTap: () {
                                            showDialog(
                                              context: context,
                                              builder: (ctx) => Directionality(
                                                textDirection: TextDirection.rtl,
                                                child: AlertDialog(
                                                  backgroundColor: const Color(0xFF1F2937),
                                                  title: const Text('📋 تفاصيل الإشعار المرسل للأستاذ', style: TextStyle(color: Color(0xFFFDE047), fontSize: 14, fontWeight: FontWeight.bold)),
                                                  content: SingleChildScrollView(
                                                    child: Text(
                                                      e['details'],
                                                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
                                                    ),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () => Navigator.pop(ctx),
                                                      child: const Text('إغلاق', style: TextStyle(color: Color(0xFF38BDF8))),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                          child: SizedBox(
                                            width: 280,
                                            child: Text(
                                              e['details'],
                                              style: const TextStyle(color: Colors.white, fontSize: 11),
                                              overflow: TextOverflow.ellipsis,
                                              maxLines: 4,
                                            ),
                                          ),
                                        ),
                                      ),
                                      DataCell(Text(e['communication_type'] ?? '', style: const TextStyle(color: Color(0xFF34D399), fontSize: 11))),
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
                                              if (!context.mounted) return;
                                              String newDate = DateFormat('yyyy-MM-dd').format(picked);
                                              setStateDialog(() {
                                                if (e['is_history'] == true) {
                                                  e['history_item']['date'] = newDate;
                                                } else {
                                                  e['log']['history'] = [
                                                    {'date': newDate, 'category': e['category'], 'details': e['details'], 'communication_type': e['communication_type'], 'author': e['author']}
                                                  ];
                                                  e['is_history'] = true;
                                                  e['history_item'] = e['log']['history'][0];
                                                }
                                                e['date'] = newDate;
                                              });
                                              _syncTeacherLogsToCloudAndMemory();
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
                                        width: 140,
                                        child: TextFormField(
                                          initialValue: e['author'] ?? '',
                                          style: const TextStyle(color: Colors.white, fontSize: 11),
                                          decoration: const InputDecoration(
                                            hintText: 'اسم المسؤول...',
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
                                            _syncTeacherLogsToCloudAndMemory();
                                          },
                                        ),
                                      )),
                                      DataCell(_buildTeacherTableDropdown(log['responded'] ?? 'لا', (val) {
                                        setStateDialog(() => log['responded'] = val!);
                                        _syncTeacherLogsToCloudAndMemory();
                                      })),
                                      DataCell(_buildTeacherTableDropdown(log['followed_up'] ?? 'لا', (val) {
                                        setStateDialog(() => log['followed_up'] = val!);
                                        _syncTeacherLogsToCloudAndMemory();
                                      })),
                                      DataCell(Center(child: Text('${log['history']?.length ?? log['notifications_count'] ?? 1}', style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 13)))),
                                    ]);
                                  }).toList(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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

  Widget _buildTeacherTableDropdown(String currentValue, Function(String?) onChanged) {
    return DropdownButtonHideUnderline(
      child: DropdownButtonFormField<String>(
        initialValue: currentValue == 'نعم' ? 'نعم' : 'لا',
        dropdownColor: const Color(0xFF1F2937),
        style: TextStyle(
          color: currentValue == 'نعم' ? const Color(0xFF34D399) : const Color(0xFFF87171),
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
        decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
        items: ['نعم', 'لا'].map((val) => DropdownMenuItem(value: val, child: Text(val))).toList(),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _exportTeachersArchiveToPDF(String title, List<dynamic> items) async {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.amiriRegular();
    final boldFont = await PdfGoogleFonts.amiriBold();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(15),
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(cleanPdfText(_schoolName), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text('أرشيف بوابة الأساتذة: $title', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now()), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              tableWidth: pw.TableWidth.max,
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),  headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
              cellStyle: const pw.TextStyle(fontSize: 7),
              cellAlignment: pw.Alignment.centerRight,
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              columnWidths: {
                0: const pw.FlexColumnWidth(0.8), // مجموع الإشعارات
                1: const pw.FlexColumnWidth(0.8), // تمت المتابعة
                2: const pw.FlexColumnWidth(0.8), // تم الرد
                3: const pw.FlexColumnWidth(1.4), // صاحب الإشعار
                4: const pw.FlexColumnWidth(1.1), // تاريخ الإشعار
                5: const pw.FlexColumnWidth(3.5), // تفاصيل الإشعار
                6: const pw.FlexColumnWidth(1.6), // نوع الإشعار
                7: const pw.FlexColumnWidth(1.2), // المادة
                8: const pw.FlexColumnWidth(1.8), // اسم الأستاذ
              },
              headers: [
                'مجموع الإشعارات',
                'تمت المتابعة',
                'تم الرد',
                'صاحب الإشعار',
                'تاريخ الإشعار',
                'تفاصيل الإشعار',
                'نوع الإشعار',
                'المادة',
                'اسم الأستاذ(ة)',
              ],
              data: items.map((e) {
                var log = e['log'];
                return [
                  '${log['history']?.length ?? log['notifications_count'] ?? 1}',
                  cleanPdfText(log['followed_up'] ?? 'لا'),
                  cleanPdfText(log['responded'] ?? 'لا'),
                  cleanPdfText(e['author'] != null && e['author'].toString().isNotEmpty ? e['author'] : 'الإدارة'),
                  cleanPdfText(e['date']),
                  cleanPdfText(e['details']),
                  cleanPdfText(e['category']),
                  cleanPdfText(e['subject']),
                  cleanPdfText(e['name']),
                ];
              }).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'ارشيف_الاساتذة_${title.replaceAll(' ', '_')}.pdf',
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
    _schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();

    final header = await TimetableHelper.loadSchoolHeaderData();

    if (mounted) {
      setState(() {
        _schoolName = header.schoolName;
        _regionInfo = header.regionInfo;
        _schoolLogoBase64 = TimetableHelper.cachedSchoolLogoB64 ??
            prefs.getString('school_logo_base64');
        _ministryLogoBase64 = TimetableHelper.cachedMinistryLogoB64 ??
            prefs.getString('ministry_logo_base64');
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
          if (devicesSnapshot.docs.isNotEmpty &&
              devicesSnapshot.docs.first.id == _currentDeviceId) {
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

      final XFile? file =
      await openFile(acceptedTypeGroups: <XTypeGroup>[imageGroup]);

      if (file != null) {
        final Uint8List fileBytes = await file.readAsBytes();
        // الاحتفاظ بالجودة الأصلية الكاملة بدون أي ضغط
        final String base64Image = base64Encode(fileBytes);
        final String fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

        // 1. الحفظ الفوري في ذاكرة التطبيق الحية
        if (isSchoolLogo) {
          TimetableHelper.cachedSchoolLogoB64 = base64Image;
        } else {
          TimetableHelper.cachedMinistryLogoB64 = base64Image;
        }

        // 2. التخزين السحابي المباشر في Firebase Firestore
        if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
          await FirebaseFirestore.instance
              .collection('schools')
              .doc(_schoolCode)
              .set({
            fieldKey: base64Image,
            if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية')
              'school_name': _schoolName,
            if (_regionInfo.isNotEmpty) 'region_info': _regionInfo,
          }, SetOptions(merge: true));
        }

        // 3. الحفظ المحلي مع الحماية من خطأ QuotaExceededError في المتصفح
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(fieldKey, base64Image);
        } catch (_) {}

        await TimetableHelper.saveHeaderToLocalFile({
          fieldKey: base64Image,
          if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية')
            'school_name': _schoolName,
          if (_regionInfo.isNotEmpty) 'region_info': _regionInfo,
        });

        if (mounted) {
          setState(() {
            if (isSchoolLogo) {
              _schoolLogoBase64 = base64Image;
            } else {
              _ministryLogoBase64 = base64Image;
            }
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isSchoolLogo
                  ? '✅ تم رفع وتخزين لوغو المؤسسة بجودته الأصلية في السحابة'
                  : '✅ تم رفع وتخزين لوغو الوزارة بجودته الأصلية في السحابة'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ خطأ أثناء رفع الصورة: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteLogo(bool isSchoolLogo) async {
    final String fieldKey =
    isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    if (isSchoolLogo) {
      TimetableHelper.cachedSchoolLogoB64 = null;
    } else {
      TimetableHelper.cachedMinistryLogoB64 = null;
    }

    // 1. الحذف من التخزين السحابي Firebase Firestore
    if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(_schoolCode)
            .update({fieldKey: FieldValue.delete()});
      } catch (_) {}
    }

    // 2. الحذف من التخزين المحلي
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(fieldKey);
    } catch (_) {}

    await TimetableHelper.saveHeaderToLocalFile({fieldKey: ''});

    if (mounted) {
      setState(() {
        if (isSchoolLogo) {
          _schoolLogoBase64 = null;
        } else {
          _ministryLogoBase64 = null;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isSchoolLogo
              ? '🗑️ تم حذف لوغو المؤسسة من السحابة والجهاز'
              : '🗑️ تم حذف لوغو الوزارة من السحابة والجهاز'),
          backgroundColor: Colors.orange,
        ),
      );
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.image, color: Colors.blue),
                              SizedBox(width: 12),
                              Text(
                                'شعارات المؤسسة والوزارة',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // 1. زر لوغو الوزارة (يمين)
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => _pickLogo(false),
                                  icon: Icon(
                                    _ministryLogoBase64 != null
                                        ? Icons.check_circle
                                        : Icons.upload,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                  label: Text(
                                    _ministryLogoBase64 != null
                                        ? 'لوغو الوزارة (يمين)'
                                        : 'رفع لوغو الوزارة (يمين)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _ministryLogoBase64 != null
                                        ? const Color(0xFF059669)
                                        : Colors.blueGrey,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 11,
                                      horizontal: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                              if (_ministryLogoBase64 != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0x26EF4444),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: IconButton(
                                    onPressed: () => _deleteLogo(false),
                                    icon: const Icon(
                                      Icons.delete_forever,
                                      color: Colors.redAccent,
                                      size: 22,
                                    ),
                                    tooltip: 'حذف لوغو الوزارة',
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          // 2. زر لوغو المؤسسة (يسار)
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => _pickLogo(true),
                                  icon: Icon(
                                    _schoolLogoBase64 != null
                                        ? Icons.check_circle
                                        : Icons.upload,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                  label: Text(
                                    _schoolLogoBase64 != null
                                        ? 'لوغو المؤسسة (يسار)'
                                        : 'رفع لوغو المؤسسة (يسار)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _schoolLogoBase64 != null
                                        ? const Color(0xFF059669)
                                        : Colors.blueGrey,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 11,
                                      horizontal: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                              if (_schoolLogoBase64 != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0x26EF4444),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: IconButton(
                                    onPressed: () => _deleteLogo(true),
                                    icon: const Icon(
                                      Icons.delete_forever,
                                      color: Colors.redAccent,
                                      size: 22,
                                    ),
                                    tooltip: 'حذف لوغو المؤسسة',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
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
          final lines = check.stdout.toString().trim().split(RegExp(r'[\r\n]+'));
          if (lines.isNotEmpty && lines.first.trim().isNotEmpty) {
            return lines.first.trim();
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// مسار حفظ آمن (Windows: Downloads\التدبير المدرسي | الهاتف: مجلد التنزيلات أو التخزين المؤقت)
  static Future<String> buildSafeOutputPath(String fileName) async {
    if (!kIsWeb && Platform.isWindows) {
      final String userProfile =
          Platform.environment['USERPROFILE'] ?? Directory.current.path;
      final Directory outDir =
      Directory('$userProfile\\Downloads\\التدبير المدرسي');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
      return fileName.isEmpty ? outDir.path : '${outDir.path}\\$fileName';
    }

    Directory outDir;
    if (!kIsWeb && Platform.isAndroid) {
      final Directory androidDownloads =
      Directory('/storage/emulated/0/Download/التدبير المدرسي');
      try {
        if (!await androidDownloads.exists()) {
          await androidDownloads.create(recursive: true);
        }
        outDir = androidDownloads;
      } catch (_) {
        outDir = Directory('${Directory.systemTemp.path}/التدبير المدرسي');
        if (!await outDir.exists()) {
          await outDir.create(recursive: true);
        }
      }
    } else {
      outDir = Directory('${Directory.systemTemp.path}/التدبير المدرسي');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
    }
    return fileName.isEmpty ? outDir.path : '${outDir.path}/$fileName';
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

    final Map<String, String> logoPrefs = {};
    for (final key in prefs.getKeys()) {
      if (key.toLowerCase().contains('logo')) {
        final val = prefs.getString(key);
        if (val != null && val.isNotEmpty) {
          logoPrefs[key] = val;
        }
      }
    }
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
          workingDirectory: File(exePath).parent.path,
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
          workingDirectory: File(pyPath).parent.path,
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

  // 1. النموذج الأسبوعي للغياب
  static Future<void> generateWeeklyPdfWithPython({
    required String startDateStr,
    required List<String> selectedClasses,
    required List<dynamic> studentsData,
    required List<dynamic> timetableData,
    required String action,
    String templateType = 'standard',
    required String outputPdfPath,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      await _generateMobileDartPdf(
        actionType: 'weekly_absence_sheet',
        docTitle: 'ورقة الغياب الأسبوعي',
        outputPdfPath: outputPdfPath,
        extraData: {
          'start_date': startDateStr,
          'selected_classes': selectedClasses,
          'students': studentsData,
          'timetable': timetableData,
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
        "students": studentsData,
        "timetable": timetableData,
      },
    );
  }

  // 2. أوراق السماح بالدخول
  static Future<void> generateBlankAdmissionPermitPdf({
    required String outputPdfPath,
    String templateType = 'admission_permit',
    Map<String, dynamic>? studentData,
  }) async {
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
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();
    final String academy =
        prefs.getString('saved_academy') ?? prefs.getString('academy') ?? '';
    final now = DateTime.now();
    final String defaultYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String schoolYear =
    (extraData['school_year'] ?? prefs.getString('school_year') ?? defaultYear)
        .toString();

    final String noticeDate = (extraData['notice_date'] ??
        '${now.year}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}')
        .toString();
    final String secondaryDate =
    (extraData['secondary_date'] ?? noticeDate).toString();
    final String teacherName = (extraData['teacher'] ?? '').toString().trim();
    final String semester = (extraData['semester'] ?? '').toString().trim();
    final String selectedClass =
    (extraData['selected_class'] ?? '').toString().trim();
    final bool isBlank = extraData['is_blank'] == true;

    final List<dynamic> students = [];
    if (studentData != null) {
    students.add(Map<String, dynamic>.from(studentData));
    }
    if (extraData['students'] is List) {
    for (final item in (extraData['students'] as List)) {
    if (item is Map) {
    students.add(Map<String, dynamic>.from(item));
    }
    }
    }

    final fontRegular = await PdfGoogleFonts.cairoRegular();
    final fontBold = await PdfGoogleFonts.cairoBold();

    final pdf = pw.Document(
    theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
    );

    pw.Widget buildMinistryHeader({bool compact = false}) {
    return pw.Container(
    padding: pw.EdgeInsets.only(bottom: compact ? 4 : 8),
    decoration: const pw.BoxDecoration(
    border: pw.Border(
    bottom: pw.BorderSide(color: PdfColors.grey700, width: 1),
    ),
    ),
    child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
    pw.Expanded(
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
    pw.Text('المملكة المغربية',
    style: pw.TextStyle(
    fontSize: compact ? 8 : 10,
    fontWeight: pw.FontWeight.bold)),
    pw.Text('وزارة التربية الوطنية والتعليم الأولي والرياضة',
    style: pw.TextStyle(fontSize: compact ? 7.5 : 9)),
    if (academy.isNotEmpty)
    pw.Text(academy,
    style: pw.TextStyle(fontSize: compact ? 7.5 : 9)),
    if (directorate.isNotEmpty)
    pw.Text('المديرية الإقليمية: $directorate',
    style: pw.TextStyle(fontSize: compact ? 7.5 : 9)),
    pw.Text(schoolName,
    style: pw.TextStyle(
    fontSize: compact ? 8 : 9.5,
    fontWeight: pw.FontWeight.bold)),
    ],
    ),
    ),
    pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
    pw.Text('السنة الدراسية: $schoolYear',
    style: pw.TextStyle(
    fontSize: compact ? 8 : 9.5,
    fontWeight: pw.FontWeight.bold)),
    pw.Text('التاريخ: $noticeDate',
    style: pw.TextStyle(fontSize: compact ? 7.5 : 9)),
    ],
    ),
    ],
    ),
    );
    }

    pw.Widget buildTitleBanner(String title) {
    return pw.Container(
    width: double.infinity,
    margin: const pw.EdgeInsets.symmetric(vertical: 10),
    padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 12),
    decoration: pw.BoxDecoration(
    color: PdfColors.grey200,
    border: pw.Border.all(color: PdfColors.grey800, width: 1),
    borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Center(
    child: pw.Text(
    title,
    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
    ),
    ),
    );
    }

    // 1. أوراق السماح بالدخول (4 بطاقات في صفحة A4)
    if (actionType == 'blank_admission_permit') {
    final List<dynamic> permits =
    students.isNotEmpty ? students : List.generate(4, (_) => {});
    for (int i = 0; i < permits.length; i += 4) {
    final chunk = permits.sublist(
    i, (i + 4 > permits.length) ? permits.length : i + 4);
    pdf.addPage(
    pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(18),
    build: (ctx) => pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Column(
    children: chunk.map((st) {
    final stName =
    (st['full_name'] ?? st['name'] ?? '').toString().trim();
    final stCls = (st['class'] ?? '').toString().trim();
    return pw.Expanded(
    child: pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 8),
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
    border:
    pw.Border.all(color: PdfColors.black, width: 1),
    ),
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
    pw.Row(
    mainAxisAlignment:
    pw.MainAxisAlignment.spaceBetween,
    children: [
    pw.Text(schoolName,
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold)),
    pw.Text('ورقة السماح بالدخول إلى القسم',
    style: pw.TextStyle(
    fontSize: 11,
    fontWeight: pw.FontWeight.bold)),
    pw.Text('السنة: $schoolYear',
    style: const pw.TextStyle(fontSize: 8.5)),
    ],
    ),
    pw.Text(
    'يُسمح للتلميذ(ة): ${stName.isNotEmpty ? stName : '..................................................'}    القسم: ${stCls.isNotEmpty ? stCls : '..................'}',
    style: const pw.TextStyle(fontSize: 10),
    ),
    pw.Text(
    'بالالتحاق بقسمه(ا) يوم: ............................ على الساعة: ...................   السبب: ........................................',
    style: const pw.TextStyle(fontSize: 9.5),
    ),
    pw.Align(
    alignment: pw.Alignment.centerLeft,
    child: pw.Text('توقيع الحارس العام للخارجية:',
    style: pw.TextStyle(
    fontSize: 9.5,
    fontWeight: pw.FontWeight.bold)),
    ),
    ],
    ),
    ),
    );
    }).toList(),
    ),
    ),
    ),
    );
    }
    }
    // 2. ورقة الغياب الأسبوعي (صفحة أفقية لكل قسم)
    else if (actionType == 'weekly_absence_sheet') {
    final List<String> classes = (extraData['selected_classes'] as List?)
        ?.map((e) => e.toString())
        .toList() ??
    [];
    final String startDate = (extraData['start_date'] ?? noticeDate).toString();
    const days = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت'
    ];

    for (final cls in classes) {
    final classStudents = students
        .where((s) => (s['class'] ?? '').toString().trim() == cls)
        .toList();
    final rowsToRender = classStudents.isNotEmpty
    ? classStudents
        : List.generate(30, (_) => <String, dynamic>{});

    pdf.addPage(
    pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(14),
    header: (_) => pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Column(
    children: [
    buildMinistryHeader(compact: true),
    pw.SizedBox(height: 4),
    pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
    pw.Text('ورقة الغياب الأسبوعي — القسم: $cls',
    style: pw.TextStyle(
    fontSize: 11, fontWeight: pw.FontWeight.bold)),
    pw.Text('الأسبوع ابتداءً من: $startDate',
    style: pw.TextStyle(
    fontSize: 10, fontWeight: pw.FontWeight.bold)),
    ],
    ),
    pw.SizedBox(height: 4),
    ],
    ),
    ),
    build: (_) => [
    pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Table(
    border: pw.TableBorder.all(color: PdfColors.black, width: 0.6),
    columnWidths: {
    0: const pw.FixedColumnWidth(24),
    1: const pw.FixedColumnWidth(135),
    for (int c = 2; c < 50; c++)
    c: const pw.FlexColumnWidth(1),
    },
    children: [
    pw.TableRow(
    decoration:
    const pw.BoxDecoration(color: PdfColors.grey300),
    children: [
    pw.Center(
    child: pw.Text('ر.ت',
    style: pw.TextStyle(
    fontSize: 7.5,
    fontWeight: pw.FontWeight.bold))),
    pw.Center(
    child: pw.Text('الاسم الكامل للتلميذ(ة)',
    style: pw.TextStyle(
    fontSize: 8,
    fontWeight: pw.FontWeight.bold))),
    ...days.expand((d) => List.generate(
    8,
    (h) => pw.Center(
    child: pw.Text(
    h == 0 ? d.substring(0, 3) : '${h + 1}',
    style: pw.TextStyle(
    fontSize: 6.5,
    fontWeight: pw.FontWeight.bold),
    ),
    ),
    )),
    ],
    ),
    ...List.generate(rowsToRender.length, (idx) {
    final st = rowsToRender[idx];
    final name = (st['full_name'] ?? st['name'] ?? '')
        .toString()
        .trim();
    return pw.TableRow(
    children: [
    pw.Center(
    child: pw.Text('${idx + 1}',
    style: const pw.TextStyle(fontSize: 7.5))),
    pw.Padding(
    padding: const pw.EdgeInsets.symmetric(
    horizontal: 3, vertical: 2),
    child: pw.Text(name,
    style: const pw.TextStyle(fontSize: 7.5)),
    ),
    ...List.generate(48, (_) => pw.SizedBox(height: 12)),
    ],
    );
    }),
    ],
    ),
    ),
    ],
    ),
    );
    }
    }
    // 3. لائحة التلاميذ أو التقرير التربوي الجماعي
    else if (actionType == 'student_list_sheet' ||
    actionType == 'collective_educational_report') {
    final String listTitle =
    (extraData['custom_list_title'] ?? docTitle).toString();
    final rows = (isBlank || students.isEmpty)
    ? List.generate(25, (_) => <String, dynamic>{})
        : students;

    pdf.addPage(
    pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(20),
    header: (_) => pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Column(
    children: [
    buildMinistryHeader(),
    buildTitleBanner(selectedClass.isNotEmpty
    ? '$listTitle — القسم: $selectedClass'
        : listTitle),
    ],
    ),
    ),
    build: (_) => [
    pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
    if (actionType == 'collective_educational_report') ...[
    pw.Text(
    'الأستاذ(ة): ${teacherName.isNotEmpty ? teacherName : '........................................'}',
    style: pw.TextStyle(
    fontSize: 11, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 6),
    pw.Container(
    width: double.infinity,
    height: 90,
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
    border: pw.Border.all(color: PdfColors.grey700),
    ),
    child: pw.Text('موضوع التقرير وملاحظات الأستاذ(ة):',
    style: const pw.TextStyle(fontSize: 10)),
    ),
    pw.SizedBox(height: 10),
    ],
    pw.Table(
    border:
    pw.TableBorder.all(color: PdfColors.black, width: 0.7),
    columnWidths: const {
    0: pw.FixedColumnWidth(30),
    1: pw.FlexColumnWidth(3),
    2: pw.FlexColumnWidth(1.5),
    3: pw.FlexColumnWidth(1.3),
    4: pw.FlexColumnWidth(2),
    },
    children: [
    pw.TableRow(
    decoration:
    const pw.BoxDecoration(color: PdfColors.grey300),
    children: [
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('ر.ت',
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('الاسم الكامل',
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('رمز مسار',
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('القسم',
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('ملاحظات / الهاتف',
    style: pw.TextStyle(
    fontSize: 9,
    fontWeight: pw.FontWeight.bold))),
    ],
    ),
    ...List.generate(rows.length, (i) {
    final st = rows[i];
    return pw.TableRow(
    children: [
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text('${i + 1}',
    style: const pw.TextStyle(fontSize: 9))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text(
    (st['full_name'] ?? st['name'] ?? '')
        .toString(),
    style: const pw.TextStyle(fontSize: 9))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text(
    (st['code'] ?? st['massar'] ?? '')
        .toString(),
    style: const pw.TextStyle(fontSize: 9))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text((st['class'] ?? '').toString(),
    style: const pw.TextStyle(fontSize: 9))),
    pw.Padding(
    padding: const pw.EdgeInsets.all(4),
    child: pw.Text(
    (st['all_phones'] ?? st['phone'] ?? '')
        .toString(),
    style: const pw.TextStyle(fontSize: 8.5))),
    ],
    );
    }),
    ],
    ),
    ],
    ),
    ),
    ],
    ),
    );
    }
    // 4. الأقنان السرية (مسار) — 6 قصاصات في الصفحة
    else if (actionType == 'student_code_slips' ||
    actionType == 'tuteur_code_slips') {
    final bool isTuteur = actionType == 'tuteur_code_slips';
    final list = students.isNotEmpty ? students : [{}];
    for (int i = 0; i < list.length; i += 6) {
    final chunk =
    list.sublist(i, (i + 6 > list.length) ? list.length : i + 6);
    pdf.addPage(
    pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(16),
    build: (_) => pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Wrap(
    spacing: 10,
    runSpacing: 10,
    children: chunk.map((st) {
    final stName =
    (st['full_name'] ?? st['name'] ?? '').toString();
    final stCode =
    (st['code'] ?? st['massar'] ?? '').toString();
    final stCls = (st['class'] ?? '').toString();
    final secret = isTuteur
    ? (st['tuteur_password'] ??
    st['parent_code'] ??
    st['password'] ??
    '....................')
        .toString()
        : (st['student_password'] ??
    st['password'] ??
    st['code_secret'] ??
    '....................')
        .toString();

    return pw.Container(
    width: 265,
    height: 235,
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
    border: pw.Border.all(color: PdfColors.black, width: 1),
    ),
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
    pw.Text(schoolName,
    style: pw.TextStyle(
    fontSize: 9, fontWeight: pw.FontWeight.bold)),
    pw.Center(
    child: pw.Text(
    isTuteur
    ? 'بطاقة القن السري للولي (فضاء الأولياء)'
        : 'بطاقة القن السري للتلميذ(ة) (فضاء المتمدرس)',
    style: pw.TextStyle(
    fontSize: 10, fontWeight: pw.FontWeight.bold),
    ),
    ),
    pw.Divider(),
    pw.Text('الاسم الكامل: $stName',
    style: const pw.TextStyle(fontSize: 9.5)),
    pw.Text('القسم: $stCls',
    style: const pw.TextStyle(fontSize: 9.5)),
    pw.Text(
    'اسم المستخدم: ${stCode.isNotEmpty ? '$stCode@taalim.ma' : '....................'}',
    style: const pw.TextStyle(fontSize: 9)),
    pw.Text('القن السري الأولي: $secret',
    style: pw.TextStyle(
    fontSize: 10, fontWeight: pw.FontWeight.bold)),
    pw.Text('توقيع الإدارة:',
    style: const pw.TextStyle(fontSize: 8.5)),
    ],
    ),
    );
    }).toList(),
    ),
    ),
    ),
    );
    }
    }
    // 5. باقي الوثائق الفردية (الإشعارات، الالتزامات، الفحص الطبي، التقارير الفردية)
    else {
    final List<dynamic> targets =
    (isBlank || students.isEmpty) ? [{}] : students;

    for (final st in targets) {
    final String stName =
    (st['full_name'] ?? st['name'] ?? '').toString().trim();
    final String stCls = (st['class'] ?? '').toString().trim();
    final String stCode =
    (st['code'] ?? st['massar'] ?? '').toString().trim();
    final String stPhone =
    (st['all_phones'] ?? st['phone'] ?? '').toString().trim();
    final String guardian =
    (st['tuteur_name'] ?? st['parent_name'] ?? '').toString().trim();

    pdf.addPage(
    pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(24),
    build: (_) => pw.Directionality(
    textDirection: pw.TextDirection.rtl,
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
    buildMinistryHeader(),
    buildTitleBanner(docTitle),
    pw.SizedBox(height: 8),
    pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
    border: pw.Border.all(color: PdfColors.grey700),
    borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
    pw.Text(
    'الاسم الكامل للتلميذ(ة): ${stName.isNotEmpty ? stName : '...........................................................'}',
    style: pw.TextStyle(
    fontSize: 11, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 5),
    pw.Text(
    'القسم: ${stCls.isNotEmpty ? stCls : '.......................'}        رمز مسار: ${stCode.isNotEmpty ? stCode : '...........................'}',
    style: const pw.TextStyle(fontSize: 10.5),
    ),
    if (guardian.isNotEmpty || stPhone.isNotEmpty) ...[
    pw.SizedBox(height: 5),
    pw.Text(
    'ولي الأمر: ${guardian.isNotEmpty ? guardian : '...........................'}        الهاتف: ${stPhone.isNotEmpty ? stPhone : '.......................'}',
    style: const pw.TextStyle(fontSize: 10.5),
    ),
    ],
    ],
    ),
    ),
    pw.SizedBox(height: 16),
    ..._buildBodyParagraphsForDoc(
    actionType: actionType,
    noticeDate: noticeDate,
    secondaryDate: secondaryDate,
    teacherName: teacherName,
    semester: semester,
    ),
    pw.Spacer(),
    pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
    pw.Text(
    (actionType == 'ponctuality_notice' ||
    actionType == 'good_behavior_notice')
    ? 'توقيع التلميذ(ة) وولي الأمر:'
        : 'توقيع ولي الأمر:',
    style: pw.TextStyle(
    fontSize: 10.5, fontWeight: pw.FontWeight.bold),
    ),
    pw.Text(
    'توقيع الحارس العام / الإدارة:',
    style: pw.TextStyle(
    fontSize: 10.5, fontWeight: pw.FontWeight.bold),
    ),
    ],
    ),
    pw.SizedBox(height: 40),
    ],
    ),
    ),
    ),
    );
    }
    }

    final File outFile = File(outputPdfPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(await pdf.save());
  }

  static List<pw.Widget> _buildBodyParagraphsForDoc({
    required String actionType,
    required String noticeDate,
    required String secondaryDate,
    required String teacherName,
    required String semester,
  }) {
    switch (actionType) {
      case 'medical_check':
        return [
          pw.Text(
            'يشرفني أن أطلب من السيد(ة) طبيب(ة) الصحة المدرسية إجراء فحص طبي للتلميذ(ة) المشار إليه(ا) أعلاه، وذلك بتاريخ: $noticeDate.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 5),
          ),
          pw.SizedBox(height: 14),
          pw.Container(
            width: double.infinity,
            height: 160,
            padding: const pw.EdgeInsets.all(10),
            decoration:
            pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
            child: pw.Text('قرار ونتيجة الفحص الطبي:',
                style: pw.TextStyle(
                    fontSize: 11, fontWeight: pw.FontWeight.bold)),
          ),
        ];

      case 'absence_notice':
        return [
          pw.Text(
            'إلى السيد(ة) ولي أمر التلميذ(ة)،\nنخبركم أن ابنكم / ابنتكم قد تغيب(ت) عن الدراسة دون مبرر مقبول، لذا المرجو الحضور إلى مكتب الحراسة العامة للخارجية في أقرب وقت لتبرير هذا الغياب.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'non_attendance_notice':
        return [
          pw.Text(
            'إلى السيد(ة) ولي أمر التلميذ(ة)،\nنخبركم أن ابنكم / ابنتكم لم يلتحق(ت) بالمؤسسة منذ بداية الموسم الدراسي إلى غاية $noticeDate. نرجو منكم الالتحاق الفوري بالمؤسسة لتسوية وضعيته(ا) الدراسية.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'interruption_notice':
        return [
          pw.Text(
            'إلى السيد(ة) ولي أمر التلميذ(ة)،\nنخبركم أن ابنكم / ابنتكم قد انقطع(ت) عن الدراسة منذ تاريخ $secondaryDate دون الإدلاء بأي مبرر قانوني، وعليه فإن المؤسسة ستتخذ الإجراءات الإدارية الجاري بها العمل في حالة عدم الالتحاق.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'strikeoff_notice':
        return [
          pw.Text(
            'إلى السيد(ة) ولي أمر التلميذ(ة)،\nبناءً على الانقطاع المستمر لابنكم / ابنتكم عن الدراسة منذ تاريخ $secondaryDate رغم الإشعارات الموجهة إليكم، نخبركم أنه تم التشطيب على اسمه(ا) من لوائح المؤسسة.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'ponctuality_notice':
        return [
          pw.Text(
            'أنا الموقع(ة) أسفله، التلميذ(ة) وبمعية ولي أمري، ألتزم التزاماً تاماً باحترام أوقات الدخول والخروج والمواظبة على جميع الحصص الدراسية وعدم التغيب إلا بمبرر قانوني مقبول لدى الإدارة.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'good_behavior_notice':
        return [
          pw.Text(
            'أنا الموقع(ة) أسفله، التلميذ(ة) وبمعية ولي أمري، ألتزم باحترام القانون الداخلي للمؤسسة والأطر الإدارية والتربوية وزملائي التلاميذ، والابتعاد عن كل سلوك يخل بالسير العادي للدراسة.',
            style: const pw.TextStyle(fontSize: 11.5, lineSpacing: 6),
          ),
        ];

      case 'disciplinary_report':
      case 'zero_grade_report':
        return [
          pw.Text(
            'الأستاذ(ة): ${teacherName.isNotEmpty ? teacherName : '..................................................'}',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          if (actionType == 'zero_grade_report')
            pw.Text(
              'الأسدوس: ${semester.isNotEmpty ? semester : '...................................'}',
              style:
              pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
          pw.SizedBox(height: 10),
          pw.Container(
            width: double.infinity,
            height: 210,
            padding: const pw.EdgeInsets.all(10),
            decoration:
            pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
            child: pw.Text(
              actionType == 'zero_grade_report'
                  ? 'تفاصيل وأسباب منح نقطة الصفر:'
                  : 'وقائع وتفاصيل التقرير السلوكي:',
              style:
              pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ];

      default:
        return [
          pw.Container(
            width: double.infinity,
            height: 220,
            padding: const pw.EdgeInsets.all(10),
            decoration:
            pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
            child: pw.Text('محتوى الوثيقة:',
                style: const pw.TextStyle(fontSize: 10.5)),
          ),
        ];
    }
  }
}

// ============================================================================
// ==================== بوابة استعمال الزمن ومولّد PDF والصور ====================
// ============================================================================

class TimetableSlotEntry {
  final String dayKey; // monday .. saturday
  final int slotIndex; // 0..7 (0-3 صباحاً، 4-7 مساءً)
  final String subject;
  final String teacher;
  final String className;
  final String room;

  TimetableSlotEntry({
    required this.dayKey,
    required this.slotIndex,
    required this.subject,
    required this.teacher,
    required this.className,
    required this.room,
  });
}

class SchoolHeaderData {
  final String schoolName;
  final String regionInfo;
  final String academy;
  final Uint8List? schoolLogoBytes;
  final Uint8List? ministryLogoBytes;

  SchoolHeaderData({
    required this.schoolName,
    required this.regionInfo,
    required this.academy,
    this.schoolLogoBytes,
    this.ministryLogoBytes,
  });
}

class PhoneContactOption {
  final String label;
  final String phone;

  const PhoneContactOption({
    required this.label,
    required this.phone,
  });
}

// ============================================================================
// ========== 0. خدمة توحيد الخط (Noto Naskh Arabic / Amiri) للصورة و PDF ======
// ============================================================================

class TimetableFontService {
  static const String unifiedFontFamily = 'TimetableNaskh';
  static bool _flutterFontRegistered = false;
  static Uint8List? _regularBytes;
  static Uint8List? _boldBytes;
  static pw.Font? _pdfRegular;
  static pw.Font? _pdfBold;

  static dynamic ensureUnifiedFontLoaded() async {
    if (_flutterFontRegistered && _pdfRegular != null && _pdfBold != null) {
      return;
    }

    try {
      if (!kIsWeb) {
        final cacheFile =
        await TimetableHelper.getPersistentHeaderCacheFile() as File?;
        final Directory? cacheDir = cacheFile?.parent;
        File? regFile;
        File? boldFile;

        if (cacheDir != null) {
          regFile = File(
              '${cacheDir.path}${Platform.pathSeparator}NotoNaskhArabic-Regular.ttf');
          boldFile = File(
              '${cacheDir.path}${Platform.pathSeparator}NotoNaskhArabic-Bold.ttf');

          if (await regFile.exists() && await boldFile.exists()) {
            final r = await regFile.readAsBytes();
            final b = await boldFile.readAsBytes();
            if (r.length > 10000 && b.length > 10000) {
              _regularBytes = r;
              _boldBytes = b;
            }
          }
        }

        // تحميل خط Noto Naskh Arabic (البديل المحسّن لـ Amiri) وتخزينه محلياً
        if (_regularBytes == null || _boldBytes == null) {
          final client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 6);
          try {
            final reqReg = await client.getUrl(Uri.parse(
                'https://raw.githubusercontent.com/google/fonts/main/ofl/notonaskharabic/NotoNaskhArabic%5Bwght%5D.ttf'));
            final resReg = await reqReg.close();
            if (resReg.statusCode == 200) {
              final List<int> collected = [];
              await for (final chunk in resReg) {
                collected.addAll(chunk);
              }
              final bytes = Uint8List.fromList(collected);
              if (bytes.length > 10000) {
                _regularBytes = bytes;
                _boldBytes = bytes;
                if (regFile != null && boldFile != null) {
                  await regFile.writeAsBytes(bytes, flush: true);
                  await boldFile.writeAsBytes(bytes, flush: true);
                }
              }
            }
          } catch (_) {
          } finally {
            client.close();
          }
        }
      }

      if (_regularBytes != null && _boldBytes != null) {
        if (!_flutterFontRegistered) {
          final loader = FontLoader(unifiedFontFamily);
          loader.addFont(
              Stream.value(ByteData.sublistView(_regularBytes!)).first);
          loader.addFont(Stream.value(ByteData.sublistView(_boldBytes!)).first);
          await loader.load();
          _flutterFontRegistered = true;
        }
        _pdfRegular ??= pw.Font.ttf(ByteData.sublistView(_regularBytes!));
        _pdfBold ??= pw.Font.ttf(ByteData.sublistView(_boldBytes!));
      }
    } catch (_) {}
  }

  static dynamic getPdfFonts() async {
    await ensureUnifiedFontLoaded();
    if (_pdfRegular != null && _pdfBold != null) {
      return <String, pw.Font>{'regular': _pdfRegular!, 'bold': _pdfBold!};
    }
    try {
      final reg = await PdfGoogleFonts.notoNaskhArabicRegular();
      final bld = await PdfGoogleFonts.notoNaskhArabicBold();
      _pdfRegular = reg;
      _pdfBold = bld;
      return <String, pw.Font>{'regular': reg, 'bold': bld};
    } catch (_) {
      try {
        final regAmiri = await PdfGoogleFonts.amiriRegular();
        final bldAmiri = await PdfGoogleFonts.amiriBold();
        _pdfRegular = regAmiri;
        _pdfBold = bldAmiri;
        return <String, pw.Font>{'regular': regAmiri, 'bold': bldAmiri};
      } catch (_) {}

      if (!kIsWeb) {
        final List<String> localPaths = Platform.isWindows
            ? [
          r'C:\Windows\Fonts\tradbdo.ttf',
          r'C:\Windows\Fonts\trado.ttf',
          r'C:\Windows\Fonts\tahomabd.ttf',
          r'C:\Windows\Fonts\arialbd.ttf',
        ]
            : [
          '/system/fonts/NotoNaskhArabic-Bold.ttf',
          '/system/fonts/NotoNaskhArabic-Regular.ttf',
          '/system/fonts/NotoSansArabic-Bold.ttf',
        ];
        pw.Font? found;
        for (final path in localPaths) {
          try {
            final f = File(path);
            if (await f.exists()) {
              final bytes = await f.readAsBytes();
              found = pw.Font.ttf(bytes.buffer.asByteData());
              break;
            }
          } catch (_) {}
        }
        if (found != null) {
          return <String, pw.Font>{'regular': found, 'bold': found};
        }
      }
      return <String, pw.Font>{
        'regular': pw.Font.helvetica(),
        'bold': pw.Font.helveticaBold(),
      };
    }
  }
}

// ============================================================================
// ==================== 1. المساعد والتخزين المحلي والسحابي ====================
// ============================================================================

class TimetableHelper {
  static String? cachedSchoolLogoB64;
  static String? cachedMinistryLogoB64;
  static const List<String> dayKeys = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
  ];

  static const Map<String, String> dayLabelsAr = {
    'monday': 'الإثنين',
    'tuesday': 'الثلاثاء',
    'wednesday': 'الأربعاء',
    'thursday': 'الخميس',
    'friday': 'الجمعة',
    'saturday': 'السبت',
  };

  static const List<String> hourRanges = [
    '08:00-09:00',
    '09:00-10:00',
    '10:00-11:00',
    '11:00-12:00',
    '14:00-15:00',
    '15:00-16:00',
    '16:00-17:00',
    '17:00-18:00',
  ];

  static dynamic getPersistentHeaderCacheFile() async {
    if (kIsWeb) return null;
    try {
      String baseDir;
      if (Platform.isWindows) {
        baseDir = Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['USERPROFILE'] ??
            Directory.systemTemp.path;
      } else {
        baseDir = Directory.systemTemp.path;
      }
      final dir = Directory('$baseDir${Platform.pathSeparator}ArjanSchoolData');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File(
          '${dir.path}${Platform.pathSeparator}school_header_cache.json');
    } catch (_) {
      return null;
    }
  }

  static dynamic saveHeaderToLocalFile(Map<String, dynamic> data) async {
    try {
      final file = await getPersistentHeaderCacheFile() as File?;
      if (file == null) return;
      Map<String, dynamic> existing = {};
      if (await file.exists()) {
        try {
          existing = jsonDecode(await file.readAsString(encoding: utf8))
          as Map<String, dynamic>;
        } catch (_) {}
      }
      existing.addAll(data);
      await file.writeAsString(jsonEncode(existing), encoding: utf8);
    } catch (_) {}
  }

  static dynamic loadSchoolHeaderData() async {
    await TimetableFontService.ensureUnifiedFontLoaded();

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String schoolCode = (prefs.getString('school_code') ?? '').trim();

    String schoolName = (prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        prefs.getString('etablissement') ??
        '')
        .trim();
    String regionInfo = (prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ??
        '')
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();
    String academy = (prefs.getString('saved_academy') ??
        prefs.getString('academy') ??
        '')
        .trim();

    String? schoolLogoB64 =
        cachedSchoolLogoB64 ?? prefs.getString('school_logo_base64');
    String? ministryLogoB64 =
        cachedMinistryLogoB64 ?? prefs.getString('ministry_logo_base64');

    if (!kIsWeb) {
      try {
        final cacheFile = await getPersistentHeaderCacheFile() as File?;
        if (cacheFile != null && await cacheFile.exists()) {
          final Map<String, dynamic> localMap =
          jsonDecode(await cacheFile.readAsString(encoding: utf8))
          as Map<String, dynamic>;
          if (schoolName.isEmpty || schoolName == 'مؤسسة تعليمية') {
            schoolName = (localMap['school_name'] ?? '').toString().trim();
          }
          if (regionInfo.isEmpty) {
            regionInfo = (localMap['region_info'] ?? '').toString().trim();
          }
          if (academy.isEmpty) {
            academy = (localMap['academy'] ?? '').toString().trim();
          }
          if (schoolLogoB64 == null || schoolLogoB64.isEmpty) {
            schoolLogoB64 = localMap['school_logo_base64']?.toString();
          }
          if (ministryLogoB64 == null || ministryLogoB64.isEmpty) {
            ministryLogoB64 = localMap['ministry_logo_base64']?.toString();
          }
        }
      } catch (_) {}
    }

    if (schoolCode.isNotEmpty &&
        schoolCode != 'XYZ' &&
        (schoolName.isEmpty ||
            schoolName == 'مؤسسة تعليمية' ||
            schoolLogoB64 == null ||
            schoolLogoB64.isEmpty ||
            ministryLogoB64 == null ||
            ministryLogoB64.isEmpty)) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .get();
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          final cloudName = (d['school_name'] ??
              d['name'] ??
              d['etablissement'] ??
              '')
              .toString()
              .trim();
          final cloudRegion = (d['region_info'] ??
              d['region'] ??
              d['city'] ??
              d['direction'] ??
              '')
              .toString()
              .replaceAll('إقليم:', '')
              .replaceAll('إقليم :', '')
              .trim();
          final cloudAcademy =
          (d['academy'] ?? d['academie'] ?? '').toString().trim();
          final cloudSchoolLogo = d['school_logo_base64']?.toString();
          final cloudMinistryLogo = d['ministry_logo_base64']?.toString();

          if ((schoolName.isEmpty || schoolName == 'مؤسسة تعليمية') &&
              cloudName.isNotEmpty) {
            schoolName = cloudName;
            await prefs.setString('saved_school_name', schoolName);
            await prefs.setString('school_name', schoolName);
          }
          if (regionInfo.isEmpty && cloudRegion.isNotEmpty) {
            regionInfo = cloudRegion;
            await prefs.setString('saved_region_info', regionInfo);
          }
          if (academy.isEmpty && cloudAcademy.isNotEmpty) {
            academy = cloudAcademy;
            await prefs.setString('saved_academy', academy);
          }
          if ((schoolLogoB64 == null || schoolLogoB64.isEmpty) &&
              cloudSchoolLogo != null &&
              cloudSchoolLogo.isNotEmpty) {
            schoolLogoB64 = cloudSchoolLogo;
            cachedSchoolLogoB64 = cloudSchoolLogo;
            try {
              await prefs.setString('school_logo_base64', schoolLogoB64);
            } catch (_) {}
          }
          if ((ministryLogoB64 == null || ministryLogoB64.isEmpty) &&
              cloudMinistryLogo != null &&
              cloudMinistryLogo.isNotEmpty) {
            ministryLogoB64 = cloudMinistryLogo;
            cachedMinistryLogoB64 = cloudMinistryLogo;
            try {
              await prefs.setString('ministry_logo_base64', ministryLogoB64);
            } catch (_) {}
          }

          await saveHeaderToLocalFile({
            if (schoolName.isNotEmpty) 'school_name': schoolName,
            if (regionInfo.isNotEmpty) 'region_info': regionInfo,
            if (academy.isNotEmpty) 'academy': academy,
            if (schoolLogoB64 != null && schoolLogoB64.isNotEmpty)
              'school_logo_base64': schoolLogoB64,
            if (ministryLogoB64 != null && ministryLogoB64.isNotEmpty)
              'ministry_logo_base64': ministryLogoB64,
          });
        }
      } catch (_) {}
    }

    if (schoolName.isEmpty) {
      schoolName = 'مؤسسة تعليمية';
    }

    final Uint8List? schoolBytes =
    await _decodeAndNormalizeLogo(schoolLogoB64) as Uint8List?;
    final Uint8List? ministryBytes =
    await _decodeAndNormalizeLogo(ministryLogoB64) as Uint8List?;

    return SchoolHeaderData(
      schoolName: schoolName,
      regionInfo: regionInfo,
      academy: academy,
      schoolLogoBytes: schoolBytes,
      ministryLogoBytes: ministryBytes,
    );
  }

  static dynamic _decodeAndNormalizeLogo(String? rawB64) async {
    if (rawB64 == null || rawB64.trim().isEmpty) return null;
    try {
      String clean = rawB64.trim();
      if (clean.contains(',')) {
        clean = clean.split(',').last.trim();
      }
      clean = clean.replaceAll(RegExp(r'\s+'), '');
      final Uint8List rawBytes = base64Decode(clean);
      try {
        final ui.Codec codec = await ui.instantiateImageCodec(rawBytes);
        final ui.FrameInfo frame = await codec.getNextFrame();
        final pngData =
        await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (pngData != null) return pngData.buffer.asUint8List();
      } catch (_) {}
      return rawBytes;
    } catch (_) {
      return null;
    }
  }

  static List<TimetableSlotEntry> parseAllRows() {
    final List<TimetableSlotEntry> list = [];
    for (final raw in globalTimetableRows) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final String dayRaw =
      (m['day'] ?? m['Day'] ?? m['اليوم'] ?? '').toString().trim();
      final String hourRaw =
      (m['hour'] ?? m['Hour'] ?? m['الحصة'] ?? '').toString().trim();
      final String subject =
      (m['subject'] ?? m['Subject'] ?? m['المادة'] ?? '').toString().trim();
      final String teacher =
      (m['teacher'] ?? m['Teachers'] ?? m['الأستاذ'] ?? '')
          .toString()
          .trim();
      final String cls =
      (m['class'] ?? m['Students Sets'] ?? m['القسم'] ?? '')
          .toString()
          .trim();
      final String room =
      (m['room'] ?? m['Room'] ?? m['القاعة'] ?? '').toString().trim();

      if (dayRaw.isEmpty || hourRaw.isEmpty) continue;

      final String dUp = dayRaw.toUpperCase();
      String dKey = '';
      if (dUp.contains('LUNDI') || dUp.contains('اثنين') || dUp.contains('إثنين')) {
        dKey = 'monday';
      } else if (dUp.contains('MARDI') || dUp.contains('ثلاثاء')) {
        dKey = 'tuesday';
      } else if (dUp.contains('MERCREDI') ||
          dUp.contains('اربعاء') ||
          dUp.contains('أربعاء')) {
        dKey = 'wednesday';
      } else if (dUp.contains('JEUDI') || dUp.contains('خميس')) {
        dKey = 'thursday';
      } else if (dUp.contains('VENDREDI') || dUp.contains('جمعة')) {
        dKey = 'friday';
      } else if (dUp.contains('SAMEDI') || dUp.contains('سبت')) {
        dKey = 'saturday';
      }
      if (dKey.isEmpty) continue;

      final bool isEvening =
          dUp.endsWith('_S') || dUp.contains('SOIR') || dUp.contains('مساء');
      final String hUp = hourRaw.toUpperCase().replaceAll(' ', '');
      int slot = -1;

      if (hUp == 'H1' || hUp.startsWith('08:') || hUp.startsWith('8:')) {
        slot = isEvening ? 4 : 0;
      } else if (hUp == 'H2' || hUp.startsWith('09:') || hUp.startsWith('9:')) {
        slot = isEvening ? 5 : 1;
      } else if (hUp == 'H3' || hUp.startsWith('10:')) {
        slot = isEvening ? 6 : 2;
      } else if (hUp == 'H4' || hUp.startsWith('11:')) {
        slot = isEvening ? 7 : 3;
      } else if (hUp == 'H5' || hUp.startsWith('14:')) {
        slot = 4;
      } else if (hUp == 'H6' || hUp.startsWith('15:')) {
        slot = 5;
      } else if (hUp == 'H7' || hUp.startsWith('16:')) {
        slot = 6;
      } else if (hUp == 'H8' || hUp.startsWith('17:')) {
        slot = 7;
      }

      if (slot < 0 || slot > 7) continue;

      list.add(TimetableSlotEntry(
        dayKey: dKey,
        slotIndex: slot,
        subject: subject,
        teacher: teacher,
        className: cls,
        room: room.isEmpty ? 'بدون قاعة' : room,
      ));
    }
    return list;
  }

  static Color getSubjectColor(String subject) {
    final s = subject.toUpperCase();
    if (s.contains('عربية') || s.contains('ARAB')) return const Color(0xFF84CC16);
    if (s.contains('MTH') || s.contains('رياضيات')) return const Color(0xFFF87171);
    if (s.contains('PC') || s.contains('فيزياء')) return const Color(0xFF38BDF8);
    if (s.contains('SVT') || s.contains('علوم')) return const Color(0xFF2DD4BF);
    if (s.contains('FR') || s.contains('فرنسية')) return const Color(0xFFFACC15);
    if (s.contains('ANG') || s.contains('إنجليزية')) return const Color(0xFFA855F7);
    if (s.contains('HG') || s.contains('اجتماعيات')) return const Color(0xFFFB7185);
    if (s.contains('إسلامية') || s.contains('ISL')) return const Color(0xFFFDE047);
    if (s.contains('EPS') || s.contains('بدنية')) return const Color(0xFF4ADE80);
    if (s.contains('فلسفة') || s.contains('PHILO')) return const Color(0xFF818CF8);
    if (s.contains('INFO') || s.contains('معلوميات')) return const Color(0xFF22D3EE);
    return const Color(0xFF60A5FA);
  }

  static PdfColor getSubjectPdfColor(String subject) {
    final s = subject.toUpperCase();
    if (s.contains('عربية') || s.contains('ARAB')) return PdfColor.fromHex('#ECFCCB');
    if (s.contains('MTH') || s.contains('رياضيات')) return PdfColor.fromHex('#FEE2E2');
    if (s.contains('PC') || s.contains('فيزياء')) return PdfColor.fromHex('#E0F2FE');
    if (s.contains('SVT') || s.contains('علوم')) return PdfColor.fromHex('#CCFBF1');
    if (s.contains('FR') || s.contains('فرنسية')) return PdfColor.fromHex('#FEF9C3');
    if (s.contains('ANG') || s.contains('إنجليزية')) return PdfColor.fromHex('#F3E8FF');
    if (s.contains('HG') || s.contains('اجتماعيات')) return PdfColor.fromHex('#FCE7F3');
    if (s.contains('إسلامية') || s.contains('ISL')) return PdfColor.fromHex('#FEF3C7');
    if (s.contains('EPS') || s.contains('بدنية')) return PdfColor.fromHex('#DCFCE7');
    if (s.contains('فلسفة') || s.contains('PHILO')) return PdfColor.fromHex('#E0E7FF');
    if (s.contains('INFO') || s.contains('معلوميات')) return PdfColor.fromHex('#CFFAFE');
    return PdfColor.fromHex('#DBEAFE');
  }

  static List<PhoneContactOption> extractStudentPhoneOptions(
      Map<String, dynamic> student,
      ) {
    final String code =
    (student['code'] ?? student['massar'] ?? '').toString().trim();
    final tInfo = globalTuteursDb[code] ?? {};

    final List<dynamic> rawSources = [
      {
        'role': 'الوصي',
        'raw': (tInfo['tuteur_phone'] ?? student['tuteur_phone'] ?? '').toString(),
      },
      {
        'role': 'الأب',
        'raw': (tInfo['father_phone'] ?? student['father_phone'] ?? '').toString(),
      },
      {
        'role': 'الأم',
        'raw': (tInfo['mother_phone'] ?? student['mother_phone'] ?? '').toString(),
      },
    ];

    final List<PhoneContactOption> result = [];
    final Set<String> seenNormalized = {};

    for (final src in rawSources) {
      final String role = src['role']!;
      final List<String> nums = extractPhoneNumbers(src['raw']!);
      for (int i = 0; i < nums.length; i++) {
        final String numStr = nums[i].trim();
        final String norm = numStr.replaceAll(RegExp(r'\D'), '');
        if (norm.isEmpty || seenNormalized.contains(norm)) continue;
        seenNormalized.add(norm);
        final String suffix = nums.length > 1 ? ' (${i + 1})' : '';
        result.add(PhoneContactOption(label: '$role$suffix', phone: numStr));
      }
    }
    return result;
  }

  static String buildSmsScheduleText({
    required String targetTitle,
    required String schoolName,
    required List<TimetableSlotEntry> entries,
    required bool isTeacher,
  }) {
    final StringBuffer sb = StringBuffer();
    sb.writeln(schoolName);
    sb.writeln(isTeacher
        ? 'جدول حصص الأستاذ(ة): $targetTitle'
        : 'استعمال الزمن: $targetTitle');

    for (final dKey in dayKeys) {
      final dayName = dayLabelsAr[dKey]!;
      final daySlots = entries.where((e) => e.dayKey == dKey).toList()
        ..sort((a, b) => a.slotIndex.compareTo(b.slotIndex));

      if (daySlots.isEmpty) {
        sb.writeln('$dayName: لا توجد حصص');
        continue;
      }

      final morning = daySlots.where((s) => s.slotIndex < 4).toList();
      final evening = daySlots.where((s) => s.slotIndex >= 4).toList();

      final List<String> parts = [];
      if (morning.isNotEmpty) {
        final startM = hourRanges[morning.first.slotIndex].split('-')[0];
        final endM = hourRanges[morning.last.slotIndex].split('-')[1];
        final subsM = morning
            .map((s) => isTeacher
            ? '${s.className}(${s.room})'
            : '${s.subject}(${s.room})')
            .join('، ');
        parts.add('ص($startM-$endM): $subsM');
      }
      if (evening.isNotEmpty) {
        final startS = hourRanges[evening.first.slotIndex].split('-')[0];
        final endS = hourRanges[evening.last.slotIndex].split('-')[1];
        final subsS = evening
            .map((s) => isTeacher
            ? '${s.className}(${s.room})'
            : '${s.subject}(${s.room})')
            .join('، ');
        parts.add('م($startS-$endS): $subsS');
      }
      sb.writeln('$dayName: ${parts.join(' | ')}');
    }
    return sb.toString();
  }
}

// ============================================================================
// ==================== 2. صورة طبق الأصل لورقة استعمال الزمن ==================
// ============================================================================

class TimetableReplicaSheet extends StatelessWidget {
  final String targetTitle; // القسم (مثل TCSF-1) أو اسم الأستاذ
  final String headerLabel;
  final String? studentName; // اسم التلميذ إن وجد
  final bool isTeacher;
  final List<TimetableSlotEntry> entries;
  final SchoolHeaderData headerData;

  const TimetableReplicaSheet({
    super.key,
    required this.targetTitle,
    required this.headerLabel,
    this.studentName,
    required this.isTeacher,
    required this.entries,
    required this.headerData,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final String schoolYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String printStamp = DateFormat('HH:mm : dd-MM-yyyy').format(now);

    final String headerLine = [
      if (headerData.academy.isNotEmpty) headerData.academy,
      if (headerData.regionInfo.isNotEmpty) 'مديرية ${headerData.regionInfo}',
      headerData.schoolName,
    ].join(' - ');

    final bool hasMinistry = headerData.ministryLogoBytes != null;
    final bool hasSchool = headerData.schoolLogoBytes != null;
    final bool hasStudent =
        studentName != null && studentName!.trim().isNotEmpty;

    const TextHeightBehavior safeTextHeight = TextHeightBehavior(
      applyHeightToFirstAscent: true,
      applyHeightToLastDescent: true,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontFamily: TimetableFontService.unifiedFontFamily,
          fontFamilyFallback: [
            'Noto Naskh Arabic',
            'Amiri',
            'Traditional Arabic',
            'Tahoma',
            'Arial',
          ],
        ),
        child: Container(
          width: 780,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          color: Colors.white,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. الترويسة المطابقة للتصميم النهائي
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (hasMinistry)
                    SizedBox(
                      height: 68,
                      child: Image.memory(
                        headerData.ministryLogoBytes!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerRight,
                      ),
                    )
                  else
                    Flexible(
                      flex: 3,
                      child: Text(
                        headerLine,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  if (hasStudent) ...[
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'جدول حصص التلميذ(ة) :',
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                          Text(
                            studentName!.trim(),
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          targetTitle,
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            headerLabel,
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                          Text(
                            targetTitle,
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'الموسم الدراسي :',
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          schoolYear,
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (hasSchool)
                    SizedBox(
                      height: 68,
                      child: Image.memory(
                        headerData.schoolLogoBytes!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                ],
              ),
              const Divider(color: Colors.black, thickness: 1.2, height: 10),

              // 2. الجدول الأسبوعي الرئيسي
              Table(
                border: TableBorder.all(color: Colors.black, width: 1.0),
                columnWidths: const {
                  0: FlexColumnWidth(1.12),
                  1: FlexColumnWidth(1.0),
                  2: FlexColumnWidth(1.0),
                  3: FlexColumnWidth(1.0),
                  4: FlexColumnWidth(1.0),
                  5: FlexColumnWidth(1.0),
                  6: FlexColumnWidth(1.0),
                  7: FlexColumnWidth(1.0),
                  8: FlexColumnWidth(1.0),
                },
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFE5E7EB)),
                    children: [
                      Container(
                        height: 28,
                        alignment: Alignment.center,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text('${entries.length} h',
                              style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                      ...TimetableHelper.hourRanges.map((hr) {
                        return Container(
                          height: 28,
                          alignment: Alignment.center,
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(hr,
                                style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold)),
                          ),
                        );
                      }),
                    ],
                  ),
                  ...TimetableHelper.dayKeys.map((dKey) {
                    return TableRow(
                      children: [
                        Container(
                          height: 58,
                          alignment: Alignment.center,
                          color: const Color(0xFFF3F4F6),
                          child: Text(
                            TimetableHelper.dayLabelsAr[dKey]!,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                                color: Colors.black,
                                fontSize: 13,
                                height: 1.3,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        ...List.generate(8, (slotIdx) {
                          final slot = entries
                              .cast<TimetableSlotEntry?>()
                              .firstWhere(
                                (e) =>
                            e!.dayKey == dKey && e.slotIndex == slotIdx,
                            orElse: () => null,
                          );
                          if (slot == null) {
                            return Container(
                              height: 58,
                              color: Colors.white,
                            );
                          }
                          final bg =
                          TimetableHelper.getSubjectColor(slot.subject);
                          final line2 =
                          isTeacher ? slot.className : slot.teacher;
                          return Container(
                            height: 58,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 2),
                            color: bg.withValues(alpha: 0.45),
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding:
                                const EdgeInsets.symmetric(vertical: 2),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      slot.subject,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 12,
                                          height: 1.3,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      line2,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 11,
                                          height: 1.3,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      slot.room,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 11,
                                          height: 1.3,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    );
                  }),
                ],
              ),

              const SizedBox(height: 10),

              // 3. سطر التذييل
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('توقيع وختم الإدارة :',
                      textHeightBehavior: safeTextHeight,
                      style: TextStyle(
                          color: Colors.black,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold)),
                  Text(printStamp,
                      textHeightBehavior: safeTextHeight,
                      style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// =============== 3. مولّد PDF (بنفس خط النسخ الموحّد والترويسة) ==============
// ============================================================================

class TimetablePdfService {
  static dynamic generateHalfA4Pdf({
    required List<dynamic> items,
    bool twoPerPage = false,
  }) async {
    final SchoolHeaderData headerData =
    await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;

    pw.MemoryImage? schoolLogoImg;
    pw.MemoryImage? ministryLogoImg;
    try {
      if (headerData.schoolLogoBytes != null) {
        schoolLogoImg = pw.MemoryImage(headerData.schoolLogoBytes!);
      }
    } catch (_) {}
    try {
      if (headerData.ministryLogoBytes != null) {
        ministryLogoImg = pw.MemoryImage(headerData.ministryLogoBytes!);
      }
    } catch (_) {}

    final fonts =
    await TimetableFontService.getPdfFonts() as Map<String, pw.Font>;
    final pw.Font fontRegular = fonts['regular']!;
    final pw.Font fontBold = fonts['bold']!;

    final now = DateTime.now();
    final String schoolYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String printStamp = DateFormat('HH:mm : dd-MM-yyyy').format(now);

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
    );

    final int step = twoPerPage ? 2 : 1;
    final int totalPages = (items.length / step).ceil();

    for (int p = 0; p < totalPages; p++) {
      final firstItem = Map<String, dynamic>.from(items[p * step] as Map);
      final secondItem = (twoPerPage && (p * step + 1) < items.length)
          ? Map<String, dynamic>.from(items[p * step + 1] as Map)
          : null;

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          build: (pw.Context ctx) {
            return pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Column(
                children: [
                  pw.SizedBox(
                    height: 398,
                    child: _buildHalfSheetBlock(
                      item: firstItem,
                      headerData: headerData,
                      schoolYear: schoolYear,
                      printStamp: printStamp,
                      ministryLogo: ministryLogoImg,
                      schoolLogo: schoolLogoImg,
                    ),
                  ),
                  if (secondItem != null) ...[
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4),
                      child: pw.Divider(
                        borderStyle: pw.BorderStyle.dashed,
                        color: PdfColors.grey600,
                        thickness: 0.8,
                      ),
                    ),
                    pw.SizedBox(
                      height: 398,
                      child: _buildHalfSheetBlock(
                        item: secondItem,
                        headerData: headerData,
                        schoolYear: schoolYear,
                        printStamp: printStamp,
                        ministryLogo: ministryLogoImg,
                        schoolLogo: schoolLogoImg,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  static pw.Widget _buildHalfSheetBlock({
    required Map<String, dynamic> item,
    required SchoolHeaderData headerData,
    required String schoolYear,
    required String printStamp,
    required pw.MemoryImage? ministryLogo,
    required pw.MemoryImage? schoolLogo,
  }) {
    final String targetTitle = (item['title'] ?? '').toString();
    final String headerLabel =
    (item['headerLabel'] ?? 'جدول حصص القسم :').toString();
    final String studentName = (item['studentName'] ?? '').toString().trim();
    final bool hasStudent = studentName.isNotEmpty;
    final bool isTeacher = item['isTeacher'] == true;
    final List<TimetableSlotEntry> entries =
    List<TimetableSlotEntry>.from(item['entries'] as Iterable? ?? []);

    final String headerLine = [
      if (headerData.academy.isNotEmpty) headerData.academy,
      if (headerData.regionInfo.isNotEmpty) 'مديرية ${headerData.regionInfo}',
      headerData.schoolName,
    ].join(' - ');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        // 1. الترويسة المطابقة تماماً للصورة
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (ministryLogo != null)
              pw.Container(
                height: 52,
                child: pw.Image(
                  ministryLogo,
                  fit: pw.BoxFit.contain,
                  alignment: pw.Alignment.centerRight,
                ),
              )
            else
              pw.Expanded(
                flex: 3,
                child: pw.Text(
                  headerLine,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
              ),
            pw.SizedBox(width: 6),
            if (hasStudent) ...[
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      'جدول حصص التلميذ(ة) :',
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                    pw.Text(
                      studentName,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 4),
              pw.Expanded(
                flex: 2,
                child: pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Text(
                    targetTitle,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                ),
              ),
            ] else ...[
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      headerLabel,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                    pw.Text(
                      targetTitle,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            pw.SizedBox(width: 4),
            pw.Expanded(
              flex: 2,
              child: pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    'الموسم الدراسي :',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                  pw.Text(
                    schoolYear,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 6),
            if (schoolLogo != null)
              pw.Container(
                height: 52,
                child: pw.Image(
                  schoolLogo,
                  fit: pw.BoxFit.contain,
                  alignment: pw.Alignment.centerLeft,
                ),
              ),
          ],
        ),
        pw.Divider(color: PdfColors.black, thickness: 1, height: 6),
        pw.SizedBox(height: 2),

        // 2. الجدول الأسبوعي الرئيسي
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.black, width: 0.9),
          columnWidths: const {
            0: pw.FlexColumnWidth(1.0), // 17:00-18:00
            1: pw.FlexColumnWidth(1.0), // 16:00-17:00
            2: pw.FlexColumnWidth(1.0), // 15:00-16:00
            3: pw.FlexColumnWidth(1.0), // 14:00-15:00
            4: pw.FlexColumnWidth(1.0), // 11:00-12:00
            5: pw.FlexColumnWidth(1.0), // 10:00-11:00
            6: pw.FlexColumnWidth(1.0), // 09:00-10:00
            7: pw.FlexColumnWidth(1.0), // 08:00-09:00
            8: pw.FlexColumnWidth(1.12), // عمود الأيام
          },
          children: [
            pw.TableRow(
              decoration: pw.BoxDecoration(color: PdfColor.fromHex('#E5E7EB')),
              children: [
                ...List.generate(8, (revIdx) {
                  final int slotIdx = 7 - revIdx;
                  final String hr = TimetableHelper.hourRanges[slotIdx];
                  return pw.Container(
                    height: 20,
                    alignment: pw.Alignment.center,
                    child: pw.Directionality(
                      textDirection: pw.TextDirection.ltr,
                      child: pw.Text(
                        hr,
                        style: pw.TextStyle(
                          color: PdfColors.black,
                          fontSize: 7.8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }),
                pw.Container(
                  height: 20,
                  alignment: pw.Alignment.center,
                  child: pw.Directionality(
                    textDirection: pw.TextDirection.ltr,
                    child: pw.Text(
                      '${entries.length} h',
                      style: pw.TextStyle(
                        color: PdfColors.black,
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            ...TimetableHelper.dayKeys.map((dKey) {
              return pw.TableRow(
                children: [
                  ...List.generate(8, (revIdx) {
                    final int slotIdx = 7 - revIdx;
                    final slot = entries.cast<TimetableSlotEntry?>().firstWhere(
                          (e) => e!.dayKey == dKey && e.slotIndex == slotIdx,
                      orElse: () => null,
                    );
                    if (slot == null) {
                      return pw.Container(
                        height: 43,
                        color: PdfColors.white,
                      );
                    }
                    final bg = TimetableHelper.getSubjectPdfColor(slot.subject);
                    final line2 = isTeacher ? slot.className : slot.teacher;
                    return pw.Container(
                      height: 43,
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 1.5, vertical: 1),
                      color: bg,
                      alignment: pw.Alignment.center,
                      child: pw.FittedBox(
                        fit: pw.BoxFit.scaleDown,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Column(
                            mainAxisSize: pw.MainAxisSize.min,
                            mainAxisAlignment: pw.MainAxisAlignment.center,
                            children: [
                              pw.Text(
                                slot.subject,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 10.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.Text(
                                line2,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 9.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.Text(
                                slot.room,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 9.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  pw.Container(
                    height: 43,
                    alignment: pw.Alignment.center,
                    color: PdfColor.fromHex('#F3F4F6'),
                    child: pw.Text(
                      TimetableHelper.dayLabelsAr[dKey]!,
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),

        pw.SizedBox(height: 10),

        // 3. سطر التذييل
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'توقيع وختم الإدارة :',
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
            ),
            pw.Text(
              printStamp,
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
            ),
          ],
        ),
        pw.Spacer(),
      ],
    );
  }

  static dynamic saveBytesToFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    String saveDirPath;
    if (!kIsWeb && Platform.isWindows) {
      final userProfile =
          Platform.environment['USERPROFILE'] ?? r'C:\Users\Default';
      saveDirPath = '$userProfile\\Downloads\\التدبير المدرسي\\استعمال_الزمن';
    } else {
      saveDirPath = '${Directory.systemTemp.path}/arjan_timetables';
    }

    final dir = Directory(saveDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final safeName = fileName.replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');
    final filePath = '${dir.path}${Platform.pathSeparator}$safeName';
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return filePath;
  }

  static dynamic exportAndOpenOrShare({
    required BuildContext context,
    required Uint8List pdfBytes,
    required String fileName,
    bool openPrintDialog = false,
  }) async {
    try {
      final safeName = fileName.replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');
      if (kIsWeb) {
        if (openPrintDialog) {
          await Printing.layoutPdf(
            onLayout: (_) async => pdfBytes,
            name: safeName,
          );
        } else {
          await Printing.sharePdf(bytes: pdfBytes, filename: safeName);
        }
        return;
      }

      if (Platform.isAndroid || Platform.isIOS) {
        await Printing.sharePdf(bytes: pdfBytes, filename: safeName);
        return;
      }

      final String filePath =
      await saveBytesToFile(bytes: pdfBytes, fileName: safeName) as String;

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم حفظ الملف في: $filePath'),
            backgroundColor: Colors.green,
          ),
        );
      }

      await OpenFile.open(filePath);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر تصدير PDF: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }
}


// ============================================================================
// ==================== 4. الواجهة الموحدة لبوابة استعمال الزمن ================
// ============================================================================

class TimetablePortalPage extends StatefulWidget {
  const TimetablePortalPage({super.key});

  @override
  State<TimetablePortalPage> createState() => _TimetablePortalPageState();
}

class _TimetablePortalPageState extends State<TimetablePortalPage>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late List<TimetableSlotEntry> _allEntries;
  late List<String> _allClasses;
  late List<String> _allTeachers;
  late List<String> _allRooms;
  final List<dynamic> _staffRecords = [];
  List<dynamic> _generatedTeachersCache = [];

  SchoolHeaderData _headerData = SchoolHeaderData(
    schoolName: 'مؤسسة تعليمية',
    regionInfo: '',
    academy: '',
  );

  // الوضع النشط (0: التلاميذ والأولياء، 1: الأقسام، 2: الأساتذة، 3: القاعات والدعم، 4: الرادار الآن)
  int _activeSectionIndex = 0;

  String _spotDayKey = 'monday';
  int _spotSlotIdx = 0;

  // التلاميذ والأولياء
  String _studentQuery = '';
  String _studentClassFilter = 'الكل';
  Map<String, dynamic>? _selectedStudent;
  String _selectedStudentPhone = '';

  // الأقسام
  String _classQuery = '';
  String _selectedClass = '';
  bool _twoPerPageClass = false;

  // الأساتذة
  String _teacherQuery = '';
  String _selectedTeacher = '';
  String _selectedTeacherPhone = '';
  bool _twoPerPageTeacher = false;

  // القاعات والدعم
  String _roomSubMode = 'match';
  String _freeDayKey = 'monday';
  int _freeSlotIdx = 0;
  String _roomDayMatrixKey = 'monday';
  String _supportTeacher = '';
  String _supportClass = 'ALL';

  // الرادار الآن
  String _radarDayKey = 'monday';
  int _radarSlotIdx = 0;

  bool _isSendingMedia = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);

    _reloadAllTimetableData();
    _initCurrentDayAndSlot();
    _loadHeader();
    _ensureTeachersDataLoaded();
  }

  void _reloadAllTimetableData() {
    _allEntries = TimetableHelper.parseAllRows();

    _allClasses = _allEntries
        .map((e) => e.className)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    _allTeachers = _allEntries
        .map((e) => e.teacher)
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    _allRooms = _allEntries
        .map((e) => e.room)
        .where((r) => r.isNotEmpty && r != 'بدون قاعة')
        .toSet()
        .toList()
      ..sort();

    if (_allClasses.isNotEmpty && !_allClasses.contains(_selectedClass)) {
      _selectedClass = _allClasses.first;
    }
    if (_allTeachers.isNotEmpty && !_allTeachers.contains(_selectedTeacher)) {
      _selectedTeacher = _allTeachers.first;
      _supportTeacher = _allTeachers.first;
    }
    if (_selectedStudent == null && globalStudentsData.isNotEmpty) {
      _selectedStudent =
      Map<String, dynamic>.from(globalStudentsData.first as Map);
    }
  }

  /// تطبيع أرقام الهواتف المغربية (إزالة .0 وتحويل +212/212 وإضافة 0 للأرقام ذات 9 أرقام)
  String _normalizeMoroccanPhone(String raw) {
    String cleaned = raw.trim();
    if (cleaned.isEmpty ||
        cleaned == 'غير متوفر' ||
        cleaned.toLowerCase() == 'null' ||
        cleaned.toLowerCase() == 'nan') {
      return '';
    }
    cleaned = cleaned.replaceAll(RegExp(r'\.0+$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'[\s.()-]'), '');

    final intlMatch =
    RegExp(r'^(?:\+?212|00212)([567]\d{8})$').firstMatch(cleaned);
    if (intlMatch != null) {
      return '0${intlMatch.group(1)}';
    }

    if (RegExp(r'^[567]\d{8}$').hasMatch(cleaned)) {
      return '0$cleaned';
    }

    final standard = extractPhoneNumbers(cleaned);
    if (standard.isNotEmpty) {
      return standard.first;
    }
    return '';
  }

  List<String> _extractAllNormalizedPhones(String raw) {
    if (raw.isEmpty || raw == 'غير متوفر') return [];
    final parts = raw.split(RegExp(r'[/\\|,;،\n]+'));
    final List<String> out = [];
    for (final part in parts) {
      final norm = _normalizeMoroccanPhone(part);
      if (norm.isNotEmpty && !out.contains(norm)) {
        out.add(norm);
      }
    }
    if (out.isEmpty) {
      final single = _normalizeMoroccanPhone(raw);
      if (single.isNotEmpty) out.add(single);
    }
    return out;
  }

  /// دمج جميع مصادر الأطر (الذاكرة، التخزين المحلي، و Firestore) لضمان جلب أرقام الهواتف
  Future<void> _ensureTeachersDataLoaded() async {
    _staffRecords.clear();
    for (final item in globalProfsRows) {
      if (item is Map) {
        _staffRecords.add(Map<String, dynamic>.from(item));
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final Set<String> candidateKeys = {
        'saved_teachers_data',
        'teachers_data',
        'saved_profs_data',
        'profs_data',
        'profs_rows',
        'teachers_rows',
        'staff_data',
        'saved_staff_data',
        'teachers_db',
        'profs_db',
      };

      for (final k in prefs.getKeys()) {
        final lk = k.toLowerCase();
        if (lk.contains('prof') ||
            lk.contains('teacher') ||
            lk.contains('staff') ||
            lk.contains('cadre') ||
            lk.contains('personnel')) {
          candidateKeys.add(k);
        }
      }

      for (final key in candidateKeys) {
        final String? rawJson = prefs.getString(key);
        if (rawJson != null && rawJson.trim().startsWith('[')) {
          try {
            final decoded = jsonDecode(rawJson);
            if (decoded is List) {
              for (final row in decoded) {
                if (row is Map) {
                  _staffRecords.add(Map<String, dynamic>.from(row));
                }
              }
            }
          } catch (_) {}
        }
      }

      final String schoolCode = (prefs.getString('school_code') ?? '').trim();
      if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .get();
        if (doc.exists && doc.data() != null) {
          final data = doc.data()!;
          const cloudKeys = [
            'teachers_db',
            'profs_db',
            'staff_db',
            'teachers_data',
            'profs_data',
            'teachers',
            'profs',
          ];
          for (final ck in cloudKeys) {
            if (data[ck] is List) {
              for (final row in (data[ck] as List)) {
                if (row is Map) {
                  _staffRecords.add(Map<String, dynamic>.from(row));
                }
              }
            }
          }
        }
      }

      if (_staffRecords.isNotEmpty && globalProfsRows.isEmpty) {
        globalProfsRows = List<dynamic>.from(_staffRecords);
      }

      _generatedTeachersCache =
          generateTeachersPortalData(globalTimetableRows, _staffRecords);
    } catch (_) {}

    if (mounted) {
      setState(() {
        final tPhones = _getTeacherPhoneOptions(_selectedTeacher);
        if (tPhones.isNotEmpty) {
          _selectedTeacherPhone = tPhones.first.phone;
        }
      });
    }
  }

  void _initCurrentDayAndSlot() {
    final now = DateTime.now();
    const mapWd = {
      DateTime.monday: 'monday',
      DateTime.tuesday: 'tuesday',
      DateTime.wednesday: 'wednesday',
      DateTime.thursday: 'thursday',
      DateTime.friday: 'friday',
      DateTime.saturday: 'saturday',
    };
    final d = mapWd[now.weekday] ?? 'monday';
    _radarDayKey = d;
    _freeDayKey = d;
    _spotDayKey = d;
    _roomDayMatrixKey = d;

    final h = now.hour;
    int s = 0;
    if (h == 8) {
      s = 0;
    } else if (h == 9) {
      s = 1;
    } else if (h == 10) {
      s = 2;
    } else if (h == 11) {
      s = 3;
    } else if (h == 14) {
      s = 4;
    } else if (h == 15) {
      s = 5;
    } else if (h == 16) {
      s = 6;
    } else if (h >= 17) {
      s = 7;
    }

    _radarSlotIdx = s;
    _freeSlotIdx = s;
    _spotSlotIdx = s;
  }

  Future<void> _loadHeader() async {
    final SchoolHeaderData data =
    await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;
    if (mounted) {
      setState(() {
        _headerData = data;
      });
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  String _formatPhoneForWa(String rawPhone) {
    final norm = _normalizeMoroccanPhone(rawPhone);
    String clean =
    norm.isNotEmpty ? norm : rawPhone.replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('0')) {
      clean = '212${clean.substring(1)}';
    }
    return clean;
  }

  Future<void> _launchWhatsApp(String rawPhone, String message) async {
    final clean = _formatPhoneForWa(rawPhone);
    if (clean.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('⚠️ رقم الهاتف غير متوفر أو غير صالح'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }
    final uri =
    Uri.parse('https://wa.me/$clean?text=${Uri.encodeComponent(message)}');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  Future<void> _launchSms(String rawPhone, String message) async {
    final norm = _normalizeMoroccanPhone(rawPhone);
    final String clean =
    norm.isNotEmpty ? norm : rawPhone.replaceAll(RegExp(r'\D'), '');
    if (clean.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('⚠️ رقم الهاتف غير متوفر لإرسال SMS'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }
    final uri = Uri(
      scheme: 'sms',
      path: clean,
      queryParameters: {'body': message},
    );
    try {
      await launchUrl(uri);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر فتح تطبيق الرسائل SMS: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  /// مشاركة استعمال الزمن كملف PDF مباشرة عبر قائمة المشاركة على الهاتف، أو حفظه وفتحه على الحاسوب
  Future<void> _shareTimetablePdfFile({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSendingMedia = true);
    try {
      final Uint8List pdfBytes = await TimetablePdfService.generateHalfA4Pdf(
        items: [
          {
            'title': targetTitle,
            'headerLabel': headerLabel,
            if (studentName != null) 'studentName': studentName,
            'isTeacher': isTeacher,
            'entries': entries,
          }
        ],
      ) as Uint8List;

      final String displayTitle =
      (studentName != null && studentName.isNotEmpty)
          ? '$studentName - $targetTitle'
          : targetTitle;
      final String fileName = 'استعمال_الزمن_$displayTitle.pdf'
          .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

      if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
        await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
      } else {
        final String savedPath = await TimetablePdfService.saveBytesToFile(
          bytes: pdfBytes,
          fileName: fileName,
        ) as String;
        if (Platform.isWindows) {
          await Process.run('explorer.exe', ['/select,', savedPath]);
        } else {
          await OpenFile.open(savedPath);
        }
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
            content: Text('❌ تعذر مشاركة PDF: $e'),
            backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSendingMedia = false);
    }
  }

  /// أزرار موحدة ونظيفة على الهاتف والحاسوب بدون تكرار رقم الهاتف
  Widget _buildCleanActionButtons({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
    required String selectedPhone,
    required List<PhoneContactOption> phoneOptions,
    required String recipientLabel,
  }) {
    final String displayTitle =
    (studentName != null && studentName.isNotEmpty)
        ? '$studentName - $targetTitle'
        : targetTitle;
    final String scheduleText = TimetableHelper.buildSmsScheduleText(
      targetTitle: displayTitle,
      schoolName: _headerData.schoolName,
      entries: entries,
      isTeacher: isTeacher,
    );

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: _isSendingMedia
              ? null
              : () => _shareTimetablePdfFile(
            targetTitle: targetTitle,
            headerLabel: headerLabel,
            studentName: studentName,
            isTeacher: isTeacher,
            entries: entries,
          ),
          icon: const Icon(Icons.picture_as_pdf, size: 16, color: Colors.white),
          label: const Text('مشاركة PDF',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF7C3AED),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        if (selectedPhone.isNotEmpty) ...[
          ElevatedButton.icon(
            onPressed: () => _launchWhatsApp(selectedPhone, scheduleText),
            icon: const Icon(Icons.chat, size: 16, color: Colors.white),
            label: const Text('واتساب نصي',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => _launchSms(selectedPhone, scheduleText),
            icon: const Icon(Icons.sms, size: 16, color: Colors.white),
            label: const Text('رسالة SMS',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
        ElevatedButton.icon(
          onPressed: () => _openReplicaShareDialog(
            targetTitle: targetTitle,
            headerLabel: headerLabel,
            studentName: studentName,
            isTeacher: isTeacher,
            entries: entries,
            phoneOptions: phoneOptions,
            initialSelectedPhone: selectedPhone,
            recipientLabel: recipientLabel,
          ),
          icon: const Icon(Icons.print, size: 16, color: Colors.white),
          label: const Text('معاينة / طباعة',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF374151),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ],
    );
  }

  /// توحيد الحروف العربية لمطابقة أسماء FET مع ملف الأطر
  String _normalizeArabicName(String input) {
    return input
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(
        RegExp(
            r'^(ذ\.|ذ/|الأستاذة|الاستاذة|الأستاذ|الاستاذ|Prof\.?|Mr\.?|Mme\.?)\s*',
            caseSensitive: false),
        '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  String _extractNameFromProfMap(Map<String, dynamic> p) {
    const nameKeys = [
      'اسم الاستاذ',
      'اسم الأستاذ',
      'الأستاذ',
      'الاستاذ',
      'الاسم الكامل',
      'الإسم الكامل',
      'الاسم والنسب',
      'الإسم والنسب',
      'النسب والاسم',
      'name',
      'full_name',
      'fullName',
      'teacher',
      'prof',
      'nom',
      'nom_complet',
    ];
    for (final k in nameKeys) {
      final val = (p[k] ?? '').toString().trim();
      if (val.isNotEmpty && val != 'null') return val;
    }
    final lastName = (p['النسب'] ?? p['nom'] ?? '').toString().trim();
    final firstName =
    (p['الاسم'] ?? p['الإسم'] ?? p['prenom'] ?? '').toString().trim();
    if (lastName.isNotEmpty || firstName.isNotEmpty) {
      return '$lastName $firstName'.trim();
    }
    return '';
  }

  List<String> _extractPhonesFromProfMap(Map<String, dynamic> p) {
    final List<String> found = [];
    const phoneKeys = [
      'رقم الهاتف',
      'الهاتف',
      'هاتف الأستاذ',
      'هاتف الاستاذ',
      'رقم هاتف الأستاذ',
      'هاتف',
      'الهاتف النقال',
      'النقال',
      'رقم الجوال',
      'phone',
      'phone1',
      'phone2',
      'phone_number',
      'tel',
      'telephone',
      'mobile',
      'gsm',
      'whatsapp',
    ];

    for (final k in phoneKeys) {
      if (p.containsKey(k)) {
        found.addAll(_extractAllNormalizedPhones((p[k] ?? '').toString()));
      }
    }

    if (found.isEmpty) {
      for (final entry in p.entries) {
        final lk = entry.key.toLowerCase();
        if (lk.contains('هاتف') ||
            lk.contains('phone') ||
            lk.contains('tel') ||
            lk.contains('gsm') ||
            lk.contains('mobile')) {
          found.addAll(
              _extractAllNormalizedPhones((entry.value ?? '').toString()));
        }
      }
    }

    if (found.isEmpty) {
      for (final val in p.values) {
        final norm = _normalizeMoroccanPhone((val ?? '').toString());
        if (norm.isNotEmpty && !found.contains(norm)) {
          found.add(norm);
        }
      }
    }

    return found.toSet().toList();
  }

  bool _isTeacherNameMatch(String targetNorm, String candidateNorm) {
    if (targetNorm.isEmpty || candidateNorm.isEmpty) return false;
    if (targetNorm == candidateNorm) return true;

    final targetCompact = targetNorm.replaceAll(' ', '');
    final candCompact = candidateNorm.replaceAll(' ', '');
    if (targetCompact == candCompact) return true;

    if (targetNorm.length >= 4 &&
        candidateNorm.length >= 4 &&
        (targetNorm.contains(candidateNorm) ||
            candidateNorm.contains(targetNorm))) {
      return true;
    }

    final targetTokens =
    targetNorm.split(' ').where((t) => t.length >= 2).toList();
    final candTokens =
    candidateNorm.split(' ').where((t) => t.length >= 2).toList();

    if (targetTokens.isEmpty || candTokens.isEmpty) return false;

    if (targetTokens.length == 1 && candTokens.contains(targetTokens.first)) {
      return true;
    }
    if (candTokens.length == 1 && targetTokens.contains(candTokens.first)) {
      return true;
    }

    if (targetTokens.every((t) => candTokens.contains(t)) ||
        candTokens.every((t) => targetTokens.contains(t))) {
      return true;
    }
    return false;
  }

  List<PhoneContactOption> _getTeacherPhoneOptions(String teacherName) {
    final List<PhoneContactOption> options = [];
    final Set<String> seen = {};
    final String targetNorm = _normalizeArabicName(teacherName);

    final Iterable<dynamic> allSources = [
      ..._staffRecords,
      ...globalProfsRows,
      ..._generatedTeachersCache,
    ];

    for (int pass = 0; pass < 2; pass++) {
      for (final p in allSources) {
        if (p is Map) {
          final mapP = Map<String, dynamic>.from(p);
          final rawName = _extractNameFromProfMap(mapP);
          final candNorm = _normalizeArabicName(rawName);
          final bool matched = pass == 0
              ? (candNorm == targetNorm)
              : _isTeacherNameMatch(targetNorm, candNorm);

          if (matched) {
            final nums = _extractPhonesFromProfMap(mapP);
            for (final numStr in nums) {
              if (numStr.isNotEmpty && !seen.contains(numStr)) {
                seen.add(numStr);
                options.add(PhoneContactOption(
                  label: options.isEmpty
                      ? 'الأستاذ(ة)'
                      : 'الأستاذ(ة) (${options.length + 1})',
                  phone: numStr,
                ));
              }
            }
          }
        }
      }
      if (options.isNotEmpty) break;
    }
    return options;
  }

  String _getTeacherSubjectFromFile(
      String teacherName, List<TimetableSlotEntry> teacherEntries) {
    final String targetNorm = _normalizeArabicName(teacherName);
    final Iterable<dynamic> allSources = [
      ..._staffRecords,
      ...globalProfsRows,
      ..._generatedTeachersCache,
    ];

    for (final p in allSources) {
      if (p is Map) {
        final mapP = Map<String, dynamic>.from(p);
        final candNorm = _normalizeArabicName(_extractNameFromProfMap(mapP));
        if (_isTeacherNameMatch(targetNorm, candNorm)) {
          final subj = (mapP['المادة المدرّسة'] ??
              mapP['المادة المدرسة'] ??
              mapP['المادة'] ??
              mapP['التخصص'] ??
              mapP['subject'] ??
              mapP['matiere'] ??
              '')
              .toString()
              .trim();
          if (subj.isNotEmpty && subj != 'غير محدد' && subj != 'null') {
            return subj;
          }
        }
      }
    }
    if (teacherEntries.isNotEmpty) {
      return teacherEntries.map((e) => e.subject).toSet().join(' / ');
    }
    return '—';
  }

  /// نافذة معاينة «صورة طبق الأصل» مع خيارات الإرسال كصورة PNG أو كملف PDF أو SMS
  Future<void> _openReplicaShareDialog({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
    List<PhoneContactOption> phoneOptions = const [],
    String? initialSelectedPhone,
    String? recipientLabel,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    await _loadHeader();
    if (!mounted) return;
    final GlobalKey boundaryKey = GlobalKey();
    bool isExporting = false;
    String chosenPhone = initialSelectedPhone ??
        (phoneOptions.isNotEmpty ? phoneOptions.first.phone : '');

    final String displayTitle = (studentName != null && studentName.isNotEmpty)
        ? '$studentName - $targetTitle'
        : targetTitle;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> captureAndSendImage({required bool openWa}) async {
              setDialogState(() => isExporting = true);
              try {
                final renderObj =
                boundaryKey.currentContext?.findRenderObject();
                if (renderObj is! RenderRepaintBoundary) {
                  throw 'تعذر التقاط صورة الجدول';
                }
                final image = await renderObj.toImage(pixelRatio: 2.5);
                final byteData =
                await image.toByteData(format: ui.ImageByteFormat.png);
                if (byteData == null) {
                  throw 'تعذر تحويل الصورة إلى PNG';
                }
                final pngBytes = byteData.buffer.asUint8List();
                final fileName = 'استعمال_الزمن_$displayTitle.png'
                    .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

                if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
                  await Printing.sharePdf(bytes: pngBytes, filename: fileName);
                } else {
                  final String savedPath =
                  await TimetablePdfService.saveBytesToFile(
                    bytes: pngBytes,
                    fileName: fileName,
                  ) as String;
                  if (Platform.isWindows) {
                    await Process.run('explorer.exe', ['/select,', savedPath]);
                  } else {
                    await OpenFile.open(savedPath);
                  }
                }

                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      (!kIsWeb && Platform.isWindows)
                          ? '✅ تم حفظ الصورة وتحديدها في المجلد، اسحبها الآن إلى محادثة واتساب!'
                          : '✅ تم تجهيز صورة استعمال الزمن: $fileName',
                    ),
                    backgroundColor: Colors.green,
                    duration: const Duration(seconds: 5),
                  ),
                );

                if (openWa &&
                    chosenPhone.isNotEmpty &&
                    _normalizeMoroccanPhone(chosenPhone).isNotEmpty) {
                  await _launchWhatsApp(
                    chosenPhone,
                    'السلام عليكم، مرفق طيه صورة استعمال الزمن الخاص بـ $displayTitle (${_headerData.schoolName}).',
                  );
                }
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                      content: Text('❌ خطأ أثناء تجهيز الصورة: $e'),
                      backgroundColor: Colors.red),
                );
              } finally {
                if (dialogCtx.mounted) {
                  setDialogState(() => isExporting = false);
                }
              }
            }

            Future<void> exportAndSendPdf({required bool openWa}) async {
              setDialogState(() => isExporting = true);
              try {
                final Uint8List pdfBytes =
                await TimetablePdfService.generateHalfA4Pdf(
                  items: [
                    {
                      'title': targetTitle,
                      'headerLabel': headerLabel,
                      if (studentName != null) 'studentName': studentName,
                      'isTeacher': isTeacher,
                      'entries': entries,
                    }
                  ],
                ) as Uint8List;

                final fileName = 'استعمال_الزمن_$displayTitle.pdf'
                    .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

                if (!openWa) {
                  if (!dialogCtx.mounted) return;
                  await TimetablePdfService.exportAndOpenOrShare(
                    context: dialogCtx,
                    pdfBytes: pdfBytes,
                    fileName: fileName,
                    openPrintDialog: true,
                  );
                  return;
                }

                if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
                  await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
                } else {
                  final String savedPath =
                  await TimetablePdfService.saveBytesToFile(
                    bytes: pdfBytes,
                    fileName: fileName,
                  ) as String;
                  if (Platform.isWindows) {
                    await Process.run('explorer.exe', ['/select,', savedPath]);
                  } else {
                    await OpenFile.open(savedPath);
                  }
                }

                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      (!kIsWeb && Platform.isWindows)
                          ? '✅ تم حفظ ملف PDF وتحديده في المجلد، اسحبه الآن إلى محادثة واتساب!'
                          : '✅ تم تجهيز ملف PDF: $fileName',
                    ),
                    backgroundColor: Colors.green,
                    duration: const Duration(seconds: 5),
                  ),
                );

                if (chosenPhone.isNotEmpty &&
                    _normalizeMoroccanPhone(chosenPhone).isNotEmpty) {
                  await _launchWhatsApp(
                    chosenPhone,
                    'السلام عليكم، مرفق طيه ملف PDF الخاص باستعمال الزمن لـ $displayTitle (${_headerData.schoolName}).',
                  );
                }
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                      content: Text('❌ خطأ أثناء تجهيز PDF: $e'),
                      backgroundColor: Colors.red),
                );
              } finally {
                if (dialogCtx.mounted) {
                  setDialogState(() => isExporting = false);
                }
              }
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF1F2937),
                title: Row(
                  children: [
                    const Icon(Icons.image, color: Color(0xFFFDE047)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'نسخة طبق الأصل — $displayTitle',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 820,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (recipientLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'المستلم: $recipientLabel',
                              style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5),
                            ),
                          ),
                        if (phoneOptions.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF34D399)
                                      .withValues(alpha: 0.5)),
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  phoneOptions.length > 1
                                      ? '📱 اختر الرقم المراد الإرسال إليه:'
                                      : '📱 رقم الإرسال:',
                                  style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                                ...phoneOptions.map((opt) {
                                  final bool isSelected =
                                      chosenPhone == opt.phone;
                                  return ChoiceChip(
                                    label: Text(
                                      '${opt.label}: ${opt.phone}',
                                      style: TextStyle(
                                        color: isSelected
                                            ? Colors.black
                                            : Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                    selected: isSelected,
                                    selectedColor: const Color(0xFF34D399),
                                    backgroundColor: const Color(0xFF1F2937),
                                    onSelected: (_) {
                                      setDialogState(() {
                                        chosenPhone = opt.phone;
                                      });
                                    },
                                  );
                                }),
                              ],
                            ),
                          ),
                        ],
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: RepaintBoundary(
                            key: boundaryKey,
                            child: TimetableReplicaSheet(
                              targetTitle: targetTitle,
                              headerLabel: headerLabel,
                              studentName: studentName,
                              isTeacher: isTeacher,
                              entries: entries,
                              headerData: _headerData,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  if (isExporting)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed: isExporting
                        ? null
                        : () => captureAndSendImage(openWa: true),
                    icon: const Icon(Icons.image, size: 16, color: Colors.white),
                    label: Text(
                      chosenPhone.isNotEmpty
                          ? 'إرسال الصورة PNG واتساب ($chosenPhone)'
                          : 'تحميل صورة الجدول PNG',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A)),
                  ),
                  ElevatedButton.icon(
                    onPressed: isExporting
                        ? null
                        : () =>
                        exportAndSendPdf(openWa: chosenPhone.isNotEmpty),
                    icon: const Icon(Icons.picture_as_pdf,
                        size: 16, color: Colors.white),
                    label: Text(
                      chosenPhone.isNotEmpty
                          ? 'إرسال PDF واتساب ($chosenPhone)'
                          : 'طبع / تحميل PDF',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED)),
                  ),
                  if (chosenPhone.isNotEmpty &&
                      _normalizeMoroccanPhone(chosenPhone).isNotEmpty)
                    ElevatedButton.icon(
                      onPressed: isExporting
                          ? null
                          : () {
                        final smsText =
                        TimetableHelper.buildSmsScheduleText(
                          targetTitle: displayTitle,
                          schoolName: _headerData.schoolName,
                          entries: entries,
                          isTeacher: isTeacher,
                        );
                        _launchSms(chosenPhone, smsText);
                      },
                      icon:
                      const Icon(Icons.sms, size: 16, color: Colors.white),
                      label: Text(
                        'SMS ($chosenPhone)',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7)),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// شبكة عرض استعمال الزمن المتجاوبة بعرض الشاشة الكامل مع توهج قوي ولفت انتباه للحصة الحالية
  Widget _buildTimetableGrid({
    required List<TimetableSlotEntry> entries,
    required bool isTeacher,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isWide = constraints.maxWidth >= 780;
        final double dayColWidth = isWide ? 78 : 64;
        final double availableForCells = constraints.maxWidth - dayColWidth - 4;
        final double cellWidth =
        isWide ? (availableForCells / 8).clamp(96.0, 160.0) : 90.0;

        return AnimatedBuilder(
          animation: _pulseController,
          builder: (context, _) {
            final double glowVal = _pulseController.value;

            final Widget tableContent = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // صف الساعات
                Row(
                  children: [
                    Container(
                      width: dayColWidth,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF312E81),
                        border: Border.all(color: Colors.white24, width: 0.5),
                        borderRadius: const BorderRadius.only(
                            topRight: Radius.circular(8)),
                      ),
                      child: Text(
                        '${entries.length} h',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                    ),
                    ...List.generate(8, (idx) {
                      final bool isSpotCol = idx == _spotSlotIdx;
                      return Container(
                        width: cellWidth,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: isSpotCol
                              ? const LinearGradient(
                            colors: [
                              Color(0xFFD97706),
                              Color(0xFFB45309)
                            ],
                          )
                              : null,
                          color: isSpotCol ? null : const Color(0xFF4338CA),
                          border: Border.all(
                            color: isSpotCol
                                ? const Color(0xFFFDE047)
                                : Colors.white24,
                            width: isSpotCol ? 1.5 : 0.5,
                          ),
                        ),
                        child: Text(
                          TimetableHelper.hourRanges[idx],
                          style: TextStyle(
                            color: isSpotCol
                                ? const Color(0xFFFEF08A)
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 10.5,
                          ),
                        ),
                      );
                    }),
                  ],
                ),

                // صفوف الأيام
                ...TimetableHelper.dayKeys.map((dKey) {
                  final bool isSpotRow = dKey == _spotDayKey;
                  return Row(
                    children: [
                      Container(
                        width: dayColWidth,
                        height: 68,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: isSpotRow
                              ? const LinearGradient(
                            colors: [
                              Color(0xFFD97706),
                              Color(0xFFB45309)
                            ],
                          )
                              : null,
                          color: isSpotRow ? null : const Color(0xFF3730A3),
                          border: Border.all(
                            color: isSpotRow
                                ? const Color(0xFFFDE047)
                                : Colors.white24,
                            width: isSpotRow ? 1.5 : 0.5,
                          ),
                        ),
                        child: Text(
                          TimetableHelper.dayLabelsAr[dKey]!,
                          style: TextStyle(
                            color: isSpotRow
                                ? const Color(0xFFFEF08A)
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      ...List.generate(8, (slotIdx) {
                        final bool isSpotlight =
                        (dKey == _spotDayKey && slotIdx == _spotSlotIdx);

                        TimetableSlotEntry? slot;
                        for (final e in entries) {
                          if (e.dayKey == dKey && e.slotIndex == slotIdx) {
                            slot = e;
                            break;
                          }
                        }

                        // الخانة الفارغة
                        if (slot == null) {
                          return Transform.scale(
                            scale: isSpotlight ? (1.0 + 0.03 * glowVal) : 1.0,
                            child: Container(
                              width: cellWidth,
                              height: 68,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: isSpotlight
                                    ? LinearGradient(
                                  colors: [
                                    Color.lerp(
                                        const Color(0xFF78350F),
                                        const Color(0xFFB45309),
                                        glowVal)!,
                                    const Color(0xFF451A03),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                                    : null,
                                color: isSpotlight
                                    ? null
                                    : const Color(0xFF111827)
                                    .withValues(alpha: 0.7),
                                boxShadow: isSpotlight
                                    ? [
                                  BoxShadow(
                                    color: const Color(0xFFFACC15)
                                        .withValues(
                                        alpha: 0.45 + 0.45 * glowVal),
                                    blurRadius: 10 + 12 * glowVal,
                                    spreadRadius: 1 + 2.5 * glowVal,
                                  ),
                                ]
                                    : null,
                                border: Border.all(
                                  color: isSpotlight
                                      ? Color.lerp(const Color(0xFFFDE047),
                                      Colors.white, glowVal)!
                                      : Colors.white12,
                                  width:
                                  isSpotlight ? (2.8 + 1.0 * glowVal) : 0.5,
                                ),
                              ),
                              child: null,
                            ),
                          );
                        }

                        // الخانة الممتلئة بالحصة
                        final bg =
                        TimetableHelper.getSubjectColor(slot.subject);
                        return Transform.scale(
                          scale: isSpotlight ? (1.0 + 0.035 * glowVal) : 1.0,
                          child: Container(
                            width: cellWidth,
                            height: 68,
                            decoration: BoxDecoration(
                              gradient: isSpotlight
                                  ? LinearGradient(
                                colors: [
                                  Color.lerp(
                                      const Color(0xFF92400E),
                                      const Color(0xFFD97706),
                                      glowVal)!,
                                  Color.lerp(
                                      const Color(0xFF451A03),
                                      const Color(0xFF78350F),
                                      glowVal)!,
                                ],
                                begin: Alignment.topRight,
                                end: Alignment.bottomLeft,
                              )
                                  : null,
                              color: isSpotlight
                                  ? null
                                  : bg.withValues(alpha: 0.25),
                              boxShadow: isSpotlight
                                  ? [
                                BoxShadow(
                                  color: const Color(0xFFFACC15)
                                      .withValues(
                                      alpha: 0.55 + 0.45 * glowVal),
                                  blurRadius: 12 + 14 * glowVal,
                                  spreadRadius: 1.5 + 3.0 * glowVal,
                                ),
                                BoxShadow(
                                  color: const Color(0xFFFB923C)
                                      .withValues(alpha: 0.4 * glowVal),
                                  blurRadius: 24,
                                  spreadRadius: 2,
                                ),
                              ]
                                  : null,
                              border: Border.all(
                                color: isSpotlight
                                    ? Color.lerp(const Color(0xFFFDE047),
                                    Colors.white, glowVal)!
                                    : bg.withValues(alpha: 0.85),
                                width:
                                isSpotlight ? (3.0 + 1.2 * glowVal) : 1.0,
                              ),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(
                                      top: 2, bottom: 2, left: 4, right: 4),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisAlignment:
                                      MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          slot.subject,
                                          maxLines: 1,
                                          style: TextStyle(
                                              color: isSpotlight
                                                  ? Colors.white
                                                  : const Color(0xFFFDE047),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11.5),
                                        ),
                                        Text(
                                          isTeacher
                                              ? slot.className
                                              : slot.teacher,
                                          maxLines: 1,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 10),
                                        ),
                                        const SizedBox(height: 1),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: isSpotlight
                                                ? Colors.black87
                                                : Colors.black54,
                                            borderRadius:
                                            BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            slot.room,
                                            maxLines: 1,
                                            style: const TextStyle(
                                                color: Color(0xFF7DD3FC),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 9.5),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                }),
              ],
            );

            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: tableContent,
            );
          },
        );
      },
    );
  }

  // ============================================================================
  // =============== الواجهة الموحدة لبوابة استعمال الزمن ======================
  // ============================================================================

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
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => Directionality(
                        textDirection: TextDirection.rtl,
                        child: AlertDialog(
                          backgroundColor: const Color(0xFF1F2937),
                          title: const Text('دليل بوابة استعمال الزمن',
                              style: TextStyle(color: Color(0xFF38BDF8))),
                          content: const Text(
                            'يمكنك عرض ومشاركة استعمال الزمن كملف (PDF) أو إرساله نصياً عبر واتساب و SMS لأولياء الأمور والأساتذة، بالإضافة إلى البحث عن القاعات الشاغرة وتوافق حصص الدعم.',
                            style:
                            TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('إغلاق'))
                          ],
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.menu_book,
                      size: 14, color: Colors.white),
                  label: const Text('الدليل',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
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
                      border:
                      Border.all(color: const Color(0xFF3B82F6), width: 1),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('ARJAN',
                                style: TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                            SizedBox(width: 3),
                            Icon(Icons.phone_in_talk,
                                size: 10, color: Color(0xFF34D399)),
                          ],
                        ),
                        SizedBox(height: 1),
                        Text('0706438755',
                            style: TextStyle(
                                color: Colors.white70,
                                fontSize: 9,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final path =
                    await WeeklyAbsenceBridgeService.buildSafeOutputPath(
                        'استعمال_الزمن');
                    if (!kIsWeb) {
                      final dir = Directory(path);
                      if (!await dir.exists()) {
                        await dir.create(recursive: true);
                      }
                    }
                    await OpenFile.open(path);
                  },
                  icon: const Icon(Icons.folder_shared,
                      size: 14, color: Colors.white),
                  label: const Text('مجلد الجداول',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            ],
          ),
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  // 1. الترويسة الزرقاء الموحدة
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
                            onPressed: () {
                              if (Navigator.canPop(context)) {
                                Navigator.pop(context);
                              } else {
                                Navigator.pushReplacement(
                                  context,
                                  MaterialPageRoute(
                                      builder: (context) =>
                                      const DashboardPage()),
                                );
                              }
                            },
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('بوابة استعمال الزمن',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white)),
                            const SizedBox(height: 3),
                            Text(
                              _headerData.regionInfo.isNotEmpty
                                  ? '${_headerData.schoolName}\n${_headerData.regionInfo}'
                                  : _headerData.schoolName,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFE0E7FF),
                                  height: 1.15),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            icon:
                            const Icon(Icons.refresh, color: Colors.white),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              _reloadAllTimetableData();
                              await _loadHeader();
                              await _ensureTeachersDataLoaded();
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      '🔄 تم تحديث بيانات استعمال الزمن وأرقام الأساتذة'),
                                  backgroundColor: Colors.blue,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2. أزرار التبديل بين الأقسام
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildModeButton(
                          0, 'التلاميذ والأولياء', Icons.family_restroom),
                      _buildModeButton(1, 'الأقسام', Icons.groups),
                      _buildModeButton(2, 'الأساتذة', Icons.school),
                      _buildModeButton(3, 'القاعات والدعم', Icons.meeting_room),
                      _buildModeButton(4, 'الرادار الآن', Icons.radar),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 3. محتوى البوابة
                  Expanded(
                    child: _buildActiveSectionBody(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeButton(int index, String label, IconData icon) {
    final bool isActive = _activeSectionIndex == index;
    return ElevatedButton.icon(
      onPressed: () => setState(() => _activeSectionIndex = index),
      icon: Icon(icon, size: 15, color: Colors.white),
      label: Text(
        label,
        style: const TextStyle(
            color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor:
        isActive ? const Color(0xFF15803D) : const Color(0xFF374151),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _buildActiveSectionBody() {
    switch (_activeSectionIndex) {
      case 0:
        return _buildStudentsSplitSection();
      case 1:
        return _buildClassesSplitSection();
      case 2:
        return _buildTeachersSplitSection();
      case 3:
        return _buildRoomsAndSupportSection();
      case 4:
      default:
        return _buildRadarNowSection();
    }
  }

  // ==================== 0. التلاميذ والأولياء (متجاوب للهاتف والحاسوب) ====================
  Widget _buildStudentsSplitSection() {
    final List<dynamic> allStudents = globalStudentsData
        .whereType()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final allClasses = allStudents
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
    ..sort();

    final String activeClassFilter =
    (_studentClassFilter == 'الكل' || allClasses.contains(_studentClassFilter))
    ? _studentClassFilter
        : 'الكل';

    final filteredStudents = allStudents.where((st) {
    final cls = (st['class'] ?? '').toString().trim();
    final name = (st['full_name'] ?? st['name'] ?? '').toString().trim();
    final code = (st['code'] ?? st['massar'] ?? '').toString().trim();
    if (activeClassFilter != 'الكل' && cls != activeClassFilter) {
    return false;
    }
    if (_studentQuery.trim().isNotEmpty) {
    final q = _studentQuery.trim().toLowerCase();
    if (!name.toLowerCase().contains(q) &&
    !code.toLowerCase().contains(q) &&
    !cls.toLowerCase().contains(q)) {
    return false;
    }
    }
    return true;
    }).toList();

    Map<String, dynamic>? activeStudent = _selectedStudent;
    if (filteredStudents.isNotEmpty) {
    final currentKey = activeStudent != null
    ? '${activeStudent['code'] ?? activeStudent['massar']}_${activeStudent['full_name'] ?? activeStudent['name']}'
        : '';
    final existsInFiltered = filteredStudents.any((s) =>
    '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
    currentKey);
    if (!existsInFiltered) {
    activeStudent = filteredStudents.first;
    }
    } else if (_studentQuery.trim().isNotEmpty || activeClassFilter != 'الكل') {
    activeStudent = null;
    }

    final String activeKey = activeStudent != null
    ? '${activeStudent['code'] ?? activeStudent['massar']}_${activeStudent['full_name'] ?? activeStudent['name']}'
        : '';

    final String stName = activeStudent != null
    ? (activeStudent['full_name'] ?? activeStudent['name'] ?? '').toString()
        : '';
    final String stClass = activeStudent != null
    ? (activeStudent['class'] ?? '').toString().trim()
        : '';
    final String stCode = activeStudent != null
    ? (activeStudent['code'] ?? activeStudent['massar'] ?? '')
        .toString()
        .trim()
        : '';

    final List<PhoneContactOption> phoneOptions = activeStudent != null
    ? TimetableHelper.extractStudentPhoneOptions(activeStudent)
        : [];
    if (phoneOptions.isNotEmpty &&
    !phoneOptions.any((p) => p.phone == _selectedStudentPhone)) {
    _selectedStudentPhone = phoneOptions.first.phone;
    } else if (phoneOptions.isEmpty) {
    _selectedStudentPhone = '';
    }

    final classEntries =
    _allEntries.where((e) => e.className == stClass).toList();

    return Column(
    children: [
    // شريط البحث والقوائم المنسدلة (متجاوب للهاتف والحاسوب)
    LayoutBuilder(
    builder: (context, constraints) {
    final bool isMobile = constraints.maxWidth < 680;
    final searchField = TextField(
    onChanged: (val) {
    setState(() {
    _studentQuery = val;
    if (val.trim().isNotEmpty) {
    final q = val.trim().toLowerCase();
    for (final st in allStudents) {
    final cls = (st['class'] ?? '').toString().trim();
    if (activeClassFilter != 'الكل' &&
    cls != activeClassFilter) {
    continue;
    }
    final n = (st['full_name'] ?? st['name'] ?? '')
        .toString()
        .toLowerCase();
    final c = (st['code'] ?? st['massar'] ?? '')
        .toString()
        .toLowerCase();
    if (n.contains(q) || c.contains(q)) {
    _selectedStudent = st;
    final opts =
    TimetableHelper.extractStudentPhoneOptions(st);
    _selectedStudentPhone =
    opts.isNotEmpty ? opts.first.phone : '';
    break;
    }
    }
    }
    });
    },
    style: const TextStyle(color: Colors.white, fontSize: 13),
    decoration: InputDecoration(
    hintText: 'ابحث باسم التلميذ أو رمز مسار...',
    hintStyle:
    const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
    prefixIcon: const Icon(Icons.search,
    color: Color(0xFF10B981), size: 20),
    filled: true,
    fillColor: const Color(0xFF1F2937),
    isDense: true,
    contentPadding:
    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border:
    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
    );

    final classDropdown = DropdownButtonFormField<String>(
    key: ValueKey('st_cls_$activeClassFilter'),
    initialValue: activeClassFilter,
    isExpanded: true,
    dropdownColor: const Color(0xFF111827),
    style: const TextStyle(color: Colors.white, fontSize: 12),
    decoration: InputDecoration(
    labelText: 'القسم',
    labelStyle:
    const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
    filled: true,
    fillColor: const Color(0xFF1F2937),
    isDense: true,
    contentPadding:
    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    border:
    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
    items: ['الكل', ...allClasses]
        .map((c) => DropdownMenuItem(
    value: c,
    child: Text(c, overflow: TextOverflow.ellipsis)))
        .toList(),
    onChanged: (val) {
    if (val == null) return;
    setState(() {
    _studentClassFilter = val;
    for (final st in allStudents) {
    if (val == 'الكل' ||
    (st['class'] ?? '').toString().trim() == val) {
    _selectedStudent = st;
    final opts =
    TimetableHelper.extractStudentPhoneOptions(st);
    _selectedStudentPhone =
    opts.isNotEmpty ? opts.first.phone : '';
    break;
    }
    }
    });
    },
    );

    final studentDropdown = DropdownButtonFormField<String>(
    key: ValueKey('st_pick_${activeClassFilter}_$activeKey'),
    initialValue: filteredStudents.any((s) =>
    '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
    activeKey)
    ? activeKey
        : null,
    isExpanded: true,
    dropdownColor: const Color(0xFF111827),
    style: const TextStyle(color: Colors.white, fontSize: 12),
    decoration: InputDecoration(
    labelText: 'التلميذ(ة) (${filteredStudents.length})',
    labelStyle:
    const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
    filled: true,
    fillColor: const Color(0xFF1F2937),
    isDense: true,
    contentPadding:
    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    border:
    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
    items: filteredStudents.map((st) {
    final k =
    '${st['code'] ?? st['massar']}_${st['full_name'] ?? st['name']}';
    final n = (st['full_name'] ?? st['name'] ?? '').toString();
    final c = (st['class'] ?? '').toString();
    return DropdownMenuItem<String>(
    value: k,
    child: Text('$n ($c)', overflow: TextOverflow.ellipsis),
    );
    }).toList(),
    onChanged: (val) {
    if (val == null) return;
    final found = filteredStudents.firstWhere(
    (s) =>
    '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
    val,
    );
    setState(() {
    _selectedStudent = found;
    final opts =
    TimetableHelper.extractStudentPhoneOptions(found);
    _selectedStudentPhone =
    opts.isNotEmpty ? opts.first.phone : '';
    });
    },
    );

    if (isMobile) {
    return Column(
    children: [
    searchField,
    const SizedBox(height: 8),
    Row(
    children: [
    Expanded(flex: 2, child: classDropdown),
    const SizedBox(width: 8),
    Expanded(flex: 3, child: studentDropdown),
    ],
    ),
    ],
    );
    }
    return Row(
    children: [
    Expanded(flex: 3, child: searchField),
    const SizedBox(width: 8),
    Expanded(flex: 2, child: classDropdown),
    const SizedBox(width: 8),
    Expanded(flex: 3, child: studentDropdown),
    ],
    );
    },
    ),
    const SizedBox(height: 10),

    // بطاقة الجدول بعرض الشاشة الكامل 100%
    Expanded(
    child: Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
    color: const Color(0xFF1F2937),
    borderRadius: BorderRadius.circular(12),
    ),
    child: activeStudent == null
    ? const Center(
    child: Text('لا توجد بيانات تلاميذ مطابقة',
    style: TextStyle(color: Colors.white70)),
    )
        : SingleChildScrollView(
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
    const Icon(Icons.person,
    color: Color(0xFFA855F7), size: 20),
    const SizedBox(width: 6),
    Expanded(
    child: Text(
    'التلميذ(ة): $stName ($stClass)  |  مسار: $stCode',
    style: const TextStyle(
    color: Color(0xFFFDE047),
    fontWeight: FontWeight.bold,
    fontSize: 14),
    ),
    ),
    if (_isSendingMedia)
    const SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(
    strokeWidth: 2)),
    ],
    ),
    const Divider(color: Color(0xFF374151)),
    if (phoneOptions.isEmpty)
    const Padding(
    padding: EdgeInsets.only(bottom: 8),
    child: Text(
    '⚠️ لا يوجد رقم هاتف مسجل لولي أمر هذا التلميذ',
    style: TextStyle(
    color: Colors.orangeAccent, fontSize: 12),
    ),
    )
    else
    Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
    spacing: 8,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
    const Text('📞 رقم الولي:',
    style: TextStyle(
    color: Colors.white70, fontSize: 12)),
    ...phoneOptions.map((opt) {
    final isSel =
    _selectedStudentPhone == opt.phone;
    return ChoiceChip(
    label: Text('${opt.label}: ${opt.phone}',
    style: TextStyle(
    color: isSel
    ? Colors.black
        : Colors.white,
    fontWeight: FontWeight.bold,
    fontSize: 11.5)),
    selected: isSel,
    selectedColor: const Color(0xFF34D399),
    backgroundColor: const Color(0xFF111827),
    onSelected: (_) => setState(
    () => _selectedStudentPhone = opt.phone),
    );
    }),
    ],
    ),
    ),
    _buildCleanActionButtons(
    targetTitle: stClass,
    headerLabel: 'جدول حصص التلميذ(ة) :',
    studentName: stName,
    isTeacher: false,
    entries: classEntries,
    selectedPhone: _selectedStudentPhone,
    phoneOptions: phoneOptions,
    recipientLabel: 'ولي أمر $stName',
    ),
    const SizedBox(height: 10),
    _buildTimetableGrid(
    entries: classEntries,
    isTeacher: false,
    ),
    ],
    ),
    ),
    ),
    ),
    ],
    );
  }

  // ==================== 1. الأقسام (متجاوب للهاتف والحاسوب) ====================
  Widget _buildClassesSplitSection() {
    final filteredClasses = _classQuery.trim().isEmpty
        ? _allClasses
        : _allClasses
        .where((c) =>
        c.toLowerCase().contains(_classQuery.trim().toLowerCase()))
        .toList();

    final String activeClass = filteredClasses.contains(_selectedClass)
        ? _selectedClass
        : (filteredClasses.isNotEmpty ? filteredClasses.first : '');

    final classEntries =
    _allEntries.where((e) => e.className == activeClass).toList();

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isMobile = constraints.maxWidth < 680;
            final searchField = TextField(
              onChanged: (val) {
                setState(() {
                  _classQuery = val;
                  if (val.trim().isNotEmpty) {
                    final q = val.trim().toLowerCase();
                    for (final c in _allClasses) {
                      if (c.toLowerCase().contains(q)) {
                        _selectedClass = c;
                        break;
                      }
                    }
                  }
                });
              },
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'ابحث باسم القسم (${_allClasses.length} قسم)...',
                hintStyle:
                const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                prefixIcon: const Icon(Icons.search,
                    color: Color(0xFF10B981), size: 20),
                filled: true,
                fillColor: const Color(0xFF1F2937),
                isDense: true,
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );

            final classDropdown = DropdownButtonFormField<String>(
              key: ValueKey('cls_dropdown_$activeClass'),
              initialValue: activeClass.isEmpty ? null : activeClass,
              isExpanded: true,
              dropdownColor: const Color(0xFF111827),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'اختر القسم (${filteredClasses.length})',
                labelStyle:
                const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                filled: true,
                fillColor: const Color(0xFF1F2937),
                isDense: true,
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: filteredClasses
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedClass = val);
              },
            );

            if (isMobile) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  classDropdown,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: classDropdown),
              ],
            );
          },
        ),
        const SizedBox(height: 10),

        // بطاقة جدول القسم بعرض الشاشة الكامل 100%
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(12),
            ),
            child: activeClass.isEmpty
                ? const Center(
              child: Text('لا توجد أقسام مطابقة',
                  style: TextStyle(color: Colors.white70)),
            )
                : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '🏫 جدول حصص القسم: $activeClass',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 15),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _openReplicaShareDialog(
                          targetTitle: activeClass,
                          headerLabel: 'جدول حصص القسم :',
                          isTeacher: false,
                          entries: classEntries,
                        ),
                        icon: const Icon(Icons.image,
                            size: 16, color: Colors.white),
                        label: const Text('صورة PNG / PDF القسم',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C3AED)),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _twoPerPageClass,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (v) => setState(
                                    () => _twoPerPageClass = v ?? false),
                          ),
                          const Text('جدولين في A4',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final allItems = _allClasses.map((cls) {
                            return {
                              'title': cls,
                              'headerLabel': 'جدول حصص القسم :',
                              'isTeacher': false,
                              'entries': _allEntries
                                  .where((e) => e.className == cls)
                                  .toList(),
                            };
                          }).toList();
                          final Uint8List bytes =
                          await TimetablePdfService.generateHalfA4Pdf(
                            items: allItems,
                            twoPerPage: _twoPerPageClass,
                          ) as Uint8List;
                          if (mounted) {
                            await TimetablePdfService
                                .exportAndOpenOrShare(
                              context: context,
                              pdfBytes: bytes,
                              fileName: 'جميع_جداول_الأقسام.pdf',
                              openPrintDialog: true,
                            );
                          }
                        },
                        icon: const Icon(Icons.print,
                            size: 16, color: Colors.white),
                        label: const Text('طبع كل الأقسام PDF',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7)),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFF374151)),
                  _buildTimetableGrid(
                    entries: classEntries,
                    isTeacher: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 2. الأساتذة (متجاوب للهاتف والحاسوب) ====================
  Widget _buildTeachersSplitSection() {
    final filteredTeachers = _teacherQuery.trim().isEmpty
        ? _allTeachers
        : _allTeachers
        .where((t) => _normalizeArabicName(t)
        .contains(_normalizeArabicName(_teacherQuery)))
        .toList();

    final String activeTeacher = filteredTeachers.contains(_selectedTeacher)
        ? _selectedTeacher
        : (filteredTeachers.isNotEmpty ? filteredTeachers.first : '');

    final teacherEntries =
    _allEntries.where((e) => e.teacher == activeTeacher).toList();
    final List<PhoneContactOption> teacherPhones = activeTeacher.isNotEmpty
        ? _getTeacherPhoneOptions(activeTeacher)
        : <PhoneContactOption>[];
    final String teacherSubject = activeTeacher.isNotEmpty
        ? _getTeacherSubjectFromFile(activeTeacher, teacherEntries)
        : '—';

    if (teacherPhones.isNotEmpty &&
        !teacherPhones.any((p) => p.phone == _selectedTeacherPhone)) {
      _selectedTeacherPhone = teacherPhones.first.phone;
    } else if (teacherPhones.isEmpty) {
      _selectedTeacherPhone = '';
    }

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isMobile = constraints.maxWidth < 680;
            final searchField = TextField(
              onChanged: (val) {
                setState(() {
                  _teacherQuery = val;
                  if (val.trim().isNotEmpty) {
                    final normQ = _normalizeArabicName(val);
                    for (final t in _allTeachers) {
                      if (_normalizeArabicName(t).contains(normQ)) {
                        _selectedTeacher = t;
                        final opts = _getTeacherPhoneOptions(t);
                        _selectedTeacherPhone =
                        opts.isNotEmpty ? opts.first.phone : '';
                        break;
                      }
                    }
                  }
                });
              },
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText:
                'ابحث باسم الأستاذ(ة) (${_allTeachers.length})...',
                hintStyle:
                const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                prefixIcon: const Icon(Icons.search,
                    color: Color(0xFF10B981), size: 20),
                filled: true,
                fillColor: const Color(0xFF1F2937),
                isDense: true,
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );

            final teacherDropdown = DropdownButtonFormField<String>(
              key: ValueKey('teacher_dropdown_$activeTeacher'),
              initialValue: activeTeacher.isEmpty ? null : activeTeacher,
              isExpanded: true,
              dropdownColor: const Color(0xFF111827),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText:
                'اختر الأستاذ(ة) (${filteredTeachers.length})',
                labelStyle:
                const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                filled: true,
                fillColor: const Color(0xFF1F2937),
                isDense: true,
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: filteredTeachers.map((t) {
                final phones = _getTeacherPhoneOptions(t);
                final label =
                phones.isNotEmpty ? '$t  (${phones.first.phone})' : t;
                return DropdownMenuItem(
                  value: t,
                  child: Text(label, overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _selectedTeacher = val;
                  final opts = _getTeacherPhoneOptions(val);
                  _selectedTeacherPhone =
                  opts.isNotEmpty ? opts.first.phone : '';
                });
              },
            );

            if (isMobile) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  teacherDropdown,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: teacherDropdown),
              ],
            );
          },
        ),
        const SizedBox(height: 10),

        // بطاقة جدول الأستاذ بعرض الشاشة الكامل 100%
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(12),
            ),
            child: activeTeacher.isEmpty
                ? const Center(
              child: Text('لا يوجد أساتذة مطابقون',
                  style: TextStyle(color: Colors.white70)),
            )
                : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Icon(Icons.school,
                          color: Color(0xFF34D399), size: 20),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'الأستاذ(ة): $activeTeacher  |  المادة: $teacherSubject (${teacherEntries.length}h)',
                          style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold,
                              fontSize: 14),
                        ),
                      ),
                      if (_isSendingMedia)
                        const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2)),
                    ],
                  ),
                  const Divider(color: Color(0xFF374151)),
                  if (teacherPhones.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        '⚠️ رقم هاتف الأستاذ غير مسجل في ملف الأطر (يمكنك تحديث البيانات من زر 🔄 أعلى اليسار)',
                        style: TextStyle(
                            color: Colors.orangeAccent, fontSize: 11.5),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text('📞 هاتف الأستاذ(ة):',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 12)),
                          ...teacherPhones.map((opt) {
                            final isSel =
                                _selectedTeacherPhone == opt.phone;
                            return ChoiceChip(
                              label: Text('${opt.label}: ${opt.phone}',
                                  style: TextStyle(
                                      color: isSel
                                          ? Colors.black
                                          : Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5)),
                              selected: isSel,
                              selectedColor: const Color(0xFF34D399),
                              backgroundColor: const Color(0xFF111827),
                              onSelected: (_) => setState(() =>
                              _selectedTeacherPhone = opt.phone),
                            );
                          }),
                        ],
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildCleanActionButtons(
                        targetTitle: activeTeacher,
                        headerLabel: 'جدول حصص الأستاذ(ة) :',
                        isTeacher: true,
                        entries: teacherEntries,
                        selectedPhone: _selectedTeacherPhone,
                        phoneOptions: teacherPhones,
                        recipientLabel: 'الأستاذ(ة) $activeTeacher',
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _twoPerPageTeacher,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (v) => setState(
                                    () => _twoPerPageTeacher = v ?? false),
                          ),
                          const Text('جدولين في A4',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final allItems = _allTeachers.map((t) {
                            return {
                              'title': t,
                              'headerLabel': 'جدول حصص الأستاذ(ة) :',
                              'isTeacher': true,
                              'entries': _allEntries
                                  .where((e) => e.teacher == t)
                                  .toList(),
                            };
                          }).toList();
                          final Uint8List bytes =
                          await TimetablePdfService.generateHalfA4Pdf(
                            items: allItems,
                            twoPerPage: _twoPerPageTeacher,
                          ) as Uint8List;
                          if (mounted) {
                            await TimetablePdfService
                                .exportAndOpenOrShare(
                              context: context,
                              pdfBytes: bytes,
                              fileName: 'جميع_جداول_الأساتذة.pdf',
                              openPrintDialog: true,
                            );
                          }
                        },
                        icon: const Icon(Icons.print,
                            size: 15, color: Colors.white),
                        label: const Text('طبع الكل PDF',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildTimetableGrid(
                    entries: teacherEntries,
                    isTeacher: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 3. القاعات والدعم ====================
  Widget _buildRoomsAndSupportSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListView(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('🤝 توافق حصص الدعم (أستاذ + قسم + قاعة)',
                    style:
                    TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'match',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'match'),
              ),
              ChoiceChip(
                label: const Text('🟢 القاعات الشاغرة والمشغولة',
                    style:
                    TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'free',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'free'),
              ),
              ChoiceChip(
                label: const Text('📅 جدول القاعات في اليوم كله',
                    style:
                    TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'day',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'day'),
              ),
            ],
          ),
          const Divider(color: Color(0xFF374151), height: 20),
          if (_roomSubMode == 'match')
            _buildSupportCompatibilitySection()
          else if (_roomSubMode == 'free')
            _buildSingleSlotRoomsSection()
          else
            _buildFullDayRoomsMatrixSection(),
        ],
      ),
    );
  }

  Widget _buildSupportCompatibilitySection() {
    final teacherEntries =
    _allEntries.where((e) => e.teacher == _supportTeacher).toList();
    final List<String> teacherClasses = teacherEntries
        .map((e) => e.className)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    if (_supportClass != 'ALL' && !teacherClasses.contains(_supportClass)) {
      _supportClass = 'ALL';
    }

    final targetClasses =
    _supportClass == 'ALL' ? teacherClasses : <String>[_supportClass];
    final List<dynamic> compatibleSlots = [];

    for (final cls in targetClasses) {
    final clsEntries =
    _allEntries.where((e) => e.className == cls).toList();
    final String subj = teacherEntries
        .firstWhere((e) => e.className == cls,
    orElse: () => teacherEntries.first)
        .subject;

    for (final dKey in TimetableHelper.dayKeys) {
    for (int sIdx = 0; sIdx < 8; sIdx++) {
    final bool teacherBusy = teacherEntries
        .any((e) => e.dayKey == dKey && e.slotIndex == sIdx);
    final bool classBusy =
    clsEntries.any((e) => e.dayKey == dKey && e.slotIndex == sIdx);

    if (!teacherBusy && !classBusy) {
    final busyRoomsInSlot = _allEntries
        .where((e) => e.dayKey == dKey && e.slotIndex == sIdx)
        .map((e) => e.room)
        .toSet();
    final freeClassrooms = _allRooms
        .where((r) =>
    !busyRoomsInSlot.contains(r) && !r.startsWith('T-'))
        .toList();

    if (freeClassrooms.isNotEmpty) {
    final bool isMorning = sIdx < 4;
    final bool classPresentHalfDay = clsEntries.any((e) =>
    e.dayKey == dKey &&
    (isMorning ? e.slotIndex < 4 : e.slotIndex >= 4));
    final bool teacherPresentHalfDay = teacherEntries.any((e) =>
    e.dayKey == dKey &&
    (isMorning ? e.slotIndex < 4 : e.slotIndex >= 4));

    compatibleSlots.add({
    'className': cls,
    'subject': subj,
    'dayKey': dKey,
    'slotIndex': sIdx,
    'freeRooms': freeClassrooms,
    'ideal': classPresentHalfDay && teacherPresentHalfDay,
    });
    }
    }
    }
    }
    }

    compatibleSlots.sort((a, b) {
    final int idealCmp =
    (b['ideal'] == true ? 1 : 0).compareTo(a['ideal'] == true ? 1 : 0);
    if (idealCmp != 0) return idealCmp;
    final int dayCmp = TimetableHelper.dayKeys
        .indexOf(a['dayKey'])
        .compareTo(TimetableHelper.dayKeys.indexOf(b['dayKey']));
    if (dayCmp != 0) return dayCmp;
    return (a['slotIndex'] as int).compareTo(b['slotIndex'] as int);
    });

    final List<PhoneContactOption> teacherPhones =
    _getTeacherPhoneOptions(_supportTeacher);

    return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
    SizedBox(
    width: 220,
    child: DropdownButtonFormField<String>(
    initialValue: _allTeachers.contains(_supportTeacher)
    ? _supportTeacher
        : null,
    dropdownColor: const Color(0xFF111827),
    style: const TextStyle(
    color: Colors.white,
    fontSize: 13,
    fontWeight: FontWeight.bold),
    decoration: InputDecoration(
    labelText: '1. اختر الأستاذ(ة)',
    labelStyle:
    const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
    filled: true,
    fillColor: const Color(0xFF111827),
    border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(8)),
    ),
    items: _allTeachers
        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
        .toList(),
    onChanged: (v) {
    if (v != null) {
    setState(() {
    _supportTeacher = v;
    _supportClass = 'ALL';
    });
    }
    },
    ),
    ),
    SizedBox(
    width: 220,
    child: DropdownButtonFormField<String>(
    initialValue: _supportClass,
    dropdownColor: const Color(0xFF111827),
    style: const TextStyle(
    color: Colors.white,
    fontSize: 13,
    fontWeight: FontWeight.bold),
    decoration: InputDecoration(
    labelText: '2. القسم (${teacherClasses.length})',
    labelStyle:
    const TextStyle(color: Color(0xFF34D399), fontSize: 11),
    filled: true,
    fillColor: const Color(0xFF111827),
    border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(8)),
    ),
    items: [
    const DropdownMenuItem(
    value: 'ALL', child: Text('جميع أقسام الأستاذ(ة)')),
    ...teacherClasses
        .map((c) => DropdownMenuItem(value: c, child: Text(c))),
    ],
    onChanged: (v) {
    if (v != null) setState(() => _supportClass = v);
    },
    ),
    ),
    ],
    ),
    const SizedBox(height: 12),
    Text(
    '✅ تم العثور على ${compatibleSlots.length} فترة متوافقة:',
    style: const TextStyle(
    color: Color(0xFF34D399),
    fontWeight: FontWeight.bold,
    fontSize: 13),
    ),
    const SizedBox(height: 8),
    ...compatibleSlots.map((item) {
    final String dName = TimetableHelper.dayLabelsAr[item['dayKey']]!;
    final int sIdx = item['slotIndex'] as int;
    final String hRange = TimetableHelper.hourRanges[sIdx];
    final String cls = item['className'] as String;
    final String subj = item['subject'] as String;
    final List<String> rooms = List<String>.from(item['freeRooms']);
    return Card(
    color: const Color(0xFF374151),
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
    title: Text(
    '📅 $dName  |  ⏰ $hRange  |  🎓 $cls ($subj)',
    style: const TextStyle(
    color: Color(0xFFFDE047),
    fontWeight: FontWeight.bold,
    fontSize: 12.5),
    ),
    subtitle: Text('القاعات الشاغرة: ${rooms.join(' ، ')}',
    style: const TextStyle(color: Colors.white, fontSize: 11.5)),
    trailing: teacherPhones.isEmpty
    ? null
        : ElevatedButton.icon(
    onPressed: () {
    final msg =
    'السلام عليكم أستاذ(ة) $_supportTeacher، بخصوص حصة الدعم لقسم $cls ($subj)، يتوفر توافق يوم $dName من $hRange في إحدى القاعات الشاغرة: ${rooms.take(4).join(' أو ')}.';
    _launchWhatsApp(teacherPhones.first.phone, msg);
    },
    icon:
    const Icon(Icons.send, size: 13, color: Colors.white),
    label: const Text('إرسال للأستاذ',
    style: TextStyle(color: Colors.white, fontSize: 11)),
    style: ElevatedButton.styleFrom(
    backgroundColor: const Color(0xFF16A34A)),
    ),
    ),
    );
    }),
    ],
    );
  }

  Widget _buildSingleSlotRoomsSection() {
    final busyEntries = _allEntries
        .where((e) => e.dayKey == _freeDayKey && e.slotIndex == _freeSlotIdx)
        .toList()
      ..sort((a, b) => a.room.compareTo(b.room));
    final busyRooms = busyEntries.map((e) => e.room).toSet();
    final freeRooms = _allRooms.where((r) => !busyRooms.contains(r)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: _freeDayKey,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'اليوم',
                  labelStyle:
                  const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: TimetableHelper.dayKeys
                    .map((k) => DropdownMenuItem(
                    value: k,
                    child: Text(TimetableHelper.dayLabelsAr[k]!)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _freeDayKey = v);
                },
              ),
            ),
            SizedBox(
              width: 195,
              child: DropdownButtonFormField<int>(
                initialValue: _freeSlotIdx,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'الحصة الزمنية',
                  labelStyle:
                  const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: List.generate(
                  8,
                      (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                        '${TimetableHelper.hourRanges[i]} (${i < 4 ? 'صباحاً' : 'مساءً'})'),
                  ),
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _freeSlotIdx = v);
                },
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => setState(_initCurrentDayAndSlot),
              icon:
              const Icon(Icons.my_location, size: 15, color: Colors.white),
              label: const Text('الوقت الحالي',
                  style: TextStyle(color: Colors.white, fontSize: 12)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '🟢 القاعات الشاغرة (${freeRooms.length}): ${freeRooms.join(' ، ')}',
          style: const TextStyle(
              color: Color(0xFF34D399),
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        const SizedBox(height: 12),
        Text(
          '🔴 القاعات المشغولة (${busyEntries.length}):',
          style: const TextStyle(
              color: Color(0xFFF87171),
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        const SizedBox(height: 6),
        ...busyEntries.map((e) => Card(
          color: const Color(0xFF374151),
          margin: const EdgeInsets.only(bottom: 5),
          child: ListTile(
            dense: true,
            title: Text('${e.room}  ←  ${e.className} (${e.subject})',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12)),
            subtitle: Text('الأستاذ(ة): ${e.teacher}',
                style: const TextStyle(
                    color: Color(0xFF38BDF8), fontSize: 11)),
          ),
        )),
      ],
    );
  }

  Widget _buildFullDayRoomsMatrixSection() {
    final dayEntries =
    _allEntries.where((e) => e.dayKey == _roomDayMatrixKey).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 210,
          child: DropdownButtonFormField<String>(
            initialValue: _roomDayMatrixKey,
            dropdownColor: const Color(0xFF111827),
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              labelText: 'اختر اليوم',
              labelStyle:
              const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
              filled: true,
              fillColor: const Color(0xFF111827),
              border:
              OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            items: TimetableHelper.dayKeys
                .map((k) => DropdownMenuItem(
                value: k, child: Text(TimetableHelper.dayLabelsAr[k]!)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _roomDayMatrixKey = v);
            },
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 80,
                    height: 34,
                    alignment: Alignment.center,
                    color: const Color(0xFF312E81),
                    child: const Text('القاعة',
                        style: TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                  ...TimetableHelper.hourRanges.map((hr) => Container(
                    width: 95,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF4338CA),
                      border:
                      Border.all(color: Colors.white24, width: 0.5),
                    ),
                    child: Text(hr,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 10.5)),
                  )),
                ],
              ),
              ..._allRooms.map((roomName) {
                return Row(
                  children: [
                    Container(
                      width: 80,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        border: Border.all(color: Colors.white24, width: 0.5),
                      ),
                      child: Text(roomName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                    ),
                    ...List.generate(8, (slotIdx) {
                      TimetableSlotEntry? occ;
                      for (final e in dayEntries) {
                        if (e.room == roomName && e.slotIndex == slotIdx) {
                          occ = e;
                          break;
                        }
                      }
                      if (occ == null) {
                        return Container(
                          width: 95,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFF065F46)
                                .withValues(alpha: 0.65),
                            border:
                            Border.all(color: Colors.white12, width: 0.5),
                          ),
                          child: const Text('شاغرة',
                              style: TextStyle(
                                  color: Color(0xFF6EE7B7),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11)),
                        );
                      }
                      return Container(
                        width: 95,
                        height: 44,
                        padding: const EdgeInsets.all(2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color:
                          const Color(0xFF7F1D1D).withValues(alpha: 0.75),
                          border: Border.all(color: Colors.white12, width: 0.5),
                        ),
                        child: Text(
                          '${occ.className}\n${occ.teacher}',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 9.5),
                        ),
                      );
                    }),
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== 4. الرادار الآن ====================
  Widget _buildRadarNowSection() {
    final activeEntries = _allEntries
        .where(
            (e) => e.dayKey == _radarDayKey && e.slotIndex == _radarSlotIdx)
        .toList()
      ..sort((a, b) => a.room.compareTo(b.room));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _radarDayKey,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'اليوم',
                    labelStyle:
                    const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: TimetableHelper.dayKeys
                      .map((k) => DropdownMenuItem(
                      value: k,
                      child: Text(TimetableHelper.dayLabelsAr[k]!)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _radarDayKey = v);
                  },
                ),
              ),
              SizedBox(
                width: 195,
                child: DropdownButtonFormField<int>(
                  initialValue: _radarSlotIdx,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'الحصة الزمنية',
                    labelStyle:
                    const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: List.generate(
                    8,
                        (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                          '${TimetableHelper.hourRanges[i]} (${i < 4 ? 'صباحاً' : 'مساءً'})'),
                    ),
                  ),
                  onChanged: (v) {
                    if (v != null) setState(() => _radarSlotIdx = v);
                  },
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => setState(_initCurrentDayAndSlot),
                icon: const Icon(Icons.my_location,
                    size: 15, color: Colors.white),
                label: const Text('الآن',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
              ),
              Text(
                '📡 الحصص الجارية حالياً: ${activeEntries.length}',
                style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontWeight: FontWeight.bold,
                    fontSize: 13),
              ),
            ],
          ),
          const Divider(color: Color(0xFF374151), height: 18),
          Expanded(
            child: activeEntries.isEmpty
                ? const Center(
                child: Text('لا توجد حصص مبرمجة في هذه الفترة الزمنية',
                    style: TextStyle(color: Colors.grey)))
                : ListView.builder(
              itemCount: activeEntries.length,
              itemBuilder: (_, i) {
                final e = activeEntries[i];
                final phones = _getTeacherPhoneOptions(e.teacher);
                return Card(
                  color: const Color(0xFF374151),
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFF1E40AF),
                      child: Text(e.room,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold)),
                    ),
                    title: Text(
                        '${e.teacher}  —  ${e.className} (${e.subject})',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                    subtitle: Text(
                      phones.isNotEmpty
                          ? '📱 ${phones.first.phone}  |  القاعة: ${e.room}'
                          : 'القاعة: ${e.room}',
                      style: const TextStyle(
                          color: Color(0xFF38BDF8), fontSize: 11),
                    ),
                    trailing: phones.isEmpty
                        ? null
                        : IconButton(
                      icon: const Icon(Icons.chat,
                          color: Color(0xFF25D366), size: 20),
                      onPressed: () => _launchWhatsApp(
                          phones.first.phone,
                          'السلام عليكم أستاذ(ة) ${e.teacher}، تذكير بحصتكم الجارية الآن مع قسم ${e.className} بالقاعة ${e.room}.'),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
// ============================================================================
// =============== بوابة مولد الوثائق المدرسية (بالتنسيق الموحد) ================
// ============================================================================

class DocumentGeneratorPortalPage extends StatefulWidget {
  const DocumentGeneratorPortalPage({super.key});

  @override
  State<DocumentGeneratorPortalPage> createState() =>
      _DocumentGeneratorPortalPageState();
}

class _DocumentGeneratorPortalPageState
    extends State<DocumentGeneratorPortalPage> {
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  String _docFilterQuery = '';
  String _selectedDocType = 'student_list_sheet';

  String _selectedClass = 'الكل';
  String _studentSearchQuery = '';
  String _selectedTeacher = '';
  String _selectedSemester = '';
  DateTime _noticeDate = DateTime.now();
  DateTime _secondaryDate = DateTime.now();
  final Set<String> _selectedWeeklyClasses = {};
  final Set<String> _expandedCategories = {'التقارير واللوائح'};
  final List<dynamic> _selectedStudents = [];

  final TextEditingController _docSearchController = TextEditingController();
  final TextEditingController _studentSearchController =
  TextEditingController();
  final FocusNode _studentSearchFocusNode = FocusNode();
  final TextEditingController _customTitleController =
  TextEditingController(text: 'لائحة التلاميذ');

  static const List<dynamic> _documentCatalog = [
    {
      'type': 'student_list_sheet',
      'title': 'لائحة التلاميذ',
      'category': 'التقارير واللوائح',
      'icon': Icons.list_alt,
      'color': Color(0xFF6D28D9),
    },
    {
      'type': 'disciplinary_report',
      'title': 'تقرير سلوكي / تأديبي',
      'category': 'التقارير واللوائح',
      'icon': Icons.warning_amber_rounded,
      'color': Color(0xFFB91C1C),
    },
    {
      'type': 'zero_grade_report',
      'title': 'تقرير حول نقطة الصفر',
      'category': 'التقارير واللوائح',
      'icon': Icons.exposure_zero,
      'color': Color(0xFF991B1B),
    },
    {
      'type': 'collective_educational_report',
      'title': 'تقرير تربوي جماعي',
      'category': 'التقارير واللوائح',
      'icon': Icons.summarize,
      'color': Color(0xFF4338CA),
    },
    {
      'type': 'medical_check',
      'title': 'مطبوع إجراء فحص طبي',
      'category': 'مطبوع التطبيب',
      'icon': Icons.medical_services,
      'color': Color(0xFF0288D1),
    },
    {
      'type': 'absence_notice',
      'title': 'إشعار بالغياب',
      'category': 'الإشعارات',
      'icon': Icons.notifications_active,
      'color': Color(0xFFE65100),
    },
    {
      'type': 'non_attendance_notice',
      'title': 'إشعار بعدم الالتحاق',
      'category': 'الإشعارات',
      'icon': Icons.person_off,
      'color': Color(0xFFD84315),
    },
    {
      'type': 'interruption_notice',
      'title': 'إشعار بالانقطاع',
      'category': 'الإشعارات',
      'icon': Icons.exit_to_app,
      'color': Color(0xFFC62828),
    },
    {
      'type': 'strikeoff_notice',
      'title': 'إشعار بالتشطيب',
      'category': 'الإشعارات',
      'icon': Icons.person_remove,
      'color': Color(0xFF8E24AA),
    },
    {
      'type': 'ponctuality_notice',
      'title': 'التزام بالمواظبة',
      'category': 'الالتزامات',
      'icon': Icons.verified_user,
      'color': Color(0xFF2E7D32),
    },
    {
      'type': 'good_behavior_notice',
      'title': 'التزام بحسن السلوك',
      'category': 'الالتزامات',
      'icon': Icons.handshake,
      'color': Color(0xFF1B5E20),
    },
    {
      'type': 'student_code_slips',
      'title': 'القن السري للتلميذ (مسار)',
      'category': 'الأقنان السرية',
      'icon': Icons.vpn_key,
      'color': Color(0xFF0F766E),
    },
    {
      'type': 'tuteur_code_slips',
      'title': 'القن السري للولي (مسار)',
      'category': 'الأقنان السرية',
      'icon': Icons.family_restroom,
      'color': Color(0xFF115E59),
    },
    {
      'type': 'weekly_absence_sheet',
      'title': 'ورقة الغياب الأسبوعي',
      'category': 'مطبوعات الغياب',
      'icon': Icons.calendar_view_week,
      'color': Color(0xFF15803D),
    },
    {
      'type': 'blank_admission_permit',
      'title': 'أوراق السماح بالدخول (يدوية)',
      'category': 'مطبوعات الغياب',
      'icon': Icons.print,
      'color': Color(0xFF0369A1),
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadSchoolInfo();
  }

  @override
  void dispose() {
    _docSearchController.dispose();
    _studentSearchController.dispose();
    _studentSearchFocusNode.dispose();
    _customTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadSchoolInfo() async {
    final header =
    await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;
    if (!mounted) return;
    setState(() {
      _schoolName = header.schoolName;
      _regionInfo = header.regionInfo;
    });
  }

  String _getCurrentSchoolYear([DateTime? refDate]) {
    final dt = refDate ?? DateTime.now();
    return dt.month >= 9
        ? '${dt.year}/${dt.year + 1}'
        : '${dt.year - 1}/${dt.year}';
  }

  void _showLoading(VoidCallback onCancel, String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: const Color(0xFF1F2937),
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Color(0xFF10B981)),
                const SizedBox(height: 16),
                Text(message,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14),
                    textAlign: TextAlign.center),
                const SizedBox(height: 6),
                const Text(
                  'سيتم حفظ الملف في مجلد Downloads/التدبير المدرسي',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    onCancel();
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                  icon: const Icon(Icons.cancel,
                      color: Colors.redAccent, size: 18),
                  label: const Text('إلغاء العملية',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<String> _getTeachersForClassAndDate(String clsFilter, DateTime date) {
    final Set<String> allTeachers = {};
    for (var p in globalProfsRows) {
      final t = (p['اسم الاستاذ'] ??
          p['full_name'] ??
          p['name'] ??
          p['Teacher'] ??
          p['Teachers'] ??
          '')
          .toString()
          .trim();
      if (t.isNotEmpty && t != 'null') allTeachers.add(t);
    }
    for (var r in globalTimetableRows) {
      final t =
      (r['Teachers'] ?? r['teacher'] ?? r['اسم الاستاذ'] ?? '').toString().trim();
      if (t.isNotEmpty && t != 'null') allTeachers.add(t);
    }

    String effectiveClass = clsFilter != 'الكل' ? clsFilter.trim() : '';
    if (effectiveClass.isEmpty && _selectedStudents.isNotEmpty) {
      final firstSt =
      Map<String, dynamic>.from(_selectedStudents.first as Map);
      effectiveClass = (firstSt['class'] ?? '').toString().trim();
    }

    if (globalTimetableRows.isEmpty) return allTeachers.toList()..sort();

    const Map<int, List<String>> weekdayKeywords = {
      DateTime.monday: ['LUNDI', 'الإثنين', 'الاثنين'],
      DateTime.tuesday: ['MARDI', 'الثلاثاء'],
      DateTime.wednesday: ['MERCREDI', 'الأربعاء', 'الاربعاء'],
      DateTime.thursday: ['JEUDI', 'الخميس'],
      DateTime.friday: ['VENDREDI', 'الجمعة'],
      DateTime.saturday: ['SAMEDI', 'السبت'],
      DateTime.sunday: ['DIMANCHE', 'الأحد', 'الاحد'],
    };

    final dayKeys = weekdayKeywords[date.weekday] ?? [];
    final Set<String> filteredSet = {};

    for (var row in globalTimetableRows) {
      final rClass = (row['Students Sets'] ??
          row['class'] ??
          row['القسم'] ??
          row['classe'] ??
          '')
          .toString()
          .trim()
          .toUpperCase();
      final rDay = (row['Day'] ?? row['day'] ?? row['اليوم'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      final rTeacher = (row['Teachers'] ??
          row['teacher'] ??
          row['اسم الاستاذ'] ??
          row['الأستاذ'] ??
          '')
          .toString()
          .trim();

      if (rTeacher.isEmpty || rTeacher == 'null' || rTeacher == '-') continue;
      final bool dayMatches =
      dayKeys.any((k) => rDay.contains(k.toUpperCase()));
      if (!dayMatches) continue;
      if (effectiveClass.isNotEmpty &&
          rClass != effectiveClass.toUpperCase()) {
        continue;
      }
      filteredSet.add(rTeacher);
    }

    return filteredSet.toList()..sort();
  }

  List<dynamic> _filterStudentsList(String qText, String clsFilter) {
    final List<dynamic> res = [];
    for (var item in globalStudentsData) {
      final st = Map<String, dynamic>.from(item as Map);
      final stClass = (st['class'] ?? '').toString().trim();
      final stName =
      (st['full_name'] ?? st['name'] ?? '').toString().trim();
      final stCode = (st['code'] ?? st['massar'] ?? '').toString().trim();

      if (clsFilter != 'الكل' && stClass != clsFilter) continue;
      if (qText.isNotEmpty) {
        final q = qText.toLowerCase();
        if (!stName.toLowerCase().contains(q) &&
            !stCode.toLowerCase().contains(q)) {
          continue;
        }
      }
      res.add(st);
    }
    return res;
  }

  bool _isStudentSelected(dynamic st) {
    final m = Map<String, dynamic>.from(st as Map);
    final code =
    (m['code'] ?? m['massar'] ?? m['full_name'] ?? '').toString();
    return _selectedStudents.any((s) {
      final sm = s as Map;
      return (sm['code'] ?? sm['massar'] ?? sm['full_name'] ?? '')
          .toString() ==
          code;
    });
  }

  void _toggleStudent(dynamic st) {
    final m = Map<String, dynamic>.from(st as Map);
    final code =
    (m['code'] ?? m['massar'] ?? m['full_name'] ?? '').toString();
    setState(() {
      if (_isStudentSelected(m)) {
        _selectedStudents.removeWhere((s) {
          final sm = s as Map;
          return (sm['code'] ?? sm['massar'] ?? sm['full_name'] ?? '')
              .toString() ==
              code;
        });
      } else {
        _selectedStudents.add(m);
      }
    });
  }

  Future<void> _generateDocument({required bool isBlank}) async {
    final currentDoc = _documentCatalog.firstWhere(
          (d) => d['type'] == _selectedDocType,
      orElse: () => _documentCatalog.first,
    );
    final String cleanTitle = currentDoc['title'].toString();

    if (_selectedDocType == 'blank_admission_permit') {
      bool isCancelled = false;
      _showLoading(() => isCancelled = true,
          'جاري توليد أوراق السماح بالدخول...');
      try {
        final outputPath = await WeeklyAbsenceBridgeService.buildSafeOutputPath(
            'أوراق_السماح_بالدخول.pdf');
        await WeeklyAbsenceBridgeService.generateBlankAdmissionPermitPdf(
            outputPdfPath: outputPath);
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (!isCancelled && await File(outputPath).exists()) {
          await OpenFile.open(outputPath);
        }
      } catch (e) {
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('⚠️ خطأ أثناء التوليد: $e')));
        }
      }
      return;
    }

    if (_selectedDocType == 'weekly_absence_sheet') {
      if (_selectedWeeklyClasses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ المرجو تحديد قسم واحد على الأقل أو الضغط على "تحديد الكل"'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      final sortedClasses = _selectedWeeklyClasses.toList()..sort();
      await _runWeeklyGeneration(sortedClasses);
      return;
    }

    if (!isBlank && _selectedStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                '⚠️ المرجو اختيار تلميذ واحد على الأقل أو الضغط على "نموذج فارغ"')),
      );
      return;
    }

    final String manualTitle =
    (_selectedDocType == 'student_list_sheet' &&
        _customTitleController.text.trim().isNotEmpty)
        ? _customTitleController.text.trim()
        : cleanTitle;

    final String firstClass = _selectedStudents.isNotEmpty
        ? (Map<String, dynamic>.from(_selectedStudents.first as Map)['class'] ??
        '')
        .toString()
        : '';

    bool isCancelled = false;
    final String safeFileTitle =
    manualTitle.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
    String firstStudentName = '';
    if (_selectedStudents.isNotEmpty) {
      final firstMap =
      Map<String, dynamic>.from(_selectedStudents.first as Map);
      firstStudentName = (firstMap['full_name'] ?? firstMap['name'] ?? '')
          .toString()
          .replaceAll(' ', '_');
    }
    final String suffix = isBlank
        ? 'نموذج_فارغ'
        : (_selectedStudents.length == 1
        ? firstStudentName
        : 'دفعة_${_selectedStudents.length}');
    final String fileName = '${safeFileTitle}_$suffix.pdf';

    _showLoading(
            () => isCancelled = true, 'جاري توليد: $manualTitle...');

    try {
      final String outputPath =
      await WeeklyAbsenceBridgeService.buildSafeOutputPath(fileName);

      final List<dynamic> enrichedStudents = _selectedStudents.map((st) {
        final m = Map<String, dynamic>.from(st as Map);
        final code =
        (m['code'] ?? m['massar'] ?? '').toString().trim().toUpperCase();
        final Set<String> allPhones = {};

        void collectPhones(Map<dynamic, dynamic> source) {
          source.forEach((k, v) {
            final keyLow = k.toString().toLowerCase();
            if (keyLow.contains('phone') ||
                keyLow.contains('tel') ||
                keyLow.contains('gsm') ||
                keyLow.contains('هاتف')) {
              final raw = (v ?? '').toString().trim();
              if (raw.isNotEmpty && raw != 'غير متوفر' && raw != 'nan') {
                final extracted = extractPhoneNumbers(raw);
                if (extracted.isNotEmpty) {
                  allPhones.addAll(extracted);
                } else {
                  allPhones.add(raw);
                }
              }
            }
          });
        }

        collectPhones(m);
        if (globalTuteursDb.containsKey(code)) {
          final tMap = globalTuteursDb[code]!;
          collectPhones(tMap);
          tMap.forEach((k, v) {
            if (v.trim().isNotEmpty && v.trim() != 'غير متوفر') {
              final existing = (m[k] ?? '').toString().trim();
              if (existing.isEmpty || existing == 'غير متوفر') {
                m[k] = v.trim();
              }
            }
          });
        }

        if (allPhones.isNotEmpty) {
          m['all_phones'] = allPhones.join(' / ');
          m['phone'] = allPhones.join(' / ');
        }
        return m;
      }).toList();

      await WeeklyAbsenceBridgeService.generateAdminDocumentPdf(
        actionType: _selectedDocType,
        docTitle: manualTitle,
        outputPdfPath: outputPath,
        extraData: {
          'is_blank': isBlank,
          'custom_list_title': manualTitle,
          'students': isBlank ? [] : enrichedStudents,
          'selected_class':
          _selectedClass == 'الكل' ? firstClass : _selectedClass,
          'teacher': _selectedTeacher,
          'semester': _selectedSemester,
          'school_year': _getCurrentSchoolYear(_noticeDate),
          'notice_date': DateFormat('yyyy/MM/dd').format(_noticeDate),
          'secondary_date': DateFormat('yyyy/MM/dd').format(_secondaryDate),
          'timetable': globalTimetableRows,
        },
      );

      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (!isCancelled && await File(outputPath).exists()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('✅ تم توليد "$manualTitle" بنجاح'),
                backgroundColor: Colors.green),
          );
        }
        await OpenFile.open(outputPath);
      }
    } catch (e) {
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('⚠️ خطأ أثناء التوليد: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _runWeeklyGeneration(List<String> classes) async {
    int daysToMonday = _noticeDate.weekday - DateTime.monday;
    DateTime mondayDate = _noticeDate.subtract(
      Duration(days: daysToMonday >= 0 ? daysToMonday : 7 + daysToMonday),
    );
    bool isCancelled = false;
    _showLoading(() => isCancelled = true,
        'جاري توليد ملف الغياب الأسبوعي (${classes.length} قسم)...');

    try {
      final outputPath = await WeeklyAbsenceBridgeService.buildSafeOutputPath(
          'Toutes_les_Grilles_Absence.pdf');
      await WeeklyAbsenceBridgeService.generateWeeklyPdfWithPython(
        startDateStr: DateFormat('yyyy-MM-dd').format(mondayDate),
        selectedClasses: classes,
        studentsData: globalStudentsData,
        timetableData: globalTimetableRows,
        action: 'generate',
        templateType: globalTimetableRows.isNotEmpty ? 'custom' : 'standard',
        outputPdfPath: outputPath,
      );
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (!isCancelled && await File(outputPath).exists()) {
        await OpenFile.open(outputPath);
      }
    } catch (e) {
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('⚠️ خطأ: $e')));
      }
    }
  }

  Widget _buildStudentsChecklist(List<dynamic> filteredStudents) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF374151)),
      ),
      child: filteredStudents.isEmpty
          ? const Center(
          child: Text('لا توجد نتائج مطابقة',
              style: TextStyle(color: Colors.grey, fontSize: 12)))
          : ListView.builder(
        itemCount: filteredStudents.length,
        itemBuilder: (_, idx) {
          final st =
          Map<String, dynamic>.from(filteredStudents[idx] as Map);
          final name =
          (st['full_name'] ?? st['name'] ?? '').toString();
          final cls = (st['class'] ?? '').toString();
          final code =
          (st['code'] ?? st['massar'] ?? '').toString();
          return CheckboxListTile(
            dense: true,
            value: _isStudentSelected(st),
            activeColor: const Color(0xFF10B981),
            title: Text(
              '${idx + 1}. $name',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'القسم: $cls  |  مسار: $code',
              style:
              const TextStyle(color: Colors.white60, fontSize: 10),
            ),
            onChanged: (_) => _toggleStudent(st),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredDocs = _documentCatalog.where((d) {
      if (_docFilterQuery.trim().isEmpty) return true;
      final q = _docFilterQuery.trim().toLowerCase();
      return d['title'].toString().toLowerCase().contains(q) ||
          d['category'].toString().toLowerCase().contains(q);
    }).toList();

    final currentDoc = _documentCatalog.firstWhere(
          (d) => d['type'] == _selectedDocType,
      orElse: () => _documentCatalog.first,
    );

    final allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final String safeSelectedClass =
    allClasses.contains(_selectedClass) ? _selectedClass : 'الكل';

    final filteredStudents =
    _filterStudentsList(_studentSearchQuery, safeSelectedClass);

    final bool isStudentList = (_selectedDocType == 'student_list_sheet');
    final bool isWeeklyAbsence = (_selectedDocType == 'weekly_absence_sheet');
    final bool isZeroGrade = (_selectedDocType == 'zero_grade_report');
    final bool needsTeacher = (_selectedDocType == 'disciplinary_report' ||
        _selectedDocType == 'collective_educational_report' ||
        _selectedDocType == 'zero_grade_report');
    final bool needsSecondaryDate =
    (_selectedDocType == 'interruption_notice' ||
        _selectedDocType == 'strikeoff_notice');
    final bool isDirectDoc = (_selectedDocType == 'blank_admission_permit' ||
        _selectedDocType == 'weekly_absence_sheet');
    final bool hasBlankButton = (!isDirectDoc &&
        _selectedDocType != 'student_code_slips' &&
        _selectedDocType != 'tuteur_code_slips');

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
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => Directionality(
                        textDirection: TextDirection.rtl,
                        child: AlertDialog(
                          backgroundColor: const Color(0xFF1F2937),
                          title: const Text('دليل بوابة مولد الوثائق',
                              style: TextStyle(color: Color(0xFF38BDF8))),
                          content: const Text(
                            'اختر المجلد ثم الوثيقة، وحدد الأقسام أو التلاميذ (أو اضغط مسافة Space للإضافة التلقائية) واضغط استخراج PDF أو نموذج فارغ.',
                            style:
                            TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('إغلاق'))
                          ],
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.menu_book,
                      size: 14, color: Colors.white),
                  label: const Text('الدليل',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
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
                      border:
                      Border.all(color: const Color(0xFF3B82F6), width: 1),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('ARJAN',
                                style: TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                            SizedBox(width: 3),
                            Icon(Icons.phone_in_talk,
                                size: 10, color: Color(0xFF34D399)),
                          ],
                        ),
                        SizedBox(height: 1),
                        Text('0706438755',
                            style: TextStyle(
                                color: Colors.white70,
                                fontSize: 9,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final path =
                    await WeeklyAbsenceBridgeService.buildSafeOutputPath(
                        '');
                    await OpenFile.open(path);
                  },
                  icon: const Icon(Icons.folder_shared,
                      size: 14, color: Colors.white),
                  label: const Text('مجلد الوثائق',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            ],
          ),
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
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                // 1. الترويسة الزرقاء الموحدة
                Container(
                  padding:
                  const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon:
                          const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('بوابة مولد الوثائق المدرسية',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                          const SizedBox(height: 3),
                          Text(
                            _regionInfo.isNotEmpty
                                ? '$_schoolName\n$_regionInfo'
                                : _schoolName,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFFE0E7FF),
                                height: 1.1),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.white),
                          onPressed: _loadSchoolInfo,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. خانة البحث الموحدة في الوثائق
                TextField(
                  controller: _docSearchController,
                  onChanged: (val) => setState(() => _docFilterQuery = val),
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText:
                    'ابحث عن وثيقة إدارية (إشعار، التزام، تقرير، فحص طبي، قن سري...)...',
                    labelStyle: const TextStyle(
                        color: Color(0xFFFDE047), fontSize: 12),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                    prefixIcon: const Icon(Icons.search,
                        color: Color(0xFF15803D), size: 18),
                    filled: true,
                    fillColor: const Color(0xFF1F2937),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                // 3. التقسيم المتجاوب + مجلدات قابلة للطي
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final bool isMobile = constraints.maxWidth < 720;

                      final Map<String, List<dynamic>> groupedDocs =
                      {};
                      for (final item in filteredDocs) {
                      final doc = Map<String, dynamic>.from(item as Map);
                      final cat = doc['category'].toString();
                      groupedDocs.putIfAbsent(cat, () => []).add(doc);
                      }

                      final Widget foldersPanel = Container(
                      decoration: BoxDecoration(
                      color: const Color(0xFF1F2937),
                      borderRadius: BorderRadius.circular(10),
                      ),
                      child: ListView(
                      shrinkWrap: isMobile,
                      physics: isMobile
                      ? const NeverScrollableScrollPhysics()
                          : null,
                      padding: const EdgeInsets.all(6),
                      children: groupedDocs.entries.map((entry) {
                      final String categoryName = entry.key;
                      final List<dynamic> docsInFolder =
                      entry.value;
                      final bool containsSelected = docsInFolder.any(
                      (d) => d['type'] == _selectedDocType);
                      final bool isExpanded =
                      _docFilterQuery.trim().isNotEmpty ||
                      _expandedCategories.contains(categoryName);

                      return Card(
                      color: const Color(0xFF111827),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(
                      color: containsSelected
                      ? const Color(0xFF15803D)
                          : const Color(0xFF374151),
                      ),
                      ),
                      child: Theme(
                      data: Theme.of(context).copyWith(
                      dividerColor: Colors.transparent),
                      child: ExpansionTile(
                      key: ValueKey(
                      'folder_${categoryName}_$isExpanded'),
                      initiallyExpanded: isExpanded,
                      onExpansionChanged: (open) {
                      setState(() {
                      if (open) {
                      _expandedCategories.add(categoryName);
                      } else {
                      _expandedCategories
                          .remove(categoryName);
                      }
                      });
                      },
                      leading: Icon(
                      isExpanded
                      ? Icons.folder_open
                          : Icons.folder,
                      color: const Color(0xFFFDE047),
                      size: 22,
                      ),
                      title: Text(
                      '$categoryName (${docsInFolder.length})',
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      ),
                      ),
                      childrenPadding:
                      const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      children: docsInFolder.map((doc) {
                      final bool isSelected =
                      doc['type'] == _selectedDocType;
                      return Container(
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                      color: isSelected
                      ? const Color(0xFF15803D)
                          : const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListTile(
                      dense: true,
                      leading: Icon(
                      doc['icon'] as IconData,
                      color: isSelected
                      ? Colors.white
                          : const Color(0xFF38BDF8),
                      size: 18,
                      ),
                      title: Text(
                      doc['title'].toString(),
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      ),
                      ),
                      onTap: () => setState(() {
                      _selectedDocType =
                      doc['type'].toString();
                      _expandedCategories.add(categoryName);
                      }),
                      ),
                      );
                      }).toList(),
                      ),
                      ),
                      );
                      }).toList(),
                      ),
                      );

                      final Widget configPanel = Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                      color: const Color(0xFF1F2937),
                      borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize:
                      isMobile ? MainAxisSize.min : MainAxisSize.max,
                      children: [
                      Row(
                      children: [
                      Icon(currentDoc['icon'] as IconData,
                      color: const Color(0xFFFDE047), size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                      child: Text(
                      '📌 إعداد واستخراج: ${currentDoc['title']}',
                      style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontWeight: FontWeight.bold,
                      fontSize: 14),
                      ),
                      ),
                      ],
                      ),
                      const Divider(color: Color(0xFF374151)),

                      if (isStudentList) ...[
                      TextField(
                      controller: _customTitleController,
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                      labelText: 'عنوان الورقة (يدوي)',
                      labelStyle: const TextStyle(
                      color: Color(0xFFFDE047), fontSize: 11),
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                      ),
                      ),
                      const SizedBox(height: 8),
                      ],

                      // حالة الغياب الأسبوعي: اختيار متعدد للأقسام
                      if (isWeeklyAbsence) ...[
                      Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                      Text(
                      'الأقسام المختارة: ${_selectedWeeklyClasses.length} من ${allClasses.length}',
                      style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                      ),
                      TextButton.icon(
                      onPressed: () => setState(() =>
                      _selectedWeeklyClasses
                          .addAll(allClasses)),
                      icon: const Icon(Icons.select_all,
                      size: 15, color: Color(0xFF38BDF8)),
                      label: const Text('تحديد الكل',
                      style: TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 11)),
                      ),
                      TextButton.icon(
                      onPressed: () => setState(
                      () => _selectedWeeklyClasses.clear()),
                      icon: const Icon(Icons.clear_all,
                      size: 15, color: Color(0xFFF87171)),
                      label: const Text('تفريغ',
                      style: TextStyle(
                      color: Color(0xFFF87171),
                      fontSize: 11)),
                      ),
                      ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                      color: const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                      color: const Color(0xFF374151)),
                      ),
                      child: allClasses.isEmpty
                      ? const Text('لا توجد أقسام مستوردة بعد',
                      style: TextStyle(color: Colors.grey))
                          : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: allClasses.map((cls) {
                      final bool isSel =
                      _selectedWeeklyClasses
                          .contains(cls);
                      return FilterChip(
                      label: Text(
                      cls,
                      style: TextStyle(
                      color: isSel
                      ? Colors.black
                          : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      ),
                      ),
                      selected: isSel,
                      selectedColor:
                      const Color(0xFF34D399),
                      checkmarkColor: Colors.black,
                      backgroundColor:
                      const Color(0xFF1F2937),
                      onSelected: (val) {
                      setState(() {
                      if (val) {
                      _selectedWeeklyClasses
                          .add(cls);
                      } else {
                      _selectedWeeklyClasses
                          .remove(cls);
                      }
                      });
                      },
                      );
                      }).toList(),
                      ),
                      ),
                      const SizedBox(height: 10),
                      ],

                      // حالة الوثائق المرتبطة بالتلاميذ
                      if (!isDirectDoc) ...[
                      DropdownButtonFormField<String>(
                      initialValue: safeSelectedClass,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF111827),
                      style: const TextStyle(
                      color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                      labelText: 'تصفية حسب القسم',
                      labelStyle: const TextStyle(
                      color: Color(0xFFFDE047), fontSize: 11),
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                      ),
                      items: ['الكل', ...allClasses]
                          .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(c,
                      overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (val) {
                      if (val != null) {
                      setState(() => _selectedClass = val);
                      }
                      },
                      ),
                      const SizedBox(height: 8),
                      TextField(
                      controller: _studentSearchController,
                      focusNode: _studentSearchFocusNode,
                      style: const TextStyle(
                      color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                      labelText: 'بحث سريع (اضغط Space للإضافة)',
                      labelStyle: const TextStyle(
                      color: Colors.white70, fontSize: 11),
                      prefixIcon: const Icon(Icons.search,
                      color: Color(0xFF38BDF8), size: 18),
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                      if (val.endsWith(' ') &&
                      val.trim().isNotEmpty) {
                      final matches = _filterStudentsList(
                      val.trim(), safeSelectedClass);
                      if (matches.isNotEmpty) {
                      final firstMatch =
                      Map<String, dynamic>.from(
                      matches.first as Map);
                      setState(() {
                      if (!_isStudentSelected(firstMatch)) {
                      _selectedStudents.add(firstMatch);
                      }
                      _studentSearchQuery = '';
                      _studentSearchController.clear();
                      });
                      _studentSearchFocusNode.requestFocus();
                      return;
                      }
                      }
                      setState(() =>
                      _studentSearchQuery = val.trim());
                      },
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                      Text(
                      'المحددون: ${_selectedStudents.length} تلميذ(ة)',
                      style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                      ),
                      TextButton.icon(
                      onPressed: () {
                      setState(() {
                      for (var st in filteredStudents) {
                      if (!_isStudentSelected(st)) {
                      _selectedStudents.add(st);
                      }
                      }
                      });
                      },
                      icon: const Icon(Icons.select_all,
                      size: 15, color: Color(0xFF38BDF8)),
                      label: const Text('تحديد الكل',
                      style: TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 11)),
                      ),
                      TextButton.icon(
                      onPressed: () => setState(
                      () => _selectedStudents.clear()),
                      icon: const Icon(Icons.clear_all,
                      size: 15, color: Color(0xFFF87171)),
                      label: const Text('تفريغ',
                      style: TextStyle(
                      color: Color(0xFFF87171),
                      fontSize: 11)),
                      ),
                      ],
                      ),
                      if (isMobile)
                      SizedBox(
                      height: 230,
                      child: _buildStudentsChecklist(
                      filteredStudents),
                      )
                      else
                      Expanded(
                      child: _buildStudentsChecklist(
                      filteredStudents),
                      ),
                      ] else if (!isWeeklyAbsence)
                      const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                      child: Text(
                      'هذا المطبوع جاهز للاستخراج المباشر بصيغة PDF.',
                      style: TextStyle(
                      color: Colors.white70, fontSize: 13),
                      ),
                      ),
                      ),

                      const SizedBox(height: 8),

                      if (needsTeacher) ...[
                      Builder(
                      builder: (_) {
                      final availableTeachers =
                      _getTeachersForClassAndDate(
                      safeSelectedClass, _noticeDate);
                      final validTeacher =
                      (_selectedTeacher.isNotEmpty &&
                      availableTeachers
                          .contains(_selectedTeacher))
                      ? _selectedTeacher
                          : null;
                      return Column(
                      children: [
                      DropdownButtonFormField<String>(
                      initialValue: validTeacher,
                      isExpanded: true,
                      dropdownColor:
                      const Color(0xFF111827),
                      style: const TextStyle(
                      color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                      labelText:
                      'الأستاذ(ة) (${availableTeachers.length})',
                      labelStyle: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 11),
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                      borderRadius:
                      BorderRadius.circular(8)),
                      ),
                      items: availableTeachers
                          .map((t) => DropdownMenuItem(
                      value: t,
                      child: Text(t,
                      overflow:
                      TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (val) => setState(() =>
                      _selectedTeacher = val ?? ''),
                      ),
                      if (isZeroGrade) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                      initialValue:
                      _selectedSemester.isEmpty
                      ? null
                          : _selectedSemester,
                      isExpanded: true,
                      dropdownColor:
                      const Color(0xFF111827),
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12),
                      decoration: InputDecoration(
                      labelText: 'الأسدوس',
                      labelStyle: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 11),
                      filled: true,
                      fillColor:
                      const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                      borderRadius:
                      BorderRadius.circular(8)),
                      ),
                      items: const [
                      DropdownMenuItem(
                      value: 'الأسدوس الأول',
                      child: Text('الأسدوس الأول')),
                      DropdownMenuItem(
                      value: 'الأسدوس الثاني',
                      child: Text('الأسدوس الثاني')),
                      ],
                      onChanged: (val) => setState(() =>
                      _selectedSemester = val ?? ''),
                      ),
                      ],
                      ],
                      );
                      },
                      ),
                      const SizedBox(height: 8),
                      ],

                      // صف التواريخ وأزرار الاستخراج
                      Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                      if (_selectedDocType !=
                      'blank_admission_permit')
                      InkWell(
                      onTap: () async {
                      final picked = await showDatePicker(
                      context: context,
                      initialDate: _noticeDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                      locale: const Locale('ar', 'MA'),
                      );
                      if (picked != null) {
                      setState(() => _noticeDate = picked);
                      }
                      },
                      child: Container(
                      padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                      color: const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                      color: const Color(0xFF38BDF8)),
                      ),
                      child: Text(
                      '📅 التاريخ: ${DateFormat('yyyy/MM/dd').format(_noticeDate)}',
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                      ),
                      ),
                      ),
                      if (needsSecondaryDate)
                      InkWell(
                      onTap: () async {
                      final picked = await showDatePicker(
                      context: context,
                      initialDate: _secondaryDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                      locale: const Locale('ar', 'MA'),
                      );
                      if (picked != null) {
                      setState(
                      () => _secondaryDate = picked);
                      }
                      },
                      child: Container(
                      padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                      color: const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                      color: const Color(0xFFF59E0B)),
                      ),
                      child: Text(
                      '${_selectedDocType == 'interruption_notice' ? 'تاريخ الانقطاع:' : 'تاريخ التشطيب:'} ${DateFormat('yyyy/MM/dd').format(_secondaryDate)}',
                      style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                      ),
                      ),
                      ),
                      if (hasBlankButton)
                      ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                      backgroundColor:
                      const Color(0xFF0284C7)),
                      onPressed: () =>
                      _generateDocument(isBlank: true),
                      icon: const Icon(Icons.edit_note,
                      size: 16, color: Colors.white),
                      label: const Text('نموذج فارغ (يدوي)',
                      style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold)),
                      ),
                      ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                      backgroundColor:
                      const Color(0xFF15803D)),
                      onPressed: () =>
                      _generateDocument(isBlank: false),
                      icon: const Icon(Icons.picture_as_pdf,
                      size: 16, color: Colors.white),
                      label: const Text('استخراج PDF',
                      style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold)),
                      ),
                      ],
                      ),
                      ],
                      ),
                      );

                      if (isMobile) {
                      return SingleChildScrollView(
                      child: Column(
                      children: [
                      foldersPanel,
                      const SizedBox(height: 10),
                      configPanel,
                      ],
                      ),
                      );
                      }

                      return Row(
                      children: [
                      Expanded(flex: 3, child: foldersPanel),
                      const SizedBox(width: 8),
                      Expanded(flex: 7, child: configPanel),
                      ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}