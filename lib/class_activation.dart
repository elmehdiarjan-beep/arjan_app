part of 'main.dart';

class ActivationWrapper extends StatefulWidget {
  const ActivationWrapper({super.key});

  @override
  State<ActivationWrapper> createState() => _ActivationWrapperState();
}

class _ActivationWrapperState extends State<ActivationWrapper> {
  bool _isActivated = false;
  bool _isLoading = true;
  StreamSubscription<DocumentSnapshot>? _deviceSubscription;
  StreamSubscription<DocumentSnapshot>? _registrySubscription;

  @override
  void initState() {
    super.initState();
    _checkCloudActivation();
  }

  @override
  void dispose() {
    _deviceSubscription?.cancel();
    _registrySubscription?.cancel();
    super.dispose();
  }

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
    final pendingSchool =
        (prefs.getString(SchoolDeviceAccessService.pendingJoinPrefsKey) ?? '')
            .trim()
            .toUpperCase();
    String schoolCode =
        (prefs.getString('school_code') ?? '').trim().toUpperCase();
    String currentDeviceId = await _getUniqueDeviceId(prefs);

    // 0. إذا كان الجهاز ينتظر موافقة المشرف الرئيسي على طلب تغيير رمز المؤسسة
    if (pendingSchool.isNotEmpty) {
      try {
        final regData =
            await SchoolDeviceAccessService.getRegistryData(pendingSchool);
        final legacyDev = await FirebaseFirestore.instance
            .collection('schools')
            .doc(pendingSchool)
            .collection('devices')
            .doc(currentDeviceId)
            .get();
        final legacyApproved = legacyDev.exists &&
            (legacyDev.data()?['status'] == 'approved' ||
                legacyDev.data()?['is_master'] == true);

        if (SchoolDeviceAccessService.isOwnerOrAllowedInMap(
                regData, currentDeviceId) ||
            legacyApproved) {
          await prefs.remove(SchoolDeviceAccessService.pendingJoinPrefsKey);
          await prefs.setString('school_code', pendingSchool);
          await prefs.setBool('is_app_activated', true);
          await prefs.setBool(
              'is_master_device_$pendingSchool',
              SchoolDeviceAccessService.isOwnerInMap(
                  regData, currentDeviceId));
          schoolCode = pendingSchool;
        } else {
          // ما زال الطلب معلقاً → منع الوصول لبيانات المؤسسة المشتركة
          await prefs.setBool('is_app_activated', false);
          if (mounted) {
            setState(() {
              _isActivated = false;
              _isLoading = false;
            });
          }
          return;
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _isActivated = false;
            _isLoading = false;
          });
        }
        return;
      }
    }

    // 1. استرجاع التفعيل تلقائياً من السحابة إذا مُسحت بيانات التطبيق
    if (schoolCode.isEmpty) {
      try {
        final query = await FirebaseFirestore.instance
            .collectionGroup('devices')
            .where('device_id', isEqualTo: currentDeviceId)
            .get(const GetOptions(source: Source.server));

        for (var doc in query.docs) {
          final data = doc.data();
          if (data['status'] == 'approved' || data['is_master'] == true) {
            final recoveredSchoolCode =
                (doc.reference.parent.parent?.id ?? '').trim().toUpperCase();
            if (recoveredSchoolCode.isNotEmpty) {
              schoolCode = recoveredSchoolCode;
              await prefs.setBool('is_app_activated', true);
              await prefs.setString('school_code', schoolCode);
              if ((data['admin_name'] ?? '').toString().isNotEmpty) {
                await prefs.setString(
                    'admin_name', data['admin_name'].toString());
              }
              if ((data['admin_phone'] ?? '').toString().isNotEmpty) {
                await prefs.setString(
                    'admin_phone', data['admin_phone'].toString());
              }
              break;
            }
          }
        }
      } catch (_) {}
    }

    // 2. التحقق اللحظي من حالة الجهاز في Firestore (schools + attadbir)
    if (schoolCode.isNotEmpty) {
      try {
        bool lastLegacyApproved = false;
        bool lastRegExists = false;
        bool lastRegApproved = false;
        bool lastRegInactive = false;
        bool lastRegPending = false;
        bool hasLegacyUpdate = false;
        bool hasRegUpdate = false;

        Future<void> evaluateAccess() async {
          if (!hasLegacyUpdate && !hasRegUpdate) return;
          final bool allowed = !lastRegInactive &&
              !lastRegPending &&
              ((hasRegUpdate && lastRegExists && lastRegApproved) ||
                  lastLegacyApproved);
          if (allowed) {
            await prefs.setBool('is_app_activated', true);
            await prefs.setString('school_code', schoolCode);
            if (mounted) {
              setState(() {
                _isActivated = true;
                _isLoading = false;
              });
            }
          } else if (hasLegacyUpdate && hasRegUpdate) {
            await prefs.remove('is_app_activated');
            if (lastRegPending) {
              await prefs.setString(
                  SchoolDeviceAccessService.pendingJoinPrefsKey, schoolCode);
            } else {
              await prefs.remove('school_code');
            }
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
        }

        _registrySubscription =
            SchoolDeviceAccessService.watchRegistryDoc(schoolCode).listen(
          (regDoc) async {
            hasRegUpdate = true;
            lastRegExists = regDoc.exists && regDoc.data() != null;
            final data = regDoc.data();
            lastRegInactive = data != null && data['isActive'] == false;
            lastRegPending =
                SchoolDeviceAccessService.isPendingInMap(data, currentDeviceId);
            lastRegApproved = SchoolDeviceAccessService.isOwnerOrAllowedInMap(
                data, currentDeviceId);
            if (lastRegExists &&
                SchoolDeviceAccessService.isOwnerInMap(data, currentDeviceId)) {
              await prefs.setBool('is_master_device_$schoolCode', true);
            }
            await evaluateAccess();
          },
          onError: (_) async {
            hasRegUpdate = true;
            await evaluateAccess();
          },
        );

        _deviceSubscription = FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('devices')
            .doc(currentDeviceId)
            .snapshots()
            .listen((deviceDoc) async {
          hasLegacyUpdate = true;
          lastLegacyApproved = deviceDoc.exists &&
              (deviceDoc.data()?['status'] == 'approved' ||
                  deviceDoc.data()?['is_master'] == true);
          await evaluateAccess();
        }, onError: (error) async {
          bool localActivated = prefs.getBool('is_app_activated') ?? false;
          if (mounted) {
            setState(() {
              _isActivated = localActivated;
              _isLoading = false;
            });
          }
        });
        return;
      } catch (_) {
        bool localActivated = prefs.getBool('is_app_activated') ?? false;
        if (mounted) {
          setState(() {
            _isActivated = localActivated;
            _isLoading = false;
          });
        }
        return;
      }
    }

    if (mounted) {
      setState(() {
        _isActivated = false;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body:
            Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8))),
      );
    }
    return _isActivated ? const DashboardPage() : const ActivationPage();
  }
}

