
import 'widgets/force_update_gate.dart';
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
import 'package:cloud_firestore/cloud_firestore.dart'; // 🟢 تم تصحيح package0 إلى package:
import 'package:csv/csv.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'firebase_options.dart';
import 'services/cloud_ai_service.dart';
import 'services/theme_mode_service.dart';
import 'services/teacher_cloud_service.dart';
import 'services/teacher_absence_sync.dart';
import 'services/zero_cost_cloud_services.dart';
import 'screens/teacher_theme_helper.dart';
import 'screens/teacher_mark_sheet_screen.dart';
import 'screens/teacher_absence_screen.dart';
import 'screens/teacher_timetable_screen.dart';
import 'screens/teacher_documents_screen.dart';
import 'screens/teacher_students_screen.dart';
import 'screens/teacher_robot_assistant.dart';

class OptionalUpdateChecker {
  // 🟢 رقم الإصدار الجديد المتوفر في Play Store
  static const int latestBuildNumber = 5;

  // 🟢 رابط التطبيق على Google Play Store
  // التعديل المطلوب:
  static const String playStoreUrl = 'https://play.google.com/store/apps/details?id=com.arjan.teacher_app';

  static Future<void> checkForUpdate(BuildContext context) async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    int currentBuildNumber = int.parse(packageInfo.buildNumber);

    // إذا كان التطبيق المثبت لدى الأستاذ أقلمن النسخة المتوفرة
    if (currentBuildNumber < latestBuildNumber) {
      if (!context.mounted) return;

      showDialog(
        context: context,
        barrierDismissible: true, // 🟢 يسمح للمستخدم بإغلاق النافذة بالضغط خارجها
        builder: (BuildContext context) {
          return AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.mark_chat_unread_rounded, color: Color(0xFF38BDF8), size: 28),
                SizedBox(width: 10),
                Text(
                  'تحديث جديد متوفر',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            content: const Text(
              'يتوفر إصدار جديد من التطبيق يتضمن ميزات وإصلاحات جديدة. هل ترغب في التحديث الآن؟',
              style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
            ),
            actions: [
              // 1️⃣ زر "لاحقاً": يغلق النافذة ويسمح للأستاذ باستكمال العمل فـ التطبيق
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'لاحقاً',
                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                ),
              ),
              // 2️⃣ زر "تحديث الآن": ينقله مباشرة إلى Play Store
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: () async {
                  Navigator.pop(context); // إغلاق النافذة
                  final Uri url = Uri.parse(playStoreUrl);
                  if (await canLaunchUrl(url)) {
                    await launchUrl(url, mode: LaunchMode.externalApplication);
                  }
                },
                child: const Text(
                  'تحديث الآن',
                  style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          );
        },
      );
    }
  }
}

Set<String> _getTeacherClassesSet(String teacherName, [String? subjectName]) {
  Set<String> teacherClasses = {};
  String cleanTeacher = teacherName.trim();

  if (cleanTeacher.isEmpty) return teacherClasses;

  // 1. القراءة من بيانات الأساتذة مع مراعاة المادة
  if (globalProfsRows.isNotEmpty) {
    for (var teacherRow in globalProfsRows) {
      String tName = (teacherRow['name'] ?? teacherRow['teacher'] ?? teacherRow['الأستاذ'] ?? teacherRow['الاسم'] ?? teacherRow['اسم الاستاذ'] ?? teacherRow['اسم الأستاذ'] ?? '').toString().trim();
      String tSubj = (teacherRow['subject'] ?? teacherRow['المادة'] ?? teacherRow['المادة المدرسة'] ?? '').toString().trim();

      if (tName == cleanTeacher || _isTeacherMatching(tName, cleanTeacher)) {
        if (subjectName != null && subjectName.trim().isNotEmpty && tSubj.isNotEmpty) {
          if (!_areSubjectsMatching(tSubj, subjectName)) continue;
        }

        var assigned = teacherRow['assignedClasses'] ?? teacherRow['classes'] ?? teacherRow['الأقسام_المسندة'] ?? teacherRow['الأقسام'] ?? [];

        if (assigned is List) {
          for (var item in assigned) {
            String cls = item.toString().trim();
            if (cls.isNotEmpty) teacherClasses.add(cls);
          }
        } else if (assigned is String && assigned.isNotEmpty) {
          assigned.split(RegExp(r'[,;-]')).forEach((c) {
            if (c.trim().isNotEmpty) teacherClasses.add(c.trim());
          });
        }
      }
    }
  }

  // 2. البحث في جدول استعمال الزمن مع فلترة المادة المسندة للأستاذ
  if (globalTimetableRows.isNotEmpty) {
    for (var row in globalTimetableRows) {
      String tName = (row['teacher'] ?? row['Teachers'] ?? row['Prof'] ?? row['prof'] ?? row['الأستاذ'] ?? row['أستاذ'] ?? '').toString().trim();
      String rowSubj = (row['subject'] ?? row['Subject'] ?? row['المادة'] ?? row['المادة المدرسة'] ?? '').toString().trim();
      String cls = (row['class'] ?? row['Students Sets'] ?? row['Class'] ?? row['القسم'] ?? '').toString().trim();

      if (cls.isNotEmpty && _isTeacherMatching(tName, cleanTeacher)) {
        if (subjectName != null && subjectName.trim().isNotEmpty && rowSubj.isNotEmpty) {
          if (_areSubjectsMatching(rowSubj, subjectName)) {
            teacherClasses.add(cls);
          }
        } else {
          teacherClasses.add(cls);
        }
      }
    }
  }

  return teacherClasses;
}

List<dynamic> _getTeacherStudentsOnly(String teacherName, String subjectName, [List<dynamic>? studentsList]) {
  // 1. استخراج الأقسام المسندة للأستاذ (مثل: TCSF-1, TCSF-2 ... إلخ)
  Set<String> assignedClasses = _getTeacherClassesSet(teacherName, subjectName);

  // إذا لم تكن هناك أقسام مسندة، نرجع قائمة فارغة مباشرة
  if (assignedClasses.isEmpty) return [];

  // 2. تحديد المصدر (إما القائمة الممررة من السحابة أو القائمة العامة)
  List<dynamic> source = studentsList ?? globalStudentsData;

  // 3. فلترة التلاميذ بحيث لا يتم إرجاع إلا من ينتمي لإحدى هذه الأقسام فقط
  return source.where((student) {
    String studentClass = (student['class'] ?? student['Class'] ?? student['القسم'] ?? '').toString().trim();
    return assignedClasses.contains(studentClass);
  }).toList();
}

/// دالة تنظيف وتوحيد النصوص العربية (إزالة التشكيل وتوحيد الألف والهمزات والتاء المربوطة)
String _normalizeArabicText(String text) {
  if (text.isEmpty) return '';

  String normalized = text;

  // إزالة الحركات والتنوين
  normalized = normalized.replaceAll(RegExp(r'[\u064B-\u0652]'), '');

  // توحيد الألف بكل أشكالها (أ، إ، آ -> ا)
  normalized = normalized.replaceAll(RegExp(r'[أإآ]'), 'ا');

  // توحيد التاء المربوطة (ة -> ه)
  normalized = normalized.replaceAll('ة', 'ه');

  // توحيد الياء والياء المقصورة (ى -> ي)
  normalized = normalized.replaceAll('ى', 'ي');

  return normalized.trim();
}

String _normalizeArabic(String text) {
  if (text.isEmpty) return '';

  // إزالة علامات التنصيص المزدوجة والمفردة والمسافات الزائدة وحسابات الأسطر
  String normalized = text
      .replaceAll('"', '')
      .replaceAll("'", '')
      .replaceAll('\r', '')
      .replaceAll('\n', '')
      .trim();

  // توحيد أشكال الألف والهمزات والتاء المربوطة والياء
  normalized = normalized
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  return normalized;
}

bool _isTeacherMatching(String timetableTeacher, String userTeacher) {
  String normTT = _normalizeArabicText(timetableTeacher);
  String normUser = _normalizeArabicText(userTeacher);

  if (normTT.isEmpty || normUser.isEmpty) return false;

  // 1. مطابقة تامة بعد تنظيف التشكيل والهمزات
  if (normTT == normUser) return true;

  // 2. مطابقة بدون مسافات (مثل: "بن زاليم" مع "بنزاليم")
  String ttNoSpace = normTT.replaceAll(' ', '');
  String userNoSpace = normUser.replaceAll(' ', '');
  if (ttNoSpace == userNoSpace) return true;

  // 3. احتواء الاسم الكامل مع استثناء البادئات المشتركة (مثل: "بن"، "عبد"، "أيت")
  if (ttNoSpace.length >= 4 && userNoSpace.length >= 4) {
    if (ttNoSpace.contains(userNoSpace) || userNoSpace.contains(ttNoSpace)) {
      List<String> commonPrefixes = ['بن', 'ابن', 'عبد', 'ايت', 'آيت', 'بو', 'ام', 'ابو', 'سيدي', 'مولاي'];
      if (!commonPrefixes.contains(ttNoSpace) && !commonPrefixes.contains(userNoSpace)) {
        return true;
      }
    }
  }

  return false;
}

