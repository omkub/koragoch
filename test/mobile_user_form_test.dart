import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/user_form_data.dart';

class FakeStore implements UserStore {
  final log = <String>[];
  final rows = <Map<String, dynamic>>[];
  bool hasHistory = true;
  bool loginFails = false;
  bool updateFails = false;
  bool citizenFails = false;
  bool taken = false;

  @override
  Future<({int? id, String? loginError})> add(row, password) async {
    log.add('add');
    rows.add(row);
    return (id: 7, loginError: loginFails ? 'x' : null);
  }

  @override
  Future<void> createLogin(id, password) async => log.add('login $id');
  @override
  Future<bool> usernameTaken(username, exceptId) async => taken;
  @override
  Future<void> update(id, row) async {
    if (updateFails) throw Exception('ล่ม');
    log.add('update');
    rows.add(row);
  }

  @override
  Future<bool> assignAdminRole(id, role, from, replace) async {
    log.add('assign $role');
    return hasHistory;
  }

  @override
  Future<void> saveCitizen(id, value) async {
    if (citizenFails) throw Exception('เลขซ้ำ');
    log.add('citizen $value');
  }

  @override
  Future<void> deletePhoto(url) async => log.add('photo $url');
}

UserForm existing() => UserForm.of({
      'id_user': 4,
      'fullName': 'มาลี',
      'username': 'malee',
      'position': 'ครู',
      'department': 'คณิตศาสตร์',
      'role': 'ครู',
      'profileImage': 'old',
      'ตำแหน่งงานบริหาร': 'รองผู้อำนวยการ',
    });

UserForm fresh() => UserForm()
  ..name = 'ใหม่'
  ..username = 'new1'
  ..password = '123456'
  ..position = 'ครู'
  ..department = 'ภาษาไทย';

void main() {
  test('แก้ไขธรรมดา: ไม่แตะตำแหน่งบริหาร รหัสผ่าน เลขบัตร และรูป', () async {
    final s = FakeStore();
    await saveUserForm(existing()..phone = '08', s);
    expect(s.log, ['update']);
    expect(s.rows.single.containsKey('ตำแหน่งงานบริหาร'), isFalse);
    expect(s.rows.single.containsKey('password'), isFalse);
    expect(s.rows.single.containsKey('academicStanding'), isFalse);
  });

  test('เปลี่ยนตำแหน่ง: บันทึกประวัติก่อนแก้ทะเบียน และไม่เขียนทับทะเบียน',
      () async {
    final s = FakeStore();
    await saveUserForm(existing()..adminRole = 'ผู้อำนวยการ', s);
    expect(s.log, ['assign ผู้อำนวยการ', 'update']);
    expect(s.rows.single.containsKey('ตำแหน่งงานบริหาร'), isFalse);
  });

  test('พ้นตำแหน่ง และฐานข้อมูลที่ไม่มีระบบประวัติ = เขียนทะเบียนแทน', () async {
    final s = FakeStore()..hasHistory = false;
    await saveUserForm(existing()..adminRole = '', s);
    expect(s.log.first, 'assign ไม่มีตำแหน่งบริหาร');
    expect(s.rows.first, {'ตำแหน่งงานบริหาร': 'ไม่มีตำแหน่งบริหาร'});
  });

  test('คนใหม่: สร้างโดยไม่มีตำแหน่งบริหาร แล้วค่อยบันทึกตำแหน่ง', () async {
    final s = FakeStore();
    await saveUserForm(
        fresh()
          ..adminRole = 'ผู้อำนวยการ'
          ..citizen = '1-1017-00203-45-0',
        s);
    expect(s.log, ['add', 'assign ผู้อำนวยการ', 'citizen 1101700203450']);
    expect(s.rows.single.containsKey('ตำแหน่งงานบริหาร'), isFalse);
  });

  test('คนใหม่ เลขบัตรไม่ผ่าน: กดซ้ำไม่สร้างคนซ้ำ', () async {
    final s = FakeStore()..citizenFails = true;
    final f = fresh()
      ..adminRole = 'ผู้อำนวยการ'
      ..citizen = '1101700203450';
    await expectLater(saveUserForm(f, s), throwsA(isA<Exception>()));
    s.citizenFails = false;
    await saveUserForm(f, s);
    expect(s.log.where((l) => l == 'add').length, 1);
    expect(s.log.where((l) => l.startsWith('assign')).length, 1);
    expect(s.log.last, 'citizen 1101700203450');
  });

  test('สร้างบัญชีเข้าระบบไม่สำเร็จ: กดซ้ำลองเฉพาะบัญชี', () async {
    final s = FakeStore()..loginFails = true;
    final f = fresh();
    await expectLater(saveUserForm(f, s), throwsA(isA<Exception>()));
    expect(f.needsLogin, isTrue);
    await saveUserForm(f, s);
    expect(s.log, ['add', 'login 7', 'update']);
  });

  test('รูปเก่าลบหลังบันทึกสำเร็จเท่านั้น', () async {
    final s = FakeStore()..updateFails = true;
    final f = existing()..photo = 'new';
    await expectLater(saveUserForm(f, s), throwsA(isA<Exception>()));
    expect(s.log, isEmpty);
    s.updateFails = false;
    await saveUserForm(f, s);
    expect(s.log, ['update', 'photo old']);
  });

  test('ชื่อผู้ใช้ซ้ำ: หยุดก่อนเขียนอะไร', () async {
    final s = FakeStore()..taken = true;
    await expectLater(
        saveUserForm(existing()..username = 'dup', s), throwsA(isA<Exception>()));
    expect(s.log, isEmpty);
  });

  test('ตรวจช่องที่ต้องกรอก', () {
    expect(UserForm().problems().keys,
        ['name', 'username', 'password', 'position', 'department']);
    expect(existing().problems(), isEmpty);
    expect((existing()..citizen = '123').problems().keys, ['citizen']);
  });
}
