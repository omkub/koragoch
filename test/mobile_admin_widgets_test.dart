import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:school_leave_app/screens/mobile_v2/menu_access.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_more_screen.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_nav.dart';
import 'package:school_leave_app/screens/mobile_v2/widgets/m_action_sheet.dart';
import 'package:school_leave_app/screens/mobile_v2/widgets/m_person_card.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<void> pumpMenu(WidgetTester t, String role, List<int> menus,
      {bool personal = false}) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final access =
        MenuAccess(currentUser: 'ทดสอบ', userRole: role, allowed: menus);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MobileMoreScreen(
          access: access,
          navTabs: mobileNavTabs(access, personalView: personal),
          personalView: personal,
          onGoTab: (_) {},
          onSwitchView: () {},
        ),
      ),
    ));
  }

  testWidgets('แอดมินเห็นผู้ใช้งานและข้อมูลพื้นฐาน ไม่มีนำเข้าข้อมูล',
      (t) async {
    await pumpMenu(t, 'ผู้ดูแลระบบ', [0, 1, 2, 3, 4, 5, 7, 8, 9, -1]);
    expect(find.text('ผู้ใช้งาน'), findsOneWidget);
    expect(find.text('ข้อมูลพื้นฐาน'), findsOneWidget);
    expect(find.textContaining('นำเข้า'), findsNothing);
    expect(find.text('ผู้ใช้และตั้งค่าระบบ'), findsNothing);
  });

  testWidgets('ครู และแอดมินในมุมมองครู ไม่เห็นเมนูจัดการ', (t) async {
    await pumpMenu(t, 'ครู', [2, 3, 8, 9, -1]);
    expect(find.text('ผู้ใช้งาน'), findsNothing);
    expect(find.text('ข้อมูลพื้นฐาน'), findsNothing);
    await pumpMenu(t, 'ผู้ดูแลระบบ', [0, 1, 2, 3, 4, 5, 7, 8, 9, -1],
        personal: true);
    expect(find.text('ผู้ใช้งาน'), findsNothing);
    expect(find.text('ข้อมูลพื้นฐาน'), findsNothing);
  });

  testWidgets('แผ่นคำสั่ง: ลบอยู่ท้ายสุดเสมอ และคืนค่าที่เลือก', (t) async {
    String? picked;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => picked = await showMActions(c,
              title: 'นางมาลี',
              actions: const [
                MAction('delete', 'ลบข้อมูล', Icons.delete, danger: true),
                MAction('edit', 'แก้ไข', Icons.edit),
              ]),
          child: const Text('เปิด'),
        ),
      ),
    ));
    await t.tap(find.text('เปิด'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('ลบข้อมูล')).dy,
        greaterThan(t.getTopLeft(find.text('แก้ไข')).dy));
    await t.tap(find.text('แก้ไข'));
    await t.pumpAndSettle();
    expect(picked, 'edit');
  });

  testWidgets('การ์ดบุคคล: ข้ามบรรทัดว่าง ชื่อยาวไม่ล้นจอ 320', (t) async {
    t.view.physicalSize = const Size(320, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MPersonCard(
          name: 'นางสาวชื่อยาวมากเป็นพิเศษ นามสกุลยาวมากเป็นพิเศษเช่นกัน',
          details: const ['ครู · ภาษาไทย', ' '],
          onTap: () {},
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    expect(find.text(' '), findsNothing);
  });
}
