import 'dart:async';
import 'package:flutter/material.dart';
import '../services/cloud_ai_service.dart';
import '../services/parent_data_service.dart';
import '../services/zero_cost_cloud_services.dart';

/// المربي الذكي — أستاذ ومربي ومستشار توجيه تفاعلي لولي الأمر
/// - يقرأ النقط والغيابات والإشعارات ويقدم تحليلاً تربوياً ونصائح للمواكبة الدراسية
/// - يقترح حجز موعد إداري [[NAVIGATE:appointments]] عند ارتفاع الغياب أو التوجيه للإدارة
/// - يلتقط تلقائياً طلبات الميزات والأخطاء ويرسلها إلى developer_feedback
class ParentAiMentorTab extends StatefulWidget {
  final String schoolCode;
  final String studentName;
  final String className;
  final String schoolName;
  final ChildDataBundle data;
  final VoidCallback? onNavigateToAppointments;

  const ParentAiMentorTab({
    super.key,
    required this.schoolCode,
    required this.studentName,
    required this.className,
    required this.schoolName,
    required this.data,
    this.onNavigateToAppointments,
  });

  @override
  State<ParentAiMentorTab> createState() => _ParentAiMentorTabState();
}

class _MentorMessage {
  final String role; // 'user' | 'bot'
  final String text;
  final bool showAppointmentAction;

  const _MentorMessage({
    required this.role,
    required this.text,
    this.showAppointmentAction = false,
  });
}

