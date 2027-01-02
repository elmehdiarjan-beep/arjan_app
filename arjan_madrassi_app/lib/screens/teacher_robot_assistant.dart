import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/cloud_ai_service.dart';
import '../services/zero_cost_cloud_services.dart';
import 'teacher_theme_helper.dart';

/// مجسم روبو مساعد الأستاذ العصري (تظليل 3D + هالة ضوئية + حلقة دوّارة + عيون رقمية ترمش)
class ArjanTeacherRobotMascot extends StatefulWidget {
  final VoidCallback onTap;
  const ArjanTeacherRobotMascot({super.key, required this.onTap});

  @override
  State<ArjanTeacherRobotMascot> createState() =>
      _ArjanTeacherRobotMascotState();
}

class _ArjanTeacherRobotMascotState extends State<ArjanTeacherRobotMascot>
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
    final light = TeacherThemeHelper.isLight(context);
    return GestureDetector(
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedScale(
          scale: _hovered ? 1.09 : 1.0,
          duration: const Duration(milliseconds: 180),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) {
              final t = _ctrl.value;
              final floatOffset = math.sin(t * math.pi * 2) * 3.5;
              final pulse = (math.sin(t * math.pi * 4) + 1) * 0.5;
              final isBlinking = t > 0.86 && t < 0.92;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: light
                            ? const [Color(0xFF0F172A), Color(0xFF1E3A8A)]
                            : const [Color(0xFF0EA5E9), Color(0xFF06B6D4)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome,
                            color: Color(0xFFFDE047), size: 11),
                        SizedBox(width: 4),
                        Text(
                          'المساعد الذكي',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Transform.translate(
                    offset: Offset(0, floatOffset),
                    child: SizedBox(
                      width: 72,
                      height: 76,
                      child: CustomPaint(
                        painter: _SleekRobotPainter(
                          isBlinking: isBlinking,
                          pulse: pulse,
                          ringAngle: t * math.pi * 2,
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

class _SleekRobotPainter extends CustomPainter {
  final bool isBlinking;
  final double pulse;
  final double ringAngle;

  const _SleekRobotPainter({
    required this.isBlinking,
    required this.pulse,
    required this.ringAngle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.44);

    canvas.drawCircle(
      center,
      w * 0.46,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF06B6D4).withValues(alpha: 0.22 + pulse * 0.14),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: w * 0.46)),
    );

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.92),
        width: w * (0.42 - pulse * 0.04),
        height: h * 0.06,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    canvas.save();
    canvas.translate(w * 0.5, h * 0.58);
    canvas.rotate(-0.18);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.86, height: h * 0.20),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.45),
    );
    final dx = math.cos(ringAngle) * (w * 0.43);
    final dy = math.sin(ringAngle) * (h * 0.10);
    canvas.drawCircle(Offset(dx, dy), 2.4, Paint()..color = Colors.white);
    canvas.restore();

    final bodyPath = Path()
      ..moveTo(w * 0.30, h * 0.56)
      ..quadraticBezierTo(w * 0.50, h * 0.52, w * 0.70, h * 0.56)
      ..quadraticBezierTo(w * 0.75, h * 0.77, w * 0.50, h * 0.82)
      ..quadraticBezierTo(w * 0.25, h * 0.77, w * 0.30, h * 0.56)
      ..close();
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFBAE6FD)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromLTWH(w * 0.24, h * 0.52, w * 0.52, h * 0.32)),
    );
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.67),
      5.2,
      Paint()
        ..shader = const RadialGradient(
          colors: [Colors.white, Color(0xFF38BDF8), Color(0xFF0284C7)],
        ).createShader(
            Rect.fromCircle(center: Offset(w * 0.50, h * 0.67), radius: 5.2)),
    );

    canvas.drawLine(
      Offset(w * 0.50, h * 0.14),
      Offset(w * 0.50, h * 0.065),
      Paint()
        ..color = const Color(0xFF0284C7)
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(
        Offset(w * 0.50, h * 0.055), 3.3, Paint()..color = const Color(0xFF67E8F9));

    final headRect = Rect.fromLTWH(w * 0.20, h * 0.14, w * 0.60, h * 0.38);
    final headRRect = RRect.fromRectAndRadius(headRect, const Radius.circular(18));
    canvas.drawRRect(
      headRRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFBFDBFE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(headRect),
    );
    canvas.drawRRect(
      headRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF0284C7).withValues(alpha: 0.45),
    );

    final visorRect = Rect.fromLTWH(w * 0.26, h * 0.22, w * 0.48, h * 0.235);
    canvas.drawRRect(
      RRect.fromRectAndRadius(visorRect, const Radius.circular(12)),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF020617), Color(0xFF1E293B)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(visorRect),
    );

    final leftEye = Offset(w * 0.40, h * 0.325);
    final rightEye = Offset(w * 0.60, h * 0.325);
    if (isBlinking) {
      final bp = Paint()
        ..color = const Color(0xFF38BDF8)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(leftEye.dx - 4.2, leftEye.dy),
          Offset(leftEye.dx + 4.2, leftEye.dy), bp);
      canvas.drawLine(Offset(rightEye.dx - 4.2, rightEye.dy),
          Offset(rightEye.dx + 4.2, rightEye.dy), bp);
    } else {
      for (final eye in [leftEye, rightEye]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: eye, width: 7.8, height: 9.0),
            const Radius.circular(4),
          ),
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFFA5F3FC), Color(0xFF0EA5E9)],
            ).createShader(
                Rect.fromCenter(center: eye, width: 7.8, height: 9.0)),
        );
        canvas.drawCircle(
            Offset(eye.dx - 1.3, eye.dy - 1.6), 1.5, Paint()..color = Colors.white);
      }
    }
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.435, h * 0.398)
        ..quadraticBezierTo(w * 0.50, h * 0.428, w * 0.565, h * 0.398),
      Paint()
        ..color = const Color(0xFF34D399)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SleekRobotPainter old) =>
      old.isBlinking != isBlinking ||
      old.pulse != pulse ||
      old.ringAngle != ringAngle;
}

