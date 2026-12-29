import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/personnel_data.dart';

void main() {
  final people = <Person>[
    {'fullName': 'ก ครูไทย', 'department': 'ภาษาไทย', 'position': 'ครู'},
    {
      'fullName': 'ข เชี่ยวชาญ',
      'department': 'ภาษาไทย',
      'position': 'ครู',
      'academicStanding': 'เชี่ยวชาญ'
    },
    {
      'fullName': 'ค ผอ',
      'department': 'ฝ่ายบริหาร',
      'position': 'ผู้อำนวยการโรงเรียน',
      'ตำแหน่งงานบริหาร': 'ผู้อำนวยการโรงเรียน'
    },
    {'fullName': 'ง ไม่ระบุ', 'department': '---เลือก---'},
  ];

  test('จัดกลุ่มตามลำดับกลาง และเรียงวิทยฐานะในกลุ่ม', () {
    final g = groupPeople(people);
    expect(g.keys, ['ฝ่ายบริหาร', 'ภาษาไทย', 'อื่นๆ']);
    expect(g['ภาษาไทย']!.map((u) => u['fullName']), ['ข เชี่ยวชาญ', 'ก ครูไทย']);
  });

  test('กรองกลุ่มสาระพร้อมค้นหา', () {
    expect(groupPeople(people, group: 'ภาษาไทย', query: 'ผอ'), isEmpty);
    expect(groupPeople(people, query: ' ผู้อำนวยการ ').keys, ['ฝ่ายบริหาร']);
  });

  test('บัญชีกลางไม่ใช่คน แต่ครูที่มีสิทธิ์ผู้ดูแลยังแสดง', () {
    expect(
        realPeople([
          {'fullName': 'ผู้ดูแลระบบ'},
          {'fullName': 'ครูแอดมิน', 'role': 'ผู้ดูแลระบบ'},
        ]).map((u) => u['fullName']),
        ['ครูแอดมิน']);
  });

  test('ค่าที่แปลว่าไม่มี ไม่ขึ้นบนการ์ด', () {
    expect(adminRoleOf({'ตำแหน่งงานบริหาร': 'ไม่มีตำแหน่งบริหาร'}), '');
    expect(adminRoleOf({'ตำแหน่งงานบริหาร': '---เลือก---'}), '');
    expect(academicLabel({'academicStanding': 'ไม่มีวิทยฐานะ'}), '');
  });

  test('ทำเนียบ: เปลี่ยน ผอ. กลางปีงบเห็นทั้งสองคน คนพ้นสภาพยังอยู่', () {
    final users = <Person>[
      {
        'fullName': 'รอง',
        'adminPositionHistory': [
          {'role': 'รองผู้อำนวยการ', 'start': null, 'end': null}
        ]
      },
      {
        'fullName': 'คนเดิม',
        'employment_status': 'retired',
        'left_date': '2026-10-26',
        'adminPositionHistory': [
          {'role': 'ผู้อำนวยการ', 'start': null, 'end': '2026-10-26'}
        ]
      },
      {
        'fullName': 'คนใหม่',
        'adminPositionHistory': [
          {'role': 'ผู้อำนวยการ', 'start': '2026-10-26', 'end': null}
        ]
      },
    ];
    final r = rosterFor(users, 2570);
    expect(r.keys, ['ผู้อำนวยการ', 'รองผู้อำนวยการ']);
    expect(r['ผู้อำนวยการ']!.map((e) => e.name), ['คนเดิม', 'คนใหม่']);
    expect(r['ผู้อำนวยการ']!.first.period, startsWith('ถึง 25'));
    expect(r['ผู้อำนวยการ']!.last.period, startsWith('ตั้งแต่ 26'));
    expect(r['รองผู้อำนวยการ']!.single.period, '');
    expect(rosterFor(users, 2569)['ผู้อำนวยการ']!.single.name, 'คนเดิม');
  });
}