class _ParentAiMentorTabState extends State<ParentAiMentorTab> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_MentorMessage> _messages = [];
  bool _thinking = false;

  @override
  void initState() {
    super.initState();
    _messages.add(_MentorMessage(
      role: 'bot',
      text: _buildInitialGreeting(),
      showAppointmentAction: widget.data.needsAdminAppointment,
    ));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _buildInitialGreeting() {
    final avg = widget.data.averageGrade;
    final abs = widget.data.totalUnjustifiedDisplay;
    final sb = StringBuffer()
      ..writeln('أهلاً بك ولي أمر التلميذ(ة) ${widget.studentName} 🌟')
      ..writeln(
          'أنا «المربي الذكي» — أستاذ ومربي ومستشار توجيه أتابع مسار ${widget.studentName} خطوة بخطوة وأقدم لك تحليلاً تربوياً ونصائح عملية للمواكبة الدراسية.');

    if (avg != null) {
      if (avg >= 14) {
        sb.writeln(
            '\n👏 ما شاء الله! المعدل الحالي (${avg.toStringAsFixed(2)}/20) مشرف جداً، واصلوا الدعم والتشجيع!');
      } else if (avg >= 10) {
        sb.writeln(
            '\n💪 المعدل الحالي (${avg.toStringAsFixed(2)}/20) بداية طيبة، وبخطة مراجعة يومية هادئة نرفعُه فوق 14!');
      } else {
        sb.writeln(
            '\n🤝 لا تقلقوا من المعدل الحالي (${avg.toStringAsFixed(2)}/20)، كل بطل يحتاج خطة بسيطة وتركيزاً متدرجاً.');
      }
    }

    if (widget.data.referredToAdmin) {
      sb.writeln(
          '\n📌 تنبيه مهم: تشير السجلات إلى أن ${widget.studentName} موجّه للإدارة لتسوية الوضعية. أنصحكم بحجز موعد مباشر عبر الزر أدناه.');
    } else if (abs >= 6) {
      sb.writeln(
          '\n⏰ تنبيه تربوي: تم تسجيل ${abs.toStringAsFixed(0)} ساعة غياب غير مبرر. أنصحكم بالتواصل السريع وحجز موعد مع الحراسة العامة لتفادي تراكم الغياب.');
    } else if (abs > 0) {
      sb.writeln(
          '\n⏰ تم تسجيل ${abs.toStringAsFixed(0)} ساعة غياب غير مبرر. اسألني كيف نُعالج الغياب بحوار إيجابي!');
    }

    sb.writeln('\nاختر سؤالاً جاهزاً بالأسفل أو اكتب أي استشارة تربوية 💬');
    return sb.toString().trim();
  }

  String _studentContextSummary() {
    final avg = widget.data.averageGrade;
    final gradeLines = widget.data.grades.take(18).map((g) {
      final ex = (g['exam_number'] ?? 1) == 0 ? 'أنشطة' : 'ف${g['exam_number']}';
      return '- ${g['subject']} ($ex): ${g['note']}/20';
    }).join('\n');
    final remLines = widget.data.teacherRemarks
        .take(5)
        .map((r) => '- ${r['text']}')
        .join('\n');
    final notifLines = widget.data.notifications
        .take(5)
        .map((n) => '- [${n['date']}] ${n['category']}: ${n['text']}')
        .join('\n');

    return '''
الاسم: ${widget.studentName}
القسم: ${widget.className}
المؤسسة: ${widget.schoolName}
المعدل التقريبي: ${avg == null ? 'غير متوفر بعد' : '${avg.toStringAsFixed(2)} / 20'}
الغياب غير المبرر: ${widget.data.totalUnjustifiedDisplay.toStringAsFixed(0)} ساعة
الغياب المبرر: ${widget.data.justifiedHours.toStringAsFixed(0)} ساعة
التأخرات: ${widget.data.tardinessCount}
التقارير التأديبية: ${widget.data.totalReports}
موجه للإدارة: ${widget.data.referredToAdmin ? 'نعم' : 'لا'}
النقط:
${gradeLines.isEmpty ? 'لم تُنشر نقط بعد' : gradeLines}
ملاحظات هيئة التدريس (بدون أسماء):
${remLines.isEmpty ? 'لا توجد ملاحظات مسجلة حالياً' : remLines}
آخر الإشعارات:
${notifLines.isEmpty ? 'لا توجد إشعارات' : notifLines}
''';
  }

  ({String text, bool suggestAppointment}) _offlineMentorReply(String q) {
    final l = q.toLowerCase();
    final avg = widget.data.averageGrade;
    final abs = widget.data.totalUnjustifiedDisplay;
    final name = widget.studentName;

    if (l.contains('موعد') || l.contains('إدارة') || l.contains('ادارة') || l.contains('حراسة')) {
      return (
        text:
            '📅 يمكنك حجز موعد مباشر مع الحراسة العامة أو الإدارة التربوية في ثوانٍ، واختيار الفترة الشاغرة المناسبة لك عبر الضغط على الزر أدناه.',
        suggestAppointment: true,
      );
    }
    if (l.contains('غياب') || l.contains('تأخر') || l.contains('حضور')) {
      return (
        text: '⏰ نصيحة المربي بخصوص المواظبة ($name):\n'
            'ساعات الغياب غير المبرر الحالية: ${abs.toStringAsFixed(0)} س | التأخرات: ${widget.data.tardinessCount}.\n\n'
            '1️⃣ تحدّث مع $name بهدوء لمعرفة سبب التغيب دون لوم قاسٍ.\n'
            '2️⃣ جهّزا المحفظة ليلاً مع تنظيم وقت النوم.\n'
            '3️⃣ ذكّر $name أن الحضور المنتظم هو مفتاح التفوق والتوجيه الجيد!\n'
            '${abs >= 4 ? '4️⃣ نظراً لتراكم الغياب، يُستحسن حجز موعد مع الحراسة العامة لتسوية الوضعية.' : ''}',
        suggestAppointment: widget.data.needsAdminAppointment || abs >= 4,
      );
    }
    if (l.contains('توجيه') || l.contains('شعبة') || l.contains('مسلك') || l.contains('مستقبل')) {
      return (
        text: '🧭 استشارة التوجيه التربوي لـ $name:\n'
            '• اختيار الشعبة يعتمد على تقاطع 3 عناصر: الميول الشخصية + نقط المواد الأساسية + المشروع المهني.\n'
            '• حافظوا على معدل جيد في اللغات والرياضيات والعلوم لأنها تفتح أكبر عدد من الآفاق (الطب، الهندسة، المدارس العليا، الاقتصاد...).\n'
            '${avg != null ? '• المعدل التقريبي الحالي: ${avg.toStringAsFixed(2)}/20.' : ''}',
        suggestAppointment: false,
      );
    }
    if (l.contains('برنامج') || l.contains('مراجع') || l.contains('جدول')) {
      return (
        text: '📅 برنامج مراجعة منزلي بسيط لـ $name:\n'
            '• 45 دقيقة: إنجاز التمارين اليومية مع استراحة 10 دقائق.\n'
            '• 30 دقيقة: تقوية المادة الأقل نقطة بتمارين قصيرة ومتدرجة.\n'
            '• 20 دقيقة: قراءة حرة أو مراجعة دروس الغد.\n'
            '💡 الاستمرارية يومياً أهم بكثير من المذاكرة المكثفة ليلة الفرض!',
        suggestAppointment: false,
      );
    }
    if (l.contains('تحليل') || l.contains('نقط') || l.contains('مستوى')) {
      if (avg == null) {
        return (
          text:
              '📊 لم تُنشر نقط الفروض بعد لـ $name. فور نشر النقط من الإدارة أو من ورقة تنقيط الأستاذ سأقدم لك تحليلاً دقيقاً لكل مادة وخطة توجيه مناسبة!',
          suggestAppointment: widget.data.needsAdminAppointment,
        );
      }
      final sorted = widget.data.grades
          .where((g) =>
              (int.tryParse('${g['exam_number'] ?? 1}') ?? 1) > 0 &&
              double.tryParse('${g['note']}'.replaceAll(',', '.')) != null)
          .toList()
        ..sort((a, b) =>
            (double.tryParse('${a['note']}'.replaceAll(',', '.')) ?? 0).compareTo(
                double.tryParse('${b['note']}'.replaceAll(',', '.')) ?? 0));
      final weak = sorted.isNotEmpty ? sorted.first : null;
      final strong = sorted.isNotEmpty ? sorted.last : null;
      return (
        text: '📊 تحليل مسار $name:\n'
            '• المعدل العام التقريبي: ${avg.toStringAsFixed(2)} / 20\n'
            '${strong != null ? '• نقطة القوة: ${strong['subject']} (${strong['note']}/20) 👏\n' : ''}'
            '${weak != null ? '• مادة تحتاج دعماً: ${weak['subject']} (${weak['note']}/20)\n' : ''}'
            '• الغياب غير المبرر: ${abs.toStringAsFixed(0)} س\n\n'
            '✅ الخطوة القادمة: تثبيت التفوق في نقطة القوة وتخصيص 20 دقيقة إضافية يومياً للمادة التي تحتاج دعماً.',
        suggestAppointment: widget.data.needsAdminAppointment,
      );
    }
    return (
      text: '🤝 أنا هنا دائماً لدعمك يا ولي أمر $name!\n'
          'اسألني عن: تحليل النقط، التوجيه المدرسي، برنامج مراجعة يومي، نصيحة بخصوص الغياب، أو حجز موعد مع الإدارة.',
      suggestAppointment: widget.data.needsAdminAppointment,
    );
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send(String raw) async {
    final q = raw.trim();
    if (q.isEmpty || _thinking) return;
    _ctrl.clear();
    setState(() {
      _messages.add(_MentorMessage(role: 'user', text: q));
      _thinking = true;
    });
    _scrollDown();

    String rawReply;
    bool suggestAppt = false;
    try {
      final prompt = '''
أنت "المربي الذكي"، أستاذ ومربي ومستشار توجيه مدرسي مغربي ودود تتحدث مع ولي أمر التلميذ(ة) ${widget.studentName}.
قواعد صارمة:
- اقرأ معطيات النقط والغيابات والإشعارات أدناه وقدم تحليلاً تربوياً ونصائح للمواكبة الدراسية والتوجيه.
- لا تذكر أي اسم أستاذ أبداً.
- إذا كان الغياب مرتفعاً (≥ 4 ساعات) أو التلميذ موجه للإدارة أو طلب الولي زيارة/موعداً، أضف في نهاية ردك الوسم: [[NAVIGATE:appointments]]
- إذا أبلغ الولي عن خطأ تقني أو اقترح ميزة جديدة للتطبيق، أضف الوسم: [[FEEDBACK:bug|ملخص]] أو [[FEEDBACK:feature|ملخص]] وأخبره أن طلبه أُرسل لفريق التطوير.

معطيات التلميذ الحقيقية:
${_studentContextSummary()}

سؤال ولي الأمر:
$q
''';
      rawReply = await CloudAiService.generateText(prompt, temperature: 0.45);
      suggestAppt =
          rawReply.contains('[[NAVIGATE:appointments]]') ||
              widget.data.needsAdminAppointment;
    } catch (_) {
      final off = _offlineMentorReply(q);
      rawReply = off.text;
      suggestAppt = off.suggestAppointment;
    }

    // حلقة التطوير الذاتي (إرسال تلقائي للملاحظات والأخطاء إلى developer_feedback)
    final fb = DeveloperFeedbackService.detectFeedback(
      userMessage: q,
      aiReply: rawReply,
    );
    String cleanReply = DeveloperFeedbackService.stripTags(rawReply);
    if (fb != null) {
      unawaited(DeveloperFeedbackService.submit(
        type: fb.type,
        message: q,
        aiSummary: fb.summary,
        schoolCode: widget.schoolCode,
        userRole: 'parent',
      ));
      if (!cleanReply.contains('فريق التطوير')) {
        cleanReply =
            '$cleanReply\n\n📩 تم إرسال ملاحظتك/طلبك تلقائياً إلى فريق التطوير لدراستها وتحسين التطبيق.';
      }
    }

    if (mounted) {
      setState(() {
        _messages.add(_MentorMessage(
          role: 'bot',
          text: cleanReply.trim(),
          showAppointmentAction: suggestAppt,
        ));
        _thinking = false;
      });
      _scrollDown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const chips = [
      'تحليل النقط والغياب',
      'استشارة التوجيه المدرسي',
      'برنامج مراجعة منزلي',
      'حجز موعد مع الإدارة',
    ];

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          color: isDark ? const Color(0xFF0F2929) : const Color(0xFFCCFBF1),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 20,
                backgroundColor: Color(0xFF0F766E),
                child: Icon(Icons.psychology, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'المربي الذكي — أستاذ ومستشار توجيه',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: isDark ? Colors.white : const Color(0xFF115E59),
                      ),
                    ),
                    Text(
                      'يقرأ النقط والغيابات والإشعارات ويواكب مسار ${widget.studentName} 🌟',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white70 : const Color(0xFF0F766E),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: chips
                  .map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ActionChip(
                        label: Text(c, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => _send(c),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _messages.length,
            itemBuilder: (_, i) {
              final m = _messages[i];
              final isUser = m.role == 'user';
              return Align(
                alignment:
                    isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser
                        ? const Color(0xFF0F766E)
                        : (isDark ? const Color(0xFF1E293B) : Colors.white),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.text,
                        style: TextStyle(
                          color: isUser
                              ? Colors.white
                              : (isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A)),
                          fontSize: 13.5,
                          height: 1.5,
                        ),
                      ),
                      if (!isUser &&
                          m.showAppointmentAction &&
                          widget.onNavigateToAppointments != null) ...[
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFF59E0B),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                          ),
                          onPressed: widget.onNavigateToAppointments,
                          icon: const Icon(Icons.calendar_month, size: 17),
                          label: const Text(
                            'احجز موعداً مع الإدارة / الحراسة العامة',
                            style: TextStyle(fontSize: 12),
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
        if (_thinking) const LinearProgressIndicator(minHeight: 2),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: _send,
                    decoration: InputDecoration(
                      hintText: 'اسأل المربي الذكي أو اقترح تحسيناً...',
                      filled: true,
                      fillColor:
                          isDark ? const Color(0xFF1E293B) : Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    padding: const EdgeInsets.all(12),
                  ),
                  onPressed: () => _send(_ctrl.text),
                  icon: const Icon(Icons.send, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
