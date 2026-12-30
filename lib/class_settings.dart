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

  @override
  void initState() {
    super.initState();
    _loadSettingsData().then((_) {
      _listenToDeviceActivationStatus();
    });
  }

  @override
  void dispose() {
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
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('📋 طلبات الأجهزة المعلقة',
              style: TextStyle(color: Colors.white, fontSize: 16)),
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
                  return const Center(
                      child: Text('لا توجد طلبات معلقة حالياً',
                          style: TextStyle(color: Colors.white54)));
                }

                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    var device = docs[index].data() as Map<String, dynamic>;
                    String devId = docs[index].id;

                    return ListTile(
                      title: Text(device['admin_name'] ?? 'بدون اسم',
                          style: const TextStyle(color: Colors.white)),
                      subtitle: Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SmartPhoneText(
                            phone: (device['admin_phone'] ?? '').toString(),
                            copyLabel: 'هاتف العضو',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                          Text('| $devId',
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 11)),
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
    String taskDisplay =
        (role == 'إداري' || subject == 'إدارة' || subject.isEmpty)
            ? 'إداري'
            : subject;

    return ListTile(
      leading: const Icon(Icons.person, color: Color(0xFF38BDF8)),
      title: Text(name,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold)),
      subtitle: Text(
        taskDisplay, // 🟢 تظهر "إداري" أو "PC" مباشرة بدون إلحاق كلمة (المهمة)
        style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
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
      } else if (Platform.isWindows) {
        WindowsDeviceInfo winInfo = await deviceInfo.windowsInfo;
        _currentDeviceId = winInfo.deviceId.toUpperCase();
      }
    } catch (_) {}

    try {
      final savedAdminName =
          (prefs.getString('admin_name') ?? '').trim().toLowerCase();
      final schoolRef =
          FirebaseFirestore.instance.collection('schools').doc(_schoolCode);
      final schoolSnap = await schoolRef.get();
      final schoolData = schoolSnap.data() ?? {};
      final creatorDeviceId = (schoolData['creator_device_id'] ??
              schoolData['master_device_id'] ??
              '')
          .toString()
          .trim()
          .toUpperCase();
      final creatorName =
          (schoolData['creator_name'] ?? '').toString().trim().toLowerCase();

      var devicesSnapshot = await schoolRef
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();

      bool isMaster = false;
      if (creatorDeviceId.isNotEmpty &&
          creatorDeviceId == _currentDeviceId.toUpperCase()) {
        isMaster = true;
      } else if (creatorName.isNotEmpty &&
          savedAdminName.isNotEmpty &&
          creatorName == savedAdminName) {
        isMaster = true;
      } else if (devicesSnapshot.docs.isNotEmpty) {
        final firstDoc = devicesSnapshot.docs.first;
        final firstData = firstDoc.data();
        final firstName =
            (firstData['admin_name'] ?? '').toString().trim().toLowerCase();
        if (firstDoc.id.toUpperCase() == _currentDeviceId.toUpperCase() ||
            (firstName.isNotEmpty &&
                savedAdminName.isNotEmpty &&
                firstName == savedAdminName)) {
          isMaster = true;
        }
      }

      if (mounted) {
        setState(() => _isMasterDevice = isMaster);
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
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('🔔 دعوة انضمام للمؤسسة',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
            content: Text(
                'لقد قام المشرف على مؤسسة $_schoolName بدعوتك للانضمام كمشارك في إدارة المؤسسة. هل توافق على الانضمام؟',
                style: const TextStyle(color: Colors.white, fontSize: 13)),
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
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('✅ تمت الموافقة على الانضمام بنجاح')));
                  }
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
                  if (!context.mounted) return;
                  Navigator.of(context).pop();

                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('is_app_activated', false);