// ==================== 2. ActivationPage (محدثة بالاستماع اللحظي للموافقة) ====================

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
  bool _isChecking = false;
  StreamSubscription<DocumentSnapshot>? _approvalListener;
  StreamSubscription<DocumentSnapshot>? _registryApprovalListener;

  @override
  void initState() {
    super.initState();
    _getDeviceUniqueId().then((_) => _restorePendingJoinState());
  }

  Future<void> _restorePendingJoinState() async {
    final prefs = await SharedPreferences.getInstance();
    final pendingSchool =
        (prefs.getString(SchoolDeviceAccessService.pendingJoinPrefsKey) ?? '')
            .trim()
            .toUpperCase();
    if (pendingSchool.isEmpty || !mounted) return;
    final savedName = prefs.getString('admin_name') ?? '';
    final savedPhone = prefs.getString('admin_phone') ?? '';
    setState(() {
      _schoolCodeController.text = pendingSchool;
      if (_adminNameController.text.isEmpty && savedName.isNotEmpty) {
        _adminNameController.text = savedName;
      }
      if (_phoneController.text.isEmpty && savedPhone.isNotEmpty) {
        _phoneController.text = savedPhone;
      }
      _errorMessage = '⏳ ${SchoolDeviceAccessService.kPendingJoinMessage}';
    });
    _startListeningForApproval(pendingSchool, savedName, savedPhone);
  }

  @override
  void dispose() {
    _approvalListener?.cancel();
    _registryApprovalListener?.cancel();
    _codeController.dispose();
    _phoneController.dispose();
    _schoolCodeController.dispose();
    _adminNameController.dispose();
    super.dispose();
  }

  // توليد كود التفعيل الموحد بين Android و Windows
  Future<String> generateExpectedCode({
    required String schoolCode,
    required String adminName,
    required String adminPhone,
    bool useUnifiedAppId = true,
  }) async {
    String appIdentifier = 'ARJAN_SCHOOL_SUITE';
    if (!useUnifiedAppId) {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      appIdentifier = packageInfo.packageName;
    }

    String cleanSchool = schoolCode.trim().toUpperCase();
    String cleanName = adminName.trim().toLowerCase();
    String cleanPhone = adminPhone.trim().replaceAll(' ', '');
    const String secretKey = "ARJAN_SECRET_KEY";

    String baseString =
        "$appIdentifier-$cleanSchool-$cleanPhone-$cleanName-$secretKey";

    var bytes = utf8.encode(baseString);
    var digest = md5.convert(bytes);
    String fullHash = digest.toString().toUpperCase();

    return "ARJAN-${fullHash.substring(0, 4)}-${fullHash.substring(4, 8)}";
  }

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

  // الدخول وحفظ التفعيل محلياً
  Future<void> _completeActivationAndEnter({
    required String schoolCode,
    required String adminName,
    required String adminPhone,
    bool? isOwner,
  }) async {
    _approvalListener?.cancel();
    _registryApprovalListener?.cancel();
    final prefs = await SharedPreferences.getInstance();
    final cleanCode = schoolCode.trim().toUpperCase();

    await prefs.remove(SchoolDeviceAccessService.pendingJoinPrefsKey);
    await prefs.setBool('is_app_activated', true);
    await prefs.setString('school_code', cleanCode);
    if (isOwner != null) {
      await prefs.setBool('is_master_device_$cleanCode', isOwner);
    }
    if (adminName.trim().isNotEmpty) {
      await prefs.setString('admin_name', adminName.trim());
    }
    if (adminPhone.trim().isNotEmpty) {
      await prefs.setString('admin_phone', adminPhone.trim());
    }
    await prefs.setString('user_role', 'إداري');
    await prefs.setString('user_subject', 'إدارة');

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ تمت الموافقة وتفعيل التطبيق بنجاح! جاري الدخول...'),
        backgroundColor: Colors.green,
      ),
    );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const DashboardPage()),
    );
  }

  // الاستماع اللحظي لموافقة المشرف الرئيسي بمجرد إرسال الطلب (schools + attadbir)
  void _startListeningForApproval(
      String cleanSchoolCode, String fallbackName, String fallbackPhone) {
    _approvalListener?.cancel();
    _registryApprovalListener?.cancel();
    bool entering = false;

    _approvalListener = FirebaseFirestore.instance
        .collection('schools')
        .doc(cleanSchoolCode)
        .collection('devices')
        .doc(_deviceId)
        .snapshots()
        .listen((docSnapshot) async {
      if (entering || !docSnapshot.exists || !mounted) return;
      final data = docSnapshot.data() ?? {};
      final String status = (data['status'] ?? 'pending').toString();
      final bool isMaster = data['is_master'] == true;

      if (status == 'approved' || isMaster) {
        entering = true;
        final String cloudName =
            (data['admin_name'] ?? fallbackName).toString();
        final String cloudPhone =
            (data['admin_phone'] ?? fallbackPhone).toString();
        await _completeActivationAndEnter(
          schoolCode: cleanSchoolCode,
          adminName: cloudName,
          adminPhone: cloudPhone,
          isOwner: isMaster ? true : null,
        );
      }
    });

    _registryApprovalListener =
        SchoolDeviceAccessService.watchRegistryDoc(cleanSchoolCode)
            .listen((regSnap) async {
      if (entering || !regSnap.exists || !mounted) return;
      final data = regSnap.data();
      if (SchoolDeviceAccessService.isOwnerOrAllowedInMap(data, _deviceId)) {
        entering = true;
        await _completeActivationAndEnter(
          schoolCode: cleanSchoolCode,
          adminName: fallbackName,
          adminPhone: fallbackPhone,
          isOwner: SchoolDeviceAccessService.isOwnerInMap(data, _deviceId),
        );
      }
    });
  }

  // تسجيل الجهاز في Firestore (`attadbir` + `schools/{code}/devices`)
  Future<SchoolDeviceAccessResult> _registerDeviceInFirebase(
    String cleanSchoolCode,
    String phone,
    String adminName, {
    String activationCode = '',
    bool forceApproveFromValidCode = false,
  }) async {
    final result = await SchoolDeviceAccessService.registerOrJoinSchool(
      schoolCode: cleanSchoolCode,
      deviceId: _deviceId,
      adminName: adminName,
      adminPhone: phone,
      activationCode: activationCode,
      forceApproveFromValidCode: forceApproveFromValidCode,
    );

    if (result.isPending && mounted) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          SchoolDeviceAccessService.pendingJoinPrefsKey, cleanSchoolCode);
      await prefs.setBool('is_app_activated', false);
      setState(() {
        _errorMessage = '⏳ ${SchoolDeviceAccessService.kPendingJoinMessage}';
      });
    }
    return result;
  }

  // التحقق والتفعيل
  Future<void> _verifyAndActivateApp() async {
    if (_isChecking) return;

    // توحيد كود المؤسسة إلى أحرف كبيرة دائماً
    String code = _schoolCodeController.text.trim().toUpperCase();
    String phone = _phoneController.text.trim();
    String adminName = _adminNameController.text.trim();
    String enteredCode = _codeController.text.trim().toUpperCase();

    if (code.isEmpty) {
      setState(() => _errorMessage = '⚠️ المرجو إدخال كود المؤسسة');
      return;
    }

    if (enteredCode.isNotEmpty &&
        enteredCode == _deviceId.trim().toUpperCase()) {
      setState(() => _errorMessage =
          '❌ كود التفعيل غير صحيح (لا يمكن استخدام معرف الهاتف ككود تفعيل)');
      return;
    }

    setState(() {
      _isChecking = true;
      _errorMessage = '';
    });

    try {
      // 1) التحقق السحابي من نظام الاشتراكات الموسمية (غشت - غشت) عبر ARJANHO: activation_codes
      if (enteredCode.isNotEmpty) {
        final subRes = await SeasonalSubscriptionService.verifyActivationCode(
          code: enteredCode,
          schoolCode: code,
          deviceId: _deviceId,
          userName: adminName,
          userPhone: phone,
          targetApp: 'arjan_idari_erp',
        );
        if (subRes.isPending) {
          final effSchool =
              subRes.schoolCode.isNotEmpty ? subRes.schoolCode : code;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
              SchoolDeviceAccessService.pendingJoinPrefsKey, effSchool);
          await prefs.setBool('is_app_activated', false);
          if (adminName.isNotEmpty) {
            await prefs.setString('admin_name', adminName);
          }
          if (phone.isNotEmpty) {
            await prefs.setString('admin_phone', phone);
          }
          _startListeningForApproval(effSchool, adminName, phone);
          if (mounted) {
            setState(() {
              _isChecking = false;
              _errorMessage =
                  '⏳ ${SchoolDeviceAccessService.kPendingJoinMessage}';
            });
          }
          return;
        }
        if (subRes.valid) {
          final effSchool =
              subRes.schoolCode.isNotEmpty ? subRes.schoolCode : code;
          await _registerDeviceInFirebase(
            effSchool,
            phone,
            adminName,
            activationCode: enteredCode,
            forceApproveFromValidCode: true,
          );
          await FirebaseFirestore.instance
              .collection('schools')
              .doc(effSchool)
              .collection('devices')
              .doc(_deviceId)
              .set({
            'status': 'approved',
            'activation_code': enteredCode,
            'plan_type': subRes.planType,
            'season': subRes.season,
            'is_master': subRes.isOwner,
            'activated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          if (!mounted) return;
          await _completeActivationAndEnter(
            schoolCode: effSchool,
            adminName: adminName,
            adminPhone: phone,
            isOwner: subRes.isOwner,
          );
          return;
        } else if (subRes.message.contains('إيقاف') ||
            subRes.message.contains('انتهت') ||
            subRes.message.contains('مرتبط بجهاز آخر') ||
            subRes.message.contains('مخصص لتطبيق آخر') ||
            subRes.message.contains('مخصص لرمز المؤسسة')) {
          setState(() {
            _isChecking = false;
            _errorMessage = subRes.message;
          });
          return;
        }
      }

      String unifiedCode = await generateExpectedCode(
        schoolCode: code,
        adminName: adminName,
        adminPhone: phone,
        useUnifiedAppId: true,
      );
      String platformCode = await generateExpectedCode(
        schoolCode: code,
        adminName: adminName,
        adminPhone: phone,
        useUnifiedAppId: false,
      );

      bool isCodeValid = enteredCode.isNotEmpty &&
          (enteredCode == unifiedCode || enteredCode == platformCode);

      final devDocRef = FirebaseFirestore.instance
          .collection('schools')
          .doc(code)
          .collection('devices')
          .doc(_deviceId);

      // إجبار القراءة من السيرفر مباشرة لتفادي الكاش القديم
      DocumentSnapshot devDoc;
      try {
        devDoc = await devDocRef.get(const GetOptions(source: Source.server));
      } catch (_) {
        devDoc = await devDocRef.get();
      }

      if (!mounted) return;

      if (!devDoc.exists) {
        if (phone.isNotEmpty && adminName.isNotEmpty) {
          await _registerDeviceInFirebase(code, phone, adminName);
          if (!mounted) return;
          devDoc = await devDocRef.get(const GetOptions(source: Source.server));
          if (!mounted) return;
        } else {
          setState(() {
            _isChecking = false;
            _errorMessage = '⚠️ المرجو إدخال اسم المسؤول ورقم الهاتف للتسجيل.';
          });
          return;
        }
      }

      if (devDoc.exists) {
        final rawData = devDoc.data();
        final Map<String, dynamic> data = rawData is Map
            ? Map<String, dynamic>.from(rawData)
            : <String, dynamic>{};
        String status = (data['status'] ?? 'pending').toString();
        bool isMaster = data['is_master'] == true;

        // إذا أدخل المستخدم الكود الصحيح يدوياً، نُفعّل الجهاز في السحابة أيضاً حتى لا يُطرد لاحقاً
        if (isCodeValid && status != 'approved') {
          await devDocRef.set({
            'status': 'approved',
            'activated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          status = 'approved';
        }

        if (isCodeValid || status == 'approved' || isMaster) {
          final finalName = adminName.isNotEmpty
              ? adminName
              : (data['admin_name'] ?? '').toString();
          final finalPhone =
              phone.isNotEmpty ? phone : (data['admin_phone'] ?? '').toString();

          await _completeActivationAndEnter(
            schoolCode: code,
            adminName: finalName,
            adminPhone: finalPhone,
          );
          return;
        } else {
          // تحديث بيانات الطلب وتفعيل الاستماع اللحظي للموافقة
          if (phone.isNotEmpty || adminName.isNotEmpty) {
            await devDocRef.set({
              if (phone.isNotEmpty) 'admin_phone': phone,
              if (adminName.isNotEmpty) 'admin_name': adminName,
              'requested_at': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          }

          _startListeningForApproval(code, adminName, phone);

          if (mounted) {
            setState(() {
              _isChecking = false;
              _errorMessage =
                  '⏳ طلبك ما زال قيد الانتظار. المرجو من المشرف الضغط على "موافقة" (سيدخل التطبيق تلقائياً فور الموافقة).';
            });
          }
        }
      } else {
        setState(() {
          _isChecking = false;
          _errorMessage =
              '❌ لم يتم العثور على طلب تفعيل لهذا الجهاز. المرجو إعادة التسجيل.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _errorMessage = '❌ خطأ أثناء الاتصال: $e';
      });
    }
  }

  Future<void> _openLinkTree() async {
    final Uri url = Uri.parse('https://linktr.ee/arjan.pc');
    try {
      bool launched =
          await launchUrl(url, mode: LaunchMode.externalApplication);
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
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: 10,
                        offset: const Offset(0, 5))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_person,
                        size: 45, color: Color(0xFFFDE047)),
                    const SizedBox(height: 8),
                    const Text(
                      'تفعيل النسخة الرسمية للمؤسسة',
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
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
                          const Text('📌 خطوات التفعيل الآمن:',
                              style: TextStyle(
                                  color: Color(0xFF38BDF8),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11)),
                          const SizedBox(height: 2),
                          const Text(
                              '1. أدخل كود المؤسسة المتفق عليه (مثال: XYZ).',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 10)),
                          const Text('2. أدخل اسم المسؤول ورقم هاتفه الشخصي.',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 10)),
                          const Text(
                              '3. انسخ "معرف الهاتف" وتواصل معنا عبر الرابط أدناه.',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 10)),
                          const SizedBox(height: 4),
                          Center(
                            child: ElevatedButton.icon(
                              onPressed: _openLinkTree,
                              icon: const Icon(Icons.link,
                                  color: Colors.white, size: 12),
                              label: const Text('https://linktr.ee/arjan.pc',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 10)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0088cc),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('🏫 كود المؤسسة (School Code):',
                          style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _schoolCodeController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'أدخل كود المؤسسة (مثال: XYZ)...',
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('👤 اسم المسؤول:',
                          style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _adminNameController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'أدخل الاسم الكامل...',
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📞 رقم الهاتف الشخصي للمسؤول:',
                          style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'أدخل هاتفك (مثال: 07XXXXXXXX)...',
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('📱 معرف الهاتف (انقر للنسخ):',
                          style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _deviceId));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('✅ تم نسخ معرف الهاتف بنجاح!',
                                textDirection: TextDirection.rtl),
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
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF38BDF8),
                                  fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.copy,
                                size: 12, color: Color(0xFF38BDF8)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('🔑 أدخل كود التفعيل هنا:',
                          style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _codeController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'أدخل الكود (مثال: ARJAN-XXXX-XXXX)...',
                        hintStyle:
                            const TextStyle(color: Colors.grey, fontSize: 11),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                      ),
                    ),
                    if (_errorMessage.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        _errorMessage,
                        style: TextStyle(
                          color: _errorMessage.startsWith('⏳')
                              ? const Color(0xFFFDE047)
                              : Colors.redAccent,
                          fontSize: 10.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isChecking ? null : _verifyAndActivateApp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                        child: Text(
                          _isChecking
                              ? 'جاري التحقق من السحابة...'
                              : 'تحقق وتفعيل التطبيق',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          side: const BorderSide(color: Color(0xFF38BDF8)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: _isChecking
                            ? null
                            : () async {
                                final trial = await SeasonalSubscriptionService
                                    .checkOrStartFreeTrial(startIfUnset: true);
                                if (!mounted) return;
                                if (!trial.active) {
                                  setState(() {
                                    _errorMessage =
                                        '⌛ انتهت فترة التجربة المجانية (7 أيام). المرجو إدخال كود اشتراك موسمي (فردي 50 د.م أو مؤسساتي 2500 د.م).';
                                  });
                                  return;
                                }
                                final sc = _schoolCodeController.text
                                    .trim()
                                    .toUpperCase();
                                await _completeActivationAndEnter(
                                  schoolCode: sc.isNotEmpty ? sc : 'XYZ',
                                  adminName: _adminNameController.text.trim(),
                                  adminPhone: _phoneController.text.trim(),
                                );
                              },
                        icon: const Icon(Icons.rocket_launch, size: 16),
                        label: const Text(
                          'بدء التجربة المجانية (7 أيام)',
                          style: TextStyle(fontSize: 11.5),
                        ),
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