/// روبو مساعد الأستاذ الذكي (يعمل أونلاين + أوفلاين + حلقة التطوير الذاتي developer_feedback)
class TeacherRobotAssistant {
  TeacherRobotAssistant._();

  static String _offlineAnswer(
      String q, String teacherName, String subjectName) {
    final l = q.toLowerCase();
    if (l.contains('أنشطة') || l.contains('انشطة') || l.contains('مندمج')) {
      return '📌 الأنشطة المندمجة (20 نقطة = 25% من معدل الدورة):\n'
          '• المشاركة والتفاعل داخل القسم (/5)\n'
          '• المواظبة والانضباط للغياب (/5)\n'
          '• التحضير وإنجاز الواجبات (/5)\n'
          '• السلوك والتحفيز التربوي (/5)\n\n'
          'يمكنك إضافتها أو تعطيلها من شريط ورقة التنقيط بعد استيراد ملف Excel من مسار.';
    }
    if (l.contains('غياب')) {
      return '🔴 تسجيل الغياب ومزامنته:\n'
          '• من داخل «ورقة التنقيط» (بحث سريع + Space أو زر غياب)\n'
          '• أو من «بوابة الغياب» (حصصك اليومية فقط)\n'
          'يُزامَن كل غياب تلقائياً مع بوابة الغياب في تطبيق التدبير الإداري!';
    }
    if (l.contains('استيراد') || l.contains('excel') || l.contains('مسار')) {
      return '📥 استيراد ملف Excel من مسار:\n'
          '1. افتح «ورقة التنقيط والأنشطة المندمجة» واختر القسم.\n'
          '2. اضغط أيقونة «استيراد Excel من مسار» (.xlsx).\n'
          '3. يتعرف التطبيق تلقائياً على التلاميذ والنقط ووجود الأنشطة المندمجة.';
    }
    if (l.contains('أرشيف') ||
        l.contains('ارشيف') ||
        l.contains('إشعار') ||
        l.contains('اشعار')) {
      return '🗂️ الأرشيف السحابي الدائم:\n'
          '• أرشيفك السنوي محفوظ بالكامل بصيغة مضغوطة في السحابة بدون حذف أي سجل بعد 30 يوماً حتى عند تغيير الهاتف أو إعادة التثبيت.\n'
          '• تُنسخ إشعارات التلاميذ تلقائياً لتطبيق أولياء الأمور دون كشف اسمك.';
    }
    return 'مرحباً أستاذ(ة) $teacherName! أنا مساعدك الذكي لمادة $subjectName.\n'
        'يمكنك سؤالي عن: ورقة التنقيط والأنشطة المندمجة، استيراد ملف مسار Excel، التصدير (PDF/Word/Excel)، تسجيل الغياب ومزامنته، أو إرسال اقتراح/ملاحظة لفريق التطوير.';
  }

