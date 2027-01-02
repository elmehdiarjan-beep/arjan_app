part of 'main.dart';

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

  factory PendingMassarEdit.fromJson(Map<String, dynamic> json) =>
      PendingMassarEdit(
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

// 🟢 محرك استيراد وأرشفة رسائل SMS وواتساب القديمة (أولياء الأمور + الأساتذة)
String _normalizeLegacyPhone9(String raw) {
  String digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 9) {
    return digits.substring(digits.length - 9);
  }
  return '';
}

String _normalizeLegacyArabic(String s) {
  return s
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('الأستاذة', '')
      .replaceAll('الاستاذة', '')
      .replaceAll('الأستاذ', '')
      .replaceAll('الاستاذ', '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
}

String _classifyLegacyStudentCategory(String text) {
  if (text.contains('غياب') ||
      text.contains('غائب') ||
      text.contains('تأخر') ||
      text.contains('التأخر')) {
    return 'ملف الغياب و التاخر المتكرر';
  }
  if (text.contains('الهاتف') ||
      text.contains('تشويش') ||
      text.contains('فوضى') ||
      text.contains('هندام') ||
      text.contains('طابلية') ||
      text.contains('أدوات') ||
      text.contains('لوازم') ||
      text.contains('كتابة الدروس') ||
      text.contains('سلوك')) {
    return 'ملف المواظبة و السلوك';
  }
  if (text.contains('التزام') ||
      text.contains('إلتزام') ||
      text.contains('انقطاع') ||
      text.contains('تشطيب') ||
      text.contains('عدم الالتحاق')) {
    return 'ملف الالتزامات و الاشعارات';
  }
  if (text.contains('صحية') ||
      text.contains('مرض') ||
      text.contains('إسعاف') ||
      text.contains('حادثة')) {
    return 'ملف الحالات الصحية و الطارئة';
  }
  if (text.contains('تسجيل') ||
      text.contains('تأمين') ||
      text.contains('وثائق')) {
    return 'ملف التسجيل و اداء الواجبات';
  }
  // أي رسالة غير مصنفة تُحفظ تلقائياً كـ "رسالة حرة" وتظهر في الملف الإحصائي الشامل
  return 'رسالة حرة';
}

String _classifyLegacyTeacherCategory(String text) {
  if (text.contains('تقرير الصفر') ||
      text.contains('مسك النقط') ||
      text.contains('فروض')) {
    return 'ملف تتبع المردودية والنقط';
  }
  if (text.contains('مخالفة') ||
      text.contains('الهاتف') ||
      text.contains('تشويش') ||
      text.contains('انضباط')) {
    return 'ملف تتبع الحالات الانضباطية';
  }
  if (text.contains('غياب') || text.contains('تأخر')) {
    return 'ملف المواظبة والغياب';
  }
  return 'رسالة حرة';
}

String _parseLegacyDateToIso(String rawDate) {
  final cleaned = rawDate.trim();
  final parts = cleaned.split(RegExp(r'[/\-.]'));
  if (parts.length == 3) {
    int? p0 = int.tryParse(parts[0]);
    int? p1 = int.tryParse(parts[1]);
    int? p2 = int.tryParse(parts[2]);
    if (p0 != null && p1 != null && p2 != null) {
      int year = p0 > 1900 ? p0 : (p2 < 100 ? 2000 + p2 : p2);
      int month = p0 > 1900 ? p1 : (p1 > 12 ? p0 : p1);
      int day = p0 > 1900 ? p2 : (p1 > 12 ? p1 : p0);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
      }
    }
  }
  return DateFormat('yyyy-MM-dd').format(DateTime.now());
}

List<dynamic> _parseRawLegacyChatText(String rawText) {
  final List<dynamic> results = [];
  final lines = rawText
      .replaceAll('\u200e', '')
      .replaceAll('\u200f', '')
      .split(RegExp(r'\r\n|\n|\r'));

  // صيغة واتساب Android و iOS: 12/10/2026, 10:15 - المرسل: النص
  final RegExp waRegex = RegExp(
    r'^\[?(\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4})[,\s]+\d{1,2}:\d{2}(?::\d{2})?(?:\s*[APMapm]{2})?\]?\s*[-–]?\s*([^:]+):\s*(.+)$',
  );

  Map<String, dynamic>? currentEntry;
  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.contains('الرسائل والمكالمات مشفرة') ||
        line.contains('end-to-end encrypted')) continue;

    final match = waRegex.firstMatch(line);
    if (match != null) {
      if (currentEntry != null) results.add(currentEntry);
      currentEntry = {
        'date': _parseLegacyDateToIso(match.group(1) ?? ''),
        'sender': (match.group(2) ?? '').trim(),
        'body': (match.group(3) ?? '').trim(),
      };
    } else if (currentEntry != null) {
      currentEntry['body'] = '${currentEntry['body']}\n$line';
    } else {
      // سطر رسالة عادي (من SMS أو نسخ مباشر بدون تاريخ)
      results.add({
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'sender': '',
        'body': line,
      });
    }
  }
  if (currentEntry != null) results.add(currentEntry);
  return results;
}

