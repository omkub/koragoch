import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/login_screen.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_login_gate.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_login_screen.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_login_service.dart';
import 'package:school_leave_app/screens/mobile_v2/widgets/m_login_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpGate(WidgetTester tester, double width, bool? oldUi) async {
    SharedPreferences.setMockInitialValues(
        {if (oldUi != null) 'schoolMobileUiOld': oldUi});
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: LoginGate()));
    await tester.pumpAndSettle();
  }

  testWidgets('โรงเรียนที่ใช้แบบใหม่ บนจอแคบ = หน้าล็อกอินใหม่', (t) async {
    await pumpGate(t, 390, false);
    expect(find.byType(MobileLoginScreen), findsOneWidget);
    // เริ่มที่เลขบัตร ยังไม่ถามรหัสผ่าน
    expect(find.text('เลขประจำตัวประชาชน 13 หลัก'), findsOneWidget);
    expect(find.text('รหัสผ่าน'), findsNothing);
    await t.tap(find.text('ชื่อผู้ใช้งาน'));
    await t.pumpAndSettle();
    expect(find.text('รหัสผ่าน'), findsOneWidget);
  });

  testWidgets('แบบเดิม / ยังไม่เคยล็อกอิน / จอ PC = หน้าล็อกอินเดิม', (t) async {
    for (final (width, oldUi) in [(800.0, true), (800.0, null), (1300.0, false)]) {
      await pumpGate(t, width, oldUi);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(MobileLoginScreen), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  test('ตรวจที่กรอกก่อนส่ง', () {
    String? check(bool citizen, String id, [String pass = '', bool need = false]) =>
        checkLoginInput(
            citizen: citizen, identifier: id, password: pass, needPassword: need);
    expect(check(false, 'somying'), isNotNull);
    expect(check(false, 'somying', 'abc'), isNull);
    expect(check(true, ''), 'กรอกเลขบัตรประชาชน');
    expect(check(true, '123'), contains('13 หลัก'));
    expect(check(true, '1101700203451'), contains('ไม่ถูกต้อง'));
    expect(check(true, '1-1017-00203-45-0'), isNull);
    expect(check(true, '1101700203450', '', true), 'กรอกรหัสผ่าน');
  });

  test('สิทธิ์: ผู้ดูแลระบบมาก่อน และชื่อที่โรงเรียนตั้งเองใช้ได้', () {
    expect(effectiveRole(['ครู', 'ผู้ดูแลระบบ']), 'ผู้ดูแลระบบ');
    expect(effectiveRole([null, ' ธุรการ ']), 'ธุรการ');
    expect(effectiveRole([null, '']), 'ครู');
  });

  test('รหัสผ่านใหม่', () {
    expect(checkNewPassword('12345', '12345'), isNotNull);
    expect(checkNewPassword('123456', '123457'), isNotNull);
    expect(checkNewPassword('123456', '123456'), isNull);
  });
}
