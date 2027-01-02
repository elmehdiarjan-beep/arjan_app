import 'widgets/force_update_gate.dart';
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
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'zero_cost_cloud_services.dart';
import 'admin_appointments_dialog.dart';
import 'dart:math' as math;

part 'class_all_services.dart';
part 'class_all_pages.dart';
part 'class_activation.dart';
part 'class_dashboard.dart';
part 'class_students.dart';
part 'class_import_center.dart';
part 'class_teachers.dart';
part 'class_settings.dart';
part 'class_timetable.dart';
part 'class_documents.dart';
part 'class_absence.dart';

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
List<dynamic> globalSubjectModels = [];
List<dynamic> globalNotesRows = [];
List<dynamic> globalMonthlyAbsenceRows = [];

bool isTeachersImported = false;
int importedTeachersCount = 0;

bool isTimetableImported = false;
int importedTimetableCount = 0;

String cleanPdfText(String text) {
  if (text.isEmpty) return text;
  return text
      .replaceAll(RegExp(r'[^\x20-\x7E\u0600-\u06FF\u0750-\u077F]'), '')
      .trim();
}

bool _areSubjectsMatching(String s1, String s2) {
  String a = s1.trim().toLowerCase();
  String b = s2.trim().toLowerCase();
  if (a == b) return true;

  Map<String, List<String>> synonyms = {
    'eps': [
      'التربية البدنية',
      'ت بدنية',
      'ت.بدنية',
      'رياضية',
      'eps',
      'sport',
      'physique',
      'ed physique'
    ],
    'fr': [
      'فرنسية',
      'فرنسيه',
      'اللغة الفرنسية',
      'fr',
      'french',
      'français',
      'francais'
    ],
    'pc': [
      'فيزياء',
      'كيمياء',
      'الفيزياء والكيمياء',
      'pc',
      'physique',
      'chimie',
      'phys'
    ],
    'mth': [
      'الرياضيات',
      'مات',
      'math',
      'mth',
      'mathématiques',
      'mathematics',
      'maths'
    ],
    'svt': [
      'علوم الحياة والأرض',
      'أرض',
      'سفط',
      'svt',
      'science',
      'naturelles',
      'sn'
    ],
    'info': ['إعلاميات', 'المعلوميات', 'حسبان', 'info', 'informatique'],
    'hg': [
      'الاجتماعيات',
      'تاريخ',
      'جغرافيا',
      'hg',
      'hist',
      'histoire',
      'géographie',
      'geo'
    ],
    'phil': ['الفلسفة', 'فلسفه', 'phil', 'philosophie', 'philo'],
    'ar': ['عربية', 'عربيه', 'اللغة العربية', 'arabe', 'arabic'],
    'ei': [
      'إسلامية',
      'التربية الإسلامية',
      'إسلاميات',
      'ei',
      'isl',
      'islamique',
      'islam'
    ],
    'eng': [
      'إنجليزية',
      'انجلزية',
      'انكليزية',
      'eng',
      'ang',
      'anglais',
      'english'
    ],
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

String _normalizeAdminPhone(String raw) {
  String cleaned = raw
      .trim()
      .replaceAll(RegExp(r'\.0+$'), '')
      .replaceAll(RegExp(r'[^\d+]'), '');
  if (cleaned.startsWith('00212')) {
    cleaned = '0${cleaned.substring(5)}';
  } else if (cleaned.startsWith('+212')) {
    cleaned = '0${cleaned.substring(4)}';
  } else if (cleaned.startsWith('212') && cleaned.length >= 12) {
    cleaned = '0${cleaned.substring(3)}';
  } else if (cleaned.length == 9 && !cleaned.startsWith('0')) {
    cleaned = '0$cleaned';
  }
  return cleaned;
}

/// توحيد وتنظيف الرقم المغربي إلى الصيغة الدولية للواتساب (2126... / 2127... / 2125...)
String normalizeMoroccanPhone(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty ||
      trimmed == 'غير متوفر' ||
      trimmed.toLowerCase() == 'null' ||
      trimmed.toLowerCase() == 'nan') {
    return '';
  }

  final firstPart = trimmed
      .split(RegExp(r'[/\\|,;،\n]+'))
      .map((p) => p.trim())
      .firstWhere((p) => p.isNotEmpty, orElse: () => '');

  String digits =
      firstPart.replaceAll(RegExp(r'\.0+$'), '').replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '';

  if (digits.startsWith('00212')) {
    digits = digits.substring(2);
  }
  if (digits.startsWith('2120') && digits.length >= 13) {
    digits = '212${digits.substring(4)}';
  } else if (digits.length > 13) {
    final match = RegExp(r'^(?:00212|212|0)?([567]\d{8})').firstMatch(digits);
    if (match != null) {
      return '212${match.group(1)}';
    }
  } else if (digits.length == 10 && digits.startsWith('0')) {
    digits = '212${digits.substring(1)}';
  } else if (digits.length == 9 && RegExp(r'^[567]').hasMatch(digits)) {
    digits = '212$digits';
  }
  return digits;
}

/// تحويل الرقم إلى الصيغة المحلية المغربية (06... / 07... / 05...) للاتصال و SMS والنسخ
String toLocalMoroccanPhone(String raw) {
  final wa = normalizeMoroccanPhone(raw);
  if (wa.startsWith('212') && wa.length == 12) {
    return '0${wa.substring(3)}';
  }
  return wa;
}

/// ويدجت موحد لعرض أرقام الهواتف:
/// - الضغط الفوري: فتح الاتصال المباشر (tel:)
/// - الضغط المطول: نسخ الرقم المنظف للحافظة مع SnackBar
/// - على الحاسوب (Windows): يستعمل SelectableText لتبقى إمكانية التحديد والنسخ بالفأرة متاحة
class SmartPhoneText extends StatelessWidget {
  final String phone;
  final TextStyle? style;
  final String? copyLabel;
  final VoidCallback? onCallTriggered;
  final TextAlign? textAlign;
  final int? maxLines;

  const SmartPhoneText({
    super.key,
    required this.phone,
    this.style,
    this.copyLabel,
    this.onCallTriggered,
    this.textAlign,
    this.maxLines = 1,
  });

  String get _localDialPhone => toLocalMoroccanPhone(phone);
  bool get _isValid => normalizeMoroccanPhone(phone).length >= 9;

  Future<void> _dialPhone(BuildContext context) async {
    final dialNum = _localDialPhone;
    if (dialNum.length < 9) return;
    final uri = Uri(scheme: 'tel', path: dialNum);
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (launched) {
        onCallTriggered?.call();
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ تعذر فتح تطبيق الاتصال للرقم: $dialNum'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ تعذر إجراء الاتصال: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _copyPhone(BuildContext context) async {
    final cleanNum = _localDialPhone;
    if (cleanNum.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: cleanNum));
    HapticFeedback.lightImpact();
    if (context.mounted) {
      final lbl = (copyLabel != null && copyLabel!.trim().isNotEmpty)
          ? copyLabel!.trim()
          : 'رقم الهاتف';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('📋 تم نسخ $lbl: $cleanNum'),
          backgroundColor: const Color(0xFF15803D),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawDisplay = phone.trim().isEmpty ? 'غير متوفر' : phone.trim();
    if (!_isValid) {
      return Text(
        rawDisplay,
        textAlign: textAlign,
        maxLines: maxLines,
        style: (style ?? const TextStyle(fontSize: 12)).copyWith(
          color: Colors.grey,
        ),
      );
    }

    final effectiveStyle = style ??
        const TextStyle(
          color: Color(0xFF38BDF8),
          fontWeight: FontWeight.bold,
          fontSize: 12,
        );

    final bool isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    if (isDesktop) {
      return Tooltip(
        message: 'نقر: اتصال | ضغط مطول أو تحديد بالفأرة: نسخ',
        child: GestureDetector(
          onLongPress: () => _copyPhone(context),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SelectableText(
              rawDisplay,
              textAlign: textAlign,
              maxLines: maxLines,
              style: effectiveStyle,
              onTap: () => _dialPhone(context),
            ),
          ),
        ),
      );
    }

    // على Android/iOS: استخدام InkWell لتفادي تعارض SelectableText مع onLongPress
    return InkWell(
      onTap: () => _dialPhone(context),
      onLongPress: () => _copyPhone(context),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1, horizontal: 2),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            rawDisplay,
            textAlign: textAlign,
            maxLines: maxLines,
            style: effectiveStyle,
          ),
        ),
      ),
    );
  }
}

