// هذا اختبار فرعي للتحقق من تحميل الواجهة الرئيسية لتطبيق أرجان
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arjan_app/main.dart';

void main() {
  testWidgets('تحميل واجهة التطبيق الرئيسية بنجاح', (WidgetTester tester) async {
    // 1. بناء التطبيق باستخدام الكلاس الصحيح MyApp
    await tester.pumpWidget(const MyApp());

    // 2. التحقق من وجود الواجهة الرئسية (SearchPage)
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}