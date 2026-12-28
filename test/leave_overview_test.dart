import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/leave_overview.dart';

Map<String, dynamic> _l(int user, String type, String start, String end,
        String status, [String? at]) =>
    {
      'id_user': user,
      'leaveType': type,
      'startDate': start,
      'endDate': end,
      'status': status,
      'timestamp': at,
    };

void main() {
  final leaves = [
    _l(1, 'ลาป่วย', '27/12/2569', '29/12/2569', 'ส่งใบแล้ว'),
    _l(1, 'ลากิจส่วนตัว', '28/12/2569', '28/12/2569', 'รอพิจารณา', '2026-12-27T10:00:00Z'),
    _l(2, 'ลาคลอดบุตร', '01/12/2569', '28/02/2570', 'ส่งใบแล้ว'),
    _l(3, 'ลาพักผ่อน', '05/01/2570', '05/01/2570', 'รอพิจารณา', '2026-12-20T10:00:00Z'),
    _l(4, 'ลาป่วย', '28/12/2569', '28/12/2569', 'ยังไม่ส่ง'),
    _l(5, 'ลาป่วย', '10/05/2569', '10/05/2569', 'รอพิจารณา'), // รอบก่อน
  ];
  const round = {'startDate': '01/10/2569', 'endDate': '31/03/2570'};
  final today = DateTime(2026, 12, 28, 14);

  test('นับในรอบปีงบ ไม่รวมใบที่ไม่อนุมัติ', () {
    final d = LeaveOverview.of(leaves, round: round, today: today);
    expect([d.approved, d.sick, d.personal, d.maternity, d.other],
        [2, 1, 1, 1, 1]);
    expect(d.total, 4);
  });

  test('คนลาวันนี้นับคนละครั้ง', () {
    final d = LeaveOverview.of(leaves, round: round, today: today);
    expect(d.onLeaveToday, 2);
  });

  test('คิวรออนุมัติรวมทุกรอบ ยื่นก่อนอยู่ก่อน', () {
    final d = LeaveOverview.of(leaves, round: round, today: today);
    expect(d.pending.map((l) => l['id_user']), [3, 1, 5]);
  });

  test('ไม่มีรอบปีงบ = นับทุกใบ', () {
    expect(LeaveOverview.of(leaves, today: today).sick, 2);
  });
}
