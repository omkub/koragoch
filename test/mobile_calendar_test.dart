import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/mobile_calendar.dart';
import 'package:school_leave_app/screens/mobile_v2/widgets/m_month_grid.dart';

void main() {
  test('ใบลาหลายวันลงทุกวัน ข้ามเดือนได้ และไม่รวมใบที่ไม่อนุมัติ', () {
    final days = leavesByDay([
      {'startDate': '31/12/2569', 'endDate': '02/01/2570', 'status': 'รอพิจารณา'},
      {'startDate': '01/01/2570', 'endDate': '01/01/2570', 'status': 'ส่งใบแล้ว'},
      {'startDate': '01/01/2570', 'endDate': '01/01/2570', 'status': 'ยังไม่ส่ง'},
      {'startDate': '', 'endDate': '', 'status': 'รอพิจารณา'},
    ]);
    expect(days.keys.toSet(), {'2026-12-31', '2027-01-01', '2027-01-02'});
    expect(days['2027-01-01']!.length, 2);
  });

  test('วันสิ้นสุดก่อนวันเริ่ม นับแค่วันเริ่ม', () {
    final days = leavesByDay([
      {'startDate': '05/01/2570', 'endDate': '01/01/2570', 'status': 'รอพิจารณา'},
    ]);
    expect(days.keys, ['2027-01-05']);
  });

  test('วันหยุดพิเศษเป็นวันหยุด วันทำงานพิเศษไม่ใช่', () {
    final sat = DateTime(2027, 1, 2), mon = DateTime(2027, 1, 4);
    expect(isDayOff(sat, {}, {}), isTrue);
    expect(isDayOff(sat, {}, {'2027-01-02'}), isFalse);
    expect(isDayOff(mon, {}, {}), isFalse);
    expect(isDayOff(mon, {'2027-01-04'}, {}), isTrue);
  });
}