// 👈 التغيير هنا: كنستعملو context.mounted عوض mounted بوحدها
                  if (context.mounted) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                          builder: (context) => const DashboardPage()),
                    );
                  }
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
                backgroundColor: const Color(0xFF1F2937),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('👥 الأعضاء المشتركين في المؤسسة',
                        style: TextStyle(
                            color: Color(0xFFFDE047),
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
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText:
                                '🔍 ابحث بالاسم أو رقم الهاتف لدعوة عضو...',
                            hintStyle: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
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
                              return const Center(
                                  child: CircularProgressIndicator(
                                      color: Color(0xFF38BDF8)));
                            }
                            var docs = snapshot.data!.docs;

                            if (_isMasterDevice &&
                                searchMemberController.text.trim().isNotEmpty) {
                              String query = searchMemberController.text
                                  .trim()
                                  .toLowerCase();
                              docs = docs.where((doc) {
                                var data = doc.data() as Map<String, dynamic>;
                                String name = (data['admin_name'] ?? '')
                                    .toString()
                                    .toLowerCase();
                                String phone = (data['admin_phone'] ?? '')
                                    .toString()
                                    .toLowerCase();
                                return name.contains(query) ||
                                    phone.contains(query);
                              }).toList();
                            }

                            if (docs.isEmpty) {
                              return Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Text(
                                        'لا يوجد أعضاء مسجلين أو مطابقين للبحث.',
                                        style: TextStyle(
                                            color: Colors.grey, fontSize: 12)),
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
                                                fontWeight: FontWeight.bold)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF25D366),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            }
                            return ListView.builder(
                              itemCount: docs.length,
                              itemBuilder: (context, index) {
                                var dData =
                                    docs[index].data() as Map<String, dynamic>;
                                String devId = docs[index].id;
                                String adminName =
                                    dData['admin_name'] ?? 'مسؤول المؤسسة';
                                String adminPhone =
                                    dData['admin_phone'] ?? 'غير متوفر';
                                String deviceStatus =
                                    dData['status'] ?? 'approved';
                                bool isMaster = index == 0;

                                return Card(
                                  color: const Color(0xFF374151),
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Row(
                                      children: [
                                        Icon(
                                            isMaster
                                                ? Icons.star
                                                : Icons.person,
                                            color: isMaster
                                                ? const Color(0xFFFDE047)
                                                : const Color(0xFF38BDF8),
                                            size: 22),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '$adminName ${isMaster ? '(المشرف الرئيسي)' : '(عضو مشترك)'}',
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                              const SizedBox(height: 2),
                                              Row(
                                                children: [
                                                  const Text('الهاتف: ',
                                                      style: TextStyle(
                                                          color:
                                                              Color(0xFF93C5FD),
                                                          fontSize: 11)),
                                                  Flexible(
                                                    child: SmartPhoneText(
                                                      phone: adminPhone,
                                                      copyLabel:
                                                          'هاتف $adminName',
                                                      style: const TextStyle(
                                                          color:
                                                              Color(0xFF93C5FD),
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        // أزرار التحكم وحذف العضو للمشرف الرئيسي
                                        if (_isMasterDevice && !isMaster) ...[
                                          if (deviceStatus == 'pending_invite')
                                            const Text('⏳ بانتظار الرد',
                                                style: TextStyle(
                                                    color: Colors.orange,
                                                    fontSize: 10))
                                          else if (deviceStatus != 'approved')
                                            ElevatedButton(
                                              onPressed: () async {
                                                await FirebaseFirestore.instance
                                                    .collection('schools')
                                                    .doc(_schoolCode)
                                                    .collection('devices')
                                                    .doc(devId)
                                                    .update({
                                                  'status': 'pending_invite'
                                                });
                                                setStateDialog(() {});
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(const SnackBar(
                                                          content: Text(
                                                              '📤 تم إرسال طلب الانضمام لعضو المؤسسة بنجاح')));
                                                }
                                              },
                                              style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFF2563EB),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2)),
                                              child: const Text('طلب الانضمام',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10)),
                                            ),
                                          const SizedBox(width: 4),
                                          // 🗑️ زر حذف العضو المشترك
                                          IconButton(
                                            onPressed: () =>
                                                _confirmDeleteMemberDialog(
                                                    context, devId, adminName),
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
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('⚠️ تأكيد حذف عضو مشترك',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Text(
                'هل أنت متأكد من إلغاء تفعيل وحذف العضو ($memberName) من المؤسسة؟',
                style: const TextStyle(color: Colors.white, fontSize: 12)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey)),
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
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('📱 طلبات الأجهزة الجديدة (قيد الانتظار)',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 16)),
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
                    return const Center(
                        child: Text('لا توجد أي طلبات أجهزة معلقة حالياً.',
                            style:
                                TextStyle(color: Colors.grey, fontSize: 13)));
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
                              Text('الاسم: $adminName',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Text('رقم الهاتف: ',
                                      style: TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 11)),
                                  Flexible(
                                    child: SmartPhoneText(
                                      phone: adminPhone,
                                      copyLabel: 'هاتف $adminName',
                                      style: const TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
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
                                        if (context.mounted)
                                          Navigator.pop(context);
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
                                          padding: const EdgeInsets.symmetric(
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
                                        await FirebaseFirestore.instance
                                            .collection('schools')
                                            .doc(_schoolCode)
                                            .collection('devices')
                                            .doc(devId)
                                            .delete();
                                        if (context.mounted)
                                          Navigator.pop(context);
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
                                          padding: const EdgeInsets.symmetric(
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
            title: const Text('📥 دعوة عضو جديد عبر الواتساب',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'أدخل رقم هاتف العضو لإرسال دعوة الانضمام وكود المؤسسة مباشرة عبر الواتساب:',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: 'مثال: 06XXXXXXXX',
                    hintStyle:
                        const TextStyle(color: Colors.grey, fontSize: 11),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6)),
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
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey)),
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

  static const String _assistantSystemContext = '''
أنت "مساعد أرجان الذكي" المدمج داخل تطبيق التدبير الإداري (Arjan Admin ERP - v${GitHubInAppUpdater.currentVersion}) الخاص بالإدارة التربوية بالمغرب.أجب دائماً باللغة العربية الواضحة (أو الدارجة المهنية المبسطة إذا سُئلت بها) وبخطوات عملية مختصرة.

فيما يلي السياق الكامل لبنية التطبيق ووظيفة كل بوابة وصيغ الملفات:
1. لوحة التحكم الرئيسية تضم 8 بوابات:
- مركز الاستيراد والبيانات
- إدارة التلاميذ والأولياء
- بوابة الأساتذة
- استعمال الزمن
- بوابة الغياب
- مولّد الوثائق
- الإحصاءات المتكاملة
- الإعدادات

2. صيغ ملفات Excel / CSV وطريقة الاستيراد والدمج:
- ملف الأولياء: ملف CSV UTF-8 (فاصلة أو فاصلة منقوطة) مستخرج عبر دمج أوراق Tuteur من ملفات مسار بواسطة Excel Power Query (يستخرج العمود H لرقم البطاقة الوطنية CIN، واسم وهواتف الوصي والأب والأم، والمهنة والعنوان). يضم أيضاً زر "تعديل سريع لأرقام التلميذ" و"إصلاح الأرقام الخاطئة".
- ملف التلاميذ: ملف Excel الرسمي من مسار (.xlsx) عبر 3 خيارات:
  1) ملف التلاميذ الأساسي (ListEleve_*.xlsx).
  2) التلاميذ الوافدين (ListEleveRecus) - يرتبط بمجلد حركية التلاميذ.
  3) التلاميذ المغادرين (ListElevePartant) - يرتبط بمجلد حركية التلاميذ.
- القن السري: القن السري للتلاميذ بصيغة CSV، والقن السري للأولياء بصيغة Excel (.xlsx).
- ملف الأطر: تصدير قالب جاهز (liste_cadres.xlsx) فيه لائحة الأساتذة المستخرجة من استعمال الزمن + أطر الإدارة (العمود F المهمة و G الهاتف)، ثم تعبئة الهواتف واستيراده.
- استعمال الزمن: ملف CSV المُصدّر من برنامج FET (الأعمدة: Subject, Teachers, Students Sets, Day, Hour, Room).
- فروض المراقبة المستمرة: ملفات CSV حسب المستوى والمسلك (تحتفظ بالفرض 1 والفرض 2 معاً)، أو نماذج أوراق التنقيط (.xlsx) حسب شعبة الآداب وشعبة العلوم لاستخلاص وجود الأنشطة المندمجة وعدد الفروض تلقائياً.
- أجندة الفروض والامتحانات والعطل: تحميل نموذج الإكسل الموحد الجاهز بـ 3 أوراق (جدولة_الفروض، الامتحانات_والمحطات، لائحة_العطل من المقرر 077-26) أو استيراد الجدول الأفقي للناظر مباشرة.
- الغياب الشهري التراكمي: ملفات مسار (.xlsx أو .csv)؛ يقوم التطبيق بدمج الأشهر تراكمياً دون تكرار مع إمكانية حذف أي شهر.
- المواظبة والسلوك: تصدير واستيراد قالب Excel لحساب النقطة على 20 تلقائياً مع حفظ سجل زمني (Timestamp + history_log) لكل تعديل.
- ملاحظة مهمة: ملفات Excel القديمة بصيغة (.xls 97-2003) يجب فتحها في Excel وحفظها بصيغة (.xlsx) قبل الاستيراد.

3. وظائف البوابات والأزرار:
- بوابة إدارة التلاميذ والأولياء: البحث بالاسم/القسم/مسار/الهاتف، التحديد المتعدد، إرسال إشعارات SMS/واتساب فردية أو تتابعية، الغياب اليومي، إشعار النقط، لائحة "معلقة بمسار" لتحديث الأرقام، البطاقة التربوية الشاملة (PDF + زيارات الولي + ملاحظات الأساتذة + تتبع حالة كل إشعار: تم الرد/الحضور/الحل)، والأرشيف واستيراد رسائل SMS وواتساب القديمة.
- بوابة الأساتذة: تتبع مسك النقط (الكل / الفرض 1 / الفرض 2 + تذكير جماعي)، الموجهون للإدارة، الحالة الصحية، تواصل الأولياء والأساتذة، الحالات الانضباطية، رخص الأساتذة، وبطاقة الأستاذ.
- زر ARJAN في الشريط السفلي لكل بوابة: يفتح دليل أرقام الإدارة التربوية ورقم المطور (0706438755) مع أزرار الاتصال والواتساب والـ SMS والنسخ والرسالة الجماعية.
- زر «مجلد الوثائق»: يفتح مباشرة مجلد حفظ وثائق التطبيق (Downloads/التدبير الإداري على Windows، أو قائمة الملفات المحفوظة على الهاتف).
- بوابة الغياب: الإدخال السريع المتتالي برقم الترتيب أو الاسم ثم زر ESPACE، أرشفة وإرسال SMS جماعي، سكان الورقة الأسبوعية بالذكاء الاصطناعي (دمج غير إتلافي)، والتعبئة الآمنة في مسار على Windows عبر Microsoft Edge (تشغيل Edge بالمنفذ `--remote-debugging-port=9222` عبر massar_cdp_sync.py).
- مولّد الوثائق: التقرير الذكي بالدارجة أو التسجيل الصوتي (AI)، اللوائح، التقارير السلوكية والجماعية، دفتر/ورقة التنقيط، مسك النقط بالكاميرا/الصوت، محضر الدعم والتعويض، حركية التلاميذ، التطبيب، الإشعارات والالتزامات، قصاصات القن السري، وأوراق الغياب الأسبوعية.
- الإعدادات: صانع ترويسة الوزارة 600 DPI، رفع الشعارات، إدارة الأعضاء وطلبات الأجهزة، الرقم السري للمسح، التجهيز التلقائي في الخلفية عند التشغيل، الوضع الليلي/الفاتح، والمساعد الذكي.
''';

  String _offlineAssistantFallback(String question) {
    final q = question.toLowerCase();
    if (q.contains('اولياء') ||
        q.contains('أولياء') ||
        q.contains('power query') ||
        q.contains('دمج') ||
        q.contains('csv')) {
      return '📌 طريقة تجهيز ودمج ملف الأولياء:\n'
          '1. ضع جميع ملفات الأقسام في مجلد واحد.\n'
          '2. في Excel: Données ← Obtenir des données ← À partir d\'un fichier ← Dossier ثم اختر ورقة Tuteur واضغط Combiner et charger.\n'
          '3. احفظ الملف بصيغة: CSV UTF-8 (*.csv) لضمان دعم العربية.\n'
          '4. في التطبيق افتح «مركز الاستيراد» ← الزر الأصفر «ملف الأولياء» ← «استيراد ملف جديد».';
    }
    if (q.contains('edge') ||
        q.contains('مسار') ||
        q.contains('تعبئة') ||
        q.contains('9222')) {
      return '🚀 التعبئة التلقائية في مسار (Edge على Windows):\n'
          '1. افتح Edge عبر الاختصار المزود بالخيار: --remote-debugging-port=9222\n'
          '2. سجّل الدخول لمسار وافتح جدول الغياب اليومي للقسم والتاريخ.\n'
          '3. في «بوابة الغياب» سجّل المتغيبين بسرعة بزر ESPACE ثم اضغط زر 🚀 «تعبئة في مسار (Edge)».\n'
          '4. سيعلّم السكربت الساعات ويلوّن الصفوف بالأخضر لتراجعها وتضغط حفظ بيدك.';
    }
    if (q.contains('تلاميذ') ||
        q.contains('وافد') ||
        q.contains('مغادر') ||
        q.contains('حركية')) {
      return '🎓 ملفات التلاميذ وحركيتهم:\n'
          '• ملف التلاميذ الأساسي: ملف مسار ListEleve_*.xlsx.\n'
          '• عند الضغط على الزر الأخضر «ملف التلاميذ» تجد 3 أقسام: الأساسي، الوافدين (ListEleveRecus)، والمغادرين (ListElevePartant).\n'
          '• الوافدون والمغادرون يُربطون تلقائياً بمجلد «حركية التلاميذ» داخل مولد الوثائق لطباعة طلبات وإرساليات الملفات المدرسية.';
    }
    if (q.contains('استعمال الزمن') || q.contains('fet')) {
      return '📅 استيراد استعمال الزمن:\n'
          '• صدّر جدول الحصص بصيغة CSV من برنامج FET بحيث يحتوي على الأعمدة:\n'
          'Subject, Teachers, Students Sets, Day, Hour, Room\n'
          '• استورده من «مركز الاستيراد» ← «استعمال الزمن»، ليتم ربطه بجميع البوابات (بوابة الأساتذة، بوابة الغياب، القاعات، والوثائق).';
    }
    if (q.contains('شعار') || q.contains('ترويسة') || q.contains('لوغو')) {
      return '🏛️ إعداد الشعارات والترويسة:\n'
          'من بوابة الإعدادات يمكنك استخدام «صانع ترويسة الوزارة الاحترافي» لتوليد ترويسة رسمية 600 DPI بالعربية وتيفيناغ واعتمادها مباشرة، كما يمكنك رفع لوغو المؤسسة على اليسار.';
    }
    if (q.contains('xls') || q.contains('خطأ') || q.contains('قراءة')) {
      return '⚠️ حل مشكلة قراءة ملفات Excel القديمة (.xls):\n'
          'إذا صدّر مسار ملفاً بصيغة .xls القديمة، افتحه في Excel ثم اختر Enregistrer sous بصيغة Excel Workbook (.xlsx) ثم أعد استيراده داخل التطبيق.';
    }
    return '🤖 أنا مساعد أرجان الذكي!\n'
        'يمكنك سؤالي عن:\n'
        '• دمج ملفات الأولياء (CSV UTF-8 / Power Query)\n'
        '• استيراد التلاميذ والوافدين والمغادرين واستعمال الزمن (FET)\n'
        '• المسك السريع للغياب والتعبئة في Edge (المنفذ 9222)\n'
        '• صانع ترويسة الوزارة، مولد الوثائق، أو أي زر في التطبيق.';
  }

  Future<void> _showAiAssistantBotDialog(BuildContext context) async {
    final List<Map<String, String>> messages = [
      {
        'role': 'bot',
        'text':
            'مرحباً بك في مساعد أرجان الذكي 🤖!\nأنا مبرمج بمعرفة كاملة حول بنية التطبيق، صيغ ملفات مسار و Excel و FET، وطريقة عمل كل بوابة وزر.\nاسألني أي سؤال أو اختر أحد الأسئلة السريعة أدناه:',
      },
    ];
    final TextEditingController inputCtrl = TextEditingController();
    final ScrollController scrollCtrl = ScrollController();
    bool isThinking = false;
    String connectionLabel = 'جاري فحص الاتصال...';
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
        ? 'جاهز للاتصال بالذكاء السحابي 🟢'
        : 'بدون مفاتيح سحابية (الوضع المحلي الذكي 🟠)';
    connectionColor =
    hasConfiguredKeys ? const Color(0xFF34D399) : const Color(0xFFF59E0B);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          if (!didKickInitialCheck) {
            didKickInitialCheck = true;
            unawaited(checkOnlineConnection().then((online) {
              if (!dCtx.mounted) return;
              final ready = online && CloudAiService.statusNotifier.value.isReady;
              setDState(() {
                connectionLabel = ready
                    ? 'متصل بالذكاء السحابي 🟢'
                    : (!online
                    ? 'بدون اتصال بالسحابة (الوضع المحلي الذكي 🟠)'
                    : 'بانتظار إضافة مفاتيح AI في Firestore 🟠');
                connectionColor =
                ready ? const Color(0xFF34D399) : const Color(0xFFF59E0B);
              });
            }));
          }
          Future<void> sendQuestion(String rawQuestion) async {
            final q = rawQuestion.trim();
            if (q.isEmpty || isThinking) return;
            inputCtrl.clear();
            setDState(() {
              messages.add({'role': 'user', 'text': q});
              isThinking = true;
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (scrollCtrl.hasClients) {
                scrollCtrl.animateTo(
                  scrollCtrl.position.maxScrollExtent,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                );
              }
            });

            String answer = '';
            try {
              final bool online = await checkOnlineConnection();
              if (!online) {
                setDState(() {
                  connectionLabel = 'بدون اتصال بالإنترنت — وضع محلي 🟠';
                  connectionColor = const Color(0xFFF59E0B);
                });
                answer =
                    '${_offlineAssistantFallback(q)}\n\n(ℹ️ تعذر الاتصال بالسحابة حالياً، تم الرد من قاعدة المعرفة المحلية المدمجة).';
              } else {
                setDState(() {
                  connectionLabel = 'متصل بالذكاء السحابي 🟢';
                  connectionColor = const Color(0xFF34D399);
                });
                final recentHistory = messages
                    .skip(messages.length > 7 ? messages.length - 7 : 0)
                    .map((m) =>
                        '${m['role'] == 'user' ? 'المستخدم' : 'المساعد'}: ${m['text']}')
                    .join('\n');

                final fullPrompt = '''
$_assistantSystemContext

حالة المؤسسة الحالية في التطبيق:
- اسم المؤسسة: $_schoolName
- كود المؤسسة: $_schoolCode
- عدد التلاميذ المستوردين: ${globalStudentsData.length}
- عدد حصص استعمال الزمن: ${globalTimetableRows.length}
- عدد الأطر: ${globalProfsRows.length}

سجل المحادثة الأخيرة:
$recentHistory

أجب بدقة ووضوح عن آخر سؤال للمستخدم.
''';
                answer = await CloudAiService.generateText(fullPrompt,
                    temperature: 0.25);
              }
            } catch (e) {
              setDState(() {
                connectionLabel = 'تعذر الاتصال السحابي — وضع محلي 🟠';
                connectionColor = const Color(0xFFF59E0B);
              });
              answer =
                  '${_offlineAssistantFallback(q)}\n\n(⚠️ ملاحظة: تعذر إتمام الطلب السحابي: $e)';
            }

            if (dCtx.mounted) {
              setDState(() {
                messages.add({'role': 'bot', 'text': answer.trim()});
                isThinking = false;
              });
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
                          'مساعد أرجان الذكي (روبوت الدعم)',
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
                    tooltip: 'مسح المحادثة',
                    icon: Icon(Icons.delete_sweep,
                        color: AppThemeHelper.textSecondary(dCtx), size: 20),
                    onPressed: () {
                      setDState(() {
                        messages.removeRange(1, messages.length);
                      });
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
                          for (final qChip in [
                            'كيف أدمج ملفات الأولياء CSV؟',
                            'كيف أشغل التعبئة في Edge؟',
                            'صيغ ملفات مسار و FET المطلوبة؟',
                            'كيف أصمم ترويسة الوزارة؟',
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
                                    Text('جاري تحليل سؤالك...',
                                        style: TextStyle(
                                            color: Color(0xFF0EA5E9),
                                            fontSize: 11.5)),
                                  ],
                                ),
                              );
                            }
                            final m = messages[idx];
                            final isUser = m['role'] == 'user';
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
                                child: SelectableText(
                                  m['text'] ?? '',
                                  style: TextStyle(
                                    color: isUser
                                        ? Colors.white
                                        : AppThemeHelper.textPrimary(dCtx),
                                    fontSize: 12,
                                    height: 1.45,
                                  ),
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
        bottomNavigationBar: _AnimatedArjanMiniRobotBar(
          onTap: () => _showAiAssistantBotDialog(context),
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: AppThemeHelper.pageGradient(context),
          ),
          child: ListView(
            padding: const EdgeInsets.all(16.0),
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

              if (_isMasterDevice) ...[
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('devices')
                      .snapshots(),
                  builder: (context, snapshot) {
                    int activeCount = 0;
                    if (snapshot.hasData) {
                      activeCount = snapshot.data!.docs
                          .where((d) =>
                              (d.data() as Map<String, dynamic>)['status'] ==
                              'approved')
                          .length;
                    }
                    return Card(
                      color: AppThemeHelper.surface(context),
                      child: ListTile(
                        leading:
                            const Icon(Icons.people, color: Color(0xFF3B82F6)),
                        title: Text('الأعضاء المشتركين والأجهزة',
                            style: TextStyle(
                                color: AppThemeHelper.textPrimary(context),
                                fontWeight: FontWeight.bold)),
                        subtitle: Text(
                            'الأعضاء المفعّلون حالياً: ($activeCount هاتف مفعل)',
                            style: TextStyle(
                                color: AppThemeHelper.accentSubLink(context),
                                fontSize: 12)),
                        trailing: Icon(Icons.arrow_forward_ios,
                            size: 16,
                            color: AppThemeHelper.textSecondary(context)),
                        onTap: () => _showActiveDevicesListDialog(context),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('schools')
                      .doc(_schoolCode)
                      .collection('devices')
                      .where('status', isEqualTo: 'pending')
                      .snapshots(),
                  builder: (context, snapshot) {
                    int pendingCount =
                        (snapshot.hasData) ? snapshot.data!.docs.length : 0;
                    return Card(
                      color: AppThemeHelper.surface(context),
                      child: ListTile(
                        leading: Icon(Icons.devices,
                            color:
                                pendingCount > 0 ? Colors.orange : Colors.grey),
                        title: Text('طلبات الأجهزة الجديدة',
                            style: TextStyle(
                                color: AppThemeHelper.textPrimary(context),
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
                            color: AppThemeHelper.textSecondary(context)),
                        onTap: () => _showPendingDevicesDialog(context),
                      ),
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
                            ? 'النموذج النشط: ${aiStatus.activeModel} • مفاتيح: ${aiStatus.keysCount}${aiStatus.hasFallback ? ' + احتياطي' : ''}'
                            : 'أضف gemini_keys أو fallback_key في Firestore ← system_config/ai_settings',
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
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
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



              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeModeService.themeModeNotifier,
                builder: (context, mode, _) {
                  final isLight = mode == ThemeMode.light;
                  return Card(
                    color: AppThemeHelper.surface(context),
                    child: SwitchListTile(
                      secondary: Icon(
                        isLight ? Icons.light_mode : Icons.dark_mode,
                        color: AppThemeHelper.accentTitle(context),
                      ),
                      title: Text('مظهر التطبيق (ليلي / فاتح)',
                          style: TextStyle(
                              color: AppThemeHelper.textPrimary(context),
                              fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        isLight
                            ? 'الوضع الفاتح مفعّل حالياً'
                            : 'الوضع الليلي مفعّل حالياً',
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context),
                            fontSize: 12),
                      ),
                      value: isLight,
                      onChanged: (val) => ThemeModeService.setMode(
                          val ? ThemeMode.light : ThemeMode.dark),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'التدبير الإداري - الإصدار v${GitHubInAppUpdater.currentVersion}',
                    style: TextStyle(
                        color: AppThemeHelper.textSecondary(context),
                        fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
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
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('🔐 الرقم السري لمسح البيانات',
              style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (currentPin.isNotEmpty) ...[
                TextField(
                  controller: oldPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'الرقم السري الحالي',
                      filled: true,
                      fillColor: Color(0xFF111827)),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: newPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: 'الرقم السري الجديد (4 أرقام على الأقل)',
                    filled: true,
                    fillColor: Color(0xFF111827)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: 'تأكيد الرقم السري الجديد',
                    filled: true,
                    fillColor: Color(0xFF111827)),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey))),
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
class _AnimatedArjanMiniRobotBar extends StatefulWidget {
  final VoidCallback onTap;
  const _AnimatedArjanMiniRobotBar({required this.onTap});

  @override
  State<_AnimatedArjanMiniRobotBar> createState() =>
      _AnimatedArjanMiniRobotBarState();
}

class _AnimatedArjanMiniRobotBarState extends State<_AnimatedArjanMiniRobotBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool light = AppThemeHelper.isLight(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: BoxDecoration(
        color: AppThemeHelper.surfaceAlt(context),
        border: Border(top: BorderSide(color: AppThemeHelper.border(context))),
      ),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: light ? const Color(0xFFE0F2FE) : const Color(0xFF0F2942),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF0EA5E9), width: 1.2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final bounce = -4.0 * math.sin(_ctrl.value * math.pi);
                  final tilt = 0.14 * math.sin(_ctrl.value * math.pi * 2);
                  return Transform.translate(
                    offset: Offset(0, bounce),
                    child: Transform.rotate(angle: tilt, child: child),
                  );
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    color: Color(0xFF0EA5E9),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.smart_toy,
                      color: Color(0xFFFDE047), size: 22),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'مرحباً! أنا مساعد أرجان 🤖 اضغط عليّ لأشرح لك أي شيء في التطبيق',
                  style: TextStyle(
                    color: AppThemeHelper.textPrimary(context),
                    fontSize: 11.8,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}