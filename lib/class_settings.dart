part of 'main.dart';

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
  StreamSubscription<DocumentSnapshot>? _deviceStatusSubscription;

  bool _showDeveloperAiCard = false;
  int _versionTapCount = 0;
  final TextEditingController _customAiKeyController = TextEditingController();
  bool _isSavingCustomAiKey = false;

  @override
  void initState() {
    super.initState();
    _loadSettingsData().then((_) {
      _listenToDeviceActivationStatus();
    });
  }

  @override
  void dispose() {
    _customAiKeyController.dispose();
    _deviceStatusSubscription
        ?.cancel(); // 👈 إلغاء الاشتراك عند إغلاق الصفحة (مهم جداً لتفادي تسريب الذاكرة)
    super.dispose();
  }

  void showPendingDevicesDialog(BuildContext context, String schoolCode) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppThemeHelper.surface(ctx),
          title: Text('📋 طلبات الأجهزة المعلقة',
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(ctx),
                  fontSize: 16,
                  fontWeight: FontWeight.bold)),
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
                if (!snapshot.hasData)
                  return const Center(child: CircularProgressIndicator());
                var docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return Center(
                      child: Text('لا توجد طلبات معلقة حالياً',
                          style: TextStyle(
                              color: AppThemeHelper.textSecondary(ctx))));
                }

                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    var device = docs[index].data() as Map<String, dynamic>;
                    String devId = docs[index].id;

                    return ListTile(
                      title: Text(device['admin_name'] ?? 'بدون اسم',
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(ctx),
                              fontWeight: FontWeight.bold)),
                      subtitle: Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SmartPhoneText(
                            phone: (device['admin_phone'] ?? '').toString(),
                            copyLabel: 'هاتف العضو',
                            style: TextStyle(
                                color: AppThemeHelper.accentLink(ctx),
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                          Text('| $devId',
                              style: TextStyle(
                                  color: AppThemeHelper.textSecondary(ctx),
                                  fontSize: 11)),
                        ],
                      ),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green),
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
                              const SnackBar(
                                  content: Text('✅ تم قبول الجهاز بنجاح!')),
                            );
                          }
                        },
                        child: const Text('موافقة',
                            style: TextStyle(color: Colors.white)),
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
              child: Text('إغلاق',
                  style: TextStyle(color: AppThemeHelper.textSecondary(ctx))),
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
    String taskDisplay =
        (role == 'إداري' || subject == 'إدارة' || subject.isEmpty)
            ? 'إداري'
            : subject;

    return ListTile(
      leading: Icon(Icons.person, color: AppThemeHelper.accentLink(context)),
      title: Text(name,
          style: TextStyle(
              color: AppThemeHelper.textPrimary(context),
              fontWeight: FontWeight.bold)),
      subtitle: Text(
        taskDisplay, // 🟢 تظهر "إداري" أو "PC" مباشرة بدون إلحاق كلمة (المهمة)
        style: TextStyle(
            color: AppThemeHelper.accentTitle(context), fontSize: 12),
      ),
      trailing: Text(
        deviceData['status'] == 'approved' ? '🟢 مفعّل' : '⏳ قيد الانتظار',
        style: TextStyle(
            color: deviceData['status'] == 'approved'
                ? Colors.green
                : Colors.orange,
            fontSize: 11),
      ),
    );
  }

  Future<void> _loadSettingsData() async {
    final prefs = await SharedPreferences.getInstance();
    _schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    final loadedCustomKey =
    await CloudAiService.loadCustomSchoolKey(_schoolCode);
    if (mounted) {
      _customAiKeyController.text = loadedCustomKey;
    }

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

    final localOrCloudSchoolLogo = await SchoolLogosService.loadLogo(
      schoolCode: _schoolCode,
      isSchoolLogo: true,
    );
    if (localOrCloudSchoolLogo != null && localOrCloudSchoolLogo.isNotEmpty) {
      TimetableHelper.cachedSchoolLogoB64 = localOrCloudSchoolLogo;
      await TimetableHelper.saveHeaderToLocalFile(
          {'school_logo_base64': localOrCloudSchoolLogo});
      if (mounted) setState(() => _schoolLogoBase64 = localOrCloudSchoolLogo);
    }

    final localOrCloudMinistryLogo = await SchoolLogosService.loadLogo(
      schoolCode: _schoolCode,
      isSchoolLogo: false,
    );
    if (localOrCloudMinistryLogo != null &&
        localOrCloudMinistryLogo.isNotEmpty) {
      TimetableHelper.cachedMinistryLogoB64 = localOrCloudMinistryLogo;
      await TimetableHelper.saveHeaderToLocalFile(
          {'ministry_logo_base64': localOrCloudMinistryLogo});
      if (mounted)
        setState(() => _ministryLogoBase64 = localOrCloudMinistryLogo);
    }

    final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    try {
      if (kIsWeb) {
        _currentDeviceId = 'WEB-ARJAN-01';
      } else if (Platform.isAndroid) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        _currentDeviceId = androidInfo.id.toUpperCase();
      } else if (Platform.isIOS) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        _currentDeviceId = (iosInfo.identifierForVendor ?? 'IOS-ARJAN-01').toUpperCase();
      } else if (Platform.isWindows) {
        WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        _currentDeviceId = winInfo.deviceId.toUpperCase();
      } else if (Platform.isMacOS) {
        MacOsDeviceInfo macInfo = await deviceInfo.macOsInfo;
        _currentDeviceId = (macInfo.systemGUID ?? 'MAC-ARJAN-01').toUpperCase();
      } else if (Platform.isLinux) {
        LinuxDeviceInfo linuxInfo = await deviceInfo.linuxInfo;
        _currentDeviceId = (linuxInfo.machineId ?? 'LINUX-ARJAN-01').toUpperCase();
      }
    } catch (_) {}

    // تحميل فوري لحالة المشرف من الذاكرة المحلية لتفادي اختفاء الأزرار لحظياً أو عند ضعف الاتصال
    final cachedMaster = prefs.getBool('is_master_device_$_schoolCode');
    if (cachedMaster == true && mounted) {
      setState(() => _isMasterDevice = true);
    }

    String normSimple(String s) => s
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), '');

    String normPhone(String s) => s.replaceAll(RegExp(r'\D'), '');


    try {
      final savedAdminName = normSimple(prefs.getString('admin_name') ?? '');
      final savedAdminPhone = normPhone(prefs.getString('admin_phone') ?? '');
      final currentDevUp = _currentDeviceId.trim().toUpperCase();
      final schoolRef =
          FirebaseFirestore.instance.collection('schools').doc(_schoolCode);
      final schoolSnap = await schoolRef.get();
      final schoolData = schoolSnap.data() ?? {};
      final regData =
          await SchoolDeviceAccessService.getRegistryData(_schoolCode);
      final regOwnerDeviceId =
          (regData?['ownerDeviceId'] ?? '').toString().trim().toUpperCase();
      final creatorDeviceId = regOwnerDeviceId.isNotEmpty
          ? regOwnerDeviceId
          : (schoolData['creator_device_id'] ??
                  schoolData['master_device_id'] ??
                  '')
              .toString()
              .trim()
              .toUpperCase();
      final creatorName =
          normSimple((schoolData['creator_name'] ?? '').toString());
      final creatorPhone =
          normPhone((schoolData['creator_phone'] ?? '').toString());

      // جلب بدون orderBy لتفادي استبعاد الأجهزة التي لا تحتوي على حقل activated_at
      final devicesSnapshot = await schoolRef.collection('devices').get();
      final docs = devicesSnapshot.docs.toList()
        ..sort((a, b) {
          final da = a.data()['activated_at'] ?? a.data()['requested_at'];
          final db = b.data()['activated_at'] ?? b.data()['requested_at'];
          final ta = da is Timestamp ? da.millisecondsSinceEpoch : (1 << 50);
          final tb = db is Timestamp ? db.millisecondsSinceEpoch : (1 << 50);
          return ta.compareTo(tb);
        });

      bool isMaster = false;
      if (SchoolDeviceAccessService.isOwnerInMap(regData, currentDevUp)) {
        isMaster = true;
      } else if (creatorDeviceId.isNotEmpty && creatorDeviceId == currentDevUp) {
        isMaster = true;
      } else if (creatorName.isNotEmpty &&
          savedAdminName.isNotEmpty &&
          creatorName == savedAdminName) {
        isMaster = true;
      } else if (creatorPhone.isNotEmpty &&
          savedAdminPhone.isNotEmpty &&
          creatorPhone == savedAdminPhone) {
        isMaster = true;
      }

      if (!isMaster) {
        for (final d in docs) {
          final data = d.data();
          if (d.id.toUpperCase() == currentDevUp &&
              (data['is_master'] == true)) {
            isMaster = true;
            break;
          }
        }
      }

      if (!isMaster && docs.isNotEmpty) {
        final anyExplicitMaster =
            docs.any((d) => d.data()['is_master'] == true);
        final firstDoc = docs.first;
        final firstData = firstDoc.data();
        final firstName = normSimple((firstData['admin_name'] ?? '').toString());
        final firstPhone = normPhone((firstData['admin_phone'] ?? '').toString());
        if (firstDoc.id.toUpperCase() == currentDevUp ||
            (firstName.isNotEmpty &&
                savedAdminName.isNotEmpty &&
                firstName == savedAdminName) ||
            (firstPhone.isNotEmpty &&
                savedAdminPhone.isNotEmpty &&
                firstPhone == savedAdminPhone) ||
            (!anyExplicitMaster && creatorDeviceId.isEmpty)) {
          isMaster = true;
        }
      } else if (!isMaster && docs.isEmpty && _schoolCode != 'XYZ') {
        isMaster = true;
      }

      await prefs.setBool('is_master_device_$_schoolCode', isMaster);
      if (mounted) {
        setState(() => _isMasterDevice = isMaster);
      }
    } catch (_) {
      if (cachedMaster == null && mounted && _schoolCode != 'XYZ') {
        setState(() => _isMasterDevice = true);
      }
    }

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
        final String base64Image = base64Encode(fileBytes);
        final String fieldKey =
            isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

        if (isSchoolLogo) {
          TimetableHelper.cachedSchoolLogoB64 = base64Image;
        } else {
          TimetableHelper.cachedMinistryLogoB64 = base64Image;
        }

        await SchoolLogosService.saveLogo(
          schoolCode: _schoolCode,
          isSchoolLogo: isSchoolLogo,
          base64Image: base64Image,
        );

        await TimetableHelper.saveHeaderToLocalFile({
          fieldKey: base64Image,
          if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية')
            'school_name': _schoolName,
          if (_regionInfo.isNotEmpty) 'region_info': _regionInfo,
        });
        DocumentPrewarmService.schedulePrewarm(force: true);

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
                  ? '✅ تم رفع وتخزين لوغو المؤسسة بنجاح في السحابة والجهاز'
                  : '✅ تم رفع وتخزين لوغو الوزارة بنجاح في السحابة والجهاز'),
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

    await SchoolLogosService.deleteLogo(
      schoolCode: _schoolCode,
      isSchoolLogo: isSchoolLogo,
    );

    await TimetableHelper.saveHeaderToLocalFile({fieldKey: ''});
    DocumentPrewarmService.schedulePrewarm(force: true);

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

  Future<void> _openMinistryHeaderGenerator() async {
    String appliedSchoolName = _schoolName;
    String appliedRegionInfo = _regionInfo;

    final Uint8List? generatedPng = await showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => MinistryHeaderGeneratorDialog(
        initialSchoolName: _schoolName == 'مؤسسة تعليمية' ? '' : _schoolName,
        initialRegionInfo: _regionInfo,
        onSchoolApplied: (newSchoolName, newRegionInfo) {
          if (newSchoolName.trim().isNotEmpty) {
            appliedSchoolName = newSchoolName.trim();
          }
          if (newRegionInfo.trim().isNotEmpty) {
            appliedRegionInfo = newRegionInfo.trim();
          }
        },
      ),
    );

    if (generatedPng == null) return;

    try {
      final String base64Image = base64Encode(generatedPng);
      const String fieldKey = 'ministry_logo_base64';

      TimetableHelper.cachedMinistryLogoB64 = base64Image;
      _schoolName = appliedSchoolName;
      _regionInfo = appliedRegionInfo;

      if (_schoolCode.isNotEmpty && _schoolCode != 'XYZ') {
        final schoolRef =
            FirebaseFirestore.instance.collection('schools').doc(_schoolCode);
        await schoolRef.collection('settings_assets').doc(fieldKey).set({
          'data': base64Image,
          'updated_at': FieldValue.serverTimestamp(),
        });
        await schoolRef.set({
          fieldKey: FieldValue.delete(),
          'has_$fieldKey': true,
          if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية')
            'school_name': _schoolName,
          if (_regionInfo.isNotEmpty) 'region_info': _regionInfo,
        }, SetOptions(merge: true));
      }

      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(fieldKey, base64Image);
        if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية') {
          await prefs.setString('school_name', _schoolName);
        }
        if (_regionInfo.isNotEmpty) {
          await prefs.setString('region_info', _regionInfo);
        }
      } catch (_) {}

      await TimetableHelper.saveHeaderToLocalFile({
        fieldKey: base64Image,
        if (_schoolName.isNotEmpty && _schoolName != 'مؤسسة تعليمية')
          'school_name': _schoolName,
        if (_regionInfo.isNotEmpty) 'region_info': _regionInfo,
      });
      DocumentPrewarmService.schedulePrewarm(force: true);

      if (mounted) {
        setState(() {
          _ministryLogoBase64 = base64Image;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '✅ تم توليد واعتماد ترويسة الوزارة الرسمية وحفظها سحابياً ☁️ بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر حفظ الترويسة: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showIncomingInviteDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogCtx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppThemeHelper.surface(dialogCtx),
            title: Text('🔔 دعوة انضمام للمؤسسة',
                style: TextStyle(
                    color: AppThemeHelper.accentTitle(dialogCtx),
                    fontSize: 16,
                    fontWeight: FontWeight.bold)),
            content: Text(
                'لقد قام المشرف على مؤسسة $_schoolName بدعوتك للانضمام كمشارك في إدارة المؤسسة. هل توافق على الانضمام؟',
                style: TextStyle(
                    color: AppThemeHelper.textPrimary(dialogCtx),
                    fontSize: 13)),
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

                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('✅ تمت الموافقة على الانضمام بنجاح')));
                  setState(() {});
                },
                icon: const Icon(Icons.check, size: 14, color: Colors.white),
                label: const Text('موافق ✅',
                    style: TextStyle(color: Colors.white, fontSize: 11)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('devices')
                      .doc(_currentDeviceId)
                      .delete();
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();

                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('is_app_activated', false);

                  if (!mounted) return;
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                        builder: (context) => const DashboardPage()),
                  );

                },
                icon: const Icon(Icons.close, size: 14, color: Colors.white),
                label: const Text('رفض ❌',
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
    final TextEditingController searchMemberController =
        TextEditingController();
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: AppThemeHelper.surface(context),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('👥 الأعضاء المشتركين في المؤسسة',
                        style: TextStyle(
                            color: AppThemeHelper.accentTitle(context),
                            fontSize: 15,
                            fontWeight: FontWeight.bold)),
                    if (_isMasterDevice)
                      IconButton(
                        onPressed: () {
                          _showAdminInviteDialog(
                              context, searchMemberController.text.trim());
                        },
                        icon: const Icon(Icons.person_add,
                            color: Color(0xFF25D366), size: 22),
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
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(context),
                              fontSize: 12),
                          decoration: InputDecoration(
                            hintText:
                                '🔍 ابحث بالاسم أو رقم الهاتف لدعوة عضو...',
                            hintStyle: TextStyle(
                                color: AppThemeHelper.textSecondary(context),
                                fontSize: 11),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            filled: true,
                            fillColor: AppThemeHelper.surfaceAlt(context),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                          stream: SchoolDeviceAccessService.watchRegistryDoc(_schoolCode),
                          builder: (context, regSnap) {
                            final regData = regSnap.data?.data();
                            final ownerId = (regData?['ownerDeviceId'] ?? '')
                                .toString()
                                .trim()
                                .toUpperCase();
                            final regAllowed =
                                SchoolDeviceAccessService.normalizeDeviceList(
                                    regData?['allowedDevices']);
                            return StreamBuilder<QuerySnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection('schools')
                                  .doc(_schoolCode)
                                  .collection('devices')
                                  .snapshots(),
                              builder: (context, snapshot) {
                                if (!snapshot.hasData) {
                                  return Center(
                                      child: CircularProgressIndicator(
                                          color: AppThemeHelper.accentLink(
                                              context)));
                                }
                                final byId = <String, Map<String, dynamic>>{};
                                for (final doc in snapshot.data!.docs) {
                                  final id = doc.id.trim().toUpperCase();
                                  byId[id] = Map<String, dynamic>.from(
                                      doc.data() as Map<String, dynamic>);
                                }
                                // دمج الأجهزة المقبولة من attadbir (allowedDevices + ownerDeviceId)
                                for (final id in {
                                  if (ownerId.isNotEmpty) ownerId,
                                  ...regAllowed,
                                }) {
                                  byId.putIfAbsent(
                                    id,
                                    () => {
                                      'device_id': id,
                                      'admin_name': id == ownerId
                                          ? 'المشرف الرئيسي'
                                          : 'جهاز مصرح به',
                                      'admin_phone': '',
                                      'status': 'approved',
                                      'is_master': id == ownerId,
                                    },
                                  );
                                }
                                var entries = byId.entries.toList()
                                  ..sort((a, b) {
                                    final aOwner = (a.key == ownerId ||
                                        a.value['is_master'] == true);
                                    final bOwner = (b.key == ownerId ||
                                        b.value['is_master'] == true);
                                    if (aOwner != bOwner) {
                                      return aOwner ? -1 : 1;
                                    }
                                    final da = a.value['activated_at'] ??
                                        a.value['requested_at'];
                                    final db = b.value['activated_at'] ??
                                        b.value['requested_at'];
                                    final ta = da is Timestamp
                                        ? da.millisecondsSinceEpoch
                                        : (1 << 50);
                                    final tb = db is Timestamp
                                        ? db.millisecondsSinceEpoch
                                        : (1 << 50);
                                    return ta.compareTo(tb);
                                  });

                                if (_isMasterDevice &&
                                    searchMemberController.text
                                        .trim()
                                        .isNotEmpty) {
                                  String query = searchMemberController.text
                                      .trim()
                                      .toLowerCase();
                                  entries = entries.where((e) {
                                    final data = e.value;
                                    String name = (data['admin_name'] ?? '')
                                        .toString()
                                        .toLowerCase();
                                    String phone = (data['admin_phone'] ?? '')
                                        .toString()
                                        .toLowerCase();
                                    return name.contains(query) ||
                                        phone.contains(query) ||
                                        e.key.toLowerCase().contains(query);
                                  }).toList();
                                }

                                if (entries.isEmpty) {
                                  return Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Text(
                                            'لا يوجد أعضاء مسجلين أو مطابقين للبحث.',
                                            style: TextStyle(
                                                color: Colors.grey,
                                                fontSize: 12)),
                                        const SizedBox(height: 10),
                                        if (_isMasterDevice)
                                          ElevatedButton.icon(
                                            onPressed: () {
                                              _showAdminInviteDialog(
                                                  context,
                                                  searchMemberController.text
                                                      .trim());
                                            },
                                            icon: const Icon(Icons.chat,
                                                size: 14, color: Colors.white),
                                            label: const Text(
                                                'إرسال دعوة انضمام (واتساب)',
                                                style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF25D366),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                }
                                return ListView.builder(
                                  itemCount: entries.length,
                                  itemBuilder: (context, index) {
                                    var devId = entries[index].key;
                                    var dData = entries[index].value;
                                    String adminName =
                                        (dData['admin_name'] ?? 'مسؤول المؤسسة')
                                            .toString();
                                    String adminPhone =
                                        (dData['admin_phone'] ?? 'غير متوفر')
                                            .toString();
                                    String deviceStatus =
                                        (dData['status'] ?? 'approved')
                                            .toString();
                                    bool isMaster = ownerId.isNotEmpty
                                        ? devId == ownerId
                                        : (dData['is_master'] == true ||
                                            index == 0);

                                    return Card(
                                      color: AppThemeHelper.cardMuted(context),
                                      margin: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      child: Padding(
                                        padding: const EdgeInsets.all(8.0),
                                        child: Row(
                                          children: [
                                            Icon(
                                                isMaster
                                                    ? Icons.star
                                                    : Icons.person,
                                                color: isMaster
                                                    ? AppThemeHelper
                                                        .accentTitle(context)
                                                    : AppThemeHelper.accentLink(
                                                        context),
                                                size: 22),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '$adminName ${isMaster ? '(المشرف الرئيسي)' : '(عضو مشترك)'}',
                                                    style: TextStyle(
                                                        color: AppThemeHelper
                                                            .textPrimary(
                                                                context),
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.bold),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  if (adminPhone.isNotEmpty &&
                                                      adminPhone !=
                                                          'غير متوفر')
                                                    Row(
                                                      children: [
                                                        Text('الهاتف: ',
                                                            style: TextStyle(
                                                                color: AppThemeHelper
                                                                    .accentSubLink(
                                                                        context),
                                                                fontSize: 11)),
                                                        Flexible(
                                                          child: SmartPhoneText(
                                                            phone: adminPhone,
                                                            copyLabel:
                                                                'هاتف $adminName',
                                                            style: TextStyle(
                                                                color: AppThemeHelper
                                                                    .accentSubLink(
                                                                        context),
                                                                fontSize: 11,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  Text(
                                                    'المعرف: $devId',
                                                    style: TextStyle(
                                                        color: AppThemeHelper
                                                            .textSecondary(
                                                                context),
                                                        fontSize: 10),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (_isMasterDevice &&
                                                !isMaster) ...[
                                              if (deviceStatus ==
                                                  'pending_invite')
                                                const Text('⏳ بانتظار الرد',
                                                    style: TextStyle(
                                                        color: Colors.orange,
                                                        fontSize: 10))
                                              else if (deviceStatus !=
                                                  'approved')
                                                ElevatedButton(
                                                  onPressed: () async {
                                                    await FirebaseFirestore
                                                        .instance
                                                        .collection('schools')
                                                        .doc(_schoolCode)
                                                        .collection('devices')
                                                        .doc(devId)
                                                        .set({
                                                      'status': 'pending_invite'
                                                    }, SetOptions(merge: true));
                                                    setStateDialog(() {});
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(
                                                              context)
                                                          .showSnackBar(
                                                              const SnackBar(
                                                                  content: Text(
                                                                      '📤 تم إرسال طلب الانضمام لعضو المؤسسة بنجاح')));
                                                    }
                                                  },
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                          backgroundColor:
                                                              const Color(
                                                                  0xFF2563EB),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal: 6,
                                                                  vertical: 2)),
                                                  child: const Text(
                                                      'طلب الانضمام',
                                                      style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10)),
                                                ),
                                              const SizedBox(width: 4),
                                              IconButton(
                                                onPressed: () =>
                                                    _confirmDeleteMemberDialog(
                                                        context,
                                                        devId,
                                                        adminName),
                                                icon: const Icon(
                                                    Icons.delete_forever,
                                                    color: Color(0xFFEF4444),
                                                    size: 22),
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
                    child: const Text('إغلاق',
                        style:
                            TextStyle(color: Color(0xFF38BDF8), fontSize: 13)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDeleteMemberDialog(
      BuildContext context, String devId, String memberName) {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppThemeHelper.surface(dialogContext),
            title: Text('⚠️ تأكيد حذف عضو مشترك',
                style: TextStyle(
                    color: AppThemeHelper.accentTitle(dialogContext),
                    fontSize: 15,
                    fontWeight: FontWeight.bold)),
            content: Text(
                'هل أنت متأكد من إلغاء تفعيل وحذف العضو ($memberName) من المؤسسة؟',
                style: TextStyle(
                    color: AppThemeHelper.textPrimary(dialogContext),
                    fontSize: 12)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text('إلغاء',
                    style: TextStyle(
                        color: AppThemeHelper.textSecondary(dialogContext))),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  try {
                    await SchoolDeviceAccessService.removeAllowedDevice(
                      schoolCode: _schoolCode,
                      targetDeviceId: devId,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content:
                              Text('🗑️ تم حذف العضو ($memberName) بنجاح')));
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('❌ تعذر الحذف: $e')));
                    }
                  }
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626)),
                child: const Text('تأكيد الحذف',
                    style: TextStyle(color: Colors.white, fontSize: 11)),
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
            backgroundColor: AppThemeHelper.surface(context),
            title: Text('📱 طلبات الأجهزة الجديدة (قيد الانتظار)',
                style: TextStyle(
                    color: AppThemeHelper.accentTitle(context),
                    fontSize: 16,
                    fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: MediaQuery.of(context).size.width * 0.95,
              height: MediaQuery.of(context).size.height * 0.7,
              child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: SchoolDeviceAccessService.watchRegistryDoc(_schoolCode),
                builder: (context, regSnap) {
                  final regPending =
                      SchoolDeviceAccessService.normalizeDeviceList(
                          regSnap.data?.data()?['pendingDevices']);
                  return StreamBuilder<QuerySnapshot>(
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
                      final byId = <String, Map<String, dynamic>>{};
                      for (final doc in snapshot.data!.docs) {
                        final id = doc.id.trim().toUpperCase();
                        byId[id] = Map<String, dynamic>.from(
                            doc.data() as Map<String, dynamic>);
                      }
                      for (final id in regPending) {
                        byId.putIfAbsent(
                          id,
                          () => {
                            'device_id': id,
                            'admin_name': 'طلب التحاق جديد',
                            'admin_phone': 'غير متوفر',
                          },
                        );
                      }
                      final entries = byId.entries.toList();
                      if (entries.isEmpty) {
                        return Center(
                            child: Text('لا توجد أي طلبات أجهزة معلقة حالياً.',
                                style: TextStyle(
                                    color:
                                        AppThemeHelper.textSecondary(context),
                                    fontSize: 13)));
                      }
                      return ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final devId = entries[index].key;
                          final dData = entries[index].value;
                          final adminName =
                              (dData['admin_name'] ?? 'بدون اسم').toString();
                          final adminPhone =
                              (dData['admin_phone'] ?? 'غير متوفر').toString();

                          return Card(
                            color: AppThemeHelper.cardMuted(context),
                            child: Padding(
                              padding: const EdgeInsets.all(10.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('الاسم: $adminName',
                                      style: TextStyle(
                                          color: AppThemeHelper.textPrimary(
                                              context),
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 2),
                                  Text('معرف الجهاز: $devId',
                                      style: TextStyle(
                                          color: AppThemeHelper.textSecondary(
                                              context),
                                          fontSize: 10.5)),
                                  if (adminPhone.isNotEmpty &&
                                      adminPhone != 'غير متوفر') ...[
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Text('رقم الهاتف: ',
                                            style: TextStyle(
                                                color:
                                                    AppThemeHelper.accentLink(
                                                        context),
                                                fontSize: 11)),
                                        Flexible(
                                          child: SmartPhoneText(
                                            phone: adminPhone,
                                            copyLabel: 'هاتف $adminName',
                                            style: TextStyle(
                                                color:
                                                    AppThemeHelper.accentLink(
                                                        context),
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton(
                                          onPressed: () async {
                                            await SchoolDeviceAccessService
                                                .approvePendingDevice(
                                              schoolCode: _schoolCode,
                                              targetDeviceId: devId,
                                            );
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(const SnackBar(
                                                      content: Text(
                                                          '✅ تمت الموافقة على الجهاز بنجاح!')));
                                            }
                                          },
                                          style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF15803D),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 6)),
                                          child: const Text('موافقة',
                                              style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11)),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: ElevatedButton(
                                          onPressed: () async {
                                            await SchoolDeviceAccessService
                                                .rejectPendingDevice(
                                              schoolCode: _schoolCode,
                                              targetDeviceId: devId,
                                            );
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(const SnackBar(
                                                      content: Text(
                                                          '❌ تم رفض طلب الجهاز بنجاح')));
                                            }
                                          },
                                          style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFFDC2626),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 6)),
                                          child: const Text('رفض',
                                              style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11)),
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
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق',
                    style: TextStyle(color: Color(0xFF38BDF8), fontSize: 14)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showChangeSchoolCodeDialog(BuildContext context) {
    final TextEditingController newCodeCtrl = TextEditingController();
    bool submitting = false;
    String dialogMsg = '';

    showDialog(
      context: context,
      builder: (BuildContext dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: AppThemeHelper.surface(ctx),
                title: Text(
                  'تغيير رمز المؤسسة / الالتحاق بمؤسسة مشتركة',
                  style: TextStyle(
                    color: AppThemeHelper.accentTitle(ctx),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'رمز المؤسسة الحالي: $_schoolCode',
                      style: TextStyle(
                        color: AppThemeHelper.accentLink(ctx),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'عند إدخال رمز مؤسسة قائمة، سيتم إرسال طلب التحاق تلقائياً إلى المشرف الرئيسي للمؤسسة ولن تتمكن من الوصول إلى بياناتها المشتركة إلا بعد الموافقة.',
                      style: TextStyle(
                        color: AppThemeHelper.textSecondary(ctx),
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: newCodeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      style: TextStyle(color: AppThemeHelper.textPrimary(ctx)),
                      decoration: InputDecoration(
                        labelText: 'رمز المؤسسة الجديد (مثال: RHD)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                        fillColor: AppThemeHelper.surfaceAlt(ctx),
                        isDense: true,
                      ),
                    ),
                    if (dialogMsg.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        dialogMsg,
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: submitting ? null : () => Navigator.pop(ctx),
                    child: Text(
                      'إلغاء',
                      style:
                          TextStyle(color: AppThemeHelper.textSecondary(ctx)),
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: submitting
                        ? null
                        : () async {
                            final entered =
                                newCodeCtrl.text.trim().toUpperCase();
                            if (entered.isEmpty) {
                              setDState(() => dialogMsg =
                                  '⚠️ المرجو إدخال رمز المؤسسة الجديد.');
                              return;
                            }
                            setDState(() {
                              submitting = true;
                              dialogMsg = '';
                            });
                            final prefs = await SharedPreferences.getInstance();
                            final adminName =
                                (prefs.getString('admin_name') ?? '').trim();
                            final adminPhone =
                                (prefs.getString('admin_phone') ?? '').trim();
                            try {
                              final res = await SchoolDeviceAccessService
                                  .requestChangeSchoolCode(
                                newSchoolCode: entered,
                                oldSchoolCode: _schoolCode,
                                deviceId: _currentDeviceId,
                                adminName: adminName,
                                adminPhone: adminPhone,
                              );
                              if (!ctx.mounted) return;
                              if (res.isPending) {
                                Navigator.pop(ctx);
                                if (!context.mounted) return;
                                await showDialog<void>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (alertCtx) => Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: AlertDialog(
                                      backgroundColor:
                                          AppThemeHelper.surface(alertCtx),
                                      title: const Text(
                                        '⏳ طلب الالتحاق قيد الانتظار',
                                        style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.orange),
                                      ),
                                      content: Text(
                                        SchoolDeviceAccessService
                                            .kPendingJoinMessage,
                                        style: TextStyle(
                                          color: AppThemeHelper.textPrimary(
                                              alertCtx),
                                          fontSize: 13,
                                          height: 1.45,
                                        ),
                                      ),
                                      actions: [
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF0EA5E9)),
                                          onPressed: () =>
                                              Navigator.pop(alertCtx),
                                          child: const Text('حسناً',
                                              style: TextStyle(
                                                  color: Colors.white)),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                                if (!context.mounted) return;
                                Navigator.of(context).pushAndRemoveUntil(
                                  MaterialPageRoute(
                                    builder: (_) => const ActivationPage(),
                                  ),
                                  (route) => false,
                                );
                              } else if (res.approved) {
                                Navigator.pop(ctx);
                                setState(() {
                                  _schoolCode = res.schoolCode;
                                  _isMasterDevice = res.isOwner;
                                });
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '✅ تم ربط الجهاز برمز المؤسسة (${res.schoolCode}) بنجاح.',
                                      ),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                              } else {
                                setDState(() {
                                  submitting = false;
                                  dialogMsg = res.message;
                                });
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                setDState(() {
                                  submitting = false;
                                  dialogMsg = '❌ تعذر إرسال الطلب: $e';
                                });
                              }
                            }
                          },
                    icon: const Icon(Icons.swap_horiz, size: 16),
                    label: Text(
                      submitting ? 'جاري الإرسال...' : 'إرسال الطلب',
                    ),
                  ),
                ],
              ),
            );
          },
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
            backgroundColor: AppThemeHelper.surface(context),
            title: Text('📥 دعوة عضو جديد عبر الواتساب',
                style: TextStyle(
                    color: AppThemeHelper.accentTitle(context),
                    fontSize: 15,
                    fontWeight: FontWeight.bold)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    'أدخل رقم هاتف العضو لإرسال دعوة الانضمام وكود المؤسسة مباشرة عبر الواتساب:',
                    style: TextStyle(
                        color: AppThemeHelper.textPrimary(context),
                        fontSize: 12)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  style: TextStyle(color: AppThemeHelper.textPrimary(context)),
                  decoration: InputDecoration(
                    hintText: 'مثال: 06XXXXXXXX',
                    hintStyle: TextStyle(
                        color: AppThemeHelper.textSecondary(context),
                        fontSize: 11),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6)),
                    filled: true,
                    fillColor: AppThemeHelper.surfaceAlt(context),
                    isDense: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('إغلاق',
                    style:
                        TextStyle(color: AppThemeHelper.textSecondary(context))),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  if (phoneController.text.trim().isNotEmpty) {
                    _sendAdminWhatsAppInvite(phoneController.text.trim());
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
                icon: const Icon(Icons.send, size: 14, color: Colors.white),
                label: const Text('إرسال الدعوة',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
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
    String message =
        'السلام عليكم، تمت دعوتك للانضمام إلى إدارة مؤسستنا في تطبيق (أرجان للتدبير المدرسي).\nالمرجو فتح التطبيق وإدخال كود المؤسسة التالي لتفعيل حسابك:\n*$_schoolCode*';
    String encodedMessage = Uri.encodeComponent(message);
    final Uri whatsappUri =
        Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
    try {
      bool launched =
          await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(whatsappUri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  Future<void> _showAiAssistantBotDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final String adminName = (prefs.getString('admin_name') ?? '').trim();

    final List<Map<String, String>> learnedMemory =
    await CloudAiService.loadGlobalRobotMemory();
    final List<Map<String, String>> savedSession =
    await CloudAiService.loadRobotSessionHistory();
    final apptSummary =
        await AppointmentsService.fetchTodaySummary(_schoolCode);
    final String apptAlert = (apptSummary.todayTotal > 0 ||
            apptSummary.pendingTotal > 0)
        ? '\n📅 تنبيه المواعيد: لديك اليوم ${apptSummary.todayTotal} موعد(مواعيد) و${apptSummary.pendingTotal} طلب(طلبات) في انتظار التأكيد. [[NAVIGATE:appointments]]'
        : '';

    final List<Map<String, String>> messages = [
      {
        'role': 'bot',
        'text':
        'مرحباً بك! أنا مساعد أرجان الذكي 🤖\nأعرف جميع بوابات التطبيق وطريقة استخراج ملفات مسار وFET، وأتحقق من ملفات مؤسستك الحية.\n${CloudAiService.getLiveMissingFilesSummary()}$apptAlert',
      },
      ...savedSession,
    ];

    final TextEditingController inputCtrl = TextEditingController();
    final ScrollController scrollCtrl = ScrollController();
    bool isThinking = false;
    String connectionLabel = 'جاري الفحص...';
    Color connectionColor = const Color(0xFFFDE047);

    Future<bool> checkOnlineConnection() async {
      if (!CloudAiService.enabled) return false;
      if (kIsWeb) return true;
      try {
        final res =
        await InternetAddress.lookup('generativelanguage.googleapis.com')
            .timeout(const Duration(seconds: 4));
        return res.isNotEmpty && res.first.rawAddress.isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    bool didKickInitialCheck = false;
    final bool hasConfiguredKeys = CloudAiService.statusNotifier.value.isReady;
    connectionLabel = hasConfiguredKeys
        ? 'متصل بالذكاء التفاعلي السحابي 🟢'
        : 'الوضع الذكي المحلي المدمج 🟠';
    connectionColor =
    hasConfiguredKeys ? const Color(0xFF34D399) : const Color(0xFFF59E0B);

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          if (!didKickInitialCheck) {
            didKickInitialCheck = true;
            unawaited(checkOnlineConnection().then((online) {
              if (!dCtx.mounted) return;
              final ready =
                  online && CloudAiService.statusNotifier.value.isReady;
              setDState(() {
                connectionLabel = ready
                    ? 'متصل بالسحابة (${learnedMemory.length} قاعدة معرفة متراكمة) 🟢'
                    : 'الوضع الذكي المحلي (بدون أنترنت 100%) 🟠';
                connectionColor =
                ready ? const Color(0xFF34D399) : const Color(0xFFF59E0B);
              });
            }));
          }

          void scrollToBottom() {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (scrollCtrl.hasClients) {
                scrollCtrl.animateTo(
                  scrollCtrl.position.maxScrollExtent,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                );
              }
            });
          }

          Future<void> sendQuestion(String rawQuestion) async {
            final q = rawQuestion.trim();
            if (q.isEmpty || isThinking) return;
            inputCtrl.clear();
            setDState(() {
              messages.add({'role': 'user', 'text': q});
              isThinking = true;
            });
            scrollToBottom();

            String answer = '';
            try {
              final bool online = await checkOnlineConnection();
              if (!online) {
                setDState(() {
                  connectionLabel =
                  'وضع بدون أنترنت — قاعدة المعرفة المدمجة 🟠';
                  connectionColor = const Color(0xFFF59E0B);
                });
                answer = CloudAiService.offlineAssistantAnswer(
                  q,
                  schoolName: _schoolName,
                );
              } else {
                final sessionWithoutWelcome = messages.length > 1
                    ? messages.sublist(1)
                    : <Map<String, String>>[];
                final recent10 = sessionWithoutWelcome.length > 10
                    ? sessionWithoutWelcome
                    .sublist(sessionWithoutWelcome.length - 10)
                    : sessionWithoutWelcome;
                final historyText = recent10
                    .map((m) =>
                '${m['role'] == 'user' ? 'المستعمل' : 'الروبو'}: ${m['text']}')
                    .join('\n');

                final systemPrompt = CloudAiService.buildRobotSystemPrompt(
                  schoolName: _schoolName,
                  schoolCode: _schoolCode,
                  learnedQa: learnedMemory,
                );

                final fullPrompt = '''
$systemPrompt

سجل الحوار الحالي (آخر 10 رسائل):
$historyText

أجب بدقة واختصار عملي عن آخر سؤال للمستعمل.
''';
                answer = await CloudAiService.generateText(
                  fullPrompt,
                  temperature: 0.25,
                );
                setDState(() {
                  connectionLabel = 'متصل بالذكاء السحابي 🟢';
                  connectionColor = const Color(0xFF34D399);
                });
                unawaited(CloudAiService.saveToGlobalRobotMemory(
                  q,
                  answer,
                  schoolName: _schoolName,
                  adminName: adminName,
                ));
              }
            } catch (_) {
              setDState(() {
                connectionLabel = 'الوضع الذكي المحلي المدمج 🟠';
                connectionColor = const Color(0xFFF59E0B);
              });
              answer = CloudAiService.offlineAssistantAnswer(
                q,
                schoolName: _schoolName,
              );
            }

            if (dCtx.mounted) {
              // حلقة التطوير الذاتي (Developer Feedback Loop)
              final fb = DeveloperFeedbackService.detectFeedback(
                userMessage: q,
                aiReply: answer,
              );
              final bool hasNavAppt = answer.contains('[[NAVIGATE:appointments]]') ||
                  q.contains('موعد') ||
                  q.contains('مواعيد');
              String cleaned = DeveloperFeedbackService.stripTags(answer);
              if (fb != null) {
                unawaited(DeveloperFeedbackService.submit(
                  type: fb.type,
                  message: q,
                  aiSummary: fb.summary,
                  schoolCode: _schoolCode,
                  userRole: 'admin',
                  appVersion: GitHubInAppUpdater.currentVersion,
                ));
                if (!cleaned.contains('فريق التطوير')) {
                  cleaned =
                      '$cleaned\n\n📩 تم إرسال ملاحظتك/طلبك تلقائياً إلى فريق التطوير لدراستها وتحسين التطبيق.';
                }
              }
              if (hasNavAppt) {
                cleaned = '$cleaned\n[[NAVIGATE:appointments]]';
              }
              setDState(() {
                messages.add({'role': 'bot', 'text': cleaned.trim()});
                isThinking = false;
              });
              final sessionOnly = messages.length > 1
                  ? messages.sublist(1)
                  : <Map<String, String>>[];
              unawaited(CloudAiService.saveRobotSessionHistory(sessionOnly));
              scrollToBottom();
            }
          }

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: AppThemeHelper.surface(dCtx),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              title: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFF0EA5E9),
                    child: Icon(Icons.smart_toy, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مساعد أرجان الذكي',
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(dCtx),
                              fontSize: 15,
                              fontWeight: FontWeight.bold),
                        ),
                        Text(
                          connectionLabel,
                          style: TextStyle(
                              color: connectionColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'مسح محادثة الجلسة الحالية',
                    icon: Icon(Icons.delete_sweep,
                        color: AppThemeHelper.textSecondary(dCtx), size: 20),
                    onPressed: () {
                      setDState(() {
                        messages.removeRange(1, messages.length);
                      });
                      unawaited(CloudAiService.clearRobotSessionHistory());
                    },
                  ),
                  IconButton(
                    icon: Icon(Icons.close,
                        color: AppThemeHelper.textSecondary(dCtx)),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              content: SizedBox(
                width: 540,
                height: 470,
                child: Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final qChip in const [
                            'شنو الملفات اللي ناقصاني دابا؟',
                            'كيفاش نستخرج ملف الأولياء من مسار؟',
                            'كيفاش نربط مسار بمتصفح Edge؟',
                            'كيفاش نصمم ترويسة الوزارة؟',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: ActionChip(
                                backgroundColor: AppThemeHelper.cardMuted(dCtx),
                                label: Text(qChip,
                                    style: TextStyle(
                                        color: AppThemeHelper.accentLink(dCtx),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold)),
                                onPressed: () => sendQuestion(qChip),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppThemeHelper.surfaceAlt(dCtx),
                          borderRadius: BorderRadius.circular(12),
                          border:
                          Border.all(color: AppThemeHelper.border(dCtx)),
                        ),
                        child: ListView.builder(
                          controller: scrollCtrl,
                          itemCount: messages.length + (isThinking ? 1 : 0),
                          itemBuilder: (_, idx) {
                            if (isThinking && idx == messages.length) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFF0EA5E9))),
                                    SizedBox(width: 8),
                                    Text('جاري التفكير...',
                                        style: TextStyle(
                                            color: Color(0xFF0EA5E9),
                                            fontSize: 11.5)),
                                  ],
                                ),
                              );
                            }
                            final m = messages[idx];
                            final isUser = m['role'] == 'user';
                            final rawText = m['text'] ?? '';
                            final bool showApptBtn = !isUser &&
                                rawText.contains('[[NAVIGATE:appointments]]');
                            final displayText = rawText
                                .replaceAll('[[NAVIGATE:appointments]]', '')
                                .trim();
                            return Align(
                              alignment: isUser
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                constraints:
                                const BoxConstraints(maxWidth: 420),
                                decoration: BoxDecoration(
                                  color: isUser
                                      ? const Color(0xFF1D4ED8)
                                      : AppThemeHelper.cardMuted(dCtx),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SelectableText(
                                      displayText,
                                      style: TextStyle(
                                        color: isUser
                                            ? Colors.white
                                            : AppThemeHelper.textPrimary(dCtx),
                                        fontSize: 12,
                                        height: 1.45,
                                      ),
                                    ),
                                    if (showApptBtn) ...[
                                      const SizedBox(height: 8),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF0EA5E9),
                                          foregroundColor: Colors.white,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          AdminAppointmentsManagerDialog.show(
                                            context,
                                            schoolCode: _schoolCode,
                                            studentsData: globalStudentsData,
                                            absenceHoursResolver: (mc) {
                                              final rec =
                                                  ConductBehaviorManager
                                                      .getRecord(mc);
                                              return (rec['unjustified_hours']
                                                          as num?)
                                                      ?.toDouble() ??
                                                  0;
                                            },
                                            isReferredToAdminResolver: (mc) {
                                              final rec =
                                                  ConductBehaviorManager
                                                      .getRecord(mc);
                                              return (rec['reports_severe']
                                                              as num? ??
                                                          0) >
                                                      0 ||
                                                  (rec['unjustified_hours']
                                                              as num? ??
                                                          0) >=
                                                      8;
                                            },
                                          );
                                        },
                                        icon: const Icon(Icons.calendar_month,
                                            size: 16),
                                        label: const Text(
                                          'فتح المواعيد الإدارية',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: inputCtrl,
                            style: TextStyle(
                                color: AppThemeHelper.textPrimary(dCtx),
                                fontSize: 12.5),
                            decoration: InputDecoration(
                              hintText:
                              'اكتب سؤالك حول أي بوابة أو ملف في التطبيق...',
                              filled: true,
                              fillColor: AppThemeHelper.surfaceAlt(dCtx),
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            onSubmitted: sendQuestion,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0EA5E9),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                          ),
                          onPressed: isThinking
                              ? null
                              : () => sendQuestion(inputCtrl.text),
                          icon: const Icon(Icons.send,
                              size: 16, color: Colors.white),
                          label: const Text('إرسال',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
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
          title: const Text('الإعدادات وإدارة المؤسسة',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          elevation: 0,
          actions: [
            IconButton(
              tooltip: 'مجلد الوثائق',
              icon: const Icon(Icons.folder_open, color: Colors.white),
              onPressed: () => openAppDocumentsFolder(context),
            ),
          ],
        ),
        body: Stack(
            children: [
        Container(
        decoration: BoxDecoration(
        gradient: AppThemeHelper.pageGradient(context),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 118.0),
            children: [

              Text('إدارة الحساب والمؤسسة',
                  style: TextStyle(
                      color: AppThemeHelper.accentLink(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 14)),
              const SizedBox(height: 10),

              Card(
                color: AppThemeHelper.surface(context),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.school,
                          color: AppThemeHelper.accentTitle(context)),
                      title: Text('اسم المؤسسة',
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(context),
                              fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        _regionInfo.isNotEmpty
                            ? '$_schoolName\n$_regionInfo'
                            : _schoolName,
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context),
                            height: 1.3),
                      ),
                    ),
                    Divider(color: AppThemeHelper.border(context)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.image, color: Colors.blue),
                              const SizedBox(width: 12),
                              Text(
                                'شعارات المؤسسة والوزارة',
                                style: TextStyle(
                                  color: AppThemeHelper.textPrimary(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _openMinistryHeaderGenerator,
                              icon: const Icon(Icons.account_balance,
                                  size: 19, color: Color(0xFFFDE047)),
                              label: const Text(
                                '🏛️ صانع ترويسة الوزارة الاحترافي (توليد واعتماد)',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1D4ED8),
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12, horizontal: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: const BorderSide(
                                      color: Color(0xFF60A5FA), width: 1),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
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
                                        color: Colors.white),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _ministryLogoBase64 != null
                                        ? const Color(0xFF059669)
                                        : Colors.blueGrey,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11, horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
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
                                    icon: const Icon(Icons.delete_forever,
                                        color: Colors.redAccent, size: 22),
                                    tooltip: 'حذف لوغو الوزارة',
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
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
                                        color: Colors.white),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _schoolLogoBase64 != null
                                        ? const Color(0xFF059669)
                                        : Colors.blueGrey,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11, horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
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
                                    icon: const Icon(Icons.delete_forever,
                                        color: Colors.redAccent, size: 22),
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

              Card(
                color: AppThemeHelper.surface(context),
                child: ListTile(
                  leading: const Icon(Icons.swap_horiz,
                      color: Color(0xFF0EA5E9)),
                  title: Text(
                    'تغيير رمز المؤسسة / الالتحاق بمؤسسة مشتركة',
                    style: TextStyle(
                      color: AppThemeHelper.textPrimary(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    'الرمز الحالي: $_schoolCode • ${_isMasterDevice ? 'المشرف الرئيسي' : 'عضو مشترك'}',
                    style: TextStyle(
                      color: AppThemeHelper.accentSubLink(context),
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: Icon(
                    Icons.arrow_forward_ios,
                    size: 16,
                    color: AppThemeHelper.textSecondary(context),
                  ),
                  onTap: () => _showChangeSchoolCodeDialog(context),
                ),
              ),
              const SizedBox(height: 10),

              if (!_isMasterDevice) ...[
                Card(
                  color: AppThemeHelper.surface(context),
                  child: ListTile(
                    leading: Icon(Icons.admin_panel_settings_outlined,
                        color: AppThemeHelper.accentLink(context)),
                    title: Text('صلاحيات المشرف الرئيسي',
                        style: TextStyle(
                            color: AppThemeHelper.textPrimary(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5)),
                    subtitle: Text(
                      'أزرار «الأعضاء المشتركين والأجهزة» و«طلبات الأجهزة الجديدة» و«الرقم السري للمسح» متاحة فقط في جهاز المشرف الرئيسي.',
                      style: TextStyle(
                          color: AppThemeHelper.textSecondary(context),
                          fontSize: 11.5),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_isMasterDevice) ...[
                StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream:
                      SchoolDeviceAccessService.watchRegistryDoc(_schoolCode),
                  builder: (context, regSnap) {
                    final regData = regSnap.data?.data();
                    final regOwner = (regData?['ownerDeviceId'] ?? '')
                        .toString()
                        .trim()
                        .toUpperCase();
                    final regAllowed =
                        SchoolDeviceAccessService.normalizeDeviceList(
                            regData?['allowedDevices']);
                    final regPending =
                        SchoolDeviceAccessService.normalizeDeviceList(
                            regData?['pendingDevices']);
                    return StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('schools')
                          .doc(_schoolCode)
                          .collection('devices')
                          .snapshots(),
                      builder: (context, snapshot) {
                        final activeIds = <String>{
                          if (regOwner.isNotEmpty) regOwner,
                          ...regAllowed,
                        };
                        final pendingIds = <String>{...regPending};
                        if (snapshot.hasData) {
                          for (final d in snapshot.data!.docs) {
                            final st =
                                ((d.data() as Map<String, dynamic>)['status'] ??
                                        '')
                                    .toString();
                            final id = d.id.trim().toUpperCase();
                            if (st == 'approved') {
                              activeIds.add(id);
                            } else if (st == 'pending') {
                              pendingIds.add(id);
                            }
                          }
                        }
                        final activeCount = activeIds.length;
                        final pendingCount = pendingIds.length;
                        return Column(
                          children: [
                            Card(
                              color: AppThemeHelper.surface(context),
                              child: ListTile(
                                leading: const Icon(Icons.people,
                                    color: Color(0xFF3B82F6)),
                                title: Text('الأعضاء المشتركين والأجهزة',
                                    style: TextStyle(
                                        color:
                                            AppThemeHelper.textPrimary(context),
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                    'الأعضاء المفعّلون حالياً: ($activeCount هاتف مفعل)',
                                    style: TextStyle(
                                        color: AppThemeHelper.accentSubLink(
                                            context),
                                        fontSize: 12)),
                                trailing: Icon(Icons.arrow_forward_ios,
                                    size: 16,
                                    color:
                                        AppThemeHelper.textSecondary(context)),
                                onTap: () =>
                                    _showActiveDevicesListDialog(context),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Card(
                              color: AppThemeHelper.surface(context),
                              child: ListTile(
                                leading: Icon(Icons.devices,
                                    color: pendingCount > 0
                                        ? Colors.orange
                                        : Colors.grey),
                                title: Text('طلبات الأجهزة الجديدة',
                                    style: TextStyle(
                                        color:
                                            AppThemeHelper.textPrimary(context),
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  pendingCount > 0
                                      ? '⚠️ توجد طلبات معلقة بانتظار موافقتك ($pendingCount)'
                                      : 'لا توجد طلبات معلقة حالياً',
                                  style: TextStyle(
                                    color: pendingCount > 0
                                        ? AppThemeHelper.accentTitle(context)
                                        : AppThemeHelper.textSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                                trailing: Icon(Icons.arrow_forward_ios,
                                    size: 16,
                                    color:
                                        AppThemeHelper.textSecondary(context)),
                                onTap: () => _showPendingDevicesDialog(context),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 10),
                Card(
                  color: AppThemeHelper.surface(context),
                  child: ListTile(
                    leading:
                        const Icon(Icons.lock_reset, color: Color(0xFFEF4444)),
                    title: Text('الرقم السري لمسح بيانات المؤسسة',
                        style: TextStyle(
                            color: AppThemeHelper.textPrimary(context),
                            fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        'تعيين أو تغيير رمز الحماية الخاص بالزر الأحمر في مركز الاستيراد',
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context),
                            fontSize: 12)),
                    trailing: Icon(Icons.arrow_forward_ios,
                        size: 16, color: AppThemeHelper.textSecondary(context)),
                    onTap: () => _showDeletePinDialog(context),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Card(
                color: AppThemeHelper.surface(context),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.vpn_key_outlined,
                              color: Color(0xFF0EA5E9), size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'مفتاح الذكاء الاصطناعي الخاص بالمؤسسة (اختياري)',
                              style: TextStyle(
                                color: AppThemeHelper.textPrimary(context),
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'اتركه فارغاً لاستعمال المفاتيح السحابية المشتركة، أو أدخل مفتاحك المجاني (AIza... لـ Gemini أو gsk_... لـ Groq أو sk-or-... لـ OpenRouter) لحصة مستقلة.',
                        style: TextStyle(
                          color: AppThemeHelper.textSecondary(context),
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _customAiKeyController,
                              obscureText: true,
                              style: TextStyle(
                                color: AppThemeHelper.textPrimary(context),
                                fontSize: 12.5,
                              ),
                              decoration: InputDecoration(
                                hintText: 'AIza... أو gsk_... أو sk-or-...',
                                filled: true,
                                fillColor: AppThemeHelper.surfaceAlt(context),
                                isDense: true,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton(
                            onPressed: _isSavingCustomAiKey
                                ? null
                                : () async {
                              setState(
                                      () => _isSavingCustomAiKey = true);
                              try {
                                await CloudAiService.setCustomSchoolKey(
                                  _schoolCode,
                                  _customAiKeyController.text.trim(),
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        _customAiKeyController.text
                                            .trim()
                                            .isEmpty
                                            ? 'ℹ️ تم مسح المفتاح الخاص والعودة للمفاتيح السحابية'
                                            : '✅ تم حفظ مفتاح الذكاء الاصطناعي الخاص بالمؤسسة',
                                      ),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          '⚠️ تعذر الحفظ السحابي: $e'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(() =>
                                  _isSavingCustomAiKey = false);
                                }
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF15803D),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                            ),
                            child: Text(
                              _isSavingCustomAiKey ? '...' : 'حفظ',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (_showDeveloperAiCard) ...[
                ValueListenableBuilder<CloudAiStatus>(
                  valueListenable: CloudAiService.statusNotifier,
                  builder: (context, aiStatus, _) {
                    return Card(
                      color: AppThemeHelper.surface(context),
                      child: ListTile(
                        leading: const Icon(Icons.auto_awesome,
                            color: Color(0xFF10B981)),
                        title: Text(
                          aiStatus.isReady
                              ? 'الذكاء الاصطناعي السحابي: متصل وجاهز ✅'
                              : (!aiStatus.enabled
                              ? 'الذكاء الاصطناعي السحابي: متوقف حالياً'
                              : 'الذكاء الاصطناعي: بدون مفاتيح في السحابة ⚠️'),
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(context),
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5),
                        ),
                        subtitle: Text(
                          aiStatus.isReady
                              ? 'النموذج النشط: ${aiStatus.activeModel} • إجمالي المفاتيح: ${aiStatus.keysCount}${aiStatus.hasFallback ? ' + احتياطي' : ''}'
                              : 'أضف gemini_keys أو groq_keys أو openrouter_keys في Firestore ← system_config/ai_settings',
                          style: TextStyle(
                              color: aiStatus.isReady
                                  ? AppThemeHelper.accentSubLink(context)
                                  : const Color(0xFFF59E0B),
                              fontSize: 11.5),
                        ),
                        trailing: IconButton(
                          tooltip: 'تحديث المزامنة من السحابة',
                          icon: Icon(Icons.sync,
                              color: AppThemeHelper.accentLink(context)),
                          onPressed: () async {
                            final ok = await CloudAiService.refreshSync();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(SnackBar(
                                content: Text(ok
                                    ? '✅ تم تحديث إعدادات الذكاء الاصطناعي السحابي'
                                    : '⚠️ تعذر الاتصال بالسحابة مؤقتاً'),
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
              ],
              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeModeService.themeModeNotifier,
                builder: (context, mode, _) {
                  final isLight = mode == ThemeMode.light;
                  return Card(
                    color: AppThemeHelper.surface(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppThemeHelper.border(context)),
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
                                color: AppThemeHelper.accentTitle(context),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('مظهر التطبيق',
                                        style: TextStyle(
                                            color: AppThemeHelper.textPrimary(
                                                context),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14)),
                                    Text(
                                      isLight
                                          ? 'الوضع الفاتح الاحترافي مفعّل حالياً'
                                          : 'الوضع الليلي المريح مفعّل حالياً',
                                      style: TextStyle(
                                          color: AppThemeHelper.textSecondary(
                                              context),
                                          fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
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
                              onSelectionChanged: (selection) {
                                ThemeModeService.setMode(selection.first);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: GestureDetector(
                    onTap: () {
                      _versionTapCount++;
                      if (_versionTapCount >= 5) {
                        _versionTapCount = 0;
                        setState(() =>
                        _showDeveloperAiCard = !_showDeveloperAiCard);
                      }
                    },
                    onLongPress: () {
                      setState(
                              () => _showDeveloperAiCard = !_showDeveloperAiCard);
                    },
                    child: Text(
                      'التدبير الإداري - الإصدار v${GitHubInAppUpdater.currentVersion}',
                      style: TextStyle(
                          color: AppThemeHelper.textSecondary(context),
                          fontSize: 12),
                    ),
                  ),
                ),
              ),
            ],
      ),
        ),
              PositionedDirectional(
                bottom: 14,
                end: 16,
                child: ArjanStudentRobotMascot(
                  onTap: () => _showAiAssistantBotDialog(context),
                ),
              ),
            ],
        ),
      ),
    );
  }

  Future<void> _showDeletePinDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    String currentPin = prefs.getString('delete_pin_$_schoolCode') ?? '';
    if (currentPin.isEmpty && _schoolCode.isNotEmpty) {
      try {
        final secDoc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(_schoolCode)
            .collection('settings')
            .doc('security')
            .get();
        currentPin = (secDoc.data()?['delete_pin'] ?? '').toString().trim();
      } catch (_) {}
    }

    if (!context.mounted) return;
    final oldPinCtrl = TextEditingController();
    final newPinCtrl = TextEditingController();
    final confirmPinCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppThemeHelper.surface(ctx),
          title: Text('🔐 الرقم السري لمسح البيانات',
              style: TextStyle(
                  color: AppThemeHelper.accentTitle(ctx),
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (currentPin.isNotEmpty) ...[
                TextField(
                  controller: oldPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: AppThemeHelper.textPrimary(ctx)),
                  decoration: InputDecoration(
                      labelText: 'الرقم السري الحالي',
                      filled: true,
                      fillColor: AppThemeHelper.surfaceAlt(ctx)),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: newPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: TextStyle(color: AppThemeHelper.textPrimary(ctx)),
                decoration: InputDecoration(
                    labelText: 'الرقم السري الجديد (4 أرقام على الأقل)',
                    filled: true,
                    fillColor: AppThemeHelper.surfaceAlt(ctx)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: TextStyle(color: AppThemeHelper.textPrimary(ctx)),
                decoration: InputDecoration(
                    labelText: 'تأكيد الرقم السري الجديد',
                    filled: true,
                    fillColor: AppThemeHelper.surfaceAlt(ctx)),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('إلغاء',
                    style:
                        TextStyle(color: AppThemeHelper.textSecondary(ctx)))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              onPressed: () async {
                if (currentPin.isNotEmpty &&
                    oldPinCtrl.text.trim() != currentPin) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text('❌ الرقم السري الحالي غير صحيح'),
                      backgroundColor: Colors.red));
                  return;
                }
                final np = newPinCtrl.text.trim();
                if (np.length < 4 || np != confirmPinCtrl.text.trim()) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text(
                          '⚠️ تأكد من تطابق الرقم السري (4 أرقام على الأقل)'),
                      backgroundColor: Colors.orange));
                  return;
                }
                await prefs.setString('delete_pin_$_schoolCode', np);
                try {
                  await FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('settings')
                      .doc('security')
                      .set({
                    'delete_pin': np,
                    'updated_at': FieldValue.serverTimestamp()
                  }, SetOptions(merge: true));
                } catch (_) {}
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                        content:
                            Text('✅ تم حفظ الرقم السري للحذف محلياً وسحابياً'),
                        backgroundColor: Colors.green),
                  );
                }
              },
              child: const Text('حفظ', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  // تم نقل إدارة الذكاء الاصطناعي بالكامل إلى CloudAiService (Zero-Touch)
}

class MinistryHeaderGeneratorDialog extends StatefulWidget {
  final String initialSchoolName;
  final String initialRegionInfo;
  final void Function(String schoolName, String regionInfo)? onSchoolApplied;

  const MinistryHeaderGeneratorDialog({
    super.key,
    this.initialSchoolName = '',
    this.initialRegionInfo = '',
    this.onSchoolApplied,
  });

  @override
  State<MinistryHeaderGeneratorDialog> createState() =>
      _MinistryHeaderGeneratorDialogState();
}

class _MinistryHeaderGeneratorDialogState
    extends State<MinistryHeaderGeneratorDialog> {
  final GlobalKey _previewBoundaryKey = GlobalKey();

  // قاعدة بيانات الأكاديميات الجهوية الـ 12 والمديريات الإقليمية الـ 82 (عربي + تيفيناغ)
  static const Map<String, Map<String, dynamic>> _moroccoEducationDb = {
    'العيون الساقية الحمراء': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵍⵄⵢⵓⵏ - ⵜⴰⵔⴳⴰ ⵜⴰⵣⴳⴳⵯⴰⵖⵜ',
      'directorates': {
        'بوجدور': 'ⴱⵓⵊⴷⵓⵔ',
        'العيون': 'ⵍⵄⵢⵓⵏ',
        'السمارة': 'ⵙⵙⵎⴰⵔⴰ',
        'طرفاية': 'ⵟⴰⵔⴼⴰⵢⴰ',
      },
    },
    'طنجة تطوان الحسيمة': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵟⴰⵏⵊⴰ - ⵜⵉⵟⵟⴰⵡⵉⵏ - ⵍⵃⵓⵙⵉⵎⴰ',
      'directorates': {
        'طنجة - أصيلة': 'ⵟⴰⵏⵊⴰ - ⴰⵚⵉⵍⴰ',
        'الفحص - أنجرة': 'ⵍⴼⴰⵃⵚ - ⴰⵏⵊⵔⴰ',
        'تطوان': 'ⵜⵉⵟⵟⴰⵡⵉⵏ',
        'المضيق - الفنيدق': 'ⵍⵎⴹⵢⵇ - ⵍⴼⵏⵉⴷⵇ',
        'شفشاون': 'ⵛⴼⵛⴰⵡⵏ',
        'العرائش': 'ⵍⵄⵔⴰⵢⵛ',
        'وزان': 'ⵡⴰⵣⵣⴰⵏ',
        'الحسيمة': 'ⵍⵃⵓⵙⵉⵎⴰ',
      },
    },
    'الشرق': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵓⴳⵎⵓⴹ',
      'directorates': {
        'وجدة - أنجاد': 'ⵡⵊⴷⴰ - ⴰⵏⴳⴰⴷ',
        'الناظور': 'ⵏⵏⴰⴹⵓⵔ',
        'الدريوش': 'ⴷⴷⵔⵉⵡⵛ',
        'بركان': 'ⴱⵔⴽⴰⵏ',
        'تاوريرت': 'ⵜⴰⵡⵔⵉⵔⵜ',
        'جرادة': 'ⵊⵔⴰⴷⴰ',
        'فجيج': 'ⴼⵉⴳⵉⴳ',
        'جرسيف': 'ⴳⵔⵙⵉⴼ',
      },
    },
    'فاس مكناس': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⴼⴰⵙ - ⵎⴽⵏⴰⵙ',
      'directorates': {
        'فاس': 'ⴼⴰⵙ',
        'مكناس': 'ⵎⴽⵏⴰⵙ',
        'الحاجب': 'ⵍⵃⴰⵊⴱ',
        'إفران': 'ⵉⴼⵔⴰⵏ',
        'صفرو': 'ⵚⴼⵕⵓ',
        'مولاي يعقوب': 'ⵎⵓⵍⴰⵢ ⵢⴰⵄⵇⵓⴱ',
        'تاونات': 'ⵜⴰⵡⵏⴰⵜ',
        'تازة': 'ⵜⴰⵣⴰ',
        'بولمان': 'ⴱⵓⵍⵎⴰⵏ',
      },
    },
    'الرباط سلا القنيطرة': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵕⵕⴱⴰⵟ - ⵙⵍⴰ - ⵍⵇⵏⵉⵟⵔⴰ',
      'directorates': {
        'الرباط': 'ⵕⵕⴱⴰⵟ',
        'سلا': 'ⵙⵍⴰ',
        'الصخيرات - تمارة': 'ⵚⵚⵅⵉⵔⴰⵜ - ⵜⵎⴰⵔⴰ',
        'القنيطرة': 'ⵍⵇⵏⵉⵟⵔⴰ',
        'الخميسات': 'ⵍⵅⵎⵉⵙⴰⵜ',
        'سيدي قاسم': 'ⵙⵉⴷⵉ ⵇⴰⵙⵎ',
        'سيدي سليمان': 'ⵙⵉⴷⵉ ⵙⵍⵉⵎⴰⵏ',
      },
    },
    'بني ملال خنيفرة': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⴱⵏⵉ ⵎⵍⵍⴰⵍ - ⵅⵏⵉⴼⵔⴰ',
      'directorates': {
        'بني ملال': 'ⴱⵏⵉ ⵎⵍⵍⴰⵍ',
        'أزيلال': 'ⴰⵣⵉⵍⴰⵍ',
        'الفقيه بن صالح': 'ⵍⴼⵇⵉⵀ ⴱⵏ ⵚⴰⵍⵃ',
        'خنيفرة': 'ⵅⵏⵉⴼⵔⴰ',
        'خريبكة': 'ⵅⵔⵉⴱⴳⴰ',
      },
    },
    'الدار البيضاء سطات': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵜⴰⴷⴷⴰⵔⵜ ⵜⴰⵎⵍⵍⴰⵍⵜ - ⵙⵟⵟⴰⵜ',
      'directorates': {
        'أنفا': 'ⴰⵏⴼⴰ',
        'الفداء - مرس السلطان': 'ⵍⴼⵉⴷⴰ - ⵎⵔⵙ ⵙⵙⵍⵟⴰⵏ',
        'عين السبع - الحي المحمدي': 'ⵄⵉⵏ ⵙⵙⴱⵄ - ⵍⵃⴰⵢ ⵍⵎⵓⵃⵎⵎⴰⴷⵉ',
        'الحي الحسني': 'ⵍⵃⴰⵢ ⵍⵃⴰⵙⴰⵏⵉ',
        'عين الشق': 'ⵄⵉⵏ ⵛⵛⵇ',
        'سيدي البرنوصي': 'ⵙⵉⴷⵉ ⵍⴱⵔⵏⵓⵚⵉ',
        'ابن مسيك': 'ⴱⵏ ⵎⵙⵉⴽ',
        'مولاي رشيد': 'ⵎⵓⵍⴰⵢ ⵕⵛⵉⴷ',
        'المحمدية': 'ⵍⵎⵓⵃⵎⵎⴰⴷⵉⵢⴰ',
        'النواصر': 'ⵏⵏⵡⴰⵚⵕ',
        'مديونة': 'ⵎⴷⵢⵓⵏⴰ',
        'الجديدة': 'ⵍⵊⴰⴷⵉⴷⴰ',
        'سيدي بنور': 'ⵙⵉⴷⵉ ⴱⵏⵏⵓⵔ',
        'سطات': 'ⵙⵟⵟⴰⵜ',
        'برشيد': 'ⴱⵔⵛⵉⴷ',
        'بنسليمان': 'ⴱⵏⵙⵍⵉⵎⴰⵏ',
      },
    },
    'مراكش آسفي': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵎⵕⵕⴰⴽⵛ - ⴰⵙⴼⵉ',
      'directorates': {
        'مراكش': 'ⵎⵕⵕⴰⴽⵛ',
        'الحوز': 'ⵍⵃⴰⵡⵣ',
        'شيشاوة': 'ⵛⵉⵛⴰⵡⴰ',
        'قلعة السراغنة': 'ⵇⵍⵄⵜ ⵙⵙⵔⴰⵖⵏⴰ',
        'الرحامنة': 'ⵕⵕⵃⴰⵎⵏⴰ',
        'آسفي': 'ⴰⵙⴼⵉ',
        'الصويرة': 'ⵚⵚⵡⵉⵔⴰ',
        'اليوسفية': 'ⵍⵢⵓⵙⵓⴼⵉⵢⴰ',
      },
    },
    'درعة تافيلالت': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⴷⵔⵄⴰ - ⵜⴰⴼⵉⵍⴰⵍⵜ',
      'directorates': {
        'الرشيدية': 'ⵕⵕⴰⵛⵉⴷⵉⵢⴰ',
        'ورزازات': 'ⵡⴰⵔⵣⴰⵣⴰⵜ',
        'ميدلت': 'ⵎⵉⴷⵍⵜ',
        'تنغير': 'ⵜⵉⵏⵖⵉⵔ',
        'زاكورة': 'ⵣⴰⴳⵓⵔⴰ',
      },
    },
    'سوس ماسة': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⵙⵓⵙ - ⵎⴰⵙⵙⴰ',
      'directorates': {
        'أكادير إداوتنان': 'ⴰⴳⴰⴷⵉⵔ ⵉⴷⴰ ⵓⵜⴰⵏⴰⵏ',
        'إنزكان أيت ملول': 'ⵉⵏⵣⴳⴳⴰⵏ ⴰⵢⵜ ⵎⵍⵍⵓⵍ',
        'اشتوكة أيت باها': 'ⵛⵜⵓⴽⴰ ⴰⵢⵜ ⴱⴰⵀⴰ',
        'تارودانت': 'ⵜⴰⵔⵓⴷⴰⵏⵜ',
        'تزنيت': 'ⵜⵉⵣⵏⵉⵜ',
        'طاطا': 'ⵟⴰⵟⴰ',
      },
    },
    'كلميم واد نون': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⴳⵓⵍⵎⵉⵎ - ⵡⴰⴷ ⵏⵓⵏ',
      'directorates': {
        'كلميم': 'ⴳⵓⵍⵎⵉⵎ',
        'طانطان': 'ⵟⴰⵏⵟⴰⵏ',
        'سيدي إفني': 'ⵙⵉⴷⵉ ⵉⴼⵏⵉ',
        'أسا - الزاك': 'ⴰⵙⵙⴰ - ⵣⵣⴰⴳ',
      },
    },
    'الداخلة وادي الذهب': {
      'tifinagh': 'ⵏ ⵜⵎⵏⴰⴹⵜ ⵏ ⴷⴷⴰⵅⵍⴰ - ⵡⴰⴷ ⴷⴷⵀⴰⴱ',
      'directorates': {
        'وادي الذهب': 'ⵡⴰⴷ ⴷⴷⵀⴰⴱ',
        'أوسرد': 'ⴰⵡⵙⵔⴷ',
      },
    },
  };

  // قاعدة بيانات مدمجة للمؤسسات التعليمية (تعمل 100% بدون إنترنت)
  static const List<dynamic> _builtInSchoolsDb = [
    {
      'name': 'الثانوية التأهيلية أحمد بن محمد الراشدي',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⴰⵃⵎⴰⴷ ⴱⵏ ⵎⵓⵃⴰⵎⵎⴰⴷ ⵕⵕⴰⵛⵉⴷⵉ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية التأهيلية جابر بن حيان',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵊⴰⴱⵉⵔ ⴱⵏ ⵃⴰⵢⵢⴰⵏ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية التأهيلية النصر',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵏⵏⴰⵚⵕ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية الإعدادية عمر بن الخطاب',
      'tifinagh': 'ⵜⴰⵙⵉⵏⴰⵡⵜ ⵜⴰⵙⵎⵓⵜⵜⴰⴳⵜ ⵄⵓⵎⴰⵔ ⴱⵏ ⵍⵅⵟⵟⴰⴱ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية الإعدادية 11 يناير',
      'tifinagh': 'ⵜⴰⵙⵉⵏⴰⵡⵜ ⵜⴰⵙⵎⵓⵜⵜⴰⴳⵜ 11 ⵢⴰⵏⴰⵢⵔ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية الإعدادية المسيرة الخضراء',
      'tifinagh': 'ⵜⴰⵙⵉⵏⴰⵡⵜ ⵜⴰⵙⵎⵓⵜⵜⴰⴳⵜ ⵍⵎⴰⵙⵉⵔⴰ ⵍⵅⴰⴹⵕⴰ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية الإعدادية أبي بكر الصديق',
      'tifinagh': 'ⵜⴰⵙⵉⵏⴰⵡⵜ ⵜⴰⵙⵎⵓⵜⵜⴰⴳⵜ ⴰⴱⵉ ⴱⴰⴽⵔ ⵚⵚⵉⴷⴷⵉⵇ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'المدرسة الابتدائية المسيرة الخضراء',
      'tifinagh': 'ⵜⵉⵏⵎⵍ ⵜⴰⵎⵏⵣⵓⵜ ⵍⵎⴰⵙⵉⵔⴰ ⵍⵅⴰⴹⵕⴰ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'المدرسة الابتدائية بئر أنزران',
      'tifinagh': 'ⵜⵉⵏⵎⵍ ⵜⴰⵎⵏⵣⵓⵜ ⴱⵉⵔ ⴰⵏⵣⴰⵔⴰⵏ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'المدرسة الابتدائية الحسن الثاني',
      'tifinagh': 'ⵜⵉⵏⵎⵍ ⵜⴰⵎⵏⵣⵓⵜ ⵍⵃⴰⵙⴰⵏ ⵡⵉⵙⵙ ⵙⵉⵏ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'بوجدور',
    },
    {
      'name': 'الثانوية التأهيلية لسان الدين بن الخطيب',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵍⵉⵙⴰⵏ ⴷⴷⵉⵏ ⴱⵏ ⵍⵅⴰⵟⵉⴱ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'العيون',
    },
    {
      'name': 'الثانوية التأهيلية محمد الخامس',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵎⵓⵃⴰⵎⵎⴰⴷ ⵡⵉⵙⵙ ⵙⵎⵎⵓⵙ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'العيون',
    },
    {
      'name': 'الثانوية التأهيلية مولاي رشيد',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵎⵓⵍⴰⵢ ⵕⴰⵛⵉⴷ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'السمارة',
    },
    {
      'name': 'الثانوية التأهيلية طرفاية',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵟⴰⵔⴼⴰⵢⴰ',
      'academy': 'العيون الساقية الحمراء',
      'directorate': 'طرفاية',
    },
    {
      'name': 'الثانوية التأهيلية ابن سينا',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵉⴱⵏ ⵙⵉⵏⴰ',
      'academy': 'الرباط سلا القنيطرة',
      'directorate': 'الرباط',
    },
    {
      'name': 'الثانوية التأهيلية الخوارزمي',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵍⵅⴰⵡⴰⵔⵉⵣⵎⵉ',
      'academy': 'الدار البيضاء سطات',
      'directorate': 'أنفا',
    },
    {
      'name': 'الثانوية التأهيلية يوسف بن تاشفين',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵢⵓⵙⴼ ⴱⵏ ⵜⴰⵛⴼⵉⵏ',
      'academy': 'سوس ماسة',
      'directorate': 'أكادير إداوتنان',
    },
    {
      'name': 'الثانوية التأهيلية ابن عباد',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵉⴱⵏ ⵄⴰⴱⴱⴰⴷ',
      'academy': 'مراكش آسفي',
      'directorate': 'مراكش',
    },
    {
      'name': 'الثانوية التأهيلية مولاي إدريس',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵎⵓⵍⴰⵢ ⵉⴷⵔⵉⵙ',
      'academy': 'فاس مكناس',
      'directorate': 'فاس',
    },
    {
      'name': 'الثانوية التأهيلية مولاي يوسف',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵎⵓⵍⴰⵢ ⵢⵓⵙⴼ',
      'academy': 'طنجة تطوان الحسيمة',
      'directorate': 'طنجة - أصيلة',
    },
    {
      'name': 'الثانوية التأهيلية عمر بن عبد العزيز',
      'tifinagh': 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ ⵄⵓⵎⴰⵔ ⴱⵏ ⵄⴰⴱⴷ ⵍⵄⴰⵣⵉⵣ',
      'academy': 'الشرق',
      'directorate': 'وجدة - أنجاد',
    },
  ];

  List<dynamic> _customSavedSchools = [];
  List<dynamic> _filteredSchools = [];
  bool _showSuggestions = false;

  String _selectedAcademy = 'العيون الساقية الحمراء';
  String _selectedDirectorate = 'بوجدور';

  late final TextEditingController _ministryLine1Ctrl;
  late final TextEditingController _ministryLine2Ctrl;
  late final TextEditingController _academyLineCtrl;
  late final TextEditingController _directorateLineCtrl;
  late final TextEditingController _tifinaghAcademyCtrl;
  late final TextEditingController _tifinaghDirectorateCtrl;
  late final TextEditingController _schoolNameCtrl;
  late final TextEditingController _tifinaghSchoolCtrl;

  bool _showSchoolName = true;
  bool _transparentBg = true;
  double _horizontalWidthFactor = 0.98;
  double _fontScale = 1.0;
  double _controlsPanelWidth = 390.0;

  String _selectedFont = 'arabswell_1';
  final List<String> _availableFonts = [
    'arabswell_1',
    'Diwani Bent',
    'ae_AlMothnna',
    'ae_AlHor',
    'ae_AlBattar',
    'Amiri',
    'خط النظام الافتراضي',
  ];

  @override
  void initState() {
    super.initState();
    _ministryLine1Ctrl =
        TextEditingController(text: 'وزارة التربية الوطنية والتعليم');
    _ministryLine2Ctrl = TextEditingController(text: 'الأولي والرياضة');
    _academyLineCtrl = TextEditingController();
    _directorateLineCtrl = TextEditingController();
    _tifinaghAcademyCtrl = TextEditingController();
    _tifinaghDirectorateCtrl = TextEditingController();

    final String initialSchool =
        _autoFormatSchoolName(widget.initialSchoolName);
    _schoolNameCtrl = TextEditingController(text: initialSchool);
    _tifinaghSchoolCtrl = TextEditingController(
      text: initialSchool.isNotEmpty
          ? _translateSchoolToTifinagh(initialSchool)
          : '',
    );

    _detectInitialRegionFromText(widget.initialRegionInfo);
    _applyRegionSelection(_selectedAcademy, _selectedDirectorate);
    _loadSavedCustomData();
  }

  @override
  void dispose() {
    _ministryLine1Ctrl.dispose();
    _ministryLine2Ctrl.dispose();
    _academyLineCtrl.dispose();
    _directorateLineCtrl.dispose();
    _tifinaghAcademyCtrl.dispose();
    _tifinaghDirectorateCtrl.dispose();
    _schoolNameCtrl.dispose();
    _tifinaghSchoolCtrl.dispose();
    super.dispose();
  }

  void _detectInitialRegionFromText(String regionText) {
    if (regionText.trim().isEmpty) return;
    for (final entry in _moroccoEducationDb.entries) {
      final dirs = Map<String, String>.from(entry.value['directorates'] as Map);
      for (final d in dirs.keys) {
        if (regionText.contains(d)) {
          _selectedAcademy = entry.key;
          _selectedDirectorate = d;
          return;
        }
      }
      if (regionText.contains(entry.key)) {
        _selectedAcademy = entry.key;
        _selectedDirectorate = dirs.keys.first;
        return;
      }
    }
  }

  String _autoFormatSchoolName(String raw) {
    return raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('الثانويه', 'الثانوية')
        .replaceAll('التاهيلية', 'التأهيلية')
        .replaceAll('التاهيليه', 'التأهيلية')
        .replaceAll('الاعدادية', 'الإعدادية')
        .replaceAll('الاعداديه', 'الإعدادية')
        .replaceAll('الابتدائية', 'الابتدائية')
        .replaceAll('الابتدائيه', 'الابتدائية')
        .trim();
  }

  String _normalizeArabicSearch(String s) {
    return s
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  // ترجمة فورية دقيقة لأسماء المؤسسات التعليمية إلى حرف تيفيناغ الرسمي
  String _translateSchoolToTifinagh(String arabicName) {
    String text = _autoFormatSchoolName(arabicName);
    if (text.isEmpty) return '';

    // 1. البحث أولاً في القاموس المخصص والمحفوظ وفي القاعدة المدمجة
    for (final item in [..._customSavedSchools, ..._builtInSchoolsDb]) {
      if (_normalizeArabicSearch(item['name'] ?? '') ==
          _normalizeArabicSearch(text)) {
        return item['tifinagh'] ?? '';
      }
    }

    // 2. التعرف التلقائي على نوع المؤسسة أينما وردت الصيغة
    String prefixTifinagh = '';
    if (text.contains('الثانوية التأهيلية') ||
        (text.contains('ثانوية') && text.contains('التأهيلية'))) {
      prefixTifinagh = 'ⵜⵉⵙⵉⵏⴰⵡⵜ ⵏ ⵓⵙⵎⵓⵜⵜⴳ';
      text = text
          .replaceAll('الثانوية التأهيلية', '')
          .replaceAll('ثانوية', '')
          .replaceAll('التأهيلية', '');
    } else if (text.contains('الثانوية الإعدادية') ||
        text.contains('إعدادية') ||
        text.contains('الاعدادية')) {
      prefixTifinagh = 'ⵜⴰⵙⵉⵏⴰⵡⵜ ⵜⴰⵙⵎⵓⵜⵜⴰⴳⵜ';
      text = text
          .replaceAll('الثانوية الإعدادية', '')
          .replaceAll('الإعدادية', '')
          .replaceAll('إعدادية', '');
    } else if (text.contains('مجموعة مدارس')) {
      prefixTifinagh = 'ⵜⴰⴳⵔⴰⵡⵜ ⵏ ⵜⵉⵏⵎⴰⵍ';
      text = text.replaceAll('مجموعة مدارس', '');
    } else if (text.contains('المدرسة الابتدائية') ||
        text.contains('ابتدائية') ||
        text.contains('مدرسة')) {
      prefixTifinagh = 'ⵜⵉⵏⵎⵍ ⵜⴰⵎⵏⵣⵓⵜ';
      text = text
          .replaceAll('المدرسة الابتدائية', '')
          .replaceAll('الابتدائية', '')
          .replaceAll('ابتدائية', '')
          .replaceAll('مدرسة', '');
    }

    text = text.trim();

    // 3. قاموس الكلمات والأسماء الشائعة + تحويل حرفي قياسي لباقي الكلمات
    const Map<String, String> commonWords = {
      'أحمد': 'ⴰⵃⵎⴰⴷ',
      'محمد': 'ⵎⵓⵃⴰⵎⵎⴰⴷ',
      'بن': 'ⴱⵏ',
      'ابن': 'ⵉⴱⵏ',
      'الراشدي': 'ⵕⵕⴰⵛⵉⴷⵉ',
      'الحسن': 'ⵍⵃⴰⵙⴰⵏ',
      'الثاني': 'ⵡⵉⵙⵙ ⵙⵉⵏ',
      'السادس': 'ⵡⵉⵙⵙ ⵚⴹⵉⵚ',
      'الخامس': 'ⵡⵉⵙⵙ ⵙⵎⵎⵓⵙ',
      'مولاي': 'ⵎⵓⵍⴰⵢ',
      'سيدي': 'ⵙⵉⴷⵉ',
      'للا': 'ⵍⴰⵍⵍⴰ',
      'المسيرة': 'ⵍⵎⴰⵙⵉⵔⴰ',
      'الخضراء': 'ⵍⵅⴰⴹⵕⴰ',
      'النصر': 'ⵏⵏⴰⵚⵕ',
      'الفتح': 'ⵍⴼⴰⵜⵃ',
      'السلام': 'ⵙⵙⴰⵍⴰⵎ',
      'الأمل': 'ⵍⴰⵎⴰⵍ',
      'الوحدة': 'ⵍⵡⴰⵃⴷⴰ',
      'القدس': 'ⵍⵇⵓⴷⵙ',
      'فلسطين': 'ⴼⵉⵍⵉⵙⵟⵉⵏ',
      'طارق': 'ⵟⴰⵔⵉⵇ',
      'زياد': 'ⵣⵉⵢⴰⴷ',
      'عمر': 'ⵄⵓⵎⴰⵔ',
      'الخوارزمي': 'ⵍⵅⴰⵡⴰⵔⵉⵣⵎⵉ',
      'سينا': 'ⵙⵉⵏⴰ',
      'رشد': 'ⵕⵓⵛⴷ',
      'بطوطة': 'ⴱⴰⵟⵟⵓⵟⴰ',
      'خلدون': 'ⵅⴰⵍⴷⵓⵏ',
    };

    const Map<String, String> charMap = {
      'أ': 'ⴰ',
      'إ': 'ⵉ',
      'آ': 'ⴰ',
      'ا': 'ⴰ',
      'ب': 'ⴱ',
      'ت': 'ⵜ',
      'ث': 'ⵜ',
      'ج': 'ⵊ',
      'ح': 'ⵃ',
      'خ': 'ⵅ',
      'د': 'ⴷ',
      'ذ': 'ⴷ',
      'ر': 'ⵔ',
      'ز': 'ⵣ',
      'س': 'ⵙ',
      'ش': 'ⵛ',
      'ص': 'ⵚ',
      'ض': 'ⴹ',
      'ط': 'ⵟ',
      'ظ': 'ⴹ',
      'ع': 'ⵄ',
      'غ': 'ⵖ',
      'ف': 'ⴼ',
      'ق': 'ⵇ',
      'ك': 'ⴽ',
      'ل': 'ⵍ',
      'م': 'ⵎ',
      'ن': 'ⵏ',
      'ه': 'ⵀ',
      'ة': 'ⴰ',
      'و': 'ⵡ',
      'ؤ': 'ⵓ',
      'ي': 'ⵢ',
      'ى': 'ⴰ',
      'ئ': 'ⵢ',
    };

    final List<String> translatedTokens = [];
    for (final rawWord in text.split(RegExp(r'\s+'))) {
      final w = rawWord.trim();
      if (w.isEmpty) continue;
      if (commonWords.containsKey(w)) {
        translatedTokens.add(commonWords[w]!);
        continue;
      }
      if (RegExp(r'^\d+$').hasMatch(w)) {
        translatedTokens.add(w);
        continue;
      }
      final sb = StringBuffer();
      for (int i = 0; i < w.length; i++) {
        final ch = w[i];
        if (charMap.containsKey(ch)) {
          sb.write(charMap[ch]);
        } else if (RegExp(r'[0-9A-Za-z\-]').hasMatch(ch)) {
          sb.write(ch.toUpperCase());
        }
      }
      if (sb.isNotEmpty) translatedTokens.add(sb.toString());
    }

    final String bodyTifinagh = translatedTokens.join(' ');
    return [prefixTifinagh, bodyTifinagh]
        .where((part) => part.trim().isNotEmpty)
        .join(' ');
  }

  List<dynamic> get _allAvailableSchools {
    final Map<String, Map<String, String>> unique = {};
    for (final item in [..._customSavedSchools, ..._builtInSchoolsDb]) {
      final key = _normalizeArabicSearch(item['name'] ?? '');
      if (key.isNotEmpty) unique[key] = item;
    }
    return unique.values.toList();
  }

  void _onSchoolNameTyped(String rawValue) {
    final formatted = _autoFormatSchoolName(rawValue);
    final queryNorm = _normalizeArabicSearch(formatted);
    final tokens =
        queryNorm.split(' ').where((t) => t.trim().isNotEmpty).toList();

    List<dynamic> matches = [];
    if (tokens.isNotEmpty) {
      matches = _allAvailableSchools.where((school) {
        final haystack = _normalizeArabicSearch(
            '${school['name']} ${school['directorate']} ${school['academy']}');
        return tokens.every((tk) => haystack.contains(tk));
      }).toList();
    }

    setState(() {
      _filteredSchools = matches;
      _showSuggestions = matches.isNotEmpty && tokens.isNotEmpty;
      _tifinaghSchoolCtrl.text =
          formatted.isNotEmpty ? _translateSchoolToTifinagh(formatted) : '';
    });
  }

  void _selectSchoolSuggestion(Map<String, String> school) {
    final String name = school['name'] ?? '';
    final String tif = (school['tifinagh'] ?? '').isNotEmpty
        ? school['tifinagh']!
        : _translateSchoolToTifinagh(name);
    final String ac = school['academy'] ?? _selectedAcademy;
    final String dir = school['directorate'] ?? _selectedDirectorate;

    _applyRegionSelection(ac, dir);
    setState(() {
      _schoolNameCtrl.text = name;
      _tifinaghSchoolCtrl.text = tif;
      _showSuggestions = false;
      _showSchoolName = true;
    });
  }

  Future<void> _saveCurrentSchoolToDictionary() async {
    final String name = _autoFormatSchoolName(_schoolNameCtrl.text);
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ اكتب اسم المؤسسة أولاً لحفظها في القاموس'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final String tif = _tifinaghSchoolCtrl.text.trim().isNotEmpty
        ? _tifinaghSchoolCtrl.text.trim()
        : _translateSchoolToTifinagh(name);

    final entry = <String, String>{
      'name': name,
      'tifinagh': tif,
      'academy': _selectedAcademy,
      'directorate': _selectedDirectorate,
    };

    setState(() {
      _customSavedSchools.removeWhere((e) =>
          _normalizeArabicSearch(e['name'] ?? '') ==
          _normalizeArabicSearch(name));
      _customSavedSchools.insert(0, entry);
      _tifinaghSchoolCtrl.text = tif;
      _showSuggestions = false;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'custom_schools_dictionary_v1', jsonEncode(_customSavedSchools));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم حفظ "$name" في القاموس الدائم بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (_) {}
  }

  void _applyRegionSelection(String academy, String directorate) {
    final academyData = _moroccoEducationDb[academy]!;
    final Map<String, String> dirs =
        Map<String, String>.from(academyData['directorates'] as Map);
    final String validDir =
        dirs.containsKey(directorate) ? directorate : dirs.keys.first;
    final String tifAcademy = academyData['tifinagh'].toString();
    final String tifDir = dirs[validDir] ?? '';

    setState(() {
      _selectedAcademy = academy;
      _selectedDirectorate = validDir;
      _academyLineCtrl.text =
          'الأكاديمية الجهوية للتربية والتكوين\nلجهة $academy';
      _directorateLineCtrl.text = 'المديرية الإقليمية بـ$validDir';
      _tifinaghAcademyCtrl.text =
          'ⵜⴰⴽⴰⴷⵉⵎⵉⵜ ⵜⴰⵏⵎⵏⴰⴹⵜ ⵏ ⵓⵙⴳⵎⵉ ⴷ ⵓⵙⵎⵓⵜⵜⴳ\n$tifAcademy';
      _tifinaghDirectorateCtrl.text = 'ⵜⴰⵎⵀⵍⴰ ⵜⴰⵙⴳⴰⵡⴰⵏⵜ ⵏ $tifDir';
    });
  }

  Future<void> _loadSavedCustomData() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // تحميل القاموس المخصص للمؤسسات
      final String? dictRaw = prefs.getString('custom_schools_dictionary_v1');
      if (dictRaw != null && dictRaw.isNotEmpty) {
        final List decoded = jsonDecode(dictRaw) as List;
        if (mounted) {
          setState(() {
            _customSavedSchools =
                decoded.map((e) => Map<String, String>.from(e as Map)).toList();
          });
        }
      }

      // تحميل الخط المخصص إن وُجد
      final String? customFontB64 = prefs.getString('custom_ministry_font_b64');
      final String? customFontName =
          prefs.getString('custom_ministry_font_name');
      if (customFontB64 != null &&
          customFontName != null &&
          customFontB64.isNotEmpty) {
        final bytes = base64Decode(customFontB64);
        final loader = FontLoader(customFontName);
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
        await loader.load();
        if (mounted) {
          setState(() {
            if (!_availableFonts.contains(customFontName)) {
              _availableFonts.insert(0, customFontName);
            }
            _selectedFont = customFontName;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _pickCustomFont() async {
    try {
      const XTypeGroup fontGroup = XTypeGroup(
        label: 'Fonts (TTF / OTF)',
        extensions: <String>['ttf', 'otf'],
      );
      final XFile? file =
          await openFile(acceptedTypeGroups: <XTypeGroup>[fontGroup]);
      if (file == null) return;

      final Uint8List bytes = await file.readAsBytes();
      final String fontName = file.name
          .replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
      final loader = FontLoader(fontName);
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('custom_ministry_font_b64', base64Encode(bytes));
      await prefs.setString('custom_ministry_font_name', fontName);

      if (mounted) {
        setState(() {
          if (!_availableFonts.contains(fontName)) {
            _availableFonts.insert(0, fontName);
          }
          _selectedFont = fontName;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم تحميل وحفظ الخط ($fontName) بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر تحميل الخط: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  // التقاط الترويسة بدقة فائقة 600 DPI (pixelRatio: 6.25)
  Future<Uint8List?> _captureHeaderBytes(
      {bool forceWhiteBackground = false}) async {
    final bool previousTransparent = _transparentBg;
    if (forceWhiteBackground && _transparentBg) {
      setState(() => _transparentBg = false);
      await Future.delayed(const Duration(milliseconds: 60));
    }

    try {
      final RenderRepaintBoundary? boundary = _previewBoundaryKey.currentContext
          ?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final ui.Image image = await boundary.toImage(pixelRatio: 6.25);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      if (forceWhiteBackground && previousTransparent) {
        if (mounted) setState(() => _transparentBg = true);
      }
    }
  }

  Future<void> _exportFile(bool isPng) async {
    final bytes = await _captureHeaderBytes(forceWhiteBackground: !isPng);
    if (bytes == null) return;

    final String ext = isPng ? 'png' : 'jpg';
    final FileSaveLocation? location = await getSaveLocation(
      suggestedName: 'ترويسة_الوزارة_600DPI_$_selectedDirectorate.$ext',
      acceptedTypeGroups: [
        XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
      ],
    );

    if (location != null) {
      final xFile = XFile.fromData(
        bytes,
        mimeType: isPng ? 'image/png' : 'image/jpeg',
        name: 'ترويسة_الوزارة_600DPI_$_selectedDirectorate.$ext',
      );
      await xFile.saveTo(location.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ تم تصدير الترويسة بدقة 600 DPI بصيغة ${ext.toUpperCase()} بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
      }
    }
  }

  Future<void> _copyHeaderToClipboard() async {
    final bytes = await _captureHeaderBytes(forceWhiteBackground: false);
    if (bytes == null) return;

    try {
      if (!kIsWeb && Platform.isWindows) {
        final tempFile = File(
            '${Directory.systemTemp.path}\\arjan_header_clip_${DateTime.now().millisecondsSinceEpoch}.png');
        await tempFile.writeAsBytes(bytes, flush: true);
        final escapedPath = tempFile.path.replaceAll("'", "''");
        await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Clipboard]::SetImage([System.Drawing.Image]::FromFile('$escapedPath'))",
        ]);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '📋 تم نسخ صورة الترويسة (600 DPI) مباشرة إلى الحافظة! الصقها بـ Ctrl+V'),
              backgroundColor: Colors.green,
            ),
          );
        }
        return;
      }
    } catch (_) {}

    // بديل للهاتف/المتصفح: نسخ النص الرسمي المنسق للحافظة
    final String summaryText =
        'المملكة المغربية\n${_ministryLine1Ctrl.text} ${_ministryLine2Ctrl.text}\n${_academyLineCtrl.text}\n${_directorateLineCtrl.text}\n${_schoolNameCtrl.text}';
    await Clipboard.setData(ClipboardData(text: summaryText));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('📋 تم نسخ بيانات الترويسة إلى الحافظة بنجاح'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? activeFontFamily =
        _selectedFont == 'خط النظام الافتراضي' ? null : _selectedFont;

    final Map<String, String> currentDirectorates = Map<String, String>.from(
        _moroccoEducationDb[_selectedAcademy]!['directorates'] as Map);

    final TextStyle arabicStyle = TextStyle(
      fontFamily: activeFontFamily,
      color: const Color(0xFF0F172A),
      fontSize: 13.5 * _fontScale,
      fontWeight: FontWeight.w800,
      height: 1.36,
    );

    final TextStyle tifinaghStyle = TextStyle(
      color: const Color(0xFF0F172A),
      fontSize: 11.2 * _fontScale,
      fontWeight: FontWeight.w700,
      height: 1.42,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: const Color(0xFF1F2937),
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: SizedBox(
          width: 1140,
          height: 700,
          child: Column(
            children: [
              // 1. شريط عنوان علوي احترافي
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0x33FDE047),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.account_balance,
                          color: Color(0xFFFDE047), size: 20),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🏛️ صانع الترويسة الإدارية الاحترافي — وزارة التربية الوطنية',
                            style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'تعبئة تلقائية ذكية • ترجمة تيفيناغ الرسمية • دقة طباعة 600 DPI (100% Offline)',
                            style: TextStyle(
                                color: Color(0xFF93C5FD), fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white70),
                    ),
                  ],
                ),
              ),

              // 2. منطقة المعاينة الحية + لوحة الإعدادات القابلة للتوسيع بالسحب
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool isWide = constraints.maxWidth > 780;

                    final previewWidget = Container(
                      margin: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Center(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: RepaintBoundary(
                            key: _previewBoundaryKey,
                            child: Container(
                              width: 750 * _horizontalWidthFactor,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 14),
                              color: _transparentBg
                                  ? Colors.transparent
                                  : Colors.white,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // العمود الأيمن: العربية (المملكة + الوزارة + الأكاديمية + المديرية + اسم المؤسسة)
                                  Expanded(
                                    flex: 4,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('المملكة المغربية',
                                            textAlign: TextAlign.center,
                                            style: arabicStyle.copyWith(
                                                fontSize: 15 * _fontScale)),
                                        Text(_ministryLine1Ctrl.text,
                                            textAlign: TextAlign.center,
                                            style: arabicStyle),
                                        if (_ministryLine2Ctrl.text.isNotEmpty)
                                          Text(_ministryLine2Ctrl.text,
                                              textAlign: TextAlign.center,
                                              style: arabicStyle),
                                        Text(_academyLineCtrl.text,
                                            textAlign: TextAlign.center,
                                            style: arabicStyle),
                                        Text(_directorateLineCtrl.text,
                                            textAlign: TextAlign.center,
                                            style: arabicStyle),
                                        if (_showSchoolName &&
                                            _schoolNameCtrl.text
                                                .trim()
                                                .isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            _schoolNameCtrl.text.trim(),
                                            textAlign: TextAlign.center,
                                            style: arabicStyle.copyWith(
                                              color: const Color(0xFF1E3A8A),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  // العمود الأوسط: شعار المملكة المغربية الثابت عالي الجودة
                                  Expanded(
                                    flex: 2,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      child: Image.asset(
                                        'assets/images/coat_of_arms.png',
                                        height: 122,
                                        fit: BoxFit.contain,
                                        filterQuality: FilterQuality.high,
                                        isAntiAlias: true,
                                        errorBuilder: (_, __, ___) => Container(
                                          height: 105,
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                                color: Colors.amber.shade700),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: const Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(Icons.shield,
                                                  color: Colors.amber,
                                                  size: 32),
                                              Text(
                                                'ضع الشعار في\nassets/images/coat_of_arms.png',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                    fontSize: 8.5,
                                                    color: Colors.black87,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // العمود الأيسر: تيفيناغ الرسمي (المملكة + الوزارة + الأكاديمية + المديرية + اسم المؤسسة)
                                  Expanded(
                                    flex: 4,
                                    child: Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('ⵜⴰⴳⵍⴷⵉⵜ ⵏ ⵍⵎⵖⵔⵉⴱ',
                                              textAlign: TextAlign.center,
                                              style: tifinaghStyle.copyWith(
                                                  fontSize: 12.5 * _fontScale)),
                                          Text(
                                              'ⵜⴰⵎⴰⵡⴰⵙⵜ ⵏ ⵓⵙⴳⵎⵉ ⴰⵏⴰⵎⵓⵔ\nⴷ ⵓⵙⵍⵎⴷ ⴰⵎⵏⵣⵓ ⴷ ⵜⵓⵏⵏⵓⵏⵜ',
                                              textAlign: TextAlign.center,
                                              style: tifinaghStyle),
                                          Text(_tifinaghAcademyCtrl.text,
                                              textAlign: TextAlign.center,
                                              style: tifinaghStyle),
                                          Text(_tifinaghDirectorateCtrl.text,
                                              textAlign: TextAlign.center,
                                              style: tifinaghStyle),
                                          if (_showSchoolName &&
                                              _tifinaghSchoolCtrl.text
                                                  .trim()
                                                  .isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              _tifinaghSchoolCtrl.text.trim(),
                                              textAlign: TextAlign.center,
                                              style: tifinaghStyle.copyWith(
                                                color: const Color(0xFF1E3A8A),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );

                    final controlsWidget = Container(
                      padding: const EdgeInsets.all(12),
                      child: ListView(
                        children: [
                          // 1. البحث الذكي والتعبئة التلقائية الشاملة باسم المؤسسة
                          const Text(
                            '🔍 ابحث أو اكتب اسم المؤسسة (تعبئة تلقائية شاملة):',
                            style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _schoolNameCtrl,
                                  onChanged: _onSchoolNameTyped,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12),
                                  decoration: InputDecoration(
                                    hintText:
                                        'اكتب أول حرف: ثانوية، إعدادية، ابتدائية...',
                                    hintStyle: const TextStyle(
                                        color: Colors.white38, fontSize: 11),
                                    prefixIcon: const Icon(Icons.search,
                                        color: Color(0xFF38BDF8), size: 18),
                                    suffixIcon: _schoolNameCtrl.text.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(Icons.clear,
                                                color: Colors.white54,
                                                size: 16),
                                            onPressed: () {
                                              _schoolNameCtrl.clear();
                                              _tifinaghSchoolCtrl.clear();
                                              setState(() {
                                                _filteredSchools = [];
                                                _showSuggestions = false;
                                              });
                                            },
                                          )
                                        : null,
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFF111827),
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton.icon(
                                onPressed: _saveCurrentSchoolToDictionary,
                                icon: const Icon(Icons.add_circle_outline,
                                    size: 15, color: Colors.black),
                                label: const Text('+ حفظ المؤسسة',
                                    style: TextStyle(
                                        color: Colors.black,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF34D399),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 12),
                                ),
                              ),
                            ],
                          ),

                          // قائمة الاقتراحات الفورية المنسدلة
                          if (_showSuggestions && _filteredSchools.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              constraints: const BoxConstraints(maxHeight: 150),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFF38BDF8), width: 1),
                              ),
                              child: ListView.separated(
                                shrinkWrap: true,
                                itemCount: _filteredSchools.length,
                                separatorBuilder: (_, __) => const Divider(
                                    color: Color(0xFF1E293B), height: 1),
                                itemBuilder: (_, idx) {
                                  final item = _filteredSchools[idx];
                                  return ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    leading: const Icon(Icons.school,
                                        color: Color(0xFFFDE047), size: 16),
                                    title: Text(
                                      item['name'] ?? '',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    subtitle: Text(
                                      '${item['directorate']} • ${item['academy']}',
                                      style: const TextStyle(
                                          color: Color(0xFF93C5FD),
                                          fontSize: 10),
                                    ),
                                    onTap: () => _selectSchoolSuggestion(item),
                                  );
                                },
                              ),
                            ),

                          const SizedBox(height: 6),
                          // حقل ترجمة المؤسسة بحرف تيفيناغ (قابل للتعديل المباشر)
                          TextField(
                            controller: _tifinaghSchoolCtrl,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(
                                color: Color(0xFF38BDF8), fontSize: 11.5),
                            decoration: const InputDecoration(
                              labelText:
                                  'ترجمة المؤسسة بحرف تيفيناغ الرسمي (العمود الأيسر)',
                              labelStyle: TextStyle(
                                  color: Color(0xFF93C5FD), fontSize: 10.5),
                              isDense: true,
                              filled: true,
                              fillColor: Color(0xFF111827),
                              border: OutlineInputBorder(),
                            ),
                          ),

                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                                'إظهار اسم المؤسسة في الترويسة (يمين ويسار)',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 11.5)),
                            value: _showSchoolName,
                            onChanged: (v) =>
                                setState(() => _showSchoolName = v ?? true),
                          ),

                          // 2. الأكاديمية والمديرية
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedAcademy,
                                  isExpanded: true,
                                  dropdownColor: const Color(0xFF111827),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11.5),
                                  decoration: const InputDecoration(
                                    labelText: 'الأكاديمية الجهوية',
                                    labelStyle: TextStyle(
                                        color: Color(0xFF93C5FD),
                                        fontSize: 10.5),
                                    isDense: true,
                                    filled: true,
                                    fillColor: Color(0xFF111827),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _moroccoEducationDb.keys
                                      .map((ac) => DropdownMenuItem(
                                          value: ac,
                                          child: Text(ac,
                                              overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      _applyRegionSelection(val, '');
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedDirectorate,
                                  isExpanded: true,
                                  dropdownColor: const Color(0xFF111827),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11.5),
                                  decoration: const InputDecoration(
                                    labelText: 'المديرية الإقليمية',
                                    labelStyle: TextStyle(
                                        color: Color(0xFF93C5FD),
                                        fontSize: 10.5),
                                    isDense: true,
                                    filled: true,
                                    fillColor: Color(0xFF111827),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: currentDirectorates.keys
                                      .map((dir) => DropdownMenuItem(
                                          value: dir,
                                          child: Text(dir,
                                              overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      _applyRegionSelection(
                                          _selectedAcademy, val);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // 3. اختيار الخط + إضافة خط خارجي
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedFont,
                                  isExpanded: true,
                                  dropdownColor: const Color(0xFF111827),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11.5),
                                  decoration: const InputDecoration(
                                    labelText: 'الخط الوزاري',
                                    labelStyle: TextStyle(
                                        color: Color(0xFF38BDF8),
                                        fontSize: 10.5),
                                    isDense: true,
                                    filled: true,
                                    fillColor: Color(0xFF111827),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _availableFonts
                                      .map((f) => DropdownMenuItem(
                                          value: f, child: Text(f)))
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _selectedFont = val);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton.icon(
                                onPressed: _pickCustomFont,
                                icon: const Icon(Icons.font_download,
                                    size: 14, color: Colors.white),
                                label: const Text('إضافة خط...',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF374151),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),

                          // 4. أشرطة العرض وحجم الخط
                          Row(
                            children: [
                              const Text('العرض:',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 11)),
                              Expanded(
                                child: Slider(
                                  value: _horizontalWidthFactor,
                                  min: 0.75,
                                  max: 1.15,
                                  onChanged: (v) => setState(
                                      () => _horizontalWidthFactor = v),
                                ),
                              ),
                              Text('${(_horizontalWidthFactor * 100).round()}%',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11)),
                            ],
                          ),
                          Row(
                            children: [
                              const Text('حجم الخط:',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 11)),
                              Expanded(
                                child: Slider(
                                  value: _fontScale,
                                  min: 0.75,
                                  max: 1.40,
                                  onChanged: (v) =>
                                      setState(() => _fontScale = v),
                                ),
                              ),
                              Text('${(_fontScale * 100).round()}%',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11)),
                            ],
                          ),

                          // 5. تعديل باقي الأسطر يدوياً عند الحاجة
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text(
                                '✏️ تعديل أسطر الوزارة والأكاديمية يدوياً',
                                style: TextStyle(
                                    color: Color(0xFFFDE047), fontSize: 11.5)),
                            children: [
                              TextField(
                                controller: _ministryLine1Ctrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'سطر الوزارة 1', isDense: true),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _ministryLine2Ctrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'سطر الوزارة 2', isDense: true),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _academyLineCtrl,
                                maxLines: 2,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'نص الأكاديمية', isDense: true),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _directorateLineCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'نص المديرية', isDense: true),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _tifinaghAcademyCtrl,
                                maxLines: 2,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'تيفيناغ الأكاديمية',
                                    isDense: true),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _tifinaghDirectorateCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
                                decoration: const InputDecoration(
                                    labelText: 'تيفيناغ المديرية',
                                    isDense: true),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );

                    if (isWide) {
                      final double maxPanelWidth =
                          (constraints.maxWidth * 0.56).clamp(340.0, 620.0);
                      final double currentPanelWidth =
                          _controlsPanelWidth.clamp(330.0, maxPanelWidth);

                      return Row(
                        children: [
                          SizedBox(
                            width: currentPanelWidth,
                            child: controlsWidget,
                          ),
                          // مقبض السحب لتوسيع لوحة الإعدادات لعرض النصوص الطويلة كاملة
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onHorizontalDragUpdate: (details) {
                                setState(() {
                                  // في واجهة RTL السحب نحو اليسار (delta.dx < 0) يوسع اللوحة اليمنى
                                  _controlsPanelWidth =
                                      (_controlsPanelWidth - details.delta.dx)
                                          .clamp(330.0, maxPanelWidth);
                                });
                              },
                              child: Container(
                                width: 10,
                                color: const Color(0xFF111827),
                                child: const Center(
                                  child: Icon(Icons.drag_indicator,
                                      size: 14, color: Color(0xFF38BDF8)),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: previewWidget),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        SizedBox(height: 210, child: previewWidget),
                        Expanded(child: controlsWidget),
                      ],
                    );
                  },
                ),
              ),

              // 3. الشريط السفلي للتصدير عالي الدقة 600 DPI والنسخ المباشر والاعتماد
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF111827),
                  borderRadius:
                      BorderRadius.vertical(bottom: Radius.circular(14)),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: _transparentBg,
                          onChanged: (v) =>
                              setState(() => _transparentBg = v ?? true),
                        ),
                        const Text('PNG بخلفية شفافة (600 DPI)',
                            style:
                                TextStyle(color: Colors.white, fontSize: 11.5)),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _copyHeaderToClipboard,
                          icon: const Icon(Icons.copy,
                              size: 15, color: Colors.black),
                          label: const Text('نسخ للحافظة',
                              style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFDE047)),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _exportFile(false),
                          icon: const Icon(Icons.image,
                              size: 15, color: Colors.white),
                          label: const Text('JPG (600 DPI)',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 11.5)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4B5563)),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _exportFile(true),
                          icon: const Icon(Icons.download,
                              size: 15, color: Colors.white),
                          label: const Text('PNG (600 DPI)',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 11.5)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB)),
                        ),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final bytes = await _captureHeaderBytes();
                            if (bytes != null && context.mounted) {
                              final regionSummary =
                                  'الأكاديمية الجهوية للتربية والتكوين لجهة $_selectedAcademy — المديرية الإقليمية بـ$_selectedDirectorate';
                              widget.onSchoolApplied?.call(
                                _schoolNameCtrl.text.trim(),
                                regionSummary,
                              );
                              Navigator.pop(context, bytes);
                            }
                          },
                          icon: const Icon(Icons.cloud_upload,
                              size: 16, color: Colors.white),
                          label: const Text('اعتماد في التطبيق ☁️',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF15803D)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
class ArjanStudentRobotMascot extends StatefulWidget {
  final VoidCallback onTap;
  const ArjanStudentRobotMascot({super.key, required this.onTap});

  @override
  State<ArjanStudentRobotMascot> createState() =>
      _ArjanStudentRobotMascotState();
}

class _ArjanStudentRobotMascotState extends State<ArjanStudentRobotMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool light = AppThemeHelper.isLight(context);
    return GestureDetector(
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedScale(
          scale: _hovered ? 1.09 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) {
              final t = _ctrl.value;
              final floatOffset = math.sin(t * math.pi * 2) * 3.8;
              final bubbleOffset = math.sin(t * math.pi * 2 - 0.5) * 2.0;
              final bool isBlinking = t > 0.86 && t < 0.92;
              final double pulse = (math.sin(t * math.pi * 4) + 1) * 0.5;
              final double ringAngle = t * math.pi * 2;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // فقاعة عصرية بتدرج زجاجي أنيق
                  Transform.translate(
                    offset: Offset(0, bubbleOffset),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 4),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: light
                              ? const [Color(0xFF0F172A), Color(0xFF1E3A8A)]
                              : const [Color(0xFF0EA5E9), Color(0xFF06B6D4)],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 0.9,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (light
                                    ? const Color(0xFF1E40AF)
                                    : const Color(0xFF06B6D4))
                                .withValues(alpha: 0.35 + pulse * 0.15),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome,
                              color: Color(0xFFFDE047), size: 11.5),
                          SizedBox(width: 4),
                          Text(
                            'المساعد الذكي',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  // مجسم الروبوت العصري بتظليل ثلاثي الأبعاد وهالة ضوئية ناعمة
                  Transform.translate(
                    offset: Offset(0, floatOffset),
                    child: SizedBox(
                      width: 82,
                      height: 86,
                      child: CustomPaint(
                        painter: _StudentRobotPainter(
                          isBlinking: isBlinking,
                          pulse: pulse,
                          ringAngle: ringAngle,
                          isLight: light,
                          isHovered: _hovered,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StudentRobotPainter extends CustomPainter {
  final bool isBlinking;
  final double pulse;
  final double ringAngle;
  final bool isLight;
  final bool isHovered;

  const _StudentRobotPainter({
    required this.isBlinking,
    required this.pulse,
    required this.ringAngle,
    required this.isLight,
    required this.isHovered,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.44);

    // 1. هالة ضوئية محيطية ناعمة (Ambient Glow)
    final glowRadius = w * (isHovered ? 0.52 : 0.46);
    canvas.drawCircle(
      center,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF06B6D4).withValues(alpha: 0.22 + pulse * 0.14),
            const Color(0xFF3B82F6).withValues(alpha: 0.08),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius)),
    );

    // 2. ظل ناعم عائم أسفل الروبوت
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.92),
        width: w * (0.44 - pulse * 0.05),
        height: h * 0.065,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: isLight ? 0.18 : 0.40)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // 3. حلقة هولوغرامية دوّارة مائلة خلف الرأس والجسم
    canvas.save();
    canvas.translate(w * 0.5, h * 0.58);
    canvas.rotate(-0.18);
    final orbitRect =
        Rect.fromCenter(center: Offset.zero, width: w * 0.86, height: h * 0.20);
    canvas.drawOval(
      orbitRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.45),
    );
    // نقطة مضيئة تدور حول الحلقة
    final dotX = math.cos(ringAngle) * (w * 0.43);
    final dotY = math.sin(ringAngle) * (h * 0.10);
    canvas.drawCircle(
      Offset(dotX, dotY),
      3.4,
      Paint()
        ..color = const Color(0xFF67E8F9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawCircle(Offset(dotX, dotY), 1.9, Paint()..color = Colors.white);
    canvas.restore();

    // 4. سماعات جانبية معدنية أنيقة بتدرج أزرق/سماوي
    final earPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF0284C7), Color(0xFF0F172A)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(w * 0.14, h * 0.24, w * 0.72, h * 0.18));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.135, h * 0.26, w * 0.085, h * 0.145),
        const Radius.circular(6),
      ),
      earPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.78, h * 0.26, w * 0.085, h * 0.145),
        const Radius.circular(6),
      ),
      earPaint,
    );
    // خط إضاءة صغير على السماعات
    final earLed = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.65 + pulse * 0.35)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        Offset(w * 0.165, h * 0.30), Offset(w * 0.165, h * 0.365), earLed);
    canvas.drawLine(
        Offset(w * 0.835, h * 0.30), Offset(w * 0.835, h * 0.365), earLed);

    // 5. الجسد الأملس الانسيابي (Ceramic Metallic Gradient)
    final bodyPath = Path()
      ..moveTo(w * 0.30, h * 0.56)
      ..quadraticBezierTo(w * 0.50, h * 0.52, w * 0.70, h * 0.56)
      ..quadraticBezierTo(w * 0.75, h * 0.77, w * 0.50, h * 0.82)
      ..quadraticBezierTo(w * 0.25, h * 0.77, w * 0.30, h * 0.56)
      ..close();
    final bodyRect = Rect.fromLTWH(w * 0.24, h * 0.52, w * 0.52, h * 0.32);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFE0F2FE), Color(0xFFBAE6FD)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bodyRect),
    );
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF0284C7).withValues(alpha: 0.45),
    );

    // قلب الطاقة الذكي (AI Core) في وسط الصدر
    final coreCenter = Offset(w * 0.50, h * 0.67);
    canvas.drawCircle(
      coreCenter,
      8.5,
      Paint()
        ..color = const Color(0xFF0EA5E9).withValues(alpha: 0.28 + pulse * 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      coreCenter,
      5.8,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFF38BDF8), Color(0xFF0284C7)],
        ).createShader(Rect.fromCircle(center: coreCenter, radius: 5.8)),
    );

    // ذراعان عائمتان أنيقتان (Floating Capsule Arms)
    final armPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFF8FAFC), Color(0xFFCBD5E1)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(w * 0.14, h * 0.55, w * 0.72, h * 0.20));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.16, h * 0.58, w * 0.085, h * 0.16),
        const Radius.circular(8),
      ),
      armPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.755, h * 0.58, w * 0.085, h * 0.16),
        const Radius.circular(8),
      ),
      armPaint,
    );

    // 6. الهوائي المضيء فوق الرأس
    canvas.drawLine(
      Offset(w * 0.50, h * 0.14),
      Offset(w * 0.50, h * 0.065),
      Paint()
        ..color = const Color(0xFF0284C7)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.055),
      5.8,
      Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.35 + pulse * 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.055),
      3.5,
      Paint()..color = const Color(0xFF67E8F9),
    );
    canvas.drawCircle(
      Offset(w * 0.492, h * 0.048),
      1.3,
      Paint()..color = Colors.white,
    );

    // 7. الرأس البيضاوي الانسيابي الفاخر (Ceramic White-Ice 3D Shell)
    final headRect = Rect.fromLTWH(w * 0.20, h * 0.14, w * 0.60, h * 0.38);
    final headRRect = RRect.fromRectAndRadius(
      headRect,
      const Radius.circular(20),
    );
    canvas.drawRRect(
      headRRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFEFF6FF), Color(0xFFBFDBFE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(headRect),
    );
    canvas.drawRRect(
      headRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFF0284C7).withValues(alpha: 0.50),
    );

    // لمعة علوية للرأس (Specular Rim Highlight)
    canvas.drawArc(
      Rect.fromLTWH(w * 0.26, h * 0.165, w * 0.36, h * 0.10),
      math.pi * 1.12,
      math.pi * 0.65,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    // 8. شاشة الوجه الزجاجية الداكنة (Obsidian OLED Visor)
    final visorRect = Rect.fromLTWH(w * 0.26, h * 0.22, w * 0.48, h * 0.235);
    final visorRRect = RRect.fromRectAndRadius(
      visorRect,
      const Radius.circular(13),
    );
    canvas.drawRRect(
      visorRRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF020617), Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(visorRect),
    );
    canvas.drawRRect(
      visorRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.45),
    );

    // 9. العينان الرقميتان المضيئتان (LED Eyes with Soft Glow & Blink)
    final leftEyeCenter = Offset(w * 0.40, h * 0.325);
    final rightEyeCenter = Offset(w * 0.60, h * 0.325);
    if (isBlinking) {
      final blinkPaint = Paint()
        ..color = const Color(0xFF38BDF8)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(leftEyeCenter.dx - 4.8, leftEyeCenter.dy),
        Offset(leftEyeCenter.dx + 4.8, leftEyeCenter.dy),
        blinkPaint,
      );
      canvas.drawLine(
        Offset(rightEyeCenter.dx - 4.8, rightEyeCenter.dy),
        Offset(rightEyeCenter.dx + 4.8, rightEyeCenter.dy),
        blinkPaint,
      );
    } else {
      for (final eye in [leftEyeCenter, rightEyeCenter]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: eye, width: 10.2, height: 11.4),
            const Radius.circular(5),
          ),
          Paint()
            ..color = const Color(0xFF38BDF8).withValues(alpha: 0.40)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: eye, width: 8.6, height: 9.8),
            const Radius.circular(4.3),
          ),
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFFA5F3FC), Color(0xFF0EA5E9)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ).createShader(
              Rect.fromCenter(center: eye, width: 8.6, height: 9.8),
            ),
        );
        // بريق داخلي أبيض ناعم
        canvas.drawCircle(
          Offset(eye.dx - 1.5, eye.dy - 2.0),
          1.7,
          Paint()..color = Colors.white,
        );
      }
    }

    // ابتسامة رقمية أنيقة متوهجة باللون الزمردي
    final smilePath = Path()
      ..moveTo(w * 0.435, h * 0.398)
      ..quadraticBezierTo(w * 0.50, h * 0.430, w * 0.565, h * 0.398);
    canvas.drawPath(
      smilePath,
      Paint()
        ..color = const Color(0xFF34D399)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // انعكاس زجاجي قطري خفيف على الشاشة
    canvas.drawLine(
      Offset(w * 0.31, h * 0.245),
      Offset(w * 0.38, h * 0.295),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _StudentRobotPainter oldDelegate) =>
      oldDelegate.isBlinking != isBlinking ||
      oldDelegate.pulse != pulse ||
      oldDelegate.ringAngle != ringAngle ||
      oldDelegate.isLight != isLight ||
      oldDelegate.isHovered != isHovered;
}