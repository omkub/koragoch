/// ข้อมูลและลำดับการบันทึกของฟอร์มเพิ่ม / แก้ไขผู้ใช้ (ไม่มีหน้าจอ ทดสอบได้)
///
/// ⚠️ กติกาเดียวกับ _saveUser ใน user_management_screen.dart (app PC / แบบเดิม)
/// แก้ที่หนึ่งต้องแก้อีกที่ โดยเฉพาะลำดับของตำแหน่งบริหาร
library;

import '../../services/citizen_id_service.dart';
import '../../services/firebase_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/teacher_sort.dart';
import 'personnel_data.dart';
import 'user_list_data.dart';

/// ค่าในฟอร์ม — ค่า `original…` / [idUser] ขยับตามขั้นที่บันทึกสำเร็จแล้ว
/// กดบันทึกซ้ำหลังสำเร็จบางส่วนจึงทำต่อจากขั้นที่ค้าง ไม่สร้างคนซ้ำ
class UserForm {
  int? idUser;
  String name = '';
  String username = '';
  String password = '';
  String email = '';
  String phone = '';
  String citizen = '';
  String photo = '';
  String position = '';
  String department = '';
  String academic = '';
  String role = 'ครู';

  /// '' = ไม่มีตำแหน่งบริหาร
  String adminRole = '';
  DateTime adminFrom = DateTime.now();

  /// คนเดิมที่ดำรงตำแหน่งนี้พ้นตำแหน่งตั้งแต่วันเดียวกัน
  bool adminReplace = true;

  String originalUsername = '';
  String originalCitizen = '';
  String originalPhoto = '';
  String originalAdminRole = '';

  /// แถวสร้างแล้ว แต่บัญชีเข้าสู่ระบบยังสร้างไม่สำเร็จ
  bool needsLogin = false;

  UserForm();

  factory UserForm.of(Person u) => UserForm()
    ..idUser = int.tryParse('${u['id_user'] ?? ''}')
    ..name = (u['fullName'] ?? u['name'] ?? '').toString()
    ..username = (u['username'] ?? '').toString()
    ..originalUsername = (u['username'] ?? '').toString()
    ..email = (u['email'] ?? '').toString()
    ..phone = (u['phone'] ?? '').toString()
    ..photo = (u['profileImage'] ?? '').toString()
    ..originalPhoto = (u['profileImage'] ?? '').toString()
    ..position = positionOf(u)
    ..department = departmentOf(u)
    ..academic = academicOf(u)
    ..role = userRoleOf(u).isEmpty ? 'ครู' : userRoleOf(u)
    ..adminRole = adminRoleOf(u)
    ..originalAdminRole = adminRoleOf(u);

  bool get isNew => idUser == null;
  bool get adminRoleChanged => adminRole != originalAdminRole;

  /// ช่อง → ข้อความเตือน (ว่าง = บันทึกได้)
  Map<String, String> problems() => {
        if (name.trim().isEmpty) 'name': 'กรอกชื่อ-นามสกุล',
        if (username.trim().isEmpty) 'username': 'กรอกชื่อผู้ใช้',
        if ((isNew || needsLogin) && password.trim().length < 6)
          'password': 'รหัสผ่านต้องมีอย่างน้อย 6 ตัว',
        if (position.isEmpty) 'position': 'เลือกตำแหน่ง',
        if (department.isEmpty) 'department': 'เลือกกลุ่มสาระ',
        if (CitizenIdService.problem(citizen) case final p?) 'citizen': p,
      };

  /// ค่าที่เขียนลงทะเบียน — ไม่มีตำแหน่งบริหารและรหัสผ่าน (มีขั้นตอนของตัวเอง)
  Map<String, dynamic> toRow() => {
        'fullName': name.trim(),
        'username': username.trim(),
        'position': position,
        'department': department,
        // ว่าง = ไม่ส่ง · ส่งข้อความที่ไม่มีในทะเบียนวิทยฐานะจะบันทึกไม่ผ่าน
        if (academic.isNotEmpty) 'academicStanding': academic,
        'role': role,
        'permission': role,
        'email': email.trim(),
        'phone': phone.trim(),
        'profileImage': photo.trim(),
        'updatedAt': DateTime.now().toIso8601String(),
      };
}

/// ปลายทางที่ฟอร์มเขียน — แยกไว้ให้เทสต์แทนได้
abstract class UserStore {
  /// สร้างแถว + บัญชีเข้าสู่ระบบ · loginError = สร้างแถวแล้วแต่บัญชีไม่สำเร็จ
  Future<({int? id, String? loginError})> add(
      Map<String, dynamic> row, String password);
  Future<void> createLogin(int id, String password);
  Future<bool> usernameTaken(String username, int exceptId);
  Future<void> update(int id, Map<String, dynamic> row);

  /// false = ฐานข้อมูลยังไม่มีระบบประวัติตำแหน่ง
  Future<bool> assignAdminRole(
      int id, String role, DateTime from, bool replace);
  Future<void> saveCitizen(int id, String value);
  Future<void> deletePhoto(String url);
}

