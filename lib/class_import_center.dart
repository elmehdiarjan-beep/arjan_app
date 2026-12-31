part of 'main.dart';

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
  String _subjectModelsStatus = 'لم يتم الاستيراد بعد';
  String _agendaStatus = 'لم يتم الاستيراد بعد';
  String _monthlyAbsenceStatus = 'لم يتم الاستيراد بعد';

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
      String content = _decodeCsvBytesSmart(bytes);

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
          String cell =
              row[i].toString().replaceAll('"', '').replaceAll("'", '').trim();

          // التحقق هل الحقل يطابق صيغة كود مسار (حرف يتبعه أرقام)
          if (cell.length >= 8 &&
              RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(cell)) {
            code = cell;

            // 🟢 القن السري في ملفات مسار يكون دائما هو آخر حقل مملوء في السطر
            for (int j = row.length - 1; j > i; j--) {
              String passCell = row[j]
                  .toString()
                  .replaceAll('"', '')
                  .replaceAll("'", '')
                  .trim();
              if (passCell.isNotEmpty) {
                password = passCell;
                break; // وجدنا القن السري، نوقف البحث الخلفي
              }
            }
            break; // وجدنا كود مسار، نوقف البحث في الأعمدة
          }
        }

        if (code.isNotEmpty && password.isNotEmpty) {
          globalTuteursDb[code] ??= {};
          globalTuteursDb[code]!['massar_pass_eleve'] = password;

          var studentIndex =
              globalStudentsData.indexWhere((s) => s['code'] == code);
          if (studentIndex != -1) {
            globalStudentsData[studentIndex]['massar_pass_eleve'] = password;
            matchCount++;
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString(
          'saved_students_db_$storageKey', jsonEncode(globalStudentsData));
      await prefs.setString(
          'saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));

      try {
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
        );
      } catch (_) {}

      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeEleveStatus = '✅ تم الاستيراد ($matchCount تلميذ)';
        }
      });

      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('✅ تم استيراد قن التلاميذ بنجاح ($matchCount تلميذ)')));
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('❌ خطأ في قراءة ملف CSV')));
    }
  }

  Future<void> _importCodeWalyeFile() async {
    if (!_isMasterDevice) return;
    try {
      const XTypeGroup excelGroup = XTypeGroup(
        label: 'Excel Files',
        extensions: <String>['xlsx', 'xls'],
      );
      final XFile? file =
          await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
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

            if (studentName.isNotEmpty &&
                password.isNotEmpty &&
                !studentName.contains('اسم و نسب')) {
              // 🟢 دالة التطابق الذكية والتنبئية (Smart Match)
              bool isSmartMatch(String nameA, String nameB) {
                // 1. تنظيف الحروف المتشابهة
                String clean(String n) => n
                    .replaceAll(RegExp(r'[أإآ]'), 'ا')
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
                return matchingWords >= 2 ||
                    matchingWords == wordsA.length ||
                    matchingWords == wordsB.length;
              }

              var studentIndex = globalStudentsData.indexWhere((s) {
                String dbStudentName = (s['name'] ?? '').toString();
                return isSmartMatch(studentName, dbStudentName);
              });

              if (studentIndex != -1) {
                globalStudentsData[studentIndex]['massar_pass_tuteur'] =
                    password;
                String stCode = (globalStudentsData[studentIndex]['code'] ?? '')
                    .toString()
                    .trim();
                if (stCode.isNotEmpty) {
                  globalTuteursDb[stCode] ??= {};
                  globalTuteursDb[stCode]!['massar_pass_tuteur'] = password;
                }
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
      await prefs.setString(
          'saved_students_db_$storageKey', jsonEncode(globalStudentsData));
      await prefs.setString(
          'saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));

      try {
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
        );
      } catch (_) {}

      // 🟢 تحديث الواجهة بالعلامة والعدد
      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _codeWalyeStatus = '✅ تم الاستيراد ($matchCount ولي أمر)';
        }
      });

      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('✅ تم استيراد قن الأولياء بنجاح ($matchCount ولي)')));
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('❌ خطأ في قراءة ملف إكسل')));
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
      final XFile? file =
          await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);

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
          title: const Text('⚙️ إدارة ملف وأرقام أولياء الأمور',
              style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading:
                    const Icon(Icons.file_upload, color: Color(0xFF38BDF8)),
                title: const Text('استيراد / تحيين ملف جديد (CSV)',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('تجميع واستيراد ملفات الإكسل من الحاسوب',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmAndImportTuteurFiles();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const Icon(Icons.edit_note, color: Color(0xFF34D399)),
                title: const Text('تعديل سريع لأرقام التلميذ 📝',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text(
                    'البحث بالاسم وتعديل هاتف الوصي، الأب، أو الأم مباشرة',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _showQuickPhoneEditSearchDialog();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              // 🟢 زر رادار الأخطاء
              ListTile(
                leading:
                    const Icon(Icons.build_circle, color: Color(0xFFFBBF24)),
                title: const Text('إصلاح الأرقام الخاطئة 🛠️',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text(
                    'رصد وإصلاح الأرقام التي تحتوي على رموز (@) أو ملتصقة',
                    style: TextStyle(color: Colors.grey, fontSize: 11)),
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
    if (digits.length > 15 || (digits.length < 9 && digits.isNotEmpty))
      return true;

    return false;
  }

// 🟢 3. عرض لائحة التلاميذ اللي عندهم أرقام خاطئة لإصلاحها
  void _showMalformedPhonesListDialog() {
    List<dynamic> malformedStudents = globalStudentsData.where((s) {
      return _isMalformed(s['tuteur_phone']?.toString() ?? '') ||
          _isMalformed(s['father_phone']?.toString() ?? '') ||
          _isMalformed(s['mother_phone']?.toString() ?? '');
    }).toList();

    malformedStudents
        .sort((a, b) => (a['class'] ?? '').compareTo(b['class'] ?? ''));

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
              Text('تلاميذ بأرقام خاطئة (${malformedStudents.length})',
                  style:
                      const TextStyle(color: Color(0xFFFBBF24), fontSize: 15)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 400,
            child: malformedStudents.isEmpty
                ? const Center(
                    child: Text(
                        '✅ جميع الأرقام تبدو سليمة ولا توجد أخطاء واضحة.',
                        style: TextStyle(color: Colors.grey, fontSize: 13)))
                : ListView.builder(
                    itemCount: malformedStudents.length,
                    itemBuilder: (c, i) {
                      var st = malformedStudents[i];
                      return Card(
                        color: const Color(0xFF1F2937),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        child: ListTile(
                          title: Text(st['name'] ?? '',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          subtitle: Text(
                              '${st['class']} | مسار: ${st['code']}\nالوصي: ${st['tuteur_phone']}\nالأب: ${st['father_phone']}\nالأم: ${st['mother_phone']}',
                              style: const TextStyle(
                                  color: Color(0xFFF87171),
                                  fontSize: 11,
                                  height: 1.3)),
                          trailing: const Icon(Icons.edit,
                              color: Color(0xFFFDE047), size: 18),
                          isThreeLine: true,
                          onTap: () {
                            Navigator.pop(ctx);
                            _showThreePhonesEditDialog(
                                st); // تفتح نفس نافذة التعديل السريع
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
              title: const Text('🔍 تعديل أرقام هاتف تلميذ',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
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
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 12),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF1F2937),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none),
                      ),
                      onChanged: (val) {
                        setStateDialog(() {
                          String q = val.trim().toLowerCase();
                          if (q.isEmpty) {
                            searchResultsEdit = List.from(globalStudentsData);
                          } else {
                            searchResultsEdit = globalStudentsData.where((s) {
                              String name =
                                  (s['name'] ?? '').toString().toLowerCase();
                              String code =
                                  (s['code'] ?? '').toString().toLowerCase();
                              String cls =
                                  (s['class'] ?? '').toString().toLowerCase();
                              return name.contains(q) ||
                                  code.contains(q) ||
                                  cls.contains(q);
                            }).toList();
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: searchResultsEdit.isEmpty
                          ? const Center(
                              child: Text('لا يوجد تلميذ بهذا الاسم',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12)))
                          : ListView.builder(
                              itemCount: searchResultsEdit.length,
                              itemBuilder: (c, i) {
                                var st = searchResultsEdit[i];
                                return Card(
                                  color: const Color(0xFF1F2937),
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: ListTile(
                                    title: Text(st['name'] ?? '',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold)),
                                    subtitle: Text(
                                        '${st['class']} | ${st['code']}',
                                        style: const TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize: 11)),
                                    trailing: const Icon(Icons.edit,
                                        color: Color(0xFFFDE047), size: 18),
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
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // 🟢 4. نافذة تعديل الأرقام الثلاثة (الوصي، الأب، الأم) وتسجيلها فالمعلقة
  void _showThreePhonesEditDialog(Map<dynamic, dynamic> rawStudent) {
    final student = Map<String, dynamic>.from(rawStudent);
    String code =
    (student['code'] ?? student['massar'] ?? student['cne'] ?? '')
        .toString()
        .trim();
    String tuteurPhone = globalTuteursDb[code]?['tuteur_phone'] ??
        globalTuteursDb[code.toUpperCase()]?['tuteur_phone'] ??
        student['tuteur_phone'] ??
        'غير متوفر';
    String fatherPhone = globalTuteursDb[code]?['father_phone'] ??
        globalTuteursDb[code.toUpperCase()]?['father_phone'] ??
        student['father_phone'] ??
        'غير متوفر';
    String motherPhone = globalTuteursDb[code]?['mother_phone'] ??
        globalTuteursDb[code.toUpperCase()]?['mother_phone'] ??
        student['mother_phone'] ??
        'غير متوفر';

    final tuteurController = TextEditingController(
        text: tuteurPhone == 'غير متوفر' ? '' : tuteurPhone);
    final fatherController = TextEditingController(
        text: fatherPhone == 'غير متوفر' ? '' : fatherPhone);
    final motherController = TextEditingController(
        text: motherPhone == 'غير متوفر' ? '' : motherPhone);

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('📱 تعديل أو حذف أرقام: ${student['name']}',
                  style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 14,
                      fontWeight: FontWeight.bold)),
              Text('القسم: ${student['class']} | رمز مسار: $code',
                  style: const TextStyle(color: Colors.grey, fontSize: 11)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111827),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.orange.withValues(alpha: 0.4)),
                  ),
                  child: const Text(
                    '💡 لحذف رقم خاطئ (ديال شخص آخر): اضغط أيقونة السلة 🗑️ بجانب الرقم ثم اضغط "حفظ" ليُحذف الرقم ويبقى التلميذ في لائحة "معلقة بمسار" حتى إيجاد الرقم الحقيقي.',
                    style: TextStyle(
                        color: Color(0xFFFBBF24), fontSize: 10.5, height: 1.4),
                  ),
                ),
                TextField(
                  controller: tuteurController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: '📞 رقم هاتف الوصي (Tuteur)',
                    labelStyle:
                        const TextStyle(color: Color(0xFF38BDF8), fontSize: 12),
                    suffixIcon: IconButton(
                      tooltip: 'حذف الرقم الخاطئ',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: () => tuteurController.clear(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fatherController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: '👨 رقم هاتف الأب',
                    labelStyle:
                        const TextStyle(color: Color(0xFF34D399), fontSize: 12),
                    suffixIcon: IconButton(
                      tooltip: 'حذف الرقم الخاطئ',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: () => fatherController.clear(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: motherController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: '👩 رقم هاتف الأم',
                    labelStyle:
                        const TextStyle(color: Color(0xFFF472B6), fontSize: 12),
                    suffixIcon: IconButton(
                      tooltip: 'حذف الرقم الخاطئ',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: () => motherController.clear(),
                    ),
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
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              icon: const Icon(Icons.save, size: 16, color: Colors.white),
              label: const Text('حفظ',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              onPressed: () async {
                final String studentCode =
                (student['code'] ?? student['massar'] ?? student['cne'] ?? '')
                    .toString()
                    .trim();
                final String codeUpper = studentCode.toUpperCase();
                final String finalTuteur = tuteurController.text.trim().isEmpty
                    ? 'غير متوفر'
                    : tuteurController.text.trim();
                final String finalFather = fatherController.text.trim().isEmpty
                    ? 'غير متوفر'
                    : fatherController.text.trim();
                final String finalMother = motherController.text.trim().isEmpty
                    ? 'غير متوفر'
                    : motherController.text.trim();

                final bool isWrongDeleted = (tuteurPhone != 'غير متوفر' &&
                    finalTuteur == 'غير متوفر') ||
                    (fatherPhone != 'غير متوفر' &&
                        finalFather == 'غير متوفر') ||
                    (motherPhone != 'غير متوفر' &&
                        finalMother == 'غير متوفر') ||
                    (finalTuteur == 'غير متوفر' &&
                        finalFather == 'غير متوفر' &&
                        finalMother == 'غير متوفر');

                try {
                  final prefs = await SharedPreferences.getInstance();
                  final String schoolCode = (_schoolCode.isNotEmpty
                      ? _schoolCode
                      : (prefs.getString('school_code') ?? 'XYZ'))
                      .trim();
                  final String adminPhone = (_adminPhone.isNotEmpty
                      ? _adminPhone
                      : (prefs.getString('admin_phone') ?? 'ADMIN'))
                      .trim();
                  final String storageKey = '${schoolCode}_$adminPhone';

                  // 1️⃣ تحديث البيانات محلياً في الذاكرة فوراً
                  int mainIndex = globalStudentsData.indexWhere(
                        (s) =>
                    s is Map &&
                        (s['code'] ?? s['massar'] ?? s['cne'] ?? '')
                            .toString()
                            .trim()
                            .toUpperCase() ==
                            codeUpper &&
                        codeUpper.isNotEmpty,
                  );
                  if (mainIndex == -1) {
                    final stName = (student['name'] ?? '').toString().trim();
                    mainIndex = globalStudentsData.indexWhere(
                          (s) =>
                      s is Map &&
                          (s['name'] ?? '').toString().trim() == stName &&
                          stName.isNotEmpty,
                    );
                  }
                  if (mainIndex != -1) {
                    final updatedMap = Map<String, dynamic>.from(
                        globalStudentsData[mainIndex] as Map);
                    updatedMap['tuteur_phone'] = finalTuteur;
                    updatedMap['father_phone'] = finalFather;
                    updatedMap['mother_phone'] = finalMother;
                    globalStudentsData[mainIndex] = updatedMap;
                  }

                  final String dbKey = globalTuteursDb.containsKey(studentCode)
                      ? studentCode
                      : (globalTuteursDb.containsKey(codeUpper)
                      ? codeUpper
                      : studentCode);
                  if (dbKey.isNotEmpty) {
                    globalTuteursDb[dbKey] =
                    Map<String, String>.from(globalTuteursDb[dbKey] ?? {});
                    globalTuteursDb[dbKey]!['tuteur_phone'] = finalTuteur;
                    globalTuteursDb[dbKey]!['father_phone'] = finalFather;
                    globalTuteursDb[dbKey]!['mother_phone'] = finalMother;
                  }

                  // 2️⃣ تحديث لائحة "معلقة بمسار" بدون تكرار
                  globalPendingMassarEdits.removeWhere(
                        (item) =>
                    (item['code'] ?? item['massar'] ?? '')
                        .toString()
                        .trim()
                        .toUpperCase() ==
                        codeUpper,
                  );
                  globalPendingMassarEdits.add({
                    'code': studentCode,
                    'name': student['name'] ?? '',
                    'class': student['class'] ?? '',
                    'tuteur_phone': finalTuteur,
                    'father_phone': finalFather,
                    'mother_phone': finalMother,
                    'status': isWrongDeleted
                        ? 'حذف رقم خاطئ - في انتظار الرقم الحقيقي'
                        : 'تعديل رقم',
                    'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  });

                  // 3️⃣ الحفظ المحلي الفوري بكل المفاتيح المتوافقة مع بوابة أولياء الأمور ولوحة القيادة
                  final String encodedStudents = jsonEncode(globalStudentsData);
                  final String encodedTuteurs = jsonEncode(globalTuteursDb);
                  final String encodedPending =
                  jsonEncode(globalPendingMassarEdits);
                  await prefs.setString(
                      'saved_students_db_$storageKey', encodedStudents);
                  await prefs.setString(
                      'saved_students_db_${schoolCode}_', encodedStudents);
                  await prefs.setString(
                      'saved_tuteurs_db_$storageKey', encodedTuteurs);
                  await prefs.setString(
                      'saved_tuteurs_db_${schoolCode}_', encodedTuteurs);
                  await prefs.setString(
                      'saved_pending_massar_$storageKey', encodedPending);
                  await prefs.setString(
                      'saved_pending_massar_${schoolCode}_', encodedPending);
                  await prefs.setString(
                      'saved_pending_massar_$schoolCode', encodedPending);
                  await prefs.setString(
                      'backup_pending_massar_$schoolCode', encodedPending);

                  // 4️⃣ إغلاق النافذة وإظهار التأكيد فوراً بدون انتظار الشبكة
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isWrongDeleted
                            ? '🗑️ تم حذف الرقم الخاطئ وحفظ التلميذ في لائحة "معلقة بمسار"'
                            : '✅ تم حفظ وتحديث الأرقام وإدراجها في "معلقة بمسار" فوراً'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }

                  // 5️⃣ المزامنة السحابية في الخلفية بمهلة زمنية آمنة
                  if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
                    final String adminName =
                        prefs.getString('admin_name') ?? 'الإدارة';
                    final String editDocId = studentCode.isNotEmpty
                        ? studentCode
                        : 'EDIT_${DateTime.now().millisecondsSinceEpoch}';
                    try {
                      await Future.wait([
                        FirebaseFirestore.instance
                            .collection('schools')
                            .doc(schoolCode)
                            .collection('phone_edits')
                            .doc(editDocId)
                            .set({
                          'code': studentCode,
                          'name': (student['name'] ?? '').toString(),
                          'class': (student['class'] ?? '').toString(),
                          'tuteur_phone': finalTuteur,
                          'father_phone': finalFather,
                          'mother_phone': finalMother,
                          'author': adminName,
                          'updated_at': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true)),
                        FirebaseFirestore.instance
                            .collection('schools')
                            .doc(schoolCode)
                            .collection('archive')
                            .doc('pending_massar')
                            .set({
                          'items': globalPendingMassarEdits,
                          'updated_at': FieldValue.serverTimestamp(),
                        }),
                        FirebaseFirestore.instance
                            .collection('schools')
                            .doc(schoolCode)
                            .set({
                          'pending_massar': globalPendingMassarEdits,
                          'updated_at': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true)),
                      ]).timeout(const Duration(seconds: 6));
                    } catch (_) {}
                    unawaited(() async {
                      try {
                        await ScalableSchoolCloudService.uploadBaseDataInChunks(
                          schoolCode: schoolCode,
                          schoolName: _schoolName,
                          regionInfo: _regionInfo,
                          students: globalStudentsData,
                          tuteurs: globalTuteursDb,
                          teachers: globalProfsRows,
                          timetable: globalTimetableRows,
                          notes: globalNotesRows,
                        ).timeout(const Duration(seconds: 12));
                      } catch (_) {}
                    }());
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                          content: Text('❌ حدث خطأ أثناء الحفظ: $e'),
                          backgroundColor: Colors.red),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confirmAndImportTuteurFiles() {
    if (!_isMasterDevice) return;
    showDialog(
        context: context,
        builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📁 تأكيد تحميل الأولياء',
                  style: TextStyle(color: Color(0xFFFDE047))),
              content: const Text('هل أنت متأكد أنك تريد تحميل ملف الأولياء؟',
                  style: TextStyle(color: Colors.white)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('إغلاق')),
                ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _importMultipleTuteurFiles();
                    },
                    child: const Text('تأكيد التحميل')),
              ],
            )));
  }

  void _showStudentsFileOptionsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('🎓 إدارة ملف التلاميذ وحركيتهم',
              style: TextStyle(
                  color: Color(0xFF34D399),
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.groups, color: Color(0xFF34D399)),
                title: const Text('1. ملف التلاميذ (الأساسي)',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: Text(
                    'المخزن حالياً: ${globalStudentsData.length} تلميذ',
                    style: const TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmAndImportEleveFile();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const Icon(Icons.login, color: Color(0xFF38BDF8)),
                title: const Text('2. التلاميذ الوافدين (مسار ListEleveRecus)',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: Text(
                    'المخزن حالياً: ${StudentMobilityStore.incomingStudents.length} وافد (مربوط بحركية التلاميذ)',
                    style: const TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () async {
                  Navigator.pop(ctx);
                  setState(() => _isLoading = true);
                  try {
                    final res = await StudentMobilityStore.importMassarFiles(
                      schoolCode: _schoolCode,
                      forceIncoming: true,
                    );
                    if (!res.cancelled && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(
                            '✅ تم استيراد ${res.incomingAdded} تلميذ وافد وربطهم بمجلد حركية التلاميذ'),
                        backgroundColor: Colors.green,
                      ));
                    }
                  } finally {
                    if (mounted) setState(() => _isLoading = false);
                  }
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const Icon(Icons.logout, color: Color(0xFFF59E0B)),
                title: const Text(
                    '3. التلاميذ المغادرين (مسار ListElevePartant)',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: Text(
                    'المخزن حالياً: ${StudentMobilityStore.outgoingStudents.length} مغادر (مربوط بحركية التلاميذ)',
                    style: const TextStyle(color: Colors.grey, fontSize: 11)),
                onTap: () async {
                  Navigator.pop(ctx);
                  setState(() => _isLoading = true);
                  try {
                    final res = await StudentMobilityStore.importMassarFiles(
                      schoolCode: _schoolCode,
                      forceIncoming: false,
                    );
                    if (!res.cancelled && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(
                            '✅ تم استيراد ${res.outgoingAdded} تلميذ مغادر وربطهم بمجلد حركية التلاميذ'),
                        backgroundColor: Colors.green,
                      ));
                    }
                  } finally {
                    if (mounted) setState(() => _isLoading = false);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey))),
          ],
        ),
      ),
    );
  }

  bool _isLiteraryClass(String clsRaw) {
    final cls = clsRaw.toUpperCase().replaceAll(' ', '');
    return cls.contains('SH') ||
        cls.contains('TCL') ||
        cls.contains('TCA') ||
        cls.contains('LSH') ||
        cls.contains('1BACL') ||
        cls.contains('2BACL') ||
        cls.contains('1L') ||
        cls.contains('2L');
  }

  void _showSubjectModelsByStreamDialog() {
    List<String> extractSubjectsForStream(bool isLiterature) {
      final set = <String>{};
      for (final n in globalNotesRows) {
        if (n is! Map) continue;
        final cls = (n['class'] ?? '').toString();
        final subj = (n['subject'] ?? '').toString().trim();
        if (subj.isEmpty) continue;
        if (_isLiteraryClass(cls) == isLiterature) set.add(subj);
      }
      if (set.isEmpty) {
        if (isLiterature) {
          set.addAll([
            'اللغة العربية',
            'اللغة الفرنسية',
            'الاجتماعيات',
            'الرياضيات',
            'علوم الحياة والأرض',
            'التربية الإسلامية',
            'الفلسفة',
            'المعلوميات',
            'التربية البدنية',
          ]);
        } else {
          set.addAll([
            'اللغة العربية',
            'اللغة الفرنسية',
            'اللغة الإنجليزية',
            'الاجتماعيات',
            'الرياضيات',
            'علوم الحياة والأرض',
            'الفيزياء والكيمياء',
            'التربية الإسلامية',
            'المعلوميات',
            'الفلسفة',
            'التربية البدنية',
          ]);
        }
      }
      final list = set.toList()..sort();
      return list;
    }

    final litSubjects = extractSubjectsForStream(true);
    final sciSubjects = extractSubjectsForStream(false);

    showDialog(
      context: context,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text(
              '📋 نموذج ورقة التنقيط حسب الشعبة',
              style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 15,
                  fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 490,
              height: 440,
              child: Column(
                children: [
                  const TabBar(
                    labelColor: Color(0xFFFDE047),
                    unselectedLabelColor: Colors.white60,
                    indicatorColor: Color(0xFFFDE047),
                    tabs: [
                      Tab(text: 'شعبة الآداب'),
                      Tab(text: 'شعبة العلوم'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _buildStreamSubjectsList(litSubjects, 'literary', ctx),
                        _buildStreamSubjectsList(
                            sciSubjects, 'scientific', ctx),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _importSubjectModelFiles();
                },
                child: const Text('رفع متعدد (دفعة واحدة)',
                    style: TextStyle(color: Color(0xFF38BDF8))),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStreamSubjectsList(
      List<String> subjects, String streamKey, BuildContext ctx) {
    return ListView.builder(
      itemCount: subjects.length,
      itemBuilder: (c, i) {
        final subj = subjects[i];
        final matchedModels = globalSubjectModels.where((m) {
          if (m is! Map) return false;
          final ms = (m['subject'] ?? '').toString().trim();
          final mStream = (m['stream'] ?? '').toString().trim();
          final mCls = (m['class'] ?? '').toString().trim();
          final bool streamMatches = mStream.isEmpty
              ? (mCls.isEmpty ||
                  (_isLiteraryClass(mCls) == (streamKey == 'literary')))
              : mStream == streamKey;
          return streamMatches &&
              (_normArKey(ms) == _normArKey(subj) ||
                  _areSubjectsMatching(ms, subj));
        }).toList();
        final uploaded = matchedModels.isNotEmpty;
        final subtitleText = uploaded
            ? 'تم رفع (${matchedModels.length}) نموذج — أنشطة: ${matchedModels.first['has_activities'] == true ? "نعم" : "لا"} | فروض: ${matchedModels.first['num_exams'] ?? 4}'
            : 'اضغط لرفع ملف Excel (.xlsx) الخاص بمسار';

        return ListTile(
          dense: true,
          leading: Icon(
            uploaded ? Icons.check_circle : Icons.upload_file,
            color: uploaded ? const Color(0xFF34D399) : const Color(0xFFF59E0B),
            size: 20,
          ),
          title: Text(subj,
              style: const TextStyle(color: Colors.white, fontSize: 12.5)),
          subtitle: Text(
            subtitleText,
            style: TextStyle(
                color: uploaded ? const Color(0xFF34D399) : Colors.grey,
                fontSize: 10.5),
          ),
          trailing: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  uploaded ? const Color(0xFF059669) : const Color(0xFF2563EB),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 28),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _importSubjectModelFiles(
                expectedSubject: subj,
                expectedStream: streamKey,
              );
            },
            child: const Text('رفع Excel',
                style: TextStyle(color: Colors.white, fontSize: 10.5)),
          ),
        );
      },
    );
  }

  void _confirmAndImportEleveFile() {
    if (!_isMasterDevice) return;
    showDialog(
        context: context,
        builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📁 تأكيد تحميل التلاميذ',
                  style: TextStyle(color: Color(0xFFFDE047))),
              content: const Text('هل أنت متأكد أنك تريد تحميل ملف التلاميذ؟',
                  style: TextStyle(color: Colors.white)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('إغلاق')),
                ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _importEleveFile();
                    },
                    child: const Text('تأكيد التحميل')),
              ],
            )));
  }

  Future<void> _confirmAndClearData() async {
    if (!_isMasterDevice) return;
    final prefs = await SharedPreferences.getInstance();
    String expectedPin = prefs.getString('delete_pin_$_schoolCode') ?? '';
    if (expectedPin.isEmpty && _schoolCode.isNotEmpty) {
      try {
        final secDoc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(_schoolCode)
            .collection('settings')
            .doc('security')
            .get();
        expectedPin = (secDoc.data()?['delete_pin'] ?? '').toString().trim();
        if (expectedPin.isNotEmpty) {
          await prefs.setString('delete_pin_$_schoolCode', expectedPin);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    if (expectedPin.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '🔐 المرجو أولاً تعيين "الرقم السري لمسح بيانات المؤسسة" من بوابة الإعدادات.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final pinCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('⚠️ تأكيد المسح الإجباري الكامل',
              style: TextStyle(color: Color(0xFFFDE047))),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'سيتم حذف جميع بيانات المؤسسة (التلاميذ، الأولياء، الأساتذة، استعمال الزمن، النقط) محلياً وسحابياً بشكل نهائي.\nأدخل الرقم السري للمتابعة:',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'الرقم السري للحذف',
                  filled: true,
                  fillColor: Color(0xFF111827),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626)),
              onPressed: () {
                if (pinCtrl.text.trim() != expectedPin) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                        content: Text('❌ الرقم السري غير صحيح!'),
                        backgroundColor: Colors.red),
                  );
                  return;
                }
                Navigator.of(ctx).pop();
                _clearData();
              },
              child: const Text('تأكيد المسح النهائي',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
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

    // 🟢 1. جلب تلقائي شامل لجميع البيانات المقسمة بدون حدود من Firestore
    try {
      final partitioned =
          await ScalableSchoolCloudService.loadAllBaseDataPartitioned(
              _schoolCode);
      if (partitioned is Map && partitioned.isNotEmpty) {
        final data = Map<String, dynamic>.from(partitioned['meta'] ?? {});

        if (data['school_name'] != null &&
            data['school_name'].toString().trim().isNotEmpty) {
          _schoolName = data['school_name'].toString();
          await prefs.setString('saved_school_name', _schoolName);
        }
        if (data['region'] != null) {
          _regionInfo = data['region'].toString();
          await prefs.setString('saved_region_info', _regionInfo);
        }

        final stList = List<dynamic>.from(partitioned['students'] ?? []);
        if (stList.isNotEmpty) {
          globalStudentsData = stList;
          await prefs.setString(
              'saved_students_db_$storageKey', jsonEncode(globalStudentsData));
        }
        final tutMap = Map<String, dynamic>.from(partitioned['tuteurs'] ?? {});
        if (tutMap.isNotEmpty) {
          globalTuteursDb = tutMap
              .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
          await prefs.setString(
              'saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
        }
        final trList = List<dynamic>.from(partitioned['teachers'] ?? []);
        if (trList.isNotEmpty) {
          globalProfsRows = trList;
          await prefs.setString(
              'saved_teachers_data', jsonEncode(globalProfsRows));
        }
        final ttList = List<dynamic>.from(partitioned['timetable'] ?? []);
        if (ttList.isNotEmpty) {
          globalTimetableRows = ttList;
          await prefs.setString(
              'saved_timetable_data', jsonEncode(globalTimetableRows));
        }
        final ntList = List<dynamic>.from(partitioned['notes'] ?? []);
        if (ntList.isNotEmpty) {
          globalNotesRows = ntList;
          await prefs.setString(
              'saved_notes_data_$storageKey', jsonEncode(globalNotesRows));
        }
        final maList = List<dynamic>.from(partitioned['monthly_absence'] ?? []);
        if (maList.isNotEmpty) {
          globalMonthlyAbsenceRows = maList;
          await prefs.setString('saved_monthly_absence_data_$storageKey',
              jsonEncode(globalMonthlyAbsenceRows));
        }
        try {
          final smDoc = await FirebaseFirestore.instance
              .collection('schools')
              .doc(_schoolCode)
              .collection('base_data')
              .doc('subject_models')
              .get();
          if (smDoc.exists && smDoc.data()?['rows'] != null) {
            globalSubjectModels = List<dynamic>.from(smDoc.data()!['rows']);
            await prefs.setString('saved_subject_models_$storageKey',
                jsonEncode(globalSubjectModels));
          } else if (data['subject_models_db'] != null) {
            globalSubjectModels = List<dynamic>.from(data['subject_models_db']);
            await prefs.setString('saved_subject_models_$storageKey',
                jsonEncode(globalSubjectModels));
          }
        } catch (_) {}
        if (data['pending_massar'] != null) {
          globalPendingMassarEdits = List<dynamic>.from(data['pending_massar']);
          await prefs.setString('saved_pending_massar_$storageKey',
              jsonEncode(globalPendingMassarEdits));
        }
        try {
          final pendingDoc = await FirebaseFirestore.instance
              .collection('schools')
              .doc(_schoolCode)
              .collection('archive')
              .doc('pending_massar')
              .get();
          if (pendingDoc.exists && pendingDoc.data()?['items'] is List) {
            final cloudPending =
            List<dynamic>.from(pendingDoc.data()!['items']);
            if (cloudPending.isNotEmpty) {
              globalPendingMassarEdits = cloudPending;
              await prefs.setString('saved_pending_massar_$storageKey',
                  jsonEncode(globalPendingMassarEdits));
            }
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
            final eCode = (ed['code'] ?? d.id).toString().trim().toUpperCase();
            if (eCode.isEmpty) continue;
            final idx = globalStudentsData.indexWhere((s) =>
            s is Map &&
                (s['code'] ?? '').toString().trim().toUpperCase() == eCode);
            if (idx != -1) {
              final st =
              Map<String, dynamic>.from(globalStudentsData[idx] as Map);
              if (ed['tuteur_phone'] != null) {
                st['tuteur_phone'] = ed['tuteur_phone'];
              }
              if (ed['father_phone'] != null) {
                st['father_phone'] = ed['father_phone'];
              }
              if (ed['mother_phone'] != null) {
                st['mother_phone'] = ed['mother_phone'];
              }
              globalStudentsData[idx] = st;
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      // 🟢 2. في حالة غياب الأنترنيت يتم الاعتماد على التخزين المحلي
      String? studentsJson = prefs.getString('saved_students_db_$storageKey');
      if (studentsJson != null) globalStudentsData = jsonDecode(studentsJson);

      String? tuteursJson = prefs.getString('saved_tuteurs_db_$storageKey');
      if (tuteursJson != null) {
        var decoded = jsonDecode(tuteursJson) as Map<String, dynamic>;
        globalTuteursDb = decoded
            .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
      }

      String? teachersJson = prefs.getString('saved_teachers_data');
      if (teachersJson != null) globalProfsRows = jsonDecode(teachersJson);

      String? timetableJson = prefs.getString('saved_timetable_data');
      if (timetableJson != null)
        globalTimetableRows = jsonDecode(timetableJson);

      String? notesJson = prefs.getString('saved_notes_data_$storageKey');
      if (notesJson != null) globalNotesRows = jsonDecode(notesJson);

      String? modelsJson = prefs.getString('saved_subject_models_$storageKey');
      if (modelsJson != null) globalSubjectModels = jsonDecode(modelsJson);

      String? monthlyAbsJson =
          prefs.getString('saved_monthly_absence_data_$storageKey');
      if (monthlyAbsJson != null)
        globalMonthlyAbsenceRows = jsonDecode(monthlyAbsJson);
    }

    await ConductBehaviorManager.loadFromStorage(_schoolCode);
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
        if (s['massar_pass_eleve'] != null &&
            s['massar_pass_eleve'] != 'XXXXX') {
          codeEleveCount++;
        }
        if (s['massar_pass_tuteur'] != null &&
            s['massar_pass_tuteur'] != 'XXXXX') {
          codeWalyeCount++;
        }
      }
    }
    if (globalNotesRows.isNotEmpty) {
      _notesStatus = '✅ تم استيراد النقط (${globalNotesRows.length})';

      // 💡 الكود الجديد: توزيع النقط المحفوظة مسبقاً على أزرار المسالك في الواجهة
      Map<String, int> trackCounts = {};
      for (var note in globalNotesRows) {
        String cls =
            (note['class'] ?? '').toString().replaceAll(' ', '').toUpperCase();
        String trackKey = '';

        // 🟢 إضافة التثبت من الجذع المشترك العلمي (tc_sci) ليتعرف النظام على ملفاته المستوردة سحابياً
        if (cls.contains('TCS') ||
            cls.contains('TCSF') ||
            (cls.contains('جذع') && cls.contains('علوم'))) {
          trackKey = 'tc_sci';
        } else if (cls.contains('TCL') ||
            cls.contains('TCA') ||
            (cls.contains('جذع') && cls.contains('آداب'))) {
          trackKey = 'tc_lit';
        } else if (cls.contains('1BACSE') ||
            cls.contains('1SE') ||
            cls.contains('1EX')) {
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
        } else if (cls.contains('2BACL') ||
            cls.contains('2L') ||
            cls.contains('2BACSHF')) {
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
      if (globalSubjectModels.isNotEmpty) {
        _subjectModelsStatus =
            '✅ نماذج أوراق التنقيط (${globalSubjectModels.length})';
      }
      if (globalMonthlyAbsenceRows.isNotEmpty) {
        _monthlyAbsenceStatus =
            '✅ تم الاستيراد (${globalMonthlyAbsenceRows.length} سجل)';
      }
    });

    SchoolAgendaService.loadCustomExams().then((list) {
      if (mounted && list.isNotEmpty) {
        setState(() {
          _agendaStatus = '✅ جدولة الفروض محملة (${list.length} أسبوع)';
        });
      }
    });
  }

  void _importTeachersFile() {
    if (globalTimetableRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '⚠️ يجب إدخال ملف استعمال الزمن أولاً لاستخراج الأسماء والمواد!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    Map<String, String> extractedTeachers = {};
    for (var row in globalTimetableRows) {
      String teacher =
          (row['teacher'] ?? row['Teachers'] ?? row['اسم الاستاذ'] ?? '')
              .toString()
              .trim();
      String subject =
          (row['subject'] ?? row['Subject'] ?? row['المادة المدرسة'] ?? '')
              .toString()
              .trim();

      if (teacher.isNotEmpty &&
          teacher != 'null' &&
          !extractedTeachers.containsKey(teacher)) {
        extractedTeachers[teacher] = subject.isNotEmpty ? subject : 'غير محدد';
      }
    }

    if (extractedTeachers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '⚠️ لم يتم العثور على أي أساتذة في ملف استعمال الزمن الحالي.'),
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
        (p) =>
            (p['اسم الاستاذ'] ?? p['name'] ?? '').toString().trim() == teacher,
        orElse: () => {},
      );
      if (existingProf.isNotEmpty) {
        existingPhone =
            existingProf['رقم الهاتف'] ?? existingProf['phone'] ?? '';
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
                        const Text('📋 جدول أرقام هاتف الأساتذة',
                            style: TextStyle(
                                color: Color(0xFFFDE047), fontSize: 16)),
                        Text('(${teachersMap.length} أستاذ)',
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 1. خانة البحث
                    TextField(
                      controller: searchController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: '🔍 ابحث باسم الأستاذ أو المادة...',
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 11),
                        prefixIcon: const Icon(Icons.search,
                            color: Color(0xFF38BDF8), size: 18),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                      ),
                      onChanged: (query) {
                        setStateDialog(() {
                          String q = query.trim().toLowerCase();
                          if (q.isEmpty) {
                            filteredTeachersKeys = teachersMap.keys.toList();
                          } else {
                            filteredTeachersKeys =
                                teachersMap.keys.where((teacher) {
                              String name = teacher.toLowerCase();
                              String subject =
                                  (teachersMap[teacher] ?? '').toLowerCase();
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
                              sheet.cell(CellIndex.indexByString("A1")).value =
                                  TextCellValue("اسم الاستاذ");
                              sheet.cell(CellIndex.indexByString("B1")).value =
                                  TextCellValue("المادة المدرسة");
                              sheet.cell(CellIndex.indexByString("C1")).value =
                                  TextCellValue("رقم الهاتف");

                              sheet.cell(CellIndex.indexByString("F1")).value =
                                  TextCellValue("المهمة");
                              sheet.cell(CellIndex.indexByString("G1")).value =
                                  TextCellValue("رقم الهاتف");

                              // ملء بيانات الأساتذة
                              int rowIndex = 2;
                              teachersMap.forEach((teacher, subject) {
                                sheet
                                    .cell(CellIndex.indexByString("A$rowIndex"))
                                    .value = TextCellValue(teacher);
                                sheet
                                    .cell(CellIndex.indexByString("B$rowIndex"))
                                    .value = TextCellValue(subject);
                                rowIndex++;
                              });

                              // ملء مهام الإدارة الثابتة
                              List<String> admins = [
                                'المدير',
                                'الناظر',
                                'الحارس العام 1',
                                'الحارس العام 2',
                                'مساعد الحارس العام 1',
                                'مساعد الحارس العام 2',
                                'المقتصد',
                                'الكاتب',
                                'محضر المختبر',
                                'الأمن الداخلي 1',
                                'الأمن الداخلي 2'
                              ];
                              int adminRow = 2;
                              for (var admin in admins) {
                                sheet
                                    .cell(CellIndex.indexByString("F$adminRow"))
                                    .value = TextCellValue(admin);
                                adminRow++;
                              }

                              var fileBytes = excel.save();
                              if (fileBytes != null) {
                                try {
                                  // الحفظ في مسار التنزيلات (Downloads)
                                  String path = Platform.isWindows
                                      ? 'C:\\Users\\Public\\Downloads\\liste_cadres.xlsx'
                                      : 'liste_cadres.xlsx';
                                  File(path)
                                    ..createSync(recursive: true)
                                    ..writeAsBytesSync(fileBytes);

                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                            content: Text(
                                                '✅ تم تصدير الملف بنجاح: $path'),
                                            backgroundColor: Colors.green));
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                '❌ خطأ في الحفظ، تأكد من الصلاحيات'),
                                            backgroundColor: Colors.red));
                                  }
                                }
                              }
                            },
                            icon: const Icon(Icons.download,
                                size: 14, color: Colors.white),
                            label: const Text('تصدير القالب',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFD97706),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6)),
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
                                Uint8List bytes =
                                    await fileResult.readAsBytes();
                                var excel = Excel.decodeBytes(bytes);
                                int matchedCount = 0;

                                for (var table in excel.tables.keys) {
                                  var sheet = excel.tables[table];
                                  if (sheet == null) continue;

                                  for (int i = 0; i < sheet.rows.length; i++) {
                                    var row = sheet.rows[i];
                                    if (row.length < 2) continue;

                                    String excelTeacher =
                                        row[0]?.value?.toString().trim() ?? '';
                                    String excelPhone = '';

                                    for (int c = 1; c < row.length; c++) {
                                      String val =
                                          row[c]?.value?.toString().trim() ??
                                              '';
                                      if (val.startsWith('0') ||
                                          (val.length >= 9 &&
                                              double.tryParse(val) != null)) {
                                        excelPhone = val;
                                        if (excelPhone.endsWith('.0')) {
                                          excelPhone = excelPhone.substring(
                                              0, excelPhone.length - 2);
                                        }
                                        break;
                                      }
                                    }

                                    if (excelTeacher.isNotEmpty &&
                                        phoneControllers
                                            .containsKey(excelTeacher) &&
                                        excelPhone.isNotEmpty) {
                                      phoneControllers[excelTeacher]!.text =
                                          excelPhone;
                                      matchedCount++;
                                    }
                                  }
                                }
                                setStateDialog(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              '✅ تم مطابقة واستيراد $matchedCount رقم هاتف بنجاح!'),
                                          backgroundColor: Colors.green));
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content:
                                              Text('❌ خطأ في قراءة ملف إكسل'),
                                          backgroundColor: Colors.red));
                                }
                              }
                            },
                            icon: const Icon(Icons.file_upload,
                                size: 14, color: Colors.white),
                            label: const Text('استيراد الأرقام',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6)),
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
                                child: Text(teacherName,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13)),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(subjectName,
                                    style: const TextStyle(
                                        color: Color(0xFF38BDF8),
                                        fontSize: 12)),
                              ),
                              Expanded(
                                flex: 4,
                                child: TextField(
                                  controller: phoneControllers[teacherName],
                                  keyboardType: TextInputType.phone,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12),
                                  decoration: InputDecoration(
                                    hintText: 'أدخل رقم الهاتف...',
                                    hintStyle: const TextStyle(
                                        color: Colors.grey, fontSize: 10),
                                    filled: true,
                                    fillColor: const Color(0xFF111827),
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6)),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 8),
                                  ),
                                  onTap: () {
                                    if (phoneControllers[teacherName]!.text ==
                                        'غير متوفر') {
                                      phoneControllers[teacherName]!.clear();
                                    }
                                  },
                                  onEditingComplete: () {
                                    if (phoneControllers[teacherName]!
                                        .text
                                        .trim()
                                        .isEmpty) {
                                      phoneControllers[teacherName]!.text =
                                          'غير متوفر';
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
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () async {
                      // 🟢 1. اجتثاث القائمة القديمة للأساتذة بالكامل
                      globalProfsRows.clear();
                      phoneControllers.forEach((teacher, controller) {
                        globalProfsRows.add({
                          'اسم الاستاذ': teacher,
                          'المادة المدرسة': teachersMap[teacher],
                          'رقم الهاتف': controller.text.trim().isNotEmpty
                              ? controller.text.trim()
                              : 'غير متوفر',
                        });
                      });

                      // 🟢 2. الحفظ المحلي والسحابي المباشر فـ Firestore
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString(
                          'saved_teachers_data', jsonEncode(globalProfsRows));

                      if (_schoolCode.isNotEmpty) {
                        await ScalableSchoolCloudService.uploadBaseDataInChunks(
                          schoolCode: _schoolCode,
                          schoolName: _schoolName,
                          regionInfo: _regionInfo,
                          students: globalStudentsData,
                          tuteurs: globalTuteursDb,
                          teachers: globalProfsRows,
                          timetable: globalTimetableRows,
                          notes: globalNotesRows,
                        );
                      }

                      setState(() {
                        _profStatus = '✅ الأساتذة (${globalProfsRows.length})';
                      });
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text(
                                '✅ تم استبدال وتحديث أرقام الأساتذة محلياً وسحابياً!'),
                            backgroundColor: Colors.green),
                      );
                    },
                    icon: const Icon(Icons.save, size: 16, color: Colors.white),
                    label: const Text('حفظ وإغلاق',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF15803D)),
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
      final normalizedLines = csvString
          .split(RegExp(r'\r\n|\n|\r'))
          .map((line) {
            String l = line.trim();
            if (l.startsWith('"') && l.endsWith('"') && l.contains('","')) {
              l = l.substring(1, l.length - 1).replaceAll('""', '"');
            }
            return l;
          })
          .where((l) => l.isNotEmpty)
          .join('\n');

      List<List<dynamic>> rows = const CsvToListConverter(
        fieldDelimiter: ',',
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(normalizedLines);

      if (rows.isEmpty) return;

      List headers =
          rows[0].map((e) => e.toString().replaceAll('"', '').trim()).toList();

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

      // 🟢 1. استبدال استعمال الزمن فقط دون المساس بالنقط أو نماذج التنقيط
      globalTimetableRows.clear();
      globalTimetableRows = List.from(parsedTimetable);

      // 🟢 2. التخزين المحلي وفي Firestore سحابياً في نفس الوقت
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'saved_timetable_data', jsonEncode(globalTimetableRows));

      if (_schoolCode.isNotEmpty) {
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
        );
      }

      DocumentPrewarmService.schedulePrewarm(force: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ تم استبدال وتحديث استعمال الزمن محلياً وسحابياً (${globalTimetableRows.length} حصة)'),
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
      int detectedExamNumber = 1;
      Map<int, String> subjectColumns = {}; // خريطة: مؤشر العمود -> اسم المادة
      int classColumnIndex = -1; // مؤشر عمود القسم إذا كان موجوداً داخل الجدول

      // قائمة التسميات والأعمدة غير المعنية بالنقط المستثناة ديناميكياً
      final List<String> ignoredHeaders = [
        'source.name',
        'ر.ت',
        'رقم التلميذ',
        'رمز مسار',
        'اسم التلميذ',
        'النسب',
        'الاسم',
        'المواظبة',
        'السلوك',
        'المعدل',
        'النتيجة',
        'الرتبة',
        'ملاحظات',
        'الرقم',
        'id',
        'cne',
        'code',
        'القسم',
        'classe',
        'تاريخ',
        'date',
        'عدد التلاميذ',
        'الرقم الوطني',
        'رقم مسار',
        'الاسم والنسب',
        'الاسم والنسبة',
        'nom',
        'prenom',
        'tuteur'
      ];

      for (int i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.isEmpty) continue;

        // كشف رقم الفرض (الفرض الأول / الفرض الثاني)
        final joinedRow = row.map((c) => c.toString()).join(' ');
        if (joinedRow.contains('الفرض الثاني') ||
            joinedRow.contains('فرض 2') ||
            joinedRow.contains('ف2')) {
          detectedExamNumber = 2;
        } else if (joinedRow.contains('الفرض الأول') ||
            joinedRow.contains('فرض 1') ||
            joinedRow.contains('ف1')) {
          detectedExamNumber = 1;
        }

        // 🟢 1. التقاط اسم القسم بدقة من ملف مسار الأصلي (البحث عن "القسم" أو "Classe" فقط واستبعاد كلمة "مستوى")
        for (int j = 0; j < row.length; j++) {
          String cell =
              row[j].toString().replaceAll('"', '').replaceAll("'", '').trim();
          String cellLower = cell.toLowerCase();

          if (cellLower.contains('القسم') || cellLower.contains('classe')) {
            String cleanCell = cell
                .replaceAll(
                    RegExp(r'(القسم|Classe|:|=|\|)', caseSensitive: false), '')
                .trim();
            if (cleanCell.isNotEmpty &&
                !cleanCell.contains('عدد') &&
                !cleanCell.contains('تلميذ') &&
                !cleanCell.contains('مستوى') &&
                !cleanCell.contains('المستوى')) {
              currentClass = cleanCell;
              break;
            }
            for (int k = j + 1; k < row.length && k <= j + 3; k++) {
              String nextVal = row[k]
                  .toString()
                  .replaceAll('"', '')
                  .replaceAll("'", '')
                  .replaceAll(':', '')
                  .trim();
              if (nextVal.isNotEmpty &&
                  !nextVal.toLowerCase().contains('القسم') &&
                  !nextVal.toLowerCase().contains('عدد') &&
                  !nextVal.toLowerCase().contains('مستوى') &&
                  !nextVal.toLowerCase().contains('المستوى')) {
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
            String colHeader = row[colIdx]
                .toString()
                .replaceAll('"', '')
                .replaceAll("'", '')
                .trim();
            String lowerHeader = colHeader.toLowerCase();

            if (lowerHeader == 'القسم' || lowerHeader == 'classe') {
              classColumnIndex = colIdx;
              continue;
            }

            // أي عمود ليس ضمن القائمة المستثناة يُعتبر مادة دراسية مهما كان موقعه
            bool isIgnored = ignoredHeaders.any((ignored) =>
                lowerHeader == ignored || lowerHeader.contains(ignored));
            if (colHeader.isNotEmpty && !isIgnored) {
              subjectColumns[colIdx] = colHeader;
            }
          }
          continue;
        }

        // 🟢 3. التقاط كود مسار التلميذ (حرف + 8 إلى 10 أرقام) من أي خلية بالسطر
        String code = '';
        for (var cell in row) {
          String cellStr =
              cell.toString().replaceAll('"', '').replaceAll("'", '').trim();
          if (cellStr.length >= 8 &&
              RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(cellStr)) {
            code = cellStr;
            break;
          }
        }

        // 🟢 4. استنتاج القسم: إما من عمود القسم المحدد، أو من السطر العلوي، أو بالربط مع قاعدة بيانات التلاميذ
        String studentClass = currentClass;
        if (classColumnIndex != -1 && classColumnIndex < row.length) {
          String cellClass = row[classColumnIndex]
              .toString()
              .replaceAll('"', '')
              .replaceAll("'", '')
              .trim();
          if (cellClass.isNotEmpty &&
              cellClass != 'القسم' &&
              cellClass != 'Classe') {
            studentClass = cellClass;
          }
        }

        if ((studentClass.isEmpty || studentClass == 'غير محدد') &&
            code.isNotEmpty &&
            globalStudentsData.isNotEmpty) {
          var st = globalStudentsData.firstWhere(
            (s) => (s['code'] ?? '').toString().trim() == code,
            orElse: () => {},
          );
          if (st.isNotEmpty) {
            studentClass = (st['class'] ?? '').toString().trim();
          }
        }

        // 🟢 5. استخراج النقط من جميع أعمدة المواد المحددة ديناميكياً
        if (code.isNotEmpty &&
            studentClass.isNotEmpty &&
            subjectColumns.isNotEmpty) {
          subjectColumns.forEach((colIdx, subjName) {
            if (colIdx < row.length) {
              String cellVal = row[colIdx]
                  .toString()
                  .replaceAll('"', '')
                  .replaceAll("'", '')
                  .trim();
              String cleanVal = cellVal.replaceAll(',', '.');
              double? valNum = double.tryParse(cleanVal);

              if (valNum != null && valNum >= 0 && valNum <= 20) {
                parsedNotes.add({
                  'code': code,
                  'class': studentClass,
                  'subject': subjName,
                  'exam_number': detectedExamNumber,
                  'note': cellVal,
                  'imported_at':
                      DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
                });
                matchCount++;
              }
            }
          });
        }
      }

      // 🟢 دمج النقط الجديدة حسب (التلميذ + المادة + رقم الفرض) لحفظ الفرض 1 والفرض 2 معاً دون الكتابة على أحدهما
      for (var newNote in parsedNotes) {
        final newExam = int.tryParse('${newNote['exam_number'] ?? 1}') ?? 1;
        globalNotesRows.removeWhere((oldNote) =>
            (oldNote['code'] ?? '').toString() ==
                (newNote['code'] ?? '').toString() &&
            (oldNote['subject'] ?? '').toString() ==
                (newNote['subject'] ?? '').toString() &&
            (int.tryParse('${oldNote['exam_number'] ?? 1}') ?? 1) == newExam);
        globalNotesRows.add(newNote);
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString(
          'saved_notes_data_$storageKey', jsonEncode(globalNotesRows));

      try {
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
        );
      } catch (_) {}

      setState(() {
        _isLoading = false;
        if (matchCount > 0) {
          _notesStatus =
              '✅ تم استيراد النقط (الإجمالي: ${globalNotesRows.length})';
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
            content: Text(
                '✅ تم استيراد نقط المراقبة المستمرة بنجاح ($matchCount سجل)'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('❌ خطأ في قراءة ملف CSV الخاص بالنقط'),
              backgroundColor: Colors.red),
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
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 15,
                          fontWeight: FontWeight.bold)),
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
                        _buildTrackTile('ملف نقط الجذع المشترك العلمي',
                            'tc_sci', setDialogState),
                        _buildTrackTile(
                            'ملف نقط الجذع المشترك الآداب والعلوم الإنسانية',
                            'tc_lit',
                            setDialogState),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildNotesCategoryGroup(
                      title: '➕ ملف نقط الأولى باكالوريا',
                      color: const Color(0xFFF59E0B),
                      items: [
                        _buildTrackTile('ملف نقط الأولى باكالوريا علوم تجريبية',
                            '1bac_exp', setDialogState),
                        _buildTrackTile('ملف نقط الأولى باكالوريا علوم رياضية',
                            '1bac_math', setDialogState),
                        _buildTrackTile(
                            'ملف نقط الأولى باكالوريا آداب وعلوم إنسانية',
                            '1bac_lit',
                            setDialogState),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildNotesCategoryGroup(
                      title: '➕ ملف نقط الثانية باكالوريا',
                      color: const Color(0xFF10B981),
                      items: [
                        _buildTrackTile(
                            'ملف نقط الثانية باكالوريا علوم فيزيائية',
                            '2bac_pc',
                            setDialogState),
                        _buildTrackTile(
                            'ملف نقط الثانية باكالوريا علوم رياضية أ',
                            '2bac_sma',
                            setDialogState),
                        _buildTrackTile(
                            'ملف نقط الثانية باكالوريا آداب وعلوم إنسانية',
                            '2bac_lit_hum',
                            setDialogState),
                        _buildTrackTile('ملف نقط الثانية باكالوريا آداب',
                            '2bac_lit', setDialogState),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildNotesCategoryGroup(
      {required String title,
      required Color color,
      required List<Widget> items}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: color.withValues(
                alpha: 0.4)), // تم استبدال withOpacity بـ withValues
      ),
      child: ExpansionTile(
        initiallyExpanded: true,
        iconColor: color,
        collapsedIconColor: color,
        title: Text(title,
            style: TextStyle(
                color: color, fontSize: 13, fontWeight: FontWeight.bold)),
        children: items,
      ),
    );
  }

  Widget _buildTrackTile(
      String label, String trackKey, StateSetter setDialogState) {
    String status = _notesTracksStatus[trackKey] ?? 'لم يتم الاستيراد بعد';
    bool isDone = status.contains('✅');

    return ListTile(
      dense: true,
      title: Text(label,
          style: const TextStyle(color: Colors.white, fontSize: 11)),
      subtitle: Text(status,
          style: TextStyle(
              color: isDone ? const Color(0xFF34D399) : Colors.grey,
              fontSize: 10)),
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
          final XFile? file =
              await openFile(acceptedTypeGroups: <XTypeGroup>[csvGroup]);
          if (file != null) {
            await _importNotesFile(file, trackKey: trackKey);
            setDialogState(() {});
          }
        },
        icon: const Icon(Icons.file_upload, size: 12, color: Colors.white),
        label: const Text('استيراد',
            style: TextStyle(color: Colors.white, fontSize: 10)),
        style: ElevatedButton.styleFrom(
          backgroundColor:
              isDone ? const Color(0xFF059669) : const Color(0xFF2563EB),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          minimumSize: const Size(0, 26),
        ),
      ),
    );
  }

  String _extractLevelPrefixForModel(String cls) {
    final up = cls.replaceAll(' ', '').replaceAll('-', '').toUpperCase();
    if (up.startsWith('TCS') || up.startsWith('TCSF')) return 'TCS';
    if (up.startsWith('TCL') || up.startsWith('TCA')) return 'TCL';
    if (up.startsWith('1BACSE') || up.startsWith('1SE')) return '1BACSE';
    if (up.startsWith('1BACSM') || up.startsWith('1SM')) return '1BACSM';
    if (up.startsWith('1BACSH') || up.startsWith('1L')) return '1BACSH';
    if (up.startsWith('2BACSP') || up.startsWith('2PC')) return '2BACSP';
    if (up.startsWith('2BACSM') || up.startsWith('2SM')) return '2BACSM';
    if (up.startsWith('2BACSH')) return '2BACSH';
    if (up.startsWith('2BACL') || up.startsWith('2L')) return '2BACL';
    return up;
  }

  String _normArKey(String s) {
    return s
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  bool _isBinaryXls(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0;
  }

  String _normalizeArabicDigits(String input) {
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    var out = input.replaceAll('٫', '.').replaceAll('٬', '');
    for (int i = 0; i < 10; i++) {
      out = out.replaceAll(ar[i], '$i');
    }
    return out;
  }

  String _extractExcelCellText(dynamic cell) {
    if (cell == null) return '';
    final dynamic v = cell.value;
    if (v == null) return '';
    if (v is IntCellValue) return v.value.toString();
    if (v is DoubleCellValue) {
      final d = v.value;
      if (d == d.roundToDouble() && d.abs() < 1e15) {
        return d.toInt().toString();
      }
      return d.toString();
    }
    if (v is DateCellValue) {
      return '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
    }
    if (v is DateTimeCellValue) {
      return '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
    }
    if (v is FormulaCellValue) {
      return '';
    }
    final s = v.toString().trim();
    if (s == 'null' ||
        s == 'nan' ||
        s.startsWith('FormulaCellValue(') ||
        s.startsWith('=')) {
      return '';
    }
    return s;
  }
  String _decodeXmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    }).replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
  }

  int _excelColLettersToIndex(String ref) {
    final letters = RegExp(r'^[A-Za-z]+').firstMatch(ref)?.group(0) ?? '';
    int idx = 0;
    for (int i = 0; i < letters.length; i++) {
      idx = idx * 26 + (letters.toUpperCase().codeUnitAt(i) - 64);
    }
    return idx - 1;
  }

  Map<String, Uint8List> _unzipBytesPureDart(Uint8List bytes) {
    final out = <String, Uint8List>{};
    final bd = ByteData.sublistView(bytes);

    int eocdOffset = -1;
    final minOffset = (bytes.length - 65557) > 0 ? bytes.length - 65557 : 0;
    for (int i = bytes.length - 22; i >= minOffset; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054B50) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset == -1) return out;

    final cdCount = bd.getUint16(eocdOffset + 10, Endian.little);
    final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);
    int ptr = cdOffset;

    for (int i = 0; i < cdCount && ptr + 46 <= bytes.length; i++) {
      if (bd.getUint32(ptr, Endian.little) != 0x02014B50) break;
      final method = bd.getUint16(ptr + 10, Endian.little);
      final compSize = bd.getUint32(ptr + 20, Endian.little);
      final nameLen = bd.getUint16(ptr + 28, Endian.little);
      final extraLen = bd.getUint16(ptr + 30, Endian.little);
      final commentLen = bd.getUint16(ptr + 32, Endian.little);
      final localOffset = bd.getUint32(ptr + 42, Endian.little);
      final name = utf8.decode(bytes.sublist(ptr + 46, ptr + 46 + nameLen),
          allowMalformed: true);
      ptr += 46 + nameLen + extraLen + commentLen;

      if (localOffset + 30 > bytes.length) continue;
      if (bd.getUint32(localOffset, Endian.little) != 0x04034B50) continue;
      final lNameLen = bd.getUint16(localOffset + 26, Endian.little);
      final lExtraLen = bd.getUint16(localOffset + 28, Endian.little);
      final dataStart = localOffset + 30 + lNameLen + lExtraLen;
      if (dataStart + compSize > bytes.length) continue;

      final compData = bytes.sublist(dataStart, dataStart + compSize);
      try {
        if (method == 0) {
          out[name] = compData;
        } else if (method == 8) {
          out[name] = Uint8List.fromList(ZLibCodec(raw: true).decode(compData));
        }
      } catch (_) {}
    }
    return out;
  }

  /// قراءة ذكية لملف .xlsx: تجرب مكتبة excel أولاً ثم تتحول تلقائياً لقارئ OOXML النقي لملفات مسار
  Map<String, List<List<String>>> _readXlsxSheetsSmart(Uint8List bytes) {
    try {
      final xl = Excel.decodeBytes(bytes);
      final result = <String, List<List<String>>>{};
      for (final k in xl.tables.keys) {
        final sh = xl.tables[k];
        if (sh == null || sh.rows.isEmpty) continue;
        result[k] = sh.rows
            .map((r) => r.map((c) => _extractExcelCellText(c)).toList())
            .toList();
      }
      if (result.isNotEmpty) return result;
    } catch (_) {}

    // Fallback: قارئ XML/ZIP نقي يتجاوز أخطاء "Corrupted Excel file" في ملفات مسار
    final entries = _unzipBytesPureDart(bytes);
    if (entries.isEmpty) {
      throw Exception('تعذر فك ضغط ملف Excel (.xlsx).');
    }

    String readText(String key) {
      final data = entries[key];
      if (data == null) return '';
      return utf8.decode(data, allowMalformed: true);
    }

    // 1. النصوص المشتركة sharedStrings.xml
    final sharedStrings = <String>[];
    final ssXml = readText('xl/sharedStrings.xml');
    if (ssXml.isNotEmpty) {
      final siRegex = RegExp(r'<(?:[\w]+:)?si(?:\s[^>]*)?>([\s\S]*?)</(?:[\w]+:)?si>');
      final tRegex = RegExp(r'<(?:[\w]+:)?t(?:\s[^>]*)?>([\s\S]*?)</(?:[\w]+:)?t>');
      for (final m in siRegex.allMatches(ssXml)) {
        final body = m.group(1)!.replaceAll(
            RegExp(r'<(?:[\w]+:)?rPh(?:\s[^>]*)?>[\s\S]*?</(?:[\w]+:)?rPh>'),
            '');
        final sb = StringBuffer();
        for (final tm in tRegex.allMatches(body)) {
          sb.write(_decodeXmlEntities(tm.group(1)!));
        }
        sharedStrings.add(sb.toString().trim());
      }
    }

    // 2. علاقات الأوراق workbook.xml.rels
    final relMap = <String, String>{};
    final relsXml = readText('xl/_rels/workbook.xml.rels');
    for (final rm in RegExp(r'<Relationship\b([^>]+)/?>').allMatches(relsXml)) {
      final attrs = rm.group(1)!;
      final id = RegExp(r'Id="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      String target =
          RegExp(r'Target="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      if (id.isEmpty || target.isEmpty) continue;
      if (target.startsWith('/')) {
        target = target.substring(1);
      } else if (!target.startsWith('xl/')) {
        target = 'xl/$target';
      }
      relMap[id] = target;
    }

    // 3. قائمة الأوراق المرئية فقط من workbook.xml (تجاهل style / data المخفية)
    final sheetTargets = <MapEntry<String, String>>[];
    final wbXml = readText('xl/workbook.xml');
    for (final sm in RegExp(r'<(?:[\w]+:)?sheet\b([^>]+)/?>').allMatches(wbXml)) {
      final attrs = sm.group(1)!;
      final state =
          RegExp(r'state="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      if (state == 'hidden' || state == 'veryHidden') continue;
      final name = _decodeXmlEntities(
          RegExp(r'name="([^"]+)"').firstMatch(attrs)?.group(1) ?? '');
      final rId = RegExp(r'r:id="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      final target = relMap[rId];
      if (name.isNotEmpty && target != null && entries.containsKey(target)) {
        sheetTargets.add(MapEntry(name, target));
      }
    }

    if (sheetTargets.isEmpty) {
      for (final k in entries.keys) {
        if (k.startsWith('xl/worksheets/sheet') && k.endsWith('.xml')) {
          sheetTargets.add(MapEntry(k.split('/').last, k));
        }
      }
    }

    final result = <String, List<List<String>>>{};
    final rowRegex = RegExp(r'<(?:[\w]+:)?row\b[^>]*>([\s\S]*?)</(?:[\w]+:)?row>');
    final cellRegex =
    RegExp(r'<(?:[\w]+:)?c\b([^>]*?)(?:/>|>([\s\S]*?)</(?:[\w]+:)?c>)');
    final valRegex = RegExp(r'<(?:[\w]+:)?v(?:\s[^>]*)?>([\s\S]*?)</(?:[\w]+:)?v>');
    final tRegex = RegExp(r'<(?:[\w]+:)?t(?:\s[^>]*)?>([\s\S]*?)</(?:[\w]+:)?t>');

    for (final st in sheetTargets) {
      final xml = readText(st.value);
      final parsedRows = <List<String>>[];
      for (final rm in rowRegex.allMatches(xml)) {
        final rowBody = rm.group(1)!;
        final cellsMap = <int, String>{};
        int maxCol = -1;
        int nextSeqCol = 0;

        for (final cm in cellRegex.allMatches(rowBody)) {
          final attrs = cm.group(1) ?? '';
          final body = cm.group(2) ?? '';
          final ref = RegExp(r'\br="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
          final colIdx =
          ref.isNotEmpty ? _excelColLettersToIndex(ref) : nextSeqCol;
          if (colIdx < 0) continue;
          nextSeqCol = colIdx + 1;

          final type = RegExp(r'\bt="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
          String textVal = '';
          if (type == 's') {
            final rawIdx = valRegex.firstMatch(body)?.group(1)?.trim() ?? '';
            final sIdx = int.tryParse(rawIdx);
            if (sIdx != null && sIdx >= 0 && sIdx < sharedStrings.length) {
              textVal = sharedStrings[sIdx];
            }
          } else if (type == 'inlineStr') {
            final sb = StringBuffer();
            for (final tm in tRegex.allMatches(body)) {
              sb.write(_decodeXmlEntities(tm.group(1)!));
            }
            textVal = sb.toString().trim();
          } else if (type == 'str' || type == 'b') {
            textVal =
                _decodeXmlEntities(valRegex.firstMatch(body)?.group(1)?.trim() ?? '');
          } else {
            final rawV = valRegex.firstMatch(body)?.group(1)?.trim() ?? '';
            if (rawV.isNotEmpty) {
              final d = double.tryParse(rawV);
              if (d != null && d == d.roundToDouble() && d.abs() < 1e15) {
                textVal = d.toInt().toString();
              } else {
                textVal = rawV;
              }
            }
          }

          cellsMap[colIdx] = textVal;
          if (colIdx > maxCol) maxCol = colIdx;
        }

        if (maxCol >= 0) {
          final list = List<String>.filled(maxCol + 1, '');
          cellsMap.forEach((k, v) => list[k] = v);
          parsedRows.add(list);
        } else {
          parsedRows.add(const []);
        }
      }
      if (parsedRows.isNotEmpty) result[st.key] = parsedRows;
    }

    return result;
  }
  String _decodeCsvBytesSmart(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final units = <int>[];
      for (int i = 2; i + 1 < bytes.length; i += 2) {
        units.add(bytes[i] | (bytes[i + 1] << 8));
      }
      return String.fromCharCodes(units);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      final units = <int>[];
      for (int i = 2; i + 1 < bytes.length; i += 2) {
        units.add((bytes[i] << 8) | bytes[i + 1]);
      }
      return String.fromCharCodes(units);
    }
    Uint8List payload = bytes;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      payload = bytes.sublist(3);
    }
    try {
      return utf8.decode(payload, allowMalformed: false);
    } catch (_) {
      const Map<int, int> cp1256 = {
        0xA1: 0x060C,
        0xBA: 0x061B,
        0xBF: 0x061F,
        0xC1: 0x0621,
        0xC2: 0x0622,
        0xC3: 0x0623,
        0xC4: 0x0624,
        0xC5: 0x0625,
        0xC6: 0x0626,
        0xC7: 0x0627,
        0xC8: 0x0628,
        0xC9: 0x0629,
        0xCA: 0x062A,
        0xCB: 0x062B,
        0xCC: 0x062C,
        0xCD: 0x062D,
        0xCE: 0x062E,
        0xCF: 0x062F,
        0xD0: 0x0630,
        0xD1: 0x0631,
        0xD2: 0x0632,
        0xD3: 0x0633,
        0xD4: 0x0634,
        0xD5: 0x0635,
        0xD6: 0x0636,
        0xD7: 0x00D7,
        0xD8: 0x0637,
        0xD9: 0x0638,
        0xDA: 0x0639,
        0xDB: 0x063A,
        0xDC: 0x0640,
        0xDD: 0x0641,
        0xDE: 0x0642,
        0xDF: 0x0643,
        0xE0: 0x00E0,
        0xE1: 0x0644,
        0xE2: 0x00E2,
        0xE3: 0x0645,
        0xE4: 0x0646,
        0xE5: 0x0647,
        0xE6: 0x0648,
        0xE7: 0x00E7,
        0xE8: 0x00E8,
        0xE9: 0x00E9,
        0xEA: 0x00EA,
        0xEB: 0x00EB,
        0xEC: 0x0649,
        0xED: 0x064A,
        0xEE: 0x00EE,
        0xEF: 0x00EF,
        0xF0: 0x064B,
        0xF1: 0x064C,
        0xF2: 0x064D,
        0xF3: 0x064E,
        0xF5: 0x064F,
        0xF6: 0x0650,
        0xF7: 0x00F7,
        0xF8: 0x0651,
        0xFA: 0x0652,
      };
      final units = payload.map((b) => cp1256[b] ?? b).toList();
      return String.fromCharCodes(units);
    }
  }

  String _normalizeMassarMonth(
    String rawText,
    String fallbackMonth, {
    String schoolYearHint = '',
  }) {
    final cleaned = _normalizeArabicDigits(rawText).trim();
    final ym = RegExp(r'(20\d{2})[-/.](\d{1,2})').firstMatch(cleaned);
    if (ym != null) {
      final m = int.tryParse(ym.group(2)!) ?? 0;
      if (m >= 1 && m <= 12) {
        return '${ym.group(1)}-${m.toString().padLeft(2, '0')}';
      }
    }
    final my = RegExp(r'\b(\d{1,2})[-/.](20\d{2})\b').firstMatch(cleaned);
    if (my != null) {
      final m = int.tryParse(my.group(1)!) ?? 0;
      if (m >= 1 && m <= 12) {
        return '${my.group(2)}-${m.toString().padLeft(2, '0')}';
      }
    }
    final moisNum = RegExp(r'mois[_\-\s]*(\d{1,2})', caseSensitive: false)
        .firstMatch(cleaned);
    if (moisNum != null) {
      final m = int.tryParse(moisNum.group(1)!) ?? 0;
      if (m >= 1 && m <= 12) {
        final fbYr = RegExp(r'^(20\d{2})').firstMatch(fallbackMonth)?.group(1) ??
            DateTime.now().year.toString();
        return '$fbYr-${m.toString().padLeft(2, '0')}';
      }
    }
    const Map<String, int> monthNames = {
      'يناير': 1,
      'janvier': 1,
      'فبراير': 2,
      'fevrier': 2,
      'février': 2,
      'مارس': 3,
      'mars': 3,
      'أبريل': 4,
      'ابريل': 4,
      'avril': 4,
      'ماي': 5,
      'مايو': 5,
      'mai': 5,
      'يونيو': 6,
      'juin': 6,
      'يوليوز': 7,
      'يوليو': 7,
      'juillet': 7,
      'غشت': 8,
      'أغسطس': 8,
      'اغسطس': 8,
      'aout': 8,
      'août': 8,
      'شتنبر': 9,
      'سبتمبر': 9,
      'septembre': 9,
      'أكتوبر': 10,
      'اكتوبر': 10,
      'octobre': 10,
      'نونبر': 11,
      'نوفمبر': 11,
      'novembre': 11,
      'دجنبر': 12,
      'ديسمبر': 12,
      'decembre': 12,
      'décembre': 12,
    };
    final low = cleaned.toLowerCase();
    final yrPair = RegExp(r'(20\d{2})\s*[/\-]\s*(20\d{2})').firstMatch(
      _normalizeArabicDigits(schoolYearHint),
    );
    for (final entry in monthNames.entries) {
      if (low.contains(entry.key)) {
        final mNum = entry.value;
        final yrMatch = RegExp(r'(?<!/)\b(20\d{2})\b(?!/)').firstMatch(low);
        String yr;
        if (yrPair != null) {
          yr = mNum >= 9 ? yrPair.group(1)! : yrPair.group(2)!;
        } else if (yrMatch != null) {
          yr = yrMatch.group(1)!;
        } else {
          yr = RegExp(r'^(20\d{2})').firstMatch(fallbackMonth)?.group(1) ??
              DateTime.now().year.toString();
        }
        return '$yr-${mNum.toString().padLeft(2, '0')}';
      }
    }
    final fb = RegExp(r'(20\d{2})[-/](\d{1,2})').firstMatch(fallbackMonth);
    if (fb != null) {
      final m = int.tryParse(fb.group(2)!) ?? DateTime.now().month;
      return '${fb.group(1)}-${m.toString().padLeft(2, '0')}';
    }
    return fallbackMonth;
  }

  Future<void> _importSubjectModelFiles({
    String? expectedSubject,
    String? expectedStream,
  }) async {
    if (!_isMasterDevice) return;
    try {
      const XTypeGroup excelGroup = XTypeGroup(
        label: 'Excel Files',
        extensions: <String>['xlsx', 'xls'],
      );
      final List<XFile> files =
          await openFiles(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
      if (files.isEmpty) return;

      setState(() => _isLoading = true);

      int importedModels = 0;
      int importedScores = 0;
      final List<String> failedFiles = [];

      const List<String> metaLabels = [
        'الاستاذ',
        'الأستاذ',
        'المادة',
        'القسم',
        'الدورة',
        'الأسدوس',
        'الاسدوس',
        'السنة',
        'الأكاديمية',
        'الاكاديمية',
        'أكاديمية',
        'المديرية',
        'م.الإقليمية',
        'م.الاقليمية',
        'المؤسسة',
        'مؤسسة',
        'النيابة',
        'عدد التلاميذ',
        'المستوى',
        'نقط',
      ];

      bool looksLikeMetaLabel(String s) {
        final t = s.trim();
        if (t.isEmpty || t == ':' || t == '-') return true;
        if (t.endsWith(':')) return true;
        return metaLabels.any((lbl) => t == lbl || t.startsWith('$lbl '));
      }

      for (final file in files) {
        try {
          final Uint8List bytes = await file.readAsBytes();
          if (bytes.isEmpty) {
            failedFiles.add('${file.name} (ملف فارغ)');
            continue;
          }
          if (_isBinaryXls(bytes)) {
            failedFiles.add(
                '${file.name} (صيغة Excel 97-2003 القديمة .xls — أعد حفظه بصيغة .xlsx من Excel)');
            continue;
          }

          Map<String, List<List<String>>> sheetsMap;
          try {
            sheetsMap = _readXlsxSheetsSmart(bytes);
          } catch (decodeErr) {
            failedFiles
                .add('${file.name} (تعذر قراءة ملف xlsx: $decodeErr)');
            continue;
          }
          if (sheetsMap.isEmpty) {
            failedFiles.add('${file.name} (لا يحتوي على أي أوراق عمل)');
            continue;
          }

          String sheetName = '';
          for (final k in sheetsMap.keys) {
            final kl = k.toLowerCase();
            if (kl == 'notescc' || kl.contains('notes') || kl.contains('نقط')) {
              if ((sheetsMap[k]?.length ?? 0) >= 3) {
                sheetName = k;
                break;
              }
            }
          }
          if (sheetName.isEmpty) {
            for (final k in sheetsMap.keys) {
              final kl = k.toLowerCase();
              if (kl == 'data' || kl == 'style') continue;
              if ((sheetsMap[k]?.length ?? 0) >= 3) {
                sheetName = k;
                break;
              }
            }
          }
          if (sheetName.isEmpty) {
            failedFiles.add('${file.name} (الأوراق فارغة أو أقل من 3 أسطر)');
            continue;
          }

          final List<List<String>> sheetRows = sheetsMap[sheetName]!;

          String cellStr(int r, int c) {
            if (r < 0 || r >= sheetRows.length) return '';
            final row = sheetRows[r];
            if (c < 0 || c >= row.length) return '';
            return row[c].trim();
          }

          String extractMetaVal(int r, int c, List<String> keywords) {
            final raw = cellStr(r, c);
            if (raw.contains(':')) {
              final afterColon = raw.split(':').sublist(1).join(':').trim();
              if (afterColon.isNotEmpty &&
                  afterColon != '-' &&
                  !looksLikeMetaLabel(afterColon)) {
                return afterColon;
              }
            }
            for (final kw in keywords) {
              if (raw.startsWith(kw) && raw.length > kw.length + 1) {
                final rest = raw
                    .substring(kw.length)
                    .replaceFirst(RegExp(r'^[\s:=\-]+'), '')
                    .trim();
                if (rest.isNotEmpty && !looksLikeMetaLabel(rest)) {
                  return rest;
                }
              }
            }
            for (int off = 1; off <= 10; off++) {
              final v = cellStr(r, c + off);
              if (v.isNotEmpty && !looksLikeMetaLabel(v)) {
                return v;
              }
            }
            return '';
          }

          String teacher = '';
          String subject = '';
          String sessionClean = 'الأولى';
          String year = '';
          String classeCode = '';

          final int maxMetaRow =
          sheetRows.length < 18 ? sheetRows.length : 18;
          for (int r = 0; r < maxMetaRow; r++) {
            for (int c = 0; c < sheetRows[r].length; c++) {
              final val = cellStr(r, c);
              if (val.isEmpty) continue;
              if ((val.contains('الاستاذ') || val.contains('الأستاذ')) &&
                  teacher.isEmpty) {
                teacher = extractMetaVal(
                    r, c, ['الأستاذ(ة)', 'الاستاذ(ة)', 'الأستاذ', 'الاستاذ']);
              } else if (val.contains('المادة') &&
                  !val.contains('معامل') &&
                  subject.isEmpty) {
                subject = extractMetaVal(r, c, ['المادة الدراسية', 'المادة']);
              } else if (val.contains('القسم') &&
                  !val.contains('رئيس') &&
                  !val.contains('مجلس') &&
                  classeCode.isEmpty) {
                classeCode = extractMetaVal(r, c, ['القسم']);
              } else if (val.contains('الدورة') ||
                  val.contains('الأسدوس') ||
                  val.contains('الاسدوس')) {
                final sRaw =
                extractMetaVal(r, c, ['الدورة', 'الأسدوس', 'الاسدوس']);
                if (sRaw.isNotEmpty) {
                  sessionClean = sRaw
                      .replaceAll('الدورة', '')
                      .replaceAll('الأسدوس', '')
                      .trim();
                  if (sessionClean.contains('2') ||
                      sessionClean.contains('ثاني')) {
                    sessionClean = 'الثانية';
                  } else if (sessionClean.contains('1') ||
                      sessionClean.contains('أول') ||
                      sessionClean.contains('اول')) {
                    sessionClean = 'الأولى';
                  }
                }
              } else if (val.contains('السنة الدراسية') && year.isEmpty) {
                year = extractMetaVal(r, c, ['السنة الدراسية']);
              }
            }
          }

          if (subject.isEmpty &&
              expectedSubject != null &&
              expectedSubject.isNotEmpty) {
            subject = expectedSubject;
          }

          int hRow = -1;
          final int maxHeaderScan =
          sheetRows.length < 25 ? sheetRows.length : 25;
          for (int r = 0; r < maxHeaderScan; r++) {
            final rowTexts = [
              for (int c = 0; c < sheetRows[r].length; c++) cellStr(r, c)
            ];
            final hasExamKw = rowTexts.any((t) =>
            t.contains('الفرض') ||
                t.contains('فرض 1') ||
                t.contains('فرض1') ||
                RegExp(r'^ف\s*[1-6]$').hasMatch(_normalizeArabicDigits(t)));
            if (hasExamKw) {
              hRow = r;
              break;
            }
          }
          if (hRow == -1) {
            for (int r = 0; r < maxHeaderScan; r++) {
              final joined = [
                for (int c = 0; c < sheetRows[r].length; c++) cellStr(r, c)
              ].join(' ');
              if (joined.contains('إسم التلميذ') ||
                  joined.contains('اسم التلميذ') ||
                  joined.contains('رقم التلميذ')) {
                hRow = r;
                break;
              }
            }
          }
          if (hRow == -1) {
            failedFiles.add(
                '${file.name} (لم يُعثر على سطر عناوين الفروض أو التلاميذ داخل الورقة "$sheetName")');
            continue;
          }

          bool hasActivities = false;
          final int actLimit =
          (hRow + 2 < sheetRows.length) ? hRow + 2 : sheetRows.length;
          for (int r = 0; r < actLimit; r++) {
            final rowJoin = [
              for (int c = 0; c < sheetRows[r].length; c++) cellStr(r, c)
            ].join(' ');
            if (rowJoin.contains('الأنشطة المندمجة') ||
                rowJoin.contains('الانشطة المندمجة') ||
                rowJoin.contains('أنشطة') ||
                rowJoin.contains('انشطة') ||
                rowJoin.contains('المشاركة')) {
              hasActivities = true;
              break;
            }
          }

          final List<int> examCols = [];
          final int maxCols = sheetRows[hRow].length;
          for (int c = 0; c < maxCols; c++) {
            final txtH = _normalizeArabicDigits(cellStr(hRow, c));
            final txtSub = _normalizeArabicDigits(cellStr(hRow + 1, c));
            final isExamHeader = txtH.contains('الفرض') ||
                txtH.contains('فرض') ||
                RegExp(r'^ف\s*[1-6]$').hasMatch(txtH);
            final isExcluded = txtH.contains('معدل') ||
                txtH.contains('ملاحظ') ||
                txtH.contains('غياب') ||
                txtH.contains('أنشطة') ||
                txtH.contains('انشطة') ||
                txtH.contains('مشاركة') ||
                txtH.contains('سلوك') ||
                txtH.contains('تاريخ') ||
                txtSub.contains('تاريخ') ||
                txtSub.contains('ملاحظ') ||
                txtSub.contains('معامل') ||
                txtSub.contains('غياب');
            if (isExamHeader &&
                !isExcluded &&
                (txtSub.contains('النقطة') ||
                    txtSub.contains('نقطة') ||
                    txtSub.contains('20') ||
                    txtSub.isEmpty ||
                    txtSub == '-')) {
              examCols.add(c);
            }
          }

          if (examCols.isEmpty && hRow + 1 < sheetRows.length) {
            for (int c = 0; c < sheetRows[hRow + 1].length; c++) {
              final txtSub = cellStr(hRow + 1, c);
              if (txtSub == 'النقطة' ||
                  txtSub == 'نقطة' ||
                  txtSub.contains('النقطة')) {
                examCols.add(c);
              }
            }
          }

          final int numExams = examCols.isNotEmpty ? examCols.length : 4;
          final String resolvedStream = expectedStream ??
              (classeCode.isNotEmpty
                  ? (_isLiteraryClass(classeCode) ? 'literary' : 'scientific')
                  : '');

          if (subject.isNotEmpty || classeCode.isNotEmpty) {
            final modelEntry = {
              'subject': subject,
              'subject_norm': _normArKey(subject),
              'class': classeCode,
              'level_prefix': _extractLevelPrefixForModel(classeCode),
              'stream': resolvedStream,
              'semester': sessionClean,
              'year': year,
              'has_activities': hasActivities,
              'num_exams': numExams,
              'teacher': teacher,
              'imported_at': ConductBehaviorManager.formatNowTimestamp(),
            };

            globalSubjectModels.removeWhere((m) {
              if (m is! Map) return false;
              final sameSubj = _normArKey((m['subject'] ?? '').toString()) ==
                  _normArKey(subject);
              final sameCls =
                  (m['class'] ?? '').toString().trim().toUpperCase() ==
                      classeCode.trim().toUpperCase();
              final sameSem = (m['semester'] ?? '').toString().trim() ==
                  sessionClean.trim();
              final sameStream =
                  (m['stream'] ?? '').toString() == resolvedStream;
              return sameSubj && sameCls && sameSem && sameStream;
            });
            globalSubjectModels.add(modelEntry);
            importedModels++;
          }

          for (int r = hRow + 1; r < sheetRows.length; r++) {
            final row = sheetRows[r];
            if (row.isEmpty) continue;

            String code = '';
            int codeCol = -1;
            for (int c = 0; c < row.length && c <= 8; c++) {
              final cand = _normalizeArabicDigits(cellStr(r, c)).toUpperCase();
              if (RegExp(r'^[A-Z]\d{7,11}$').hasMatch(cand)) {
                code = cand;
                codeCol = c;
                break;
              }
            }

            String valName = '';
            if (codeCol != -1) {
              for (int c = codeCol + 1;
                  c < row.length && c <= codeCol + 3;
                  c++) {
                final cand = cellStr(r, c);
                if (cand.isNotEmpty &&
                    RegExp(r'[\u0600-\u06FFa-zA-Z]{2,}').hasMatch(cand) &&
                    !cand.contains('الفرض') &&
                    !cand.contains('المجموع')) {
                  valName = valName.isEmpty ? cand : '$valName $cand';
                  if (valName.split(' ').length >= 2) break;
                }
              }
            } else {
              final c3 = cellStr(r, 3);
              final c2 = cellStr(r, 2);
              valName = c3.isNotEmpty ? c3 : c2;
            }

            valName = valName.trim();
            if (valName.isEmpty ||
                [
                  'إسم التلميذ',
                  'اسم التلميذ',
                  'النسب',
                  'ID',
                  'أكاديمية',
                  'اكاديمية',
                  'وزارة',
                  'المجموع',
                  'معدل القسم',
                  'توقيع',
                  'إمضاء',
                ].any((k) => valName.contains(k))) {
              continue;
            }

            if (code.isEmpty && globalStudentsData.isNotEmpty) {
              final normNm = _normArKey(valName);
              final st = globalStudentsData.firstWhere(
                (s) =>
                    _normArKey(
                        (s['name'] ?? s['full_name'] ?? '').toString()) ==
                    normNm,
                orElse: () => {},
              );
              if (st.isNotEmpty) code = (st['code'] ?? '').toString().trim();
            }

            if (code.isEmpty && examCols.isEmpty) continue;

            final List<String> scores = [];
            final List<double> validNums = [];
            for (final colIdx in examCols) {
              final rawSc = _normalizeArabicDigits(cellStr(r, colIdx))
                  .replaceAll(',', '.')
                  .trim();
              final numVal = double.tryParse(rawSc);
              if (numVal != null && numVal >= 0 && numVal <= 20) {
                validNums.add(numVal);
                String fmt = numVal.toStringAsFixed(2).replaceAll('.', ',');
                while (fmt.contains(',') &&
                    (fmt.endsWith('0') || fmt.endsWith(','))) {
                  fmt = fmt.substring(0, fmt.length - 1);
                }
                scores.add(fmt);
              } else {
                scores.add('');
              }
            }

            if (validNums.isNotEmpty && subject.isNotEmpty) {
              final avg = validNums.reduce((a, b) => a + b) / validNums.length;
              final avgStr = avg.toStringAsFixed(2).replaceAll('.', ',');

              globalNotesRows.removeWhere((old) =>
                  ((code.isNotEmpty &&
                          (old['code'] ?? '').toString() == code) ||
                      _normArKey((old['name'] ?? '').toString()) ==
                          _normArKey(valName)) &&
                  _normArKey((old['subject'] ?? '').toString()) ==
                      _normArKey(subject) &&
                  ((old['semester'] ?? '').toString().isEmpty ||
                      (old['semester'] ?? '').toString() == sessionClean));
              int lastFilledExam = 1;
              for (int exIdx = 0; exIdx < scores.length; exIdx++) {
                if (scores[exIdx].trim().isNotEmpty) {
                  lastFilledExam = exIdx + 1;
                }
              }
              globalNotesRows.add({
                'code': code,
                'name': valName,
                'class': classeCode,
                'subject': subject,
                'semester': sessionClean,
                'exam_number': lastFilledExam,
                'exam_scores': scores,
                'note': avgStr,
                'imported_at':
                    DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
              });
              importedScores++;
            }
          }
        } catch (fileErr) {
          failedFiles.add('${file.name} ($fileErr)');
        }
      }

      final prefs = await SharedPreferences.getInstance();
      final String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString(
          'saved_subject_models_$storageKey', jsonEncode(globalSubjectModels));
      await prefs.setString(
          'saved_notes_data_$storageKey', jsonEncode(globalNotesRows));

      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(_schoolCode)
            .collection('base_data')
            .doc('subject_models')
            .set(<String, dynamic>{
          'rows': globalSubjectModels,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 12));
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
        ).timeout(const Duration(seconds: 12));
      } catch (_) {}

      if (mounted) {
        setState(() {
          if (importedModels > 0 || globalSubjectModels.isNotEmpty) {
            _subjectModelsStatus =
                '✅ نماذج أوراق التنقيط (${globalSubjectModels.length})';
          }
          if (importedScores > 0) {
            _notesStatus =
                '✅ تم استيراد النقط (الإجمالي: ${globalNotesRows.length})';
          }
        });

        final summary = StringBuffer();
        summary.writeln(
            '✅ تم استيراد $importedModels نموذج مادة ($importedScores سجل نقط).');
        if (failedFiles.isNotEmpty) {
          summary.writeln('\n⚠️ ملفات تعذرت قراءتها (${failedFiles.length}):');
          for (final ff in failedFiles) {
            summary.writeln('• $ff');
          }
        }
        showDialog(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(
                failedFiles.isEmpty
                    ? '✅ نجاح استيراد نموذج التنقيط'
                    : '⚠️ نتيجة الاستيراد (مع تنبيهات)',
                style: TextStyle(
                  color: failedFiles.isEmpty
                      ? const Color(0xFF34D399)
                      : const Color(0xFFFDE047),
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Text(summary.toString(),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12.5, height: 1.45)),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('موافق',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ خطأ في قراءة نموذج ورقة التنقيط: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // 🟢 نافذة خيارات أجندة الفروض والامتحانات والعطل
  void _showAgendaImportOptionsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Row(
            children: [
              Icon(Icons.event_available, color: Color(0xFFFDE047), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '📅 أجندة الفروض والامتحانات والعطل',
                  style: TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 15,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.download_for_offline,
                    color: Color(0xFFF59E0B)),
                title: const Text('1. تحميل نموذج الإكسل الموحد الجاهز',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
                subtitle: const Text(
                  'ملف بـ 3 أوراق: جدولة_الفروض + الامتحانات_والمحطات + لائحة_العطل (معمر جاهز من المقرر 077-26)',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _exportUnifiedAgendaExcelTemplate();
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading:
                    const Icon(Icons.upload_file, color: Color(0xFF10B981)),
                title: const Text(
                    '2. استيراد ملف الإكسل (الموحد أو جدول الناظر)',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
                subtitle: const Text(
                  'يقرأ تلقائياً ملف اجندة_المؤسسة_2026_2027.xlsx أو الجدول الأفقي للناظر ويحفظه في النظام',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _importUnifiedOrHorizontalAgendaExcel();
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

  // 🟢 1. إنشاء وتصدير ملف الإكسل الموحد (3 أوراق) معمر بالعطل والمحطات الوزارية
  Future<void> _exportUnifiedAgendaExcelTemplate() async {
    try {
      setState(() => _isLoading = true);
      final excel = Excel.createExcel();

      // الورقة 1: جدولة_الفروض (تُعمّر من طرف المؤسسة)
      const String sheet1Name = 'جدولة_الفروض';
      final defaultSheet = excel.getDefaultSheet();
      if (defaultSheet != null && defaultSheet != sheet1Name) {
        excel.rename(defaultSheet, sheet1Name);
      }
      final s1 = excel[sheet1Name];
      final headers1 = [
        'الأسدوس',
        'المستوى أو القسم',
        'من تاريخ',
        'إلى تاريخ',
        'المادة 1',
        'المادة 2',
        'المادة 3',
        'المادة 4'
      ];
      for (int c = 0; c < headers1.length; c++) {
        s1.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).value =
            TextCellValue(headers1[c]);
      }

      final existingExams = await SchoolAgendaService.loadCustomExams();
      if (existingExams.isNotEmpty) {
        for (int r = 0; r < existingExams.length; r++) {
          final item = existingExams[r];
          final subs = List<String>.from(item['subjects'] ?? []);
          s1
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r + 1))
              .value = TextCellValue((item['semester'] ??
                  'الأسدوس 1')
              .toString());
          s1
              .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r + 1))
              .value = TextCellValue((item['level_or_class'] ?? '').toString());
          s1
              .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: r + 1))
              .value = TextCellValue((item['start'] ?? '').toString());
          s1
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r + 1))
              .value = TextCellValue((item['end'] ?? '').toString());
          for (int k = 0; k < subs.length && k < 4; k++) {
            s1
                .cell(CellIndex.indexByColumnRow(
                    columnIndex: 4 + k, rowIndex: r + 1))
                .value = TextCellValue(subs[k]);
          }
        }
      } else {
        // سطر نموذجي توضيحي
        final sample = [
          'الأسدوس 1',
          'الجذع المشترك علوم - خيار FR',
          '2026-11-02',
          '2026-11-07',
          'FR',
          'PC',
          'INFO',
          ''
        ];
        for (int c = 0; c < sample.length; c++) {
          s1
              .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
              .value = TextCellValue(sample[c]);
        }
      }

      // الورقة 2: الامتحانات_والمحطات (معمرة جاهزة من المقرر 077-26)
      final s2 = excel['الامتحانات_والمحطات'];
      final headers2 = [
        'السلك / المستوى',
        'الأسدوس',
        'العملية / المحطة',
        'تاريخ البداية',
        'تاريخ النهاية',
        'ملاحظات'
      ];
      for (int c = 0; c < headers2.length; c++) {
        s2.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).value =
            TextCellValue(headers2[c]);
      }
      for (int r = 0;
          r < SchoolAgendaService.officialMilestones2026_2027.length;
          r++) {
        final m = SchoolAgendaService.officialMilestones2026_2027[r];
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r + 1))
            .value = TextCellValue(m['cycleLabel'].toString());
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r + 1))
            .value = TextCellValue(m['semester'].toString());
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: r + 1))
            .value = TextCellValue(m['title'].toString());
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r + 1))
            .value = TextCellValue(m['start'].toString());
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: r + 1))
            .value = TextCellValue(m['end'].toString());
        s2
            .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: r + 1))
            .value = TextCellValue(m['notes'].toString());
      }

      // الورقة 3: لائحة_العطل (معمرة جاهزة من الملحق 1 - مقرر 077-26)
      final s3 = excel['لائحة_العطل'];
      final headers3 = [
        'ر.ت',
        'اسم العطلة',
        'تاريخ البداية',
        'تاريخ النهاية',
        'عدد الأيام',
        'النوع'
      ];
      for (int c = 0; c < headers3.length; c++) {
        s3.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).value =
            TextCellValue(headers3[c]);
      }
      for (int r = 0;
          r < SchoolAgendaService.officialHolidays2026_2027.length;
          r++) {
        final h = SchoolAgendaService.officialHolidays2026_2027[r];
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r + 1))
            .value = IntCellValue(r + 1);
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r + 1))
            .value = TextCellValue(h['title'].toString());
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: r + 1))
            .value = TextCellValue(h['start'].toString());
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r + 1))
            .value = TextCellValue(h['end'].toString());
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: r + 1))
            .value = IntCellValue(h['days'] as int);
        s3
            .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: r + 1))
            .value = TextCellValue(h['type'].toString());
      }

      final bytes = excel.save();
      setState(() => _isLoading = false);

      if (bytes != null) {
        final uint8Bytes = Uint8List.fromList(bytes);
        const fileName = 'اجندة_المؤسسة_2026_2027.xlsx';
        if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
          await Printing.sharePdf(bytes: uint8Bytes, filename: fileName);
        } else {
          final userProfile =
              Platform.environment['USERPROFILE'] ?? r'C:\Users\Public';
          final path = '$userProfile\\Downloads\\$fileName';
          File(path)
            ..createSync(recursive: true)
            ..writeAsBytesSync(uint8Bytes);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text('✅ تم حفظ النموذج الموحد في: $path'),
                  backgroundColor: Colors.green),
            );
          }
        }
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ خطأ أثناء إنشاء النموذج: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  // 🟢 2. استيراد ذكي: يقرأ ملف الإكسل الموحد أو الجدول الأفقي للناظر مباشرة
  Future<void> _importUnifiedOrHorizontalAgendaExcel() async {
    if (!_isMasterDevice) return;
    try {
      const XTypeGroup excelGroup = XTypeGroup(
        label: 'Excel Files',
        extensions: <String>['xlsx', 'xls'],
      );
      final XFile? file =
          await openFile(acceptedTypeGroups: <XTypeGroup>[excelGroup]);
      if (file == null) return;

      setState(() => _isLoading = true);
      final Uint8List bytes = await file.readAsBytes();
      final excel = Excel.decodeBytes(bytes);

      String normalizeDate(dynamic rawVal) {
        if (rawVal == null) return '';
        if (rawVal is DateTime) {
          return DateFormat('yyyy-MM-dd').format(rawVal);
        }
        String s = rawVal.toString().trim();
        if (s.isEmpty || s == 'null') return '';
        if (s.contains('T')) s = s.split('T').first;
        // صيغة YYYY-MM-DD
        final isoMatch =
            RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$').firstMatch(s);
        if (isoMatch != null) {
          return '${isoMatch.group(1)}-${isoMatch.group(2)!.padLeft(2, '0')}-${isoMatch.group(3)!.padLeft(2, '0')}';
        }
        // صيغة DD/MM/YYYY (مثل جدول الناظر: 02/11/2026)
        final dmyMatch =
            RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(s);
        if (dmyMatch != null) {
          return '${dmyMatch.group(3)}-${dmyMatch.group(2)!.padLeft(2, '0')}-${dmyMatch.group(1)!.padLeft(2, '0')}';
        }
        // رقم تسلسلي لإكسل
        final serial = double.tryParse(s);
        if (serial != null && serial > 40000 && serial < 60000) {
          final dt = DateTime(1899, 12, 30).add(Duration(days: serial.round()));
          return DateFormat('yyyy-MM-dd').format(dt);
        }
        return '';
      }

      final List<dynamic> parsedSchedule = [];

      // الحالة أ: ملف الإكسل الموحد الذي يحتوي على ورقة "جدولة_الفروض"
      if (excel.tables.containsKey('جدولة_الفروض')) {
        final sheet = excel.tables['جدولة_الفروض']!;
        for (int r = 1; r < sheet.rows.length; r++) {
          final row = sheet.rows[r];
          if (row.length < 5) continue;
          final semester = (row[0]?.value?.toString() ?? 'الأسدوس 1').trim();
          final levelOrClass = (row[1]?.value?.toString() ?? '').trim();
          final start = normalizeDate(row[2]?.value);
          final end = normalizeDate(row[3]?.value);
          final List<String> subjects = [];
          for (int c = 4; c < row.length; c++) {
            final sub = (row[c]?.value?.toString() ?? '').trim();
            if (sub.isNotEmpty && sub != 'null' && sub != '***' && sub != '-') {
              subjects.add(sub);
            }
          }
          if (levelOrClass.isNotEmpty &&
              start.isNotEmpty &&
              end.isNotEmpty &&
              subjects.isNotEmpty) {
            parsedSchedule.add({
              'semester': semester.isEmpty ? 'الأسدوس 1' : semester,
              'level_or_class': levelOrClass,
              'start': start,
              'end': end,
              'subjects': subjects,
            });
          }
        }
      } else {
        // الحالة ب: جدول الناظر الأفقي (صف "من" وصف "إلى" والأقسام/المستويات عمودياً)
        for (final tableKey in excel.tables.keys) {
          final sheet = excel.tables[tableKey];
          if (sheet == null || sheet.rows.isEmpty) continue;

          String detectedSemester = 'الأسدوس 1';
          int fromRowIdx = -1;
          int toRowIdx = -1;
          int labelColIdx = -1;

          for (int r = 0; r < sheet.rows.length && r < 12; r++) {
            final row = sheet.rows[r];
            for (int c = 0; c < row.length; c++) {
              final txt = (row[c]?.value?.toString() ?? '').trim();
              if (txt.contains('الأسدوس الثاني') || txt.contains('الأسدوس 2')) {
                detectedSemester = 'الأسدوس 2';
              }
              if (txt == 'من' || txt.startsWith('من ')) {
                fromRowIdx = r;
                labelColIdx = c;
              } else if ((txt == 'إلى' ||
                      txt == 'الى' ||
                      txt.startsWith('إلى ')) &&
                  c == labelColIdx) {
                toRowIdx = r;
              }
            }
          }

          if (fromRowIdx != -1 && toRowIdx != -1 && labelColIdx != -1) {
            final fromRow = sheet.rows[fromRowIdx];
            final toRow = sheet.rows[toRowIdx];
            final Map<int, Map<String, String>> weekCols = {};

            for (int c = 0; c < fromRow.length; c++) {
              if (c == labelColIdx) continue;
              final sDate = normalizeDate(fromRow[c]?.value);
              final eDate =
                  c < toRow.length ? normalizeDate(toRow[c]?.value) : '';
              if (sDate.isNotEmpty && eDate.isNotEmpty) {
                weekCols[c] = {'start': sDate, 'end': eDate};
              }
            }

            String currentLevel = '';
            final Map<String, Map<String, dynamic>> grouped = {};

            for (int r = toRowIdx + 1; r < sheet.rows.length; r++) {
              final row = sheet.rows[r];
              if (labelColIdx < row.length) {
                final lvlRaw = (row[labelColIdx]?.value?.toString() ?? '')
                    .replaceAll(RegExp(r'\s+'), ' ')
                    .trim();
                if (lvlRaw.isNotEmpty &&
                    lvlRaw != 'null' &&
                    lvlRaw != 'من' &&
                    lvlRaw != 'إلى') {
                  currentLevel = lvlRaw;
                }
              }
              if (currentLevel.isEmpty) continue;

              weekCols.forEach((colIdx, dates) {
                if (colIdx < row.length) {
                  final cellSubj =
                      (row[colIdx]?.value?.toString() ?? '').trim();
                  if (cellSubj.isNotEmpty &&
                      cellSubj != 'null' &&
                      cellSubj != '***' &&
                      cellSubj != '-') {
                    final groupKey =
                        '$currentLevel|${dates['start']}|${dates['end']}';
                    grouped.putIfAbsent(
                        groupKey,
                        () => {
                              'semester': detectedSemester,
                              'level_or_class': currentLevel,
                              'start': dates['start'],
                              'end': dates['end'],
                              'subjects': <String>[],
                            });
                    final list = grouped[groupKey]!['subjects'] as List<String>;
                    if (!list.contains(cellSubj)) {
                      list.add(cellSubj);
                    }
                  }
                }
              });
            }

            parsedSchedule.addAll(grouped.values);
            if (parsedSchedule.isNotEmpty) break;
          }
        }
      }

      if (parsedSchedule.isEmpty) {
        setState(() => _isLoading = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '⚠️ لم يتم العثور على جدولة صالحة في الملف. تأكد من الصيغة أو حمّل النموذج الجاهز.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      await SchoolAgendaService.saveCustomExams(parsedSchedule);

      setState(() {
        _isLoading = false;
        _agendaStatus =
            '✅ تم الاستيراد والمزامنة (${parsedSchedule.length} أسبوع فروض)';
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ تم استيراد وحفظ ${parsedSchedule.length} أسبوع فروض ومزامنتها تلقائياً!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ خطأ في قراءة ملف الإكسل: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showMonthlyAbsenceImportDialog() {
    final monthCtrl = TextEditingController(
        text: DateFormat('yyyy-MM').format(DateTime.now()));
    bool preserveManualBase = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final Map<String, int> monthCounts = {};
          for (final r in globalMonthlyAbsenceRows) {
            if (r is! Map) continue;
            final m = (r['month'] ?? '').toString().trim();
            if (m.isNotEmpty) {
              monthCounts[m] = (monthCounts[m] ?? 0) + 1;
            }
          }
          final sortedMonths = monthCounts.keys.toList()..sort();

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.calendar_view_month,
                      color: Color(0xFF38BDF8), size: 22),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '📊 استيراد الغياب الشهري التراكمي (مسار)',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 14.5,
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
                        'يدعم ملفات Excel (.xlsx) و CSV (UTF-8 / Windows-1256) المستخرجة من مسار (ورقة واحدة أو عدة أوراق/ملفات)، ويجمع الأشهر تلقائياً داخل المواظبة والسلوك وبوابة الإحصاءات بدون تكرار.',
                        style: TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: monthCtrl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText:
                              'الشهر المرجعي (YYYY-MM، يُستخدم إذا لم يُذكر داخل الملف)',
                          filled: true,
                          fillColor: const Color(0xFF111827),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeColor: const Color(0xFF10B981),
                        value: preserveManualBase,
                        title: const Text(
                          'إضافة مجموع الأشهر فوق الساعات المدخلة يدوياً سابقاً',
                          style: TextStyle(color: Colors.white, fontSize: 11.5),
                        ),
                        subtitle: const Text(
                          'اتركه غير مفعّل إذا كانت الأشهر المستوردة تمثل جميع الغيابات منذ بداية الموسم.',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 10.5),
                        ),
                        onChanged: (v) => setDialogState(
                            () => preserveManualBase = v ?? false),
                      ),
                      if (sortedMonths.isNotEmpty) ...[
                        const Divider(color: Color(0xFF374151)),
                        Text(
                          '✅ الأشهر المستوردة حالياً (${globalMonthlyAbsenceRows.length} سجل):',
                          style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: sortedMonths.map((mKey) {
                            return InputChip(
                              backgroundColor: const Color(0xFF111827),
                              label: Text(
                                '$mKey (${monthCounts[mKey]} تلميذ)',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                              ),
                              deleteIconColor: Colors.redAccent,
                              onDeleted: () async {
                                globalMonthlyAbsenceRows.removeWhere((o) =>
                                    o is Map &&
                                    (o['month'] ?? '').toString().trim() ==
                                        mKey);
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setString(
                                    'saved_monthly_absence_data_${_schoolCode}_$_adminPhone',
                                    jsonEncode(globalMonthlyAbsenceRows));
                                await ConductBehaviorManager
                                    .applyMonthlyAbsenceBreakdown(
                                  schoolCode: _schoolCode,
                                  monthlyRows: globalMonthlyAbsenceRows,
                                  preserveManualBase: preserveManualBase,
                                  removedMonth: mKey,
                                );
                                try {
                                  await ScalableSchoolCloudService
                                      .uploadBaseDataInChunks(
                                    schoolCode: _schoolCode,
                                    schoolName: _schoolName,
                                    regionInfo: _regionInfo,
                                    students: globalStudentsData,
                                    tuteurs: globalTuteursDb,
                                    teachers: globalProfsRows,
                                    timetable: globalTimetableRows,
                                    notes: globalNotesRows,
                                    monthlyAbsence: globalMonthlyAbsenceRows,
                                  ).timeout(const Duration(seconds: 12));
                                } catch (_) {}
                                if (mounted) {
                                  setState(() {
                                    _monthlyAbsenceStatus =
                                        globalMonthlyAbsenceRows.isEmpty
                                            ? 'لم يتم الاستيراد بعد'
                                            : '✅ تم الاستيراد (${globalMonthlyAbsenceRows.length} سجل)';
                                  });
                                }
                                setDialogState(() {});
                              },
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (globalMonthlyAbsenceRows.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      globalMonthlyAbsenceRows.clear();
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.remove(
                          'saved_monthly_absence_data_${_schoolCode}_$_adminPhone');
                      await ConductBehaviorManager.applyMonthlyAbsenceBreakdown(
                        schoolCode: _schoolCode,
                        monthlyRows: const [],
                        preserveManualBase: false,
                        removedMonth: '*',
                        sourceLabel: 'تفريغ جميع الأشهر المستوردة',
                      );
                      setState(
                          () => _monthlyAbsenceStatus = 'لم يتم الاستيراد بعد');
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: const Text('تفريغ الكل',
                        style: TextStyle(color: Colors.redAccent)),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إلغاء', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  icon: const Icon(Icons.upload_file,
                      size: 16, color: Colors.white),
                  label: const Text('اختيار ملفات مسار',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                  onPressed: () {
                    final m = _normalizeMassarMonth(
                      monthCtrl.text.trim(),
                      DateFormat('yyyy-MM').format(DateTime.now()),
                    );
                    Navigator.pop(ctx);
                    _importMonthlyAbsenceFiles(
                      defaultMonth: m,
                      preserveManualBase: preserveManualBase,
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _importMonthlyAbsenceFiles({
    required String defaultMonth,
    bool preserveManualBase = false,
  }) async {
    if (!_isMasterDevice) return;
    try {
      const filesGroup = XTypeGroup(
        label: 'Massar Monthly Absence',
        extensions: ['xlsx', 'xls', 'csv'],
      );
      final files = await openFiles(acceptedTypeGroups: [filesGroup]);
      if (files.isEmpty) return;
      setState(() => _isLoading = true);

      int importedCount = 0;
      final List<dynamic> parsedRows = [];
      final List<String> failedFiles = [];
      final String importStamp = ConductBehaviorManager.formatNowTimestamp();
      final String normalizedDefaultMonth = _normalizeMassarMonth(
          defaultMonth, DateFormat('yyyy-MM').format(DateTime.now()));

      void parseRows(List<List<String>> rows, String sourceName) {
        String curCls = sourceName
            .replaceAll(RegExp(r'\.(xlsx|xls|csv)$', caseSensitive: false), '')
            .trim();
        if (!globalStudentsData.any((s) =>
            (s['class'] ?? '').toString().trim().toUpperCase() ==
            curCls.toUpperCase())) {
          curCls = '';
        }
        String schoolYearHint = '';
        String rawMonthText = '';
        String detMonth =
            _normalizeMassarMonth(sourceName, normalizedDefaultMonth);

        int unjCol = -1;
        int jusCol = -1;
        int unjDaysCol = -1;
        int jusDaysCol = -1;
        int totCol = -1;
        int daysCol = -1;
        int nameCol = -1;
        int firstNameCol = -1;
        int lastNameCol = -1;
        final List<int> dailyCols = [];

        for (int rIdx = 0; rIdx < rows.length; rIdx++) {
          final row = rows[rIdx];
          if (row.isEmpty) continue;

          if (unjCol == -1 && unjDaysCol == -1 && dailyCols.isEmpty) {
            for (int c = 0; c < row.length; c++) {
              final l = row[c].trim().toLowerCase();
              if (l.contains('السنة الدراسية') || l.contains('الموسم')) {
                final ymMatch = RegExp(r'(20\d{2}\s*[/\-]\s*20\d{2})')
                    .firstMatch(_normalizeArabicDigits(row.join(' ')));
                if (ymMatch != null) schoolYearHint = ymMatch.group(1)!;
              }
              if ((l.contains('القسم') || l == 'classe') && curCls.isEmpty) {
                final inl = row[c]
                    .replaceAll(
                        RegExp(r'(القسم|Classe|:|=)', caseSensitive: false), '')
                    .trim();
                if (inl.isNotEmpty && !inl.contains('عدد')) {
                  curCls = inl;
                } else {
                  for (int k = c + 1; k < row.length && k <= c + 4; k++) {
                    final nxt = row[k].trim();
                    if (nxt.isNotEmpty && nxt != ':' && !nxt.contains('عدد')) {
                      curCls = nxt;
                      break;
                    }
                  }
                }
              }
              if (l.contains('الشهر') || l == 'شهر' || l.contains('mois')) {
                final afterColon = row[c].contains(':')
                    ? row[c].split(':').sublist(1).join(':').trim()
                    : '';
                if (afterColon.isNotEmpty) {
                  rawMonthText = afterColon;
                } else {
                  for (int k = c + 1; k < row.length && k <= c + 4; k++) {
                    final nxt = row[k].trim();
                    if (nxt.isNotEmpty && nxt != ':') {
                      rawMonthText = nxt;
                      break;
                    }
                  }
                }
              }
            }
            if (rawMonthText.isNotEmpty) {
              detMonth = _normalizeMassarMonth(
                rawMonthText,
                normalizedDefaultMonth,
                schoolYearHint: schoolYearHint,
              );
            }
          }

          final bool isHeaderRow = row.any((c) {
            final l = c.trim().toLowerCase();
            return l.contains('رقم التلميذ') ||
                l.contains('رمز مسار') ||
                l.contains('رقم مسار') ||
                l.contains('اسم التلميذ') ||
                l.contains('إسم التلميذ') ||
                l.contains('النسب بالعربية') ||
                l == 'cne' ||
                l == 'code';
          });

          if (isHeaderRow) {
            unjCol = jusCol = unjDaysCol = jusDaysCol = totCol = daysCol = -1;
            nameCol = firstNameCol = lastNameCol = -1;
            dailyCols.clear();

            final nextRow =
                (rIdx + 1 < rows.length) ? rows[rIdx + 1] : const <String>[];
            final int colCount =
                row.length > nextRow.length ? row.length : nextRow.length;
            int totalGroupStart = -1;

            for (int c = 0; c < colCount; c++) {
              final hTop = (c < row.length ? row[c] : '').trim().toLowerCase();
              final hSub =
                  (c < nextRow.length ? nextRow[c] : '').trim().toLowerCase();
              final h = _normalizeArabicDigits('$hTop $hSub').trim();

              if (hTop.contains('النسب')) {
                lastNameCol = c;
              } else if (hTop.contains('الإسم') ||
                  hTop.contains('الاسم') ||
                  hTop.contains('إسم')) {
                if (hTop.contains('الكامل') || hTop.contains('التلميذ')) {
                  nameCol = c;
                } else {
                  firstNameCol = c;
                }
              } else if (hTop.contains('المجموع') || hTop == 'total') {
                totalGroupStart = c;
              } else if (h.contains('غير مبرر') ||
                  h.contains('بدون مبرر') ||
                  h.contains('non justifi') ||
                  RegExp(r'\b(nj|n\.j)\b').hasMatch(h)) {
                unjCol = c;
              } else if (h.contains('مبرر') || h.contains('justifi')) {
                jusCol = c;
              } else if (RegExp(r'^([1-9]|[12]\d|3[01])$')
                  .hasMatch(_normalizeArabicDigits(hTop))) {
                dailyCols.add(c);
              }
            }

            // استخراج أعمدة المجموع الأربعة الرسمية في مسار: [يوم غير مبرر، يوم مبرر، ساعة غير مبرر، ساعة مبرر]
            if (totalGroupStart != -1 && rIdx + 1 < rows.length) {
              final List<int> daySummaryCols = [];
              final List<int> hourSummaryCols = [];
              final int endCol = (totalGroupStart + 6 < nextRow.length)
                  ? totalGroupStart + 6
                  : nextRow.length;
              for (int c = totalGroupStart; c < endCol; c++) {
                final sub = nextRow[c].trim();
                if (sub == 'يوم' || sub.contains('يوم')) {
                  daySummaryCols.add(c);
                } else if (sub == 'ساعة' ||
                    sub.contains('ساعة') ||
                    sub.contains('ساعات')) {
                  hourSummaryCols.add(c);
                }
              }
              if (daySummaryCols.isNotEmpty) unjDaysCol = daySummaryCols[0];
              if (daySummaryCols.length >= 2) jusDaysCol = daySummaryCols[1];
              if (hourSummaryCols.isNotEmpty) unjCol = hourSummaryCols[0];
              if (hourSummaryCols.length >= 2) jusCol = hourSummaryCols[1];
              if (daySummaryCols.isNotEmpty || hourSummaryCols.isNotEmpty) {
                rIdx++;
              }
            } else {
              // حالة بديلة: إذا وُجدت أعمدة يوم/ساعة متتالية بدون عنوان "المجموع"
              final List<int> daySummaryCols = [];
              final List<int> hourSummaryCols = [];
              for (int c = 0; c < nextRow.length; c++) {
                final sub = nextRow[c].trim();
                if (sub == 'يوم') daySummaryCols.add(c);
                if (sub == 'ساعة') hourSummaryCols.add(c);
              }
              if (daySummaryCols.length >= 2 && hourSummaryCols.length >= 2) {
                unjDaysCol = daySummaryCols[0];
                jusDaysCol = daySummaryCols[1];
                unjCol = hourSummaryCols[0];
                jusCol = hourSummaryCols[1];
                rIdx++;
              }
            }
            continue;
          }

          String code = '';
          int codeIdx = -1;
          for (int c = 0; c < row.length && c <= 8; c++) {
            final v = _normalizeArabicDigits(row[c]).trim().toUpperCase();
            if (RegExp(r'^[A-Z]\d{7,11}$').hasMatch(v)) {
              code = v;
              codeIdx = c;
              break;
            }
          }
          if (code.isEmpty) continue;

          String stName = '';
          if (lastNameCol != -1 || firstNameCol != -1) {
            final last = (lastNameCol != -1 && lastNameCol < row.length)
                ? row[lastNameCol].trim()
                : '';
            final first = (firstNameCol != -1 && firstNameCol < row.length)
                ? row[firstNameCol].trim()
                : '';
            stName = '$last $first'.trim();
          } else if (nameCol != -1 && nameCol < row.length) {
            stName = row[nameCol].trim();
          } else if (codeIdx + 1 < row.length) {
            stName = row[codeIdx + 1].trim();
          }

          String stCls = curCls;
          final stMatch = globalStudentsData.firstWhere(
            (s) => (s['code'] ?? '').toString().trim().toUpperCase() == code,
            orElse: () => <String, dynamic>{},
          );
          if (stMatch is Map && stMatch.isNotEmpty) {
            if (stCls.isEmpty)
              stCls = (stMatch['class'] ?? '').toString().trim();
            if (stName.isEmpty) {
              stName = (stMatch['name'] ?? stMatch['full_name'] ?? '')
                  .toString()
                  .trim();
            }
          }

          double pNum(int col) {
            if (col < 0 || col >= row.length) return 0.0;
            final clean = _normalizeArabicDigits(row[col])
                .replaceAll(',', '.')
                .replaceAll(RegExp(r'[^\d.]'), '')
                .trim();
            return double.tryParse(clean) ?? 0.0;
          }

          double unjDays = pNum(unjDaysCol);
          double jusDays = pNum(jusDaysCol);
          double unj = pNum(unjCol);
          double jus = pNum(jusCol);
          double tot = pNum(totCol);
          double days = (unjDaysCol != -1 || jusDaysCol != -1)
              ? (unjDays + jusDays)
              : pNum(daysCol);

          if (dailyCols.isNotEmpty &&
              unjCol == -1 &&
              jusCol == -1 &&
              unjDaysCol == -1 &&
              tot == 0) {
            for (final dc in dailyCols) {
              if (dc >= row.length) continue;
              final v = _normalizeArabicDigits(row[dc]).trim().toUpperCase();
              if (v.isEmpty || v == '0' || v == '-') continue;
              final n = double.tryParse(v.replaceAll(',', '.'));
              if (n != null && n > 0) {
                unj += n;
              } else if (v.contains('X') ||
                  v.contains('A') ||
                  v.contains('غ')) {
                unjDays += 1;
              }
            }
            days = unjDays + jusDays;
            tot = unj + jus;
          } else if (tot == 0) {
            tot = unj + jus;
          } else if (unj == 0 && jus == 0 && tot > 0) {
            unj = tot;
          }

          parsedRows.add({
            'code': code,
            'name': stName,
            'class': stCls.isEmpty ? 'غير محدد' : stCls,
            'month': detMonth,
            'unjustified_days': double.parse(unjDays.toStringAsFixed(2)),
            'justified_days': double.parse(jusDays.toStringAsFixed(2)),
            'unjustified_hours': double.parse(unj.toStringAsFixed(2)),
            'justified_hours': double.parse(jus.toStringAsFixed(2)),
            'total_hours': double.parse(tot.toStringAsFixed(2)),
            'absent_days': double.parse(days.toStringAsFixed(2)),
            'imported_at': importStamp,
          });
          importedCount++;
        }
      }

      for (final file in files) {
        try {
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty) {
            failedFiles.add('${file.name} (ملف فارغ)');
            continue;
          }
          if (file.name.toLowerCase().endsWith('.csv')) {
            String txt = _decodeCsvBytesSmart(bytes);
            if (txt.startsWith('\ufeff')) txt = txt.substring(1);
            final delim = txt.contains(';') ? ';' : ',';
            final csv = CsvToListConverter(
              fieldDelimiter: delim,
              shouldParseNumbers: false,
            ).convert(txt);
            parseRows(
              csv
                  .map((r) => r
                      .map((c) => c.toString().replaceAll('"', '').trim())
                      .toList())
                  .toList(),
              file.name,
            );
          } else {
            if (_isBinaryXls(bytes)) {
              failedFiles.add(
                  '${file.name} (صيغة Excel القديمة .xls — أعد حفظه بصيغة .xlsx)');
              continue;
            }
            final sheetsMap = _readXlsxSheetsSmart(bytes);
            for (final entry in sheetsMap.entries) {
              if (entry.key.trim().toLowerCase() == 'style') continue;
              if (entry.value.isNotEmpty) {
                parseRows(entry.value, entry.key);
              }
            }
          }
        } catch (err) {
          failedFiles.add('${file.name} ($err)');
        }
      }

      for (final item in parsedRows) {
        final c = (item['code'] ?? '').toString().trim().toUpperCase();
        final m = (item['month'] ?? '').toString().trim();
        globalMonthlyAbsenceRows.removeWhere((o) =>
            o is Map &&
            (o['code'] ?? '').toString().trim().toUpperCase() == c &&
            (o['month'] ?? '').toString().trim() == m);
        globalMonthlyAbsenceRows.add(item);
      }

      final updatedConductCount =
          await ConductBehaviorManager.applyMonthlyAbsenceBreakdown(
        schoolCode: _schoolCode,
        monthlyRows: globalMonthlyAbsenceRows,
        preserveManualBase: preserveManualBase,
        sourceLabel: 'استيراد الغياب الشهري (مسار)',
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'saved_monthly_absence_data_${_schoolCode}_$_adminPhone',
          jsonEncode(globalMonthlyAbsenceRows));
      try {
        await ScalableSchoolCloudService.uploadBaseDataInChunks(
          schoolCode: _schoolCode,
          schoolName: _schoolName,
          regionInfo: _regionInfo,
          students: globalStudentsData,
          tuteurs: globalTuteursDb,
          teachers: globalProfsRows,
          timetable: globalTimetableRows,
          notes: globalNotesRows,
          monthlyAbsence: globalMonthlyAbsenceRows,
        ).timeout(const Duration(seconds: 12));
      } catch (_) {}

      if (mounted) {
        setState(() {
          _monthlyAbsenceStatus = importedCount > 0
              ? '✅ تم الاستيراد (${globalMonthlyAbsenceRows.length} سجل | آخر تحيين: $importStamp)'
              : '⚠️ لا توجد سجلات صالحة';
        });
        final msg = StringBuffer(
          '✅ تم استيراد $importedCount سجل غياب شهري وتحديث المواظبة والسلوك لـ $updatedConductCount تلميذ (تراكمياً حسب الأشهر).',
        );
        if (failedFiles.isNotEmpty) {
          msg.writeln('\n⚠️ ملفات تعذرت قراءتها:');
          for (final ff in failedFiles) {
            msg.writeln('• $ff');
          }
        }
        showDialog(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(
                failedFiles.isEmpty
                    ? '✅ اكتمل دمج الغياب الشهري'
                    : '⚠️ اكتمل مع تنبيهات',
                style: TextStyle(
                  color: failedFiles.isEmpty
                      ? const Color(0xFF34D399)
                      : const Color(0xFFFDE047),
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Text(msg.toString(),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12.5, height: 1.45)),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('موافق',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ خطأ: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildActionCard(
      {required String title,
      required String subtitle,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return Card(
      color: AppThemeHelper.surface(context),
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppThemeHelper.border(context), width: 0.8),
      ),
      child: ListTile(
        leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.18),
            child: Icon(icon, color: color)),
        title: Text(title,
            style: TextStyle(
                color: AppThemeHelper.textPrimary(context),
                fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle,
            style: TextStyle(
                color: AppThemeHelper.textSecondary(context), fontSize: 12)),
        trailing: Icon(Icons.arrow_forward_ios,
            size: 16, color: AppThemeHelper.textSecondary(context)),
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
        _tuteurStatus =
            '⏳ جاري القراءة...'; // (أو _eleveStatus على حساب الدالة)
      });

      int totalCount = 0;
      String content = _decodeCsvBytesSmart(bytes);
      if (content.startsWith('\ufeff')) {
        content = content.substring(1);
      }
      List<String> lines = content.split(RegExp(r'\r\n|\n|\r'));

      Map<String, Map<String, String>> tempTuteurDb = {};

      for (var line in lines) {
        try {
          if (line.trim().isEmpty) continue;
          List<String> row = line.split(line.contains(';') ? ';' : ',');
          if (row.length < 15) continue;
          List<String> r = row
              .map((v) => v.trim().replaceAll('"', '').replaceAll("'", ''))
              .toList();

          String studentCode = '';
          for (var val in r) {
            if (val.length >= 8 &&
                RegExp(r'^[A-Za-z]\d{8,10}$').hasMatch(val)) {
              studentCode = val;
              break;
            }
          }
          if (studentCode.isEmpty) continue;

          String tuteurCin = r.length > 7 ? r[7] : '';
          String tuteurFirst = r.length > 8 ? r[8] : '';
          String tuteurLast = r.length > 9 ? r[9] : '';
          String tuteurName = "$tuteurFirst $tuteurLast".trim();
          if (tuteurName.isEmpty) tuteurName = 'غير متوفر';

          String profession =
              r.length > 12 && r[12].isNotEmpty ? r[12] : 'غير متوفر';
          String tuteurPhone =
              r.length > 13 && r[13].startsWith('0') ? r[13] : 'غير متوفر';
          String address =
              r.length > 14 && r[14].isNotEmpty ? r[14] : 'غير متوفر';
          String dadFirst = r.length > 16 && r[16].isNotEmpty ? r[16] : '';
          String dadLast = r.length > 17 && r[17].isNotEmpty ? r[17] : '';
          String fatherName = "$dadFirst $dadLast".trim();
          if (fatherName.isEmpty) fatherName = 'غير متوفر';
          String fatherPhone =
              r.length > 21 && r[21].startsWith('0') ? r[21] : 'غير متوفر';
          String momFirst = r.length > 24 && r[24].isNotEmpty ? r[24] : '';
          String momLast = r.length > 25 && r[25].isNotEmpty ? r[25] : '';
          String motherName = "$momFirst $momLast".trim();
          if (motherName.isEmpty) motherName = 'غير متوفر';
          String motherPhone =
              (r.length > 29 && r[29].startsWith('0')) ? r[29] : 'غير متوفر';

          tempTuteurDb[studentCode] = {
            'tuteur_cin': tuteurCin,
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

      // 🟢 1. استبدال بيانات الأولياء مع الحفاظ على الأقنان السرية المحفوظة سابقاً
      tempTuteurDb.forEach((code, newInfo) {
        final oldInfo = globalTuteursDb[code] ?? {};
        if (oldInfo['massar_pass_eleve'] != null)
          newInfo['massar_pass_eleve'] = oldInfo['massar_pass_eleve']!;
        if (oldInfo['massar_pass_tuteur'] != null)
          newInfo['massar_pass_tuteur'] = oldInfo['massar_pass_tuteur']!;
      });
      globalTuteursDb.clear();
      globalTuteursDb = Map.from(tempTuteurDb);

      // 🟢 2. تحيين بيانات الأرقام في القائمة الرئيسية للتلاميذ
      for (var i = 0; i < globalStudentsData.length; i++) {
        String code = globalStudentsData[i]['code'];
        var info = globalTuteursDb[code] ?? {};
        globalStudentsData[i]['tuteur_cin'] = info['tuteur_cin'] ?? '';
        globalStudentsData[i]['tuteur_name'] =
            info['tuteur_name'] ?? 'غير متوفر';
        globalStudentsData[i]['tuteur_phone'] =
            info['tuteur_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['father_name'] =
            info['father_name'] ?? 'غير متوفر';
        globalStudentsData[i]['father_phone'] =
            info['father_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['mother_name'] =
            info['mother_name'] ?? 'غير متوفر';
        globalStudentsData[i]['mother_phone'] =
            info['mother_phone'] ?? 'غير متوفر';
        globalStudentsData[i]['profession'] = info['profession'] ?? 'غير متوفر';
        globalStudentsData[i]['address'] = info['address'] ?? 'غير متوفر';
      }

      final prefs = await SharedPreferences.getInstance();
      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.setString(
          'saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
      await prefs.setString(
          'saved_students_db_$storageKey', jsonEncode(globalStudentsData));

      if (_schoolCode.isNotEmpty) {
        try {
          await ScalableSchoolCloudService.uploadBaseDataInChunks(
            schoolCode: _schoolCode,
            schoolName: _schoolName,
            regionInfo: _regionInfo,
            students: globalStudentsData,
            tuteurs: globalTuteursDb,
            teachers: globalProfsRows,
            timetable: globalTimetableRows,
            notes: globalNotesRows,
          ).timeout(const Duration(seconds: 12));
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _tuteurStatus = '✅ الأولياء ($totalCount)';
          _isLoading = false;
        });
        showDialog(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('✅ تم تحيين ملف الأولياء بنجاح',
                  style: TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: Text(
                  'تم استيراد وتحديث بيانات $totalCount ولي أمر (شاملة ر.ب.و من العمود H) وحفظها بنجاح.',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('موافق',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _tuteurStatus = '❌ خطأ';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر قراءة ملف الأولياء: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }
  String _formatMassarBirthDate(dynamic cell, [String fallbackRaw = '']) {
    String raw = cell != null ? _extractExcelCellText(cell).trim() : '';
    if (raw.isEmpty) raw = fallbackRaw.trim();
    if (raw.isEmpty || raw == 'null' || raw == 'nan') return '';
    raw = _normalizeArabicDigits(raw);

    // 1. إذا كان مخزناً في إكسل كرقم تسلسلي للتاريخ (مثلاً 39918 أو 39918.0)
    final numVal = double.tryParse(raw.replaceAll(',', '.'));
    if (numVal != null && numVal >= 15000 && numVal <= 65000) {
      final dt = DateTime(1899, 12, 30).add(Duration(days: numVal.round()));
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    }

    // 2. تنظيف أي وقت مرفق بالتاريخ
    final clean = raw.split(RegExp(r'[T\s]+')).first.trim();
    final ymd = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(clean);
    if (ymd != null) {
      return '${ymd.group(3)!.padLeft(2, '0')}/${ymd.group(2)!.padLeft(2, '0')}/${ymd.group(1)}';
    }
    final dmy = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(clean);
    if (dmy != null) {
      return '${dmy.group(1)!.padLeft(2, '0')}/${dmy.group(2)!.padLeft(2, '0')}/${dmy.group(3)}';
    }
    return clean;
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
      // 🟢 حفظ نسخة مؤقتة من الأقنان السرية والبيانات السابقة قبل استبدال ملف التلاميذ
      final Map<String, Map<String, dynamic>> oldStudentsMap = {};
      for (var s in globalStudentsData) {
        String c = (s['code'] ?? '').toString().trim();
        if (c.isNotEmpty) oldStudentsMap[c] = Map<String, dynamic>.from(s);
      }

      var excel = Excel.decodeBytes(bytes);
      Map<String, List<List<String>>> smartSheets = {};
      try {
        smartSheets = _readXlsxSheetsSmart(bytes);
      } catch (_) {}

      for (var sheetName in excel.tables.keys) {
        if (sheetName.toLowerCase().contains('tuteur') ||
            ['Mère', 'Elève', 'data'].contains(sheetName)) continue;
        var sheet = excel.tables[sheetName];
        if (sheet == null) continue;
        final smartRows = smartSheets[sheetName] ?? const <List<String>>[];

        int dobColIdx = 5; // العمود F افتراضياً
        for (int rIdx = 0; rIdx < sheet.rows.length; rIdx++) {
          final row = sheet.rows[rIdx];
          for (int c = 0; c < row.length; c++) {
            final hdr = (row[c]?.value?.toString() ?? '').trim();
            if (hdr.contains('تاريخ الإزدياد') || hdr.contains('تاريخ الازدياد')) {
              dobColIdx = c;
              break;
            }
          }
          try {
            if (row.isEmpty) continue;

            for (int c = 0; c < row.length; c++) {
              var cell = row[c];
              if (cell != null && cell.value != null) {
                String val = cell.value.toString().trim();

                if (val.contains('المؤسسة:')) {
                  if (c + 1 < row.length &&
                      row[c + 1] != null &&
                      row[c + 1]?.value != null) {
                    String sName = row[c + 1]!.value.toString().trim();
                    if (sName.isNotEmpty) extractedSchoolName = sName;
                  }
                } else if ((val.contains('الثانوية') ||
                        val.contains('الإعدادية') ||
                        val.contains('مدرسة') ||
                        val.contains('مجموعة مدارس')) &&
                    !val.contains('المؤسسة:')) {
                  extractedSchoolName =
                      val.replaceAll('مؤسسة', '').replaceAll(':', '').trim();
                }

                if (val.contains('المديرية الإقليمية') ||
                    val.contains('إقليم:')) {
                  if (c + 1 < row.length &&
                      row[c + 1] != null &&
                      row[c + 1]?.value != null) {
                    String rInfo = row[c + 1]!.value.toString().trim();
                    if (rInfo.isNotEmpty) extractedRegion = rInfo;
                  } else if (val.contains('إقليم:')) {
                    extractedRegion = val;
                  }
                }
              }
            }

            if (row.length > 2) {
              String getVal(int index) => (index < row.length &&
                      row[index] != null &&
                      row[index]?.value != null)
                  ? row[index]!.value.toString().trim()
                  : '';
              String code = getVal(1);
              String col2 = getVal(2);
              String col3 = getVal(3);

              if (code.isEmpty ||
                  code.length < 5 ||
                  !RegExp(r'^[A-Za-z]').hasMatch(code)) {
                for (var cell in row) {
                  String val = (cell != null && cell.value != null)
                      ? cell.value.toString().trim()
                      : '';
                  if (val.length >= 6 &&
                      RegExp(r'[A-Za-z]').hasMatch(val) &&
                      RegExp(r'\d').hasMatch(val)) {
                    code = val;
                    break;
                  }
                }
              }

              if (code.isEmpty || col2.isEmpty || col3.isEmpty) continue;
              if (col3.contains('الإسم') ||
                  col2.contains('النسب') ||
                  col3.contains('النوع')) continue;

              String fullName = "$col3 $col2".trim();
              var info = globalTuteursDb[code] ?? {};
              var oldSt = oldStudentsMap[code] ?? {};

              String savedPassTuteur = (info['massar_pass_tuteur'] != null &&
                      info['massar_pass_tuteur'] != 'XXXXX' &&
                      info['massar_pass_tuteur'].toString().isNotEmpty)
                  ? info['massar_pass_tuteur'].toString()
                  : ((oldSt['massar_pass_tuteur'] != null &&
                          oldSt['massar_pass_tuteur'] != 'XXXXX' &&
                          oldSt['massar_pass_tuteur'].toString().isNotEmpty)
                      ? oldSt['massar_pass_tuteur'].toString()
                      : 'XXXXX');

              String savedPassEleve = (info['massar_pass_eleve'] != null &&
                      info['massar_pass_eleve'] != 'XXXXX' &&
                      info['massar_pass_eleve'].toString().isNotEmpty)
                  ? info['massar_pass_eleve'].toString()
                  : ((oldSt['massar_pass_eleve'] != null &&
                          oldSt['massar_pass_eleve'] != 'XXXXX' &&
                          oldSt['massar_pass_eleve'].toString().isNotEmpty)
                      ? oldSt['massar_pass_eleve'].toString()
                      : 'XXXXX');

              String gender = (row.length > 4 && row[4] != null)
                  ? _extractExcelCellText(row[4]).trim()
                  : 'ذكر';
              if (gender.isEmpty) gender = 'ذكر';
              final String smartDobFallback =
              (rIdx < smartRows.length && dobColIdx < smartRows[rIdx].length)
                  ? smartRows[rIdx][dobColIdx]
                  : '';
              String birthDate = _formatMassarBirthDate(
                (row.length > dobColIdx) ? row[dobColIdx] : null,
                smartDobFallback,
              );
              if (birthDate.isEmpty && dobColIdx != 5) {
                final String smartColF =
                (rIdx < smartRows.length && 5 < smartRows[rIdx].length)
                    ? smartRows[rIdx][5]
                    : '';
                birthDate = _formatMassarBirthDate(
                  (row.length > 5) ? row[5] : null,
                  smartColF,
                );
              }
              String birthPlace = (row.length > 6 && row[6] != null)
                  ? _extractExcelCellText(row[6]).trim()
                  : '';

              loadedData.add({
                'name': fullName,
                'surname': col2,
                'firstname': col3,
                'gender': gender,
                'birth_date': birthDate,
                'birth_place': birthPlace,
                'massar_pass_tuteur': savedPassTuteur,
                'massar_pass_eleve': savedPassEleve,
                'class': sheetName,
                'code': code,
                'tuteur_cin': info['tuteur_cin'] ?? oldSt['tuteur_cin'] ?? '',
                'tuteur_name':
                    info['tuteur_name'] ?? oldSt['tuteur_name'] ?? 'غير متوفر',
                'tuteur_phone': info['tuteur_phone'] ??
                    oldSt['tuteur_phone'] ??
                    'غير متوفر',
                'father_name':
                    info['father_name'] ?? oldSt['father_name'] ?? 'غير متوفر',
                'father_phone': info['father_phone'] ??
                    oldSt['father_phone'] ??
                    'غير متوفر',
                'mother_name':
                    info['mother_name'] ?? oldSt['mother_name'] ?? 'غير متوفر',
                'mother_phone': info['mother_phone'] ??
                    oldSt['mother_phone'] ??
                    'غير متوفر',
                'profession':
                    info['profession'] ?? oldSt['profession'] ?? 'غير متوفر',
                'address': info['address'] ?? oldSt['address'] ?? 'غير متوفر',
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

      await prefs.setString(
          'saved_students_db_$storageKey', jsonEncode(globalStudentsData));
      await prefs.setString('saved_school_name_$storageKey', _schoolName);
      await prefs.setString('saved_region_info_$storageKey', _regionInfo);
      await prefs.setString('saved_school_name', _schoolName);
      await prefs.setString('saved_region_info', _regionInfo);

      if (_schoolCode.isNotEmpty) {
        try {
          await ScalableSchoolCloudService.uploadBaseDataInChunks(
            schoolCode: _schoolCode,
            schoolName: _schoolName,
            regionInfo: _regionInfo,
            students: globalStudentsData,
            tuteurs: globalTuteursDb,
            teachers: globalProfsRows,
            timetable: globalTimetableRows,
            notes: globalNotesRows,
          ).timeout(const Duration(seconds: 12));
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _eleveStatus = '✅ التلاميذ (${loadedData.length})';
        });
        DocumentPrewarmService.schedulePrewarm(force: true);
        showDialog(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('✅ تم تحيين ملف التلاميذ بنجاح',
                  style: TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: Text(
                  'تم استيراد وتحديث بيانات ${loadedData.length} تلميذ (شاملة الجنس وتاريخ الازدياد) بنجاح.',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('موافق',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _eleveStatus = '❌ خطأ في القراءة';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر قراءة ملف التلاميذ: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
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
      globalNotesRows.clear();
      globalSubjectModels.clear();
      globalMonthlyAbsenceRows.clear();
      globalPendingMassarEdits.clear();

      String storageKey = '${_schoolCode}_$_adminPhone';
      await prefs.remove('saved_students_db_$storageKey');
      await prefs.remove('saved_tuteurs_db_$storageKey');
      await prefs.remove('saved_teachers_data');
      await prefs.remove('saved_timetable_data');
      await prefs.remove('saved_notes_data_$storageKey');
      await prefs.remove('saved_subject_models_$storageKey');
      await prefs.remove('saved_monthly_absence_data_$storageKey');
      await prefs.remove('school_custom_exams_$_schoolCode');

      await prefs.remove('saved_student_logs_$storageKey');
      await prefs.remove('saved_students_db');
      await prefs.remove('saved_tuteurs_db');
      await prefs.remove('saved_school_name');
      await prefs.remove('saved_region_info');
      await prefs.remove('saved_school_name_$storageKey');
      await prefs.remove('saved_region_info_$storageKey');

      try {
        final schoolRef =
            FirebaseFirestore.instance.collection('schools').doc(_schoolCode);
        for (final subCol in [
          'base_data',
          'student_archive',
          'teacher_archive',
          'phone_edits',
          'agenda_data'
        ]) {
          final snap = await schoolRef.collection(subCol).get();
          for (int i = 0; i < snap.docs.length; i += 400) {
            final batch = FirebaseFirestore.instance.batch();
            final end =
                (i + 400 > snap.docs.length) ? snap.docs.length : i + 400;
            for (int j = i; j < end; j++) {
              batch.delete(snap.docs[j].reference);
            }
            await batch.commit();
          }
        }
        await schoolRef.set({
          'school_name': 'مؤسسة تعليمية',
          'region': '',
          'student_chunks': 0,
          'notes_chunks': 0,
          'teachers_chunks': 0,
          'timetable_chunks': 0,
          'monthly_absence_chunks': 0,
          'pending_massar': [],
          'students_db': [],
          'tuteurs_db': {},
          'teachers_db': [],
          'timetable_db': [],
          'student_logs': {},
          'updated_at': FieldValue.serverTimestamp(),
          'notes_db': [],
          'subject_models_db': [],
        }, SetOptions(merge: false));
      } catch (_) {}

      setState(() {
        _notesStatus = 'لم يتم الاستيراد بعد';
        _subjectModelsStatus = 'لم يتم الاستيراد بعد';
        _agendaStatus = 'لم يتم الاستيراد بعد';
        _monthlyAbsenceStatus = 'لم يتم الاستيراد بعد';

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
          const SnackBar(
              content: Text('🗑️ تم مسح جميع البيانات محلياً وسحابياً بنجاح!'),
              backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  void _showConductTimestampsDialog() {
    String query = '';
    String filterMode = 'all'; // 'all' | 'updated' | 'never'

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDState) {
          final qNorm = _normArKey(query);
          final items = globalStudentsData.where((raw) {
            if (raw is! Map) return false;
            final code = (raw['code'] ?? '').toString().trim().toUpperCase();
            final name = (raw['name'] ?? raw['full_name'] ?? '').toString();
            final cls = (raw['class'] ?? '').toString();
            final rec = ConductBehaviorManager.getRecord(code);
            final updatedAt = (rec['updated_at'] ?? '').toString().trim();

            if (filterMode == 'updated' && updatedAt.isEmpty) return false;
            if (filterMode == 'never' && updatedAt.isNotEmpty) return false;
            if (qNorm.isEmpty) return true;
            return _normArKey('$name $cls $code').contains(qNorm);
          }).toList()
            ..sort((a, b) {
              final ca = (a['code'] ?? '').toString().trim().toUpperCase();
              final cb = (b['code'] ?? '').toString().trim().toUpperCase();
              final ta =
                  (ConductBehaviorManager.getRecord(ca)['updated_at'] ?? '')
                      .toString();
              final tb =
                  (ConductBehaviorManager.getRecord(cb)['updated_at'] ?? '')
                      .toString();
              return tb.compareTo(ta);
            });

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.schedule, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '⏱️ سجل توقيت آخر تعديل للغياب والسلوك',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 560,
                height: 460,
                child: Column(
                  children: [
                    TextField(
                      onChanged: (v) => setDState(() => query = v),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ، القسم، أو رمز مسار...',
                        hintStyle: const TextStyle(
                            color: Colors.white54, fontSize: 11.5),
                        prefixIcon: const Icon(Icons.search,
                            color: Color(0xFF38BDF8), size: 18),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ChoiceChip(
                          label: const Text('الكل',
                              style: TextStyle(fontSize: 11)),
                          selected: filterMode == 'all',
                          selectedColor: const Color(0xFFFDE047),
                          backgroundColor: const Color(0xFF111827),
                          labelStyle: TextStyle(
                            color: filterMode == 'all'
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) =>
                              setDState(() => filterMode = 'all'),
                        ),
                        ChoiceChip(
                          label: const Text('محيّن',
                              style: TextStyle(fontSize: 11)),
                          selected: filterMode == 'updated',
                          selectedColor: const Color(0xFF34D399),
                          backgroundColor: const Color(0xFF111827),
                          labelStyle: TextStyle(
                            color: filterMode == 'updated'
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) =>
                              setDState(() => filterMode = 'updated'),
                        ),
                        ChoiceChip(
                          label: const Text('لم يُحيّن بعد',
                              style: TextStyle(fontSize: 11)),
                          selected: filterMode == 'never',
                          selectedColor: const Color(0xFFF59E0B),
                          backgroundColor: const Color(0xFF111827),
                          labelStyle: TextStyle(
                            color: filterMode == 'never'
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) =>
                              setDState(() => filterMode = 'never'),
                        ),
                        Text(
                          '(${items.length} تلميذ)',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: items.isEmpty
                          ? const Center(
                              child: Text(
                                'لا توجد سجلات مطابقة.',
                                style: TextStyle(
                                    color: Colors.white60, fontSize: 12.5),
                              ),
                            )
                          : ListView.builder(
                              itemCount: items.length,
                              itemBuilder: (c, idx) {
                                final st = Map<String, dynamic>.from(
                                    items[idx] as Map);
                                final code = (st['code'] ?? '')
                                    .toString()
                                    .trim()
                                    .toUpperCase();
                                final name =
                                    (st['name'] ?? st['full_name'] ?? '')
                                        .toString();
                                final cls = (st['class'] ?? '').toString();
                                final rec =
                                    ConductBehaviorManager.getRecord(code);
                                final updatedAt =
                                    (rec['updated_at'] ?? '').toString().trim();
                                final unj = (rec['unjustified_hours'] as num?)
                                        ?.toDouble() ??
                                    0.0;
                                final jus = (rec['justified_hours'] as num?)
                                        ?.toDouble() ??
                                    0.0;
                                final mb = rec['monthly_breakdown'] is Map
                                    ? Map<String, dynamic>.from(
                                        rec['monthly_breakdown'] as Map)
                                    : <String, dynamic>{};
                                final sortedMonths = mb.keys.toList()..sort();
                                final hist = rec['history_log'] is List
                                    ? List<dynamic>.from(
                                        rec['history_log'] as List)
                                    : <dynamic>[];

                                return Card(
                                  color: const Color(0xFF111827),
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: BorderSide(
                                      color: updatedAt.isNotEmpty
                                          ? const Color(0xFF10B981)
                                              .withValues(alpha: 0.45)
                                          : const Color(0xFF374151),
                                    ),
                                  ),
                                  child: ExpansionTile(
                                    tilePadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 2),
                                    childrenPadding: const EdgeInsets.fromLTRB(
                                        12, 0, 12, 10),
                                    iconColor: const Color(0xFFFDE047),
                                    collapsedIconColor: Colors.white54,
                                    title: Text(
                                      '$name ($cls)',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'غير مبرر: $unj س | مبرر: $jus س | مسار: $code',
                                          style: const TextStyle(
                                              color: Color(0xFF38BDF8),
                                              fontSize: 10.5),
                                        ),
                                        Text(
                                          updatedAt.isNotEmpty
                                              ? '🕒 آخر تعديل: $updatedAt'
                                              : '⚠️ لم يتم تحيين الغياب بعد',
                                          style: TextStyle(
                                            color: updatedAt.isNotEmpty
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFFFBBF24),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                    trailing: IconButton(
                                      tooltip: 'إضافة / تعديل الساعات',
                                      icon: const Icon(Icons.edit_calendar,
                                          color: Color(0xFFFDE047), size: 20),
                                      onPressed: () {
                                        _showConductManualUpdateDialog(
                                          st,
                                          () {
                                            setDState(() {});
                                            if (mounted) setState(() {});
                                          },
                                        );
                                      },
                                    ),
                                    children: [
                                      if (sortedMonths.isNotEmpty) ...[
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: sortedMonths.map((mKey) {
                                              final mMap = mb[mKey] is Map
                                                  ? Map<String, dynamic>.from(
                                                      mb[mKey] as Map)
                                                  : <String, dynamic>{};
                                              return Chip(
                                                backgroundColor:
                                                    const Color(0xFF1F2937),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                label: Text(
                                                  '$mKey: ${mMap['unj'] ?? 0}غ / ${mMap['jus'] ?? 0}م',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10),
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                      ],
                                      if (hist.isEmpty)
                                        const Align(
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'لا توجد تعديلات مسجلة في التاريخ الزمني بعد.',
                                            style: TextStyle(
                                                color: Colors.white54,
                                                fontSize: 11),
                                          ),
                                        )
                                      else
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: hist.map((rawH) {
                                            if (rawH is! Map)
                                              return const SizedBox.shrink();
                                            final h =
                                                Map<String, dynamic>.from(rawH);
                                            final ts = (h['timestamp'] ?? '')
                                                .toString();
                                            final src = (h['source'] ?? 'تعديل')
                                                .toString();
                                            final oldU = h['old_unj'];
                                            final newU = h['new_unj'] ?? 0;
                                            final oldJ = h['old_jus'];
                                            final newJ = h['new_jus'] ?? 0;
                                            final dU = (h['delta_unj'] as num?)
                                                ?.toDouble();
                                            final deltaTxt = dU == null
                                                ? ''
                                                : (dU >= 0
                                                    ? ' (+$dU)'
                                                    : ' ($dU)');
                                            final note = (h['note'] ?? '')
                                                .toString()
                                                .trim();

                                            return Container(
                                              width: double.infinity,
                                              margin: const EdgeInsets.only(
                                                  bottom: 4),
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF1F2937),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '• [$ts] $src\n'
                                                '  غير مبرر: ${oldU ?? '-'} ← $newU س$deltaTxt | مبرر: ${oldJ ?? '-'} ← $newJ س'
                                                '${note.isNotEmpty ? '\n  ملاحظة: $note' : ''}',
                                                style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 10.5,
                                                    height: 1.35),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                    ],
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
                  child: const Text('إغلاق',
                      style: TextStyle(color: Color(0xFF38BDF8))),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showConductManualUpdateDialog(
    Map<String, dynamic> student,
    VoidCallback onSaved,
  ) {
    final code = (student['code'] ?? '').toString().trim().toUpperCase();
    final name = (student['name'] ?? student['full_name'] ?? '').toString();
    final cls = (student['class'] ?? '').toString();
    final rec = ConductBehaviorManager.getRecord(code);
    final oldUnj = (rec['unjustified_hours'] as num?)?.toDouble() ?? 0.0;
    final oldJus = (rec['justified_hours'] as num?)?.toDouble() ?? 0.0;
    final lastTs = (rec['updated_at'] ?? '').toString().trim();

    String mode = 'add'; // 'add' | 'replace'
    final unjCtrl = TextEditingController(text: '0');
    final jusCtrl = TextEditingController(text: '0');
    final noteCtrl = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: Text(
              '🕒 تحيين ساعات الغياب: $name',
              style: const TextStyle(
                color: Color(0xFFFDE047),
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'القسم: $cls | رمز مسار: $code',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: lastTs.isNotEmpty
                            ? const Color(0xFF34D399)
                            : const Color(0xFFF59E0B),
                      ),
                    ),
                    child: Text(
                      'الرصيد الحالي: $oldUnj س غير مبررة | $oldJus س مبررة\n'
                      '${lastTs.isNotEmpty ? "آخر تعديل: $lastTs" : "⚠️ لم يتم تحيين هذا السجل مسبقاً"}',
                      style: TextStyle(
                        color: lastTs.isNotEmpty
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFBBF24),
                        fontSize: 11.5,
                        height: 1.4,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('إضافة (+) فوق الرصيد',
                            style: TextStyle(fontSize: 11)),
                        selected: mode == 'add',
                        selectedColor: const Color(0xFF10B981),
                        backgroundColor: const Color(0xFF111827),
                        labelStyle: TextStyle(
                          color: mode == 'add' ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (_) {
                          setDState(() {
                            mode = 'add';
                            unjCtrl.text = '0';
                            jusCtrl.text = '0';
                          });
                        },
                      ),
                      ChoiceChip(
                        label: const Text('تعديل الإجمالي مباشرة',
                            style: TextStyle(fontSize: 11)),
                        selected: mode == 'replace',
                        selectedColor: const Color(0xFF38BDF8),
                        backgroundColor: const Color(0xFF111827),
                        labelStyle: TextStyle(
                          color:
                              mode == 'replace' ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (_) {
                          setDState(() {
                            mode = 'replace';
                            unjCtrl.text = '$oldUnj';
                            jusCtrl.text = '$oldJus';
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: unjCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: mode == 'add'
                                ? 'إضافة غير مبرر (س)'
                                : 'إجمالي غير مبرر (س)',
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: jusCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: mode == 'add'
                                ? 'إضافة مبرر (س)'
                                : 'إجمالي مبرر (س)',
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'سبب / ملاحظة (مثال: غياب أسبوع 16 نونبر)',
                      filled: true,
                      fillColor: Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(),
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
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
                icon: const Icon(Icons.save, size: 15, color: Colors.white),
                label: const Text(
                  'حفظ مع التوقيت',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold),
                ),
                onPressed: () async {
                  final inputUnj = double.tryParse(
                          _normalizeArabicDigits(unjCtrl.text)
                              .replaceAll(',', '.')
                              .trim()) ??
                      0.0;
                  final inputJus = double.tryParse(
                          _normalizeArabicDigits(jusCtrl.text)
                              .replaceAll(',', '.')
                              .trim()) ??
                      0.0;

                  final double newUnj = double.parse(
                    (mode == 'add' ? (oldUnj + inputUnj) : inputUnj)
                        .clamp(0.0, 9999.0)
                        .toStringAsFixed(2),
                  );
                  final double newJus = double.parse(
                    (mode == 'add' ? (oldJus + inputJus) : inputJus)
                        .clamp(0.0, 9999.0)
                        .toStringAsFixed(2),
                  );

                  final mb = rec['monthly_breakdown'] is Map
                      ? Map<String, dynamic>.from(
                          rec['monthly_breakdown'] as Map)
                      : <String, dynamic>{};
                  if (mb.isEmpty) {
                    rec['manual_base_unj'] = newUnj;
                    rec['manual_base_jus'] = newJus;
                  } else {
                    final oldBaseU =
                        (rec['manual_base_unj'] as num?)?.toDouble() ?? 0.0;
                    final oldBaseJ =
                        (rec['manual_base_jus'] as num?)?.toDouble() ?? 0.0;
                    rec['manual_base_unj'] = double.parse(
                        (oldBaseU + (newUnj - oldUnj)).toStringAsFixed(2));
                    rec['manual_base_jus'] = double.parse(
                        (oldBaseJ + (newJus - oldJus)).toStringAsFixed(2));
                  }

                  rec['unjustified_hours'] = newUnj;
                  rec['justified_hours'] = newJus;
                  final nowStamp = ConductBehaviorManager.formatNowTimestamp();
                  ConductBehaviorManager.appendHistoryEntry(
                    rec,
                    source: mode == 'add'
                        ? 'إضافة ساعات غياب يدوياً'
                        : 'تعديل إجمالي الغياب يدوياً',
                    oldUnj: oldUnj,
                    newUnj: newUnj,
                    oldJus: oldJus,
                    newJus: newJus,
                    note: noteCtrl.text.trim(),
                    timestamp: nowStamp,
                  );

                  ConductBehaviorManager.records[code] = rec;
                  ConductBehaviorManager.lastUpdatedLabel =
                      'آخر تحيين يدوي: $nowStamp';
                  await ConductBehaviorManager.saveToStorage(_schoolCode);

                  if (ctx.mounted) Navigator.pop(ctx);
                  onSaved();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text('✅ تم تحديث غياب $name بتاريخ $nowStamp'),
                      backgroundColor: Colors.green,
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('مركز الاستيراد والبيانات',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          elevation: 0,
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: AppThemeHelper.pageGradient(context),
          ),
          child: ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              ElevatedButton.icon(
                onPressed: _confirmAndClearData,
                icon: const Icon(Icons.delete_forever, color: Colors.white),
                label: const Text('مسح جميع بيانات المؤسسة (إعادة ضبط)',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10))),
              ),
              const SizedBox(height: 24),
              Text('البيانات الأساسية (التلاميذ والأولياء)',
                  style: TextStyle(
                      color: AppThemeHelper.accentLink(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 14)),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(
                  color: AppThemeHelper.surface(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppThemeHelper.border(context), width: 0.8),
                ),
                child: _isLoading
                    ? const Center(
                        child:
                            CircularProgressIndicator(color: Color(0xFF38BDF8)))
                    : Row(
                        children: [
                          // 🟢 الزر الأصفر الخاص بإدارة واستيراد/تعديل الأولياء
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4.0),
                              child: ElevatedButton.icon(
                                onPressed:
                                    _showTuteursOptionsDialog, // 👈 استدعاء مباشر بدون أقواس زايدة
                                icon: const Icon(Icons.upload_file,
                                    color: Colors.black, size: 18),
                                label: Text(
                                  _tuteurStatus,
                                  style: const TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFDE047),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 10, horizontal: 6),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4.0),
                              child: ElevatedButton(
                                onPressed: _showStudentsFileOptionsDialog,
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF15803D),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12)),
                                child: Text(_eleveStatus,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold),
                                    textAlign: TextAlign.center),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 24),
              Text('استيراد ملفات القن السري (مسار)',
                  style: TextStyle(
                      color: AppThemeHelper.accentLink(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 14)),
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
                  final XFile? file = await openFile(
                      acceptedTypeGroups: <XTypeGroup>[csvGroup]);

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
              Text('استيراد الشؤون التربوية',
                  style: TextStyle(
                      color: AppThemeHelper.accentLink(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 14)),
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
                title: 'نموذج ورقة التنقيط (شعبة الآداب / شعبة العلوم)',
                subtitle: _subjectModelsStatus,
                icon: Icons.table_chart,
                color: _subjectModelsStatus.contains('✅')
                    ? Colors.green
                    : Colors.amber,
                onTap: _showSubjectModelsByStreamDialog,
              ),
              _buildActionCard(
                title: 'استعمال الزمن',
                subtitle: _timetableStatus,
                icon: Icons.calendar_month,
                color: _timetableStatus.contains('✅')
                    ? Colors.green
                    : Colors.purple,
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
                  final XFile? file = await openFile(
                      acceptedTypeGroups: <XTypeGroup>[csvGroup]);

                  if (file != null) {
                    // تنبيه: تأكد أن دالة _importEmploiDuTempsFile تستقبل متغير من نوع XFile وليس PlatformFile
                    await _importEmploiDuTempsFile(file);
                  }
                },
              ),
              _buildActionCard(
                title: 'أجندة الفروض والامتحانات والعطل (Excel)',
                subtitle: _agendaStatus,
                icon: Icons.event_available,
                color: _agendaStatus.contains('✅')
                    ? Colors.green
                    : Colors.deepOrangeAccent,
                onTap: _showAgendaImportOptionsDialog,
              ),
              _buildActionCard(
                title: 'الغياب الشهري حسب القسم (مسار Excel/CSV)',
                subtitle: _monthlyAbsenceStatus,
                icon: Icons.calendar_view_month,
                color: _monthlyAbsenceStatus.contains('✅')
                    ? Colors.green
                    : Colors.cyan,
                onTap: _showMonthlyAbsenceImportDialog,
              ),
              _buildActionCard(
                title: 'المواظبة والسلوك (تتبع وتنقيط)',
                subtitle:
                    '${ConductBehaviorManager.lastUpdatedLabel} (${ConductBehaviorManager.records.length} تلميذ)',
                icon: Icons.fact_check,
                color: Colors.redAccent,
                onTap: () async {
                  await ConductBehaviorManager.loadFromStorage(_schoolCode);
                  if (!context.mounted) return;
                  showDialog(
                    context: context,
                    builder: (ctx) => Directionality(
                      textDirection: TextDirection.rtl,
                      child: AlertDialog(
                        backgroundColor: const Color(0xFF1F2937),
                        title: const Text('📊 بوابة المواظبة والسلوك والتنقيط',
                            style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 15,
                                fontWeight: FontWeight.bold)),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(ConductBehaviorManager.lastUpdatedLabel,
                                style: const TextStyle(
                                    color: Color(0xFF38BDF8), fontSize: 12)),
                            const SizedBox(height: 12),
                            ListTile(
                              leading: const Icon(Icons.download,
                                  color: Color(0xFFF59E0B)),
                              title: const Text(
                                  '1. تصدير جدول الإكسل (المواظبة والسلوك)',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 13)),
                              subtitle: const Text(
                                  'ينشئ ملف إكسل جاهزاً بالأعمدة والتقارير المستخرجة',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 11)),
                              onTap: () async {
                                Navigator.pop(ctx);
                                await ConductBehaviorManager
                                    .exportExcelTemplate(
                                        context, globalStudentsData);
                              },
                            ),
                            const Divider(color: Color(0xFF374151)),
                            ListTile(
                              leading: const Icon(Icons.upload_file,
                                  color: Color(0xFF10B981)),
                              title: const Text('2. استيراد ملف الإكسل المعبأ',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 13)),
                              subtitle: const Text(
                                  'يحسب النقط على 20 ويربطها فوراً ببطاقة التلميذ مع حفظ التوقيت',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 11)),
                              onTap: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                Navigator.pop(ctx);
                                final count = await ConductBehaviorManager
                                    .importExcelFile(context, _schoolCode);
                                if (!mounted) return;
                                setState(() {});
                                messenger.showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          '✅ تم استيراد وتنقيط $count تلميذ بنجاح'),
                                      backgroundColor: Colors.green),
                                );
                              },
                            ),
                            const Divider(color: Color(0xFF374151)),
                            ListTile(
                              leading: const Icon(Icons.history,
                                  color: Color(0xFF38BDF8)),
                              title: const Text(
                                  '3. سجل توقيت آخر تحيين للغياب (لكل تلميذ)',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 13)),
                              subtitle: const Text(
                                  'يعرض التاريخ والساعة الدقيقة لكل تعديل قبل إضافة ساعات جديدة',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 11)),
                              onTap: () {
                                Navigator.pop(ctx);
                                _showConductTimestampsDialog();
                              },
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('إغلاق',
                                  style: TextStyle(color: Colors.grey))),
                        ],
                      ),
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
