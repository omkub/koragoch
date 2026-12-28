import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/leave_usage.dart';

Map<String, dynamic> _leave(String type, num days, String start,
        [String status = 'ส่งใบแล้ว']) =>
    {
      'leaveType': type,
      'totalDays': days,
      'startDate': start,
      'status': status,
    };

void main() {
  test('นับตามปีงบของวันเริ่มลา และรวมทุกประเภท', () {
    final u = LeaveUsage.of([
      _leave('ลาป่วย', 2, '06/12/2569'),
      _leave('ลาป่วย', 0.5, '10/01/2570', 'รอพิจารณา'),
      _leave('ลากิจส่วนตัว', 1, '01/10/2569'),
      _leave('ลาพักผ่อน', 3, '05/02/2570'),
      _leave('ลาป่วย', 4, '30/09/2569'), // ปีงบ 2569
    ], '2570');
    expect(u.sick, 2.5);
    expect(u.personal, 1);
    expect(u.total, 6.5);
  });

  test('ไม่นับใบที่ไม่อนุมัติ / ถูกส่งกลับ / ยกเลิก', () {
    final u = LeaveUsage.of([
      _leave('ลาป่วย', 1, '06/12/2569', 'ยังไม่ส่ง'),
      _leave('ลาป่วย', 1, '07/12/2569', 'ไม่อนุญาต'),
      _leave('ลาป่วย', 1, '08/12/2569', 'ยกเลิก'),
    ], '2570');
    expect(u.total, 0);
  });
}