/// บันทึกตามลำดับ — โยน error ที่อ่านเข้าใจเมื่อขั้นใดไม่สำเร็จ
Future<void> saveUserForm(UserForm f, UserStore store) async {
  String? loginError;
  if (f.isNew) {
    // สร้างแบบไม่มีตำแหน่งบริหารก่อน — ถ้าใส่ไปตอนสร้าง ระบบจะถือว่าดำรง
    // ตำแหน่งมาตั้งแต่ก่อนเริ่มบันทึก ใบลาเก่าจะขึ้นชื่อคนใหม่
    final added = await store.add({
      ...f.toRow(),
      'password': f.password.trim(),
      'timestamp': DateTime.now().toIso8601String(),
    }, f.password.trim());
    if (added.id == null) {
      throw Exception(added.loginError ??
          'เพิ่มผู้ใช้แล้ว แต่อ่านรหัสของคนใหม่ไม่ได้ ตรวจในรายชื่อก่อนเพิ่มซ้ำ');
    }
    f
      ..idUser = added.id
      ..originalUsername = f.username.trim()
      ..originalPhoto = f.photo.trim()
      ..needsLogin = added.loginError != null;
    loginError = added.loginError;
    await _saveAdminRole(f, store);
  } else {
    final id = f.idUser!;
    if (f.username.trim() != f.originalUsername &&
        await store.usernameTaken(f.username.trim(), id)) {
      throw Exception('ชื่อผู้ใช้ "${f.username.trim()}" ถูกใช้ไปแล้ว');
    }
    if (f.needsLogin) {
      await store.createLogin(id, f.password.trim());
      f.needsLogin = false;
    }
    // ตำแหน่งบริหารก่อนแก้ทะเบียน — ฐานข้อมูลเก็บตำแหน่งเดิมเป็นประวัติช่วงก่อน
    // ถ้าแก้ทะเบียนก่อน ตำแหน่งเดิมจะหายไปจากประวัติ
    await _saveAdminRole(f, store);
    await store.update(id, f.toRow());
    f.originalUsername = f.username.trim();
  }

  final citizen = CitizenIdService.clean(f.citizen);
  if (citizen != f.originalCitizen) {
    try {
      await store.saveCitizen(f.idUser!, citizen);
      f.originalCitizen = citizen;
    } catch (e) {
      throw Exception('บันทึกข้อมูลอื่นแล้ว แต่เลขบัตรประชาชนไม่ถูกบันทึก: '
          '${_plain(e)}');
    }
  }
  if (loginError != null) {
    throw Exception('เพิ่มผู้ใช้แล้ว แต่สร้างบัญชีเข้าสู่ระบบไม่สำเร็จ '
        'กดบันทึกอีกครั้งเพื่อลองใหม่');
  }
  // ลบรูปเก่าหลังทุกอย่างสำเร็จ — ถ้าบันทึกไม่ผ่าน รูปเก่าต้องยังอยู่
  if (f.originalPhoto.isNotEmpty && f.originalPhoto != f.photo.trim()) {
    await store.deletePhoto(f.originalPhoto);
  }
  f.originalPhoto = f.photo.trim();
}

/// มีระบบประวัติ = ฐานข้อมูลตั้งตำแหน่ง "วันนี้" ให้เอง ห้ามเขียนทับทะเบียน
/// (ตำแหน่งที่ตั้งล่วงหน้าจะมีผลทันทีแทนที่จะรอวันที่มีผล)
Future<void> _saveAdminRole(UserForm f, UserStore store) async {
  if (!f.adminRoleChanged) return;
  final role = f.adminRole.isEmpty ? AdminPosition.none : f.adminRole;
  if (!await store.assignAdminRole(
      f.idUser!, role, f.adminFrom, f.adminReplace)) {
    await store.update(f.idUser!, {'ตำแหน่งงานบริหาร': role});
  }
  f.originalAdminRole = f.adminRole;
}

String _plain(Object e) => e.toString().replaceFirst('Exception: ', '');

class LiveUserStore implements UserStore {
  final _s = FirebaseService();

  @override
  Future<({int? id, String? loginError})> add(
      Map<String, dynamic> row, String password) async {
    try {
      return (id: await _s.addUser(row), loginError: null);
    } catch (e) {
      // addUser โยนข้อความนี้เมื่อแถวสร้างแล้วแต่บัญชี Auth ไม่สำเร็จ
      if (!'$e'.contains('สร้างบัญชีเข้าสู่ระบบไม่สำเร็จ')) rethrow;
      final rows = await _s.supabaseClient!
          .from('Teachers')
          .select('id_user')
          .eq('username', '${row['username']}')
          .limit(1);
      return (
        id: rows.isEmpty ? null : int.tryParse('${rows.first['id_user']}'),
        loginError: _plain(e)
      );
    }
  }

  @override
  Future<void> createLogin(int id, String password) =>
      _s.adminCreateAuthAccount(id, password);

  @override
  Future<bool> usernameTaken(String username, int exceptId) async {
    final rows = await _s.supabaseClient!
        .from('Teachers')
        .select('id_user')
        .eq('username', username)
        .limit(2);
    return rows.any((r) => '${r['id_user']}' != '$exceptId');
  }

  @override
  Future<void> update(int id, Map<String, dynamic> row) =>
      _s.updateUser('$id', row);

  @override
  Future<bool> assignAdminRole(
          int id, String role, DateTime from, bool replace) =>
      _s.assignAdminPosition(
          idUser: id, roleName: role, start: from, replace: replace);

  @override
  Future<void> saveCitizen(int id, String value) =>
      CitizenIdService.save(id, value);

  @override
  Future<void> deletePhoto(String url) => _s.deleteDriveFile(url);
}
