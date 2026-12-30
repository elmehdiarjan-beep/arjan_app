part of 'main.dart';

class AbsenceMassarScreen extends StatefulWidget {
  const AbsenceMassarScreen({super.key});

  @override
  State<AbsenceMassarScreen> createState() => _AbsenceMassarScreenState();
}

class _AbsenceMassarScreenState extends State<AbsenceMassarScreen> {
  static const String _storageKey = 'arjan_absence_portal_records_v3';
  static const List<String> _hourLabels = [
    '8-9',
    '9-10',
    '10-11',
    '11-12',
    '14-15',
    '15-16',
    '16-17',
    '17-18',
  ];
  static const List<String> _dayEngOrder = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
  ];
  static const List<String> _dayArLabels = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
  ];

  String _schoolCode = 'XYZ';
  String _adminPhone = 'ADMIN';
  String _adminName = 'الإدارة';
  String _schoolName = 'مؤسسة تعليمية';

  String _selectedNiveau = 'TC';
  String _selectedClass = '';
  DateTime _selectedDate = DateTime.now();
  bool _trackByHour = true;
  String _targetPeriod = '0'; // '0'..'7' | 'MORNING' | 'AFTERNOON' | 'FULLDAY'

  Map<String, dynamic> _savedRecords = {};
  List<Map<String, dynamic>> _currentRows = [];
  bool _isLoading = true;
  bool _isSyncingEdge = false;

  final TextEditingController _quickInputCtrl = TextEditingController();
  final FocusNode _quickFocusNode = FocusNode();
  String _lastEntryMessage = '';
  bool _lastEntryAdded = true;
  List<Map<String, dynamic>> _quickMatches = [];

  @override
  void initState() {
    super.initState();
    _initPortalData();
  }

  @override
  void dispose() {
    _quickInputCtrl.dispose();
    _quickFocusNode.dispose();
    super.dispose();
  }

  String _normAr(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ');

  String _detectNiveau(String cls) {
    final up = cls.trim().toUpperCase();
    if (up.startsWith('2') || up.contains('2BAC')) return '2BAC';
    if (up.startsWith('1') || up.contains('1BAC')) return '1BAC';
    return 'TC';
  }

  String _dateKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
  String _sessionKey([String? cls, DateTime? dt]) =>
      '${cls ?? _selectedClass}__${_dateKey(dt ?? _selectedDate)}';

  String _weekdayToEngKey(DateTime dt) {
    if (dt.weekday >= DateTime.monday && dt.weekday <= DateTime.saturday) {
      return _dayEngOrder[dt.weekday - 1];
    }
    return '';
  }

  List<int> _getActiveDaySlots([String? cls, DateTime? dt]) {
    final targetClass = cls ?? _selectedClass;
    final targetDate = dt ?? _selectedDate;
    final dayKey = _weekdayToEngKey(targetDate);
    if (dayKey.isEmpty) return [];

    final sched = _getClassTimetableSlotsByDay(targetClass);
    final bool hasClassTimetable = sched.values.any((list) => list.isNotEmpty);
    if (!hasClassTimetable) {
      return const [0, 1, 2, 3, 4, 5, 6, 7];
    }
    return sched[dayKey] ?? const [];
  }

  void _ensureValidTargetPeriod(List<int> activeSlots) {
    if (activeSlots.isEmpty) {
      _targetPeriod = '0';
      return;
    }
    if (_targetPeriod == 'MORNING' && activeSlots.any((h) => h < 4)) return;
    if (_targetPeriod == 'AFTERNOON' && activeSlots.any((h) => h >= 4)) return;
    if (_targetPeriod == 'FULLDAY') return;
    final pInt = int.tryParse(_targetPeriod);
    if (pInt != null && activeSlots.contains(pInt)) return;
    _targetPeriod = '${activeSlots.first}';
  }

  List<String> _classesForNiveau(String niv) {
    final classes = globalStudentsData
        .map((s) => (s['class'] ?? s['classe'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .where((c) => niv == 'ALL' || _detectNiveau(c) == niv)
        .toList()
      ..sort();
    return classes;
  }

  Future<void> _initPortalData() async {
    final prefs = await SharedPreferences.getInstance();
    _schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    _adminPhone = (prefs.getString('admin_phone') ?? 'ADMIN').trim();
    _adminName = (prefs.getString('admin_name') ?? 'الإدارة').trim();
    _schoolName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';
    final storageKey = '${_schoolCode}_$_adminPhone';

    if (globalStudentsData.isEmpty) {
      final rawSt = prefs.getString('saved_students_db_$storageKey');
      if (rawSt != null) {
        try {
          globalStudentsData = jsonDecode(rawSt);
        } catch (_) {}
      }
    }
    if (globalTuteursDb.isEmpty) {
      final rawTut = prefs.getString('saved_tuteurs_db_$storageKey');
      if (rawTut != null) {
        try {
          final dec = Map<String, dynamic>.from(jsonDecode(rawTut));
          globalTuteursDb = dec
              .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
        } catch (_) {}
      }
    }
    if (globalTimetableRows.isEmpty) {
      final rawTt = prefs.getString('saved_timetable_data');
      if (rawTt != null) {
        try {
          globalTimetableRows = jsonDecode(rawTt);
        } catch (_) {}
      }
    }

    final rawRec = prefs.getString('${_storageKey}_$_schoolCode');
    if (rawRec != null && rawRec.isNotEmpty) {
      try {
        _savedRecords = Map<String, dynamic>.from(jsonDecode(rawRec));
      } catch (_) {}
    }

    final initialClasses = _classesForNiveau(_selectedNiveau);
    if (initialClasses.isNotEmpty) {
      _selectedClass = initialClasses.first;
    } else {
      final allCls = _classesForNiveau('ALL');
      if (allCls.isNotEmpty) {
        _selectedNiveau = 'ALL';
        _selectedClass = allCls.first;
      }
    }

    _loadCurrentSession();
    if (mounted) setState(() => _isLoading = false);

    if (globalStudentsData.isEmpty && _schoolCode.isNotEmpty) {
      try {
        final cloud =
            await ScalableSchoolCloudService.loadAllBaseDataPartitioned(
                _schoolCode);
        if (cloud is Map && cloud.isNotEmpty && mounted) {
          final st = List<dynamic>.from(cloud['students'] ?? []);
          if (st.isNotEmpty) globalStudentsData = st;
          final tt = List<dynamic>.from(cloud['timetable'] ?? []);
          if (tt.isNotEmpty) globalTimetableRows = tt;
          final tut = Map<String, dynamic>.from(cloud['tuteurs'] ?? {});
          if (tut.isNotEmpty) {
            globalTuteursDb = tut
                .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
          }
          setState(() {
            final cls = _classesForNiveau(_selectedNiveau);
            if (_selectedClass.isEmpty && cls.isNotEmpty) {
              _selectedClass = cls.first;
            }
            _loadCurrentSession();
          });
        }
      } catch (_) {}
    }
  }

  void _loadCurrentSession() {
    if (_selectedClass.isEmpty) {
      _currentRows = [];
      return;
    }
    final activeSlots = _getActiveDaySlots();
    _ensureValidTargetPeriod(activeSlots);

    final list = globalStudentsData
        .where((s) =>
            (s['class'] ?? s['classe'] ?? '').toString().trim() ==
            _selectedClass)
        .map((s) => Map<String, dynamic>.from(s as Map))
        .toList()
      ..sort((a, b) => (a['name'] ?? a['full_name'] ?? '')
          .toString()
          .compareTo((b['name'] ?? b['full_name'] ?? '').toString()));

    final existingSession = _savedRecords[_sessionKey()];
    final List savedList =
        (existingSession is Map && existingSession['students'] is List)
            ? existingSession['students'] as List
            : [];

    _currentRows = list.asMap().entries.map((entry) {
      final idx = entry.key;
      final st = entry.value;
      final code = (st['code'] ?? st['massar'] ?? '').toString().trim();
      final name = (st['name'] ?? st['full_name'] ?? '').toString().trim();
      final tut = globalTuteursDb[code] ?? {};
      final rawPhone = (tut['tuteur_phone'] ??
              st['tuteur_phone'] ??
              tut['father_phone'] ??
              st['father_phone'] ??
              tut['mother_phone'] ??
              st['mother_phone'] ??
              '')
          .toString();
      final phones = extractPhoneNumbers(rawPhone);

      Map<String, dynamic>? savedSt;
      for (final s in savedList) {
        if (s is Map && (s['code'] ?? '').toString().trim() == code) {
          savedSt = Map<String, dynamic>.from(s);
          break;
        }
      }

      List<bool> hours = List<bool>.filled(8, false);
      if (savedSt != null && savedSt['hours'] is List) {
        final rawH = savedSt['hours'] as List;
        for (int i = 0; i < 8 && i < rawH.length; i++) {
          hours[i] = rawH[i] == true;
        }
      }

      return <String, dynamic>{
        'rt': idx + 1,
        'code': code,
        'name': name,
        'phone': phones.isNotEmpty ? phones.first : '',
        'hours': hours,
        'jour': (savedSt?['jour'] ?? '').toString(),
        'type': (savedSt?['type'] ?? 'A').toString(),
        'justifie': savedSt?['justifie'] == true,
        'preSaved': savedSt != null,
      };
    }).toList();

    _quickMatches = [];
  }

  void _syncRowDerivedState(Map<String, dynamic> row) {
    final hours = row['hours'] as List<bool>;
    final m = hours.sublist(0, 4).any((e) => e);
    final s = hours.sublist(4, 8).any((e) => e);
    if (m && s) {
      row['jour'] = 'J';
    } else if (m) {
      row['jour'] = 'M';
    } else if (s) {
      row['jour'] = 'S';
    } else {
      row['jour'] = '';
      row['justifie'] = false;
    }
    row['type'] = (m || s) ? 'A' : '';
  }

  List<Map<String, dynamic>> _findQuickMatches(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return [];
    if (RegExp(r'^\d+$').hasMatch(q)) {
      final numVal = int.tryParse(q);
      final exact = _currentRows.where((r) => r['rt'] == numVal).toList();
      if (exact.isNotEmpty) return exact;
      return _currentRows
          .where((r) => r['rt'].toString().startsWith(q))
          .toList();
    }
    final normQ = _normAr(q);
    final startsFull = <Map<String, dynamic>>[];
    final startsWord = <Map<String, dynamic>>[];
    final containsAny = <Map<String, dynamic>>[];
    for (final r in _currentRows) {
      final nn = _normAr(r['name'].toString());
      final nc = r['code'].toString().toLowerCase();
      if (nc.startsWith(normQ) || nn.startsWith(normQ)) {
        startsFull.add(r);
      } else if (nn.split(' ').any((part) => part.startsWith(normQ))) {
        startsWord.add(r);
      } else if (nn.contains(normQ)) {
        containsAny.add(r);
      }
    }
    return [...startsFull, ...startsWord, ...containsAny];
  }

  void _applyQuickToggle(Map<String, dynamic> row) {
    final activeSlots = _getActiveDaySlots();
    if (activeSlots.isEmpty) return;

    final hours = row['hours'] as List<bool>;
    String periodTxt = '';
    if (_targetPeriod == 'MORNING') {
      final mSlots = activeSlots.where((i) => i < 4).toList();
      if (mSlots.isEmpty) return;
      final allM = mSlots.every((i) => hours[i]);
      for (final i in mSlots) {
        hours[i] = !allM;
      }
      periodTxt = 'الصباح';
    } else if (_targetPeriod == 'AFTERNOON') {
      final sSlots = activeSlots.where((i) => i >= 4).toList();
      if (sSlots.isEmpty) return;
      final allS = sSlots.every((i) => hours[i]);
      for (final i in sSlots) {
        hours[i] = !allS;
      }
      periodTxt = 'المساء';
    } else if (_targetPeriod == 'FULLDAY') {
      final allD = activeSlots.every((i) => hours[i]);
      for (final i in activeSlots) {
        hours[i] = !allD;
      }
      periodTxt = 'اليوم كامل';
    } else {
      final h = int.tryParse(_targetPeriod) ?? activeSlots.first;
      hours[h] = !hours[h];
      periodTxt = _hourLabels[h];
    }
    _syncRowDerivedState(row);
    final isNowAbs = hours.any((e) => e);

    setState(() {
      _lastEntryAdded = isNowAbs;
      _lastEntryMessage = isNowAbs
          ? '✅ سُجّل غياب: [${row['rt']}] ${row['name']} ($periodTxt)'
          : '↩️ أُلغي: [${row['rt']}] ${row['name']} ($periodTxt)';
      _quickInputCtrl.clear();
      _quickMatches = [];
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _quickFocusNode.requestFocus();
    });
  }

  void _onQuickInputChanged(String val) {
    if (val.endsWith(' ')) {
      final trimmed = val.trim();
      if (trimmed.isEmpty) {
        _quickInputCtrl.clear();
        _quickFocusNode.requestFocus();
        return;
      }
      final matches = _findQuickMatches(trimmed);
      if (matches.isNotEmpty) {
        _applyQuickToggle(matches.first);
        return;
      }
    }
    setState(() => _quickMatches = _findQuickMatches(val));
  }

  Future<void> _saveCurrentSheet({bool silent = false}) async {
    if (_selectedClass.isEmpty) return;
    final absentOnly = _currentRows
        .where((r) =>
            (r['hours'] as List<bool>).any((e) => e) ||
            r['jour'].toString().isNotEmpty)
        .map((r) {
      r['preSaved'] = true;
      return <String, dynamic>{
        'rt': r['rt'],
        'code': r['code'],
        'name': r['name'],
        'hours': List<bool>.from(r['hours'] as List<bool>),
        'jour': r['jour'],
        'type': 'A',
        'justifie': r['justifie'] == true,
      };
    }).toList();

    _savedRecords[_sessionKey()] = {
      'classe': _selectedClass,
      'date': _dateKey(_selectedDate),
      'updatedAt': DateTime.now().toIso8601String(),
      'students': absentOnly,
    };

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        '${_storageKey}_$_schoolCode', jsonEncode(_savedRecords));

    if (!silent && mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '💾 تم حفظ غياب $_selectedClass بتاريخ ${_dateKey(_selectedDate)} (${absentOnly.length} متغيب)'),
          backgroundColor: const Color(0xFF15803D),
        ),
      );
    }
  }

  void _resetCurrentSheet() {
    setState(() {
      for (final r in _currentRows) {
        r['hours'] = List<bool>.filled(8, false);
        r['jour'] = '';
        r['type'] = '';
        r['justifie'] = false;
        r['preSaved'] = false;
      }
    });
  }

  Map<String, List<int>> _getClassTimetableSlotsByDay(String className) {
    final map = <String, Set<int>>{for (final d in _dayEngOrder) d: {}};
    final target = className.trim().toUpperCase();
    for (final raw in globalTimetableRows) {
      if (raw is! Map) continue;
      final cls = (raw['class'] ??
              raw['Students Sets'] ??
              raw['القسم'] ??
              raw['classe'] ??
              '')
          .toString()
          .trim()
          .toUpperCase();
      if (cls != target) continue;
      final dayRaw = (raw['day'] ?? raw['Day'] ?? raw['اليوم'] ?? '')
          .toString()
          .toLowerCase();
      final hourRaw = (raw['hour'] ?? raw['Hour'] ?? raw['الحصة'] ?? '')
          .toString()
          .toUpperCase()
          .replaceAll(' ', '');
      final isSoir = dayRaw.contains('_s') ||
          dayRaw.contains('soir') ||
          dayRaw.contains('مساء');
      String matchedDay = '';
      if (dayRaw.contains('lundi') ||
          dayRaw.contains('اثنين') ||
          dayRaw.contains('إثنين')) {
        matchedDay = 'lundi';
      } else if (dayRaw.contains('mardi') || dayRaw.contains('ثلاثاء')) {
        matchedDay = 'mardi';
      } else if (dayRaw.contains('mercredi') ||
          dayRaw.contains('اربعاء') ||
          dayRaw.contains('أربعاء')) {
        matchedDay = 'mercredi';
      } else if (dayRaw.contains('jeudi') || dayRaw.contains('خميس')) {
        matchedDay = 'jeudi';
      } else if (dayRaw.contains('vendredi') || dayRaw.contains('جمعة')) {
        matchedDay = 'vendredi';
      } else if (dayRaw.contains('samedi') || dayRaw.contains('سبت')) {
        matchedDay = 'samedi';
      }
      if (matchedDay.isEmpty) continue;
      int slot = -1;
      if (hourRaw == 'H1' ||
          hourRaw.startsWith('08:') ||
          hourRaw.startsWith('8:')) {
        slot = isSoir ? 4 : 0;
      } else if (hourRaw == 'H2' ||
          hourRaw.startsWith('09:') ||
          hourRaw.startsWith('9:')) {
        slot = isSoir ? 5 : 1;
      } else if (hourRaw == 'H3' || hourRaw.startsWith('10:')) {
        slot = isSoir ? 6 : 2;
      } else if (hourRaw == 'H4' || hourRaw.startsWith('11:')) {
        slot = isSoir ? 7 : 3;
      } else if (hourRaw == 'H5' || hourRaw.startsWith('14:')) {
        slot = 4;
      } else if (hourRaw == 'H6' || hourRaw.startsWith('15:')) {
        slot = 5;
      } else if (hourRaw == 'H7' || hourRaw.startsWith('16:')) {
        slot = 6;
      } else if (hourRaw == 'H8' || hourRaw.startsWith('17:')) {
        slot = 7;
      }
      if (slot >= 0 && slot <= 7) map[matchedDay]!.add(slot);
    }
    return map.map((k, v) {
      final sorted = v.toList()..sort();
      return MapEntry(k, sorted);
    });
  }

  // إرسال جماعي SMS + حفظ فوري في أرشيف بوابة أولياء الأمور (student_archive + SharedPreferences)
  Future<void> _openBulkSmsDialog() async {
    await _saveCurrentSheet(silent: true);
    final absentees = _currentRows
        .where((r) =>
            (r['hours'] as List<bool>).any((e) => e) ||
            r['jour'].toString().isNotEmpty)
        .toList();
    if (!mounted) return;
    if (absentees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا يوجد متغيبون في هاد التاريخ.'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    final dtStr = _dateKey(_selectedDate);
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppThemeHelper.surface(ctx),
          title: Text('📲 إرسال جماعي SMS (${absentees.length} متغيب)',
              style: TextStyle(
                  color: AppThemeHelper.accentTitle(ctx),
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 520,
            height: 360,
            child: ListView.separated(
              itemCount: absentees.length,
              separatorBuilder: (_, __) =>
                  Divider(color: AppThemeHelper.border(ctx), height: 8),
              itemBuilder: (_, i) {
                final st = absentees[i];
                final hrs = (st['hours'] as List<bool>)
                    .asMap()
                    .entries
                    .where((e) => e.value)
                    .map((e) => _hourLabels[e.key])
                    .join(' / ');
                final phone = st['phone'].toString();
                return ListTile(
                  dense: true,
                  title: Text('[${st['rt']}] ${st['name']} (${st['code']})',
                      style: TextStyle(
                          color: AppThemeHelper.textPrimary(ctx),
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                  subtitle: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'الحصص: $hrs  |  الهاتف: ',
                        style: TextStyle(
                          color: phone.isEmpty
                              ? Colors.redAccent
                              : AppThemeHelper.accentLink(ctx),
                          fontSize: 11,
                        ),
                      ),
                      SmartPhoneText(
                        phone: phone.isEmpty ? 'غير متوفر' : phone,
                        copyLabel: 'هاتف ولي الأمر',
                        style: TextStyle(
                          color: phone.isEmpty
                              ? Colors.redAccent
                              : AppThemeHelper.accentLink(ctx),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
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
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
              icon: const Icon(Icons.sms, size: 15, color: Colors.white),
              label: const Text('أرشفة + فتح SMS جماعي',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
              onPressed: () async {
                Navigator.pop(ctx);
                await _archiveAndSendBulkSms(absentees, dtStr);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _archiveAndSendBulkSms(
      List<Map<String, dynamic>> absentees, String dtStr) async {
    final prefs = await SharedPreferences.getInstance();
    final storageKey = '${_schoolCode}_$_adminPhone';
    Map<String, dynamic> logs = {};
    final rawLogs = prefs.getString('saved_student_logs_$storageKey');
    if (rawLogs != null && rawLogs.isNotEmpty) {
      try {
        logs = Map<String, dynamic>.from(jsonDecode(rawLogs));
      } catch (_) {}
    }

    final phones = <String>[];
    for (final st in absentees) {
      final code = st['code'].toString();
      final name = st['name'].toString();
      final phone = st['phone'].toString();
      final hrs = (st['hours'] as List<bool>)
          .asMap()
          .entries
          .where((e) => e.value)
          .map((e) => _hourLabels[e.key])
          .join(' / ');
      final msg =
          '$_schoolName: نخبركم بتسجيل غياب التلميذ(ة) $name ($_selectedClass) يوم $dtStr في الحصص: $hrs. المرجو التواصل مع الحراسة العامة.';

      if (phone.isNotEmpty && !phones.contains(phone)) phones.add(phone);

      final log = logs[code] is Map
          ? Map<String, dynamic>.from(logs[code] as Map)
          : <String, dynamic>{
              'calls_count': 0,
              'notifications_count': 0,
              'parent_visits': 0,
              'violation_type': 'غياب',
              'violation_count': 0,
              'responded': 'لا',
              'attended': 'لا',
              'resolved': 'لا',
              'history': [],
            };
      final hist = List<dynamic>.from(log['history'] ?? []);
      hist.add({
        'date': dtStr,
        'category': 'ملف الغياب و التاخر المتكرر',
        'violation': msg,
        'author': _adminName,
      });
      log['history'] = hist;
      log['notifications_count'] = (log['notifications_count'] ?? 0) + 1;
      log['last_violation'] = msg;
      log['archive_category'] = 'ملف الغياب و التاخر المتكرر';
      log['communication_type'] = 'SMS جماعي (بوابة الغياب) 📱';
      log['author'] = _adminName;
      logs[code] = log;

      unawaited(ScalableSchoolCloudService.saveSingleStudentArchive(
          _schoolCode, code, log));
      unawaited(ShardedArchiveService.logArchiveEntry(
        portal: 'بوابة الغياب',
        type: 'absence',
        title: 'غياب يومي $_selectedClass',
        message: msg,
        recipientName: name,
        recipientPhone: phone,
        className: _selectedClass,
        massarCode: code,
        channel: 'SMS',
      ));
    }

    await prefs.setString('saved_student_logs_$storageKey', jsonEncode(logs));
    await prefs.setString('backup_student_logs_$_schoolCode', jsonEncode(logs));

    if (phones.isNotEmpty) {
      final sep = (!kIsWeb && Platform.isIOS) ? ',' : ';';
      final body =
          '$_schoolName: نخبركم بتسجيل غياب ابنكم/ابنتكم عن الحصص الدراسية يوم $dtStr. المرجو التواصل مع الحراسة العامة.';
      final uri = Uri(
          scheme: 'sms',
          path: phones.join(sep),
          queryParameters: {'body': body});
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '✅ تم تسجيل ${absentees.length} غياب في أرشيف بوابة أولياء الأمور (${phones.length} رقم SMS)'),
          backgroundColor: const Color(0xFF15803D),
        ),
      );
    }
  }

  // دمج غير إتلافي (Non-Destructive Merge): يملأ فقط الخانات الفارغة ولا يمس أي غياب أو تبرير مسجل مسبقاً
  Future<Map<String, int>> _mergeWeeklyNonDestructive(
      Map<String, List<Map<String, dynamic>>> plan) async {
    int added = 0;
    int protectedCount = 0;
    int daysChanged = 0;

    final classSched = _getClassTimetableSlotsByDay(_selectedClass);
    final bool hasTimetable = classSched.values.any((l) => l.isNotEmpty);

    plan.forEach((dtStr, scannedList) {
      if (scannedList.isEmpty) return;
      final dt = DateTime.tryParse(dtStr);
      final dayEng = dt != null ? _weekdayToEngKey(dt) : '';
      final List<int> validDaySlots = (hasTimetable && dayEng.isNotEmpty)
          ? (classSched[dayEng] ?? const <int>[])
          : const [0, 1, 2, 3, 4, 5, 6, 7];

      final key = '${_selectedClass}__$dtStr';
      final existingRec = _savedRecords[key] is Map
          ? Map<String, dynamic>.from(_savedRecords[key] as Map)
          : <String, dynamic>{
              'classe': _selectedClass,
              'date': dtStr,
              'updatedAt': DateTime.now().toIso8601String(),
              'students': [],
            };
      final List<Map<String, dynamic>> studArr =
          ((existingRec['students'] as List?) ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
      bool changed = false;

      for (final sc in scannedList) {
        final rt = sc['rt'];
        final code = (sc['code'] ?? '').toString();
        final master = _currentRows.firstWhere(
          (r) => (code.isNotEmpty && r['code'] == code) || r['rt'] == rt,
          orElse: () => {},
        );
        if (master.isEmpty) continue;

        Map<String, dynamic>? target;
        for (final s in studArr) {
          if (s['code'] == master['code']) {
            target = s;
            break;
          }
        }
        final isNew = target == null;
        final bool wasJustified = target?['justifie'] == true;
        target ??= {
          'rt': master['rt'],
          'code': master['code'],
          'name': master['name'],
          'hours': List<bool>.filled(8, false),
          'jour': '',
          'type': 'A',
          'justifie': false,
        };
        final hrs =
            List<bool>.from((target['hours'] as List).map((e) => e == true));
        for (final h in (sc['hours'] as List? ?? [])) {
          final hi = int.tryParse(h.toString()) ?? -1;
          if (hi < 0 || hi > 7) continue;
          if (!validDaySlots.contains(hi)) continue;
          if (hrs[hi]) {
            protectedCount++; // خانة مسجلة مسبقاً -> ممنوع المساس بها
          } else {
            hrs[hi] = true;
            added++;
            changed = true;
          }
        }
        target['hours'] = hrs;
        _syncRowDerivedState(target);
        // حماية التبرير المسجل مسبقاً بشكل صارم
        if (wasJustified) {
          target['justifie'] = true;
        }
        if (isNew && hrs.any((e) => e)) studArr.add(target);
      }

      if (changed) {
        existingRec['students'] = studArr;
        existingRec['updatedAt'] = DateTime.now().toIso8601String();
        _savedRecords[key] = existingRec;
        daysChanged++;
      }
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        '${_storageKey}_$_schoolCode', jsonEncode(_savedRecords));
    _loadCurrentSession();
    return {'days': daysChanged, 'added': added, 'protected': protectedCount};
  }

  List<int> _getSavedHoursForStudentOnDate(String code, String dtStr) {
    final key = '${_selectedClass}__$dtStr';
    final rec = _savedRecords[key];
    if (rec is! Map || rec['students'] is! List) return const [];
    for (final s in (rec['students'] as List)) {
      if (s is Map && (s['code'] ?? '').toString().trim() == code) {
        final rawH = (s['hours'] as List?) ?? [];
        final out = <int>[];
        for (int i = 0; i < rawH.length && i < 8; i++) {
          if (rawH[i] == true) out.add(i);
        }
        return out;
      }
    }
    return const [];
  }

  // نافذة سكان الورقة الأسبوعية الذكي (مرتبط تلقائياً بجدول حصص القسم مع معاينة بصرية قابلة للتعديل)
  Future<void> _openWeeklyScannerDialog() async {
    await _saveCurrentSheet(silent: true);
    final mon = _selectedDate
        .subtract(Duration(days: _selectedDate.weekday - DateTime.monday));
    final classSched = _getClassTimetableSlotsByDay(_selectedClass);
    final bool hasTimetable = classSched.values.any((l) => l.isNotEmpty);
    final jsonCtrl = TextEditingController();
    Map<String, List<Map<String, dynamic>>> previewPlan = {};
    bool isScanning = false;
    String scanNote = '';

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final bool light = AppThemeHelper.isLight(dCtx);

          List<int> slotsForDateStr(String dtStr) {
            final dt = DateTime.tryParse(dtStr);
            final dayEng = dt != null ? _weekdayToEngKey(dt) : '';
            if (hasTimetable && dayEng.isNotEmpty) {
              return classSched[dayEng] ?? const [];
            }
            return const [0, 1, 2, 3, 4, 5, 6, 7];
          }

          Future<void> scanImageWithGemini() async {
            final XFile? imgFile = await openFile(acceptedTypeGroups: const [
              XTypeGroup(
                  label: 'Images', extensions: ['jpg', 'jpeg', 'png', 'webp'])
            ]);
            if (imgFile == null) return;
            setD(() {
              isScanning = true;
              scanNote =
                  '⏳ جاري قراءة الورقة الأسبوعية عبر الذكاء الاصطناعي ومطابقتها مع استعمال زمن $_selectedClass...';
            });
            try {
              final imgBytes = await imgFile.readAsBytes();
              final ext = imgFile.name.split('.').last.toLowerCase();
              final mime = ext == 'png'
                  ? 'image/png'
                  : (ext == 'webp' ? 'image/webp' : 'image/jpeg');

              final schedLines = StringBuffer();
              for (int i = 0; i < 6; i++) {
                final dk = _dayEngOrder[i];
                final dtStr = _dateKey(mon.add(Duration(days: i)));
                final daySlots = hasTimetable
                    ? (classSched[dk] ?? [])
                    : const [0, 1, 2, 3, 4, 5, 6, 7];
                final slotsTxt =
                    daySlots.map((s) => '$s(${_hourLabels[s]})').join(', ');
                schedLines.writeln(
                    '${_dayArLabels[i]} ($dtStr): ${slotsTxt.isEmpty ? "بدون حصص" : slotsTxt}');
              }

              final prompt = '''
أنت قارئ دقيق لأوراق الغياب الأسبوعية المغربية (الجدول من اليمين إلى اليسار: الإثنين إلى السبت).
استخرج فقط علامات الغياب (غ أو X أو / أو خط) لقسم $_selectedClass (عدد التلاميذ: ${_currentRows.length}).
تجاهل أي تأخر. اعتمد بالضبط على هذه الحصص المبرمجة لكل يوم:
$schedLines
أرجع JSON فقط بدون أي نص إضافي بهذا الشكل:
{"YYYY-MM-DD": [{"rt": 1, "hours": [0, 1]}]}
''';
              String raw = await CloudAiService.generateFromVision(
                prompt: prompt,
                imageBytes: imgBytes,
                mimeType: mime,
                jsonMode: true,
              );
              raw = raw.replaceAll('```json', '').replaceAll('```', '').trim();
              jsonCtrl.text = raw;
              final parsed = Map<String, dynamic>.from(jsonDecode(raw));
              final plan = <String, List<Map<String, dynamic>>>{};
              parsed.forEach((dtKey, v) {
                if (v is List) {
                  final validSlots = slotsForDateStr(dtKey);
                  final cleanedList = <Map<String, dynamic>>[];
                  for (final item in v.whereType<Map>()) {
                    final m = Map<String, dynamic>.from(item);
                    final rt = int.tryParse('${m['rt'] ?? ''}');
                    if (rt == null) continue;
                    final rawHrs = (m['hours'] as List? ?? [])
                        .map((h) => int.tryParse(h.toString()) ?? -1)
                        .where((h) => validSlots.contains(h))
                        .toSet()
                        .toList()
                      ..sort();
                    if (rawHrs.isNotEmpty) {
                      cleanedList.add({'rt': rt, 'hours': rawHrs});
                    }
                  }
                  if (cleanedList.isNotEmpty) {
                    plan[dtKey] = cleanedList;
                  }
                }
              });
              setD(() {
                previewPlan = plan;
                isScanning = false;
                scanNote =
                    '✅ تم استخراج ${plan.length} أيام ومطابقتها مع استعمال الزمن. راجع وعدّل النتائج أدناه قبل الاعتماد.';
              });
            } catch (e) {
              setD(() {
                isScanning = false;
                scanNote = '❌ خطأ في المسح: $e';
              });
            }
          }

          Future<void> addManualStudentToDay(String dtKey) async {
            final validSlots = slotsForDateStr(dtKey);
            if (validSlots.isEmpty || _currentRows.isEmpty) return;
            Map<String, dynamic> pickedRow = _currentRows.first;
            final pickedHrs = <int>{validSlots.first};

            await showDialog(
              context: dCtx,
              builder: (aCtx) => StatefulBuilder(
                builder: (aCtx2, setA) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: AlertDialog(
                    backgroundColor: AppThemeHelper.surface(aCtx2),
                    title: Text(
                      '➕ إضافة تلميذ ليوم $dtKey',
                      style: TextStyle(
                          color: AppThemeHelper.accentTitle(aCtx2),
                          fontSize: 14,
                          fontWeight: FontWeight.bold),
                    ),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<int>(
                          initialValue: pickedRow['rt'] as int,
                          isExpanded: true,
                          dropdownColor: AppThemeHelper.surface(aCtx2),
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(aCtx2),
                              fontSize: 12),
                          decoration: InputDecoration(
                            labelText: 'التلميذ(ة)',
                            filled: true,
                            fillColor: AppThemeHelper.surfaceAlt(aCtx2),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          items: _currentRows
                              .map((r) => DropdownMenuItem<int>(
                                    value: r['rt'] as int,
                                    child: Text('[${r['rt']}] ${r['name']}'),
                                  ))
                              .toList(),
                          onChanged: (val) {
                            if (val == null) return;
                            setA(() {
                              pickedRow = _currentRows
                                  .firstWhere((r) => r['rt'] == val);
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'اختر الحصص المبرمجة:',
                          style: TextStyle(
                              color: AppThemeHelper.textSecondary(aCtx2),
                              fontSize: 11.5),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: validSlots.map((h) {
                            final sel = pickedHrs.contains(h);
                            return FilterChip(
                              label: Text(_hourLabels[h],
                                  style: TextStyle(
                                      color: sel
                                          ? Colors.white
                                          : AppThemeHelper.textPrimary(aCtx2),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                              selected: sel,
                              selectedColor: const Color(0xFFDC2626),
                              backgroundColor: AppThemeHelper.cardMuted(aCtx2),
                              onSelected: (v) => setA(() {
                                if (v) {
                                  pickedHrs.add(h);
                                } else {
                                  pickedHrs.remove(h);
                                }
                              }),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(aCtx),
                        child: const Text('إلغاء',
                            style: TextStyle(color: Colors.grey)),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D)),
                        onPressed: pickedHrs.isEmpty
                            ? null
                            : () {
                                setD(() {
                                  final list =
                                      previewPlan.putIfAbsent(dtKey, () => []);
                                  final existingIdx = list.indexWhere(
                                      (e) => e['rt'] == pickedRow['rt']);
                                  final sortedHrs = pickedHrs.toList()..sort();
                                  if (existingIdx != -1) {
                                    final merged = {
                                      ...((list[existingIdx]['hours']
                                                  as List?) ??
                                              [])
                                          .map((e) => int.parse('$e')),
                                      ...sortedHrs,
                                    }.toList()
                                      ..sort();
                                    list[existingIdx]['hours'] = merged;
                                  } else {
                                    list.add({
                                      'rt': pickedRow['rt'],
                                      'hours': sortedHrs,
                                    });
                                  }
                                });
                                Navigator.pop(aCtx);
                              },
                        child: const Text('إضافة',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: AppThemeHelper.surface(dCtx),
              title: Text(
                '📷 سكان الورقة الأسبوعية — $_selectedClass',
                style: TextStyle(
                    color: AppThemeHelper.accentTitle(dCtx),
                    fontSize: 15,
                    fontWeight: FontWeight.bold),
              ),
              content: SizedBox(
                width: 650,
                height: 500,
                child: ListView(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: light
                            ? const Color(0xFFD1FAE5)
                            : const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF10B981)),
                      ),
                      child: Text(
                        '🔒 حماية صارمة: يملأ الماسح الخانات الفارغة فقط (حسب حصص استعمال زمن $_selectedClass)، ولا يمس نهائياً أي غياب أو تبرير مسجل مسبقاً.',
                        style: TextStyle(
                            color: light
                                ? const Color(0xFF065F46)
                                : const Color(0xFF34D399),
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(6, (i) {
                        final slots = hasTimetable
                            ? (classSched[_dayEngOrder[i]] ?? [])
                            : const [0, 1, 2, 3, 4, 5, 6, 7];
                        return Chip(
                          backgroundColor: AppThemeHelper.cardMuted(dCtx),
                          label: Text(
                            '${_dayArLabels[i]}: ${slots.isEmpty ? "راحة" : slots.map((s) => _hourLabels[s]).join(",")}',
                            style: TextStyle(
                                color: AppThemeHelper.accentLink(dCtx),
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: isScanning ? null : scanImageWithGemini,
                      icon: const Icon(Icons.document_scanner,
                          size: 17, color: Colors.white),
                      label: Text(
                          isScanning
                              ? 'جاري التحليل...'
                              : 'اختيار صورة الورقة الأسبوعية (مسح تلقائي)',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED)),
                    ),
                    if (scanNote.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(scanNote,
                          style: TextStyle(
                              color: AppThemeHelper.accentTitle(dCtx),
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold)),
                    ],
                    if (previewPlan.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        '👁️ المعاينة البصرية التفاعلية (انقر على الحصص لتعديلها قبل الحفظ):',
                        style: TextStyle(
                            color: AppThemeHelper.textPrimary(dCtx),
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                      ...previewPlan.entries.map((entry) {
                        final dtKey = entry.key;
                        final validSlots = slotsForDateStr(dtKey);
                        final dtParsed = DateTime.tryParse(dtKey);
                        final dayAr = (dtParsed != null &&
                                dtParsed.weekday >= 1 &&
                                dtParsed.weekday <= 6)
                            ? _dayArLabels[dtParsed.weekday - 1]
                            : '';

                        return Card(
                          color: AppThemeHelper.surfaceAlt(dCtx),
                          margin: const EdgeInsets.only(top: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side:
                                BorderSide(color: AppThemeHelper.border(dCtx)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '📅 $dayAr $dtKey (${entry.value.length} تلميذ)',
                                      style: TextStyle(
                                          color:
                                              AppThemeHelper.accentLink(dCtx),
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    TextButton.icon(
                                      onPressed: () =>
                                          addManualStudentToDay(dtKey),
                                      icon: const Icon(Icons.person_add,
                                          size: 15, color: Color(0xFF10B981)),
                                      label: const Text('إضافة تلميذ',
                                          style: TextStyle(
                                              color: Color(0xFF10B981),
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ...entry.value.asMap().entries.map((stEntry) {
                                  final stIdx = stEntry.key;
                                  final stMap = stEntry.value;
                                  final rt =
                                      int.tryParse('${stMap['rt']}') ?? -1;
                                  final master = _currentRows.firstWhere(
                                    (r) => r['rt'] == rt,
                                    orElse: () => <String, dynamic>{},
                                  );
                                  final stName = (master['name'] ?? 'غير معروف')
                                      .toString();
                                  final stCode =
                                      (master['code'] ?? '').toString();
                                  final savedHrs = stCode.isNotEmpty
                                      ? _getSavedHoursForStudentOnDate(
                                          stCode, dtKey)
                                      : const <int>[];
                                  final scannedHrs =
                                      ((stMap['hours'] as List?) ?? [])
                                          .map((e) => int.tryParse('$e') ?? -1)
                                          .toSet();

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppThemeHelper.surface(dCtx),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                          color: AppThemeHelper.border(dCtx)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '[$rt] $stName',
                                                style: TextStyle(
                                                    color: AppThemeHelper
                                                        .textPrimary(dCtx),
                                                    fontSize: 11.5,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                            ),
                                            if (savedHrs.isNotEmpty)
                                              const Padding(
                                                padding:
                                                    EdgeInsets.only(left: 6),
                                                child: Text(
                                                  '🔒 محفوظ مسبقاً',
                                                  style: TextStyle(
                                                      color: Color(0xFF10B981),
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold),
                                                ),
                                              ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                  minWidth: 26, minHeight: 26),
                                              icon: const Icon(
                                                  Icons.delete_outline,
                                                  color: Color(0xFFEF4444),
                                                  size: 18),
                                              onPressed: () => setD(() {
                                                entry.value.removeAt(stIdx);
                                              }),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 5,
                                          runSpacing: 4,
                                          children: validSlots.map((h) {
                                            final isLocked =
                                                savedHrs.contains(h);
                                            final isChecked = isLocked ||
                                                scannedHrs.contains(h);
                                            return FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text(
                                                isLocked
                                                    ? '${_hourLabels[h]} 🔒'
                                                    : _hourLabels[h],
                                                style: TextStyle(
                                                  color: isChecked
                                                      ? Colors.white
                                                      : AppThemeHelper
                                                          .textPrimary(dCtx),
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              selected: isChecked,
                                              selectedColor: isLocked
                                                  ? const Color(0xFF059669)
                                                  : const Color(0xFFDC2626),
                                              backgroundColor:
                                                  AppThemeHelper.cardMuted(
                                                      dCtx),
                                              onSelected: isLocked
                                                  ? null
                                                  : (val) => setD(() {
                                                        if (val) {
                                                          scannedHrs.add(h);
                                                        } else {
                                                          scannedHrs.remove(h);
                                                        }
                                                        final updated =
                                                            scannedHrs.toList()
                                                              ..sort();
                                                        stMap['hours'] =
                                                            updated;
                                                      }),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 8),
                    TextField(
                      controller: jsonCtrl,
                      maxLines: 3,
                      style: TextStyle(
                          color: AppThemeHelper.textPrimary(dCtx),
                          fontSize: 11),
                      decoration: InputDecoration(
                        labelText: 'أو الصق كود JSON هنا مباشرة',
                        filled: true,
                        fillColor: AppThemeHelper.surfaceAlt(dCtx),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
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
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  icon: const Icon(Icons.check_circle,
                      size: 16, color: Colors.white),
                  label: const Text('اعتماد وحفظ الأسبوع',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    if (previewPlan.isEmpty &&
                        jsonCtrl.text.trim().isNotEmpty) {
                      try {
                        final parsed = Map<String, dynamic>.from(
                            jsonDecode(jsonCtrl.text.trim()));
                        parsed.forEach((k, v) {
                          if (v is List) {
                            final validSlots = slotsForDateStr(k);
                            previewPlan[k] = v
                                .whereType<Map>()
                                .map((e) {
                                  final m = Map<String, dynamic>.from(e);
                                  final hrs = ((m['hours'] as List?) ?? [])
                                      .map((h) => int.tryParse('$h') ?? -1)
                                      .where((h) => validSlots.contains(h))
                                      .toSet()
                                      .toList()
                                    ..sort();
                                  m['hours'] = hrs;
                                  return m;
                                })
                                .where((m) => (m['hours'] as List).isNotEmpty)
                                .toList();
                          }
                        });
                      } catch (_) {
                        setD(() => scanNote = '❌ صيغة JSON غير صحيحة.');
                        return;
                      }
                    }
                    if (previewPlan.isEmpty) return;
                    final res = await _mergeWeeklyNonDestructive(previewPlan);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ تم دمج ${res['days']} أيام (${res['added']} خانة جديدة • ${res['protected']} محمية لم تُمس)'),
                          backgroundColor: const Color(0xFF15803D),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<Map<String, String?>> _resolveMassarSyncPaths() async {
    final String appDir = File(Platform.resolvedExecutable).parent.path;
    final String curDir = Directory.current.path;
    final List<String> dirs = [
      '$appDir\\data\\flutter_assets\\assets\\python',
      '$appDir\\assets\\python',
      '$appDir\\data\\flutter_assets\\assets\\bin',
      '$appDir\\assets\\bin',
      appDir,
      '$curDir\\assets\\python',
      '$curDir\\assets\\bin',
      curDir,
    ];

    String? scriptDir;
    String? pyScript;
    String? exeScript;

    for (final d in dirs) {
      final candidatePy = '$d\\massar_cdp_sync.py';
      final candidateExe = '$d\\massar_cdp_sync.exe';
      final candidateGen = '$d\\generate_pdf_word.py';
      if (await File(candidateExe).exists()) {
        exeScript = candidateExe;
        scriptDir ??= d;
      }
      if (await File(candidatePy).exists()) {
        pyScript = candidatePy;
        scriptDir ??= d;
      }
      if (scriptDir == null && await File(candidateGen).exists()) {
        scriptDir = d;
      }
    }

    return {
      'scriptDir': scriptDir ?? curDir,
      'pyScript': pyScript,
      'exeScript': exeScript,
    };
  }

  // زر تعبئة مسار عبر Edge (CDP) باستخدام massar_cdp_sync.py المستقل
  Future<void> _runEdgeMassarSync() async {
    if (kIsWeb || !Platform.isWindows) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('⚠️ التعبئة التلقائية في Edge متوفرة على Windows فقط.'),
            backgroundColor: Colors.orange),
      );
      return;
    }
    await _saveCurrentSheet(silent: true);
    final absentOnly = _currentRows
        .where((r) =>
            (r['hours'] as List<bool>).any((e) => e) ||
            r['jour'].toString().isNotEmpty)
        .map((r) => {
              'rt': r['rt'],
              'code': r['code'],
              'name': r['name'],
              'hours': List<bool>.from(r['hours'] as List<bool>),
              'jour': r['jour'],
              'type': (r['type'] ?? 'A').toString().isEmpty ? 'A' : r['type'],
              'justifie': r['justifie'] == true,
            })
        .toList();

    if (absentOnly.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا يوجد متغيبون في هاد القسم/التاريخ لتعبئتهم.'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() => _isSyncingEdge = true);
    try {
      final resolved = await _resolveMassarSyncPaths();
      final String scriptDir = resolved['scriptDir']!;
      final String? syncExe = resolved['exeScript'];
      final String? syncScript = resolved['pyScript'];

      final Map<String, dynamic> queuePayload = {
        'classe': _selectedClass,
        'date': _dateKey(_selectedDate),
        'students': absentOnly,
        'week_sessions': _savedRecords,
      };

      File queueFile = File('$scriptDir\\massar_absence_queue.json');
      try {
        await queueFile.writeAsString(jsonEncode(queuePayload), encoding: utf8);
      } catch (_) {
        queueFile =
            File('${Directory.systemTemp.path}\\massar_absence_queue.json');
        await queueFile.writeAsString(jsonEncode(queuePayload), encoding: utf8);
      }

      final ProcessResult res;
      if (syncScript != null) {
        final pythonCmd =
            (await WeeklyAbsenceBridgeService._findPythonExecutable()) ??
                'python';
        res = await Process.run(
          pythonCmd,
          [syncScript, queueFile.path],
          workingDirectory: File(syncScript).parent.path,
          environment: {'PYTHONIOENCODING': 'utf-8'},
        ).timeout(const Duration(seconds: 60));
      } else if (syncExe != null) {
        res = await Process.run(
          syncExe,
          [queueFile.path],
          workingDirectory: File(syncExe).parent.path,
        ).timeout(const Duration(seconds: 60));
      } else {
        throw Exception(
            'لم يتم العثور على massar_cdp_sync.py أو massar_cdp_sync.exe داخل مجلد السكربتات ($scriptDir).');
      }

      if (mounted) {
        final ok = res.exitCode == 0;
        final outTxt = res.stdout.toString().trim();
        final errTxt = res.stderr.toString().trim();
        final msg = ok
            ? (outTxt.isNotEmpty ? outTxt : 'تمت التعبئة بنجاح')
            : (errTxt.isNotEmpty ? errTxt : outTxt);

        if (!ok) {
          showDialog(
            context: context,
            builder: (eCtx) => Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: AppThemeHelper.surface(eCtx),
                title: const Text(
                  '⚠️ تنبيه مزامنة مسار (Edge)',
                  style: TextStyle(
                      color: Color(0xFFEF4444),
                      fontSize: 15,
                      fontWeight: FontWeight.bold),
                ),
                content: SingleChildScrollView(
                  child: SelectableText(
                    msg,
                    style: TextStyle(
                        color: AppThemeHelper.textPrimary(eCtx),
                        fontSize: 12,
                        height: 1.5),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(eCtx),
                    child: const Text('إغلاق'),
                  ),
                ],
              ),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ $msg'),
              backgroundColor: const Color(0xFF15803D),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر تشغيل المزامنة مع Edge: $e'),
              backgroundColor: const Color(0xFFDC2626),
              duration: const Duration(seconds: 6)),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingEdge = false);
    }
  }

  Widget _buildStatChip(String label, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF111827),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$label: ',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
            Text(value,
                style: TextStyle(
                    color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final classesList = _classesForNiveau(_selectedNiveau);
    if (classesList.isNotEmpty && !classesList.contains(_selectedClass)) {
      _selectedClass = classesList.first;
    }

    int absStudents = 0;
    int absHours = 0;
    for (final r in _currentRows) {
      final cnt = (r['hours'] as List<bool>).where((e) => e).length;
      if (cnt > 0 || r['jour'].toString().isNotEmpty) absStudents++;
      absHours += cnt;
    }

    final isWide = MediaQuery.of(context).size.width >= 760;
    final fixedColW = isWide ? 215.0 : 170.0;
    const rowH = 44.0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppThemeHelper.surfaceAlt(context),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('بوابة الغياب — مسك ومزامنة مسار',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'مجلد الوثائق',
              icon: const Icon(Icons.folder_open, color: Colors.white),
              onPressed: () => openAppDocumentsFolder(context),
            ),
            IconButton(
              tooltip: 'سكان الورقة الأسبوعية',
              icon:
                  const Icon(Icons.document_scanner, color: Color(0xFFFDE047)),
              onPressed: _openWeeklyScannerDialog,
            ),
            if (!kIsWeb && Platform.isWindows)
              IconButton(
                tooltip: 'تعبئة في مسار (Edge)',
                icon: _isSyncingEdge
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.rocket_launch, color: Color(0xFF34D399)),
                onPressed: _isSyncingEdge ? null : _runEdgeMassarSync,
              ),
          ],
        ),
        body: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: Color(0xFF38BDF8)))
            : Container(
                decoration: BoxDecoration(
                  gradient: AppThemeHelper.pageGradient(context),
                ),
                child: Column(
                  children: [
                    // 1. شريط الفلاتر (المستوى / القسم / التاريخ / تتبع الحصص)
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                      color: const Color(0xFF1F2937),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 130,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('abs_niv_$_selectedNiveau'),
                              initialValue: _selectedNiveau,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF111827),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'المستوى',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 8),
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'TC', child: Text('الجذع المشترك')),
                                DropdownMenuItem(
                                    value: '1BAC', child: Text('الأولى باك')),
                                DropdownMenuItem(
                                    value: '2BAC', child: Text('الثانية باك')),
                                DropdownMenuItem(
                                    value: 'ALL', child: Text('الكل')),
                              ],
                              onChanged: (v) {
                                if (v == null) return;
                                setState(() {
                                  _selectedNiveau = v;
                                  final list = _classesForNiveau(v);
                                  _selectedClass =
                                      list.isNotEmpty ? list.first : '';
                                  _loadCurrentSession();
                                });
                              },
                            ),
                          ),
                          SizedBox(
                            width: 155,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey(
                                  'abs_cls_${_selectedNiveau}_$_selectedClass'),
                              initialValue: classesList.contains(_selectedClass)
                                  ? _selectedClass
                                  : null,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF111827),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                              decoration: const InputDecoration(
                                labelText: 'القسم',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 8),
                                border: OutlineInputBorder(),
                              ),
                              items: classesList
                                  .map((c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c,
                                          overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) {
                                if (v == null) return;
                                setState(() {
                                  _selectedClass = v;
                                  _loadCurrentSession();
                                });
                              },
                            ),
                          ),
                          InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedDate,
                                firstDate: DateTime(2024),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) {
                                setState(() {
                                  _selectedDate = picked;
                                  _loadCurrentSession();
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111827),
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFF38BDF8)),
                              ),
                              child: Text('📅 ${_dateKey(_selectedDate)}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                          FilterChip(
                            label: Text(_trackByHour ? 'بالساعة' : 'نصف/يوم',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
                            selected: _trackByHour,
                            selectedColor: const Color(0xFF0D9488),
                            backgroundColor: const Color(0xFF374151),
                            onSelected: (v) => setState(() => _trackByHour = v),
                          ),
                        ],
                      ),
                    ),

                    // 2. الشريط المثبت للإدخال السريع المتتالي بزر ESPACE (Zero Scroll Jump)
                    Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F2942),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF38BDF8), width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: isWide ? 210 : 165,
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey('abs_period_$_targetPeriod'),
                                  initialValue: _targetPeriod,
                                  isExpanded: true,
                                  dropdownColor: const Color(0xFF111827),
                                  style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                  decoration: const InputDecoration(
                                    labelText: 'الحصة المستهدفة',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 8),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: [
                                    ...List.generate(
                                      8,
                                      (i) => DropdownMenuItem(
                                          value: '$i',
                                          child: Text(
                                              '${_hourLabels[i]} (${i < 4 ? "صباحاً" : "مساءً"})')),
                                    ),
                                    const DropdownMenuItem(
                                        value: 'MORNING',
                                        child: Text('الصباح كامل (8-12)')),
                                    const DropdownMenuItem(
                                        value: 'AFTERNOON',
                                        child: Text('المساء كامل (14-18)')),
                                    const DropdownMenuItem(
                                        value: 'FULLDAY',
                                        child: Text('اليوم كامل (8-18)')),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _targetPeriod = v ?? '0'),
                                ),
                              ),
                              SizedBox(
                                width: isWide ? 310 : 200,
                                child: TextField(
                                  controller: _quickInputCtrl,
                                  focusNode: _quickFocusNode,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold),
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    hintText: 'ر.ت أو الاسم ثم ESPACE...',
                                    hintStyle: const TextStyle(
                                        color: Colors.white54, fontSize: 12),
                                    filled: true,
                                    fillColor: const Color(0xFF111827),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 11),
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: _onQuickInputChanged,
                                  onSubmitted: (val) {
                                    final matches = _findQuickMatches(val);
                                    if (matches.isNotEmpty)
                                      _applyQuickToggle(matches.first);
                                  },
                                ),
                              ),
                              if (_lastEntryMessage.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: _lastEntryAdded
                                        ? const Color(0xFF065F46)
                                        : const Color(0xFF78350F),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(_lastEntryMessage,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                            ],
                          ),
                          if (_quickMatches.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: _quickMatches
                                  .take(5)
                                  .map((m) => ActionChip(
                                        backgroundColor:
                                            const Color(0xFF1E40AF),
                                        label: Text('[${m['rt']}] ${m['name']}',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold)),
                                        onPressed: () => _applyQuickToggle(m),
                                      ))
                                  .toList(),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // 3. شريط الإحصائيات وأزرار الإجراءات
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            spacing: 6,
                            children: [
                              _buildStatChip(
                                  'التلاميذ',
                                  '${_currentRows.length}',
                                  const Color(0xFF38BDF8)),
                              _buildStatChip('المتغيبون', '$absStudents',
                                  const Color(0xFFEF4444)),
                              _buildStatChip('الساعات', '$absHours',
                                  const Color(0xFFFDE047)),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF374151),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8)),
                                onPressed: _resetCurrentSheet,
                                icon: const Icon(Icons.refresh,
                                    size: 15, color: Colors.white),
                                label: const Text('تفريغ',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 11.5)),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF15803D),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8)),
                                onPressed: () => _saveCurrentSheet(),
                                icon: const Icon(Icons.save,
                                    size: 15, color: Colors.white),
                                label: const Text('حفظ',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold)),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0284C7),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8)),
                                onPressed: _openBulkSmsDialog,
                                icon: const Icon(Icons.sms,
                                    size: 15, color: Colors.white),
                                label: Text('SMS جماعي ($absStudents)',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold)),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF7C3AED),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8)),
                                onPressed: _openWeeklyScannerDialog,
                                icon: const Icon(Icons.document_scanner,
                                    size: 15, color: Colors.white),
                                label: const Text('سكان الأسبوع',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold)),
                              ),
                              if (!kIsWeb && Platform.isWindows)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFD97706),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8)),
                                  onPressed: _isSyncingEdge
                                      ? null
                                      : _runEdgeMassarSync,
                                  icon: const Icon(Icons.rocket_launch,
                                      size: 15, color: Colors.white),
                                  label: const Text('تعبئة في مسار (Edge)',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),

                    // 4. الجدول المتجاوب مع تثبيت عمود ر.ت + الاسم يميناً
                    Expanded(
                      child: _currentRows.isEmpty
                          ? const Center(
                              child: Text(
                                  'لا توجد لوائح تلاميذ. استوردها من مركز البيانات والاستيراد.',
                                  style: TextStyle(
                                      color: Colors.white60, fontSize: 13)),
                            )
                          : SingleChildScrollView(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // العمود المثبت (ر.ت + الاسم الكامل)
                                  SizedBox(
                                    width: fixedColW,
                                    child: Column(
                                      children: [
                                        Container(
                                          height: 38,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF1E3A5F),
                                            border: Border.all(
                                                color: Colors.white24,
                                                width: 0.5),
                                          ),
                                          child: const Row(
                                            children: [
                                              SizedBox(
                                                  width: 30,
                                                  child: Text('ر.ت',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                          color:
                                                              Color(0xFFFDE047),
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 11))),
                                              Expanded(
                                                  child: Text('الاسم الكامل',
                                                      style: TextStyle(
                                                          color:
                                                              Color(0xFFFDE047),
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 11))),
                                            ],
                                          ),
                                        ),
                                        ..._currentRows.map((row) {
                                          final hasAbs = (row['hours']
                                                      as List<bool>)
                                                  .any((e) => e) ||
                                              row['jour'].toString().isNotEmpty;
                                          return Container(
                                            height: rowH,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5),
                                            decoration: BoxDecoration(
                                              color: hasAbs
                                                  ? const Color(0xFF451A03)
                                                  : ((row['rt'] as int).isEven
                                                      ? const Color(0xFF1F2937)
                                                      : const Color(
                                                          0xFF111827)),
                                              border: Border.all(
                                                  color: Colors.white12,
                                                  width: 0.5),
                                            ),
                                            child: Row(
                                              children: [
                                                SizedBox(
                                                  width: 28,
                                                  child: Text('${row['rt']}',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: const TextStyle(
                                                          color:
                                                              Color(0xFF38BDF8),
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 11.5)),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    '${row['name']}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: hasAbs
                                                          ? const Color(
                                                              0xFFFDE047)
                                                          : Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 11.5,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  ),

                                  // الأعمدة المتحركة أفقياً (مسار + 8 حصص + يوم + مبرر + ملاحظة)
                                  Expanded(
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                        width: 820,
                                        child: Column(
                                          children: [
                                            Container(
                                              height: 38,
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF1E3A5F),
                                                border: Border.all(
                                                    color: Colors.white24,
                                                    width: 0.5),
                                              ),
                                              child: Row(
                                                children: [
                                                  const SizedBox(
                                                      width: 98,
                                                      child: Text('رقم مسار',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 11))),
                                                  ...List.generate(8, (h) {
                                                    final active =
                                                        _targetPeriod == '$h' ||
                                                            (_targetPeriod ==
                                                                    'MORNING' &&
                                                                h < 4) ||
                                                            (_targetPeriod ==
                                                                    'AFTERNOON' &&
                                                                h >= 4) ||
                                                            _targetPeriod ==
                                                                'FULLDAY';
                                                    return Container(
                                                      width: 50,
                                                      height: 38,
                                                      alignment:
                                                          Alignment.center,
                                                      color: active
                                                          ? const Color(
                                                              0xFF0D9488)
                                                          : null,
                                                      child: Text(
                                                          _hourLabels[h],
                                                          style:
                                                              const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  fontSize:
                                                                      10.5)),
                                                    );
                                                  }),
                                                  const SizedBox(
                                                      width: 90,
                                                      child: Text('يوم',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 11))),
                                                  const SizedBox(
                                                      width: 52,
                                                      child: Text('مبرر',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 11))),
                                                  const Expanded(
                                                      child: Text(
                                                          'ملاحظة / مبرر',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 11))),
                                                ],
                                              ),
                                            ),
                                            ..._currentRows.map((row) {
                                              final hrs =
                                                  row['hours'] as List<bool>;
                                              final hasAbs =
                                                  hrs.any((e) => e) ||
                                                      row['jour']
                                                          .toString()
                                                          .isNotEmpty;
                                              return Container(
                                                height: rowH,
                                                decoration: BoxDecoration(
                                                  color: hasAbs
                                                      ? const Color(0xFF451A03)
                                                      : ((row['rt'] as int)
                                                              .isEven
                                                          ? const Color(
                                                              0xFF1F2937)
                                                          : const Color(
                                                              0xFF111827)),
                                                  border: Border.all(
                                                      color: Colors.white12,
                                                      width: 0.5),
                                                ),
                                                child: Row(
                                                  children: [
                                                    SizedBox(
                                                      width: 98,
                                                      child: SelectableText(
                                                        '${row['code']}',
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: const TextStyle(
                                                            color: Color(
                                                                0xFF93C5FD),
                                                            fontSize: 10.5,
                                                            fontFamily:
                                                                'monospace'),
                                                      ),
                                                    ),
                                                    ...List.generate(
                                                        8,
                                                        (h) => SizedBox(
                                                              width: 50,
                                                              child: Checkbox(
                                                                value: hrs[h],
                                                                activeColor:
                                                                    const Color(
                                                                        0xFFDC2626),
                                                                onChanged:
                                                                    !_trackByHour
                                                                        ? null
                                                                        : (val) =>
                                                                            setState(() {
                                                                              hrs[h] = val ?? false;
                                                                              _syncRowDerivedState(row);
                                                                            }),
                                                              ),
                                                            )),
                                                    SizedBox(
                                                      width: 90,
                                                      child:
                                                          DropdownButtonHideUnderline(
                                                        child: DropdownButton<
                                                            String>(
                                                          value: row['jour']
                                                              .toString(),
                                                          dropdownColor:
                                                              const Color(
                                                                  0xFF111827),
                                                          isExpanded: true,
                                                          style:
                                                              const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 11),
                                                          items: const [
                                                            DropdownMenuItem(
                                                                value: '',
                                                                child: Center(
                                                                    child: Text(
                                                                        '--'))),
                                                            DropdownMenuItem(
                                                                value: 'M',
                                                                child: Center(
                                                                    child: Text(
                                                                        'صباح'))),
                                                            DropdownMenuItem(
                                                                value: 'S',
                                                                child: Center(
                                                                    child: Text(
                                                                        'مساء'))),
                                                            DropdownMenuItem(
                                                                value: 'J',
                                                                child: Center(
                                                                    child: Text(
                                                                        'يوم كامل'))),
                                                          ],
                                                          onChanged: (val) =>
                                                              setState(() {
                                                            final v = val ?? '';
                                                            row['jour'] = v;
                                                            if (v == 'M') {
                                                              row['hours'] = [
                                                                true,
                                                                true,
                                                                true,
                                                                true,
                                                                false,
                                                                false,
                                                                false,
                                                                false
                                                              ];
                                                            } else if (v ==
                                                                'S') {
                                                              row['hours'] = [
                                                                false,
                                                                false,
                                                                false,
                                                                false,
                                                                true,
                                                                true,
                                                                true,
                                                                true
                                                              ];
                                                            } else if (v ==
                                                                'J') {
                                                              row['hours'] =
                                                                  List<bool>.filled(
                                                                      8, true);
                                                            } else {
                                                              row['hours'] =
                                                                  List<bool>.filled(
                                                                      8, false);
                                                            }
                                                            _syncRowDerivedState(
                                                                row);
                                                          }),
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 52,
                                                      child: Checkbox(
                                                        value:
                                                            row['justifie'] ==
                                                                true,
                                                        activeColor:
                                                            const Color(
                                                                0xFF10B981),
                                                        onChanged: !hasAbs
                                                            ? null
                                                            : (v) => setState(() =>
                                                                row['justifie'] =
                                                                    v ?? false),
                                                      ),
                                                    ),
                                                    Expanded(
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 6,
                                                                vertical: 4),
                                                        child: TextFormField(
                                                          key: ValueKey(
                                                              'motif_${_sessionKey()}_${row['code']}'),
                                                          initialValue:
                                                              '${row['motif'] ?? ''}',
                                                          enabled: hasAbs,
                                                          style:
                                                              const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 11),
                                                          decoration:
                                                              const InputDecoration(
                                                            hintText:
                                                                'سبب / ملاحظة...',
                                                            hintStyle: TextStyle(
                                                                color: Colors
                                                                    .white38,
                                                                fontSize: 10),
                                                            border: InputBorder
                                                                .none,
                                                            isDense: true,
                                                          ),
                                                          onChanged: (v) =>
                                                              row['motif'] = v,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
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
      ),
    );
  }
}
