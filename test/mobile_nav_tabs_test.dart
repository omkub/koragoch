import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/leave_actions.dart';
import 'package:school_leave_app/screens/mobile_v2/menu_access.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_nav.dart';

MenuAccess _access(String role, List<int> menus) =>
    MenuAccess(currentUser: 'ทดสอบ', userRole: role, allowed: menus);

void main() {
  group('เมนูล่างแบบใหม่', () {
    final admin = _access('ผู้ดูแลระบบ', [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, -1]);

    test('แอดมิน', () {
      expect(mobileNavTabs(admin), [
        MobileTab.summary,
        MobileTab.approve,
        MobileTab.report,
        MobileTab.manage,
      ]);
    });

    test('แอดมินสลับมามุมมองครู', () {
      expect(mobileNavTabs(admin, personalView: true), [
        MobileTab.leave,
        MobileTab.history,
        MobileTab.calendar,
        MobileTab.more,
      ]);
    });

    test('ผู้บริหารไม่มีปุ่มอนุมัติ', () {
      final tabs = mobileNavTabs(_access('ผู้บริหาร', [0, 1, 2, 3, 9, -1]));
      expect(tabs, [
        MobileTab.summary,
        MobileTab.leave,
        MobileTab.report,
        MobileTab.more,
      ]);
    });

    test('ครูไม่มีสิทธิ์ปฏิทิน = ไม่เห็นปุ่มปฏิทิน', () {
      expect(mobileNavTabs(_access('ครู', [2, 3, 9, -1])),
          [MobileTab.leave, MobileTab.history, MobileTab.more]);
    });

    test('ไม่มีสิทธิ์อะไรเลยยังมีเมนูเพิ่มเติม (ออกจากระบบได้)', () {
      expect(mobileNavTabs(_access('ครู', [-1])), [MobileTab.more]);
    });
  });

  test('คำบนป้ายสถานะ', () {
    expect(LeaveStatus.label('ส่งใบแล้ว'), 'อนุมัติแล้ว');
    expect(LeaveStatus.label('ยังไม่ส่ง'), 'ไม่อนุมัติ');
    expect(LeaveStatus.label('ไม่อนุญาต'), 'ไม่อนุมัติ');
    expect(LeaveStatus.label('รอพิจารณา'), 'รอพิจารณา');
    expect(LeaveStatus.label('ยกเลิก'), 'ยกเลิก');
  });
}