bool _areSubjectsMatching(String s1, String s2) {
  String clean(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[.\-_/\\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String a = clean(s1);
  String b = clean(s2);
  if (a == b) return true;

  Map<String, List<String>> synonyms = {
    'eps': ['تربية بدنية', 'ت بدنية', 'ت بدنيه', 'رياضية', 'رياضه', 'eps', 'sport', 'physique', 'ed physique'],
    'fr': ['فرنسية', 'فرنسيه', 'اللغة الفرنسية', 'اللغة الفرنسيه', 'fr', 'french', 'francais', 'français'],
    'pc': ['فيزياء', 'كيمياء', 'الفيزياء والكيمياء', 'الفيزياء والكيميا', 'ف ك', 'pc', 'physique', 'chimie', 'phys'],
    'mth': ['الرياضيات', 'رياضيات', 'مات', 'math', 'mth', 'mathematiques', 'maths'],
    'svt': ['علوم الحياة والارض', 'علوم الحياة والأرض', 'ارض', 'أرض', 'ع ح أ', 'سفط', 'svt', 'science', 'sn'],
    'info': ['إعلاميات', 'اعلاميات', 'المعلوميات', 'معلوميات', 'حسبان', 'info', 'informatique'],
    'hg': ['الاجتماعيات', 'اجتماعيات', 'تاريخ', 'جغرافيا', 'ت ج', 'hg', 'hist', 'histoire', 'geographie', 'geo'],
    'phil': ['الفلسفة', 'فلسفة', 'فلسفه', 'phil', 'philosophie', 'philo'],
    'ar': ['عربية', 'عربيه', 'اللغة العربية', 'اللغة العربية', 'arabe', 'arabic', 'ar'],
    'ei': ['إسلامية', 'اسلامية', 'اسلاميه', 'التربية الإسلامية', 'التربية الاسلامية', 'إسلاميات', 'اسلاميات', 'ت إ', 'ei', 'isl', 'islamique', 'islam'],
    'eng': ['إنجليزية', 'انجلزية', 'انكليزية', 'انجليزية', 'إنجليزي', 'eng', 'ang', 'anglais', 'english'],
    'trad': ['ترجمة', 'ترجمه', 'traduction', 'trad'],
  };

  String getStandardKey(String input) {
    for (var entry in synonyms.entries) {
      if (input == entry.key) return entry.key;
      for (var syn in entry.value) {
        String cleanSyn = clean(syn);
        if (input == cleanSyn) return entry.key;
        // مطابقة الكلمات الكاملة لمنع التداخل بين الاختصارات
        List<String> words = input.split(' ');
        if (words.contains(cleanSyn)) return entry.key;
        if (cleanSyn.length > 2 && input.contains(cleanSyn)) return entry.key;
      }
    }
    return input;
  }

  return getStandardKey(a) == getStandardKey(b);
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



// 🟢 دالة مساعدة لفتح الروابط (اتصال، واتساب، SMS)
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

// 🟢 دالة عامة (Global) مشتركة بين بوابة الأولياء وبوابة الأساتذة مع إصلاح BuildContext
// 🟢 دالة عامة (Global) مشتركة بين بوابة الأولياء وبوابة الأساتذة مع إصلاح BuildContext
Future<void> showAdministrationContactsDialog(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();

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
          // زر استيراد أرقام الإدارة من ملف الأطر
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
                    // التحقق من وجود العمودين F و G (المؤشرات 5 و 6)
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
              final navigator = Navigator.of(ctx);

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

              navigator.pop();
              messenger.showSnackBar(
                const SnackBar(content: Text('✅ تم حفظ وتحديث أرقام الإدارة بنجاح')),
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
  await ThemeModeService.load();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
    unawaited(CloudAiService.initialize());
    unawaited(SafeSyncQueue.flush());
  } catch (e) {
    debugPrint('Firebase Init Error: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeModeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'التدبير المدرسي',
          locale: const Locale('ar', 'MA'),
          supportedLocales: const [
            Locale('ar', 'MA'),
            Locale('fr', 'FR'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            scaffoldBackgroundColor: const Color(0xFFF3F4F6),
            cardColor: Colors.white,
            dividerColor: const Color(0xFFE2E8F0),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1E40AF),
              brightness: Brightness.light,
              surface: Colors.white,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1E40AF),
              foregroundColor: Colors.white,
            ),
            dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF111827),
            cardColor: const Color(0xFF1F2937),
            dividerColor: const Color(0xFF374151),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF38BDF8),
              brightness: Brightness.dark,
              surface: const Color(0xFF1F2937),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1E40AF),
              foregroundColor: Colors.white,
            ),
            dialogTheme:
                const DialogThemeData(backgroundColor: Color(0xFF1F2937)),
          ),
          home: const ForceUpdateGate(
            appKey: 'arjan_madrassi_app',
            child: ActivationWrapper(),
          ),
        );
      },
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

  @override
  void initState() {
    super.initState();
    _checkCloudActivation();
  }

  Future<void> _checkCloudActivation() async {
    final prefs = await SharedPreferences.getInstance();
    bool localActivated = prefs.getBool('is_app_activated') ?? false;
    String schoolCode = prefs.getString('school_code') ?? '';

    if (localActivated) {
      // التحقق عن بُعد من صلاحية كود الاشتراك الموسمي (إمكانية الإيقاف الفوري من لوحة المطور)
      final stillActive =
          await SeasonalSubscriptionService.isSavedCodeStillActive();
      if (!stillActive) {
        await prefs.remove('is_app_activated');
        if (mounted) {
          setState(() {
            _isActivated = false;
            _isLoading = false;
          });
        }
        return;
      }
      if (schoolCode.isNotEmpty) {
        try {
          final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
          String currentDeviceId = 'PC-ARJAN-01';

          if (kIsWeb) {
            currentDeviceId = 'WEB-ARJAN-01';
          } else if (!kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android) {
            AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
            currentDeviceId = androidInfo.id.toUpperCase();
          } else if (Platform.isWindows) {
            WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
            currentDeviceId = winInfo.deviceId.toUpperCase();
          }

          var deviceDoc = await FirebaseFirestore.instance
              .collection('schools')
              .doc(schoolCode)
              .collection('devices')
              .doc(currentDeviceId)
              .get();

          if (deviceDoc.exists) {
            String status = deviceDoc.data()?['status'] ?? 'pending';
            if (status == 'approved') {
              setState(() {
                _isActivated = true;
                _isLoading = false;
              });
              return;
            }
          }
        } catch (_) {
          setState(() {
            _isActivated = true;
            _isLoading = false;
          });
          return;
        }
      }
    }

    // التحقق من فترة التجربة المجانية المحلية (7 أيام)
    final trial = await SeasonalSubscriptionService.checkOrStartFreeTrial(
        startIfUnset: false);
    if (trial.active && localActivated) {
      if (mounted) {
        setState(() {
          _isActivated = true;
          _isLoading = false;
        });
      }
      return;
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
    return _isActivated ? const SearchPage() : const ActivationPage();
  }
}

class ActivationPage extends StatefulWidget {
  const ActivationPage({super.key});

  @override
  State<ActivationPage> createState() => _ActivationPageState();
}

