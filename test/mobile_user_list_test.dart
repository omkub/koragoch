import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/personnel_data.dart';
import 'package:school_leave_app/screens/mobile_v2/user_list_data.dart';

void main() {
  final users = <Person>[
    {'id_user': 1, 'fullName': 'ครูทั่วไป', 'username': 'Kru1'},
    {'id_user': 2, 'fullName': 'แอดมิน', 'permission': 'ผู้ดูแลระบบ'},
    {'id_user': 3, 'fullName': 'รอง', 'position': 'รองผู้อำนวยการโรงเรียน'},
    {'id_user': 4, 'fullName': 'ผอ', 'ตำแหน่งงานบริหาร': 'ผู้อำนวยการโรงเรียน'},
    {
      'id_user': 5,
      'fullName': 'เกษียณ',
      'employment_status': 'retired',
      'left_date': '2020-10-01'
    },
    {
      'id_user': 6,
      'fullName': 'ย้ายล่วงหน้า',
      'employment_status': 'transferred',
      'left_date': '2099-10-01',
      'academicStanding': 'ชำนาญการ',
      'ตำแหน่งงานบริหาร': 'ไม่มีตำแหน่งบริหาร'
    },
  ];
  List<Object?> ids(UserFilter f, {Set<String> w = const {}, String q = ''}) =>
      visibleUsers(users, filter: f, waiting: w, query: q)
          .map((u) => u['id_user'])
          .toList();

  test('เรียง ผอ. → รอง → แอดมิน → วิทยฐานะ → ทั่วไป', () {
    expect(ids(UserFilter.active), [4, 3, 2, 6, 1]);
  });

  test('คนแจ้งลืมรหัสขึ้นบนสุด และกรองดูเฉพาะได้', () {
    expect(ids(UserFilter.active, w: {'1'}).first, 1);
    expect(ids(UserFilter.reset, w: {'1'}), [1]);
  });

  test('พ้นสภาพแยกจากรายชื่อปกติ ตั้งล่วงหน้ายังปฏิบัติงานอยู่', () {
    expect(ids(UserFilter.inactive), [5]);
    expect(leaveScheduled(users[5]), isTrue);
    expect(employmentText(users[5]), startsWith('ย้าย มีผล 1'));
    expect(employmentText(users[4]), startsWith('เกษียณ 1'));
    expect(employmentText(users[0]), '');
  });

  test('ค้นหาชื่อผู้ใช้ไม่สนตัวพิมพ์', () {
    expect(ids(UserFilter.active, q: ' kRU1 '), [1]);
  });

  test('บัญชีส่วนกลางเห็นเฉพาะส่วนกลาง', () {
    final all = <Person>[
      {'id_user': 9, 'is_super_admin': true},
      ...users
    ];
    expect(schoolUsers(all, superAdmin: false).length, users.length);
    expect(schoolUsers(all, superAdmin: true).length, users.length + 1);
  });
}
