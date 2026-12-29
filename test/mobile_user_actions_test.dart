import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_user_actions.dart';
import 'package:school_leave_app/screens/mobile_v2/personnel_data.dart';
import 'package:school_leave_app/screens/mobile_v2/user_list_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final user = <String, dynamic>{'id_user': 4, 'fullName': 'นางมาลี'};

  Future<void> pump(WidgetTester t, void Function(BuildContext) go,
      {String me = 'แอดมิน'}) async {
    SharedPreferences.setMockInitialValues({'currentUser': me});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => go(c), child: const Text('เปิด'))))));
    await t.tap(find.text('เปิด'));
    await t.pumpAndSettle();
  }

  void open(BuildContext c, {Person? request, Person? u, bool Function()? edited}) =>
      openUserActions(c, u ?? user, request,
          onEdit: (_, __) async => edited?.call() ?? false);

  testWidgets('มีครบทุกคำสั่ง ลบอยู่ท้ายสุด ไม่มีคำขอ = ไม่มีปุ่มอนุมัติ',
      (t) async {
    await pump(t, open);
    for (final s in ['แก้ไขข้อมูล', 'ดูรหัสผ่าน', 'ลบผู้ใช้']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.textContaining('พ้นสภาพ'), findsOneWidget);
    expect(find.text('อนุมัติลืมรหัสผ่าน'), findsNothing);
    expect(t.getTopLeft(find.text('ลบผู้ใช้')).dy,
        greaterThan(t.getTopLeft(find.text('ดูรหัสผ่าน')).dy));
  });

  testWidgets('ลบบัญชีตัวเองไม่ได้', (t) async {
    await pump(t, open, me: 'นางมาลี');
    expect(find.text('แก้ไขข้อมูล'), findsOneWidget);
    expect(find.text('ลบผู้ใช้'), findsNothing);
  });

  testWidgets('ไม่มีเลขบัตร = อนุมัติไม่ได้ พาไปหน้าแก้ไขแทน', (t) async {
    var edited = false;
    await pump(
        t,
        (c) => open(c,
            request: {'request_id': 1, 'has_citizen_id': false},
            edited: () => edited = true));
    await t.tap(find.text('อนุมัติลืมรหัสผ่าน'));
    await t.pumpAndSettle();
    expect(find.text('ยังไม่มีเลขบัตรประชาชน'), findsOneWidget);
    await t.tap(find.text('ไปกรอกเลขบัตร'));
    await t.pumpAndSettle();
    expect(edited, isTrue);
  });

  testWidgets('ดูรหัสผ่านต้องกรอกรหัสของตัวเองก่อน', (t) async {
    await pump(t, open);
    await t.tap(find.text('ดูรหัสผ่าน'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'ดูรหัสผ่าน'));
    await t.pump();
    expect(find.text('กรุณากรอกรหัสผ่านของคุณ'), findsOneWidget);
  });

  testWidgets('แผ่นสถานะ: เตือนเมื่อเป็นบัญชีตัวเอง และคืนค่าที่เลือก',
      (t) async {
    StatusChange? got;
    await pump(t, (c) async {
      got = await showStatusSheet(c, user, isSelf: true);
    });
    expect(find.textContaining('บัญชีของคุณเอง'), findsNothing);
    await t.tap(find.text('เกษียณ'));
    await t.pumpAndSettle();
    expect(find.textContaining('บัญชีของคุณเอง'), findsOneWidget);
    await t.ensureVisible(find.text('บันทึกสถานะ'));
    await t.tap(find.text('บันทึกสถานะ'));
    await t.pumpAndSettle();
    expect(got?.status, 'retired');
  });

  test('ค่าที่บันทึก: กลับมาปฏิบัติงานล้างวันที่ ตั้งล่วงหน้ายังทำงานอยู่', () {
    final back = StatusChange('active', DateTime(2020));
    expect(back.toRow(), {'employment_status': 'active', 'left_date': null});
    final future = StatusChange('transferred', DateTime(2099, 10, 1));
    expect(future.later, isTrue);
    expect(future.toRow()['left_date'], '2099-10-01');
    expect(future.doneText('ก'), contains('จะเป็น ย้าย'));
    expect(StatusChange('retired', DateTime(2020)).later, isFalse);
  });
}