Future<void> _launchContactAction(
  String phone,
  String action, {
  BuildContext? context,
  String messageBody = '',
}) async {
  final String cleanLocal = _normalizeAdminPhone(phone);
  if (cleanLocal.isEmpty) {
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ رقم الهاتف غير متوفر أو غير صالح')),
      );
    }
    return;
  }

  if (action == 'copy') {
    await Clipboard.setData(ClipboardData(text: cleanLocal));
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('📋 تم نسخ الرقم: $cleanLocal'),
          backgroundColor: const Color(0xFF15803D),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    return;
  }

  if (action == 'call') {
    final Uri uri = Uri(scheme: 'tel', path: cleanLocal);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: cleanLocal));
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('📋 تم نسخ الرقم للاتصال: $cleanLocal')),
        );
      }
    }
    return;
  }

  if (action == 'whatsapp') {
    String waDigits = cleanLocal.replaceAll(RegExp(r'\D'), '');
    if (waDigits.startsWith('0')) waDigits = '212${waDigits.substring(1)}';
    final String query = messageBody.isNotEmpty
        ? '?text=${Uri.encodeComponent(messageBody)}'
        : '';
    final Uri waUri = Uri.parse('https://wa.me/$waDigits$query');
    final Uri waAppUri = Uri.parse(
        'whatsapp://send?phone=$waDigits${messageBody.isNotEmpty ? '&text=${Uri.encodeComponent(messageBody)}' : ''}');
    try {
      bool ok = await launchUrl(waUri, mode: LaunchMode.externalApplication);
      if (!ok) {
        ok = await launchUrl(waAppUri, mode: LaunchMode.externalApplication);
      }
      if (!ok) {
        await launchUrl(waUri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      try {
        await launchUrl(waAppUri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    return;
  }

  if (action == 'sms') {
    final Uri smsUri = messageBody.isNotEmpty
        ? Uri(
            scheme: 'sms',
            path: cleanLocal,
            queryParameters: <String, String>{'body': messageBody})
        : Uri(scheme: 'sms', path: cleanLocal);
    try {
      final bool ok =
          await launchUrl(smsUri, mode: LaunchMode.externalApplication);
      if (ok) return;
    } catch (_) {}
    if (!kIsWeb && Platform.isWindows) {
      await Clipboard.setData(ClipboardData(
        text: messageBody.isNotEmpty
            ? 'الرقم: $cleanLocal\n\n$messageBody'
            : cleanLocal,
      ));
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '📋 لا يوجد تطبيق SMS افتراضي على الحاسوب — تم نسخ الرقم/الرسالة للحافظة!'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    }
  }
}

void _syncGlobalAdminPhonesFromMap(Map<String, String> contacts) {
  globalDirecteurPhone = contacts['admin_dir'] ?? '';
  globalNatirPhone = contacts['admin_nazir'] ?? '';
  globalGardien1Phone = contacts['admin_ext_1'] ?? '';
  globalGardien2Phone = contacts['admin_ext_2'] ?? '';
}

Future<void> showAdministrationContactsDialog(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final prefs = await SharedPreferences.getInstance();

  String schoolCode = (prefs.getString('school_code') ??
          prefs.getString('saved_school_code') ??
          prefs.getString('activated_school_code') ??
          '')
      .trim();

  if (schoolCode.isNotEmpty) {
    try {
      final schoolRef =
          FirebaseFirestore.instance.collection('schools').doc(schoolCode);
      dynamic settingsDoc;
      try {
        settingsDoc = await schoolRef
            .collection('settings')
            .doc('admin_contacts')
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        settingsDoc = await schoolRef
            .collection('settings')
            .doc('admin_contacts')
            .get()
            .timeout(const Duration(seconds: 4));
      }

      Map<String, dynamic>? cloudContacts;
      if (settingsDoc.exists && settingsDoc.data()?['contacts'] != null) {
        cloudContacts =
            Map<String, dynamic>.from(settingsDoc.data()!['contacts'] as Map);
      } else {
        final mainDoc =
            await schoolRef.get().timeout(const Duration(seconds: 4));
        if (mainDoc.exists && mainDoc.data()?['admin_contacts'] != null) {
          cloudContacts = Map<String, dynamic>.from(
              mainDoc.data()!['admin_contacts'] as Map);
        }
      }

      if (cloudContacts != null) {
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
  final arjanController = TextEditingController(text: '0706438755');

  _syncGlobalAdminPhonesFromMap({
    'admin_dir': dirController.text.trim(),
    'admin_nazir': nazirController.text.trim(),
    'admin_ext_1': admin1Controller.text.trim(),
    'admin_ext_2': admin2Controller.text.trim(),
  });

  List<Map<String, dynamic>> collectFilledContacts() {
    final pairs = [
      {'title': 'المدير', 'ctrl': dirController},
      {'title': 'الناظر', 'ctrl': nazirController},
      {'title': 'الحارس العام 1', 'ctrl': admin1Controller},
      {'title': 'الحارس العام 2', 'ctrl': admin2Controller},
      {'title': 'مساعد الحارس العام 1', 'ctrl': adminAst1Controller},
      {'title': 'مساعد الحارس العام 2', 'ctrl': adminAst2Controller},
      {'title': 'المقتصد', 'ctrl': ecoController},
      {'title': 'الكاتب', 'ctrl': secController},
      {'title': 'محضر المختبر', 'ctrl': labController},
      {'title': 'الأمن الداخلي 1', 'ctrl': secIn1Controller},
      {'title': 'الأمن الداخلي 2', 'ctrl': secIn2Controller},
    ];
    final List<Map<String, dynamic>> out = [];
    for (final p in pairs) {
      final norm =
          _normalizeAdminPhone((p['ctrl'] as TextEditingController).text);
      if (norm.isNotEmpty) {
        out.add({'title': p['title'] as String, 'phone': norm});
      }
    }
    return out;
  }

  void showAdminGroupMessageDialog(BuildContext parentCtx) {
    final validContacts = collectFilledContacts();
    if (validContacts.isEmpty) {
      ScaffoldMessenger.of(parentCtx).showSnackBar(
        const SnackBar(
            content: Text('⚠️ لم يتم إدخال أي رقم هاتف لأطر الإدارة بعد')),
      );
      return;
    }
    final msgCtrl = TextEditingController(
      text:
          'السلام عليكم، يرجى التنسيق العاجل مع الحراسة العامة للخارجية. شكراً.',
    );
    final selectedPhones =
        validContacts.map((c) => c['phone'].toString()).toSet();

    showDialog(
      context: parentCtx,
      builder: (gCtx) => StatefulBuilder(
        builder: (context, setGState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text(
              '📢 رسالة جماعية لأطر الإدارة',
              style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 420,
              height: 370,
              child: Column(
                children: [
                  TextField(
                    controller: msgCtrl,
                    maxLines: 3,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      labelText: 'نص الرسالة الموحدة',
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: validContacts.length,
                      itemBuilder: (_, idx) {
                        final item = validContacts[idx];
                        final phone = item['phone'].toString();
                        return CheckboxListTile(
                          dense: true,
                          value: selectedPhones.contains(phone),
                          activeColor: const Color(0xFF10B981),
                          title: Text('${item['title']}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          subtitle: SmartPhoneText(
                            phone: phone,
                            copyLabel: '${item['title']}',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                          onChanged: (v) => setGState(() {
                            if (v == true) {
                              selectedPhones.add(phone);
                            } else {
                              selectedPhones.remove(phone);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(gCtx),
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
                icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                label: Text('SMS جماعي (${selectedPhones.length})',
                    style:
                        const TextStyle(color: Colors.white, fontSize: 11.5)),
                onPressed: selectedPhones.isEmpty
                    ? null
                    : () async {
                        final txt = msgCtrl.text.trim();
                        if (txt.isEmpty) return;
                        Navigator.pop(gCtx);
                        final sep = (!kIsWeb && Platform.isIOS) ? ',' : ';';
                        final phonesJoined = selectedPhones.join(sep);
                        final uri = Uri(
                            scheme: 'sms',
                            path: phonesJoined,
                            queryParameters: {'body': txt});
                        try {
                          final ok = await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                          if (ok) return;
                        } catch (_) {}
                        await Clipboard.setData(ClipboardData(
                            text: 'الأرقام: $phonesJoined\n\n$txt'));
                        messenger.showSnackBar(
                          const SnackBar(
                            content:
                                Text('📋 تم نسخ الأرقام ونص الرسالة للحافظة!'),
                            backgroundColor: Colors.orange,
                          ),
                        );
                      },
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
                icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                label: Text('واتساب تتابعي (${selectedPhones.length})',
                    style:
                        const TextStyle(color: Colors.white, fontSize: 11.5)),
                onPressed: selectedPhones.isEmpty
                    ? null
                    : () async {
                        final txt = msgCtrl.text.trim();
                        if (txt.isEmpty) return;
                        final list = selectedPhones.toList();
                        Navigator.pop(gCtx);
                        for (int i = 0; i < list.length; i++) {
                          await _launchContactAction(list[i], 'whatsapp',
                              messageBody: txt);
                          if (i < list.length - 1 && parentCtx.mounted) {
                            final cont = await showDialog<bool>(
                              context: parentCtx,
                              barrierDismissible: false,
                              builder: (nCtx) => Directionality(
                                textDirection: TextDirection.rtl,
                                child: AlertDialog(
                                  backgroundColor: const Color(0xFF1F2937),
                                  title: const Text('الطابور التتابعي للإدارة',
                                      style: TextStyle(
                                          color: Color(0xFFFDE047),
                                          fontSize: 14)),
                                  content: Text(
                                      'تم فتح محادثة ${list[i]} (${i + 1} من ${list.length}). اضغط التالي للمستلم الموالي.',
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(nCtx, false),
                                        child: const Text('إيقاف',
                                            style:
                                                TextStyle(color: Colors.red))),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF15803D)),
                                      onPressed: () =>
                                          Navigator.pop(nCtx, true),
                                      child: const Text('التالي',
                                          style:
                                              TextStyle(color: Colors.white)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (cont != true) break;
                          }
                        }
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }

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
              child: Text(
                '🏢 أرقام هواتف الإدارة التربوية و ARJAN',
                style: TextStyle(
                    color: Color(0xFFFDE047),
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'رسالة جماعية للإدارة',
              icon: const Icon(Icons.campaign,
                  color: Color(0xFF38BDF8), size: 21),
              onPressed: () => showAdminGroupMessageDialog(ctx),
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
          width: 480,
          height: 410,
          child: ListView(
            children: [
              buildAdminContactItem('المدير', dirController, context: ctx),
              buildAdminContactItem('الناظر', nazirController, context: ctx),
              buildAdminContactItem('الحارس العام 1', admin1Controller,
                  context: ctx),
              buildAdminContactItem('الحارس العام 2', admin2Controller,
                  context: ctx),
              buildAdminContactItem('مساعد الحارس العام 1', adminAst1Controller,
                  context: ctx),
              buildAdminContactItem('مساعد الحارس العام 2', adminAst2Controller,
                  context: ctx),
              buildAdminContactItem('المقتصد', ecoController, context: ctx),
              buildAdminContactItem('الكاتب', secController, context: ctx),
              buildAdminContactItem('محضر المختبر', labController,
                  context: ctx),
              buildAdminContactItem('الأمن الداخلي 1', secIn1Controller,
                  context: ctx),
              buildAdminContactItem('الأمن الداخلي 2', secIn2Controller,
                  context: ctx),
              buildAdminContactItem('ARJAN (الدعم الفني)', arjanController,
                  isReadOnly: true, context: ctx),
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
                final excel = Excel.createExcel();
                final sheet = excel['Sheet1'];
                excel.setDefaultSheet('Sheet1');
                sheet.cell(CellIndex.indexByString('F1')).value =
                    TextCellValue('المهمة');
                sheet.cell(CellIndex.indexByString('G1')).value =
                    TextCellValue('رقم الهاتف');

                final rowsData = [
                  ['المدير', dirController.text.trim()],
                  ['الناظر', nazirController.text.trim()],
                  ['الحارس العام 1', admin1Controller.text.trim()],
                  ['الحارس العام 2', admin2Controller.text.trim()],
                  ['مساعد الحارس العام 1', adminAst1Controller.text.trim()],
                  ['مساعد الحارس العام 2', adminAst2Controller.text.trim()],
                  ['المقتصد', ecoController.text.trim()],
                  ['الكاتب', secController.text.trim()],
                  ['محضر المختبر', labController.text.trim()],
                  ['الأمن الداخلي 1', secIn1Controller.text.trim()],
                  ['الأمن الداخلي 2', secIn2Controller.text.trim()],
                ];
                for (int i = 0; i < rowsData.length; i++) {
                  final r = i + 2;
                  sheet.cell(CellIndex.indexByString('F$r')).value =
                      TextCellValue(rowsData[i][0]);
                  sheet.cell(CellIndex.indexByString('G$r')).value =
                      TextCellValue(rowsData[i][1]);
                }

                final bytes = excel.save();
                if (bytes != null) {
                  final outPath =
                      await WeeklyAbsenceBridgeService.buildSafeOutputPath(
                          'ارقام_الادارة_التربوية.xlsx');
                  File(outPath)
                    ..createSync(recursive: true)
                    ..writeAsBytesSync(bytes);
                  dialogMessenger.showSnackBar(
                    SnackBar(
                        content: Text('✅ تم تصدير اللائحة إلى: $outPath'),
                        backgroundColor: Colors.green),
                  );
                }
              } catch (e) {
                dialogMessenger.showSnackBar(
                  SnackBar(
                      content: Text('❌ تعذر التصدير: $e'),
                      backgroundColor: Colors.red),
                );
              }
            },
            icon: const Icon(Icons.download, size: 13, color: Colors.white),
            label: const Text('تصدير',
                style: TextStyle(color: Colors.white, fontSize: 12)),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final dialogMessenger = ScaffoldMessenger.of(ctx);
              try {
                const XTypeGroup excelGroup = XTypeGroup(
                  label: 'Excel Files',
                  extensions: <String>['xlsx', 'xls'],
                );
                final XFile? file = await openFile(
                    acceptedTypeGroups: <XTypeGroup>[excelGroup]);
                if (file == null) return;

                final Uint8List bytes = await file.readAsBytes();
                if (bytes.length >= 4 &&
                    bytes[0] == 0xD0 &&
                    bytes[1] == 0xCF &&
                    bytes[2] == 0x11 &&
                    bytes[3] == 0xE0) {
                  dialogMessenger.showSnackBar(const SnackBar(
                    content: Text(
                        '⚠️ الملف بصيغة .xls القديمة — أعد حفظه بصيغة .xlsx من Excel'),
                    backgroundColor: Colors.orange,
                  ));
                  return;
                }

                final excel = Excel.decodeBytes(bytes);
                for (final table in excel.tables.keys) {
                  final sheet = excel.tables[table];
                  if (sheet == null) continue;

                  for (final row in sheet.rows) {
                    if (row.length > 6) {
                      final String task =
                          row[5]?.value?.toString().trim() ?? '';
                      final String rawPhone =
                          row[6]?.value?.toString().trim() ?? '';
                      final String phone = _normalizeAdminPhone(rawPhone);
                      if (phone.isEmpty) continue;

                      if (task == 'المدير') dirController.text = phone;
                      if (task == 'الناظر') nazirController.text = phone;
                      if (task == 'الحارس العام 1')
                        admin1Controller.text = phone;
                      if (task == 'الحارس العام 2')
                        admin2Controller.text = phone;
                      if (task == 'مساعد الحارس العام 1')
                        adminAst1Controller.text = phone;
                      if (task == 'مساعد الحارس العام 2')
                        adminAst2Controller.text = phone;
                      if (task == 'المقتصد') ecoController.text = phone;
                      if (task == 'الكاتب') secController.text = phone;
                      if (task == 'محضر المختبر') labController.text = phone;
                      if (task == 'الأمن الداخلي 1')
                        secIn1Controller.text = phone;
                      if (task == 'الأمن الداخلي 2')
                        secIn2Controller.text = phone;
                    }
                  }
                }
                dialogMessenger.showSnackBar(const SnackBar(
                  content: Text(
                      '✅ تم الاستيراد — اضغط على "حفظ" لتأكيد الرفع السحابي'),
                  backgroundColor: Colors.green,
                ));
              } catch (e) {
                dialogMessenger.showSnackBar(const SnackBar(
                  content: Text('❌ خطأ في قراءة ملف الإكسل'),
                  backgroundColor: Colors.red,
                ));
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
                'admin_dir': _normalizeAdminPhone(dirController.text).isNotEmpty
                    ? _normalizeAdminPhone(dirController.text)
                    : dirController.text.trim(),
                'admin_nazir':
                    _normalizeAdminPhone(nazirController.text).isNotEmpty
                        ? _normalizeAdminPhone(nazirController.text)
                        : nazirController.text.trim(),
                'admin_ext_1':
                    _normalizeAdminPhone(admin1Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(admin1Controller.text)
                        : admin1Controller.text.trim(),
                'admin_ext_2':
                    _normalizeAdminPhone(admin2Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(admin2Controller.text)
                        : admin2Controller.text.trim(),
                'admin_ast_1':
                    _normalizeAdminPhone(adminAst1Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(adminAst1Controller.text)
                        : adminAst1Controller.text.trim(),
                'admin_ast_2':
                    _normalizeAdminPhone(adminAst2Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(adminAst2Controller.text)
                        : adminAst2Controller.text.trim(),
                'admin_eco': _normalizeAdminPhone(ecoController.text).isNotEmpty
                    ? _normalizeAdminPhone(ecoController.text)
                    : ecoController.text.trim(),
                'admin_sec': _normalizeAdminPhone(secController.text).isNotEmpty
                    ? _normalizeAdminPhone(secController.text)
                    : secController.text.trim(),
                'admin_lab': _normalizeAdminPhone(labController.text).isNotEmpty
                    ? _normalizeAdminPhone(labController.text)
                    : labController.text.trim(),
                'admin_secin_1':
                    _normalizeAdminPhone(secIn1Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(secIn1Controller.text)
                        : secIn1Controller.text.trim(),
                'admin_secin_2':
                    _normalizeAdminPhone(secIn2Controller.text).isNotEmpty
                        ? _normalizeAdminPhone(secIn2Controller.text)
                        : secIn2Controller.text.trim(),
              };

              for (final entry in adminContacts.entries) {
                await prefs.setString(entry.key, entry.value);
              }
              _syncGlobalAdminPhonesFromMap(adminContacts);

              bool cloudSaved = false;
              String cloudError = '';
              if (schoolCode.isNotEmpty) {
                try {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(schoolCode)
                      .collection('settings')
                      .doc('admin_contacts')
                      .set({
                    'contacts': adminContacts,
                    'updated_at': FieldValue.serverTimestamp(),
                  }, SetOptions(merge: true)).timeout(
                          const Duration(seconds: 6));
                  cloudSaved = true;
                } catch (e) {
                  cloudError = e.toString();
                  debugPrint('Cloud Admin Contacts Save Error: $e');
                }
              }

              if (!ctx.mounted) return;
              Navigator.pop(ctx);

              messenger.showSnackBar(
                SnackBar(
                  content: Text(cloudSaved
                      ? '✅ تم حفظ أرقام الإدارة محلياً وسحابياً ☁️ بنجاح'
                      : '⚠️ تم الحفظ محلياً فقط (تعذر الرفع السحابي: $cloudError)'),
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

Widget buildAdminContactItem(
  String title,
  TextEditingController controller, {
  bool isReadOnly = false,
  BuildContext? context,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              TextField(
                controller: controller,
                readOnly: isReadOnly,
                style: TextStyle(
                    color: isReadOnly ? const Color(0xFFFDE047) : Colors.white,
                    fontSize: 12),
                decoration: InputDecoration(
                  hintText: 'أدخل رقم الهاتف...',
                  hintStyle: const TextStyle(color: Colors.grey, fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.only(top: 18.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'call',
                      context: context),
                  child: CircleAvatar(
                      radius: 13,
                      backgroundColor: Colors.blue[800],
                      child: const Icon(Icons.phone,
                          size: 12, color: Colors.white)),
                ),
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'whatsapp',
                      context: context),
                  child: const CircleAvatar(
                      radius: 13,
                      backgroundColor: Color(0xFF25D366),
                      child: Icon(Icons.wechat, size: 15, color: Colors.white)),
                ),
                InkWell(
                  onTap: () => _launchContactAction(controller.text, 'sms',
                      context: context),
                  child: CircleAvatar(
                      radius: 13,
                      backgroundColor: const Color(0xFF0284C7),
                      child:
                          const Icon(Icons.sms, size: 12, color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class AppThemeHelper {
  AppThemeHelper._();

  static bool isLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static LinearGradient pageGradient(BuildContext context) {
    if (isLight(context)) {
      return const LinearGradient(
        colors: [Color(0xFFE0ECFF), Color(0xFFF3F4F6)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );
    }
    return const LinearGradient(
      colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    );
  }

  static Color surface(BuildContext context) =>
      isLight(context) ? Colors.white : const Color(0xFF1F2937);

  static Color surfaceAlt(BuildContext context) =>
      isLight(context) ? const Color(0xFFF8FAFC) : const Color(0xFF111827);

  static Color cardMuted(BuildContext context) =>
      isLight(context) ? const Color(0xFFF1F5F9) : const Color(0xFF374151);

  static Color textPrimary(BuildContext context) =>
      isLight(context) ? const Color(0xFF111827) : Colors.white;

  static Color textSecondary(BuildContext context) =>
      isLight(context) ? const Color(0xFF475569) : Colors.white70;

  static Color accentTitle(BuildContext context) =>
      isLight(context) ? const Color(0xFFB45309) : const Color(0xFFFDE047);

  static Color accentLink(BuildContext context) =>
      isLight(context) ? const Color(0xFF0369A1) : const Color(0xFF38BDF8);

  static Color accentSubLink(BuildContext context) =>
      isLight(context) ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD);

  static Color border(BuildContext context) =>
      isLight(context) ? const Color(0xFFCBD5E1) : const Color(0xFF374151);
}

Future<void> openAppDocumentsFolder(BuildContext context) async {
  try {
    final String folderPath =
        await WeeklyAbsenceBridgeService.buildSafeOutputPath('');
    final Directory dir = Directory(folderPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    if (!kIsWeb && Platform.isWindows) {
      await Process.run('explorer.exe', [dir.path]);
      return;
    }

    if (!context.mounted) return;
    final List<File> files = dir.listSync().whereType<File>().toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    await showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeHelper.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 400,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.folder_open, color: Color(0xFF10B981)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '📂 مجلد الوثائق (${files.length} ملف)',
                        style: TextStyle(
                          color: AppThemeHelper.textPrimary(sheetCtx),
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close,
                          color: AppThemeHelper.textSecondary(sheetCtx)),
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
                Text(
                  dir.path,
                  style: TextStyle(
                      color: AppThemeHelper.accentLink(sheetCtx), fontSize: 11),
                ),
                const Divider(),
                Expanded(
                  child: files.isEmpty
                      ? Center(
                          child: Text(
                            'المجلد فارغ حالياً — ستظهر هنا جميع ملفات PDF و Excel المحفوظة.',
                            style: TextStyle(
                                color: AppThemeHelper.textSecondary(sheetCtx),
                                fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.builder(
                          itemCount: files.length,
                          itemBuilder: (_, idx) {
                            final f = files[idx];
                            final name =
                                f.path.split(Platform.pathSeparator).last;
                            final isPdf = name.toLowerCase().endsWith('.pdf');
                            return Card(
                              color: AppThemeHelper.cardMuted(sheetCtx),
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                leading: Icon(
                                  isPdf
                                      ? Icons.picture_as_pdf
                                      : Icons.table_view,
                                  color: isPdf
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF10B981),
                                ),
                                title: Text(
                                  name,
                                  style: TextStyle(
                                    color: AppThemeHelper.textPrimary(sheetCtx),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  DateFormat('yyyy-MM-dd HH:mm')
                                      .format(f.lastModifiedSync()),
                                  style: TextStyle(
                                      color: AppThemeHelper.textSecondary(
                                          sheetCtx),
                                      fontSize: 10),
                                ),
                                trailing: IconButton(
                                  icon: Icon(Icons.open_in_new,
                                      color:
                                          AppThemeHelper.accentLink(sheetCtx),
                                      size: 19),
                                  onPressed: () => OpenFile.open(f.path),
                                ),
                                onTap: () => OpenFile.open(f.path),
                              ),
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
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('⚠️ تعذر فتح مجلد الوثائق: $e'),
            backgroundColor: Colors.red),
      );
    }
  }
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

  Future.delayed(const Duration(seconds: 2), () {
    DocumentPrewarmService.schedulePrewarm();
  });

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
          title: 'التدبير الإداري',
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
          themeMode: themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            scaffoldBackgroundColor: const Color(0xFFF3F4F6),
            cardColor: Colors.white,
            dividerColor: const Color(0xFFE2E8F0),
            primarySwatch: Colors.blue,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1E40AF),
              brightness: Brightness.light,
              surface: Colors.white,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1E40AF),
              foregroundColor: Colors.white,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: Colors.white,
              titleTextStyle: TextStyle(
                  color: Color(0xFF111827),
                  fontWeight: FontWeight.bold,
                  fontSize: 16),
              contentTextStyle:
                  TextStyle(color: Color(0xFF1F2937), fontSize: 13),
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Colors.white,
            ),
            inputDecorationTheme: InputDecorationTheme(
              border:
              OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            textTheme: const TextTheme(
              bodyLarge: TextStyle(color: Color(0xFF111827)),
              bodyMedium: TextStyle(color: Color(0xFF1F2937)),
              bodySmall: TextStyle(color: Color(0xFF475569)),
            ),
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF111827),
            cardColor: const Color(0xFF1F2937),
            dividerColor: const Color(0xFF374151),
            primarySwatch: Colors.blue,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF38BDF8),
              brightness: Brightness.dark,
              surface: const Color(0xFF1F2937),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1E40AF),
              foregroundColor: Colors.white,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: Color(0xFF1F2937),
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Color(0xFF1F2937),
            ),
          ),
          home: const ForceUpdateGate(
            appKey: 'arjan_idari_erp',
            child: ActivationWrapper(),
          ),
        );
      },
    );
  }
}