  static Future<void> openChatDialog(
    BuildContext context, {
    required String teacherName,
    required String subjectName,
    required int classesCount,
    String schoolCode = '',
  }) async {
    final messages = <Map<String, String>>[
      {
        'role': 'bot',
        'text':
            'مرحباً أستاذ(ة) ${teacherName.isEmpty ? "" : teacherName} 👋\nأنا روبو التدبير المدرسي الذكي! كيف أساعدك اليوم في مادة ${subjectName.isEmpty ? "التدريس" : subjectName} ($classesCount قسم مسند)؟',
      },
    ];
    final inputCtrl = TextEditingController();
    final scrollCtrl = ScrollController();
    bool thinking = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          void scrollDown() {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (scrollCtrl.hasClients) {
                scrollCtrl.animateTo(
                  scrollCtrl.position.maxScrollExtent,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                );
              }
            });
          }

          Future<void> ask(String raw) async {
            final q = raw.trim();
            if (q.isEmpty || thinking) return;
            inputCtrl.clear();
            setDState(() {
              messages.add({'role': 'user', 'text': q});
              thinking = true;
            });
            scrollDown();

            String reply;
            try {
              final prompt = '''
أنت "روبو التدبير المدرسي"، مساعد ذكي ودود للأستاذ(ة) $teacherName (المادة: $subjectName، عدد الأقسام المسندة: $classesCount) داخل تطبيق التدبير المدرسي (Arjan).
إذا أبلغ الأستاذ عن خطأ تقني أو عطل أو اقترح ميزة جديدة، أضف في نهاية ردك الوسم: [[FEEDBACK:bug|ملخص]] أو [[FEEDBACK:feature|ملخص]] وأخبره أن طلبه أُرسل لفريق التطوير.

سؤال الأستاذ:
$q
''';
              reply = await CloudAiService.generateText(prompt, temperature: 0.35);
            } catch (_) {
              reply = _offlineAnswer(q, teacherName, subjectName);
            }

            final fb = DeveloperFeedbackService.detectFeedback(
              userMessage: q,
              aiReply: reply,
            );
            String cleaned = DeveloperFeedbackService.stripTags(reply);
            if (fb != null) {
              unawaited(DeveloperFeedbackService.submit(
                type: fb.type,
                message: q,
                aiSummary: fb.summary,
                schoolCode: schoolCode,
                userRole: 'teacher',
              ));
              if (!cleaned.contains('فريق التطوير')) {
                cleaned =
                    '$cleaned\n\n📩 تم إرسال ملاحظتك/طلبك تلقائياً إلى فريق التطوير لدراستها وتحسين التطبيق.';
              }
            }

            if (dCtx.mounted) {
              setDState(() {
                messages.add({'role': 'bot', 'text': cleaned.trim()});
                thinking = false;
              });
              scrollDown();
            }
          }

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: TeacherThemeHelper.surface(dCtx),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFF0EA5E9),
                    child: Icon(Icons.auto_awesome, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'روبو مساعد الأستاذ الذكي',
                      style: TextStyle(
                        color: TeacherThemeHelper.textPrimary(dCtx),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 460,
                height: 410,
                child: Column(
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        'ما هي الأنشطة المندمجة؟',
                        'كيف أستورد ملف مسار؟',
                        'كيف أزامن الغياب؟',
                      ]
                          .map((chip) => ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(chip,
                                    style: const TextStyle(fontSize: 10.5)),
                                onPressed: () => ask(chip),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: TeacherThemeHelper.surfaceAlt(dCtx),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: TeacherThemeHelper.border(dCtx)),
                        ),
                        child: ListView.builder(
                          controller: scrollCtrl,
                          itemCount: messages.length,
                          itemBuilder: (_, i) {
                            final m = messages[i];
                            final isUser = m['role'] == 'user';
                            return Align(
                              alignment: isUser
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isUser
                                      ? const Color(0xFF0EA5E9)
                                      : TeacherThemeHelper.cardMuted(dCtx),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  m['text'] ?? '',
                                  style: TextStyle(
                                    color: isUser
                                        ? Colors.white
                                        : TeacherThemeHelper.textPrimary(dCtx),
                                    fontSize: 12.5,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    if (thinking)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: inputCtrl,
                            onSubmitted: ask,
                            decoration: InputDecoration(
                              hintText: 'اكتب سؤالك أو اقترح ميزة جديدة...',
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF0EA5E9)),
                          onPressed: () => ask(inputCtrl.text),
                          icon: const Icon(Icons.send, color: Colors.white),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dCtx),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