Future<void> showLegacyMessagesImportDialog(
  BuildContext context, {
  required String schoolCode,
  required String adminPhone,
  required String defaultAuthor,
  required Map<String, dynamic> currentStudentLogs,
  String defaultMode = 'auto', // 'auto' | 'student' | 'teacher'
  VoidCallback? onImportCompleted,
}) async {
  final TextEditingController pasteCtrl = TextEditingController();
  String importMode = defaultMode;
  String commSource = 'واتساب قديم 🟢';
  Map<String, dynamic>? forcedStudent;
  Map<String, dynamic>? forcedTeacher;
  bool isProcessing = false;

  final List<dynamic> allTeachers =
      generateTeachersPortalData(globalTimetableRows, globalProfsRows);

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDialogState) {
        Future<void> processImportedText(String rawText) async {
          if (rawText.trim().isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content:
                      Text('⚠️ النص فارغ! الصق الرسائل أو اختر ملفاً أولاً')),
            );
            return;
          }

          setDialogState(() => isProcessing = true);
          final List<dynamic> parsedItems = _parseRawLegacyChatText(rawText);

          // تجهيز فهرس الهواتف السريع للتلاميذ والأساتذة
          final Map<String, dynamic> phoneToStudent = {};
          for (final s in globalStudentsData) {
            for (final key in [
              'tuteur_phone',
              'father_phone',
              'mother_phone'
            ]) {
              final p9 = _normalizeLegacyPhone9((s[key] ?? '').toString());
              if (p9.isNotEmpty) phoneToStudent[p9] = s;
            }
          }

          final Map<String, dynamic> phoneToTeacher = {};
          for (final t in allTeachers) {
            final p9 = _normalizeLegacyPhone9((t['phone'] ?? '').toString());
            if (p9.isNotEmpty) phoneToTeacher[p9] = t;
          }

          final prefs = await SharedPreferences.getInstance();
          final String cleanCode = schoolCode.trim();
          final String storageKey = '${cleanCode}_$adminPhone';

          Map<String, dynamic> teacherLogs = {};
          try {
            final rawT = prefs.getString('saved_teacher_logs_$storageKey');
            if (rawT != null && rawT.isNotEmpty) {
              teacherLogs = Map<String, dynamic>.from(jsonDecode(rawT));
            }
          } catch (_) {}

          int importedStudentsCount = 0;
          int importedTeachersCount = 0;
          int skippedCount = 0;
          final Set<String> touchedStudentCodes = {};
          final Set<String> touchedTeacherCodes = {};

          for (final rawMsg in parsedItems) {
            final msgMap = Map<String, dynamic>.from(rawMsg as Map);
            final String dateStr = (msgMap['date'] ?? '').toString();
            final String sender = (msgMap['sender'] ?? '').toString();
            final String body = (msgMap['body'] ?? '').toString().trim();
            if (body.length < 2) continue;

            final String fullSearchBlob = '$sender $body';
            Map<String, dynamic>? matchedStudent =
                importMode == 'student' ? forcedStudent : null;
            Map<String, dynamic>? matchedTeacher =
                importMode == 'teacher' ? forcedTeacher : null;

            // 1. المطابقة عبر أرقام الهواتف الموجودة في المرسل أو نص الرسالة
            if (matchedStudent == null && matchedTeacher == null) {
              final phoneMatches = RegExp(r'(?:\+212|00212|0)[567]\d{8}')
                  .allMatches(fullSearchBlob);
              for (final pm in phoneMatches) {
                final p9 = _normalizeLegacyPhone9(pm.group(0) ?? '');
                if (importMode != 'teacher' && phoneToStudent.containsKey(p9)) {
                  matchedStudent =
                      Map<String, dynamic>.from(phoneToStudent[p9] as Map);
                  break;
                }
                if (importMode != 'student' && phoneToTeacher.containsKey(p9)) {
                  matchedTeacher =
                      Map<String, dynamic>.from(phoneToTeacher[p9] as Map);
                  break;
                }
              }
            }

            // 2. المطابقة عبر اسم الأستاذ (في المرسل أو داخل الرسالة)
            if (matchedStudent == null &&
                matchedTeacher == null &&
                importMode != 'student') {
              final normSender = _normalizeLegacyArabic(sender);
              final normBlob = _normalizeLegacyArabic(fullSearchBlob);
              for (final t in allTeachers) {
                final tName =
                    _normalizeLegacyArabic((t['name'] ?? '').toString());
                if (tName.length >= 5 &&
                    (normSender.contains(tName) || normBlob.contains(tName))) {
                  matchedTeacher = Map<String, dynamic>.from(t as Map);
                  break;
                }
              }
            }

            // 3. المطابقة عبر اسم التلميذ أو رمز مسار داخل الرسالة
            if (matchedStudent == null &&
                matchedTeacher == null &&
                importMode != 'teacher') {
              final normBlob = _normalizeLegacyArabic(fullSearchBlob);
              for (final s in globalStudentsData) {
                final stCode = (s['code'] ?? '').toString().trim();
                final stName =
                    _normalizeLegacyArabic((s['name'] ?? '').toString());
                if ((stCode.isNotEmpty && fullSearchBlob.contains(stCode)) ||
                    (stName.length >= 6 && normBlob.contains(stName))) {
                  matchedStudent = Map<String, dynamic>.from(s as Map);
                  break;
                }
              }
            }

            // 4. الحفظ في أرشيف التلاميذ (بوابة أولياء الأمور + الملف الإحصائي الشامل)
            if (matchedStudent != null) {
              final String stCode = (matchedStudent['code'] ?? '').toString();
              if (stCode.isNotEmpty) {
                currentStudentLogs[stCode] ??= {
                  'calls_count': 0,
                  'notifications_count': 0,
                  'parent_visits': 0,
                  'violation_type': 'سلوك',
                  'violation_count': 0,
                  'last_violation': body,
                  'communication_type': commSource,
                  'responded': 'لا',
                  'attended': 'لا',
                  'resolved': 'لا',
                  'author': defaultAuthor,
                  'archive_category': 'رسالة حرة',
                  'history': [],
                };
                final log = Map<String, dynamic>.from(
                    currentStudentLogs[stCode] as Map);
                final List<dynamic> history =
                    List<dynamic>.from(log['history'] ?? []);
                final bool alreadyExists = history.any(
                  (h) =>
                      (h['date'] ?? '') == dateStr &&
                      (h['violation'] ?? '').toString().trim() == body,
                );
                if (!alreadyExists) {
                  final String category = _classifyLegacyStudentCategory(body);
                  history.add({
                    'date': dateStr,
                    'category': category,
                    'violation': body,
                    'author': sender.isNotEmpty
                        ? '$defaultAuthor ($sender)'
                        : defaultAuthor,
                  });
                  log['history'] = history;
                  log['notifications_count'] =
                      (log['notifications_count'] ?? 0) + 1;
                  log['violation_count'] = history.length;
                  log['last_violation'] = body;
                  log['archive_category'] = category;
                  log['communication_type'] = commSource;
                  currentStudentLogs[stCode] = log;
                  touchedStudentCodes.add(stCode);
                  importedStudentsCount++;
                }
                continue;
              }
            }

            // 5. الحفظ في أرشيف الأساتذة (بوابة الأساتذة + الملف الإحصائي الشامل)
            if (matchedTeacher != null) {
              final String tCode = (matchedTeacher['code'] ?? '').toString();
              if (tCode.isNotEmpty) {
                teacherLogs[tCode] ??= {
                  'calls_count': 0,
                  'notifications_count': 0,
                  'responded': 'لا',
                  'followed_up': 'لا',
                  'history': [],
                };
                final tLog =
                    Map<String, dynamic>.from(teacherLogs[tCode] as Map);
                final List<dynamic> tHistory =
                    List<dynamic>.from(tLog['history'] ?? []);
                final bool alreadyExists = tHistory.any(
                  (h) =>
                      (h['date'] ?? '') == dateStr &&
                      (h['details'] ?? '').toString().trim() == body,
                );
                if (!alreadyExists) {
                  final String tCategory = _classifyLegacyTeacherCategory(body);
                  tHistory.add({
                    'date': dateStr,
                    'category': tCategory,
                    'details': body,
                    'communication_type': commSource,
                    'author': sender.isNotEmpty ? sender : defaultAuthor,
                  });
                  tLog['history'] = tHistory;
                  tLog['notifications_count'] =
                      (tLog['notifications_count'] ?? 0) + 1;
                  tLog['last_notification'] = body;
                  tLog['archive_category'] = tCategory;
                  tLog['communication_type'] = commSource;
                  teacherLogs[tCode] = tLog;
                  touchedTeacherCodes.add(tCode);
                  importedTeachersCount++;
                }
                continue;
              }
            }

            skippedCount++;
          }

          // حفظ التلاميذ محلياً وسحابياً
          if (touchedStudentCodes.isNotEmpty) {
            ConductBehaviorManager.syncFromArchiveLogs(currentStudentLogs);
            await ConductBehaviorManager.saveToStorage(cleanCode);
            await prefs.setString('saved_student_logs_$storageKey',
                jsonEncode(currentStudentLogs));
            await prefs.setString('backup_student_logs_$cleanCode',
                jsonEncode(currentStudentLogs));
            for (final sc in touchedStudentCodes) {
              await ScalableSchoolCloudService.saveSingleStudentArchive(
                cleanCode,
                sc,
                Map<String, dynamic>.from(currentStudentLogs[sc] as Map),
              );
            }
          }

          // حفظ الأساتذة محلياً وسحابياً
          if (touchedTeacherCodes.isNotEmpty) {
            await prefs.setString(
                'saved_teacher_logs_$storageKey', jsonEncode(teacherLogs));
            await prefs.setString(
                'backup_teacher_logs_$cleanCode', jsonEncode(teacherLogs));
            for (final tc in touchedTeacherCodes) {
              await ScalableSchoolCloudService.saveSingleTeacherArchive(
                cleanCode,
                tc,
                Map<String, dynamic>.from(teacherLogs[tc] as Map),
              );
            }
          }

          setDialogState(() => isProcessing = false);
          if (ctx.mounted) Navigator.pop(ctx);
          onImportCompleted?.call();

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '✅ تم استيراد $importedStudentsCount إشعار تلميذ و $importedTeachersCount ملاحظة أستاذ في الملف الإحصائي الشامل (رسالة حرة)${skippedCount > 0 ? ' | لم يُطابق: $skippedCount' : ''}',
                ),
                backgroundColor: Colors.green,
                duration: const Duration(seconds: 5),
              ),
            );
          }
        }

        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Row(
              children: [
                Icon(Icons.history_edu, color: Color(0xFFFDE047), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '📥 استيراد رسائل SMS وواتساب القديمة (رسالة حرة)',
                    style: TextStyle(
                        color: Color(0xFFFDE047),
                        fontSize: 14,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '• أي رسالة لا تطابق ملفات الغياب أو السلوك تُصنَّف تلقائياً كـ «رسالة حرة» وتُدمج في الملف الإحصائي الشامل.',
                      style: TextStyle(
                          color: Color(0xFF93C5FD), fontSize: 11, height: 1.4),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: importMode,
                      dropdownColor: const Color(0xFF111827),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'طريقة الربط بالمستفيد',
                        labelStyle:
                            TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                        filled: true,
                        fillColor: Color(0xFF111827),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'auto',
                            child: Text(
                                '🤖 تعرّف تلقائي ذكي (من الأرقام والأسماء)')),
                        DropdownMenuItem(
                            value: 'student',
                            child: Text(
                                '👨‍👩‍👧 ربط المحادثة كاملة بتلميذ محدد')),
                        DropdownMenuItem(
                            value: 'teacher',
                            child:
                                Text('👨‍🏫 ربط المحادثة كاملة بأستاذ محدد')),
                      ],
                      onChanged: (v) =>
                          setDialogState(() => importMode = v ?? 'auto'),
                    ),
                    if (importMode == 'student') ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: forcedStudent?['code']?.toString(),
                        isExpanded: true,
                        dropdownColor: const Color(0xFF111827),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'اختر التلميذ المعني بالمحادثة',
                          filled: true,
                          fillColor: Color(0xFF111827),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: globalStudentsData
                            .map((s) => DropdownMenuItem<String>(
                                  value: (s['code'] ?? '').toString(),
                                  child: Text('${s['name']} (${s['class']})',
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (code) {
                          setDialogState(() {
                            forcedStudent = globalStudentsData.firstWhere(
                              (s) => (s['code'] ?? '').toString() == code,
                              orElse: () => <String, dynamic>{},
                            );
                          });
                        },
                      ),
                    ],
                    if (importMode == 'teacher') ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: forcedTeacher?['code']?.toString(),
                        isExpanded: true,
                        dropdownColor: const Color(0xFF111827),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'اختر الأستاذ المعني بالمحادثة',
                          filled: true,
                          fillColor: Color(0xFF111827),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: allTeachers
                            .map((t) => DropdownMenuItem<String>(
                                  value: (t['code'] ?? '').toString(),
                                  child: Text('${t['name']} (${t['subject']})',
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (code) {
                          setDialogState(() {
                            forcedTeacher = allTeachers.firstWhere(
                              (t) => (t['code'] ?? '').toString() == code,
                              orElse: () => <String, dynamic>{},
                            );
                          });
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: commSource,
                      dropdownColor: const Color(0xFF111827),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'مصدر الرسائل المستوردة',
                        filled: true,
                        fillColor: Color(0xFF111827),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'واتساب قديم 🟢',
                            child: Text('واتساب قديم 🟢 (Export Chat .txt)')),
                        DropdownMenuItem(
                            value: 'SMS قديم 📱',
                            child: Text('رسائل SMS قديمة 📱')),
                      ],
                      onChanged: (v) => setDialogState(
                          () => commSource = v ?? 'واتساب قديم 🟢'),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: isProcessing
                          ? null
                          : () async {
                              const XTypeGroup txtGroup = XTypeGroup(
                                label: 'WhatsApp / SMS Files',
                                extensions: ['txt', 'csv'],
                              );
                              final XFile? file = await openFile(
                                  acceptedTypeGroups: [txtGroup]);
                              if (file == null) return;
                              final bytes = await file.readAsBytes();
                              String content;
                              try {
                                content =
                                    utf8.decode(bytes, allowMalformed: true);
                              } catch (_) {
                                content = latin1.decode(bytes);
                              }
                              await processImportedText(content);
                            },
                      icon: const Icon(Icons.upload_file,
                          color: Colors.white, size: 18),
                      label: const Text(
                        '📂 اختيار ملف تصدير واتساب (.txt) أو SMS',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF15803D),
                        minimumSize: const Size(double.infinity, 40),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: pasteCtrl,
                      maxLines: 5,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11.5),
                      decoration: InputDecoration(
                        hintText:
                            'أو الصق هنا مباشرة الرسائل القديمة من واتساب ويب أو SMS...',
                        hintStyle: const TextStyle(
                            color: Colors.white38, fontSize: 11),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: 'لصق من الحافظة',
                          icon: const Icon(Icons.content_paste,
                              color: Color(0xFF38BDF8)),
                          onPressed: () async {
                            final data =
                                await Clipboard.getData(Clipboard.kTextPlain);
                            if (data?.text != null) {
                              setDialogState(
                                  () => pasteCtrl.text = data!.text!);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isProcessing ? null : () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton.icon(
                onPressed: isProcessing
                    ? null
                    : () => processImportedText(pasteCtrl.text),
                icon: const Icon(Icons.auto_awesome,
                    size: 16, color: Colors.black),
                label: Text(
                  isProcessing ? 'جاري الفرز...' : 'فرز وأرشفة النص الملصوق',
                  style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFDE047)),
              ),
            ],
          ),
        );
      },
    ),
  );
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
  String? _pendingTeacherAlertStudentCode;
  String? _selectedTrackingNotifId;
  StreamSubscription<DocumentSnapshot>? _schoolDocSubscription;
  StreamSubscription<QuerySnapshot>? _studentArchiveSubscription;
  Timer? _copyHoldTimer;
  static int _notifCounter = 0;

  String _generateNotificationId(String studentCode) {
    _notifCounter++;
    return 'N_${DateTime.now().microsecondsSinceEpoch}_${studentCode}_$_notifCounter';
  }

  String _normSearchAr(String s) {
    return s
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  bool _isStudentFemale(Map<dynamic, dynamic> student) {
    final g = (student['gender'] ?? student['sexe'] ?? '').toString();
    final nm = (student['name'] ?? student['full_name'] ?? '').toString();
    return WeeklyAbsenceBridgeService._detectIsFemale(g, nm);
  }

  Future<bool> _launchSmsOrCopyFallback(
    String pathOrPhones,
    String body, {
    String? errorText,
  }) async {
    final encodedBody = Uri.encodeComponent(body);
    final smsUri = Uri.parse('sms:$pathOrPhones?body=$encodedBody');
    final smstoUri = Uri.parse('smsto:$pathOrPhones?body=$encodedBody');
    try {
      final launched =
          await launchUrl(smsUri, mode: LaunchMode.externalApplication);
      if (launched) return true;
    } catch (_) {}
    try {
      final launched =
          await launchUrl(smstoUri, mode: LaunchMode.externalApplication);
      if (launched) return true;
    } catch (_) {}
    if (!kIsWeb && Platform.isWindows) {
      await Clipboard.setData(
          ClipboardData(text: 'الأرقام: $pathOrPhones\n\n$body'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '📋 لا يوجد تطبيق SMS افتراضي على الحاسوب — تم نسخ الأرقام ونص الرسالة للحافظة!'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return false;
    }
    return _launchExternalFast(
      smsUri,
      fallbackUri: smstoUri,
      errorText: errorText ?? '❌ تعذر فتح تطبيق الرسائل النصية',
    );
  }

  void _ensureHistoryItemFields(
    Map<String, dynamic> item,
    String studentCode,
    int index,
    Map<String, dynamic> parentLog,
  ) {
    final dt = (item['date'] ?? '').toString().trim();
    final viol = (item['violation'] ?? item['title'] ?? '').toString().trim();
    final existingId = (item['notification_id'] ?? '').toString().trim();
    if (existingId.isEmpty) {
      final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
      item['notification_id'] =
          'LEG_${studentCode}_${dayOnly}_${viol.hashCode.abs()}_$index';
    }
    if (item['responded'] != 'نعم' && item['responded'] != 'لا') {
      item['responded'] = parentLog['responded'] == 'نعم' ? 'نعم' : 'لا';
    }
    if (item['attended'] != 'نعم' && item['attended'] != 'لا') {
      item['attended'] = parentLog['attended'] == 'نعم' ? 'نعم' : 'لا';
    }
    if (item['resolved'] != 'نعم' && item['resolved'] != 'لا') {
      item['resolved'] = parentLog['resolved'] == 'نعم' ? 'نعم' : 'لا';
    }
  }

  void _recalcLogSummaryFromHistory(Map<String, dynamic> log) {
    final rawHist = log['history'];
    if (rawHist is! List || rawHist.isEmpty) return;
    final maps = rawHist.whereType<Map>().toList();
    if (maps.isEmpty) return;
    final last = maps.last;
    log['responded'] = last['responded'] == 'نعم' ? 'نعم' : 'لا';
    log['attended'] = last['attended'] == 'نعم' ? 'نعم' : 'لا';
    log['resolved'] = last['resolved'] == 'نعم' ? 'نعم' : 'لا';
    log['notifications_count'] = maps.length;
  }

  /// جلب جميع ملاحظات الأساتذة الخاصة بتلميذ من أرشيف الأساتذة (محلي + سحابي) والملف الإحصائي الشامل
  Future<List<String>> _loadTeacherNotesForStudent(
    Map<String, dynamic> student,
  ) async {
    final stCode = (student['code'] ?? '').toString().trim().toUpperCase();
    final stNameNorm = _normSearchAr(
        (student['name'] ?? student['full_name'] ?? '').toString());
    if (stCode.isEmpty && stNameNorm.isEmpty) return [];

    final prefs = await SharedPreferences.getInstance();
    final Map<String, Map<String, dynamic>> tLogs = {};

    for (final key in prefs.getKeys()) {
      if (key.contains('teacher_logs')) {
        try {
          final raw = prefs.getString(key);
          if (raw != null && raw.isNotEmpty) {
            final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
            decoded.forEach((k, v) {
              if (v is Map) tLogs[k] = Map<String, dynamic>.from(v);
            });
          }
        } catch (_) {}
      }
    }

    if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('schools')
            .doc(_schoolCode)
            .collection('teacher_archive')
            .get()
            .timeout(const Duration(seconds: 4));
        for (final doc in snap.docs) {
          tLogs[doc.id] = Map<String, dynamic>.from(doc.data());
        }
      } catch (_) {}
    }

    final allTeachers =
        generateTeachersPortalData(globalTimetableRows, globalProfsRows);
    final Map<String, String> codeToSubject = {};
    for (final t in allTeachers) {
      if (t is Map) {
        final tc = (t['code'] ?? '').toString().trim();
        final subj = (t['subject'] ?? '').toString().trim();
        if (tc.isNotEmpty && subj.isNotEmpty && subj != 'غير محدد') {
          codeToSubject[tc] = WeeklyAbsenceBridgeService._translateSubj(subj);
        }
      }
    }

    final List<String> formattedNotes = [];
    final Set<String> seen = {};

    void tryAddNote(String subjectRaw, String noteRaw) {
      final cleanNote = noteRaw.trim();
      if (cleanNote.isEmpty) return;
      final cleanSubj =
          subjectRaw.trim().isNotEmpty && subjectRaw.trim() != 'غير محدد'
              ? subjectRaw.trim()
              : 'المادة';
      final line = 'أستاذ $cleanSubj : $cleanNote';
      if (seen.add(line)) {
        formattedNotes.add(line);
      }
    }

    tLogs.forEach((tCode, log) {
      final subject = codeToSubject[tCode] ?? 'المادة';
      final hist = log['history'];
      final topReply = (log['reply_details'] ?? '').toString().trim();
      if (hist is List && hist.isNotEmpty) {
        for (final rawItem in hist) {
          if (rawItem is! Map) continue;
          final details = (rawItem['details'] ?? '').toString();
          final itemReply = (rawItem['reply_details'] ?? '').toString().trim();
          final effectiveReply = itemReply.isNotEmpty
              ? itemReply
              : (hist.length == 1 ? topReply : '');
          if (effectiveReply.isEmpty) continue;
          final blobNorm = _normSearchAr('$details $effectiveReply');
          final mentionsStudent =
              (stCode.isNotEmpty &&
                  ('$details $effectiveReply').toUpperCase().contains(stCode)) ||
                  (stNameNorm.length >= 4 && blobNorm.contains(stNameNorm));
          if (!mentionsStudent) continue;
          tryAddNote(subject, effectiveReply);
        }
      } else if (topReply.isNotEmpty) {
        final lastNotif = (log['last_notification'] ?? '').toString();
        final blobNorm = _normSearchAr('$lastNotif $topReply');
        final mentionsStudent =
            (stCode.isNotEmpty &&
                ('$lastNotif $topReply').toUpperCase().contains(stCode)) ||
                (stNameNorm.length >= 4 && blobNorm.contains(stNameNorm));
        if (mentionsStudent) {
          tryAddNote(subject, topReply);
        }
      }
    });

    try {
      final compEntries = await ShardedArchiveService.getAllArchivedEntries(
        category: ShardedArchiveService.catComprehensive,
        syncCloud: false,
      ) as List;
      for (final raw in compEntries) {
        if (raw is! Map) continue;
        final portal = (raw['portal'] ?? '').toString();
        final mCode =
        (raw['massar_code'] ?? '').toString().trim().toUpperCase();
        final msg = (raw['message'] ?? '').toString();
        final isTeacherSource =
            portal.contains('الأساتذة') || portal.contains('الاساتذة');
        if (!isTeacherSource) continue;
        final extra = raw['extra'] is Map ? raw['extra'] as Map : {};
        final replyOnly = (extra['reply_details'] ?? '').toString().trim();
        if (replyOnly.isEmpty) continue;
        final match = (stCode.isNotEmpty && mCode == stCode) ||
            (stCode.isNotEmpty &&
                ('$msg $replyOnly').toUpperCase().contains(stCode)) ||
            (stNameNorm.length >= 4 &&
                _normSearchAr('$msg $replyOnly').contains(stNameNorm));
        if (match) {
          final subj = (extra['subject'] ?? 'المادة').toString();
          tryAddNote(subj, replyOnly);
        }
      }
    } catch (_) {}

    return formattedNotes;
  }

  String _cleanPhoneForCallOrSms(String raw) => toLocalMoroccanPhone(raw);

  String _cleanPhoneForWhatsApp(String raw) => normalizeMoroccanPhone(raw);

  Future<bool> _launchExternalFast(Uri primaryUri,
      {Uri? fallbackUri, String? errorText}) async {
    try {
      bool launched =
          await launchUrl(primaryUri, mode: LaunchMode.externalApplication);
      if (!launched && fallbackUri != null) {
        launched =
            await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
      }
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorText ?? '⚠️ تعذر فتح التطبيق المطلوب'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return launched;
    } catch (e) {
      if (fallbackUri != null) {
        try {
          final fallbackOk = await launchUrl(fallbackUri,
              mode: LaunchMode.externalApplication);
          if (fallbackOk) return true;
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorText ?? '⚠️ تعذر فتح التطبيق المطلوب: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }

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

  Future<void> _launchExternalUrlFast(Uri primaryUri,
      {Uri? fallbackUri, String? errorMsg}) async {
    try {
      bool launched =
          await launchUrl(primaryUri, mode: LaunchMode.externalApplication);
      if (!launched && fallbackUri != null) {
        launched =
            await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
      }
      if (!launched) {
        await launchUrl(primaryUri, mode: LaunchMode.platformDefault);
      }
    } catch (e) {
      if (fallbackUri != null) {
        try {
          await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
          return;
        } catch (_) {}
      }
      if (mounted && errorMsg != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMsg)));
      }
    }
  }

  Future<void> _startBatchTeacherWhatsAppSendingWithCustomMessage(
      List<dynamic> recipients, String message) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      var recipient = recipients[i];
      String rawPhone = '';
      String name = '';

      if (recipient is Map) {
        rawPhone = (recipient['phone'] ?? '').toString().trim();
        name = recipient['name']?.toString() ?? '';
      } else {
        rawPhone = recipient.toString().trim();
      }

      String cleanPhone = _cleanPhoneForWhatsApp(rawPhone);
      if (cleanPhone.isEmpty) continue;

      String personalizedMsg = message.replaceAll(r'$studentName', name);
      String encodedMsg = Uri.encodeComponent(personalizedMsg);
      final Uri waUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMsg');
      final Uri waAppUri =
          Uri.parse('whatsapp://send?phone=$cleanPhone&text=$encodedMsg');

      await _launchExternalUrlFast(waUri,
          fallbackUri: waAppUri, errorMsg: '❌ تعذر فتح تطبيق واتساب');

      if (i < recipients.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('الطابور التتابعي',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
              content: Text(
                  'التقدم: (${i + 1} من ${recipients.length})\nاضغط "التالي" للمستلم الموالي.',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إيقاف',
                        style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي',
                      style: TextStyle(color: Colors.white)),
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
    _studentArchiveSubscription?.cancel();
    if (_schoolCode.isEmpty) return;
    _studentArchiveSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(_schoolCode)
        .collection('student_archive')
        .snapshots()
        .listen((snap) {
      if (snap.docs.isNotEmpty && mounted) {
        Map<String, dynamic> incoming = {};
        for (var doc in snap.docs) {
          incoming[doc.id] = doc.data();
        }
        setState(() {
          _studentLogs = _mergeStudentLogs(_studentLogs, incoming);
        });
      }
    });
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

    String cleanedRegion =
        rawRegion.replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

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
    _copyHoldTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _schoolDocSubscription?.cancel();
    _studentArchiveSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_pendingWhatsAppStudentCode != null) {
        final code = _pendingWhatsAppStudentCode!;
        _pendingWhatsAppStudentCode = null;
        _showWhatsAppConfirmationDialog(code);
      } else if (_pendingTeacherAlertStudentCode != null) {
        final tCode = _pendingTeacherAlertStudentCode!;
        _pendingTeacherAlertStudentCode = null;
        _showSpecificTeacherNotificationDialog(tCode);
      }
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
    final now = DateTime.now();
    final String currentDate = DateFormat('yyyy-MM-dd').format(now);
    final String currentStamp = DateFormat('yyyy-MM-dd HH:mm').format(now);
    final String notifId = _generateNotificationId(studentCode);

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    final bool isDupSameDay = history.any((h) =>
        h is Map &&
        (h['date'] ?? '').toString().startsWith(currentDate) &&
        (h['violation'] ?? '').toString().trim() == messageContent.trim() &&
        (h['communication_type'] ?? '') == communicationType);

    String existingFirst =
        (log['first_author'] ?? log['author'] ?? '').toString().trim();
    String firstAuthor =
        (existingFirst.isNotEmpty && existingFirst != 'الإدارة')
            ? existingFirst
            : _currentAdminName;

    if (!isDupSameDay) {
      history.add({
        'notification_id': notifId,
        'date': currentDate,
        'sent_at': currentStamp,
        'category': category,
        'violation': messageContent,
        'communication_type': communicationType,
        'author': firstAuthor,
        'responded': 'لا',
        'attended': 'لا',
        'resolved': 'لا',
      });
      log['history'] = history;
      log['notifications_count'] = history.length;
      log['violation_count'] = history.length;
      _selectedTrackingNotifId = notifId;
    }

    log['communication_type'] = communicationType;
    log['last_violation'] = messageContent;
    log['last_sent_date'] = currentStamp;
    log['archive_category'] = category;
    log['first_author'] = firstAuthor;
    log['author'] = firstAuthor;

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
    await _syncDataToCloudAndMemory(targetStudentCode: studentCode);
  }

  Future<void> _processDailyAbsenceSms(List<dynamic> selectedStudents) async {
    Set<String> uniquePhones = {};
    final String genericMessage =
        'السلام عليكم، نخبركم بتسجيل غياب ابنكم/ابنتكم عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';

    for (var student in selectedStudents) {
      final st = Map<String, dynamic>.from(student as Map);
      final String tuteur =
          _cleanPhoneForCallOrSms((st['tuteur_phone'] ?? '').toString());
      final String father =
          _cleanPhoneForCallOrSms((st['father_phone'] ?? '').toString());
      final String mother =
          _cleanPhoneForCallOrSms((st['mother_phone'] ?? '').toString());

      bool hasValidPhone = false;
      if (tuteur.length >= 9) {
        uniquePhones.add(tuteur);
        hasValidPhone = true;
      }
      if (father.length >= 9) {
        uniquePhones.add(father);
        hasValidPhone = true;
      }
      if (mother.length >= 9) {
        uniquePhones.add(mother);
        hasValidPhone = true;
      }

      if (hasValidPhone) {
        final bool isFem = _isStudentFemale(st);
        final String stWord = isFem ? 'التلميذة' : 'التلميذ';
        final String childWord = isFem ? 'ابنتكم' : 'ابنكم';
        final String personalMsg =
            'السلام عليكم، نخبركم بتسجيل غياب $childWord $stWord (${st['name']}) عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';
        unawaited(_recordNotificationInArchive(
          studentCode: (st['code'] ?? '').toString(),
          messageContent: personalMsg,
          category: 'ملف الغياب والتأخر المتكرر',
          communicationType: 'SMS الغياب اليومي 📱',
        ));
      }
    }

    List<String> finalPhonesList = uniquePhones.toList();
    if (finalPhonesList.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  '⚠️ لم يتم العثور على أرقام هواتف صالحة للتلاميذ المحددين')),
        );
      }
      return;
    }

    String sep = (!kIsWeb && Platform.isIOS) ? ',' : ';';
    final bool launched = await _launchSmsOrCopyFallback(
      finalPhonesList.join(sep),
      genericMessage,
      errorText: '❌ تعذر فتح تطبيق الرسائل SMS لإشعار الغياب اليومي',
    );
    if (launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '✅ تم تجهيز إشعار الغياب لـ ${finalPhonesList.length} رقم هاتف وتسجيله بالأرشيف'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _processDailyAbsenceWhatsApp(
      List<dynamic> selectedStudents) async {
    final List<dynamic> recipients = [];
    for (final rawSt in selectedStudents) {
      final st = Map<String, dynamic>.from(rawSt as Map);
      String rawPhone = (st['tuteur_phone'] ?? '').toString();
      if (normalizeMoroccanPhone(rawPhone).length < 9) {
        rawPhone = (st['father_phone'] ?? '').toString();
      }
      if (normalizeMoroccanPhone(rawPhone).length < 9) {
        rawPhone = (st['mother_phone'] ?? '').toString();
      }
      if (normalizeMoroccanPhone(rawPhone).length < 9) continue;
      recipients.add({
        'phone': rawPhone,
        'name': (st['name'] ?? '').toString(),
        'code': (st['code'] ?? '').toString(),
        'gender': _isStudentFemale(st) ? 'أنثى' : 'ذكر',
      });
    }
    if (recipients.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('⚠️ لا توجد أرقام واتساب صالحة للتلاميذ المحددين')),
        );
      }
      return;
    }
    const template =
        r'السلام عليكم، نخبركم بتسجيل غياب $son ($studentName) عن الحصص الدراسية لهذا اليوم. المرجو تبرير الغياب لتفادي الإجراءات الإدارية.';
    await _startBatchWhatsAppSendingWithCustomMessage(
      recipients,
      template,
      category: 'ملف الغياب والتأخر المتكرر',
    );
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
          ..sort((a, b) => (a['name'] ?? '')
              .toString()
              .compareTo((b['name'] ?? '').toString()));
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
              title: const Text('📝 إشعار الغياب اليومي (إرسال للأولياء)',
                  style: TextStyle(
                      color: Color(0xFFF59E0B),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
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
                          icon: const Icon(Icons.arrow_drop_down,
                              color: Color(0xFF38BDF8)),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold),
                          items: allClasses
                              .map((cls) => DropdownMenuItem(
                                  value: cls, child: Text(cls)))
                              .toList(),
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
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') ||
                              val.endsWith('،') ||
                              val.endsWith('.') ||
                              val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null) {
                                // اختيار عبر إدخال الرقم
                                if (targetNum > 0 &&
                                    targetNum <= classStudents.length) {
                                  var student = classStudents[targetNum - 1];
                                  if (!selectedStudents
                                      .any((s) => s['code'] == student['code']))
                                    selectedStudents.add(student);
                                }
                              } else {
                                // 🟢 اختيار عبر الاسم (الكلمات الأولى) بمجرد الضغط على مساحة Espace
                                if (localSearchList.isNotEmpty) {
                                  var student = localSearchList.first;
                                  if (!selectedStudents
                                      .any((s) => s['code'] == student['code']))
                                    selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }
                          String textQuery = val
                              .replaceAll(RegExp(r'\d+'), '')
                              .trim()
                              .toLowerCase();
                          localSearchList = classStudents
                              .where((s) => (s['name'] ?? '')
                                  .toString()
                                  .toLowerCase()
                                  .contains(textQuery))
                              .toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(
                              child: Text('لا يوجد تلاميذ',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: localSearchList.length,
                              itemBuilder: (c, i) {
                                var student = localSearchList[i];
                                int originalIndex =
                                    classStudents.indexOf(student) + 1;
                                bool isChecked = selectedStudents
                                    .any((s) => s['code'] == student['code']);

                                return CheckboxListTile(
                                  title: Text(
                                      '$originalIndex - ${student['name']}',
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Text(student['class'] ?? '',
                                      style: const TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: const Color(0xFFF59E0B),
                                  onChanged: (bool? val) {
                                    setDialogState(() {
                                      if (val == true) {
                                        selectedStudents.add(student);
                                      } else {
                                        selectedStudents.removeWhere((s) =>
                                            s['code'] == student['code']);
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
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إلغاء', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    _processDailyAbsenceSms(selectedStudents);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedStudents.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11.5)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    _processDailyAbsenceWhatsApp(selectedStudents);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedStudents.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11.5)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _examNumberToArabicLabel(int examNumber) {
    const names = {
      1: 'الفرض الأول',
      2: 'الفرض الثاني',
      3: 'الفرض الثالث',
      4: 'الفرض الرابع',
      5: 'الفرض الخامس',
      6: 'الفرض السادس',
    };
    return names[examNumber] ?? 'الفرض $examNumber';
  }

  List<int> _getAvailableExamsForClassAndSubject(
      String? className, String? subject) {
    final Set<int> exams = {};
    final String clsNorm = (className ?? '').trim().toUpperCase();

    for (final raw in globalNotesRows) {
      if (raw is! Map) continue;
      String noteClass = (raw['class'] ?? '').toString().trim().toUpperCase();
      if (noteClass.isEmpty) {
        final code = (raw['code'] ?? '').toString().trim().toUpperCase();
        final st = globalStudentsData.firstWhere(
          (s) => (s['code'] ?? '').toString().trim().toUpperCase() == code,
          orElse: () => <String, dynamic>{},
        );
        if (st is Map && st.isNotEmpty) {
          noteClass = (st['class'] ?? '').toString().trim().toUpperCase();
        }
      }
      if (clsNorm.isNotEmpty && noteClass != clsNorm) continue;
      if (subject != null &&
          subject.isNotEmpty &&
          !_areSubjectsMatching((raw['subject'] ?? '').toString(), subject)) {
        continue;
      }

      if (raw['exam_scores'] is List) {
        final List scores = raw['exam_scores'] as List;
        for (int i = 0; i < scores.length; i++) {
          if (scores[i].toString().trim().isNotEmpty) {
            exams.add(i + 1);
          }
        }
      }
      final exNum = int.tryParse('${raw['exam_number'] ?? ''}');
      if (exNum != null && exNum >= 1 && exNum <= 10) {
        exams.add(exNum);
      }
    }

    for (final rawM in globalSubjectModels) {
      if (rawM is! Map) continue;
      final mCls = (rawM['class'] ?? '').toString().trim().toUpperCase();
      final mSubj = (rawM['subject'] ?? '').toString().trim();
      if (clsNorm.isNotEmpty && mCls.isNotEmpty && mCls != clsNorm) continue;
      if (subject != null &&
          subject.isNotEmpty &&
          !_areSubjectsMatching(mSubj, subject)) continue;
      final nEx = int.tryParse('${rawM['num_exams'] ?? ''}') ?? 0;
      for (int i = 1; i <= nEx && i <= 10; i++) {
        exams.add(i);
      }
    }

    if (exams.isEmpty) return const [1];
    final sorted = exams.toList()..sort();
    return sorted;
  }

  double? _getStudentExamGrade(
      String studentCode, String subject, int examNumber) {
    final codeUp = studentCode.trim().toUpperCase();
    for (final raw in globalNotesRows) {
      if (raw is! Map) continue;
      if ((raw['code'] ?? '').toString().trim().toUpperCase() != codeUp)
        continue;
      if (!_areSubjectsMatching((raw['subject'] ?? '').toString(), subject))
        continue;
      if (raw['exam_scores'] is List) {
        final List scores = raw['exam_scores'] as List;
        if (examNumber - 1 >= 0 && examNumber - 1 < scores.length) {
          final valStr =
              scores[examNumber - 1].toString().trim().replaceAll(',', '.');
          final parsed = double.tryParse(valStr);
          if (parsed != null) return parsed;
        }
      }
    }
    for (final raw in globalNotesRows) {
      if (raw is! Map) continue;
      if ((raw['code'] ?? '').toString().trim().toUpperCase() != codeUp)
        continue;
      if (!_areSubjectsMatching((raw['subject'] ?? '').toString(), subject))
        continue;
      final rowExam = int.tryParse('${raw['exam_number'] ?? 1}') ?? 1;
      if (rowExam == examNumber) {
        final valStr =
            (raw['note'] ?? '').toString().trim().replaceAll(',', '.');
        final parsed = double.tryParse(valStr);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  String _pickSingleValidPhone(Map<dynamic, dynamic> student) {
    final code = (student['code'] ?? '').toString().trim();
    final tInfo = globalTuteursDb[code] ??
        (_globalTuteurDatabase[code] is Map
            ? Map<dynamic, dynamic>.from(_globalTuteurDatabase[code] as Map)
            : const {});
    for (final src in [student, tInfo]) {
      for (final key in ['tuteur_phone', 'father_phone', 'mother_phone']) {
        final raw = (src[key] ?? '').toString().trim();
        final norm = normalizeMoroccanPhone(raw);
        if (norm.length >= 9) return norm;
      }
    }
    return '';
  }

  Future<void> _startGradesSequentialQueue(
    List<dynamic> students,
    String className,
    String subject,
    bool isWhatsApp, {
    int examNumber = 1,
  }) async {
    String teacherName = '';
    String teacherPhone = '';
    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      String sub = (row['subject'] ?? row['Subject'] ?? '').toString().trim();
      if (cls == className && _areSubjectsMatching(sub, subject)) {
        teacherName =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        break;
      }
    }
    if (teacherName.isNotEmpty) {
      var prof = globalProfsRows.firstWhere(
        (p) =>
            (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '')
                .toString()
                .trim() ==
            teacherName,
        orElse: () => <String, dynamic>{},
      );
      if (prof.isNotEmpty) {
        final rawTPhone =
            (prof['رقم الهاتف'] ?? prof['phone'] ?? '').toString();
        final tExtracted = extractPhoneNumbers(rawTPhone);
        teacherPhone = tExtracted.isNotEmpty
            ? tExtracted.first
            : _cleanPhoneForCallOrSms(rawTPhone);
      }
    }

    final examLabel = _examNumberToArabicLabel(examNumber);
    int sentCount = 0;
    int skippedNoGrade = 0;
    int skippedNoPhone = 0;

    for (int i = 0; i < students.length; i++) {
      var student = students[i];
      String studentCode = (student['code'] ?? '').toString();
      String name = (student['name'] ?? '').toString();
      final bool isFem = _isStudentFemale(student);
      final String stLabel = isFem ? 'التلميذة' : 'التلميذ';
      final String gotVerb = isFem ? 'حصلت' : 'حصل';
      final String hisHer = isFem ? 'ها' : 'ه';

      final double? grade =
          _getStudentExamGrade(studentCode, subject, examNumber);
      if (grade == null) {
        skippedNoGrade++;
        continue;
      }

      String formattedGrade = grade == grade.roundToDouble()
          ? grade.toInt().toString()
          : grade.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');

      String msg = '';
      if (grade == 0) {
        msg =
            'السلام عليكم، نخبركم بأسف أن $stLabel ($name) قد $gotVerb على نقطة 0 في $examLabel لمادة ($subject). المرجو الحضور للمؤسسة لمعرفة الأسباب ومتابعة الأمر بجدية.';
      } else if (grade > 0 && grade < 10) {
        msg =
            'السلام عليكم، نخبركم أن $stLabel ($name) $gotVerb على نقطة $formattedGrade في $examLabel لمادة ($subject). المرجو مراقبة مسار$hisHer الدراسي ومواكبت$hisHer في المنزل لبذل المزيد من الجهد وتحسين مستوا$hisHer.';
      } else if (grade > 18) {
        msg =
            'السلام عليكم، نهنئكم بحصول $stLabel ($name) على نقطة $formattedGrade في $examLabel لمادة ($subject). نحن فخورون بهذا المستوى المتميز، ونتمنى ل$hisHer المزيد من التألق والنجاح المستمر.';
      } else {
        msg =
            'السلام عليكم، نخبركم أن $stLabel ($name) $gotVerb على نقطة $formattedGrade في $examLabel لمادة ($subject). نشكركم على تتبعكم المستمر لمسار$hisHer الدراسي.';
      }

      final String rawParentPhone = _pickSingleValidPhone(student as Map);
      final String waPhone = normalizeMoroccanPhone(rawParentPhone);
      final String smsPhone = toLocalMoroccanPhone(rawParentPhone);

      if (waPhone.length < 9 || smsPhone.length < 9) {
        skippedNoPhone++;
        continue;
      }

      final bool opened;
      if (isWhatsApp) {
        final uri = Uri.parse(
            'https://wa.me/$waPhone?text=${Uri.encodeComponent(msg)}');
        final fallback = Uri.parse(
            'whatsapp://send?phone=$waPhone&text=${Uri.encodeComponent(msg)}');
        opened = await _launchExternalFast(
          uri,
          fallbackUri: fallback,
          errorText: '⚠️ تعذر فتح واتساب للرقم $smsPhone',
        );
      } else {
        opened = await _launchSmsOrCopyFallback(
          smsPhone,
          msg,
          errorText: '⚠️ تعذر فتح تطبيق الرسائل SMS للرقم $smsPhone',
        );
      }
      if (opened) {
        sentCount++;
        unawaited(_recordNotificationInArchive(
          studentCode: studentCode,
          messageContent: msg,
          category: 'تقارير التتبع والمردودية',
          communicationType: isWhatsApp ? 'واتساب (نقط) 🟢' : 'SMS (نقط) 📱',
        ));
      }

      if (grade == 0 && teacherPhone.length >= 9) {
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
                  Text('إرسال تقرير الصفر للأستاذ',
                      style: TextStyle(color: Color(0xFFEF4444), fontSize: 15)),
                ],
              ),
              content: Text(
                  'التلميذ(ة) ($name) حصل(ت) على 0.\nاضغط "إرسال للأستاذ" لتوجيه إشعار إعداد تقرير الصفر للأستاذ $teacherName.',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('تخطي',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: Icon(isWhatsApp ? Icons.chat : Icons.sms,
                      size: 14, color: Colors.white),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  label: const Text('إرسال للأستاذ',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );

        if (continueTeacher == true) {
          final String waT = normalizeMoroccanPhone(teacherPhone);
          final String smsT = toLocalMoroccanPhone(teacherPhone);
          if (waT.length >= 9) {
            String teacherMsg =
                'السلام عليكم الأستاذ(ة) المحترم(ة) $teacherName، المرجو إعداد تقرير النقطة صفر (0) الخاص بالتلميذ(ة) $name في قسم $className مادة $subject ($examLabel)، وذلك لإرفاقه مع أوراق تحرير الفروض. شكراً لتعاونكم.';
            final bool teacherOpened;
            if (isWhatsApp) {
              final Uri tUri = Uri.parse(
                  'https://wa.me/$waT?text=${Uri.encodeComponent(teacherMsg)}');
              final Uri tFallback = Uri.parse(
                  'whatsapp://send?phone=$waT&text=${Uri.encodeComponent(teacherMsg)}');
              teacherOpened = await _launchExternalFast(
                tUri,
                fallbackUri: tFallback,
                errorText: '⚠️ تعذر فتح واتساب للأستاذ(ة) $teacherName ($smsT)',
              );
            } else {
              teacherOpened = await _launchSmsOrCopyFallback(
                smsT,
                teacherMsg,
                errorText: '⚠️ تعذر فتح SMS للأستاذ(ة) $teacherName ($smsT)',
              );
            }
            if (teacherOpened) {
              unawaited(_saveTeacherLogFromParentsPortal(
                smsT,
                teacherMsg,
                'ملف تتبع المردودية والنقط',
                isWhatsApp ? 'واتساب 🟢' : 'SMS 📱',
              ));
            }
          }
        }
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
                  Text('الطابور التتابعي لإشعار النقط',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text(
                  'تم توجيه رسالة نقطة ($formattedGrade) في $examLabel لولي أمر ($name).\n\nالتقدم: (${i + 1} من ${students.length})\n\nاضغط "التالي" للمستلم الموالي.',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إيقاف',
                        style: TextStyle(color: Colors.red))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.navigate_next,
                      size: 16, color: Colors.white),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  label: const Text('التالي',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted) {
      final summary = '✅ تم توجيه $sentCount إشعار ($examLabel)'
          '${skippedNoGrade > 0 ? ' | بدون نقطة: $skippedNoGrade' : ''}'
          '${skippedNoPhone > 0 ? ' | بدون هاتف: $skippedNoPhone' : ''}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(summary),
          backgroundColor: sentCount > 0 ? Colors.green : Colors.orange,
          duration: const Duration(seconds: 4),
        ),
      );
    }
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
    int selectedExamNumber = 1;
    List<String> availableSubjects = [];
    List<int> availableExams = [1];
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    void updateExams() {
      availableExams =
          _getAvailableExamsForClassAndSubject(selectedClass, selectedSubject);
      if (!availableExams.contains(selectedExamNumber)) {
        selectedExamNumber = availableExams.first;
      }
    }

    void updateSubjects() {
      if (selectedClass != null) {
        availableSubjects = globalNotesRows
            .where((n) {
              String noteClass = (n['class'] ?? '').toString().trim();
              if (noteClass.isEmpty) {
                String code = (n['code'] ?? '').toString().trim();
                var st = globalStudentsData.firstWhere((s) => s['code'] == code,
                    orElse: () => <String, dynamic>{});
                if (st.isNotEmpty)
                  noteClass = (st['class'] ?? '').toString().trim();
              }
              return noteClass == selectedClass;
            })
            .map((n) => (n['subject'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        selectedSubject =
            availableSubjects.isNotEmpty ? availableSubjects.first : null;
      } else {
        availableSubjects = [];
        selectedSubject = null;
      }
      updateExams();
    }

    void updateClassList() {
      if (selectedClass != null) {
        classStudents = globalStudentsData
            .where((s) => (s['class'] ?? '').toString().trim() == selectedClass)
            .toList()
          ..sort((a, b) => (a['name'] ?? '')
              .toString()
              .compareTo((b['name'] ?? '').toString()));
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
              title: const Text('📊 إشعار النقط الفردي والذكي',
                  style: TextStyle(
                      color: Color(0xFF8B5CF6),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 480,
                height: 520,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: const Color(0xFF374151)),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedClass,
                                dropdownColor: const Color(0xFF1F2937),
                                isExpanded: true,
                                icon: const Icon(Icons.class_,
                                    color: Color(0xFF38BDF8), size: 17),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold),
                                items: allClasses
                                    .map((cls) => DropdownMenuItem(
                                        value: cls,
                                        child: Text(cls,
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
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
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: const Color(0xFF8B5CF6)),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value:
                                    availableExams.contains(selectedExamNumber)
                                        ? selectedExamNumber
                                        : availableExams.first,
                                dropdownColor: const Color(0xFF1F2937),
                                isExpanded: true,
                                icon: const Icon(Icons.format_list_numbered,
                                    color: Color(0xFFFDE047), size: 17),
                                style: const TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold),
                                items: availableExams
                                    .map((ex) => DropdownMenuItem<int>(
                                        value: ex,
                                        child: Text('الفرض $ex',
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: (v) {
                                  setDialogState(() {
                                    selectedExamNumber =
                                        v ?? availableExams.first;
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedSubject,
                          hint: const Text('اختر المادة الدراسية',
                              style:
                                  TextStyle(color: Colors.grey, fontSize: 12)),
                          dropdownColor: const Color(0xFF1F2937),
                          isExpanded: true,
                          icon: const Icon(Icons.book,
                              color: Color(0xFFF59E0B), size: 17),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold),
                          items: availableSubjects
                              .map((subj) => DropdownMenuItem(
                                  value: subj,
                                  child: Text(subj,
                                      overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (val) {
                            setDialogState(() {
                              selectedSubject = val;
                              updateExams();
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
                        hintText: 'ابحث بالاسم أو حدد بالأرقام (مثال: 2, 5)',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') ||
                              val.endsWith('،') ||
                              val.endsWith('.') ||
                              val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null &&
                                  targetNum > 0 &&
                                  targetNum <= classStudents.length) {
                                var student = classStudents[targetNum - 1];
                                if (!selectedStudents
                                    .any((s) => s['code'] == student['code']))
                                  selectedStudents.add(student);
                              } else if (localSearchList.isNotEmpty) {
                                var student = localSearchList.first;
                                if (!selectedStudents
                                    .any((s) => s['code'] == student['code']))
                                  selectedStudents.add(student);
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }
                          String textQuery = val
                              .replaceAll(RegExp(r'\d+'), '')
                              .trim()
                              .toLowerCase();
                          localSearchList = classStudents
                              .where((s) => (s['name'] ?? '')
                                  .toString()
                                  .toLowerCase()
                                  .contains(textQuery))
                              .toList();
                        });
                      },
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          setDialogState(() {
                            if (selectedStudents.length ==
                                localSearchList.length) {
                              selectedStudents.clear();
                            } else {
                              selectedStudents = List.from(localSearchList);
                            }
                          });
                        },
                        icon: const Icon(Icons.checklist,
                            color: Color(0xFF38BDF8), size: 16),
                        label: Text(
                            selectedStudents.length == localSearchList.length
                                ? 'إلغاء الكل'
                                : 'تحديد الكل',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8), fontSize: 11)),
                      ),
                    ),
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(
                              child: Text('لا يوجد تلاميذ',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: localSearchList.length,
                              itemBuilder: (c, i) {
                                var student = localSearchList[i];
                                int originalIndex =
                                    classStudents.indexOf(student) + 1;
                                bool isChecked = selectedStudents
                                    .any((s) => s['code'] == student['code']);

                                double? grade;
                                if (selectedSubject != null) {
                                  grade = _getStudentExamGrade(
                                    (student['code'] ?? '').toString(),
                                    selectedSubject!,
                                    selectedExamNumber,
                                  );
                                }

                                Color nameColor = Colors.white;
                                String gradeText = 'لم يتم المسك';
                                if (grade != null) {
                                  gradeText = grade == grade.roundToDouble()
                                      ? grade.toInt().toString()
                                      : grade
                                          .toStringAsFixed(2)
                                          .replaceAll(RegExp(r'\.?0+$'), '');
                                  if (grade == 0) {
                                    nameColor = const Color(0xFFEF4444);
                                  } else if (grade > 0 && grade < 10) {
                                    nameColor = const Color(0xFFF97316);
                                  } else if (grade >= 10) {
                                    nameColor = const Color(0xFF10B981);
                                  }
                                }

                                return CheckboxListTile(
                                  title: Text(
                                      '$originalIndex- ${student['name']}',
                                      style: TextStyle(
                                          color: nameColor,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold)),
                                  subtitle: Text(
                                      'نقطة الفرض $selectedExamNumber: $gradeText',
                                      style: const TextStyle(
                                          color: Colors.grey, fontSize: 11)),
                                  value: isChecked,
                                  activeColor: const Color(0xFF8B5CF6),
                                  onChanged: (bool? val) {
                                    setDialogState(() {
                                      if (val == true) {
                                        selectedStudents.add(student);
                                      } else {
                                        selectedStudents.removeWhere((s) =>
                                            s['code'] == student['code']);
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
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    if (selectedSubject == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('⚠️ يرجى اختيار المادة')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _startGradesSequentialQueue(selectedStudents,
                        selectedClass!, selectedSubject!, false,
                        examNumber: selectedExamNumber);
                  },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: const Text('SMS تتابعي',
                      style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    if (selectedSubject == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('⚠️ يرجى اختيار المادة')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _startGradesSequentialQueue(selectedStudents,
                        selectedClass!, selectedSubject!, true,
                        examNumber: selectedExamNumber);
                  },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: const Text('واتساب تتابعي',
                      style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==========================================================
  Future<void> _persistPendingMassarEditsEverywhere() async {
    final prefs = await SharedPreferences.getInstance();
    final storageKey = '${_schoolCode}_$_adminPhone';
    if (globalPendingMassarEdits.isEmpty) {
      await prefs.remove('saved_pending_massar_$storageKey');
      await prefs.remove('saved_pending_massar_$_schoolCode');
      await prefs.remove('backup_pending_massar_$_schoolCode');
    } else {
      final encoded = jsonEncode(globalPendingMassarEdits);
      await prefs.setString('saved_pending_massar_$storageKey', encoded);
      await prefs.setString('saved_pending_massar_$_schoolCode', encoded);
      await prefs.setString('backup_pending_massar_$_schoolCode', encoded);
    }

    if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
      try {
        final schoolRef =
            FirebaseFirestore.instance.collection('schools').doc(_schoolCode);
        await schoolRef.collection('archive').doc('pending_massar').set({
          'items': globalPendingMassarEdits,
          'updated_at': FieldValue.serverTimestamp(),
        });
        await schoolRef.set({
          'pending_massar': globalPendingMassarEdits,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  void _showPendingMassarEditsDialog() {
    Widget copyPhoneChip(String label, String phone, Color accent) {
      final hasVal = normalizeMoroccanPhone(phone).length >= 9;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color:
              hasVal ? accent.withValues(alpha: 0.14) : const Color(0xFF111827),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hasVal ? accent.withValues(alpha: 0.5) : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!hasVal) ...[
              const Icon(Icons.phone_disabled, size: 13, color: Colors.grey),
              const SizedBox(width: 4),
            ],
            Text(
              '$label: ',
              style: TextStyle(
                color: hasVal ? Colors.white : Colors.grey,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            hasVal
                ? SmartPhoneText(
                    phone: phone,
                    copyLabel: 'رقم $label',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : const Text(
                    '—',
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ],
        ),
      );
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setStateDialog) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFF334155)),
              ),
              titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDE047).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.pending_actions,
                        color: Color(0xFFFDE047), size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'التعديلات المعلقة بمسار (${globalPendingMassarEdits.length})',
                          style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'اضغط "تم التحديث في مسار" لحذف الإشعار نهائياً من الجهاز والسحابة',
                          style:
                              TextStyle(color: Colors.white60, fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                  if (globalPendingMassarEdits.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.copy_all,
                          color: Color(0xFF38BDF8), size: 22),
                      tooltip: 'نسخ الكل',
                      onPressed: () {
                        final textToCopy = globalPendingMassarEdits
                            .map((e) =>
                                'مسار: ${e['code']} | ${e['name']} (${e['class']}) → وصي: ${e['tuteur_phone']} | أب: ${e['father_phone']} | أم: ${e['mother_phone']}')
                            .join('\n');
                        Clipboard.setData(ClipboardData(text: textToCopy));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content:
                                Text('✅ تم نسخ جميع التعديلات إلى الحافظة'),
                            backgroundColor: Colors.green,
                          ),
                        );
                      },
                    ),
                ],
              ),
              content: SizedBox(
                width: 520,
                height: 430,
                child: globalPendingMassarEdits.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.verified,
                                color: Color(0xFF34D399), size: 52),
                            SizedBox(height: 10),
                            Text(
                              'لا توجد تعديلات معلقة حالياً!',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'جميع الأرقام المحدثة تم تحيينها في مسار بنجاح.',
                              style: TextStyle(
                                  color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: globalPendingMassarEdits.length,
                        itemBuilder: (c, index) {
                          final edit = Map<String, dynamic>.from(
                              globalPendingMassarEdits[index] as Map);
                          final statusTxt =
                              (edit['status'] ?? 'تعديل رقم').toString();
                          final isDeletedWrong = statusTxt.contains('حذف');

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDeletedWrong
                                    ? const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.6)
                                    : const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        (edit['name'] ?? '').toString(),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        (edit['class'] ?? '').toString(),
                                        style: const TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    InkWell(
                                      onTap: () {
                                        final code =
                                            (edit['code'] ?? '').toString();
                                        Clipboard.setData(
                                            ClipboardData(text: code));
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                              content: Text(
                                                  '📋 تم نسخ رمز مسار: $code')),
                                        );
                                      },
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.qr_code,
                                              size: 13,
                                              color: Color(0xFFFDE047)),
                                          const SizedBox(width: 4),
                                          Text(
                                            '${edit['code']}',
                                            style: const TextStyle(
                                              color: Color(0xFFFDE047),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '📅 ${edit['date'] ?? ''}',
                                      style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 10.5),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isDeletedWrong
                                            ? const Color(0xFF78350F)
                                            : const Color(0xFF0C4A6E),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        statusTxt,
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 9.5),
                                      ),
                                    ),
                                  ],
                                ),
                                const Divider(
                                    color: Color(0xFF334155), height: 14),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    copyPhoneChip(
                                        'الوصي',
                                        (edit['tuteur_phone'] ?? '').toString(),
                                        const Color(0xFF38BDF8)),
                                    copyPhoneChip(
                                        'الأب',
                                        (edit['father_phone'] ?? '').toString(),
                                        const Color(0xFF34D399)),
                                    copyPhoneChip(
                                        'الأم',
                                        (edit['mother_phone'] ?? '').toString(),
                                        const Color(0xFFF472B6)),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      setStateDialog(() {
                                        globalPendingMassarEdits
                                            .removeAt(index);
                                      });
                                      if (mounted) setState(() {});
                                      await _persistPendingMassarEditsEverywhere();
                                      if (ctx.mounted &&
                                          globalPendingMassarEdits.isEmpty) {
                                        Navigator.pop(ctx);
                                      }
                                    },
                                    icon: const Icon(Icons.check_circle,
                                        size: 16, color: Colors.white),
                                    label: const Text(
                                      'تم التحديث في مسار',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF15803D),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق',
                      style: TextStyle(color: Colors.white70)),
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
          String cloudRegion = (data['region'] ?? '')
              .toString()
              .replaceAll('إقليم:', '')
              .replaceAll('إقليم :', '')
              .trim();

          if (cloudName.isNotEmpty &&
              cloudName != 'null' &&
              cloudName != 'مؤسسة تعليمية') {
            _schoolName = cloudName;
          }
          if (cloudRegion.isNotEmpty && cloudRegion != 'null') {
            _regionInfo = cloudRegion;
          }

          if (data['tuteurs_db'] != null && _globalTuteurDatabase.isEmpty) {
            _globalTuteurDatabase =
            Map<String, dynamic>.from(data['tuteurs_db']);
            if (_globalTuteurDatabase.isNotEmpty) {
              _tuteurStatus =
              '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
            }
          }
          if (data['students_db'] != null && _allStudentsData.isEmpty) {
            _allStudentsData = List<dynamic>.from(data['students_db']);
            if (_searchController.text.trim().isEmpty) {
              _searchResults = List<dynamic>.from(_allStudentsData);
            }
            if (_allStudentsData.isNotEmpty) {
              _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
            }
          }
          if (data['pending_massar'] is List &&
              (data['pending_massar'] as List).isNotEmpty) {
            for (final item in (data['pending_massar'] as List)) {
              if (item is Map) {
                final cUp =
                (item['code'] ?? '').toString().trim().toUpperCase();
                final exists = globalPendingMassarEdits.any((x) =>
                x is Map &&
                    (x['code'] ?? '').toString().trim().toUpperCase() == cUp &&
                    cUp.isNotEmpty);
                if (!exists) {
                  globalPendingMassarEdits
                      .add(Map<String, dynamic>.from(item));
                }
              }
            }
          }
          if (data['student_logs'] != null) {
            _studentLogs = _mergeStudentLogs(
                _studentLogs, Map<String, dynamic>.from(data['student_logs']));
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
      unawaited(TeacherLeaveService.load(_schoolCode));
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

    String? localTuteurStatus =
        prefs.getString('saved_tuteur_status_${_schoolCode}_$_adminPhone');
// ... أكمل باقي الدالة كما هي
    String? localEleveStatus =
        prefs.getString('saved_eleve_status_${_schoolCode}_$_adminPhone');

    String localSchoolName =
        prefs.getString('saved_school_name_${_schoolCode}_$_adminPhone') ??
            prefs.getString('saved_school_name') ??
            prefs.getString('school_name') ??
            'مؤسسة تعليمية';

    String rawRegionInfo =
        prefs.getString('saved_region_info_${_schoolCode}_$_adminPhone') ??
            prefs.getString('saved_region_info') ??
            prefs.getString('school_region') ??
            prefs.getString('city_name') ??
            '';

    final String effectivePhoneKey =
    _adminPhone.isNotEmpty ? _adminPhone : 'ADMIN';
    String? localTuteursDb =
        prefs.getString('saved_tuteurs_db_${_schoolCode}_$effectivePhoneKey') ??
            prefs.getString('saved_tuteurs_db_${_schoolCode}_ADMIN') ??
            prefs.getString('saved_tuteurs_db_${_schoolCode}_');
    String? localStudentsDb =
        prefs.getString('saved_students_db_${_schoolCode}_$effectivePhoneKey') ??
            prefs.getString('saved_students_db_${_schoolCode}_ADMIN') ??
            prefs.getString('saved_students_db_${_schoolCode}_');
    String? localStudentLogs =
        prefs.getString('saved_student_logs_${_schoolCode}_$effectivePhoneKey') ??
            prefs.getString('saved_student_logs_${_schoolCode}_');
    String? localPendingMassar =
        prefs.getString('saved_pending_massar_${_schoolCode}_$effectivePhoneKey') ??
            prefs.getString('saved_pending_massar_${_schoolCode}_ADMIN') ??
            prefs.getString('saved_pending_massar_$_schoolCode') ??
            prefs.getString('backup_pending_massar_$_schoolCode');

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
            _globalTuteurDatabase =
                Map<String, dynamic>.from(jsonDecode(localTuteursDb));
            globalTuteursDb = _globalTuteurDatabase
                .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
          }
          if (localStudentsDb != null) {
            _allStudentsData = List<dynamic>.from(jsonDecode(localStudentsDb));
            _searchResults = List<dynamic>.from(_allStudentsData);
            globalStudentsData = _allStudentsData;
          }
          if (localStudentLogs != null) {
            _studentLogs =
                Map<String, dynamic>.from(jsonDecode(localStudentLogs));
          }
          if (localPendingMassar != null) {
            globalPendingMassarEdits =
                List<dynamic>.from(jsonDecode(localPendingMassar));
          }
        } catch (_) {}
      });
    }

    try {
      final cloudBase =
          await ScalableSchoolCloudService.loadAllBaseDataPartitioned(
              _schoolCode);
      if (cloudBase.isNotEmpty && mounted) {
        final data = Map<String, dynamic>.from(cloudBase['meta'] ?? {});
        setState(() {
          String cloudName = (data['school_name'] ?? '').toString().trim();
          String cloudRegion = (data['region'] ?? '')
              .toString()
              .replaceAll('إقليم:', '')
              .replaceAll('إقليم :', '')
              .trim();

          if (cloudName.isNotEmpty &&
              cloudName != 'null' &&
              cloudName != 'مؤسسة تعليمية') {
            _schoolName = cloudName;
          }
          if (cloudRegion.isNotEmpty && cloudRegion != 'null') {
            _regionInfo = cloudRegion;
          }

          final tut = Map<String, dynamic>.from(cloudBase['tuteurs'] ?? {});
          if (tut.isNotEmpty) {
            _globalTuteurDatabase = tut;
            globalTuteursDb = _globalTuteurDatabase
                .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
            _tuteurStatus = '✅ الأولياء (${_globalTuteurDatabase.length} سجل)';
          }

          final st = List<dynamic>.from(cloudBase['students'] ?? []);
          if (st.isNotEmpty) {
            _allStudentsData = st;
            globalStudentsData = _allStudentsData;
            if (_searchController.text.trim().isEmpty) {
              _searchResults = List<dynamic>.from(_allStudentsData);
            }
            _eleveStatus = '✅ التلاميذ (${_allStudentsData.length})';
          }

          if (data.containsKey('pending_massar') &&
              data['pending_massar'] is List &&
              (data['pending_massar'] as List).isNotEmpty) {
            for (final item in (data['pending_massar'] as List)) {
              if (item is Map) {
                final cUp =
                (item['code'] ?? '').toString().trim().toUpperCase();
                final exists = globalPendingMassarEdits.any((x) =>
                x is Map &&
                    (x['code'] ?? '').toString().trim().toUpperCase() == cUp &&
                    cUp.isNotEmpty);
                if (!exists) {
                  globalPendingMassarEdits
                      .add(Map<String, dynamic>.from(item));
                }
              }
            }
          }

          final tt = List<dynamic>.from(cloudBase['timetable'] ?? []);
          if (tt.isNotEmpty) globalTimetableRows = tt;

          final tr = List<dynamic>.from(cloudBase['teachers'] ?? []);
          if (tr.isNotEmpty) globalProfsRows = tr;
        });
      }
      if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
        try {
          final pendingDoc = await FirebaseFirestore.instance
              .collection('schools')
              .doc(_schoolCode)
              .collection('archive')
              .doc('pending_massar')
              .get();
          if (pendingDoc.exists &&
              pendingDoc.data()?['items'] is List &&
              (pendingDoc.data()!['items'] as List).isNotEmpty) {
            for (final item in (pendingDoc.data()!['items'] as List)) {
              if (item is Map) {
                final cUp =
                (item['code'] ?? '').toString().trim().toUpperCase();
                final exists = globalPendingMassarEdits.any((x) =>
                x is Map &&
                    (x['code'] ?? '').toString().trim().toUpperCase() == cUp &&
                    cUp.isNotEmpty);
                if (!exists) {
                  globalPendingMassarEdits
                      .add(Map<String, dynamic>.from(item));
                }
              }
            }
            final enc = jsonEncode(globalPendingMassarEdits);
            await prefs.setString(
                'saved_pending_massar_${_schoolCode}_$effectivePhoneKey', enc);
            await prefs.setString('saved_pending_massar_$_schoolCode', enc);
            await prefs.setString('backup_pending_massar_$_schoolCode', enc);
          }
        } catch (_) {}

        try {
          final editsSnap = await FirebaseFirestore.instance
              .collection('schools')
              .doc(_schoolCode)
              .collection('phone_edits')
              .get();
          for (final d in editsSnap.docs) {
            final ed = d.data();
            final eCode =
            (ed['code'] ?? d.id).toString().trim().toUpperCase();
            if (eCode.isEmpty) continue;
            final idx = _allStudentsData.indexWhere((s) =>
            s is Map &&
                (s['code'] ?? '').toString().trim().toUpperCase() == eCode);
            if (idx != -1) {
              final st =
              Map<String, dynamic>.from(_allStudentsData[idx] as Map);
              if (ed['tuteur_phone'] != null) {
                st['tuteur_phone'] = ed['tuteur_phone'];
              }
              if (ed['father_phone'] != null) {
                st['father_phone'] = ed['father_phone'];
              }
              if (ed['mother_phone'] != null) {
                st['mother_phone'] = ed['mother_phone'];
              }
              _allStudentsData[idx] = st;
            }
          }
          globalStudentsData = _allStudentsData;
          if (_searchController.text.trim().isEmpty) {
            _searchResults = List<dynamic>.from(_allStudentsData);
          }
        } catch (_) {}
      }
      // استرجاع ودمج جميع الإشعارات السابقة والجديدة من كل المصادر المحلية والسحابية
      final recoveredLogs =
          await ScalableSchoolCloudService.restoreAndMergeAllStudentLogs(
        schoolCode: _schoolCode,
        currentLogs: _studentLogs,
        defaultAuthor: _currentAdminName,
      );
      await ConductBehaviorManager.loadFromStorage(_schoolCode);
      ConductBehaviorManager.syncFromArchiveLogs(recoveredLogs);
      await ConductBehaviorManager.saveToStorage(_schoolCode);

      if (mounted) {
        setState(() {
          _studentLogs = recoveredLogs;
          _sortStudentsByAbsenceAndReports(_searchResults);
        });

        String storageKey = '${_schoolCode}_$_adminPhone';
        await prefs.setString(
            'saved_student_logs_$storageKey', jsonEncode(_studentLogs));
        await prefs.setString(
            'backup_student_logs_$_schoolCode', jsonEncode(_studentLogs));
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
        String dPhone =
            (dData['phone'] ?? dData['admin_phone'] ?? '').toString().trim();
        String dName =
            (dData['name'] ?? dData['admin_name'] ?? dData['owner_name'] ?? '')
                .toString()
                .trim();
        if (dName.isNotEmpty &&
            (dPhone == _adminPhone || resolvedDeviceOwner == 'الإدارة')) {
          resolvedDeviceOwner = dName;
        }
      }
      if (resolvedDeviceOwner.isNotEmpty && resolvedDeviceOwner != 'الإدارة') {
        prefs.setString('admin_name', resolvedDeviceOwner);
      }

      if (mounted) {
        setState(() {
          _currentAdminName = resolvedDeviceOwner;
          _devicesCount = devicesSnapshot.docs
              .where((d) => d.data()['status'] == 'approved')
              .length;
          if (_devicesCount == 0) _devicesCount = 1;
        });
      }
    } catch (_) {}
  }

  Future<void> _syncDataToCloudAndMemory({String? targetStudentCode}) async {
    final prefs = await SharedPreferences.getInstance();
    String storageKey = '${_schoolCode}_$_adminPhone';
    await prefs.setString('saved_tuteur_status_$storageKey', _tuteurStatus);
    await prefs.setString('saved_eleve_status_$storageKey', _eleveStatus);
    await prefs.setString('saved_school_name_$storageKey', _schoolName);
    await prefs.setString('saved_region_info_$storageKey', _regionInfo);
    await prefs.setString(
        'saved_tuteurs_db_$storageKey', jsonEncode(_globalTuteurDatabase));
    await prefs.setString(
        'saved_students_db_$storageKey', jsonEncode(_allStudentsData));
    await prefs.setString(
        'saved_student_logs_$storageKey', jsonEncode(_studentLogs));
    await prefs.setString(
        'backup_student_logs_$_schoolCode', jsonEncode(_studentLogs));
    if (globalPendingMassarEdits.isNotEmpty) {
      await prefs.setString('saved_pending_massar_$storageKey',
          jsonEncode(globalPendingMassarEdits));
      await prefs.setString('backup_pending_massar_$_schoolCode',
          jsonEncode(globalPendingMassarEdits));
    }

    if (_schoolCode.isEmpty) return;
    if (targetStudentCode != null &&
        targetStudentCode.isNotEmpty &&
        _studentLogs.containsKey(targetStudentCode)) {
      try {
        await (ScalableSchoolCloudService.saveSingleStudentArchive(
          _schoolCode,
          targetStudentCode,
          Map<String, dynamic>.from(_studentLogs[targetStudentCode]),
        ) as Future<dynamic>)
            .timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Cloud student archive sync skipped: $e');
      }
    } else {
      final entries = _studentLogs.entries.toList();
      for (int i = 0; i < entries.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        final end = (i + 400 > entries.length) ? entries.length : i + 400;
        for (int j = i; j < end; j++) {
          final e = entries[j];
          final cleanData = Map<String, dynamic>.from(e.value as Map);
          cleanData.remove('updated_at');
          batch.set(
            FirebaseFirestore.instance
                .collection('schools')
                .doc(_schoolCode)
                .collection('student_archive')
                .doc(e.key),
            {
              ...cleanData,
              'student_code': e.key,
              'updated_at': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        try {
          await batch.commit();
        } catch (_) {}
      }
    }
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

  Map<String, dynamic> _mergeStudentLogs(
      Map<String, dynamic> localLogs, Map<String, dynamic> cloudLogs) {
    Map<String, dynamic> merged = {};

    void ingest(Map<String, dynamic> source) {
      source.forEach((code, rawEntry) {
        if (rawEntry is! Map) return;
        final entry = Map<String, dynamic>.from(rawEntry);
        final rawHist = List<dynamic>.from(entry['history'] ?? []);

        if (!merged.containsKey(code)) {
          final cleanHist = <dynamic>[];
          final seen = <String>{};
          for (int i = 0; i < rawHist.length; i++) {
            final rh = rawHist[i];
            if (rh is! Map) continue;
            final h = Map<String, dynamic>.from(rh);
            final dt = (h['date'] ?? '').toString().trim();
            if (dt == 'سجل مسترجع') continue;
            _ensureHistoryItemFields(h, code, i, entry);
            final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
            final dedupKey = (h['notification_id'] ?? '')
                    .toString()
                    .startsWith('N_')
                ? h['notification_id'].toString()
                : '$dayOnly|${(h['violation'] ?? '').toString().trim()}|${(h['category'] ?? '').toString().trim()}';
            if (seen.add(dedupKey)) cleanHist.add(h);
          }
          entry['history'] = cleanHist;
          entry['notifications_count'] = cleanHist.length;
          merged[code] = entry;
          return;
        }

        final existing = Map<String, dynamic>.from(merged[code] as Map);
        final eHist = List<dynamic>.from(existing['history'] ?? []);
        final Map<String, int> keyToIndex = {};
        for (int i = 0; i < eHist.length; i++) {
          if (eHist[i] is! Map) continue;
          final m = Map<String, dynamic>.from(eHist[i] as Map);
          _ensureHistoryItemFields(m, code, i, existing);
          eHist[i] = m;
          final dt = (m['date'] ?? '').toString().trim();
          final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
          keyToIndex[m['notification_id'].toString()] = i;
          keyToIndex['$dayOnly|${(m['violation'] ?? '').toString().trim()}'] =
              i;
        }

        for (int i = 0; i < rawHist.length; i++) {
          final rh = rawHist[i];
          if (rh is! Map) continue;
          final h = Map<String, dynamic>.from(rh);
          final dt = (h['date'] ?? '').toString().trim();
          if (dt == 'سجل مسترجع') continue;
          _ensureHistoryItemFields(h, code, i, entry);
          final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
          final idKey = h['notification_id'].toString();
          final contentKey =
              '$dayOnly|${(h['violation'] ?? '').toString().trim()}';
          final existingIdx = keyToIndex[idKey] ?? keyToIndex[contentKey];

          if (existingIdx == null) {
            keyToIndex[idKey] = eHist.length;
            keyToIndex[contentKey] = eHist.length;
            eHist.add(h);
          } else {
            final cur = Map<String, dynamic>.from(eHist[existingIdx] as Map);
            if (cur['responded'] != 'نعم' && h['responded'] == 'نعم')
              cur['responded'] = 'نعم';
            if (cur['attended'] != 'نعم' && h['attended'] == 'نعم')
              cur['attended'] = 'نعم';
            if (cur['resolved'] != 'نعم' && h['resolved'] == 'نعم')
              cur['resolved'] = 'نعم';
            if ((cur['sent_at'] ?? '').toString().isEmpty &&
                (h['sent_at'] ?? '').toString().isNotEmpty) {
              cur['sent_at'] = h['sent_at'];
            }
            if ((cur['date'] ?? '').toString().trim() == 'سابق' &&
                dt != 'سابق' &&
                dt.isNotEmpty) {
              cur['date'] = dt;
            }
            eHist[existingIdx] = cur;
          }
        }

        existing['history'] = eHist;
        existing['notifications_count'] = eHist.length;
        final eCalls = (existing['calls_count'] as num?)?.toInt() ?? 0;
        final nCalls = (entry['calls_count'] as num?)?.toInt() ?? 0;
        existing['calls_count'] = eCalls > nCalls ? eCalls : nCalls;
        final eVisits = (existing['parent_visits'] as num?)?.toInt() ?? 0;
        final nVisits = (entry['parent_visits'] as num?)?.toInt() ?? 0;
        existing['parent_visits'] = eVisits > nVisits ? eVisits : nVisits;
        String firstAuth = (existing['first_author'] ??
                entry['first_author'] ??
                existing['author'] ??
                entry['author'] ??
                '')
            .toString()
            .trim();
        if (firstAuth.isNotEmpty) {
          existing['first_author'] = firstAuth;
          existing['author'] = firstAuth;
        }
        if ((existing['last_sent_date'] ?? '').toString().isEmpty &&
            (entry['last_sent_date'] ?? '').toString().isNotEmpty) {
          existing['last_sent_date'] = entry['last_sent_date'];
        }
        _recalcLogSummaryFromHistory(existing);
        merged[code] = existing;
      });
    }

    ingest(cloudLogs);
    ingest(localLogs);
    return merged;
  }

  bool _requiresTeacherAlert(String msg) {
    return msg.contains('الهاتف النقال') ||
        msg.contains('الأدوات الدراسية') ||
        msg.contains('كتابة الدروس') ||
        msg.contains('التشويش وإثارة الفوضى');
  }

  Future<void> _sendSmsMessage(
    String phoneNumber,
    String messageContent, {
    String? studentCode,
    String? category,
  }) async {
    String cleanPhone = _cleanPhoneForCallOrSms(phoneNumber);
    if (cleanPhone.isEmpty) return;

    await _launchSmsOrCopyFallback(
      cleanPhone,
      messageContent,
      errorText: '❌ تعذر فتح تطبيق الرسائل النصية',
    );

    if (studentCode != null && studentCode.isNotEmpty) {
      await _recordNotificationInArchive(
        studentCode: studentCode,
        messageContent: messageContent,
        category: category ?? 'رسالة حرة',
        communicationType: 'SMS 📱',
      );

      if (_requiresTeacherAlert(messageContent) && mounted) {
        Future.delayed(const Duration(milliseconds: 700), () {
          if (mounted) _showSpecificTeacherNotificationDialog(studentCode);
        });
      }
    }
  }

  Future<void> _sendBulkSmsMessage(
    List<dynamic> recipients,
    String messageContent, {
    String category = 'رسالة حرة',
  }) async {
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

    List<String> cleanPhones = [];
    for (var item in recipients) {
      Map<String, dynamic> rec = Map<String, dynamic>.from(item as Map);
      String p = _cleanPhoneForCallOrSms((rec['phone'] ?? '').toString());
      if (p.isNotEmpty && !cleanPhones.contains(p)) cleanPhones.add(p);
    }
    if (cleanPhones.isEmpty) return;

    String separator = (!kIsWeb && Platform.isIOS) ? ',' : ';';
    await _launchSmsOrCopyFallback(
      cleanPhones.join(separator),
      genericMsg,
      errorText: '❌ تعذر فتح تطبيق الرسائل الجماعية',
    );

    Set<String> loggedCodes = {};
    for (var item in recipients) {
      Map<String, dynamic> rec = Map<String, dynamic>.from(item as Map);
      String code = (rec['code'] ?? '').toString();
      if (code.isNotEmpty && loggedCodes.add(code)) {
        await _recordNotificationInArchive(
          studentCode: code,
          messageContent: genericMsg,
          category: category,
          communicationType: 'SMS جماعي 📱',
        );
      }
    }
  }

  Future<void> _recordStudentCallCounter(
      String phoneNumber, String studentCode) async {
    final String cleanNumber = toLocalMoroccanPhone(phoneNumber);
    if (cleanNumber.isEmpty) return;

    var log = _getStudentLog(studentCode);
    final now = DateTime.now();
    String currentDate = DateFormat('yyyy-MM-dd').format(now);
    String currentStamp = DateFormat('yyyy-MM-dd HH:mm').format(now);
    String callDetail = 'اتصال هاتفي مباشر بولي الأمر ($cleanNumber) 📞';

    String existingFirst =
        (log['first_author'] ?? log['author'] ?? '').toString().trim();
    String firstAuthor =
        (existingFirst.isNotEmpty && existingFirst != 'الإدارة')
            ? existingFirst
            : _currentAdminName;

    log['calls_count'] = (log['calls_count'] ?? 0) + 1;
    log['communication_type'] = 'اتصال هاتفي مباشر 📞';
    log['last_violation'] = callDetail;
    log['last_sent_date'] = currentStamp;
    log['first_author'] = firstAuthor;
    log['author'] = firstAuthor;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    final nid = _generateNotificationId(studentCode);
    history.add({
      'notification_id': nid,
      'date': currentDate,
      'sent_at': currentStamp,
      'category': log['archive_category'] ?? 'ملف المواظبة والسلوك',
      'violation': callDetail,
      'communication_type': 'اتصال هاتفي مباشر 📞',
      'author': firstAuthor,
      'responded': 'لا',
      'attended': 'لا',
      'resolved': 'لا',
    });
    log['history'] = history;
    _selectedTrackingNotifId = nid;

    if (mounted) setState(() {});
    unawaited(_syncDataToCloudAndMemory(targetStudentCode: studentCode));
  }

  final TextEditingController _customBulkMessageController =
      TextEditingController(
    text:
        'السلام عليكم، نربط الاتصال بكم بخصوص تتبع مسار ابنتكم/ابنكم المدرسي. المرجو التواصل مع الإدارة. شكراً.',
  );
// --- دالة جديدة: الطابور التتابعي للـ SMS (للرسائل المتغيرة) ---
  Future<void> _startBatchSmsSendingWithQueue(
      List<dynamic> recipients, String message,
      {String category = 'إشعارات عامة'}) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      Map<String, dynamic> recipient = recipients[i] as Map<String, dynamic>;
      String cleanPhone =
          recipient['phone'].toString().replaceAll(RegExp(r'\D'), '');

      String name = recipient['name']?.toString() ?? '';
      String code = recipient['code']?.toString() ?? '';
      String gender = recipient['gender']?.toString().trim() ?? 'ذكر';
      bool isFemale = gender == 'انثى' || gender == 'أنثى';
      String passTuteur =
          recipient['massar_pass_tuteur']?.toString() ?? 'XXXXX';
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

      String formattedSmsPhone = _cleanPhoneForCallOrSms(cleanPhone);
      await _launchSmsOrCopyFallback(formattedSmsPhone, personalizedMsg);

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
                  Text('الطابور التتابعي لـ SMS',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text(
                  'تم تجهيز رسالة SMS لـ ($name).\n\nالتقدم: (${i + 1} من ${recipients.length})\n\nاضغط "التالي" للموالي.',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إيقاف',
                        style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('✅ تم الانتهاء من إرسال رسائل SMS بنجاح!')));
  }

  Future<void> _startBatchWhatsAppSendingWithCustomMessage(
      List<dynamic> recipients, String message,
      {String category = 'إشعارات عامة'}) async {
    if (recipients.isEmpty) return;

    for (int i = 0; i < recipients.length; i++) {
      Map<String, dynamic> recipient = recipients[i] as Map<String, dynamic>;
      String waPhone = normalizeMoroccanPhone(recipient['phone'].toString());

      String name = recipient['name']?.toString() ?? '';
      if (waPhone.length < 9) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ رقم واتساب غير صالح للتلميذ(ة): $name'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        continue;
      }
      String code = recipient['code']?.toString() ?? '';
      String gender = recipient['gender']?.toString().trim() ?? 'ذكر';
      bool isFemale = gender == 'انثى' || gender == 'أنثى';
      String passTuteur =
          recipient['massar_pass_tuteur']?.toString() ?? 'XXXXX';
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
      final Uri waUri = Uri.parse('https://wa.me/$waPhone?text=$encodedMsg');
      final Uri waAppUri =
          Uri.parse('whatsapp://send?phone=$waPhone&text=$encodedMsg');
      final bool opened = await _launchExternalFast(
        waUri,
        fallbackUri: waAppUri,
        errorText: '❌ تعذر فتح تطبيق واتساب للرقم $waPhone',
      );
      if (opened && code.isNotEmpty) {
        unawaited(_recordNotificationInArchive(
          studentCode: code,
          messageContent: personalizedMsg,
          category: category,
          communicationType: 'واتساب جماعي 🟢',
        ));
      }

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
                  Icon(Icons.mark_chat_read,
                      color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لـ WhatsApp',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text(
                  'تم توجيه رسالة لـ ($name).\n\nالتقدم: (${i + 1} من ${recipients.length})\n\nاضغط "التالي" للإرسال للموالي.',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إيقاف',
                        style: TextStyle(color: Colors.red))),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      }
    }
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('✅ تم الانتهاء من إرسال جميع الرسائل بنجاح!')));
  }

  void _showBulkActionDialog(BuildContext context) {
    if (_selectedStudentCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('⚠️ لم يتم اختيار أي تلميذ!')));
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
                  var student = _allStudentsData.firstWhere(
                      (s) => s['code'] == code,
                      orElse: () => <String, dynamic>{});
                  if (student.isNotEmpty) {
                    String sName = student['name'] ?? '';
                    Map<String, dynamic> recipientData = {
                      'name': sName,
                      'code': student['code'], // 🟢 ضفنا هاد السطر
                      'gender': student['gender'],
                      'massar_pass_tuteur': student['massar_pass_tuteur'],
                      'massar_pass_eleve': student['massar_pass_eleve']
                    };

                    if (sendToTuteur &&
                        student['tuteur_phone'] != 'غير متوفر' &&
                        student['tuteur_phone'] != null) {
                      validRecipients.add(
                          {'phone': student['tuteur_phone'], ...recipientData});
                    }
                    if (sendToFather &&
                        student['father_phone'] != 'غير متوفر' &&
                        student['father_phone'] != null) {
                      validRecipients.add(
                          {'phone': student['father_phone'], ...recipientData});
                    }
                    if (sendToMother &&
                        student['mother_phone'] != 'غير متوفر' &&
                        student['mother_phone'] != null) {
                      validRecipients.add(
                          {'phone': student['mother_phone'], ...recipientData});
                    }
                  }
                }
                return validRecipients;
              }

              return Padding(
                padding: EdgeInsets.only(
                  left: 16.0,
                  right: 16.0,
                  top: 16.0,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 16.0,
                ),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.9,
                  child: ListView(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                              '💬 إجراء جماعي لـ (${_selectedStudentCodes.length}) تلاميذ',
                              style: const TextStyle(
                                  color: Color(0xFFFDE047),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14)),
                          IconButton(
                              icon: const Icon(Icons.close, color: Colors.grey),
                              onPressed: () => Navigator.pop(context)),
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
                            const Text(
                                '🎯 تحديد المستلمين (يمكن اختيار أكثر من واحد):',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                            Row(
                              children: [
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الوصي',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                    value: sendToTuteur,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(
                                        () => sendToTuteur = val!),
                                  ),
                                ),
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الأب',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                    value: sendToFather,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(
                                        () => sendToFather = val!),
                                  ),
                                ),
                                Expanded(
                                  child: CheckboxListTile(
                                    title: const Text('الأم',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                    value: sendToMother,
                                    activeColor: const Color(0xFF15803D),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    onChanged: (val) => setStateSheet(
                                        () => sendToMother = val!),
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
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: const BorderSide(color: Color(0xFF3B82F6))),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('✍️ كتابة رسالة موحدة مخصصة:',
                                  style: TextStyle(
                                      color: Color(0xFF38BDF8),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12)),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _customBulkMessageController,
                                maxLines: 3,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12),
                                decoration: InputDecoration(
                                  hintText: 'اكتب نص الرسالة هنا...',
                                  filled: true,
                                  fillColor: const Color(0xFF1F2937),
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      List<dynamic> phones =
                                          getSelectedPhones();
                                      if (phones.isEmpty) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    '⚠️ لم يتم العثور على أرقام صحيحة للمستلمين المحددين!')));
                                        return;
                                      }
                                      String msg = _customBulkMessageController
                                          .text
                                          .trim();
                                      if (msg.isEmpty) return;
                                      Navigator.pop(context);
                                      _startBatchWhatsAppSendingWithCustomMessage(
                                          phones, msg,
                                          category: 'رسالة حرة');
                                    },
                                    icon: const Icon(Icons.chat,
                                        size: 14, color: Colors.white),
                                    label: const Text('واتساب جماعي',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF25D366)),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      List<dynamic> phones =
                                          getSelectedPhones();
                                      if (phones.isEmpty) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    '⚠️ لم يتم العثور على أرقام صحيحة للمستلمين المحددين!')));
                                        return;
                                      }
                                      String msg = _customBulkMessageController
                                          .text
                                          .trim();
                                      if (msg.isEmpty) return;
                                      Navigator.pop(context);

                                      // فحص هل الرسالة تحتوي على متغيرات (رسالة متغيرة)
                                      bool isDynamic =
                                          msg.contains(r'$studentName') ||
                                              msg.contains(r'$studentCode') ||
                                              msg.contains(r'$son') ||
                                              msg.contains(r'$caught') ||
                                              msg.contains(r'$him') ||
                                              msg.contains(r'$absent') ||
                                              msg.contains(r'$didnt') ||
                                              msg.contains(r'$passTuteur') ||
                                              msg.contains(r'$passEleve');

                                      if (isDynamic) {
                                        _startBatchSmsSendingWithQueue(
                                            phones, msg,
                                            category: 'رسالة حرة');
                                      } else {
                                        _sendBulkSmsMessage(phones, msg,
                                            category: 'رسالة حرة');
                                      }
                                    },
                                    icon: const Icon(Icons.sms,
                                        size: 14, color: Colors.white),
                                    label: const Text('SMS جماعي',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF38BDF8)),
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
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🔴 1. ملف المواظبة و السلوك:',
                              style: TextStyle(
                                  color: Color(0xFFF87171),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '📱 حيازة الهاتف النقال',
                          r'السلام عليكم، نلفت انتباهكم الكريم إلى أن $son التلميذ(ة): $studentName تم ضبط$him $caught بحيازة واستخدام الهاتف النقال داخل المؤسسة. الهاتف محجوز لدى الإدارة، ونطلب منكم الحضور الشخصي لمعالجة الأمر.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '🔇 التشويش وإثارة الفوضى',
                          r'السلام عليكم، نلفت انتباهكم إلى قيام $son التلميذ(ة): $studentName بالتشويش وإثارة الفوضى المتعمدة. نطلب منكم الحضور للمؤسسة لاتخاذ الإجراءات التأديبية.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '⏰ التماطل والاختباء',
                          r'السلام عليكم، نخبركم بأن $son التلميذ(ة): $studentName $absent بصفة متكررة عن الدخول للقسم ويلجأ للتماطل والاختباء. نرجو حضوركم لمعالجة الوضع.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '🧢 مخالفة الهندام (عامة)',
                          r'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام التلميذ(ة): $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة. نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '📚 الأدوات والواجبات',
                          r'السلام عليكم، نلفت انتباهكم إلى أن $son التلميذ(ة): $studentName $didnt بإحضار الأدوات الدراسية أو إنجاز الواجبات. نطلب منكم الحضور للتواصل معنا.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف المواظبة و السلوك',
                          '✍️ عدم كتابة الدروس',
                          r'السلام عليكم، نود إخباركم بأن $son التلميذ(ة): $studentName لا يقوم بكتابة الدروس. نطلب منكم الحضور للمؤسسة لمناقشة الأمر.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🟡 2. ملف الغياب و التاخر المتكرر:',
                              style: TextStyle(
                                  color: Color(0xFFFBBF24),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الغياب و التاخر المتكرر',
                          '⚠️ إشعار بالتأخر المتكرر',
                          r'السلام عليكم، نلفت انتباهكم الكريم بخصوص التأخر المتكرر للتلميذ(ة): $studentName. نرجو منكم تتبع المواظبة.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الغياب و التاخر المتكرر',
                          '📝 إشعار بالغياب اليومي',
                          r'السلام عليكم، نخبركم بتسجيل غياب التلميذ(ة): $studentName عن الحصص الدراسية لهذا اليوم. نرجو منكم تبرير الغياب.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('📄 3. ملف الالتزامات و الاشعارات:',
                              style: TextStyle(
                                  color: Color(0xFF60A5FA),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الالتزامات و الاشعارات',
                          '🤝 التزام بحسن السلوك',
                          r'السلام عليكم، نظراً للتجاوزات السلوكية للتلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بحسن السلوك.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الالتزامات و الاشعارات',
                          '⏰ التزام بالمواظبة',
                          r'السلام عليكم، نظراً لتكرار غياب وتأخر التلميذ(ة): $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بالمواظبة.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الالتزامات و الاشعارات',
                          '🚨 إشعار بعدم الالتحاق',
                          r'السلام عليكم، نخبركم بأن التلميذ(ة): $studentName لم يلتحق بالدراسة بعد. نرجو منكم الحضور للوقوف على الأسباب.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الالتزامات و الاشعارات',
                          '⚠️ إشعار بالانقطاع',
                          r'السلام عليكم، نظراً لتخلف وانقطاع التلميذ(ة): $studentName، نبلغكم بتسجيل حالة انقطاع مؤقت. يرجى الحضور لتسوية الوضعية.'),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الالتزامات و الاشعارات',
                          '❌ إشعار بالتشطيب',
                          r'السلام عليكم، نظراً للغياب المتكرر واستنفاد المساطر، تم إصدار إشعار بالتشطيب من اللوائح المدرسية للتلميذ(ة): $studentName.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🟢 4. ملف الحالات الصحية و الطارئة:',
                              style: TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف الحالات الصحية و الطارئة',
                          '📋 تحديث الملف الصحي',
                          r'السلام عليكم. في إطار حرص المؤسسة على أبنائكم، نرجو من أولياء أمور التلاميذ الذين يعانون من حالة صحية (إعاقة، مرض مزمن...) التواصل مع الإدارة لإيداع الوثائق الطبية لتحيين ملفاتهم.'),

                      const Divider(color: Color(0xFF374151)),
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🔵 5. ملف التسجيل و اداء الواجبات:',
                              style: TextStyle(
                                  color: Color(0xFFC084FC),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'ملف التسجيل و اداء الواجبات',
                          '📋 تذكير بوثائق التسجيل والخلاص',
                          r'السلام عليكم، المرجو التأكد من استكمال ملف وثائق التسجيل والتأمين للتلميذ(ة): $studentName في أقرب الآجال.'),
                      const Divider(color: Color(0xFF374151)),
                      // 🟢 الجزء الجديد (معدل بإضافة زر الواتساب والـ SMS التتابعي بنفس تنسيق باقي الإشعارات):
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🔑 6. ملف القن السري (مسار):',
                              style: TextStyle(
                                  color: Color(0xFFFDE047),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),

// خيار بيانات ولوج الولي
                      Card(
                        color: const Color(0xFF374151),
                        child: ListTile(
                          title: const Text('🔒 بيانات ولوج الولي',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'إرسال القن السري للولي عبر الطابور التتابعي',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 10)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // زر واتساب تتابعي
                              IconButton(
                                icon: const Icon(Icons.chat,
                                    color: Color(0xFF25D366), size: 20),
                                tooltip: 'واتساب (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                '⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg =
                                      '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بك لتتبع مسار ابنكم(تكم):

🔗 الرابط: https://moutamadris.men.gov.ma/waliye/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passTuteur

المرجو الاحتفاظ بهذه البيانات سرا وعدم مشاركتها.''';
                                  _startBatchWhatsAppSendingWithCustomMessage(
                                      phones, msg);
                                },
                              ),
                              // زر SMS تتابعي
                              IconButton(
                                icon: const Icon(Icons.sms,
                                    color: Color(0xFF38BDF8), size: 20),
                                tooltip: 'SMS (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                '⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg =
                                      '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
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
                          title: const Text('🔒 بيانات ولوج التلميذ',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'إرسال القن السري للتلميذ عبر الطابور التتابعي',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 10)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // زر واتساب تتابعي
                              IconButton(
                                icon: const Icon(Icons.chat,
                                    color: Color(0xFF25D366), size: 20),
                                tooltip: 'واتساب (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                '⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg =
                                      '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
إليك معلومات الولوج الخاصة بالتلميذ(ة):

🔗 الرابط: https://moutamadris.men.gov.ma/moutamadris/Account

👤 اسم المستخدم:
\$studentCode@taalim.ma

🔑 القن السري:
\$passEleve

المرجو الاحتفاظ بهذه البيانات سرا.''';
                                  _startBatchWhatsAppSendingWithCustomMessage(
                                      phones, msg);
                                },
                              ),
                              // زر SMS تتابعي
                              IconButton(
                                icon: const Icon(Icons.sms,
                                    color: Color(0xFF38BDF8), size: 20),
                                tooltip: 'SMS (طابور تتابعي)',
                                onPressed: () {
                                  List<dynamic> phones = getSelectedPhones();
                                  if (phones.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                '⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                                    return;
                                  }
                                  Navigator.pop(context);
                                  String msg =
                                      '''السلام عليكم، ولي أمر التلميذ(ة): \$studentName. 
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
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Text('🌟 7. تقارير المواكبة والمردودية:',
                              style: TextStyle(
                                  color: Color(0xFFF472B6),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold))),
                      _buildBulkProxyOption(
                          context,
                          getSelectedPhones,
                          'تقارير التتبع والمردودية',
                          '📈 شكر على تحسن المردودية',
                          r'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في مسار التلميذ(ة): $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.'),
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

  Widget _buildBulkProxyOption(
      BuildContext context,
      List<dynamic> Function() getSelectedPhones,
      String category,
      String title,
      String messageContent) {
    return Card(
      color: const Color(0xFF374151),
      child: ListTile(
        title: Text(title,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold)),
        subtitle: Text(messageContent,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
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
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
                  return;
                }
                Navigator.pop(context);
                _startBatchWhatsAppSendingWithCustomMessage(
                    phones, messageContent,
                    category: category);
              },
            ),
            // زر SMS -> إرسال جماعي نيشان
            IconButton(
              icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
              tooltip: 'SMS (إرسال جماعي نيشان)',
              onPressed: () {
                List<dynamic> phones = getSelectedPhones();
                if (phones.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('⚠️ يرجى تحديد جهة اتصال صحيحة!')));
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
    final TextEditingController callController =
        TextEditingController(text: log['calls_count'].toString());
    final TextEditingController notifController =
        TextEditingController(text: log['notifications_count'].toString());
    final TextEditingController visitController =
        TextEditingController(text: (log['parent_visits'] ?? 0).toString());

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('⚙️ تعديل العدادات يدوياً',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: callController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'عدد الاتصالات 📞', isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notifController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'عدد الإشعارات 💬', isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: visitController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'عدد زيارات ولي الأمر 🏫', isDense: true),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                onPressed: () {
                  log['calls_count'] =
                      int.tryParse(callController.text.trim()) ??
                          log['calls_count'];
                  log['notifications_count'] =
                      int.tryParse(notifController.text.trim()) ??
                          log['notifications_count'];
                  log['parent_visits'] =
                      int.tryParse(visitController.text.trim()) ??
                          (log['parent_visits'] ?? 0);
                  setState(() {});
                  _syncDataToCloudAndMemory();
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('✅ تم تحديث العدادات بنجاح')));
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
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
            title: const Text('💬 تأكيد حالة الإرسال عبر واتساب',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: const Text(
                'هل تم إرسال الرسالة بنجاح عبر الواتساب إلى ولي الأمر؟',
                style: TextStyle(color: Colors.white, fontSize: 13)),
            actions: [
              ElevatedButton.icon(
                onPressed: () {
                  var log = _getStudentLog(studentCode);
                  log['communication_type'] = 'واتساب 🟢';
                  setState(() {});
                  unawaited(_syncDataToCloudAndMemory(
                      targetStudentCode: studentCode));
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('✅ تم تأكيد تسجيل إرسال الإشعار بنجاح')));

                  if (_pendingTeacherAlertStudentCode != null) {
                    final tCode = _pendingTeacherAlertStudentCode!;
                    _pendingTeacherAlertStudentCode = null;
                    _showSpecificTeacherNotificationDialog(tCode);
                  }
                },
                icon: const Icon(Icons.check, size: 14, color: Colors.white),
                label: const Text('نعم، تم الإرسال ✅',
                    style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  _pendingTeacherAlertStudentCode = null;
                  var log = _getStudentLog(studentCode);
                  log['responded'] = 'لا';
                  List<dynamic> hist = List<dynamic>.from(log['history'] ?? []);
                  if (hist.isNotEmpty) {
                    hist.removeLast();
                    log['history'] = hist;
                    if ((log['notifications_count'] ?? 0) > 0) {
                      log['notifications_count'] =
                          (log['notifications_count'] as int) - 1;
                    }
                  }
                  setState(() {});
                  unawaited(_syncDataToCloudAndMemory(
                      targetStudentCode: studentCode));
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('⚠️ تم إلغاء تسجيل الإشعار لعدم إرساله')));
                },
                icon: const Icon(Icons.close, size: 14, color: Colors.white),
                label: const Text('لا، الرقم غير مسجل ❌',
                    style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626)),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendWhatsAppMessage(
    String phoneNumber,
    String messageContent,
    String studentCode,
    String category,
  ) async {
    String cleanPhone = _cleanPhoneForWhatsApp(phoneNumber);
    if (cleanPhone.isEmpty) return;

    _pendingWhatsAppStudentCode = studentCode;
    if (_requiresTeacherAlert(messageContent)) {
      _pendingTeacherAlertStudentCode = studentCode;
    }

    String encodedMessage = Uri.encodeComponent(messageContent);
    final Uri whatsappUri =
        Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
    final Uri whatsappAppUri =
        Uri.parse('whatsapp://send?phone=$cleanPhone&text=$encodedMessage');

    await _launchExternalFast(
      whatsappUri,
      fallbackUri: whatsappAppUri,
      errorText: '❌ تعذر فتح تطبيق واتساب',
    );

    unawaited(_recordNotificationInArchive(
      studentCode: studentCode,
      messageContent: messageContent,
      category: category,
      communicationType: 'واتساب 🟢',
    ));
  }

  Map<String, dynamic> _computeConductEvaluationBadge(String studentCode) {
    final rec = ConductBehaviorManager.getRecord(studentCode);
    final eval = ConductBehaviorManager.evaluateStudent(studentCode);
    final double score = (eval['score'] as double);
    final double unjHours = (rec['unjustified_hours'] ?? 0).toDouble();
    final int consecDays = (rec['consecutive_days'] ?? 0) as int;
    final int repSev = (rec['reports_severe'] ?? 0) as int;
    final int totalReports = (eval['total_reports'] as int);

    if (consecDays >= 15 || score < 8.0) {
      return {
        'text': 'منقطع / وضعية تأديبية حرجة جداً 🚨',
        'color': const Color(0xFFDC2626),
      };
    } else if (score < 10.0 || repSev > 0 || unjHours > 60) {
      return {
        'text': 'غير منضبط / يستوجب مجلس الانضباط 🔴',
        'color': const Color(0xFFEF4444),
      };
    } else if (score < 14.0 || unjHours > 20 || totalReports >= 2) {
      return {
        'text': 'متوسط / يحتاج مواكبة وتتبع مستمر 🟠',
        'color': const Color(0xFFF97316),
      };
    } else if (score < 18.0 || unjHours > 0 || totalReports == 1) {
      return {
        'text': 'حسن / انضباط مقبول 🟡',
        'color': const Color(0xFFFDE047),
      };
    } else {
      return {
        'text': 'ممتاز / منضبط ومواظب جداً 🟢',
        'color': const Color(0xFF34D399),
      };
    }
  }

  void _showStudentCardDialog(BuildContext context,
      Map<String, dynamic> student, Map<String, dynamic> log) {
    final String stCode = (student['code'] ?? '').toString();
    String currentSchoolYear = '2026/2027';
    List<dynamic> history = log['history'] ?? [];

    if (history.isEmpty && log['last_violation'] != 'لم يتم تسجيل مخالفة بعد') {
      history.add({
        'date': 'سابق',
        'category': log['archive_category'],
        'violation': log['last_violation'],
        'author': ''
      });
    }

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            final rec = ConductBehaviorManager.getRecord(stCode);
            final eval = ConductBehaviorManager.evaluateStudent(stCode);
            final double score = eval['score'] as double;
            final String alertTag = eval['alert_tag'].toString();
            final evalBadge = _computeConductEvaluationBadge(stCode);
            final String evaluationText = evalBadge['text'] as String;
            final Color evaluationColor = evalBadge['color'] as Color;
            final Color scColor = score >= 16
                ? const Color(0xFF34D399)
                : (score >= 12
                    ? const Color(0xFFFDE047)
                    : (score >= 10
                        ? const Color(0xFFF97316)
                        : const Color(0xFFEF4444)));
            final int visitsCount = (log['parent_visits'] ?? 0) as int;

            void updateParentVisits(int newVisits) {
              if (newVisits < 0) newVisits = 0;
              log['parent_visits'] = newVisits;
              if (newVisits > 0) {
                log['attended'] = 'نعم';
              }
              setStateDialog(() {});
              if (mounted) setState(() {});
              unawaited(_syncDataToCloudAndMemory(targetStudentCode: stCode));
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF111827),
                contentPadding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFF374151))),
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
                            const Icon(Icons.account_box,
                                size: 40, color: Color(0xFF38BDF8)),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text('البطاقة التربوية الشاملة',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                Text('الموسم الدراسي: $currentSchoolYear',
                                    style: const TextStyle(
                                        color: Colors.grey, fontSize: 11)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<String>(
                          future: GlobalStudentIndexService.buildStudentQrPayload(
                            schoolCode: _schoolCode,
                            schoolName: _schoolName,
                            student: student,
                            tuteur: globalTuteursDb[stCode],
                          ),
                          builder: (context, qrSnap) {
                            final qrData = qrSnap.data ?? '';
                            if (qrData.isEmpty) return const SizedBox.shrink();
                            return Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: const Color(0xFF38BDF8), width: 1.2),
                              ),
                              child: Row(
                                children: [
                                  QrImageView(
                                    data: qrData,
                                    version: QrVersions.auto,
                                    size: 74,
                                    padding: EdgeInsets.zero,
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'رمز QR للربط الفوري لتطبيق الأولياء',
                                          style: TextStyle(
                                            color: Color(0xFF0F172A),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        SizedBox(height: 3),
                                        Text(
                                          'امسح هذا الرمز من تطبيق «التواصل المدرسي» لربط ملف التلميذ مباشرة بضغطة واحدة.',
                                          style: TextStyle(
                                            color: Color(0xFF475569),
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        const Divider(
                            color: Color(0xFF374151), height: 20, thickness: 1),

                        _buildCardRow('اسم التلميذ:', student['name'],
                            isBold: true),
                        _buildCardRow('المستوى/القسم:', student['class']),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            children: [
                              const Expanded(
                                  flex: 2,
                                  child: Text('رمز مسار:',
                                      style: TextStyle(
                                          color: Color(0xFF9CA3AF),
                                          fontSize: 12))),
                              Expanded(
                                flex: 3,
                                child: SelectableText(
                                  '${student['code'] ?? ''}',
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const Divider(color: Color(0xFF374151), height: 20),

                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: scColor.withValues(alpha: 0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                      'نقطة المواظبة والسلوك: ${score.toStringAsFixed(2)} / 20',
                                      style: TextStyle(
                                          color: scColor,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold)),
                                  IconButton(
                                    icon: const Icon(Icons.edit_note,
                                        color: Color(0xFF38BDF8), size: 20),
                                    tooltip:
                                        'تحيين ساعات الغياب والتقارير والالتزام',
                                    onPressed: () {
                                      _showQuickConductEditDialog(
                                          context, student, () {
                                        setStateDialog(() {});
                                        setState(() =>
                                            _sortStudentsByAbsenceAndReports(
                                                _searchResults));
                                      });
                                    },
                                  ),
                                ],
                              ),
                              if (alertTag.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(alertTag,
                                      style: const TextStyle(
                                          color: Color(0xFFF87171),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                              _buildCardRow('الغياب غير المبرر:',
                                  '${rec['unjustified_hours']} ساعة (خصم -${(eval['absence_ded'] as double).toStringAsFixed(2)})'),
                              _buildCardRow('الغياب المبرر:',
                                  '${rec['justified_hours']} ساعة (لا يُخصم)'),
                              if ((rec['updated_at'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                _buildCardRow(
                                    'آخر تحيين للغياب:', '${rec['updated_at']}',
                                    valueColor: const Color(0xFF38BDF8)),
                              _buildCardRow('الغياب المتصل:',
                                  '${rec['consecutive_days'] ?? 0} يوم ${(rec['consecutive_days'] ?? 0) >= 15 ? "(حالة انقطاع)" : ""}'),
                              _buildCardRow('التأخرات المتكررة:',
                                  '${rec['tardiness_count']} تأخر (خصم -${(eval['tardy_ded'] as double).toStringAsFixed(2)})'),
                              _buildCardRow('التقارير المثبتة:',
                                  'فردي: ${rec['reports_individual']} | جماعي: ${rec['reports_collective']} | هاتف: ${rec['reports_org']} | جسيم: ${rec['reports_severe']}'),
                              _buildCardRow('محاضر بدون دليل:',
                                  '${rec['reports_unverified']} (للمتابعة فقط - 0 خصم)'),
                              _buildCardRow(
                                  'الالتزام (${rec['commitment_count']}):',
                                  '${rec['commitment_status']}${rec['commitment_reason'].toString().isNotEmpty ? ' (${rec['commitment_reason']})' : ''}'),
                            ],
                          ),
                        ),
                        _buildCardRow(
                            'التقييم التربوي والانضباط:', evaluationText,
                            valueColor: evaluationColor, isBold: true),
                        _buildCardRow('مجموع الإشعارات:',
                            '${log['notifications_count'] ?? 0} إشعار'),
                        _buildCardRow('مجموع الاتصالات:',
                            '${log['calls_count'] ?? 0} مكالمة'),

                        // صف زيارات ولي الأمر قابل للتعديل السريع من داخل البطاقة
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            children: [
                              const Expanded(
                                flex: 2,
                                child: Text('زيارات ولي الأمر:',
                                    style: TextStyle(
                                        color: Color(0xFF9CA3AF),
                                        fontSize: 12)),
                              ),
                              Expanded(
                                flex: 3,
                                child: Row(
                                  children: [
                                    Text('$visitsCount زيارة',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () =>
                                          updateParentVisits(visitsCount - 1),
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                            color: const Color(0xFF374151),
                                            borderRadius:
                                                BorderRadius.circular(4)),
                                        child: const Icon(Icons.remove,
                                            size: 15, color: Color(0xFFF87171)),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () =>
                                          updateParentVisits(visitsCount + 1),
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                            color: const Color(0xFF15803D),
                                            borderRadius:
                                                BorderRadius.circular(4)),
                                        child: const Icon(Icons.add,
                                            size: 15, color: Colors.white),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () {
                                        final vCtrl = TextEditingController(
                                            text: '$visitsCount');
                                        showDialog(
                                          context: context,
                                          builder: (vCtx) => Directionality(
                                            textDirection: TextDirection.rtl,
                                            child: AlertDialog(
                                              backgroundColor:
                                                  const Color(0xFF1F2937),
                                              title: const Text(
                                                  '🏫 تعديل عدد زيارات ولي الأمر',
                                                  style: TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontSize: 14)),
                                              content: TextField(
                                                controller: vCtrl,
                                                keyboardType:
                                                    TextInputType.number,
                                                autofocus: true,
                                                style: const TextStyle(
                                                    color: Colors.white),
                                                decoration:
                                                    const InputDecoration(
                                                        labelText:
                                                            'عدد الزيارات'),
                                              ),
                                              actions: [
                                                TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(vCtx),
                                                    child: const Text('إلغاء',
                                                        style: TextStyle(
                                                            color:
                                                                Colors.grey))),
                                                ElevatedButton(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                          backgroundColor:
                                                              const Color(
                                                                  0xFF15803D)),
                                                  onPressed: () {
                                                    final parsed = int.tryParse(
                                                            vCtrl.text
                                                                .trim()) ??
                                                        visitsCount;
                                                    Navigator.pop(vCtx);
                                                    updateParentVisits(parsed);
                                                  },
                                                  child: const Text('حفظ',
                                                      style: TextStyle(
                                                          color: Colors.white)),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                      child: const Icon(Icons.edit,
                                          size: 16, color: Color(0xFFFDE047)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const Divider(color: Color(0xFF374151), height: 20),

                        FutureBuilder<List<String>>(
                          future: _loadTeacherNotesForStudent(student),
                          builder: (context, snap) {
                            final notes = snap.data ?? const <String>[];
                            return Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1F2937),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: notes.isNotEmpty
                                      ? const Color(0xFFFDE047)
                                          .withValues(alpha: 0.6)
                                      : const Color(0xFF374151),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          '📝 ملاحظات الأساتذة (من الملف الإحصائي الشامل):',
                                          style: TextStyle(
                                            color: Color(0xFFFDE047),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      if (notes.isNotEmpty)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6),
                                            minimumSize: const Size(0, 26),
                                          ),
                                          onPressed: () {
                                            final combined = notes.join('\n');
                                            Clipboard.setData(
                                                ClipboardData(text: combined));
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                    '📋 تم نسخ جميع ملاحظات الأساتذة لإدراجها داخل تفاصيل الرد'),
                                                backgroundColor:
                                                    Color(0xFF15803D),
                                              ),
                                            );
                                          },
                                          icon: const Icon(Icons.copy,
                                              size: 14,
                                              color: Color(0xFF34D399)),
                                          label: const Text(
                                            'نسخ لتفاصيل الرد',
                                            style: TextStyle(
                                                color: Color(0xFF34D399),
                                                fontSize: 10.5),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  if (snap.connectionState ==
                                      ConnectionState.waiting)
                                    const Text('جاري جلب ملاحظات الأساتذة...',
                                        style: TextStyle(
                                            color: Colors.white54,
                                            fontSize: 10.5))
                                  else if (notes.isEmpty)
                                    const Text(
                                        'لا توجد ملاحظات مسجلة من الأساتذة حالياً.',
                                        style: TextStyle(
                                            color: Colors.white54,
                                            fontSize: 10.5))
                                  else
                                    ...notes.map((line) => Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 3),
                                          child: SelectableText(
                                            '• $line',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              height: 1.4,
                                            ),
                                          ),
                                        )),
                                ],
                              ),
                            );
                          },
                        ),

                        const Divider(color: Color(0xFF374151), height: 20),

                        const Text(
                            'سجل التقارير والمخالفات (يمكنك حذف الخطأ 🗑️):',
                            style: TextStyle(
                                color: Color(0xFF93C5FD),
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),

                        if (history.isEmpty)
                          const Text('لا توجد مخالفات أو تقارير مسجلة.',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 11))
                        else
                          ...history.asMap().entries.map((entry) {
                            int index = entry.key;
                            var item = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6.0),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                    color: const Color(0xFF1F2937),
                                    borderRadius: BorderRadius.circular(6)),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '📅 [${item['date']}] - ${item['violation']} (${item['category']})',
                                        style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 10,
                                            height: 1.4),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: Color(0xFFEF4444), size: 18),
                                      tooltip: 'حذف هذا التقرير بالخطأ',
                                      onPressed: () {
                                        setStateDialog(() {
                                          history.removeAt(index);
                                          log['history'] = history;
                                          if ((log['notifications_count'] ??
                                                  0) >
                                              0) {
                                            log['notifications_count'] =
                                                (log['notifications_count']
                                                        as int) -
                                                    1;
                                          }
                                        });
                                        setState(() {});
                                        _syncDataToCloudAndMemory();
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                              content: Text(
                                                  '🗑️ تم حذف الإشعار بنجاح وتحديث السجل')),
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
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _exportSingleStudentPDF(student, log,
                        evaluationText, currentSchoolYear, history),
                    icon:
                        const Icon(Icons.print, size: 14, color: Colors.white),
                    label: const Text('استخراج وطباعة',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showQuickConductEditDialog(BuildContext context,
      Map<String, dynamic> student, VoidCallback onSaved) {
    final String code = (student['code'] ?? '').toString();
    final rec = ConductBehaviorManager.getRecord(code);

    final unjCtrl =
        TextEditingController(text: '${rec['unjustified_hours'] ?? 0}');
    final jusCtrl =
        TextEditingController(text: '${rec['justified_hours'] ?? 0}');
    final consecCtrl = TextEditingController(
        text: '${rec['consecutive_days'] ?? 0}'); // 1. <-- جديد
    final tardyCtrl =
        TextEditingController(text: '${rec['tardiness_count'] ?? 0}');
    final indCtrl =
        TextEditingController(text: '${rec['reports_individual'] ?? 0}');
    final colCtrl =
        TextEditingController(text: '${rec['reports_collective'] ?? 0}');
    final orgCtrl = TextEditingController(text: '${rec['reports_org'] ?? 0}');
    final sevCtrl =
        TextEditingController(text: '${rec['reports_severe'] ?? 0}');
    final unvCtrl =
        TextEditingController(text: '${rec['reports_unverified'] ?? 0}');
    final commCountCtrl =
        TextEditingController(text: '${rec['commitment_count'] ?? 0}');
    final reasonCtrl =
        TextEditingController(text: '${rec['commitment_reason'] ?? ''}');

    final List<String> commOptions = [
      'لا يوجد',
      'منجز (مصادق عليه)',
      'منجز (بصمة/توقيع بالإدارة)',
      'تماطل التلميذ',
      'تعذر الاتصال (رقم خاطئ)',
      'رفض ولي الأمر / إتلاف الوثيقة',
    ];
    String selectedComm = commOptions.contains(rec['commitment_status'])
        ? rec['commitment_status']
        : 'لا يوجد';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setEditState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: Text('✏️ تحيين المواظبة: ${student['name']}',
                style: const TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: unjCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'غير مبرر (س)'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: jusCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'مبرر (س)'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: consecCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'متصل (أيام)'))), // 2. <-- جديد
                    ]),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: tardyCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'عدد التأخرات'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: indCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'تقارير فردية'))),
                    ]),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: colCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'تقارير جماعية'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: orgCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'تقارير هاتف/تنظيمية'))),
                    ]),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: sevCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'تقارير جسيمة (شجار)'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: unvCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'محاضر بدون دليل'))),
                    ]),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedComm,
                      dropdownColor: const Color(0xFF111827),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration:
                          const InputDecoration(labelText: 'حالة الالتزام'),
                      items: commOptions
                          .map(
                              (o) => DropdownMenuItem(value: o, child: Text(o)))
                          .toList(),
                      onChanged: (v) => setEditState(() => selectedComm = v!),
                    ),
                    Row(children: [
                      Expanded(
                          flex: 1,
                          child: TextField(
                              controller: commCountCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'عدد الالتزامات'))),
                      const SizedBox(width: 8),
                      Expanded(
                          flex: 2,
                          child: TextField(
                              controller: reasonCtrl,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                  labelText: 'السبب / ملاحظات'))),
                    ]),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
                onPressed: () async {
                  final double oldUnj =
                      (rec['unjustified_hours'] ?? 0).toDouble();
                  final double oldJus =
                      (rec['justified_hours'] ?? 0).toDouble();
                  final double newUnj =
                      double.tryParse(unjCtrl.text.trim()) ?? 0.0;
                  final double newJus =
                      double.tryParse(jusCtrl.text.trim()) ?? 0.0;
                  final String nowStamp =
                      DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());

                  final List<dynamic> historyLog = List<dynamic>.from(
                    rec['history_log'] is List
                        ? rec['history_log'] as List
                        : [],
                  );
                  if (newUnj != oldUnj || newJus != oldJus) {
                    historyLog.insert(0, {
                      'timestamp': nowStamp,
                      'old_unj': oldUnj,
                      'new_unj': newUnj,
                      'old_jus': oldJus,
                      'new_jus': newJus,
                      'note': reasonCtrl.text.trim(),
                    });
                    if (historyLog.length > 30)
                      historyLog.removeRange(30, historyLog.length);
                  }

                  rec['unjustified_hours'] = newUnj;
                  rec['justified_hours'] = newJus;
                  rec['consecutive_days'] =
                      int.tryParse(consecCtrl.text.trim()) ?? 0;
                  rec['tardiness_count'] =
                      int.tryParse(tardyCtrl.text.trim()) ?? 0;
                  rec['reports_individual'] =
                      int.tryParse(indCtrl.text.trim()) ?? 0;
                  rec['reports_collective'] =
                      int.tryParse(colCtrl.text.trim()) ?? 0;
                  rec['reports_org'] = int.tryParse(orgCtrl.text.trim()) ?? 0;
                  rec['reports_severe'] =
                      int.tryParse(sevCtrl.text.trim()) ?? 0;
                  rec['reports_unverified'] =
                      int.tryParse(unvCtrl.text.trim()) ?? 0;
                  rec['commitment_count'] =
                      int.tryParse(commCountCtrl.text.trim()) ?? 0;
                  rec['commitment_status'] = selectedComm;
                  rec['commitment_reason'] = reasonCtrl.text.trim();
                  rec['updated_at'] = nowStamp;
                  rec['history_log'] = historyLog;

                  ConductBehaviorManager.records[code] = rec;
                  await ConductBehaviorManager.saveToStorage(_schoolCode);
                  if (ctx.mounted) Navigator.pop(ctx);
                  onSaved();
                },
                child: const Text('حفظ واحتساب النقطة',
                    style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardRow(String title, String value,
      {Color? valueColor, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              flex: 2,
              child: Text(title,
                  style:
                      const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12))),
          Expanded(
              flex: 3,
              child: Text(value,
                  style: TextStyle(
                      color: valueColor ?? Colors.white,
                      fontSize: 12,
                      fontWeight:
                          isBold ? FontWeight.bold : FontWeight.normal))),
        ],
      ),
    );
  }

  Future<void> _exportSingleStudentPDF(
      Map<String, dynamic> student,
      Map<String, dynamic> log,
      String evaluationText,
      String schoolYear,
      List<dynamic> history) async {
    final List<String> teacherNotes =
        await _loadTeacherNotesForStudent(student);
    final String stCodePdf = (student['code'] ?? '').toString().trim();
    final String qrPayloadPdf =
        await GlobalStudentIndexService.buildStudentQrPayload(
      schoolCode: _schoolCode,
      schoolName: _schoolName,
      student: student,
      tuteur: globalTuteursDb[stCodePdf],
    );
    final pdf = pw.Document();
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
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.5)),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Center(
                      child: pw.Text('المملكة المغربية',
                          style: const pw.TextStyle(fontSize: 12))),
                  pw.Center(
                      child: pw.Text(
                          'وزارة التربية الوطنية والتعليم الأولي والرياضة',
                          style: const pw.TextStyle(fontSize: 12))),
                  pw.SizedBox(height: 5),
                  pw.Center(
                      child: pw.Text(cleanPdfText(_schoolName),
                          style: pw.TextStyle(
                              fontSize: 14, fontWeight: pw.FontWeight.bold))),
                  pw.SizedBox(height: 10),
                  pw.Divider(thickness: 1.5),
                  pw.SizedBox(height: 15),
                  pw.Center(
                      child: pw.Text('البطاقة التربوية الشاملة للتلميذ',
                          style: pw.TextStyle(
                              fontSize: 18, fontWeight: pw.FontWeight.bold))),
                  pw.Center(
                      child: pw.Text(
                          'الموسم الدراسي: $schoolYear (طبعة بتاريخ: ${DateFormat('yyyy-MM-dd').format(DateTime.now())})',
                          style: const pw.TextStyle(
                              fontSize: 10, color: PdfColors.grey700))),
                  pw.SizedBox(height: 20),
                  _buildPdfRow('الاسم الكامل للتلميذ(ة):',
                      cleanPdfText(student['name']), boldFont),
                  _buildPdfRow('المستوى والقسم:',
                      cleanPdfText(student['class']), boldFont),
                  _buildPdfRow(
                      'رقم مسار:', cleanPdfText(student['code']), boldFont),
                  pw.SizedBox(height: 15),
                  pw.Divider(thickness: 1, color: PdfColors.grey500),
                  pw.SizedBox(height: 15),
                  pw.Text('الإحصائيات العامة ونقطة المواظبة والسلوك:',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  ...(() {
                    final cRec = ConductBehaviorManager.getRecord(
                        (student['code'] ?? '').toString());
                    final cEval = ConductBehaviorManager.evaluateStudent(
                        (student['code'] ?? '').toString());
                    return [
                      _buildPdfRow(
                          'نقطة المواظبة والسلوك المستحقة:',
                          '${(cEval['score'] as double).toStringAsFixed(2)} / 20',
                          boldFont),
                      _buildPdfRow(
                          'ساعات الغياب:',
                          'غير مبررة: ${cRec['unjustified_hours']} س | مبررة: ${cRec['justified_hours']} س',
                          boldFont),
                      _buildPdfRow(
                          'التأخرات والتقارير المثبتة:',
                          '${cRec['tardiness_count']} تأخر | فردي: ${cRec['reports_individual']} | جماعي: ${cRec['reports_collective']} | هاتف: ${cRec['reports_org']} | جسيم: ${cRec['reports_severe']}',
                          boldFont),
                      _buildPdfRow(
                          'وضعية الالتزام:',
                          cleanPdfText(
                              '${cRec['commitment_status']} (${cRec['commitment_count']}) ${cRec['commitment_reason']}'),
                          boldFont),
                    ];
                  })(),
                  _buildPdfRow('التقييم التربوي والانضباط:',
                      cleanPdfText(evaluationText), boldFont),
                  _buildPdfRow('مجموع الإشعارات المرسلة:',
                      '${log['notifications_count'] ?? 0} إشعار', boldFont),
                  _buildPdfRow('مجموع الاتصالات الهاتفية:',
                      '${log['calls_count'] ?? 0} مكالمة', boldFont),
                  _buildPdfRow('عدد زيارات ولي الأمر:',
                      '${log['parent_visits'] ?? 0} زيارة', boldFont),
                  pw.SizedBox(height: 15),
                  pw.Divider(thickness: 1, color: PdfColors.grey500),
                  pw.SizedBox(height: 15),
                  pw.Text('سجل التقارير والمخالفات بالتفصيل:',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 10),
                  if (history.isEmpty)
                    pw.Text(
                        'لا توجد تقارير أو مخالفات مسجلة في ملف هذا التلميذ.',
                        style: const pw.TextStyle(fontSize: 12))
                  else
                    ...history.map((item) => pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 8),
                          child: pw.Row(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text('[${cleanPdfText(item['date'])}] ',
                                  style: pw.TextStyle(
                                      fontSize: 11,
                                      fontWeight: pw.FontWeight.bold)),
                              pw.Expanded(
                                  child: pw.Text(
                                      '- ${cleanPdfText(item['violation'])} (${cleanPdfText(item['category'])})',
                                      style: const pw.TextStyle(fontSize: 11))),
                            ],
                          ),
                        )),
                  if (teacherNotes.isNotEmpty) ...[
                    pw.SizedBox(height: 12),
                    pw.Divider(thickness: 1, color: PdfColors.grey500),
                    pw.SizedBox(height: 8),
                    pw.Text('ملاحظات الأساتذة:',
                        style: pw.TextStyle(
                            fontSize: 13, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 6),
                    ...teacherNotes.map((n) => pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 4),
                          child: pw.Text('• ${cleanPdfText(n)}',
                              style: const pw.TextStyle(fontSize: 10.5)),
                        )),
                  ],
                  pw.SizedBox(height: 24),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('توقيع الإدارة التربوية:',
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 12)),
                          pw.SizedBox(height: 26),
                          pw.Text('توقيع ولي الأمر (عِلم وخبر):',
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                      if (qrPayloadPdf.isNotEmpty)
                        pw.Container(
                          padding: const pw.EdgeInsets.all(6),
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(
                                color: PdfColors.grey600, width: 0.8),
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Column(
                            children: [
                              pw.BarcodeWidget(
                                barcode: pw.Barcode.qrCode(),
                                data: qrPayloadPdf,
                                width: 68,
                                height: 68,
                              ),
                              pw.SizedBox(height: 3),
                              pw.Text('QR للربط بتطبيق الأولياء',
                                  style: const pw.TextStyle(
                                      fontSize: 7.5, color: PdfColors.grey700)),
                            ],
                          ),
                        ),
                    ],
                  ),
                  pw.SizedBox(height: 20),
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
          pw.Expanded(
              flex: 2,
              child: pw.Text(label, style: const pw.TextStyle(fontSize: 11))),
          pw.Expanded(
              flex: 3,
              child: pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 11, fontWeight: pw.FontWeight.bold))),
        ],
      ),
    );
  }

  Future<void> _showArchiveReports(BuildContext context) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('schools')
          .doc(_schoolCode)
          .collection('student_archive')
          .get();
      if (snap.docs.isNotEmpty) {
        Map<String, dynamic> incoming = {};
        for (var doc in snap.docs) {
          incoming[doc.id] = doc.data();
        }
        setState(() {
          _studentLogs = _mergeStudentLogs(_studentLogs, incoming);
        });
      }
    } catch (_) {}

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
                Text('📁 الأرشيف الإداري والتقارير الرسمية',
                    style: TextStyle(color: Colors.white, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 470,
              child: ListView(
                children: [
                  _buildArchiveCategoryTile(context, 'ملف المواظبة والسلوك',
                      'حيازة الهاتف النقال، التشويش وإثارة الفوضى، التماطل والاختباء، مخالفة الهندام، الأدوات والواجبات، عدم كتابة الدروس'),
                  _buildArchiveCategoryTile(
                      context,
                      'ملف الغياب والتأخر المتكرر',
                      'إشعار بالتأخر المتكرر، إشعار بالغياب اليومي'),
                  _buildArchiveCategoryTile(
                      context,
                      'ملف الالتزامات والإشعارات',
                      'التزام بحسن السلوك، التزام بالمواظبة، إشعار بعدم الالتحاق، إشعار بالانقطاع، إشعار بالتشطيب'),
                  _buildArchiveCategoryTile(
                      context,
                      'ملف الحالات الصحية والطارئة',
                      'استفسار حالة مرضية / صحية، تحديث الملف الصحي'),
                  _buildArchiveCategoryTile(
                      context,
                      'ملف التسجيل وأداء الواجبات',
                      'تذكير بوثائق التسجيل والخلاص'),
                  _buildArchiveCategoryTile(context, 'تقارير التتبع والمردودية',
                      'إشعارات النقط وتحسن المردودية التربوية'),
                  _buildArchiveCategoryTile(context, 'ملف القن السري (مسار)',
                      'بيانات ولوج الولي والتلميذ لمنظومة مسار'),
                  _buildArchiveCategoryTile(context, 'رسالة حرة',
                      'الرسائل الحرة والإشعارات العامة والمستوردة من SMS وواتساب'),
                  const Divider(color: Color(0xFF4B5563)),
                  _buildArchiveCategoryTile(context, 'الملف الإحصائي الشامل',
                      'ملخص إحصائي كامل لجميع الإشعارات والرسائل الحرة'),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      showLegacyMessagesImportDialog(
                        this.context,
                        schoolCode: _schoolCode,
                        adminPhone: _adminPhone,
                        defaultAuthor: _currentAdminName,
                        currentStudentLogs: _studentLogs,
                        defaultMode: 'auto',
                        onImportCompleted: () {
                          if (mounted) {
                            setState(() => _sortStudentsByAbsenceAndReports(
                                _searchResults));
                          }
                        },
                      );
                    },
                    icon: const Icon(Icons.history_edu,
                        color: Colors.black, size: 18),
                    label: const Text(
                      '📥 استيراد رسائل SMS وواتساب القديمة (أولياء وأساتذة)',
                      style: TextStyle(
                          color: Colors.black,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFDE047),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق',
                    style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArchiveCategoryTile(
      BuildContext context, String categoryTitle, String subtitle) {
    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(categoryTitle,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13)),
        subtitle: Text(subtitle,
            style: const TextStyle(color: Colors.grey, fontSize: 11)),
        trailing: const Icon(Icons.arrow_forward_ios,
            size: 14, color: Color(0xFF38BDF8)),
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

            bool matchesCategory(String itemCatRaw, String targetCatRaw) {
              final itemCat = itemCatRaw
                  .replaceAll(' ', '')
                  .replaceAll('أ', 'ا')
                  .replaceAll('إ', 'ا');
              final targetCat = targetCatRaw
                  .replaceAll(' ', '')
                  .replaceAll('أ', 'ا')
                  .replaceAll('إ', 'ا');
              if (targetCat.contains('الشامل')) return true;
              if (itemCat == targetCat) return true;
              if (targetCat.contains('الصحية') && itemCat.contains('الصحية'))
                return true;
              if (targetCat.contains('الغياب') && itemCat.contains('الغياب'))
                return true;
              if (targetCat.contains('المواظبة') &&
                  itemCat.contains('المواظبة')) return true;
              if (targetCat.contains('الالتزامات') &&
                  itemCat.contains('الالتزامات')) return true;
              if (targetCat.contains('التسجيل') && itemCat.contains('التسجيل'))
                return true;
              if (targetCat.contains('رسالةحرة') &&
                  (itemCat.contains('اشعاراتعامة') ||
                      itemCat.contains('حرة'))) {
                return true;
              }
              if (targetCat.contains('المردودية') &&
                  itemCat.contains('المردودية')) return true;
              if (targetCat.contains('القنالسري') &&
                  itemCat.contains('القنالسري')) return true;
              return false;
            }

            _studentLogs.forEach((code, log) {
              var student = _allStudentsData.firstWhere(
                (s) => s['code'] == code,
                orElse: () => {'name': code, 'class': 'غير محدد'},
              );
              List<dynamic> history = List<dynamic>.from(log['history'] ?? []);

              if (history.isNotEmpty) {
                for (int hIdx = 0; hIdx < history.length; hIdx++) {
                  final rawItem = history[hIdx];
                  if (rawItem is! Map) continue;
                  final Map<String, dynamic> item =
                      Map<String, dynamic>.from(rawItem);
                  final dtVal = (item['date'] ?? '').toString().trim();
                  if (dtVal == 'سجل مسترجع') continue;
                  _ensureHistoryItemFields(
                      item, code, hIdx, Map<String, dynamic>.from(log as Map));
                  history[hIdx] = item;
                  log['history'] = history;

                  if (matchesCategory(
                      (item['category'] ?? '').toString(), categoryTitle)) {
                    final displayDate =
                        (item['sent_at'] ?? '').toString().trim().isNotEmpty
                            ? item['sent_at'].toString()
                            : dtVal;
                    allItems.add({
                      'code': code,
                      'notification_id': item['notification_id'],
                      'name': student['name'],
                      'class': student['class'],
                      'log': log,
                      'date': displayDate.isEmpty ? 'غير مؤرخ' : displayDate,
                      'category': item['category'],
                      'violation': item['violation'],
                      'author': (item['author'] != null &&
                              item['author'].toString().trim().isNotEmpty)
                          ? item['author']
                          : ((log['first_author'] != null &&
                                  log['first_author']
                                      .toString()
                                      .trim()
                                      .isNotEmpty)
                              ? log['first_author']
                              : _currentAdminName),
                      'responded': item['responded'] ?? 'لا',
                      'attended': item['attended'] ?? 'لا',
                      'resolved': item['resolved'] ?? 'لا',
                      'is_history': true,
                      'history_item': item,
                    });
                  }
                }
              } else if (log['communication_type'] != 'لم يتم التواصل' ||
                  (log['calls_count'] ?? 0) > 0 ||
                  (log['notifications_count'] ?? 0) > 0) {
                if (matchesCategory((log['archive_category'] ?? '').toString(),
                    categoryTitle)) {
                  String fallbackDetail =
                      (log['last_violation'] ?? '').toString();
                  if (fallbackDetail.isEmpty ||
                      fallbackDetail == 'لم يتم تسجيل مخالفة بعد') {
                    fallbackDetail = (log['calls_count'] ?? 0) > 0
                        ? 'اتصال هاتفي إداري بولي الأمر 📞'
                        : 'إشعار إداري مرسل لولي الأمر';
                  }
                  String fallbackAuthor =
                      (log['author'] ?? '').toString().trim();
                  if (fallbackAuthor.isEmpty)
                    fallbackAuthor = _currentAdminName;
                  final realDate =
                      (log['last_sent_date'] ?? '').toString().trim();

                  allItems.add({
                    'code': code,
                    'notification_id': _generateNotificationId(code),
                    'name': student['name'],
                    'class': student['class'],
                    'log': log,
                    'date': realDate.isNotEmpty ? realDate : 'غير مؤرخ',
                    'category': log['archive_category'] ?? categoryTitle,
                    'violation': fallbackDetail,
                    'author': fallbackAuthor,
                    'responded': log['responded'] ?? 'لا',
                    'attended': log['attended'] ?? 'لا',
                    'resolved': log['resolved'] ?? 'لا',
                    'is_history': false,
                  });
                }
              }
            });

            // ترتيب الإشعارات حسب المستوى والقسم أولاً ثم اسم التلميذ
            allItems.sort((a, b) {
              int cmpClass =
                  (a['class'] as String).compareTo(b['class'] as String);
              if (cmpClass != 0) return cmpClass;
              return (a['name'] as String).compareTo(b['name'] as String);
            });

            // تصفية البحث الذكي
            String searchQuery =
                tableSearchController.text.trim().toLowerCase();
            List<dynamic> items = allItems.where((item) {
              if (searchQuery.isEmpty) return true;
              String name = (item['name'] ?? '').toString().toLowerCase();
              String code = (item['code'] ?? '').toString().toLowerCase();
              String cls = (item['class'] ?? '').toString().toLowerCase();
              String violation =
                  (item['violation'] ?? '').toString().toLowerCase();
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
                      child: Text('📊 $categoryTitle',
                          style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 16,
                              fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis),
                    ),
                    InkWell(
                      onTap: items.isEmpty
                          ? null
                          : () => _exportToPDF(categoryTitle, items),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: items.isEmpty
                              ? Colors.grey
                              : const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.picture_as_pdf,
                            size: 20, color: Colors.white),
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
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText:
                                '🔍 بحث ذكي (باسم التلميذ، القسم، تفاصيل الإشعار، صاحب الإشعار)...',
                            hintStyle: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            isDense: true,
                            prefixIcon: const Icon(Icons.search,
                                color: Color(0xFF38BDF8), size: 18),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide.none),
                          ),
                          onChanged: (val) {
                            setStateDialog(() {});
                          },
                        ),
                      ),
                      Expanded(
                        child: items.isEmpty
                            ? const Center(
                                child: Text(
                                    'لا توجد سجلات مطابقة في هذا الملف حالياً.',
                                    style: TextStyle(
                                        color: Colors.grey, fontSize: 14)))
                            : Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: const Color(0xFF374151)),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Scrollbar(
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.vertical,
                                      child: DataTable(
                                        headingRowColor:
                                            WidgetStateProperty.all(
                                                const Color(0xFF1F2937)),
                                        dataRowColor: WidgetStateProperty
                                            .resolveWith<Color?>(
                                                (Set<WidgetState> states) {
                                          if (states
                                              .contains(WidgetState.selected))
                                            return const Color(0xFF374151);
                                          return const Color(0xFF111827);
                                        }),
                                        border: TableBorder.all(
                                            color: const Color(0xFF374151),
                                            width: 1),
                                        columnSpacing: 15,
                                        columns: const [
                                          DataColumn(
                                              label: Text('اسم التلميذ',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('المستوى/القسم',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('نوع الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تفاصيل الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تاريخ الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('صاحب الإشعار',
                                                  style: TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تم رد',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('حضور ولي الأمر',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تمت تسوية الملف',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('مجموع الإشعارات',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                        ],
                                        rows: items.map((e) {
                                          var log = e['log'];
                                          return DataRow(cells: [
                                            DataCell(Text(e['name'],
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold))),
                                            DataCell(Text(e['class'],
                                                style: const TextStyle(
                                                    color: Color(0xFF38BDF8),
                                                    fontSize: 12))),
                                            DataCell(Text(e['category'],
                                                style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 11))),
                                            DataCell(
                                              InkWell(
                                                onTap: () {
                                                  showDialog(
                                                    context: context,
                                                    builder: (ctx) =>
                                                        Directionality(
                                                      textDirection:
                                                          TextDirection.rtl,
                                                      child: AlertDialog(
                                                        backgroundColor:
                                                            const Color(
                                                                0xFF1F2937),
                                                        title: const Text(
                                                            '📋 تفاصيل الإشعار المرسل',
                                                            style: TextStyle(
                                                                color: Color(
                                                                    0xFFFDE047),
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold)),
                                                        content:
                                                            SingleChildScrollView(
                                                          child: Text(
                                                            e['violation'],
                                                            style: const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 13,
                                                                height: 1.5),
                                                          ),
                                                        ),
                                                        actions: [
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    ctx),
                                                            child: const Text(
                                                                'إغلاق',
                                                                style: TextStyle(
                                                                    color: Color(
                                                                        0xFF38BDF8))),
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
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    maxLines: 4,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            DataCell(
                                              InkWell(
                                                onTap: () async {
                                                  DateTime? picked =
                                                      await showDatePicker(
                                                    context: context,
                                                    initialDate:
                                                        DateTime.tryParse(
                                                                e['date']
                                                                    .toString()
                                                                    .replaceAll(
                                                                        'سابق',
                                                                        '')) ??
                                                            DateTime.now(),
                                                    firstDate: DateTime(2020),
                                                    lastDate: DateTime(2030),
                                                    builder: (context, child) {
                                                      return Theme(
                                                        data: Theme.of(context)
                                                            .copyWith(
                                                          colorScheme:
                                                              const ColorScheme
                                                                  .dark(
                                                            primary: Color(
                                                                0xFFFDE047),
                                                            onPrimary:
                                                                Colors.black,
                                                            surface: Color(
                                                                0xFF1F2937),
                                                            onSurface:
                                                                Colors.white,
                                                          ),
                                                        ),
                                                        child: child!,
                                                      );
                                                    },
                                                  );

                                                  if (picked != null) {
                                                    if (!context.mounted)
                                                      return;
                                                    String newDate =
                                                        DateFormat('yyyy-MM-dd')
                                                            .format(picked);
                                                    setStateDialog(() {
                                                      if (e['is_history'] ==
                                                          true) {
                                                        e['history_item']
                                                            ['date'] = newDate;
                                                      } else {
                                                        e['log']['history'] = [
                                                          {
                                                            'date': newDate,
                                                            'category':
                                                                e['category'],
                                                            'violation':
                                                                e['violation'],
                                                            'author':
                                                                e['author']
                                                          }
                                                        ];
                                                        e['is_history'] = true;
                                                        e['history_item'] =
                                                            e['log']['history']
                                                                [0];
                                                      }
                                                      e['date'] = newDate;
                                                    });
                                                    _syncDataToCloudAndMemory();
                                                  }
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF374151),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                    border: Border.all(
                                                        color: const Color(
                                                            0xFF4B5563)),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(e['date'],
                                                          style: const TextStyle(
                                                              color: Color(
                                                                  0xFFFDE047),
                                                              fontSize: 11)),
                                                      const SizedBox(width: 4),
                                                      const Icon(
                                                          Icons.edit_calendar,
                                                          size: 12,
                                                          color: Colors.grey),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            DataCell(SizedBox(
                                              width: 140,
                                              child: RawAutocomplete<String>(
                                                initialValue: TextEditingValue(
                                                    text: e['author'] ?? ''),
                                                optionsBuilder:
                                                    (TextEditingValue
                                                        textEditingValue) {
                                                  if (textEditingValue
                                                      .text.isEmpty) {
                                                    return const Iterable<
                                                        String>.empty();
                                                  }
                                                  List<String> teachers = globalProfsRows
                                                      .map((p) => (p[
                                                                  'اسم الاستاذ'] ??
                                                              p[
                                                                  'اسم الأستاذ'] ??
                                                              p['name'] ??
                                                              '')
                                                          .toString())
                                                      .where((n) => n
                                                          .toLowerCase()
                                                          .contains(
                                                              textEditingValue
                                                                  .text
                                                                  .toLowerCase()))
                                                      .toList();
                                                  return teachers;
                                                },
                                                onSelected: (String selection) {
                                                  if (e['is_history'] == true) {
                                                    e['history_item']
                                                        ['author'] = selection;
                                                  } else {
                                                    e['log']['author'] =
                                                        selection;
                                                  }
                                                  _syncDataToCloudAndMemory();
                                                },
                                                fieldViewBuilder: (context,
                                                    controller,
                                                    focusNode,
                                                    onEditingComplete) {
                                                  return TextField(
                                                    controller: controller,
                                                    focusNode: focusNode,
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11),
                                                    decoration:
                                                        const InputDecoration(
                                                      hintText:
                                                          'اسم الأستاذ/المكلف...',
                                                      hintStyle: TextStyle(
                                                          color: Colors.grey,
                                                          fontSize: 10),
                                                      border: InputBorder.none,
                                                      isDense: true,
                                                    ),
                                                    onChanged: (val) {
                                                      if (e['is_history'] ==
                                                          true) {
                                                        e['history_item']
                                                            ['author'] = val;
                                                      } else {
                                                        e['log']['author'] =
                                                            val;
                                                      }
                                                      _syncDataToCloudAndMemory();
                                                    },
                                                  );
                                                },
                                                optionsViewBuilder: (context,
                                                    onSelected, options) {
                                                  return Align(
                                                    alignment:
                                                        Alignment.topRight,
                                                    child: Material(
                                                      color: const Color(
                                                          0xFF1F2937),
                                                      elevation: 4.0,
                                                      child: SizedBox(
                                                        width: 180,
                                                        height: 120,
                                                        child: ListView.builder(
                                                          padding:
                                                              EdgeInsets.zero,
                                                          itemCount:
                                                              options.length,
                                                          itemBuilder:
                                                              (BuildContext
                                                                      context,
                                                                  int index) {
                                                            final option =
                                                                options
                                                                    .elementAt(
                                                                        index);
                                                            return ListTile(
                                                              dense: true,
                                                              title: Text(
                                                                  option,
                                                                  style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontSize:
                                                                          11)),
                                                              onTap: () =>
                                                                  onSelected(
                                                                      option),
                                                            );
                                                          },
                                                        ),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            )),
                                            DataCell(_buildTableDropdown(
                                                (e['responded'] ?? 'لا')
                                                    .toString(), (val) {
                                              final v = val ?? 'لا';
                                              setStateDialog(() {
                                                e['responded'] = v;
                                                if (e['is_history'] == true &&
                                                    e['history_item'] is Map) {
                                                  e['history_item']
                                                      ['responded'] = v;
                                                  _recalcLogSummaryFromHistory(
                                                      Map<String, dynamic>.from(
                                                          log as Map));
                                                  log['responded'] = v;
                                                } else {
                                                  log['responded'] = v;
                                                }
                                              });
                                              if (mounted) setState(() {});
                                              unawaited(
                                                  _syncDataToCloudAndMemory(
                                                      targetStudentCode:
                                                          e['code']
                                                              .toString()));
                                            })),
                                            DataCell(_buildTableDropdown(
                                                (e['attended'] ?? 'لا')
                                                    .toString(), (val) {
                                              final v = val ?? 'لا';
                                              setStateDialog(() {
                                                e['attended'] = v;
                                                if (e['is_history'] == true &&
                                                    e['history_item'] is Map) {
                                                  e['history_item']
                                                      ['attended'] = v;
                                                  _recalcLogSummaryFromHistory(
                                                      Map<String, dynamic>.from(
                                                          log as Map));
                                                  log['attended'] = v;
                                                } else {
                                                  log['attended'] = v;
                                                }
                                              });
                                              if (mounted) setState(() {});
                                              unawaited(
                                                  _syncDataToCloudAndMemory(
                                                      targetStudentCode:
                                                          e['code']
                                                              .toString()));
                                            })),
                                            DataCell(_buildTableDropdown(
                                                (e['resolved'] ?? 'لا')
                                                    .toString(), (val) {
                                              final v = val ?? 'لا';
                                              setStateDialog(() {
                                                e['resolved'] = v;
                                                if (e['is_history'] == true &&
                                                    e['history_item'] is Map) {
                                                  e['history_item']
                                                      ['resolved'] = v;
                                                  _recalcLogSummaryFromHistory(
                                                      Map<String, dynamic>.from(
                                                          log as Map));
                                                  log['resolved'] = v;
                                                } else {
                                                  log['resolved'] = v;
                                                }
                                              });
                                              if (mounted) setState(() {});
                                              unawaited(
                                                  _syncDataToCloudAndMemory(
                                                      targetStudentCode:
                                                          e['code']
                                                              .toString()));
                                            })),
                                            DataCell(Center(
                                                child: Text(
                                                    '${log['history']?.length ?? log['violation_count'] ?? 1}',
                                                    style: const TextStyle(
                                                        color:
                                                            Color(0xFF34D399),
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 13)))),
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
                    child: const Text('إغلاق',
                        style:
                            TextStyle(color: Color(0xFF38BDF8), fontSize: 14)),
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
        initialValue:
            currentValue, // 🟢 تم التغيير هنا من value إلى initialValue
        dropdownColor: const Color(0xFF1F2937),
        style: TextStyle(
            color: currentValue == 'نعم'
                ? const Color(0xFF34D399)
                : const Color(0xFFF87171),
            fontSize: 12,
            fontWeight: FontWeight.bold),
        decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero),
        items: ['نعم', 'لا']
            .map((val) => DropdownMenuItem(value: val, child: Text(val)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _exportToPDF(String title, List<dynamic> items) async {
    final pdf = pw.Document();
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
                  pw.Text(cleanPdfText(_schoolName),
                      style: pw.TextStyle(
                          fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text('سجل الأرشيف الإداري: $title',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now()),
                      style: const pw.TextStyle(
                          fontSize: 9, color: PdfColors.grey700)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              tableWidth: pw.TableWidth.max,
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.blueGrey100),
              headerStyle:
                  pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
              cellStyle: const pw.TextStyle(fontSize: 7),
              cellAlignment: pw.Alignment.centerRight,
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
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
                  cleanPdfText(
                      (e['resolved'] ?? log['resolved'] ?? 'لا').toString()),
                  cleanPdfText(
                      (e['attended'] ?? log['attended'] ?? 'لا').toString()),
                  cleanPdfText(
                      (e['responded'] ?? log['responded'] ?? 'لا').toString()),
                  cleanPdfText(
                      e['author'] != null && e['author'].toString().isNotEmpty
                          ? e['author']
                          : 'الإدارة'),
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

  // 1. نافذة المردودية التربوية (تقييم المواكبة)
  void _showPerformanceDialog(BuildContext context, String phoneNumber,
      String studentName, String studentCode) {
    String selectedOption = 'تحسن الغياب';
    List<String> options = [
      'تحسن الغياب',
      'تحسن المواظبة والسلوك',
      'تحسن المردودية الدراسية'
    ];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, setDialogState) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('📈 تقارير التتبع والمردودية',
                style: TextStyle(color: Color(0xFF34D399), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('اختر نوع التحسن الملحوظ بفضل مواكبة ولي الأمر:',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
                const SizedBox(height: 10),
                DropdownButton<String>(
                  value: selectedOption,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: options
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (val) =>
                      setDialogState(() => selectedOption = val!),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final stMap = _allStudentsData.firstWhere(
                      (s) => s['code'] == studentCode,
                      orElse: () => {});
                  final isFem = _isStudentFemale(stMap is Map ? stMap : {});
                  final stLbl = isFem ? 'بالتلميذة' : 'بالتلميذ';
                  String msg =
                      'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في ($selectedOption) الخاص $stLbl: $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.';
                  _sendSmsMessage(phoneNumber, msg,
                      studentCode: studentCode,
                      category: 'تقارير التتبع والمردودية');
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final stMap = _allStudentsData.firstWhere(
                      (s) => s['code'] == studentCode,
                      orElse: () => {});
                  final isFem = _isStudentFemale(stMap is Map ? stMap : {});
                  final stLbl = isFem ? 'بالتلميذة' : 'بالتلميذ';
                  String msg =
                      'السلام عليكم، نشكركم على حسن تعاونكم ومواكبتكم المستمرة. لقد لاحظنا تحسناً ملحوظاً في ($selectedOption) الخاص $stLbl: $studentName. نرجو الاستمرارية على هذا النهج لضمان مسار دراسي ناجح.';
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode,
                      'تقارير التتبع والمردودية');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label:
                    const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }

  void _showHealthEmergencyDialog(BuildContext context, String phoneNumber,
      String studentName, String studentCode) {
    TextEditingController dateController = TextEditingController(
        text: DateFormat('yyyy/MM/dd').format(DateTime.now()));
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
            title: const Text('🏥 تفاصيل الحالة الطارئة',
                style: TextStyle(color: Color(0xFFEF4444), fontSize: 15)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: dateController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                          labelText: 'تاريخ الحادثة (اليوم)',
                          labelStyle: TextStyle(color: Colors.grey))),
                  const SizedBox(height: 8),
                  // 🟢 إضافة خاصية اختيار الوقت بسهولة
                  TextField(
                    controller: timeController,
                    readOnly: true, // يمنع الكتابة اليدوية
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'وقت الخروج (اضغط للاختيار)',
                      labelStyle: TextStyle(color: Colors.grey),
                      suffixIcon:
                          Icon(Icons.access_time, color: Color(0xFF38BDF8)),
                    ),
                    onTap: () async {
                      TimeOfDay? pickedTime = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.now(),
                      );
                      if (pickedTime != null && context.mounted) {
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
                      decoration: const InputDecoration(
                          labelText: 'اسم وصفة المرافق (اختياري)',
                          labelStyle: TextStyle(color: Colors.grey))),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    title: const Text('هل تم استدعاء سيارة الإسعاف؟',
                        style: TextStyle(color: Colors.white, fontSize: 11)),
                    value: ambulanceCalled,
                    activeColor: Colors.red,
                    onChanged: (val) =>
                        setDialogState(() => ambulanceCalled = val!),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.grey))),
              // 🟢 إضافة زر SMS
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String dateTxt = dateController.text.trim();
                  String timeTxt = timeController.text.isNotEmpty
                      ? 'على الساعة ${timeController.text}'
                      : '';

                  String ambTxt = ambulanceCalled
                      ? 'نعلمكم أنه تم استدعاء سيارة الإسعاف لضمان التدخل الطبي السريع.'
                      : '';

                  final stMap = _allStudentsData.firstWhere(
                      (s) => s['code'] == studentCode,
                      orElse: () => {});
                  final isFem = _isStudentFemale(stMap is Map ? stMap : {});
                  final childLbl =
                      isFem ? 'لابنتكم التلميذة' : 'لابنكم التلميذ';
                  final leftVerb = isFem ? 'غادرت' : 'غادر';
                  String escortPersonal = escortController.text.isNotEmpty
                      ? 'وقد $leftVerb المؤسسة برفقة: (${escortController.text})'
                      : 'نرجو منكم الحضور الفوري للمؤسسة';
                  String msg =
                      'السلام عليكم، نخبركم بوقوع حالة صحية طارئة $childLbl: $studentName، يوم $dateTxt $timeTxt. $escortPersonal. $ambTxt';
                  _sendSmsMessage(phoneNumber, msg,
                      studentCode: studentCode,
                      category: 'ملف الحالات الصحية والطارئة');
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String dateTxt = dateController.text.trim();
                  String timeTxt = timeController.text.isNotEmpty
                      ? 'على الساعة ${timeController.text}'
                      : '';
                  String ambTxt = ambulanceCalled
                      ? 'نعلمكم أنه تم استدعاء سيارة الإسعاف لضمان التدخل الطبي السريع.'
                      : '';
                  final stMap = _allStudentsData.firstWhere(
                      (s) => s['code'] == studentCode,
                      orElse: () => {});
                  final isFem = _isStudentFemale(stMap is Map ? stMap : {});
                  final childLbl =
                      isFem ? 'لابنتكم التلميذة' : 'لابنكم التلميذ';
                  final leftVerb = isFem ? 'غادرت' : 'غادر';
                  String escortPersonal = escortController.text.isNotEmpty
                      ? 'وقد $leftVerb المؤسسة برفقة: (${escortController.text})'
                      : 'نرجو منكم الحضور الفوري للمؤسسة';
                  String msg =
                      'السلام عليكم، نخبركم بوقوع حالة صحية طارئة $childLbl: $studentName، يوم $dateTxt $timeTxt. $escortPersonal. $ambTxt';
                  _sendWhatsAppMessage(phoneNumber, msg, studentCode,
                      'ملف الحالات الصحية والطارئة');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label:
                    const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }

  // 3. نافذة مخالفة الهندام
  void _showUniformViolationDialog(BuildContext context, String phoneNumber,
      String studentName, String studentCode, bool isFemale) {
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
            title: const Text('🧢 تحديد مخالفة الهندام',
                style: TextStyle(color: Color(0xFF38BDF8), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: options
                  .map((opt) => InkWell(
                        onTap: () =>
                            setDialogState(() => selectedUniform = opt),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 8.0, horizontal: 4.0),
                          child: Row(
                            children: [
                              Icon(
                                selectedUniform == opt
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                color: const Color(0xFF38BDF8),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: Text(opt,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11))),
                            ],
                          ),
                        ),
                      ))
                  .toList(),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.grey))),
              // 🟢 زر SMS
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String him = isFemale ? 'ها' : 'ه';
                  String stLbl = isFemale ? 'التلميذة' : 'التلميذ';
                  String msg =
                      'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام $stLbl: $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة (المخالفة: $selectedUniform). نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.';
                  _sendSmsMessage(phoneNumber, msg,
                      studentCode: studentCode,
                      category: 'ملف المواظبة والسلوك');
                },
                icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  String him = isFemale ? 'ها' : 'ه';
                  String stLbl = isFemale ? 'التلميذة' : 'التلميذ';
                  String msg =
                      'السلام عليكم، نلفت انتباهكم الكريم إلى عدم التزام $stLbl: $studentName بقواعد الهندام المدرسي والمظهر اللائق داخل المؤسسة (المخالفة: $selectedUniform). نرجو منكم الحضور أو التواصل معنا لتدارك الأمر لكي لا يتم حرمان$him من ولوج الفصل.';
                  _sendWhatsAppMessage(
                      phoneNumber, msg, studentCode, 'ملف المواظبة والسلوك');
                },
                icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                label:
                    const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        );
      }),
    );
  }

  void _showWhatsAppTemplates(BuildContext context, String phoneNumber,
      String studentName, String studentCode) {
    if (phoneNumber == 'غير متوفر') return;

    // 🟢 الكود الجديد للتحكم بالرسالة الحرة:
    final TextEditingController freeMsgController = TextEditingController();

    var student = _allStudentsData.firstWhere((s) => s['code'] == studentCode,
        orElse: () => {});
    bool isFemale = _isStudentFemale(student is Map ? student : {});
    String passTuteur = student['massar_pass_tuteur']?.toString() ?? 'XXXXX';
    String passEleve = student['massar_pass_eleve']?.toString() ?? 'XXXXX';

    String son = isFemale ? 'ابنتكم' : 'ابنكم';
    String stLabel = isFemale ? 'التلميذة' : 'التلميذ';
    String forStLabel = isFemale ? 'للتلميذة' : 'للتلميذ';
    String him = isFemale ? 'ها' : 'ه';
    String caught = isFemale ? 'متلبسة' : 'متلبساً';
    String absent = isFemale ? 'تتخلف' : 'يتخلف';
    String didnt = isFemale ? 'لم تقم' : 'لم يقم';
    String doesNotWrite = isFemale ? 'لا تقوم' : 'لا يقوم';
    String notJoined = isFemale ? 'لم تلتحق' : 'لم يلتحق';
    String resortVerb = isFemale ? 'وتلجأ' : 'ويلجأ';

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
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
                      IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: () => Navigator.pop(context)),
                      const Text('اختر صيغة الاشعار ...',
                          style: TextStyle(
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold,
                              fontSize: 14)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Text(
                      '✍️ رسالة حرة مخصصة لولي الأمر:',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 13,
                          fontWeight: FontWeight.bold),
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
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب رسالتك الحرة هنا...',
                            hintStyle: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6)),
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
                                String fullFormattedMessage =
                                    "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendSmsMessage(
                                    phoneNumber, fullFormattedMessage,
                                    studentCode: studentCode,
                                    category: 'إشعارات عامة');
                              },
                              icon: const Icon(Icons.sms,
                                  size: 12, color: Colors.white),
                              label: const Text('SMS',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage =
                                    "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendWhatsAppMessage(
                                    phoneNumber,
                                    fullFormattedMessage,
                                    studentCode,
                                    'إشعارات عامة');
                              },
                              icon: const Icon(Icons.chat,
                                  size: 12, color: Colors.white),
                              label: const Text('واتساب',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🔴 1. ملف المواظبة والسلوك:',
                          style: TextStyle(
                              color: Color(0xFFF87171),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف المواظبة والسلوك',
                      '📱 حيازة الهاتف النقال',
                      'السلام عليكم، نلفت انتباهكم الكريم إلى أن $son $stLabel: $studentName تم ضبط$him $caught بحيازة واستخدام الهاتف النقال داخل المؤسسة. الهاتف محجوز لدى الإدارة، ونطلب منكم الحضور الشخصي لمعالجة الأمر.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف المواظبة والسلوك',
                      '🔇 التشويش وإثارة الفوضى',
                      'السلام عليكم، نلفت انتباهكم إلى قيام $son $stLabel: $studentName بالتشويش وإثارة الفوضى المتعمدة. نطلب منكم الحضور للمؤسسة لاتخاذ الإجراءات التأديبية.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف المواظبة والسلوك',
                      '⏰ التماطل والاختباء',
                      'السلام عليكم، نخبركم بأن $son $stLabel: $studentName $absent بصفة متكررة عن الدخول للقسم $resortVerb للتماطل والاختباء. نرجو حضوركم لمعالجة الوضع.'),
                  ListTile(
                    title: const Text('🧢 مخالفة الهندام (تحديد نوع المخالفة)',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'انقر لاختيار نوع المخالفة وإرسال الإشعار',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing:
                        const Icon(Icons.checkroom, color: Color(0xFF38BDF8)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    onTap: () {
                      Navigator.pop(context);
                      _showUniformViolationDialog(context, phoneNumber,
                          studentName, studentCode, isFemale);
                    },
                  ),
                  const SizedBox(height: 4),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف المواظبة والسلوك',
                      '📚 الأدوات والواجبات',
                      'السلام عليكم، نلفت انتباهكم إلى أن $son $stLabel: $studentName $didnt بإحضار الأدوات الدراسية أو إنجاز الواجبات. نطلب منكم الحضور للتواصل معنا.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف المواظبة والسلوك',
                      '✍️ عدم كتابة الدروس',
                      'السلام عليكم، نود إخباركم بأن $son $stLabel: $studentName $doesNotWrite بكتابة الدروس. نطلب منكم الحضور للمؤسسة لمناقشة الأمر.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🟡 2. ملف الغياب والتأخر المتكرر:',
                          style: TextStyle(
                              color: Color(0xFFFBBF24),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الغياب والتأخر المتكرر',
                      '⚠️ إشعار بالتأخر المتكرر',
                      'السلام عليكم، نلفت انتباهكم الكريم بخصوص التأخر المتكرر $forStLabel: $studentName. نرجو منكم تتبع المواظبة.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الغياب والتأخر المتكرر',
                      '📝 إشعار بالغياب اليومي',
                      'السلام عليكم، نخبركم بتسجيل غياب $son $stLabel: $studentName عن الحصص الدراسية لهذا اليوم. نرجو منكم تبرير الغياب.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('📄 3. ملف الالتزامات والإشعارات:',
                          style: TextStyle(
                              color: Color(0xFF60A5FA),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الالتزامات والإشعارات',
                      '🤝 التزام بحسن السلوك',
                      'السلام عليكم، نظراً للتجاوزات السلوكية $forStLabel: $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بحسن السلوك.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الالتزامات والإشعارات',
                      '⏰ التزام بالمواظبة',
                      'السلام عليكم، نظراً لتكرار غياب وتأخر $son $stLabel: $studentName، المرجو حضور ولي الأمر لتوقيع إلتزام بالمواظبة.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الالتزامات والإشعارات',
                      '🚨 إشعار بعدم الالتحاق',
                      'السلام عليكم، نخبركم بأن $son $stLabel: $studentName $notJoined بالدراسة بعد. نرجو منكم الحضور للوقوف على الأسباب.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الالتزامات والإشعارات',
                      '⚠️ إشعار بالانقطاع',
                      'السلام عليكم، نظراً لتخلف وانقطاع $son $stLabel: $studentName، نبلغكم بتسجيل حالة انقطاع مؤقت. يرجى الحضور لتسوية الوضعية.'),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الالتزامات والإشعارات',
                      '❌ إشعار بالتشطيب',
                      'السلام عليكم، نظراً للغياب المتكرر واستنفاد المساطر، تم إصدار إشعار بالتشطيب من اللوائح المدرسية $forStLabel: $studentName.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🟢 4. ملف الحالات الصحية والطارئة:',
                          style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏥 استفسار حالة مرضية / صحية',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'انقر لتوثيق التفاصيل (وقت، مرافق، إسعاف)',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.local_hospital,
                        color: Color(0xFF34D399)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    onTap: () {
                      Navigator.pop(context);
                      _showHealthEmergencyDialog(
                          context, phoneNumber, studentName, studentCode);
                    },
                  ),
                  const SizedBox(height: 4),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف الحالات الصحية والطارئة',
                      '📋 تحديث الملف الصحي',
                      'السلام عليكم. في إطار حرص المؤسسة على أبنائكم، نرجو من أولياء أمور التلاميذ الذين يعانون من حالة صحية (إعاقة، مرض مزمن...) التواصل مع الإدارة لإيداع الوثائق الطبية لتحيين ملفاتهم.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🔵 5. ملف التسجيل وأداء الواجبات:',
                          style: TextStyle(
                              color: Color(0xFFC084FC),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف التسجيل وأداء الواجبات',
                      '📋 تذكير بوثائق التسجيل والخلاص',
                      'السلام عليكم، المرجو التأكد من استكمال ملف وثائق التسجيل والتأمين $forStLabel: $studentName في أقرب الآجال.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🔑 6. ملف القن السري (مسار):',
                          style: TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف القن السري (مسار)',
                      '🔒 بيانات ولوج الولي',
                      '''السلام عليكم، ولي أمر $stLabel: $studentName.
إليك معلومات الولوج الخاصة بك لتتبع مسار $son:

🔗 الرابط: https://moutamadris.men.gov.ma/waliye/Account

👤 اسم المستخدم:
$studentCode@taalim.ma

🔑 القن السري:
$passTuteur

المرجو الاحتفاظ بهذه البيانات سرا وعدم مشاركتها.'''),
                  _buildWhatsAppOption(
                      context,
                      phoneNumber,
                      studentName,
                      studentCode,
                      'ملف القن السري (مسار)',
                      '🔒 بيانات ولوج التلميذ',
                      '''السلام عليكم، ولي أمر $stLabel: $studentName.
إليك معلومات الولوج الخاصة ب$stLabel:

🔗 الرابط: https://moutamadris.men.gov.ma/moutamadris/Account

👤 اسم المستخدم:
$studentCode@taalim.ma

🔑 القن السري:
$passEleve

المرجو الاحتفاظ بهذه البيانات سرا.'''),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('🌟 7. تقارير المواكبة والمردودية:',
                          style: TextStyle(
                              color: Color(0xFFF472B6),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('📈 إرسال تقرير تحسن الأداء',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'انقر لاختيار نوع التحسن وإرسال رسالة شكر للولي',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing:
                        const Icon(Icons.trending_up, color: Color(0xFFF472B6)),
                    tileColor: const Color(0xFF374151),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    onTap: () {
                      Navigator.pop(context);
                      _showPerformanceDialog(
                          context, phoneNumber, studentName, studentCode);
                    },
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

  Widget _buildWhatsAppOption(
      BuildContext context,
      String phoneNumber,
      String studentName,
      String studentCode,
      String category,
      String title,
      String messageContent) {
    String fullFormattedMessage =
        "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(messageContent,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendSmsMessage(phoneNumber, fullFormattedMessage,
                        studentCode: studentCode, category: category);
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS',
                      style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendWhatsAppMessage(phoneNumber, fullFormattedMessage,
                        studentCode, category);
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب',
                      style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
    var student = _allStudentsData.firstWhere((s) => s['code'] == studentCode,
        orElse: () => <String, dynamic>{});
    if (student.isEmpty) return;

    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم حصرياً من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    // جلب بيانات الأساتذة المطابقين مع إصلاح جلب الأرقام من globalProfsRows
    List<dynamic> classTeachersData = classTeachers.map((tName) {
      var prof = globalProfsRows.firstWhere(
          (p) =>
              (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '')
                  .toString()
                  .trim() ==
              tName,
          orElse: () => <String, dynamic>{});
      String phone = prof.isNotEmpty
          ? (prof['رقم الهاتف'] ?? prof['phone'] ?? 'غير متوفر').toString()
          : 'غير متوفر';
      String subject = prof.isNotEmpty
          ? (prof['المادة المدرسة'] ??
                  prof['المادة المدرّسة'] ??
                  prof['subject'] ??
                  'غير محدد')
              .toString()
          : 'غير محدد';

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
                  Text('📢 إخبار الأستاذ الذي أرسل التقرير',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 15,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 480,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    const Text('نوع المخالفة المؤكدة:',
                        style: TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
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
                          style: const TextStyle(
                              color: Color(0xFFF87171),
                              fontSize: 13,
                              fontWeight: FontWeight.bold),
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
                        Text(
                            'أساتذة القسم المعنيين (${filteredTeachers.length}):',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8), fontSize: 12)),
                        TextButton(
                          onPressed: () {
                            setDialogState(() {
                              List<String> validPhones = filteredTeachers
                                  .where((t) {
                                    String p = (t['phone'] ?? '').toString();
                                    return p != 'غير متوفر' &&
                                        p.isNotEmpty &&
                                        p != 'null';
                                  })
                                  .map((t) => (t['phone'] ?? '').toString())
                                  .toList();

                              if (selectedTeacherPhones.length ==
                                  validPhones.length) {
                                selectedTeacherPhones.clear();
                              } else {
                                selectedTeacherPhones = validPhones;
                              }
                            });
                          },
                          child: Text(
                            selectedTeacherPhones.length ==
                                    filteredTeachers.length
                                ? 'إلغاء تحديد الكل'
                                : 'تحديد الكل',
                            style: const TextStyle(
                                color: Color(0xFFFDE047), fontSize: 11),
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
                        prefixIcon: const Icon(Icons.search,
                            color: Color(0xFF38BDF8), size: 16),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          filteredTeachers = classTeachersData.where((t) {
                            String tName =
                                (t['name'] ?? '').toString().toLowerCase();
                            String tSubj =
                                (t['subject'] ?? '').toString().toLowerCase();
                            return tName.contains(q) || tSubj.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filteredTeachers.isEmpty
                          ? const Center(
                              child: Text('لا يوجد أساتذة متاحين مطابِقين.',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: filteredTeachers.length,
                              itemBuilder: (c, i) {
                                var t = filteredTeachers[i];
                                String tName = t['name'] ?? '';
                                String tSubj = t['subject'] ?? 'غير محدد';
                                String phone = (t['phone'] ?? '').toString();
                                bool hasPhone = phone != 'غير متوفر' &&
                                    phone.isNotEmpty &&
                                    phone != 'null';
                                bool isChecked = hasPhone &&
                                    selectedTeacherPhones.contains(phone);

                                return CheckboxListTile(
                                  title: Text(tName,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Wrap(
                                    spacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '$tSubj | ',
                                        style: TextStyle(
                                          color: hasPhone
                                              ? const Color(0xFF34D399)
                                              : Colors.red,
                                          fontSize: 10,
                                        ),
                                      ),
                                      hasPhone
                                          ? SmartPhoneText(
                                              phone: phone,
                                              copyLabel: 'هاتف الأستاذ(ة)',
                                              style: const TextStyle(
                                                color: Color(0xFF34D399),
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            )
                                          : const Text(
                                              '❌ بدون هاتف',
                                              style: TextStyle(
                                                  color: Colors.red,
                                                  fontSize: 10),
                                            ),
                                    ],
                                  ),
                                  value: isChecked,
                                  activeColor: const Color(0xFF10B981),
                                  onChanged: hasPhone
                                      ? (val) {
                                          setDialogState(() {
                                            if (val == true) {
                                              selectedTeacherPhones.add(phone);
                                            } else {
                                              selectedTeacherPhones
                                                  .remove(phone);
                                            }
                                          });
                                        }
                                      : null,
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
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          final List<String> targetPhones =
                              List<String>.from(selectedTeacherPhones);
                          Navigator.pop(ctx);
                          String msg =
                              'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation.';
                          List<String> cleanPhones = targetPhones
                              .map((p) => _cleanPhoneForCallOrSms(p))
                              .where((p) => p.isNotEmpty)
                              .toList();
                          if (cleanPhones.isNotEmpty) {
                            String sep = Platform.isIOS ? ',' : ';';
                            final Uri smsUri = Uri(
                              scheme: 'sms',
                              path: cleanPhones.join(sep),
                              queryParameters: <String, String>{'body': msg},
                            );
                            await _launchExternalFast(smsUri,
                                errorText: '❌ تعذر فتح تطبيق الرسائل للأساتذة');
                            for (var clean in cleanPhones) {
                              unawaited(_saveTeacherLogFromParentsPortal(
                                  clean,
                                  msg,
                                  'ملف تتبع الحالات الانضباطية',
                                  'SMS 📱'));
                            }
                          }
                        },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          final List<String> targetPhones =
                              List<String>.from(selectedTeacherPhones);
                          Navigator.pop(ctx);
                          String msg =
                              'الأستاذ(ة) الكريم(ة)، بخصوص التلميذ(ة) ${student['name']} (${student['class']}) تم إخبار ولي الأمر بخصوص المخالفة: $selectedViolation. المرجو المتابعة.';
                          for (var p in targetPhones) {
                            unawaited(_saveTeacherLogFromParentsPortal(p, msg,
                                'ملف تتبع الحالات الانضباطية', 'واتساب 🟢'));
                          }
                          await _startBatchTeacherWhatsAppSendingWithCustomMessage(
                              targetPhones, msg);
                        },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveTeacherLogFromParentsPortal(
      String phone, String msg, String category, String commType) async {
    String cleanTarget = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanTarget.length > 9)
      cleanTarget = cleanTarget.substring(cleanTarget.length - 9);
    if (cleanTarget.isEmpty) return;

    var allTeachers =
        generateTeachersPortalData(globalTimetableRows, globalProfsRows);
    var found = allTeachers.firstWhere((t) {
      String tp = (t['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      if (tp.length > 9) tp = tp.substring(tp.length - 9);
      return tp == cleanTarget;
    }, orElse: () => {});

    if (found.isEmpty) return;
    String tCode = found['code'];
    String currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final prefs = await SharedPreferences.getInstance();

    Map<String, dynamic> tLogs = {};
    try {
      final rawLocal = prefs
          .getString('saved_teacher_logs_${_schoolCode.trim()}_$_adminPhone');
      if (rawLocal != null && rawLocal.isNotEmpty) {
        tLogs = Map<String, dynamic>.from(jsonDecode(rawLocal));
      }
    } catch (_) {}

    try {
      var partDoc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(_schoolCode.trim())
          .collection('teacher_archive')
          .doc(tCode)
          .get();
      if (partDoc.exists && partDoc.data() != null) {
        tLogs[tCode] = Map<String, dynamic>.from(partDoc.data()!);
      }
    } catch (_) {}

    Map<String, dynamic> log = tLogs[tCode] != null
        ? Map<String, dynamic>.from(tLogs[tCode])
        : {
            'calls_count': 0,
            'notifications_count': 0,
            'responded': 'لا',
            'followed_up': 'لا',
            'history': []
          };

    log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
    log['communication_type'] = commType;
    log['last_notification'] = msg;
    log['archive_category'] = category;
    String existingFirst =
        (log['first_author'] ?? log['author'] ?? '').toString().trim();
    String firstAuthor =
        (existingFirst.isNotEmpty && existingFirst != 'الإدارة')
            ? existingFirst
            : _currentAdminName;
    log['first_author'] = firstAuthor;
    log['author'] = firstAuthor;

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    history.add({
      'date': currentDate,
      'category': category,
      'details': msg,
      'communication_type': commType,
      'author': firstAuthor,
    });
    log['history'] = history;
    tLogs[tCode] = log;

    await prefs.setString(
        'saved_teacher_logs_${_schoolCode.trim()}_$_adminPhone',
        jsonEncode(tLogs));
    await prefs.setString(
        'backup_teacher_logs_${_schoolCode.trim()}', jsonEncode(tLogs));

    await ScalableSchoolCloudService.saveSingleTeacherArchive(
      _schoolCode.trim(),
      tCode,
      log,
    );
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
            String tPhone = _normalizePhoneForSearch(
                (student['tuteur_phone'] ?? '').toString());
            String fPhone = _normalizePhoneForSearch(
                (student['father_phone'] ?? '').toString());
            String mPhone = _normalizePhoneForSearch(
                (student['mother_phone'] ?? '').toString());
            phoneMatch = (tPhone.isNotEmpty &&
                    tPhone.contains(normalizedPhoneQuery)) ||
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
      _sortStudentsByAbsenceAndReports(_searchResults);
    });
  }

  void _sortStudentsByAbsenceAndReports(List<dynamic> list) {
    list.sort((a, b) {
      final codeA = (a['code'] ?? '').toString();
      final codeB = (b['code'] ?? '').toString();
      final recA = ConductBehaviorManager.getRecord(codeA);
      final recB = ConductBehaviorManager.getRecord(codeB);

      // 1. الأولوية الأولى: أكبر عدد ساعات الغياب غير المبررة
      final double unjA = (recA['unjustified_hours'] ?? 0).toDouble();
      final double unjB = (recB['unjustified_hours'] ?? 0).toDouble();
      if (unjB != unjA) return unjB.compareTo(unjA);

      // 2. الأولوية الثانية: إشعارات التقارير التأديبية (هاتف، تشويش، شجار...)
      final int repA =
          (ConductBehaviorManager.evaluateStudent(codeA)['total_reports']
              as int);
      final int repB =
          (ConductBehaviorManager.evaluateStudent(codeB)['total_reports']
              as int);
      if (repB != repA) return repB.compareTo(repA);

      // 3. الأولوية الثالثة: التأخرات ومجموع الإشعارات
      final int tardyA = (recA['tardiness_count'] ?? 0) as int;
      final int tardyB = (recB['tardiness_count'] ?? 0) as int;
      if (tardyB != tardyA) return tardyB.compareTo(tardyA);

      final int notifA =
          (_getStudentLog(codeA)['notifications_count'] ?? 0) as int;
      final int notifB =
          (_getStudentLog(codeB)['notifications_count'] ?? 0) as int;
      return notifB.compareTo(notifA);
    });
  }

  void _toggleNoPhoneFilter() {
    setState(() {
      _showingNoPhoneOnly = !_showingNoPhoneOnly;
      if (_showingNoPhoneOnly) {
        _searchResults = _allStudentsData.where((student) {
          bool noTuteurPhone = student['tuteur_phone'] == 'غير متوفر' ||
              student['tuteur_phone'].toString().trim().isEmpty;
          bool noFatherPhone = student['father_phone'] == 'غير متوفر' ||
              student['father_phone'].toString().trim().isEmpty;
          bool noMotherPhone = student['mother_phone'] == 'غير متوفر' ||
              student['mother_phone'].toString().trim().isEmpty;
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
          decoration: BoxDecoration(
            gradient: AppThemeHelper.pageGradient(context),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              children: [
                // 1️⃣ الهيدر الرئيسي للصفحة (أولياء الأمور)
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 4))
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon:
                              const Icon(Icons.arrow_back, color: Colors.white),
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
                          tooltip: 'الرجوع للرئيسية',
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('أولياء الأمور',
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
                          onPressed: () {
                            _loadSavedDataFromCloudAndLocal();
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('🔄 تم تحديث البيانات بنجاح')));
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
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'ابحث بالاسم، القسم، مسار، أو الهاتف...',
                          labelStyle: const TextStyle(
                              color: Color(0xFFFDE047), fontSize: 12),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                          prefixIcon: const Icon(Icons.search,
                              color: Color(0xFF15803D), size: 18),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_searchController.text.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.clear,
                                      color: Colors.grey, size: 16),
                                  tooltip: 'مسح البحث',
                                  onPressed: () {
                                    _searchController.clear();
                                    _filterSearch('');
                                  },
                                ),
                              IconButton(
                                icon: const Icon(Icons.content_paste,
                                    color: Color(0xFF38BDF8), size: 16),
                                tooltip: 'لصق رقم الهاتف المنسوخ',
                                onPressed: () async {
                                  ClipboardData? data = await Clipboard.getData(
                                      Clipboard.kTextPlain);
                                  if (data != null &&
                                      data.text != null &&
                                      data.text!.trim().isNotEmpty) {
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
                          contentPadding: const EdgeInsets.symmetric(
                              vertical: 8, horizontal: 10),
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
                      tooltip:
                          _isSelectionMode ? 'إلغاء التحديد' : 'تحديد متعدد',
                      style: IconButton.styleFrom(
                        backgroundColor:
                            _isSelectionMode ? Colors.red : Colors.blue,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (_isSelectionMode) ...[
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            if (_selectedStudentCodes.length ==
                                _searchResults.length) {
                              _selectedStudentCodes.clear();
                            } else {
                              _selectedStudentCodes = _searchResults
                                  .map((s) => s['code'].toString())
                                  .toSet();
                            }
                          });
                        },
                        icon: const Icon(Icons.done_all,
                            size: 14, color: Colors.white),
                        label: const Text('الكل',
                            style:
                                TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: _selectedStudentCodes.isEmpty
                            ? null
                            : () => _showBulkActionDialog(context),
                        icon: const Icon(Icons.send,
                            size: 14, color: Colors.white),
                        label: Text('(${_selectedStudentCodes.length})',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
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
                      onPressed: () =>
                          _showDailyAbsenceSelectionDialog(context),
                      icon: const Icon(Icons.event_busy,
                          color: Colors.white, size: 20),
                      tooltip: 'الغياب اليومي',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    // 🟢 الزر الجديد ديال إشعار النقط
                    IconButton(
                      onPressed: () =>
                          _showGradesNotificationSelectionDialog(context),
                      icon: const Icon(Icons.grading,
                          color: Colors.white, size: 20),
                      tooltip: 'إشعار النقط للأولياء',
                      style: IconButton.styleFrom(
                        backgroundColor:
                            const Color(0xFF8B5CF6), // لون بنفسجي مميز
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    // 🟢 زر المواعيد الإدارية الذكية (قفل لحظي للفترات)
                    IconButton(
                      onPressed: () => AdminAppointmentsManagerDialog.show(
                        context,
                        schoolCode: _schoolCode,
                        studentsData: globalStudentsData,
                        absenceHoursResolver: (mc) {
                          final rec = ConductBehaviorManager.getRecord(mc);
                          return (rec['unjustified_hours'] as num?)?.toDouble() ?? 0;
                        },
                        isReferredToAdminResolver: (mc) {
                          final log = _studentLogs[mc];
                          if (log is Map) {
                            final hist = log['history'];
                            if (hist is List &&
                                hist.any((h) =>
                                    h is Map &&
                                    '${h['category']} ${h['violation']}'
                                        .contains('موجه'))) {
                              return true;
                            }
                          }
                          final rec = ConductBehaviorManager.getRecord(mc);
                          return (rec['reports_severe'] as num? ?? 0) > 0 ||
                              (rec['unjustified_hours'] as num? ?? 0) >= 8;
                        },
                      ),
                      icon: const Icon(Icons.calendar_month,
                          color: Colors.white, size: 20),
                      tooltip: 'المواعيد الإدارية',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showPendingMassarEditsDialog(),
                      icon: Badge(
                        label: Text('${globalPendingMassarEdits.length}'),
                        isLabelVisible: globalPendingMassarEdits.isNotEmpty,
                        child: const Icon(Icons.pending_actions,
                            color: Colors.white, size: 20),
                      ),
                      tooltip: 'التعديلات المعلقة بمسار',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: _toggleNoPhoneFilter,
                      icon: Icon(
                        _showingNoPhoneOnly
                            ? Icons.phone_disabled
                            : Icons.phone_disabled_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                      tooltip: _showingNoPhoneOnly
                          ? 'عرض الكل'
                          : 'تصفية التلاميذ بدون هاتف',
                      style: IconButton.styleFrom(
                        backgroundColor: _showingNoPhoneOnly
                            ? const Color(0xFFB45309)
                            : const Color(0xFFEF4444),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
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
                              final String stCode =
                                  (student['code'] ?? '').toString();
                              final log = _getStudentLog(stCode);
                              final int totalNotifs =
                                  (log['notifications_count'] ?? 0) as int;

                              final bool isSelected = _selectedStudentCodes
                                  .contains(student['code']);
                              final cRec =
                                  ConductBehaviorManager.getRecord(stCode);
                              final cEval =
                                  ConductBehaviorManager.evaluateStudent(
                                      stCode);
                              final double unjHours =
                                  (cRec['unjustified_hours'] ?? 0).toDouble();
                              final int consecDays =
                                  (cRec['consecutive_days'] ?? 0) as int;
                              final int totalReps =
                                  (cEval['total_reports'] ?? 0) as int;
                              final int repSevere =
                                  (cRec['reports_severe'] ?? 0) as int;

                              // لون البطاقة حصرياً حسب عدد ساعات الغياب والتقارير التأديبية
                              Color cardBg = const Color(0xFF374151);
                              if (isSelected) {
                                cardBg = const Color(0xFF15803D);
                              } else if (consecDays >= 15 ||
                                  repSevere > 0 ||
                                  unjHours >= 40 ||
                                  totalReps >= 3) {
                                cardBg = const Color(
                                    0xFF7F1D1D); // أحمر داكن للحالات الحرجة
                              } else if (unjHours >= 15 || totalReps >= 1) {
                                cardBg = const Color(
                                    0xFF78350F); // برتقالي داكن للغياب المتوسط أو التقارير
                              } else if (unjHours > 0) {
                                cardBg = const Color(
                                    0xFF1E3A5F); // أزرق للتنبيه الخفيف
                              }

                              return Card(
                                color: cardBg,
                                child: Stack(
                                  children: [
                                    ListTile(
                                      leading: null,
                                      title: Text(
                                        (student['name'] ?? '').toString(),
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold),
                                      ),
                                      subtitle: Text(
                                        (student['class'] ?? '').toString(),
                                        style: TextStyle(
                                          color: isSelected
                                              ? Colors.white70
                                              : const Color(0xFF38BDF8),
                                          fontSize: 10,
                                        ),
                                      ),
                                      onTap: () {
                                        if (_isSelectionMode) {
                                          setState(() {
                                            if (isSelected) {
                                              _selectedStudentCodes
                                                  .remove(student['code']);
                                            } else {
                                              _selectedStudentCodes
                                                  .add(student['code']);
                                            }
                                          });
                                        } else {
                                          setState(() {
                                            _selectedStudentDetails = student;
                                          });
                                        }
                                      },
                                    ),
                                    if (totalNotifs > 0)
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
                                            '$totalNotifs',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold),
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
                              ? const Center(
                                  child: Text(
                                      'اختر تلميذاً لعرض أرقام الهواتف ولوحة التحكم الميدانية',
                                      style: TextStyle(
                                          color: Colors.grey, fontSize: 12),
                                      textAlign: TextAlign.center))
                              : Builder(
                                  builder: (context) {
                                    var log = _getStudentLog(
                                        _selectedStudentDetails!['code'] ?? '');
                                    return ListView(
                                      children: [
                                        const Text(
                                            '📌 معلومات التلميذ والمتابعة اليومية',
                                            style: TextStyle(
                                                color: Color(0xFFFDE047),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14)),
                                        const Divider(color: Color(0xFF374151)),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Builder(
                                                builder: (context) {
                                                  final String gender =
                                                      (_selectedStudentDetails![
                                                                  'gender'] ??
                                                              '')
                                                          .toString()
                                                          .trim();
                                                  final bool isFemale =
                                                      gender == 'انثى' ||
                                                          gender == 'أنثى' ||
                                                          gender.toUpperCase() ==
                                                              'F';
                                                  final String studentLabel =
                                                      isFemale
                                                          ? 'التلميذة'
                                                          : 'التلميذ';
                                                  final String studentName =
                                                      (_selectedStudentDetails![
                                                                  'name'] ??
                                                              '')
                                                          .toString();
                                                  final String massarCode =
                                                      (_selectedStudentDetails![
                                                                  'code'] ??
                                                              '')
                                                          .toString();

                                                  Widget holdCopyText({
                                                    required String prefixLabel,
                                                    required String valueText,
                                                    required String
                                                        snackMessage,
                                                    required TextStyle style,
                                                    bool isLtrCode = false,
                                                  }) {
                                                    void copyNow() {
                                                      if (valueText
                                                          .trim()
                                                          .isEmpty) return;
                                                      Clipboard.setData(
                                                          ClipboardData(
                                                              text: valueText
                                                                  .trim()));
                                                      HapticFeedback
                                                          .lightImpact();
                                                      if (mounted) {
                                                        ScaffoldMessenger.of(
                                                                context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                                '$snackMessage ($valueText)'),
                                                            backgroundColor:
                                                                const Color(
                                                                    0xFF15803D),
                                                            duration:
                                                                const Duration(
                                                                    seconds: 2),
                                                          ),
                                                        );
                                                      }
                                                    }

                                                    return Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          vertical: 2),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Text(prefixLabel,
                                                              style: style),
                                                          Flexible(
                                                            child: InkWell(
                                                              onTap: isLtrCode
                                                                  ? copyNow
                                                                  : null,
                                                              child:
                                                                  Directionality(
                                                                textDirection: isLtrCode
                                                                    ? TextDirection
                                                                        .ltr
                                                                    : TextDirection
                                                                        .rtl,
                                                                child:
                                                                    SelectableText(
                                                                  valueText,
                                                                  style: style,
                                                                  maxLines: 1,
                                                                  onTap: isLtrCode
                                                                      ? copyNow
                                                                      : null,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          if (isLtrCode &&
                                                              valueText
                                                                  .trim()
                                                                  .isNotEmpty) ...[
                                                            const SizedBox(
                                                                width: 4),
                                                            InkWell(
                                                              onTap: copyNow,
                                                              child: const Icon(
                                                                  Icons.copy,
                                                                  size: 14,
                                                                  color: Color(
                                                                      0xFFFDE047)),
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    );
                                                  }

                                                  return Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      holdCopyText(
                                                        prefixLabel:
                                                            '• $studentLabel: ',
                                                        valueText: studentName,
                                                        snackMessage:
                                                            '✅ تم نسخ اسم $studentLabel',
                                                        style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold),
                                                      ),
                                                      Text(
                                                        '• القسم: ${_selectedStudentDetails!['class'] ?? ''}',
                                                        style: const TextStyle(
                                                            color: Color(
                                                                0xFF38BDF8),
                                                            fontSize: 12),
                                                      ),
                                                      holdCopyText(
                                                        prefixLabel:
                                                            '• رقم المسار: ',
                                                        valueText: massarCode,
                                                        snackMessage:
                                                            '✅ تم نسخ رقم المسار',
                                                        style: const TextStyle(
                                                            color: Color(
                                                                0xFFFDE047),
                                                            fontSize: 12.5,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold),
                                                        isLtrCode: true,
                                                      ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ),
                                            InkWell(
                                              onTap: () =>
                                                  _showStudentCardDialog(
                                                      context,
                                                      _selectedStudentDetails!,
                                                      log),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(8),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF8B5CF6),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  boxShadow: const [
                                                    BoxShadow(
                                                        color: Colors.black26,
                                                        blurRadius: 4,
                                                        offset: Offset(0, 2))
                                                  ],
                                                ),
                                                child: const Icon(Icons.badge,
                                                    size: 24,
                                                    color: Colors.white),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                            '• آخر إشعار مرسل: ${log['last_violation']}',
                                            style: const TextStyle(
                                                color: Color(0xFFF43F5E),
                                                fontSize: 11)),
                                        const Divider(color: Color(0xFF374151)),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                  '👤 الوصي: ${_selectedStudentDetails!['tuteur_name'] ?? 'غير محدد'}',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                            if (_selectedStudentDetails![
                                                    'tuteur_phone'] !=
                                                'غير متوفر')
                                              ElevatedButton.icon(
                                                onPressed: () =>
                                                    _showWhatsAppTemplates(
                                                        context,
                                                        _selectedStudentDetails![
                                                            'tuteur_phone'],
                                                        _selectedStudentDetails![
                                                            'name'],
                                                        _selectedStudentDetails![
                                                            'code']),
                                                icon: const Icon(Icons.chat,
                                                    size: 12,
                                                    color: Colors.white),
                                                label: const Text('واتساب',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9)),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFF25D366),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  minimumSize:
                                                      const Size(0, 24),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Builder(
                                          builder: (_) {
                                            final tPhone =
                                                (_selectedStudentDetails![
                                                            'tuteur_phone'] ??
                                                        'غير متوفر')
                                                    .toString();
                                            final stCode =
                                                (_selectedStudentDetails![
                                                            'code'] ??
                                                        '')
                                                    .toString();
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 2.0),
                                              child: Row(
                                                children: [
                                                  const Text('📞 هاتف الوصي: ',
                                                      style: TextStyle(
                                                          color: Colors.white70,
                                                          fontSize: 11)),
                                                  Flexible(
                                                    child: SmartPhoneText(
                                                      phone: tPhone,
                                                      copyLabel: 'هاتف الوصي',
                                                      onCallTriggered: () =>
                                                          _recordStudentCallCounter(
                                                              tPhone, stCode),
                                                      style: const TextStyle(
                                                        color:
                                                            Color(0xFF38BDF8),
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        Text(
                                            '💼 المهنة: ${_selectedStudentDetails!['profession'] ?? 'غير محدد'}',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12)),
                                        Text(
                                            '🏠 العنوان: ${_selectedStudentDetails!['address'] ?? 'غير محدد'}',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12)),
                                        const Divider(color: Color(0xFF374151)),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                  '👨 الأب: ${_selectedStudentDetails!['father_name'] ?? 'غير محدد'}',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                            if (_selectedStudentDetails![
                                                    'father_phone'] !=
                                                'غير متوفر')
                                              ElevatedButton.icon(
                                                onPressed: () =>
                                                    _showWhatsAppTemplates(
                                                        context,
                                                        _selectedStudentDetails![
                                                            'father_phone'],
                                                        _selectedStudentDetails![
                                                            'name'],
                                                        _selectedStudentDetails![
                                                            'code']),
                                                icon: const Icon(Icons.chat,
                                                    size: 12,
                                                    color: Colors.white),
                                                label: const Text('واتساب',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9)),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFF25D366),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  minimumSize:
                                                      const Size(0, 24),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Builder(
                                          builder: (_) {
                                            final fPhone =
                                                (_selectedStudentDetails![
                                                            'father_phone'] ??
                                                        'غير متوفر')
                                                    .toString();
                                            final stCode =
                                                (_selectedStudentDetails![
                                                            'code'] ??
                                                        '')
                                                    .toString();
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 2.0),
                                              child: Row(
                                                children: [
                                                  const Text('📞 هاتف الأب: ',
                                                      style: TextStyle(
                                                          color: Colors.white70,
                                                          fontSize: 11)),
                                                  Flexible(
                                                    child: SmartPhoneText(
                                                      phone: fPhone,
                                                      copyLabel: 'هاتف الأب',
                                                      onCallTriggered: () =>
                                                          _recordStudentCallCounter(
                                                              fPhone, stCode),
                                                      style: const TextStyle(
                                                        color:
                                                            Color(0xFF38BDF8),
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        const Divider(color: Color(0xFF374151)),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                  '👩 الأم: ${_selectedStudentDetails!['mother_name'] ?? 'غير محدد'}',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                            if (_selectedStudentDetails![
                                                    'mother_phone'] !=
                                                'غير متوفر')
                                              ElevatedButton.icon(
                                                onPressed: () =>
                                                    _showWhatsAppTemplates(
                                                        context,
                                                        _selectedStudentDetails![
                                                            'mother_phone'],
                                                        _selectedStudentDetails![
                                                            'name'],
                                                        _selectedStudentDetails![
                                                            'code']),
                                                icon: const Icon(Icons.chat,
                                                    size: 12,
                                                    color: Colors.white),
                                                label: const Text('واتساب',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9)),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFF25D366),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  minimumSize:
                                                      const Size(0, 24),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Builder(
                                          builder: (_) {
                                            final mPhone =
                                                (_selectedStudentDetails![
                                                            'mother_phone'] ??
                                                        'غير متوفر')
                                                    .toString();
                                            final stCode =
                                                (_selectedStudentDetails![
                                                            'code'] ??
                                                        '')
                                                    .toString();
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 2.0),
                                              child: Row(
                                                children: [
                                                  const Text('📞 هاتف الأم: ',
                                                      style: TextStyle(
                                                          color: Colors.white70,
                                                          fontSize: 11)),
                                                  Flexible(
                                                    child: SmartPhoneText(
                                                      phone: mPhone,
                                                      copyLabel: 'هاتف الأم',
                                                      onCallTriggered: () =>
                                                          _recordStudentCallCounter(
                                                              mPhone, stCode),
                                                      style: const TextStyle(
                                                        color:
                                                            Color(0xFF38BDF8),
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        const Divider(color: Color(0xFF374151)),
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF374151),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                        '📞 اتصالات: ${log['calls_count']} | 💬 إشعارات: ${log['notifications_count']} | 🏫 زيارات: ${log['parent_visits'] ?? 0}',
                                                        style: const TextStyle(
                                                            color: Color(
                                                                0xFF38BDF8),
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            fontSize: 11)),
                                                  ),
                                                  InkWell(
                                                    onTap: () =>
                                                        _showManualCounterDialog(
                                                            context,
                                                            _selectedStudentDetails![
                                                                'code']),
                                                    child: const Icon(
                                                        Icons.edit,
                                                        size: 18,
                                                        color:
                                                            Color(0xFFFDE047)),
                                                  ),
                                                ],
                                              ),
                                              const Divider(
                                                  color: Color(0xFF4B5563)),
                                              const Text(
                                                  '📋 تتبع الحالة والتسوية الإدارية (حسب كل إشعار):',
                                                  style: TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 12)),
                                              const SizedBox(height: 6),
                                              Builder(
                                                builder: (_) {
                                                  final stCode =
                                                      (_selectedStudentDetails![
                                                                  'code'] ??
                                                              '')
                                                          .toString();
                                                  final List<dynamic> histList =
                                                      List<dynamic>.from(
                                                          log['history'] ?? []);
                                                  final List<
                                                          Map<String, dynamic>>
                                                      validHist = [];
                                                  for (int i = 0;
                                                      i < histList.length;
                                                      i++) {
                                                    if (histList[i] is! Map)
                                                      continue;
                                                    final m = Map<String,
                                                            dynamic>.from(
                                                        histList[i] as Map);
                                                    if ((m['date'] ?? '')
                                                            .toString()
                                                            .trim() ==
                                                        'سجل مسترجع') continue;
                                                    _ensureHistoryItemFields(
                                                        m,
                                                        stCode,
                                                        i,
                                                        Map<String,
                                                                dynamic>.from(
                                                            log as Map));
                                                    histList[i] = m;
                                                    validHist.add(m);
                                                  }
                                                  log['history'] = histList;

                                                  if (validHist.isEmpty) {
                                                    return const Text(
                                                      'لم يُرسل أي إشعار بعد لهذا التلميذ.',
                                                      style: TextStyle(
                                                          color: Colors.white54,
                                                          fontSize: 11),
                                                    );
                                                  }

                                                  final activeItem =
                                                      validHist.firstWhere(
                                                    (it) =>
                                                        it['notification_id'] ==
                                                        _selectedTrackingNotifId,
                                                    orElse: () =>
                                                        validHist.last,
                                                  );
                                                  final activeId = activeItem[
                                                          'notification_id']
                                                      .toString();

                                                  void updateNotifField(
                                                      String field,
                                                      String value) {
                                                    for (int i = 0;
                                                        i < histList.length;
                                                        i++) {
                                                      if (histList[i] is Map &&
                                                          histList[i][
                                                                  'notification_id'] ==
                                                              activeId) {
                                                        final updated = Map<
                                                                String,
                                                                dynamic>.from(
                                                            histList[i] as Map);
                                                        updated[field] = value;
                                                        histList[i] = updated;
                                                        break;
                                                      }
                                                    }
                                                    log['history'] = histList;
                                                    _recalcLogSummaryFromHistory(
                                                        Map<String,
                                                                dynamic>.from(
                                                            log as Map));
                                                    log[field] = value;
                                                    setState(() {});
                                                    unawaited(
                                                        _syncDataToCloudAndMemory(
                                                            targetStudentCode:
                                                                stCode));
                                                  }

                                                  return Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      DropdownButtonFormField<
                                                          String>(
                                                        key: ValueKey(
                                                            'track_sel_${stCode}_$activeId'),
                                                        initialValue: activeId,
                                                        isExpanded: true,
                                                        dropdownColor:
                                                            const Color(
                                                                0xFF1F2937),
                                                        style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 11),
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText:
                                                              'اختر الإشعار المراد تتبعه',
                                                          labelStyle: TextStyle(
                                                              color: Color(
                                                                  0xFF38BDF8),
                                                              fontSize: 10.5),
                                                          filled: true,
                                                          fillColor:
                                                              Color(0xFF111827),
                                                          isDense: true,
                                                          border:
                                                              OutlineInputBorder(),
                                                        ),
                                                        items: validHist
                                                            .reversed
                                                            .map((it) {
                                                          final d =
                                                              (it['sent_at'] ??
                                                                      it['date'] ??
                                                                      '')
                                                                  .toString();
                                                          final cat =
                                                              (it['category'] ??
                                                                      '')
                                                                  .toString();
                                                          final rawV =
                                                              (it['violation'] ??
                                                                      '')
                                                                  .toString()
                                                                  .replaceAll(
                                                                      '\n',
                                                                      ' ');
                                                          final shortV = rawV
                                                                      .length >
                                                                  35
                                                              ? '${rawV.substring(0, 35)}…'
                                                              : rawV;
                                                          return DropdownMenuItem<
                                                              String>(
                                                            value:
                                                                it['notification_id']
                                                                    .toString(),
                                                            child: Text(
                                                              '[$d] $cat — $shortV',
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          );
                                                        }).toList(),
                                                        onChanged: (val) {
                                                          setState(() =>
                                                              _selectedTrackingNotifId =
                                                                  val);
                                                        },
                                                      ),
                                                      const SizedBox(height: 6),
                                                      Row(
                                                        children: [
                                                          const Expanded(
                                                              flex: 3,
                                                              child: Text(
                                                                  '• هل تجاوب ولي الأمر؟',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color: Colors
                                                                          .white70))),
                                                          Expanded(
                                                            flex: 2,
                                                            child:
                                                                DropdownButtonFormField<
                                                                    String>(
                                                              key: ValueKey(
                                                                  'resp_$activeId'),
                                                              initialValue:
                                                                  activeItem['responded'] ==
                                                                          'نعم'
                                                                      ? 'نعم'
                                                                      : 'لا',
                                                              dropdownColor:
                                                                  const Color(
                                                                      0xFF374151),
                                                              decoration: const InputDecoration(
                                                                  isDense: true,
                                                                  contentPadding:
                                                                      EdgeInsets.symmetric(
                                                                          horizontal:
                                                                              8,
                                                                          vertical:
                                                                              4)),
                                                              items: ['نعم', 'لا']
                                                                  .map((val) => DropdownMenuItem(
                                                                      value:
                                                                          val,
                                                                      child: Text(
                                                                          val,
                                                                          style:
                                                                              const TextStyle(fontSize: 11))))
                                                                  .toList(),
                                                              onChanged: (val) =>
                                                                  updateNotifField(
                                                                      'responded',
                                                                      val ??
                                                                          'لا'),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Row(
                                                        children: [
                                                          const Expanded(
                                                              flex: 3,
                                                              child: Text(
                                                                  '• هل حضر للمؤسسة؟',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color: Colors
                                                                          .white70))),
                                                          Expanded(
                                                            flex: 2,
                                                            child:
                                                                DropdownButtonFormField<
                                                                    String>(
                                                              key: ValueKey(
                                                                  'att_$activeId'),
                                                              initialValue:
                                                                  activeItem['attended'] ==
                                                                          'نعم'
                                                                      ? 'نعم'
                                                                      : 'لا',
                                                              dropdownColor:
                                                                  const Color(
                                                                      0xFF374151),
                                                              decoration: const InputDecoration(
                                                                  isDense: true,
                                                                  contentPadding:
                                                                      EdgeInsets.symmetric(
                                                                          horizontal:
                                                                              8,
                                                                          vertical:
                                                                              4)),
                                                              items: ['نعم', 'لا']
                                                                  .map((val) => DropdownMenuItem(
                                                                      value:
                                                                          val,
                                                                      child: Text(
                                                                          val,
                                                                          style:
                                                                              const TextStyle(fontSize: 11))))
                                                                  .toList(),
                                                              onChanged: (val) =>
                                                                  updateNotifField(
                                                                      'attended',
                                                                      val ??
                                                                          'لا'),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Row(
                                                        children: [
                                                          const Expanded(
                                                              flex: 3,
                                                              child: Text(
                                                                  '• هل تم حل المشكل؟',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color: Colors
                                                                          .white70))),
                                                          Expanded(
                                                            flex: 2,
                                                            child:
                                                                DropdownButtonFormField<
                                                                    String>(
                                                              key: ValueKey(
                                                                  'res_$activeId'),
                                                              initialValue:
                                                                  activeItem['resolved'] ==
                                                                          'نعم'
                                                                      ? 'نعم'
                                                                      : 'لا',
                                                              dropdownColor:
                                                                  const Color(
                                                                      0xFF374151),
                                                              decoration: const InputDecoration(
                                                                  isDense: true,
                                                                  contentPadding:
                                                                      EdgeInsets.symmetric(
                                                                          horizontal:
                                                                              8,
                                                                          vertical:
                                                                              4)),
                                                              items: ['نعم', 'لا']
                                                                  .map((val) => DropdownMenuItem(
                                                                      value:
                                                                          val,
                                                                      child: Text(
                                                                          val,
                                                                          style:
                                                                              const TextStyle(fontSize: 11))))
                                                                  .toList(),
                                                              onChanged: (val) =>
                                                                  updateNotifField(
                                                                      'resolved',
                                                                      val ??
                                                                          'لا'),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  );
                                                },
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
                        icon: const Icon(Icons.folder_shared,
                            size: 14, color: Colors.white),
                        label: const Text('الأرشيف',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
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
                            border: Border.all(
                                color: const Color(0xFF3B82F6), width: 1),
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
                                    style: TextStyle(
                                        color: Color(0xFFFDE047),
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  SizedBox(width: 3),
                                  Icon(Icons.phone_in_talk,
                                      size: 10, color: Color(0xFF34D399)),
                                ],
                              ),
                              SizedBox(height: 1),
                              Text(
                                '0706438755',
                                style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => openAppDocumentsFolder(context),
                        icon: const Icon(Icons.folder_open,
                            size: 14, color: Colors.white),
                        label: const Text('مجلد الوثائق',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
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

class ConductBehaviorManager {
  static Map<String, Map<String, dynamic>> records = {};
  static String lastUpdatedLabel = 'الدورة 1 - لم يتم التحيين بعد';

  static String formatNowTimestamp() =>
      DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());

  static Map<String, dynamic> getRecord(String code) {
    final existing = records[code];
    if (existing == null) {
      return {
        'unjustified_hours': 0.0,
        'justified_hours': 0.0,
        'consecutive_days': 0,
        'tardiness_count': 0,
        'tardiness_dates': '',
        'reports_individual': 0,
        'reports_collective': 0,
        'reports_org': 0,
        'reports_severe': 0,
        'reports_unverified': 0,
        'commitment_count': 0,
        'commitment_status': 'لا يوجد',
        'commitment_reason': '',
        'absence_notifs': 0,
        'updated_at': '',
        'session_label': '',
        'manual_base_unj': 0.0,
        'manual_base_jus': 0.0,
        'monthly_breakdown': <String, dynamic>{},
        'history_log': <dynamic>[],
      };
    }
    final copy = Map<String, dynamic>.from(existing);
    copy['monthly_breakdown'] = copy['monthly_breakdown'] is Map
        ? Map<String, dynamic>.from(copy['monthly_breakdown'] as Map)
        : <String, dynamic>{};
    copy['history_log'] = copy['history_log'] is List
        ? List<dynamic>.from(copy['history_log'] as List)
        : <dynamic>[];
    copy['updated_at'] = (copy['updated_at'] ?? '').toString();
    copy['session_label'] = (copy['session_label'] ?? '').toString();
    copy['manual_base_unj'] =
        (copy['manual_base_unj'] as num?)?.toDouble() ?? 0.0;
    copy['manual_base_jus'] =
        (copy['manual_base_jus'] as num?)?.toDouble() ?? 0.0;
    return copy;
  }

  static void appendHistoryEntry(
    Map<String, dynamic> rec, {
    required String source,
    required double oldUnj,
    required double newUnj,
    required double oldJus,
    required double newJus,
    String note = '',
    String? timestamp,
  }) {
    final ts = timestamp ?? formatNowTimestamp();
    final log = rec['history_log'] is List
        ? List<dynamic>.from(rec['history_log'] as List)
        : <dynamic>[];
    log.insert(0, {
      'timestamp': ts,
      'source': source,
      'old_unj': oldUnj,
      'new_unj': newUnj,
      'delta_unj': double.parse((newUnj - oldUnj).toStringAsFixed(2)),
      'old_jus': oldJus,
      'new_jus': newJus,
      'delta_jus': double.parse((newJus - oldJus).toStringAsFixed(2)),
      if (note.isNotEmpty) 'note': note,
    });
    rec['history_log'] = log.take(15).toList();
    rec['updated_at'] = ts;
  }

  /// دمج تراكمي آمن للغياب الشهري: يعيد حساب الإجمالي من مجموع الأشهر المميزة دون تكرار
  static Future<int> applyMonthlyAbsenceBreakdown({
    required String schoolCode,
    required List<dynamic> monthlyRows,
    required bool preserveManualBase,
    String? removedMonth,
    String? sourceLabel,
  }) async {
    final nowStamp = formatNowTimestamp();
    final Map<String, Map<String, Map<String, dynamic>>> perStudentMonths = {};

    for (final raw in monthlyRows) {
      if (raw is! Map) continue;
      final code = (raw['code'] ?? '').toString().trim().toUpperCase();
      final month = (raw['month'] ?? '').toString().trim();
      if (code.isEmpty || month.isEmpty) continue;
      if (removedMonth != null && month == removedMonth) continue;

      final unj = (raw['unjustified_hours'] as num?)?.toDouble() ?? 0.0;
      final jus = (raw['justified_hours'] as num?)?.toDouble() ?? 0.0;
      final days = (raw['absent_days'] as num?)?.toDouble() ?? 0.0;
      final tot = (raw['total_hours'] as num?)?.toDouble() ?? (unj + jus);

      perStudentMonths.putIfAbsent(code, () => {});
      perStudentMonths[code]![month] = {
        'unj': unj,
        'jus': jus,
        'days': days,
        'tot': tot,
      };
    }

    final Set<String> affectedCodes = {...perStudentMonths.keys};
    if (removedMonth != null) {
      records.forEach((k, v) {
        final mb = v['monthly_breakdown'];
        if (mb is Map && mb.containsKey(removedMonth)) {
          affectedCodes.add(k);
        }
      });
    }

    int updatedCount = 0;
    for (final code in affectedCodes) {
      final rec = getRecord(code);
      final double oldUnj =
          (rec['unjustified_hours'] as num?)?.toDouble() ?? 0.0;
      final double oldJus = (rec['justified_hours'] as num?)?.toDouble() ?? 0.0;
      final Map<String, dynamic> oldBreakdown =
          Map<String, dynamic>.from(rec['monthly_breakdown'] as Map? ?? {});

      if (preserveManualBase &&
          oldBreakdown.isEmpty &&
          (oldUnj > 0 || oldJus > 0) &&
          removedMonth == null) {
        rec['manual_base_unj'] = oldUnj;
        rec['manual_base_jus'] = oldJus;
      }

      final double baseUnj = preserveManualBase
          ? ((rec['manual_base_unj'] as num?)?.toDouble() ?? 0.0)
          : 0.0;
      final double baseJus = preserveManualBase
          ? ((rec['manual_base_jus'] as num?)?.toDouble() ?? 0.0)
          : 0.0;

      final Map<String, dynamic> newBreakdown = {};
      double sumUnj = baseUnj;
      double sumJus = baseJus;

      final studentMonths = perStudentMonths[code] ?? {};
      final sortedMonthKeys = studentMonths.keys.toList()..sort();
      for (final mKey in sortedMonthKeys) {
        final entry = studentMonths[mKey]!;
        newBreakdown[mKey] = entry;
        sumUnj += (entry['unj'] as num?)?.toDouble() ?? 0.0;
        sumJus += (entry['jus'] as num?)?.toDouble() ?? 0.0;
      }

      final bool hoursChanged =
          (sumUnj - oldUnj).abs() > 0.001 || (sumJus - oldJus).abs() > 0.001;
      final bool breakdownChanged =
          jsonEncode(newBreakdown) != jsonEncode(oldBreakdown);

      rec['monthly_breakdown'] = newBreakdown;
      if (hoursChanged || removedMonth != null || breakdownChanged) {
        rec['unjustified_hours'] = double.parse(sumUnj.toStringAsFixed(2));
        rec['justified_hours'] = double.parse(sumJus.toStringAsFixed(2));
        appendHistoryEntry(
          rec,
          source: removedMonth != null
              ? 'حذف الغياب الشهري ($removedMonth)'
              : (sourceLabel ??
                  'دمج تراكمي للغياب الشهري (${sortedMonthKeys.join("، ")})'),
          oldUnj: oldUnj,
          newUnj: rec['unjustified_hours'] as double,
          oldJus: oldJus,
          newJus: rec['justified_hours'] as double,
          note: preserveManualBase && (baseUnj > 0 || baseJus > 0)
              ? 'شامل الرصيد اليدوي السابق: $baseUnj س غير مبررة / $baseJus س مبررة'
              : '',
          timestamp: nowStamp,
        );
        records[code] = rec;
        updatedCount++;
      }
    }

    if (updatedCount > 0) {
      lastUpdatedLabel = 'آخر تحيين للغياب: $nowStamp';
      await saveToStorage(schoolCode);
    }
    return updatedCount;
  }

  /// معادلة احتساب نقطة المواظبة والسلوك على 20
  static Map<String, dynamic> evaluateStudent(String code) {
    final r = getRecord(code);
    final double unj = (r['unjustified_hours'] ?? 0).toDouble();
    final int tardy = (r['tardiness_count'] ?? 0) as int;
    final int repInd = (r['reports_individual'] ?? 0) as int;
    final int repCol = (r['reports_collective'] ?? 0) as int;
    final int repOrg = (r['reports_org'] ?? 0) as int;
    final int repSev = (r['reports_severe'] ?? 0) as int;
    final String commStatus = (r['commitment_status'] ?? 'لا يوجد').toString();

    // 1. خصم الغياب غير المبرر (سلم تنازلي مضبوط حتى 100 ساعة = 0/20)
    double absenceDed = 0.0;
    if (unj <= 0) {
      absenceDed = 0.0;
    } else if (unj <= 20) {
      absenceDed = unj * 0.25; // حتى -5.00
    } else if (unj <= 40) {
      absenceDed = 5.0 + (unj - 20) * 0.20; // حتى -9.00
    } else if (unj <= 60) {
      absenceDed = 9.0 + (unj - 40) * 0.15; // حتى -12.00
    } else if (unj <= 80) {
      absenceDed = 12.0 + (unj - 60) * 0.20; // حتى -16.00
    } else {
      absenceDed =
          20.0; // أكثر من 80 ساعة (مثلاً 100 ساعة) => 0/20 + مسطرة الانقطاع
    }

    // 2. خصم التأخرات المتكررة (-0.25 للأول، -0.50 للثاني، -1.00 ابتداءً من الثالث)
    double tardyDed = 0.0;
    if (tardy == 1) {
      tardyDed = 0.25;
    } else if (tardy == 2) {
      tardyDed = 0.75;
    } else if (tardy >= 3) {
      tardyDed = 0.75 + (tardy - 2) * 1.00;
    }

    // 3. خصم التقارير التأديبية المثبتة (محضر بدون دليل = 0 خصم)
    double reportsDed =
        (repInd * 1.00) + (repCol * 0.50) + (repOrg * 1.50) + (repSev * 3.50);

    // 4. أثر الالتزام
    double commAdj = 0.0;
    if (commStatus.contains('مصادق') || commStatus.contains('بصمة')) {
      commAdj = 0.50; // تخفيف لتعاون الأسرة
    } else if (commStatus.contains('تماطل')) {
      commAdj = -1.00;
    } else if (commStatus.contains('رفض')) {
      commAdj = -0.50; // مسؤولية الولي مع توثيق الواقعة
    }

    double score = 20.0 - absenceDed - tardyDed - reportsDed + commAdj;

    // سقف الحماية القانوني (لا تنزل تحت 10 في المخالفات البسيطة دون غياب مفرط أو عنف)
    if (unj <= 20 && repSev == 0 && score < 10.0) {
      score = 10.0;
    }
    if (score > 20.0) score = 20.0;
    if (score < 0.0) score = 0.0;

    final int consecDays = (r['consecutive_days'] ?? 0) as int;

    // إذا كان هناك انقطاع متصل (15 يوماً فأكثر) تُسقط النقطة تلقائياً
    if (consecDays >= 15) {
      score = 0.0;
    }

    String alertTag = '';
    if (consecDays >= 15) {
      alertTag =
          '🚨 انقطاع عن الدراسة ($consecDays يوماً متصلاً) - تفعيل مسطرة التشطيب';
    } else if (consecDays >= 7) {
      alertTag =
          '🟠 غياب متصل ($consecDays أيام) - إشعار عاجل للولي قبل الانقطاع';
    } else if (unj > 60) {
      alertTag =
          '⚠️ غياب مفرط متقطع (${unj.toStringAsFixed(0)} س) - إحالة على مجلس الانضباط';
    } else if (unj > 30) {
      alertTag =
          '⚠️ تهاون في المواظبة (${unj.toStringAsFixed(0)} س) - استدعاء والتزام';
    } else if (commStatus.contains('تعذر الاتصال')) {
      alertTag = '📵 معلق بتحيين رقم الهاتف';
    } else if (commStatus.contains('رفض')) {
      alertTag = '📄 رفض الولي (موثق للإدارة)';
    }

    return {
      'score': score,
      'absence_ded': absenceDed,
      'tardy_ded': tardyDed,
      'reports_ded': reportsDed,
      'comm_adj': commAdj,
      'total_reports': repInd + repCol + repOrg + repSev,
      'alert_tag': alertTag,
    };
  }

  /// استخراج وحساب التأخرات والتقارير تلقائياً من أرشيف الإشعارات القديمة (SMS وواتساب)
  static int syncFromArchiveLogs(Map<String, dynamic> studentLogs) {
    int updatedStudents = 0;
    studentLogs.forEach((code, rawLog) {
      if (rawLog is! Map) return;
      final List<dynamic> history = List<dynamic>.from(rawLog['history'] ?? []);
      if (history.isEmpty) return;

      int archiveTardy = 0;
      int archiveAbsNotifs = 0;
      int archivePhoneRep = 0;
      int archiveSevereRep = 0;
      int archiveNormalRep = 0;
      List<String> tardyDates = [];
      String detectedComm = '';

      for (final item in history) {
        final String txt = (item['violation'] ?? '').toString();
        final String dt = (item['date'] ?? '').toString();
        if (txt.contains('التأخر') || txt.contains('تأخر')) {
          archiveTardy++;
          if (dt.isNotEmpty && !tardyDates.contains(dt)) tardyDates.add(dt);
        }
        if (txt.contains('غياب') && !txt.contains('تحسن')) {
          archiveAbsNotifs++;
        }
        if (txt.contains('الهاتف النقال') || txt.contains('حيازة الهاتف')) {
          archivePhoneRep++;
        } else if (txt.contains('شجار') ||
            txt.contains('عنف') ||
            txt.contains('إتلاف')) {
          archiveSevereRep++;
        } else if (txt.contains('التشويش') ||
            txt.contains('الهندام') ||
            txt.contains('الأدوات') ||
            txt.contains('كتابة الدروس') ||
            txt.contains('تقرير')) {
          archiveNormalRep++;
        }
        if (txt.contains('توقيع إلتزام') || txt.contains('توقيع التزام')) {
          detectedComm = 'تماطل التلميذ';
        }
      }

      final current = getRecord(code);
      bool changed = false;
      if (archiveTardy > (current['tardiness_count'] ?? 0)) {
        current['tardiness_count'] = archiveTardy;
        current['tardiness_dates'] = tardyDates.join('، ');
        changed = true;
      }
      if (archiveAbsNotifs > (current['absence_notifs'] ?? 0)) {
        current['absence_notifs'] = archiveAbsNotifs;
        changed = true;
      }
      if (archivePhoneRep > (current['reports_org'] ?? 0)) {
        current['reports_org'] = archivePhoneRep;
        changed = true;
      }
      if (archiveSevereRep > (current['reports_severe'] ?? 0)) {
        current['reports_severe'] = archiveSevereRep;
        changed = true;
      }
      if (archiveNormalRep > (current['reports_individual'] ?? 0)) {
        current['reports_individual'] = archiveNormalRep;
        changed = true;
      }
      if (detectedComm.isNotEmpty &&
          (current['commitment_status'] ?? 'لا يوجد') == 'لا يوجد') {
        current['commitment_status'] = detectedComm;
        changed = true;
      }
      if (changed) {
        records[code] = current;
        updatedStudents++;
      }
    });
    return updatedStudents;
  }

  static Future<void> loadFromStorage(String schoolCode) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('saved_conduct_db_$schoolCode');
    final lbl = prefs.getString('saved_conduct_label_$schoolCode');
    if (lbl != null && lbl.isNotEmpty) lastUpdatedLabel = lbl;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = Map<String, dynamic>.from(jsonDecode(raw));
        records = decoded
            .map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      } catch (_) {}
    }
    if (schoolCode.isNotEmpty) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('archive')
            .doc('conduct_behavior')
            .get();
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          if (d['label'] != null) {
            lastUpdatedLabel = d['label'].toString();
            await prefs.setString(
                'saved_conduct_label_$schoolCode', lastUpdatedLabel);
          }
          if (d['items'] is Map) {
            final cloudMap = Map<String, dynamic>.from(d['items']);
            cloudMap.forEach((k, v) {
              if (v is Map) records[k] = Map<String, dynamic>.from(v);
            });
            await prefs.setString(
                'saved_conduct_db_$schoolCode', jsonEncode(records));
          }
        }
      } catch (_) {}
    }
  }

  static Future<void> saveToStorage(String schoolCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_conduct_db_$schoolCode', jsonEncode(records));
    await prefs.setString('saved_conduct_label_$schoolCode', lastUpdatedLabel);
    if (schoolCode.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('archive')
            .doc('conduct_behavior')
            .set({
          'label': lastUpdatedLabel,
          'items': records,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 12));
      } catch (_) {}
    }
  }

  /// تصدير قالب Excel الموحد للمواظبة والسلوك (معبأ مسبقاً بإحصائيات الإشعارات + توقيت آخر تعديل)
  static Future<void> exportExcelTemplate(
      BuildContext context, List<dynamic> students) async {
    final excel = Excel.createExcel();
    final sheet = excel['المواظبة_والسلوك'];
    excel.setDefaultSheet('المواظبة_والسلوك');
    if (excel.tables.containsKey('Sheet1')) excel.delete('Sheet1');

    final String today = DateFormat('yyyy/MM/dd').format(DateTime.now());
    final String sessionLabel = 'الدورة 1 - محين بتاريخ: $today';

    final headers = [
      'رمز مسار',
      'الاسم الكامل',
      'القسم',
      'تاريخ التحيين / الدورة',
      'ساعات الغياب غير المبررة',
      'ساعات الغياب المبررة',
      'أيام الغياب المتصل (لتحديد الانقطاع)',
      'عدد التأخرات',
      'تقارير فردية (تشويش/لوازم)',
      'تقارير جماعية',
      'تقارير تنظيمية (هاتف)',
      'تقارير جسيمة (شجار/عنف)',
      'محاضر بدون دليل (للمتابعة فقط)',
      'عدد الالتزامات',
      'حالة الالتزام (مصادق عليه / بصمة بالإدارة / تماطل التلميذ / تعذر الاتصال / رفض الولي)',
      'سبب عدم الإحضار / ملاحظات',
      'نقطة المواظبة والسلوك (/20)',
      'توقيت آخر تعديل للغياب (Timestamp)',
      'تفصيل الأشهر المستوردة',
    ];

    for (int c = 0; c < headers.length; c++) {
      final colLetter = String.fromCharCode(65 + c);
      sheet.cell(CellIndex.indexByString('${colLetter}1')).value =
          TextCellValue(headers[c]);
    }

    final sortedStudents = List<dynamic>.from(students)
      ..sort((a, b) {
        int c1 = (a['class'] ?? '')
            .toString()
            .compareTo((b['class'] ?? '').toString());
        if (c1 != 0) return c1;
        return (a['name'] ?? '')
            .toString()
            .compareTo((b['name'] ?? '').toString());
      });

    for (int i = 0; i < sortedStudents.length; i++) {
      final st = sortedStudents[i];
      final code = (st['code'] ?? '').toString().trim();
      final rec = getRecord(code);
      final eval = evaluateStudent(code);
      final int rIdx = i + 2;

      final mb = rec['monthly_breakdown'] is Map
          ? Map<String, dynamic>.from(rec['monthly_breakdown'] as Map)
          : <String, dynamic>{};
      final sortedMonths = mb.keys.toList()..sort();
      final mbSummary = sortedMonths.map((m) {
        final v = mb[m] is Map ? mb[m] as Map : {};
        return '$m: ${v['unj'] ?? 0}غ/${v['jus'] ?? 0}م';
      }).join(' | ');

      final rowValues = [
        code,
        (st['name'] ?? '').toString(),
        (st['class'] ?? '').toString(),
        (rec['session_label'] ?? '').toString().isNotEmpty
            ? rec['session_label'].toString()
            : sessionLabel,
        '${rec['unjustified_hours'] ?? 0}',
        '${rec['justified_hours'] ?? 0}',
        '${rec['consecutive_days'] ?? 0}',
        '${rec['tardiness_count'] ?? 0}',
        '${rec['reports_individual'] ?? 0}',
        '${rec['reports_collective'] ?? 0}',
        '${rec['reports_org'] ?? 0}',
        '${rec['reports_severe'] ?? 0}',
        '${rec['reports_unverified'] ?? 0}',
        '${rec['commitment_count'] ?? 0}',
        (rec['commitment_status'] ?? 'لا يوجد').toString(),
        (rec['commitment_reason'] ?? '').toString(),
        (eval['score'] as double).toStringAsFixed(2),
        (rec['updated_at'] ?? '').toString(),
        mbSummary,
      ];

      for (int c = 0; c < rowValues.length; c++) {
        final colLetter = String.fromCharCode(65 + c);
        sheet.cell(CellIndex.indexByString('$colLetter$rIdx')).value =
            TextCellValue(rowValues[c]);
      }
    }

    final bytes = excel.save();
    if (bytes != null) {
      final String stamp =
          DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
      final fileName = 'المواظبة_والسلوك_$stamp.xlsx';
      final String userHome =
          Platform.environment['USERPROFILE'] ?? r'C:\Users\Public';
      final String outPath = Platform.isWindows
          ? '$userHome\\Downloads\\التدبير الإداري\\$fileName'
          : '/storage/emulated/0/Download/التدبير الإداري/$fileName';

      try {
        File(outPath)
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('✅ تم تصدير ملف الإكسل: $outPath'),
                backgroundColor: Colors.green),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('⚠️ تعذر الحفظ: $e'),
                backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  /// استيراد ملف الإكسل بعد ملئه مع حفظ تاريخ ووقت آخر تعديل لكل تلميذ تم تغييره فعلياً
  static Future<int> importExcelFile(
      BuildContext context, String schoolCode) async {
    const XTypeGroup excelGroup = XTypeGroup(
      label: 'Excel Files',
      extensions: <String>['xlsx', 'xls'],
    );
    final XFile? file =
        await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
    if (file == null) return 0;

    final Uint8List bytes = await file.readAsBytes();
    if (bytes.length >= 4 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ الملف بصيغة Excel قديمة (.xls). احفظه بصيغة .xlsx من Excel ثم أعد الاستيراد.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return 0;
    }

    final excel = Excel.decodeBytes(bytes);
    int importedCount = 0;
    int modifiedCount = 0;
    final String nowStamp = formatNowTimestamp();
    String detectedDateLabel =
        'الدورة 1 - ${DateFormat('yyyy/MM/dd').format(DateTime.now())}';

    for (final table in excel.tables.keys) {
      final sheet = excel.tables[table];
      if (sheet == null || sheet.rows.length < 2) continue;

      for (int r = 1; r < sheet.rows.length; r++) {
        final row = sheet.rows[r];
        if (row.length < 5) continue;
        String cell(int idx) {
          if (idx >= row.length || row[idx]?.value == null) return '';
          final v = row[idx]!.value;
          if (v is FormulaCellValue) return '';
          return v.toString().trim();
        }

        final String code = cell(0).toUpperCase();
        if (code.isEmpty || !RegExp(r'^[A-Za-z]\d{7,11}$').hasMatch(code))
          continue;

        if (cell(3).isNotEmpty) detectedDateLabel = cell(3);

        final rec = getRecord(code);
        final double oldUnj =
            (rec['unjustified_hours'] as num?)?.toDouble() ?? 0.0;
        final double oldJus =
            (rec['justified_hours'] as num?)?.toDouble() ?? 0.0;
        final int oldConsec = (rec['consecutive_days'] as num?)?.toInt() ?? 0;
        final int oldTardy = (rec['tardiness_count'] as num?)?.toInt() ?? 0;

        final double newUnj =
            double.tryParse(cell(4).replaceAll(',', '.')) ?? 0.0;
        final double newJus =
            double.tryParse(cell(5).replaceAll(',', '.')) ?? 0.0;
        final int newConsec = int.tryParse(cell(6).replaceAll('.0', '')) ?? 0;
        final int newTardy = int.tryParse(cell(7).replaceAll('.0', '')) ?? 0;

        rec['unjustified_hours'] = newUnj;
        rec['justified_hours'] = newJus;
        rec['consecutive_days'] = newConsec;
        rec['tardiness_count'] = newTardy;
        rec['reports_individual'] =
            int.tryParse(cell(8).replaceAll('.0', '')) ?? 0;
        rec['reports_collective'] =
            int.tryParse(cell(9).replaceAll('.0', '')) ?? 0;
        rec['reports_org'] = int.tryParse(cell(10).replaceAll('.0', '')) ?? 0;
        rec['reports_severe'] =
            int.tryParse(cell(11).replaceAll('.0', '')) ?? 0;
        rec['reports_unverified'] =
            int.tryParse(cell(12).replaceAll('.0', '')) ?? 0;
        rec['commitment_count'] =
            int.tryParse(cell(13).replaceAll('.0', '')) ?? 0;
        rec['commitment_status'] = cell(14).isNotEmpty ? cell(14) : 'لا يوجد';
        rec['commitment_reason'] = cell(15);
        rec['session_label'] = detectedDateLabel;

        final bool changed = (newUnj - oldUnj).abs() > 0.001 ||
            (newJus - oldJus).abs() > 0.001 ||
            newConsec != oldConsec ||
            newTardy != oldTardy;

        if (changed) {
          rec['manual_base_unj'] = newUnj;
          rec['manual_base_jus'] = newJus;
          appendHistoryEntry(
            rec,
            source: 'استيراد إكسل المواظبة والسلوك ($detectedDateLabel)',
            oldUnj: oldUnj,
            newUnj: newUnj,
            oldJus: oldJus,
            newJus: newJus,
            note: cell(15),
            timestamp: nowStamp,
          );
          modifiedCount++;
        } else if ((rec['updated_at'] ?? '').toString().isEmpty) {
          rec['updated_at'] = cell(17).isNotEmpty ? cell(17) : nowStamp;
        }

        records[code] = rec;
        importedCount++;
      }
    }

    if (importedCount > 0) {
      lastUpdatedLabel = modifiedCount > 0
          ? '$detectedDateLabel | آخر تعديل: $nowStamp ($modifiedCount تلميذ)'
          : lastUpdatedLabel;
      await saveToStorage(schoolCode);
    }
    return importedCount;
  }
}