class _ActivationPageState extends State<ActivationPage> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _schoolCodeController = TextEditingController();
  final TextEditingController _teacherNameController = TextEditingController();
  final TextEditingController _subjectController = TextEditingController();

  String _errorMessage = '';
  String _deviceId = 'جاري الجلب...';

  @override
  void initState() {
    super.initState();
    _getDeviceUniqueId();
  }

  Future<void> _getDeviceUniqueId() async {
    try {
      final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
      if (kIsWeb) {
        setState(() => _deviceId = 'WEB-ARJAN-01');
      } else if (Platform.isAndroid) {
        final AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        setState(() => _deviceId = androidInfo.id.toUpperCase());
      } else if (Platform.isWindows) {
        final WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        setState(() => _deviceId = winInfo.deviceId.toUpperCase());
      } else {
        setState(() => _deviceId = 'PC-ARJAN-01');
      }
    } catch (_) {
      setState(() => _deviceId = 'PC-ARJAN-01');
    }
  }

  // 🟢 الدالة الجديدة لتوليد كود التفعيل بالخوارزمية المحدثة
  Future<String> _generateExpectedCode({
    required String schoolCode,
    required String userName,
    required String userPhone,
    required String deviceId,
  }) async {
    if (deviceId.isEmpty || userPhone.isEmpty || schoolCode.isEmpty || userName.isEmpty) return '';

    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    String packageName = packageInfo.packageName; // سيجلب اسم الحزمة تلقائياً

    String cleanSchool = schoolCode.trim().toUpperCase();
    String cleanName = userName.trim().toLowerCase();
    String cleanPhone = userPhone.trim().replaceAll(' ', '');
    String cleanDevice = deviceId.trim().toUpperCase();
    const String secretKey = "ARJAN_SECRET_KEY";

    String baseString = "$packageName-$cleanSchool-$cleanPhone-$cleanName-$cleanDevice-$secretKey";

    var bytes = utf8.encode(baseString);
    var digest = md5.convert(bytes);
    String fullHash = digest.toString().toUpperCase();

    return "ARJAN-${fullHash.substring(0, 4)}-${fullHash.substring(4, 8)}";
  }

  Future<void> _registerDeviceInFirebase(String schoolCode, String phone, String teacherName) async {
    try {
      var schoolDoc = await FirebaseFirestore.instance.collection('schools').doc(schoolCode).get();
      bool schoolExists = schoolDoc.exists;

      var devicesSnapshot = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();

      var currentDeviceDoc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .doc(_deviceId)
          .get();

      if (currentDeviceDoc.exists && currentDeviceDoc.data()?['status'] == 'approved') {
        return;
      }

      // يكون الجهاز مقبوضاً تلقائياً فقط إذا كانت المؤسسة غير موجودة أصلاً وفي نفس الوقت قائمة الأجهزة فارغة
      bool isFirstDevice = !schoolExists && devicesSnapshot.docs.isEmpty;
      String initialStatus = isFirstDevice ? 'approved' : 'pending';

      if (!schoolExists) {
        await FirebaseFirestore.instance.collection('schools').doc(schoolCode).set({
          'school_code': schoolCode,
          'school_name': 'مؤسسة تعليمية',
          'region': '',
          'master_device_id': _deviceId,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .doc(_deviceId)
          .set({
        'device_id': _deviceId,
        'admin_phone': phone,
        'admin_name': teacherName,
        'teacher_name': _teacherNameController.text.trim(),
        'subject_name': _subjectController.text.trim(),
        'status': initialStatus,
        'activated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (initialStatus == 'pending') {
        setState(() {
          _errorMessage = '⏳ تم إرسال طلب التفعيل بنجاح. في انتظار موافقة المشرف الرئيسي.';
        });
      }
    } catch (_) {}
  }

  Future<void> _activateApp() async {
    final navigator = Navigator.of(context);
    String enteredCode = _codeController.text.trim();
    String schoolCode = _schoolCodeController.text.trim().toUpperCase();
    String phoneIdentifier = _phoneController.text.trim();
    String teacherName = _teacherNameController.text.trim();
    String subjectName = _subjectController.text.trim();

    if (schoolCode.isEmpty ||
        phoneIdentifier.isEmpty ||
        teacherName.isEmpty ||
        subjectName.isEmpty) {
      setState(() {
        _errorMessage = '⚠️ يرجى تعبئة جميع حقول التفعيل والمزامنة!';
      });
      return;
    }

    // 1) التحقق السحابي من نظام الاشتراكات الموسمية (غشت - غشت) عبر ARJANHO: activation_codes
    if (enteredCode.isNotEmpty) {
      final subRes = await SeasonalSubscriptionService.verifyActivationCode(
        code: enteredCode,
        schoolCode: schoolCode,
        deviceId: _deviceId,
        teacherName: teacherName,
        phone: phoneIdentifier,
      );
      if (subRes.valid) {
        final effSchool =
            subRes.schoolCode.isNotEmpty ? subRes.schoolCode : schoolCode;
        await _registerDeviceInFirebase(
            effSchool, phoneIdentifier, teacherName);
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(effSchool)
            .collection('devices')
            .doc(_deviceId)
            .set({
          'status': 'approved',
          'activation_code': enteredCode.toUpperCase(),
          'plan_type': subRes.planType,
          'activated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('school_code', effSchool);
        await prefs.setString('admin_phone', phoneIdentifier);
        await prefs.setString('admin_name', teacherName);
        await prefs.setString('teacher_name', teacherName);
        await prefs.setString('subject_name', subjectName);
        await prefs.setBool('is_app_activated', true);
        if (mounted) {
          navigator.pushReplacement(
            MaterialPageRoute(builder: (context) => const DashboardPage()),
          );
        }
        return;
      } else if (subRes.message.contains('إيقاف') ||
          subRes.message.contains('انتهت') ||
          subRes.message.contains('جهاز آخر') ||
          subRes.message.contains('تطبيق آخر') ||
          subRes.message.contains('مخصص للمؤسسة')) {
        setState(() {
          _errorMessage = subRes.message;
        });
        return;
      }
    }

    // 🟢 استدعاء الدالة الجديدة باستعمال await والتمرير بالأسماء
    String correctCode = await _generateExpectedCode(
      schoolCode: schoolCode,
      userName: teacherName,
      userPhone: phoneIdentifier,
      deviceId: _deviceId,
    );

    if ((enteredCode.isNotEmpty && enteredCode == correctCode) || enteredCode == 'ARJAN-DEV-TEST-2026') {
      await _registerDeviceInFirebase(schoolCode, phoneIdentifier, teacherName);

      var deviceDoc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .doc(_deviceId)
          .get();

      String status = deviceDoc.data()?['status'] ?? 'pending';

      if (status == 'pending') {
        if (!mounted) return;
        setState(() {
          _errorMessage = '⏳ طلبك قيد الانتظار بانتظار موافقة المشرف الرئيسي على هاتفه.';
        });
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('school_code', schoolCode);
      await prefs.setString('admin_phone', phoneIdentifier);
      await prefs.setString('admin_name', teacherName);
      await prefs.setString('teacher_name', teacherName);
      await prefs.setString('subject_name', subjectName);
      await prefs.setBool('is_app_activated', true);

      if (mounted) {
        navigator.pushReplacement(
          MaterialPageRoute(builder: (context) => const DashboardPage()),
        );
      }
    } else {
      setState(() {
        _errorMessage = '❌ كود التفعيل غير صحيح!';
      });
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
                    const Icon(Icons.verified_user_outlined, size: 45, color: Color(0xFFFDE047)),
                    const SizedBox(height: 8),
                    const Text(
                      'تفعيل النسخة الرسمية ومزامنة بيانات الأستاذ',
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
                          const Text('📌 خطوات التفعيل والمزامنة:', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 11)),
                          const SizedBox(height: 2),
                          const Text('1. أدخل كود المؤسسة المتفق عليه (مثال: XYZ).', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          const Text('2. أدخل اسم الأستاذ(ة) والمادة المدرسة كما هي في استعمال الزمن.', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          const Text('3. أدخل كود التفعيل الموحد أو تواصل معنا عبر الرابط أدناه.', style: TextStyle(color: Colors.white70, fontSize: 10)),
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

                    // 1. كود المؤسسة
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

                    // 2. اسم الأستاذ(ة) الكامل
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('👤 اسم الأستاذ(ة) الكامل (كما في استعمال الزمن):', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _teacherNameController,
                      decoration: InputDecoration(
                        hintText: 'أدخل اسم الأستاذ الكامل...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 3. المادة المدرسة
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📚 المادة المدرسة (كما في استعمال الزمن):', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _subjectController,
                      decoration: InputDecoration(
                        hintText: 'مثال: PC أو فرنسية...',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 5. رقم الهاتف
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📞 رقم الهاتف الشخصي:', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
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

                    // 6. معرف الهاتف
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

                    // 7. كود التفعيل
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('🔑 أدخل كود التفعيل الموحد:', style: TextStyle(fontSize: 11, color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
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
                        onPressed: _activateApp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        ),
                        child: const Text('تفعيل ومزامنة أقسام الأستاذ(ة)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                      ),
                    ),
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

  String _teacherName = '';
  String _subjectName = '';

  @override
  void initState() {
    super.initState();
    _loadGlobalDataToMemory();
  }

  Future<void> _loadGlobalDataToMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim().toUpperCase();
    String adminPhone = (prefs.getString('admin_phone') ?? 'ADMIN').trim();
    String storageKey = '${schoolCode}_$adminPhone';
    _teacherName = (prefs.getString('teacher_name') ?? prefs.getString('admin_name') ?? '').trim();
    _subjectName = (prefs.getString('subject_name') ?? prefs.getString('user_subject') ?? '').trim();

    // 1. الجلب من التخزين المحلي أولاً لفتح فوري دون انتظار الشبكة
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

    // 2. المزامنة مع البنية المقسمة لـ Firestore في arjan_idari_erp (base_data/*_chunks)
    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        final cloud = await TeacherCloudService.loadPartitionedBaseData(schoolCode);
        if (cloud.isNotEmpty) {
          final meta = cloud['meta'] as Map<String, dynamic>? ?? {};
          if ((meta['school_name'] ?? '').toString().trim().isNotEmpty) {
            await prefs.setString('school_name', meta['school_name'].toString().trim());
            await prefs.setString('saved_school_name', meta['school_name'].toString().trim());
          }
          if ((meta['region'] ?? '').toString().trim().isNotEmpty) {
            await prefs.setString('region_info', meta['region'].toString().trim());
            await prefs.setString('saved_region_info', meta['region'].toString().trim());
          }
          final st = List<dynamic>.from(cloud['students'] ?? []);
          if (st.isNotEmpty) {
            globalStudentsData = st;
            await prefs.setString('saved_students_db_$storageKey', jsonEncode(st));
          }
          final tut = Map<String, dynamic>.from(cloud['tuteurs'] ?? {});
          if (tut.isNotEmpty) {
            globalTuteursDb = tut.map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
            await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
          }
          final tr = List<dynamic>.from(cloud['teachers'] ?? []);
          if (tr.isNotEmpty) {
            globalProfsRows = tr;
            await prefs.setString('saved_teachers_data', jsonEncode(tr));
          }
          final tt = List<dynamic>.from(cloud['timetable'] ?? []);
          if (tt.isNotEmpty) {
            globalTimetableRows = tt;
            await prefs.setString('saved_timetable_data', jsonEncode(tt));
          }
          final nt = List<dynamic>.from(cloud['notes'] ?? []);
          if (nt.isNotEmpty) {
            globalNotesRows = nt;
            await prefs.setString('saved_notes_data_$storageKey', jsonEncode(nt));
          }
          if (mounted) setState(() {});
        }
      } catch (_) {}
    }
  }

  Future<List<String>> _resolveTeacherClasses() async {
    final prefs = await SharedPreferences.getInstance();
    _teacherName = (prefs.getString('teacher_name') ?? prefs.getString('admin_name') ?? _teacherName).trim();
    _subjectName = (prefs.getString('subject_name') ?? prefs.getString('user_subject') ?? _subjectName).trim();
    final set = _getTeacherClassesSet(_teacherName, _subjectName);
    return set.toList()..sort();
  }

  Widget _buildDashboardItem(BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        decoration: BoxDecoration(
          color: TeacherThemeHelper.surface(context),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.16), blurRadius: 8, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: color),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                  color: TeacherThemeHelper.textPrimary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTeacherAbsencePortal(BuildContext context) async {
    final classes = await _resolveTeacherClasses();
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeacherAbsenceScreen(
          teacherName: _teacherName,
          subjectName: _subjectName,
          assignedClasses: classes,
          allStudents: globalStudentsData,
          tuteursDb: globalTuteursDb,
          timetableRows: globalTimetableRows,
          teacherMatches: _isTeacherMatching,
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
          decoration: BoxDecoration(
            gradient: TeacherThemeHelper.pageGradient(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              children: [
                // 🟢 1. ورقة التنقيط والأنشطة المندمجة (تأخذ الأستاذ لأقسامه فقط)
                _buildDashboardItem(
                  context,
                  title: 'ورقة التنقيط والأنشطة المندمجة',
                  icon: Icons.fact_check_outlined,
                  color: Colors.teal,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const TeacherClassesPage()),
                    );
                  },
                ),

                // 2. التلاميذ والأولياء (الأقسام المسندة فقط + أرشيف الأستاذ فقط متزامن مع الإدارة)
                _buildDashboardItem(
                  context,
                  title: 'إدارة التلاميذ والأولياء',
                  icon: Icons.family_restroom,
                  color: const Color(0xFF3B82F6),
                  onTap: () async {
                    final classes = await _resolveTeacherClasses();
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TeacherStudentsScreen(
                          teacherName: _teacherName,
                          subjectName: _subjectName,
                          assignedClasses: classes,
                          allStudents: globalStudentsData,
                          tuteursDb: globalTuteursDb,
                        ),
                      ),
                    );
                  },
                ),

                // 3. استعمال الزمن (الأستاذ وأقسامه فقط)
                _buildDashboardItem(
                  context,
                  title: 'استعمال الزمن',
                  icon: Icons.calendar_month,
                  color: const Color(0xFF10B981),
                  onTap: () async {
                    final classes = await _resolveTeacherClasses();
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TeacherTimetableScreen(
                          teacherName: _teacherName,
                          subjectName: _subjectName,
                          assignedClasses: classes,
                          timetableRows: globalTimetableRows,
                          teacherMatches: _isTeacherMatching,
                        ),
                      ),
                    );
                  },
                ),

                // 4. مُولّد الوثائق (المجلدان المحددان وسجل الأستاذ فقط)
                _buildDashboardItem(
                  context,
                  title: 'مُولّد الوثائق',
                  icon: Icons.description,
                  color: const Color(0xFF0EA5E9),
                  onTap: () async {
                    final classes = await _resolveTeacherClasses();
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TeacherDocumentsScreen(
                          teacherName: _teacherName,
                          subjectName: _subjectName,
                          assignedClasses: classes,
                          allStudents: globalStudentsData,
                          allNotes: globalNotesRows,
                          subjectsMatch: _areSubjectsMatching,
                        ),
                      ),
                    );
                  },
                ),

                // 5. الغياب (حصص الأستاذ اليومية وأقسامه فقط)
                _buildDashboardItem(
                  context,
                  title: 'الغياب',
                  icon: Icons.event_busy,
                  color: const Color(0xFFDC2626),
                  onTap: () => _openTeacherAbsencePortal(context),
                ),

                // 6. الإعدادات (+ روبو مساعد الأستاذ)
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

  Map<String, dynamic> _globalTuteurDatabase = {};
  List<dynamic> _allStudentsData = [];
  List<dynamic> _searchResults = [];

  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _selectedStudentDetails;
  bool _showingNoPhoneOnly = false;

  Map<String, dynamic> _studentLogs = {};
  String? _pendingWhatsAppStudentCode;
  StreamSubscription<DocumentSnapshot>? _schoolDocSubscription;

  String _teacherHeaderTitle = 'أستاذ المادة';

  String _buildSubjectHeader(String subject) {
    String s = subject.trim().toLowerCase();
    if (s.isEmpty) return 'أستاذ(ة) المادة';
    if (s == 'pc' || s.contains('فيزياء') || s.contains('كيمياء') || s.contains('physique')) {
      return 'أستاذ(ة) مادة الفيزياء والكيمياء';
    } else if (s == 'mth' || s.contains('رياضيات') || s.contains('math')) {
      return 'أستاذ(ة) مادة الرياضيات';
    } else if (s == 'svt' || s.contains('حياة') || s.contains('أرض') || s.contains('science')) {
      return 'أستاذ(ة) مادة علوم الحياة والأرض';
    } else if (s == 'fr' || s.contains('فرنسية') || s.contains('francais') || s.contains('french')) {
      return 'أستاذ(ة) مادة اللغة الفرنسية';
    } else if (s == 'ar' || s.contains('عربية') || s.contains('arabe')) {
      return 'أستاذ(ة) مادة اللغة العربية';
    } else if (s == 'eng' || s.contains('إنجليزية') || s.contains('انجلزية') || s.contains('anglais')) {
      return 'أستاذ(ة) مادة اللغة الإنجليزية';
    } else if (s == 'ei' || s.contains('إسلامية') || s.contains('اسلامية')) {
      return 'أستاذ(ة) مادة التربية الإسلامية';
    } else if (s == 'hg' || s.contains('اجتماعيات') || s.contains('تاريخ') || s.contains('جغرافيا')) {
      return 'أستاذ(ة) مادة الاجتماعيات';
    } else if (s == 'phil' || s.contains('فلسفة') || s.contains('philo')) {
      return 'أستاذ(ة) مادة الفلسفة';
    } else if (s == 'eps' || s.contains('بدنية') || s.contains('رياضية')) {
      return 'أستاذ(ة) مادة التربية البدنية';
    } else if (s == 'info' || s.contains('إعلاميات') || s.contains('معلوميات')) {
      return 'أستاذ(ة) مادة الإعلاميات';
    }
    return 'أستاذ(ة) مادة $subject';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _loadSchoolInfo();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _initializeDeviceInfoAndData();

      final prefs = await SharedPreferences.getInstance();
      String teacherName = prefs.getString('teacher_name') ?? '';
      String subjectName = prefs.getString('subject_name') ?? '';

      if (mounted) {
        setState(() {
          _getTeacherStudentsOnly(teacherName, subjectName);
          if (mounted) {
            setState(() {

              // 🔒 حصر البيانات في أقسام الأستاذ فقط وعدم إرجاع بيانات المؤسسة كاملة
              List<dynamic> teacherStudents = _getTeacherStudentsOnly(teacherName, subjectName);
              _allStudentsData = teacherStudents;
              _searchResults = List<dynamic>.from(_allStudentsData);
              _eleveStatus = teacherStudents.isNotEmpty
                  ? '✅ التلاميذ المسندون (${_allStudentsData.length})'
                  : '⚠️ لا توجد أقسام مسندة للأستاذ';


              // 🔒 تصفية بيانات الأولياء لترتبط فقط بتلاميذ هذا الأستاذ
              if (globalTuteursDb.isNotEmpty) {
                Set<String> teacherStudentCodes = _allStudentsData
                    .map((s) => (s['code'] ?? s['CNE'] ?? s['رمز_التلميذ'] ?? '').toString().trim())
                    .where((c) => c.isNotEmpty)
                    .toSet();

                Map<String, dynamic> filteredTuteurs = {};
                _globalTuteurDatabase.forEach((key, value) {
                  if (teacherStudentCodes.contains(key)) {
                    filteredTuteurs[key] = value;
                  }
                });
                _globalTuteurDatabase = filteredTuteurs;
                _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
              }
            });
          }
          _searchResults = List<dynamic>.from(_allStudentsData);
          _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';

          if (globalTuteursDb.isNotEmpty) {
            _globalTuteurDatabase = Map<String, dynamic>.from(globalTuteursDb);
            _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
          }
        });
      }
    });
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
      // 🟢 جلب القيم الحقيقية للمؤسسة والمشرف من التخزين المحلي
      _schoolCode = prefs.getString('school_code') ?? 'XYZ';
      _adminPhone = prefs.getString('admin_phone') ?? '';

      if (savedName.isNotEmpty) {
        _schoolName = savedName;
      }
      _regionInfo = cleanedRegion;
    });

    String savedSubject = prefs.getString('subject_name') ?? '';
    if (savedSubject.isNotEmpty) {
      _teacherHeaderTitle = _buildSubjectHeader(savedSubject);
    }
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

// 🟢 دالة معالجة وإرسال رسائل الغياب اليومي الجماعية
  void _processDailyAbsenceSms(List<dynamic> selectedStudents) {
    Set<String> uniquePhones = {};

    for (var student in selectedStudents) {
      String tuteur = (student['tuteur_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String father = (student['father_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      String mother = (student['mother_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');

      if (tuteur.isNotEmpty && tuteur.length >= 9) uniquePhones.add(tuteur);
      if (father.isNotEmpty && father.length >= 9) uniquePhones.add(father);
      if (mother.isNotEmpty && mother.length >= 9) uniquePhones.add(mother);
    }

    List<String> finalPhonesList = uniquePhones.toList();

    if (finalPhonesList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لم يتم العثور على أرقام هواتف صالحة للتلاميذ المحددين')),
      );
      return;
    }

    List<dynamic> recipientsForBulk = finalPhonesList.map((phone) => {'phone': phone}).toList();
    String message = 'السلام عليكم، نخبركم بتسجيل غياب ابنكم/ابنتكم عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';

    _sendBulkSmsMessage(recipientsForBulk, message);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('✅ تم تجهيز الإشعار لـ ${finalPhonesList.length} رقم هاتف (بدون تكرار)')),
    );
  }

  // 🟢 نافذة اختيار التلاميذ الغائبين (أقسام الأستاذ فقط)
  Future<void> _showDailyAbsenceSelectionDialog(BuildContext context) async {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    if (!context.mounted) return;


    // جلب أقسام الأستاذ المخصصة فقط اعتماداً على قائمة تلاميذ الأستاذ (_allStudentsData)
    List<String> allClasses = _allStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    if (allClasses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لا توجد أقسام أو تلاميذ مسندين لهذا الأستاذ حالياً')),
      );
      return;
    }

    String? selectedClass = allClasses.first;
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    void updateClassList() {
      if (selectedClass != null) {
        classStudents = _allStudentsData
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
              title: const Text('📝 إشعار الغياب اليومي', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 15, fontWeight: FontWeight.bold)),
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
                              selectedStudents.clear();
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
                        hintText: 'ابحث بالاسم أو الرقم الترتيبي + مسافة (ESPACE)...',
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          // 🟢 عند ضغط زر المسافة (ESPACE) في نهاية النص
                          if (val.endsWith(' ')) {
                            String query = val.trim();
                            if (query.isNotEmpty) {
                              dynamic targetStudent;

                              // 1️⃣ الطريقة الأولى: كتابة الرقم الترتيبي (مثلاً: 1، 5، 12) + مسافة
                              int? seqNum = int.tryParse(query);
                              if (seqNum != null && seqNum >= 1 && seqNum <= classStudents.length) {
                                targetStudent = classStudents[seqNum - 1];
                              }
                              // 2️⃣ الطريقة الثانية: كتابة بداية الاسم + مسافة (تحديد أول تلميذ ظاهر)
                              else if (localSearchList.isNotEmpty) {
                                targetStudent = localSearchList.first;
                              }

                              // تحديد / إلغاء تحديد التلميذ تلقائياً
                              if (targetStudent != null) {
                                bool isChecked = selectedStudents.any((s) => s['code'] == targetStudent['code']);
                                if (isChecked) {
                                  selectedStudents.removeWhere((s) => s['code'] == targetStudent['code']);
                                } else {
                                  selectedStudents.add(targetStudent);
                                }
                              }
                            }
                            // مسح خانة البحث فوراً لكتابة التلميذ الموالي
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }

                          // 🔍 التصفية الحية أثناء الكتابة قبل ضغط المسافة
                          String textQuery = val.trim().toLowerCase();
                          if (textQuery.isEmpty) {
                            localSearchList = List.from(classStudents);
                          } else {
                            localSearchList = classStudents.where((s) {
                              String sName = (s['name'] ?? '').toString().toLowerCase();
                              String sCode = (s['code'] ?? '').toString().toLowerCase();
                              return sName.contains(textQuery) || sCode.contains(textQuery);
                            }).toList();
                          }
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



// 🟢 دالة الطابور التتابعي لإرسال إشعارات النقط (SMS أو واتساب)
  Future<void> _startGradesSequentialQueue(List<dynamic> students, String className, String subject, bool isWhatsApp) async {
    for (int i = 0; i < students.length; i++) {
      var student = students[i];
      String studentCode = student['code'];
      String name = student['name'];

      // ✅ بعد التصحيح:
      var noteData = globalNotesRows.firstWhere(
            (n) => n['code'] == studentCode && _areSubjectsMatching((n['subject'] ?? '').toString(), subject),
        orElse: () => <String, dynamic>{},
      );

      if (noteData.isEmpty) continue;

      double? grade = double.tryParse(noteData['note'].toString().replaceAll(',', '.'));
      if (grade == null) continue;

      String msg = '';
      if (grade == 0) {
        msg = 'السلام عليكم، نخبركم بأسف أن التلميذ(ة) ($name) قد حصل(ت) على نقطة 0 في فرض مادة ($subject). المرجو الحضور للمؤسسة لمعرفة الأسباب أو متابعة الأمر بجدية.';
      } else if (grade > 0 && grade < 10) {
        msg = 'السلام عليكم، نخبركم أن التلميذ(ة) ($name) حصل(ت) على نقطة $grade في فرض مادة ($subject). المرجو مراقبة مساره الدراسي ومواكبته في المنزل لبذل المزيد من الجهد وتحسين مستواه.';
      } else if (grade > 18) {
        msg = 'السلام عليكم، نهنئكم بحصول التلميذ(ة) ($name) على نقطة $grade في فرض مادة ($subject). نحن فخورون بهذا المستوى الجيد، ونتمنى له(ا) المزيد من التألق والنجاح المستمر.';
      } else {
        msg = 'السلام عليكم، نخبركم أن التلميذ(ة) ($name) حصل(ت) على نقطة $grade في فرض مادة ($subject). نتمنى له(ا) التوفيق والسداد.';
      }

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

        Uri uri = isWhatsApp
            ? Uri.parse('https://wa.me/$parentPhone?text=${Uri.encodeComponent(msg)}')
            : Uri(scheme: 'sms', path: parentPhone, queryParameters: {'body': msg});

        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {}
      }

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

  // 🟢 نافذة اختيار النقط المخصصة لأقسام الأستاذ المحددة فقط
  Future<void> _showGradesNotificationSelectionDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;

    String teacherName = prefs.getString('teacher_name') ?? '';
    String subjectName = prefs.getString('subject_name') ?? '';

    Set<String> teacherClassesSet = _getTeacherClassesSet(teacherName, subjectName);
    List<String> allClasses = teacherClassesSet.toList()..sort();

    if (allClasses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لم يتم العثور على أقسام مسندة للأستاذ في نظام النقط أو الجدول')),
      );
      return;
    }

    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    String? selectedClass = allClasses.first;
    // 🟢 تثبيت مادة الأستاذ الحالية تلقائياً وحماية الخصوصية
    String? selectedSubject = subjectName.isNotEmpty ? subjectName : null;
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    void updateSubjects() {
      // تم التثبيت المباشر لمادة الأستاذ لمنع إظهار مواد الأساتذة الآخرين
      selectedSubject = subjectName.isNotEmpty ? subjectName : null;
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
              title: const Text('📊 إشعار النقط الذكي لأقسام الأستاذ', style: TextStyle(color: Color(0xFF8B5CF6), fontSize: 15, fontWeight: FontWeight.bold)),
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
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF10B981)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.book, color: Color(0xFF10B981), size: 16),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'المادة: ${selectedSubject ?? "غير محددة"}',
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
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
                        hintText: 'ابحث بالاسم...',
                        prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String textQuery = val.trim().toLowerCase();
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
                                  (n) => n['code'] == student['code'] && _areSubjectsMatching((n['subject'] ?? '').toString(), selectedSubject!),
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
                              nameColor = const Color(0xFFEF4444);
                            } else if (grade > 0 && grade < 10) {
                              nameColor = const Color(0xFFF97316);
                            } else if (grade >= 10) {
                              nameColor = const Color(0xFF10B981);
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
                    if (selectedStudents.isEmpty || selectedSubject == null) return;
                    Navigator.pop(ctx);
                    _startGradesSequentialQueue(selectedStudents, selectedClass!, selectedSubject!, false);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: const Text('SMS تتابعي', style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty || selectedSubject == null) return;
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
        .listen((snapshot) async {
      if (snapshot.exists && snapshot.data() != null) {
        var data = snapshot.data()!;
        if (!mounted) return;

        final prefs = await SharedPreferences.getInstance();
        String teacherName = prefs.getString('teacher_name') ?? '';
        String subjectName = prefs.getString('subject_name') ?? '';

        setState(() {
          String cloudName = (data['school_name'] ?? '').toString().trim();
          String cloudRegion = (data['region'] ?? '').toString().replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

          if (cloudName.isNotEmpty && cloudName != 'null' && cloudName != 'مؤسسة تعليمية') {
            _schoolName = cloudName;
          }
          if (cloudRegion.isNotEmpty && cloudRegion != 'null') {
            _regionInfo = cloudRegion;
          }

          // 🟢 جلب وتحديث استعمال الزمن في الوقت الفعلي
          if (data['timetable_db'] != null) {
            globalTimetableRows = List<dynamic>.from(data['timetable_db']);
          }

          if (data['tuteurs_db'] != null) {
            _globalTuteurDatabase = Map<String, dynamic>.from(data['tuteurs_db']);
            if (_globalTuteurDatabase.isNotEmpty) {
              _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
            }
          }
          if (data['students_db'] != null) {
            List<dynamic> allCloudStudents = List<dynamic>.from(data['students_db']);
            globalStudentsData = allCloudStudents;

            Set<String> teacherClasses = _getTeacherClassesSet(teacherName, subjectName);

            // 🔒 جلب تلاميذ الأستاذ فقط بدون عرض باقي المؤسسة
            _allStudentsData = globalStudentsData
                .where((s) => teacherClasses.contains((s['class'] ?? '').toString().trim()))
                .toList();

            if (_searchController.text.trim().isEmpty) {
              _searchResults = List<dynamic>.from(_allStudentsData);
            }
            _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
          }

          if (data['student_logs'] != null) {
            _studentLogs = Map<String, dynamic>.from(data['student_logs']);
          }
        });
      }
    });
  }

  Future<void> _loadSavedDataFromCloudAndLocal() async {
    final prefs = await SharedPreferences.getInstance();

    String schoolCode = prefs.getString('school_code') ?? _schoolCode;
    String adminPhone = prefs.getString('admin_phone') ?? _adminPhone;
    String storageKey = '${schoolCode}_$adminPhone';
    String teacherName = prefs.getString('teacher_name') ?? '';
    String subjectName = prefs.getString('subject_name') ?? '';

    try {
      // 1. جلب مستند المؤسسة الكامل من السحابة
      final schoolDoc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .get();

      if (schoolDoc.exists && schoolDoc.data() != null) {
        var data = schoolDoc.data()!;

        // أ) تحديث استعمال الزمن والأساتذة أولاً في الذاكرة لتمكين تصفية الأقسام
        if (data['timetable_db'] != null) {
          globalTimetableRows = List<dynamic>.from(data['timetable_db']);
          await prefs.setString('saved_timetable_data', jsonEncode(globalTimetableRows));
        }
        if (data['teachers_db'] != null) {
          globalProfsRows = List<dynamic>.from(data['teachers_db']);
          await prefs.setString('saved_teachers_data', jsonEncode(globalProfsRows));
        }

        // ب) استخراج التلاميذ وتصفية أقسام الأستاذ بناءً على استعمال الزمن المجلوب
        if (data['students_db'] != null) {
          List<dynamic> allCloudStudents = List<dynamic>.from(data['students_db']);
          globalStudentsData = allCloudStudents;

          List<dynamic> teacherStudents = _getTeacherStudentsOnly(teacherName, subjectName, allCloudStudents);

          if (mounted) {
            setState(() {
              _allStudentsData = teacherStudents;
              _searchResults = List<dynamic>.from(_allStudentsData);
              _eleveStatus = teacherStudents.isNotEmpty
                  ? '✅ التلاميذ المسندون (${_allStudentsData.length})'
                  : '⚠️ لا توجد أقسام مسندة للأستاذ';
            });
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('تعذر الاتصال بالسحابة، سيتم الانتقال للتخزين المحلي: $e');
    }

    // 2. القراءة من التخزين المحلي في حالة عدم وجود أنترنيت
    String? localString = prefs.getString('saved_students_db_$storageKey');
    if (localString != null && localString.isNotEmpty) {
      List<dynamic> localStudents = jsonDecode(localString);
      if (mounted) {
        setState(() {
          _allStudentsData = localStudents;
          _searchResults = List<dynamic>.from(_allStudentsData);
        });
      }
    }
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
      'student_logs': _studentLogs,
      'pending_massar': globalPendingMassarEdits,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((_) {});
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
    var student = _allStudentsData.firstWhere((s) => s['code'] == studentCode, orElse: () => {});
    String sName = student['name'] ?? '';
    String sClass = student['class'] ?? '';
    var log = _getStudentLog(studentCode);
    String lastMsg = log['last_violation'] ?? '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('💬 تأكيد حالة الإرسال ومواكبة الإدارة', style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: Text('هل تم إرسال الرسالة بنجاح عبر الواتساب إلى ولي أمر ($sName)؟', style: const TextStyle(color: Colors.white, fontSize: 13)),
            actions: [
              // 🟢 زر إرسال نسخة ومواكبة مع المشرف الرئيسي (الحارس العام)
              ElevatedButton.icon(
                onPressed: () {
                  _sendSupervisorWhatsAppNotice(sName, sClass, lastMsg);
                },
                icon: const Icon(Icons.send_outlined, size: 14, color: Colors.white),
                label: const Text('📲 إخبار المشرف الرئيسي (واتساب)', style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: () {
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

  Future<void> _sendSupervisorWhatsAppNotice(String studentName, String studentClass, String notificationDetails) async {
    final prefs = await SharedPreferences.getInstance();
    // جلب رقم الحارس العام 1 أو رقم المشرف الرئيسي المسجل في النظام
    String supervisorPhone = prefs.getString('admin_ext_1') ??
        prefs.getString('admin_phone') ??
        _adminPhone;

    if (supervisorPhone.isEmpty || supervisorPhone == 'غير متوفر') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('⚠️ لم يتم تسجيل رقم هاتف المشرف الرئيسي (الحارس العام) بعد في الإعدادات')),
        );
      }
      return;
    }

    String cleanPhone = supervisorPhone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '+212${cleanPhone.substring(1)}';
    }

    String msg = '''📢 *إخبار موجه للمشرف الرئيسي / الحارس العام*
تم توجيه إشعار لولي أمر التلميذ(ة): $studentName ($studentClass)

📌 *مضمون الإشعار:*
$notificationDetails''';

    final Uri waUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(msg)}');
    try {
      await launchUrl(waUri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _sendWhatsAppMessage(String phoneNumber, String messageContent, String studentCode, String category) async {
    String cleanPhone = phoneNumber.replaceAll(RegExp(r'\s+'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '+212${cleanPhone.substring(1)}';
    }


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
                                String fullFormattedMessage = "$_teacherHeaderTitle\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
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
                                String fullFormattedMessage = "$_teacherHeaderTitle\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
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

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeEleveStatus = '✅ تم الاستيراد ($matchCount تلميذ)';
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد قن التلاميذ بنجاح ($matchCount تلميذ)')));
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
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeWalyeStatus = '✅ تم الاستيراد ($matchCount ولي أمر)';
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد قن الأولياء بنجاح ($matchCount ولي)')));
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
                final messenger = ScaffoldMessenger.of(context);
                final navigator = Navigator.of(ctx);

                String studentCode = student['code'] ?? student['massar'] ?? '';
                String finalTuteur = tuteurController.text.trim().isEmpty ? 'غير متوفر' : tuteurController.text.trim();
                String finalFather = fatherController.text.trim().isEmpty ? 'غير متوفر' : fatherController.text.trim();
                String finalMother = motherController.text.trim().isEmpty ? 'غير متوفر' : motherController.text.trim();

                try {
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

                  globalPendingMassarEdits.add({
                    'code': studentCode,
                    'name': student['name'] ?? '',
                    'class': student['class'] ?? '',
                    'tuteur_phone': finalTuteur,
                    'father_phone': finalFather,
                    'mother_phone': finalMother,
                    'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  });

                  final prefs = await SharedPreferences.getInstance();
                  String storageKey = '${_schoolCode}_$_adminPhone';
                  await prefs.setString('saved_students_db_$storageKey', jsonEncode(globalStudentsData));
                  await prefs.setString('saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
                  await prefs.setString('saved_pending_massar_$storageKey', jsonEncode(globalPendingMassarEdits));

                  if (_schoolCode.isNotEmpty) {
                    await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
                      'students_db': globalStudentsData,
                      'tuteurs_db': globalTuteursDb,
                      'pending_massar': globalPendingMassarEdits,
                      'updated_at': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true));
                  }

                  if (!mounted) return;
                  navigator.pop();
                  setState(() {});
                  messenger.showSnackBar(
                    const SnackBar(content: Text('✅ تم حفظ وتحديث الأرقام بنجاح')),
                  );
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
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

        if (cls.contains('TCL') || cls.contains('TCA') || (cls.contains('جذع') && cls.contains('آداب'))) {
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
                      final messenger = ScaffoldMessenger.of(context);
                      final navigator = Navigator.of(context);

                      globalProfsRows.clear();
                      phoneControllers.forEach((teacher, controller) {
                        globalProfsRows.add({
                          'اسم الاستاذ': teacher,
                          'المادة المدرسة': teachersMap[teacher],
                          'رقم الهاتف': controller.text.trim().isNotEmpty ? controller.text.trim() : 'غير متوفر',
                        });
                      });

                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('saved_teachers_data', jsonEncode(globalProfsRows));

                      if (_schoolCode.isNotEmpty) {
                        await FirebaseFirestore.instance.collection('schools').doc(_schoolCode).set({
                          'teachers_db': globalProfsRows,
                          'updated_at': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true));
                      }

                      if (!mounted) return;
                      setState(() {
                        _profStatus = '✅ الأساتذة (${globalProfsRows.length})';
                      });
                      navigator.pop();
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('✅ تم استبدال وتحديث أرقام الأساتذة محلياً وسحابياً!'),
                          backgroundColor: Colors.green,
                        ),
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

      // 🟢 تحديد فاصلة CSV تلقائياً (سواء كانت فاصلة منقوطة ; أو فاصلة عادية ,)
      String delimiter = csvString.contains(';') ? ';' : ',';

      List<List<dynamic>> rows = CsvToListConverter(
        fieldDelimiter: delimiter,
        shouldParseNumbers: false,
      ).convert(csvString);

      if (rows.isEmpty) return;

      // تنظيف عناوين الأعمدة والبحث المرن بالعربية والإنجليزية
      List<String> headers = rows[0].map((e) => _normalizeArabic(e.toString().trim().toLowerCase())).toList();

      int findHeaderIndex(List<String> possibleNames) {
        for (var name in possibleNames) {
          int idx = headers.indexWhere((h) => h.contains(name.toLowerCase()));
          if (idx != -1) return idx;
        }
        return -1;
      }

      int subjectIndex = findHeaderIndex(['subject', 'المادة', 'مادة']);
      int teacherIndex = findHeaderIndex(['teachers', 'teacher', 'prof', 'الأستاذ', 'المدرس', 'أستاذ']);
      int classIndex = findHeaderIndex(['students sets', 'class', 'القسم', 'أقسام', 'المجموعة']);
      int dayIndex = findHeaderIndex(['day', 'اليوم']);
      int hourIndex = findHeaderIndex(['hour', 'الحصة', 'التوقيت']);
      int roomIndex = findHeaderIndex(['room', 'القاعة']);

      if (teacherIndex == -1 || classIndex == -1) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('⚠️ لم يتم التعرف على أعمدة الأستاذ أو القسم في ملف CSV')),
          );
        }
        return;
      }

      var parsedTimetable = [];

      for (int i = 1; i < rows.length; i++) {
        var row = rows[i];
        if (row.length <= teacherIndex) continue;

        // تنظيف ومطابقة نص الأستاذ والمادة والقسم
        String teacherName = _normalizeArabic(row[teacherIndex].toString());
        String subject = subjectIndex != -1 && row.length > subjectIndex ? _normalizeArabic(row[subjectIndex].toString()) : 'غير محدد';
        String className = row.length > classIndex ? row[classIndex].toString().replaceAll('"', '').replaceAll("'", '').trim() : '';
        String day = dayIndex != -1 && row.length > dayIndex ? row[dayIndex].toString().trim() : '';
        String hour = hourIndex != -1 && row.length > hourIndex ? row[hourIndex].toString().trim() : '';
        String room = roomIndex != -1 && row.length > roomIndex ? row[roomIndex].toString().trim() : '';

        if (teacherName.isEmpty || className.isEmpty) continue;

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

      if (!mounted) return;
      setState(() {
        _tuteurStatus = '✅ الأولياء ($totalCount)';
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد ملف الأولياء بنجاح ($totalCount سجل)')));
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

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _eleveStatus = '✅ التلاميذ (${loadedData.length})';
      });

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ تم استيراد ملف التلاميذ بنجاح (${loadedData.length} تلميذ)')));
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


class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _schoolName = '';
  String _regionInfo = '';
  String _teacherName = '';
  String _subjectName = '';
  String? _schoolLogoBase64;
  String? _ministryLogoBase64;

  @override
  void initState() {
    super.initState();
    _loadSettingsData();
  }

  Future<void> _loadSettingsData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _schoolName = prefs.getString('saved_school_name') ??
          prefs.getString('school_name') ??
          'المؤسسة التعليمية';
      _regionInfo = prefs.getString('saved_region_info') ??
          prefs.getString('region_info') ??
          '';
      _teacherName = (prefs.getString('teacher_name') ??
              prefs.getString('admin_name') ??
              '')
          .trim();
      _subjectName = (prefs.getString('subject_name') ??
              prefs.getString('user_subject') ??
              '')
          .trim();
      _schoolLogoBase64 = prefs.getString('school_logo_base64') ??
          prefs.getString('school_logo');
      _ministryLogoBase64 = prefs.getString('ministry_logo_base64') ??
          prefs.getString('ministry_logo');
    });
  }

  @override
  Widget build(BuildContext context) {
    final classesCount =
        _getTeacherClassesSet(_teacherName, _subjectName).length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('الإعدادات',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          elevation: 0,
        ),
        floatingActionButton: ArjanTeacherRobotMascot(
          onTap: () => TeacherRobotAssistant.openChatDialog(
            context,
            teacherName: _teacherName,
            subjectName: _subjectName,
            classesCount: classesCount,
          ),
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: TeacherThemeHelper.pageGradient(context),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
            children: [
              Text(
                'معلومات الأستاذ والمؤسسة',
                style: TextStyle(
                    color: TeacherThemeHelper.accentLink(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 14),
              ),
              const SizedBox(height: 10),
              Card(
                color: TeacherThemeHelper.surface(context),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.school,
                          color: TeacherThemeHelper.accentTitle(context)),
                      title: Text('المؤسسة التعليمية',
                          style: TextStyle(
                              color: TeacherThemeHelper.textPrimary(context),
                              fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        _regionInfo.isNotEmpty
                            ? '$_schoolName\n$_regionInfo'
                            : _schoolName,
                        style: TextStyle(
                            color: TeacherThemeHelper.textSecondary(context),
                            height: 1.3),
                      ),
                    ),
                    Divider(color: TeacherThemeHelper.border(context)),
                    ListTile(
                      leading: Icon(Icons.person,
                          color: TeacherThemeHelper.accentLink(context)),
                      title: Text(
                        _teacherName.isNotEmpty ? _teacherName : 'الأستاذ(ة)',
                        style: TextStyle(
                            color: TeacherThemeHelper.textPrimary(context),
                            fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        'المادة: ${_subjectName.isNotEmpty ? _subjectName : 'غير محددة'} • الأقسام المسندة: $classesCount',
                        style: TextStyle(
                            color: TeacherThemeHelper.textSecondary(context),
                            fontSize: 12),
                      ),
                    ),
                    if (_schoolLogoBase64 != null ||
                        _ministryLogoBase64 != null) ...[
                      Divider(color: TeacherThemeHelper.border(context)),
                      ListTile(
                        leading: const Icon(Icons.verified,
                            color: Color(0xFF059669)),
                        title: Text(
                          'شعارات الترويسة جاهزة للوثائق الرسمية',
                          style: TextStyle(
                              color: TeacherThemeHelper.textPrimary(context),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // روبو مساعد الأستاذ الذكي
              Card(
                color: TeacherThemeHelper.surface(context),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF0EA5E9),
                    child: Icon(Icons.smart_toy, color: Colors.white),
                  ),
                  title: Text(
                    'روبو مساعد الأستاذ الذكي',
                    style: TextStyle(
                        color: TeacherThemeHelper.textPrimary(context),
                        fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'اسأل عن ورقة التنقيط، الأنشطة المندمجة، استيراد مسار، أو أي بوابة',
                    style: TextStyle(
                        color: TeacherThemeHelper.textSecondary(context),
                        fontSize: 11.5),
                  ),
                  trailing: Icon(Icons.chevron_left,
                      color: TeacherThemeHelper.accentLink(context)),
                  onTap: () => TeacherRobotAssistant.openChatDialog(
                    context,
                    teacherName: _teacherName,
                    subjectName: _subjectName,
                    classesCount: classesCount,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // بطاقة حالة الذكاء الاصطناعي السحابي التلقائي
              ValueListenableBuilder<CloudAiStatus>(
                valueListenable: CloudAiService.statusNotifier,
                builder: (context, aiStatus, _) {
                  return Card(
                    color: TeacherThemeHelper.surface(context),
                    child: ListTile(
                      leading: const Icon(Icons.auto_awesome,
                          color: Color(0xFF10B981)),
                      title: Text(
                        aiStatus.isReady
                            ? 'الذكاء الاصطناعي السحابي: متصل ✅'
                            : 'الوضع الذكي المحلي المدمج (بدون أنترنت) 🟠',
                        style: TextStyle(
                            color: TeacherThemeHelper.textPrimary(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                      ),
                      subtitle: Text(
                        'النموذج النشط: ${aiStatus.activeModel}',
                        style: TextStyle(
                            color: TeacherThemeHelper.accentSubLink(context),
                            fontSize: 11),
                      ),
                      trailing: IconButton(
                        tooltip: 'تحديث المزامنة',
                        icon: Icon(Icons.sync,
                            color: TeacherThemeHelper.accentLink(context)),
                        onPressed: () async {
                          final ok = await CloudAiService.refreshSync();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(ok
                                  ? '✅ تم تحديث الإعدادات'
                                  : '⚠️ تعذر الاتصال بالسحابة'),
                              backgroundColor:
                                  ok ? Colors.green : Colors.orange,
                            ));
                          }
                        },
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              // التبديل بين الوضع الفاتح والوضع الليلي (متوافق مع التدبير الإداري)
              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeModeService.themeModeNotifier,
                builder: (context, mode, _) {
                  final isLight = mode == ThemeMode.light;
                  return Card(
                    color: TeacherThemeHelper.surface(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                          color: TeacherThemeHelper.border(context)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isLight ? Icons.light_mode : Icons.dark_mode,
                                color: TeacherThemeHelper.accentTitle(context),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'مظهر التطبيق',
                                  style: TextStyle(
                                      color: TeacherThemeHelper.textPrimary(
                                          context),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<ThemeMode>(
                              segments: const [
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.light,
                                  icon: Icon(Icons.wb_sunny_rounded, size: 18),
                                  label: Text('الوضع الفاتح'),
                                ),
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.dark,
                                  icon: Icon(Icons.nightlight_round, size: 18),
                                  label: Text('الوضع الليلي'),
                                ),
                              ],
                              selected: {
                                isLight ? ThemeMode.light : ThemeMode.dark
                              },
                              onSelectionChanged: (sel) =>
                                  ThemeModeService.setMode(sel.first),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'التدبير المدرسي — الإصدار v2.0.0',
                  style: TextStyle(
                      color: TeacherThemeHelper.textSecondary(context),
                      fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== 1. صفحة اختيار أقسام الأستاذ ====================
class TeacherClassesPage extends StatefulWidget {
  const TeacherClassesPage({super.key});

  @override
  State<TeacherClassesPage> createState() => _TeacherClassesPageState();
}

class _TeacherClassesPageState extends State<TeacherClassesPage> {
  String teacherName = '';
  String subjectName = '';
  List<String> teacherClasses = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTeacherClasses();
  }

  Future<void> _loadTeacherClasses() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    teacherName = prefs.getString('teacher_name') ?? '';
    subjectName = prefs.getString('subject_name') ?? '';
    String schoolCode = prefs.getString('school_code') ?? '';

    // إذا كان استعمال الزمن أو التلاميذ غير محملين بعد في جهاز الأستاذ، نجلبهما من المسار المقسم في Firestore
    if ((globalTimetableRows.isEmpty || globalStudentsData.isEmpty) && schoolCode.isNotEmpty) {
      try {
        final cloud = await TeacherCloudService.loadPartitionedBaseData(schoolCode);
        if (cloud.isNotEmpty) {
          final tt = List<dynamic>.from(cloud['timetable'] ?? []);
          if (tt.isNotEmpty) globalTimetableRows = tt;
          final tr = List<dynamic>.from(cloud['teachers'] ?? []);
          if (tr.isNotEmpty) globalProfsRows = tr;
          final st = List<dynamic>.from(cloud['students'] ?? []);
          if (st.isNotEmpty) globalStudentsData = st;
          final nt = List<dynamic>.from(cloud['notes'] ?? []);
          if (nt.isNotEmpty) globalNotesRows = nt;
        }
      } catch (e) {
        debugPrint('خطأ في جلب بيانات الأستاذ من السحابة: $e');
      }
    }

    Set<String> classesSet = _getTeacherClassesSet(teacherName, subjectName);

    if (mounted) {
      setState(() {
        teacherClasses = classesSet.toList()..sort();
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.teal.shade800,
          title: Text(teacherName.isNotEmpty ? 'أقسام الأستاذ: $teacherName' : 'أقسام المادة'),
          centerTitle: true,
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: TeacherThemeHelper.pageGradient(context),
          ),
          child: isLoading
              ? const Center(child: CircularProgressIndicator(color: Colors.teal))
              : teacherClasses.isEmpty
              ? Center(
            child: Text('⚠️ لم يتم العثور على أقسام مسندة للأستاذ بعد.\nيرجى التأكد من استيراد ملف استعمال الزمن أو بيانات التلاميذ.',
                textAlign: TextAlign.center, style: TextStyle(color: TeacherThemeHelper.textSecondary(context), fontSize: 13)),
          )
              : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: teacherClasses.length,
            itemBuilder: (ctx, idx) {
              String className = teacherClasses[idx];
              int count = globalStudentsData.where((s) => (s['class'] ?? '').toString().trim() == className).length;

              return Card(
                color: TeacherThemeHelper.surface(context),
                margin: const EdgeInsets.symmetric(vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Colors.teal, width: 1),
                ),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.teal,
                    child: Icon(Icons.class_, color: Colors.white),
                  ),
                  title: Text('القسم: $className', style: TextStyle(color: TeacherThemeHelper.textPrimary(context), fontWeight: FontWeight.bold)),
                  subtitle: Text('المادة: $subjectName | عدد التلاميذ: $count', style: TextStyle(color: TeacherThemeHelper.textSecondary(context), fontSize: 11)),
                  trailing: const Icon(Icons.arrow_forward_ios, color: Colors.teal, size: 16),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TeacherMarkSheetScreen(
                          className: className,
                          teacherName: teacherName,
                          subjectName: subjectName,
                          allStudents: globalStudentsData,
                          allNotes: globalNotesRows,
                          subjectsMatch: _areSubjectsMatching,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ==================== 2. شاشة ورقة التنقيط والأنشطة المندمجة للقسم ====================
class TeacherMarkSheetPage extends StatefulWidget {
  final String className;
  final String teacherName;
  final String subjectName;

  const TeacherMarkSheetPage({
    super.key,
    required this.className,
    required this.teacherName,
    required this.subjectName,
  });

  @override
  State<TeacherMarkSheetPage> createState() => _TeacherMarkSheetPageState();
}

class _TeacherMarkSheetPageState extends State<TeacherMarkSheetPage> {
  List<StudentMassarRecord> studentsRecords = [];
  final Set<String> _absentCodes = {};
  bool _hasIntegratedActivities = true;
  String _searchQuery = '';
  int _selectedHourSlot = 0;

  @override
  void initState() {
    super.initState();
    _prepareStudentsList();
  }

  Future<void> _exportExcel() async {
    final excel = Excel.createExcel();
    final sh = excel['ورقة التنقيط'];
    excel.delete('Sheet1');
    sh.appendRow([
      TextCellValue('ر.ت'),
      TextCellValue('رقم مسار'),
      TextCellValue('الاسم الكامل'),
      TextCellValue('ف1'),
      TextCellValue('ف2'),
      TextCellValue('المشاركة'),
      TextCellValue('الغياب'),
      TextCellValue('التحضير'),
      TextCellValue('السلوك'),
      TextCellValue('المعدل'),
    ]);
    for (final st in studentsRecords) {
      sh.appendRow([
        IntCellValue(st.index),
        TextCellValue(st.cneCode),
        TextCellValue(st.fullName),
        TextCellValue(st.exam1?.toStringAsFixed(2) ?? ''),
        TextCellValue(st.exam2?.toStringAsFixed(2) ?? ''),
        DoubleCellValue(st.participationScore),
        DoubleCellValue(st.absenceScore),
        DoubleCellValue(st.preparationScore),
        DoubleCellValue(st.behaviorScore),
        DoubleCellValue(double.parse(st.calculateSemesterAverage(_hasIntegratedActivities).toStringAsFixed(2))),
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final loc = await getSaveLocation(suggestedName: 'marksheet_${widget.className}.xlsx');
    if (loc != null) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ تم تصدير Excel بنجاح: ${loc.path}'), backgroundColor: Colors.green),
        );
      }
    }
  }

  void _prepareStudentsList() {
    List<dynamic> classStudents = globalStudentsData
        .where((s) => (s['class'] ?? '').toString().trim() == widget.className)
        .toList();

    int index = 1;
    studentsRecords = classStudents.map((s) {
      String code = s['code'] ?? '';

      double? e1, e2, e3;
      for (var note in globalNotesRows) {
        if (note['code'] == code && _areSubjectsMatching(note['subject'] ?? '', widget.subjectName)) {
          double? val = double.tryParse(note['note'].toString().replaceAll(',', '.'));
          if (e1 == null) {
            e1 = val;
          } else if (e2 == null) {
            e2 = val;
          } else {
            e3 = val;
          }
        }
      }

      return StudentMassarRecord(
        index: index++,
        studentId: code,
        cneCode: code,
        fullName: s['name'] ?? '',
        birthDate: '01/01/2010',
        exam1: e1,
        exam2: e2,
        exam3: e3,
      );
    }).toList();
  }

  Widget _buildCounter(String title, double val, Function(double) onChanged) {
    return Column(
      children: [
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 10)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () { if (val > 0) onChanged(val - 1); },
              child: const Icon(Icons.remove_circle_outline, color: Colors.redAccent, size: 18),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(val.toStringAsFixed(0), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            InkWell(
              onTap: () { if (val < 5) onChanged(val + 1); },
              child: const Icon(Icons.add_circle_outline, color: Colors.greenAccent, size: 18),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    MassarMetaData meta = MassarMetaData(
      className: widget.className,
      teacherName: widget.teacherName,
      subjectName: widget.subjectName,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.teal.shade800,
          title: Text('ورقة التنقيط (${widget.className})'),
          actions: [
            IconButton(
              icon: const Icon(Icons.table_view, size: 24),
              tooltip: 'تصدير Excel',
              onPressed: _exportExcel,
            ),
            IconButton(
              icon: const Icon(Icons.picture_as_pdf, size: 26),
              tooltip: 'استخراج ورقة التنقيط الرسمية PDF',
              onPressed: () {
                OfficialPdfService.generateAndPrintOfficialSheet(meta, studentsRecords);
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              color: const Color(0xFF1F2937),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text('القسم: ${widget.className}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      Text('المادة: ${widget.subjectName}', style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
                      Text('الغائبون: ${_absentCodes.length}', style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'بحث سريع بالاسم أو رقم مسار (Space)...',
                            prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 18),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: _selectedHourSlot,
                        dropdownColor: const Color(0xFF111827),
                        style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('08-09')),
                          DropdownMenuItem(value: 1, child: Text('09-10')),
                          DropdownMenuItem(value: 2, child: Text('10-11')),
                          DropdownMenuItem(value: 3, child: Text('11-12')),
                          DropdownMenuItem(value: 4, child: Text('14-15')),
                          DropdownMenuItem(value: 5, child: Text('15-16')),
                          DropdownMenuItem(value: 6, child: Text('16-17')),
                          DropdownMenuItem(value: 7, child: Text('17-18')),
                        ],
                        onChanged: (v) => setState(() => _selectedHourSlot = v ?? 0),
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        label: const Text('أنشطة', style: TextStyle(fontSize: 10.5)),
                        selected: _hasIntegratedActivities,
                        onSelected: (v) => setState(() => _hasIntegratedActivities = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  final visible = _searchQuery.isEmpty
                      ? studentsRecords
                      : studentsRecords.where((st) =>
                          st.fullName.toLowerCase().contains(_searchQuery) ||
                          st.cneCode.toLowerCase().contains(_searchQuery)).toList();
                  return ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, idx) {
                      var st = visible[idx];
                      final bool isAbs = _absentCodes.contains(st.cneCode);
                      double avg = st.calculateSemesterAverage(_hasIntegratedActivities);
                      String remark = TeacherAppreciationEngine.generateMotivationalRemark(
                        score: avg,
                        hasHighAbsence: st.absenceScore < 3.0 || isAbs,
                        language: 'ar',
                      );

                      return Card(
                        color: isAbs ? const Color(0xFF450A0A) : const Color(0xFF1F2937),
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text('${st.index}. ${st.fullName}',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                                  ),
                                  ActionChip(
                                    backgroundColor: isAbs ? const Color(0xFFDC2626) : const Color(0xFF374151),
                                    label: Text(isAbs ? 'غائب ✓ (مُزامن)' : 'تسجيل غياب',
                                        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold)),
                                    onPressed: () async {
                                      final nextAbs = !isAbs;
                                      setState(() {
                                        if (nextAbs) {
                                          _absentCodes.add(st.cneCode);
                                          if (st.absenceScore > 0) st.absenceScore -= 0.5;
                                        } else {
                                          _absentCodes.remove(st.cneCode);
                                        }
                                      });
                                      await TeacherAbsenceSync.recordAbsenceFromMarkSheet(
                                        className: widget.className,
                                        studentCode: st.cneCode,
                                        studentName: st.fullName,
                                        hourSlotIndex: _selectedHourSlot,
                                        isAbsent: nextAbs,
                                        teacherName: widget.teacherName,
                                      );
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                          content: Text(nextAbs
                                              ? '✅ تم تسجيل غياب ${st.fullName} ومزامنته تلقائياً مع التدبير الإداري'
                                              : '↩️ تم إلغاء غياب ${st.fullName}'),
                                          backgroundColor: nextAbs ? const Color(0xFF15803D) : Colors.orange,
                                          duration: const Duration(seconds: 2),
                                        ));
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: avg >= 10 ? Colors.green.shade900 : Colors.red.shade900,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text('المعدل: ${avg.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)),
                                  ),
                                ],
                              ),
                              if (_hasIntegratedActivities) ...[
                                const Divider(color: Color(0xFF374151)),
                                const Text('تفاصيل الأنشطة المندمجة (المجموع من 20):', style: TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  children: [
                                    _buildCounter('المشاركة', st.participationScore, (v) => setState(() => st.participationScore = v)),
                                    _buildCounter('الغياب', st.absenceScore, (v) => setState(() => st.absenceScore = v)),
                                    _buildCounter('التحضير', st.preparationScore, (v) => setState(() => st.preparationScore = v)),
                                    _buildCounter('السلوك', st.behaviorScore, (v) => setState(() => st.behaviorScore = v)),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(color: const Color(0xFF374151), borderRadius: BorderRadius.circular(6)),
                                child: Text('الملاحظة المقترحة: $remark', style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11)),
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
          ],
        ),
      ),
    );
  }
}

// ==================== 3. النموذج الخاص ببيانات التلميذ ====================
class StudentMassarRecord {
  final int index;
  final String studentId;
  final String cneCode;
  final String fullName;
  final String birthDate;
  double? exam1;
  double? exam2;
  double? exam3;
  double participationScore;
  double absenceScore;
  double preparationScore;
  double behaviorScore;

  StudentMassarRecord({
    required this.index,
    required this.studentId,
    required this.cneCode,
    required this.fullName,
    required this.birthDate,
    this.exam1,
    this.exam2,
    this.exam3,
    this.participationScore = 5.0,
    this.absenceScore = 5.0,
    this.preparationScore = 5.0,
    this.behaviorScore = 5.0,
  });

  double calculateSemesterAverage([bool includeActivities = true]) {
    List<double> validExams = [];
    if (exam1 != null) validExams.add(exam1!);
    if (exam2 != null) validExams.add(exam2!);
    if (exam3 != null) validExams.add(exam3!);

    double examAvg = validExams.isEmpty ? 0.0 : validExams.reduce((a, b) => a + b) / validExams.length;
    if (!includeActivities) return examAvg;

    double activitiesTotal = participationScore + absenceScore + preparationScore + behaviorScore;
    return (examAvg * 0.75) + (activitiesTotal * 0.25);
  }
}

// ==================== 4. بيانات الترويسة الوصفية ====================
class MassarMetaData {
  final String className;
  final String teacherName;
  final String subjectName;

  MassarMetaData({
    required this.className,
    required this.teacherName,
    required this.subjectName,
  });
}

// ==================== 5. محرك التقديرات والملاحظات ====================
class TeacherAppreciationEngine {
  static String generateMotivationalRemark({
    required double score,
    required bool hasHighAbsence,
    String language = 'ar',
  }) {
    if (hasHighAbsence) return 'يحتاج إلى الالتزام بالمواظبة والحد من الغياب.';
    if (score >= 16) return 'عمل ممتاز ومستوى متميز، واصل الاجتهاد.';
    if (score >= 14) return 'مستوى جيد جداً، نتمنى لك المزيد من التوفيق.';
    if (score >= 12) return 'مستوى جيد، يمكنك تحقيق الأفضل بالعمل المستمر.';
    if (score >= 10) return 'مستوى متوسط، يتطلب المزيد من الجهد والانتباه.';
    return 'مستوى غير كافٍ، يتوجب مضاعفة الجهد والمواكبة المستمرة.';
  }
}

// ==================== 6. خدمة استخراج وطباعة ملف PDF الرسمية ====================
class OfficialPdfService {
  static Future<void> generateAndPrintOfficialSheet(
      MassarMetaData meta,
      List<StudentMassarRecord> records,
      ) async {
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
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('ورقة التنقيط والأنشطة المندمجة', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                  pw.Text('القسم: ${meta.className} | المادة: ${meta.subjectName}', style: const pw.TextStyle(fontSize: 12)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: PdfColors.grey400),
              headers: ['الرقم', 'الاسم الكامل', 'الرمز', 'فرض 1', 'فرض 2', 'المعدل'],
              data: records.map((r) => [
                '${r.index}',
                cleanPdfText(r.fullName),
                cleanPdfText(r.cneCode),
                r.exam1?.toStringAsFixed(2) ?? '-',
                r.exam2?.toStringAsFixed(2) ?? '-',
                r.calculateSemesterAverage().toStringAsFixed(2),
              ]).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'تنقيط_${meta.className}.pdf',
    );
  }
}