/// ขั้นตอนล็อกอินของแบบใหม่ — ด่านตรวจและค่าที่จำในเครื่องชุดเดียวกับ
/// หน้าล็อกอินเดิม (login_screen.dart ซึ่ง app PC และแบบเดิมยังใช้อยู่)
///
/// แก้ด่านตรวจที่หน้าเดิม ต้องแก้ที่นี่ให้ตรงกันด้วย
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/citizen_id_service.dart';
import '../../services/firebase_service.dart';
import '../../utils/school_info.dart';
import '../../utils/staff_status.dart';

/// ข้อความที่แสดงบนหน้าล็อกอิน
class LoginProblem implements Exception {
  final String message;

  /// ให้เปิดช่องรหัสผ่าน (ล็อกอินด้วยเลขบัตร)
  final bool askPassword;

  const LoginProblem(this.message, {this.askPassword = false});
}

class SavedLogin {
  final bool remember;
  final String username;
  final String password;
  final String citizenId;
  final String? logo;

  /// ชื่อโรงเรียนของบัญชีที่จำไว้ ('' = ไม่รู้ — ห้ามใช้ชื่อสำรองของ SchoolInfo
  /// เพราะเครื่องนี้อาจเป็นของโรงเรียนอื่น)
  final String school;

  const SavedLogin({
    this.remember = false,
    this.username = '',
    this.password = '',
    this.citizenId = '',
    this.logo,
    this.school = '',
  });
}

/// เครื่องนี้ใช้หน้าล็อกอินแบบใหม่หรือไม่ — จำจากการล็อกอินครั้งก่อน
/// (SchoolInfo.load) · ยังไม่เคยล็อกอิน = แบบเดิม เพราะยังไม่รู้ว่าโรงเรียนไหน
bool usesNewLogin(SharedPreferences prefs) =>
    prefs.getBool('schoolMobileUiOld') == false;

/// ตรวจที่กรอกก่อนส่ง (null = ผ่าน)
String? checkLoginInput({
  required bool citizen,
  required String identifier,
  required String password,
  required bool needPassword,
}) {
  if (!citizen) {
    return identifier.trim().isEmpty || password.trim().isEmpty
        ? 'กรอกชื่อผู้ใช้และรหัสผ่าน'
        : null;
  }
  if (CitizenIdService.clean(identifier).isEmpty) return 'กรอกเลขบัตรประชาชน';
  final problem = CitizenIdService.problem(identifier);
  if (problem != null) return 'เลขบัตรประชาชน: $problem';
  return needPassword && password.trim().isEmpty ? 'กรอกรหัสผ่าน' : null;
}

/// สิทธิ์ที่ใช้จริงเมื่อมีหลายค่า: ผู้ดูแลระบบ → ผู้บริหาร → ครู → ค่าแรก
String effectiveRole(Iterable<dynamic> values) {
  final roles = [
    for (final v in values)
      if (v != null && v.toString().trim().isNotEmpty) v.toString().trim()
  ];
  for (final r in const ['ผู้ดูแลระบบ', 'ผู้บริหาร', 'ครู']) {
    if (roles.contains(r)) return r;
  }
  return roles.isNotEmpty ? roles.first : 'ครู';
}

class MobileLoginService {
  final _service = FirebaseService();

  static const _schoolKey = 'saved_school_name';
  static const _offline = 'เชื่อมต่อไม่ได้ ตรวจอินเทอร์เน็ตแล้วลองใหม่';

  static Future<SavedLogin> saved() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('remember_me') != true) return const SavedLogin();
    return SavedLogin(
      remember: true,
      username: prefs.getString('saved_username') ?? '',
      password: prefs.getString('saved_password') ?? '',
      citizenId: prefs.getString('saved_citizen_id') ?? '',
      logo: await SchoolInfo.savedLogo(),
      school: prefs.getString(_schoolKey) ?? '',
    );
  }

  /// คืน true = เข้าระบบแล้ว · false = ผู้ใช้กดยกเลิกกลางทาง (ออกจากระบบให้แล้ว)
  /// ไม่ผ่าน = โยน [LoginProblem]
  ///
  /// [askNewPassword] ถามรหัสใหม่หลังใช้รหัสชั่วคราว (null = ยกเลิก)
  /// [askCidChoice] '' = ใช้เลขท้ายบัตรต่อ · รหัสใหม่ · null = ยกเลิก
  Future<bool> login({
    required bool citizen,
    required String identifier,
    required String password,
    required bool needPassword,
    required bool remember,
    required Future<String?> Function() askNewPassword,
    required Future<String?> Function() askCidChoice,
  }) async {
    password = password.trim();
    final problem = checkLoginInput(
        citizen: citizen,
        identifier: identifier,
        password: password,
        needPassword: needPassword);
    if (problem != null) throw LoginProblem(problem);

    try {
      return await _login(
        citizen: citizen,
        identifier: identifier,
        password: password,
        needPassword: needPassword,
        remember: remember,
        askNewPassword: askNewPassword,
        askCidChoice: askCidChoice,
      );
    } on LoginProblem {
      rethrow;
    } catch (e) {
      debugPrint('ล็อกอินไม่สำเร็จ: $e');
      throw const LoginProblem(_offline);
    }
  }

  Future<bool> _login({
    required bool citizen,
    required String identifier,
    required String password,
    required bool needPassword,
    required bool remember,
    required Future<String?> Function() askNewPassword,
    required Future<String?> Function() askCidChoice,
  }) async {
    final auth = Supabase.instance.client.auth;
    final citizenId = citizen ? CitizenIdService.clean(identifier) : '';

    // ด่าน 1: ตรวจตัวตน
    var username = citizen
        ? await _signInCitizen(citizenId, needPassword ? password : '',
            asked: needPassword)
        : identifier.trim();
    if (!citizen) await _signInUsername(username, password);

    // ด่าน 1.5: ลาออก / เกษียณ / ย้ายแล้ว เข้าไม่ได้
    final status = await FirebaseService.myEmploymentStatus();
    if (status != null && status != StaffStatus.active) {
      await auth.signOut();
      throw LoginProblem('บัญชีนี้พ้นสภาพแล้ว (${StaffStatus.label(status)}) '
          'จึงเข้าระบบไม่ได้\nถ้าไม่ถูกต้อง กรุณาแจ้งผู้ดูแลระบบของโรงเรียน');
    }

    // ด่าน 2: แถวของตัวเองใน Teachers (อ่านผ่าน RLS)
    final rows = await Supabase.instance.client
        .from('Teachers')
        .select()
        .eq('auth_uid', auth.currentUser!.id)
        .limit(1);
    if (rows.isEmpty) {
      await auth.signOut();
      throw const LoginProblem('บัญชีนี้ยังไม่ได้ผูกกับข้อมูลบุคลากร\n'
          'กรุณาแจ้งผู้ดูแลระบบให้ตรวจสอบ');
    }
    final user = Map<String, dynamic>.from(rows.first);
    final role = await _roleOf(user);
    final stored = (user['username'] ?? '').toString().trim();
    if (stored.isNotEmpty) username = stored;

    // รหัสที่จะจำในเครื่อง — เปลี่ยนรหัสกลางทาง ต้องจำรหัสใหม่
    var savedPassword = password;
    final forgot = (user['forgotPasswordStatus'] ?? '').toString();

    // ด่าน 3: ใช้รหัสชั่วคราวเข้ามา (ระบบเดิม) ต้องตั้งรหัสใหม่ก่อน
    if (forgot == 'reset_by_admin') {
      if (password.isEmpty) {
        await auth.signOut();
        throw const LoginProblem(
            'บัญชีนี้อยู่ระหว่างกู้รหัสผ่าน\nกรอกรหัสชั่วคราวจากแอดมินในช่องรหัสผ่าน',
            askPassword: true);
      }
      final next = await askNewPassword();
      if (next == null) {
        await auth.signOut();
        return false;
      }
      try {
        await _service.completePasswordReset(username, password, next);
      } catch (e) {
        await auth.signOut();
        final msg = e.toString().replaceFirst('Exception: ', '');
        throw LoginProblem(msg.contains('หมดอายุ')
            ? 'รหัสชั่วคราวหมดอายุแล้ว กดลืมรหัสผ่านเพื่อส่งคำขอใหม่'
            : msg);
      }
      await _reSignIn(username, next);
      savedPassword = next;
    }

    // ด่าน 3.1: อนุมัติลืมรหัสแล้ว รหัส = เลขท้ายบัตร 6 หลัก
    if (forgot == 'cid_reset') {
      final next = await askCidChoice();
      if (next == null) {
        await auth.signOut();
        return false;
      }
      if (next.isNotEmpty) {
        await _reSignIn(username, next);
        savedPassword = next;
      }
      user['forgotPasswordStatus'] = null;
    }

    // force: คนก่อนหน้าบนเครื่องนี้อาจอยู่คนละโรงเรียน
    await SchoolInfo.load(force: true);
    await _save(user, role,
        remember: remember,
        username: username,
        password: savedPassword,
        citizenId: citizenId);
    return true;
  }

  Future<void> _signInUsername(String username, String password) async {
    try {
      await Supabase.instance.client.auth.signInWithPassword(
          email: FirebaseService.authEmailForUsername(username),
          password: password);
    } on AuthRetryableFetchException {
      throw const LoginProblem(_offline);
    } on AuthException catch (e) {
      debugPrint('Supabase Auth ปฏิเสธ: ${e.message}');
      throw const LoginProblem('ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง\n'
          'ถ้าเจ้าหน้าที่อนุมัติลืมรหัสผ่านแล้ว ให้ใช้เลขท้ายบัตรประชาชน 6 หลัก');
    }
  }

  /// คืนชื่อผู้ใช้ — server ตัดสินว่าบัญชีไหนต้องใส่รหัสผ่าน
  Future<String> _signInCitizen(String id, String password,
      {required bool asked}) async {
    final client = Supabase.instance.client;
    try {
      final res = await client.functions.invoke('citizen-login',
          body: {'citizen_id': id, 'password': password});
      final data = Map<String, dynamic>.from(res.data as Map);
      if (data['need_password'] == true) {
        throw LoginProblem(
            asked
                ? 'เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง'
                : 'บัญชีนี้ต้องใส่รหัสผ่านด้วย',
            askPassword: true);
      }
      await client.auth.setSession(data['refresh_token'] as String);
      return (data['username'] ?? '').toString();
    } on FunctionException catch (e) {
      final d = e.details;
      throw LoginProblem((d is Map ? d['error']?.toString() : null) ??
          'เข้าสู่ระบบไม่สำเร็จ กรุณาลองใหม่');
    }
  }

  /// เปลี่ยนรหัสแล้วเซสชันเดิมอาจใช้ต่อไม่ได้
  Future<void> _reSignIn(String username, String password) async {
    try {
      await Supabase.instance.client.auth.signInWithPassword(
          email: FirebaseService.authEmailForUsername(username),
          password: password);
    } catch (e) {
      debugPrint('เข้าด้วยรหัสใหม่ไม่สำเร็จ: $e');
    }
  }

  Future<String> _roleOf(Map<String, dynamic> user) async {
    final direct = effectiveRole([user['role'], user['permission']]);
    final idRole = user['id_role'];
    if (direct != 'ครู' || idRole == null) return direct;
    try {
      final rows = await Supabase.instance.client
          .from('roles')
          .select('Accessrights')
          .eq('ID_Roles', idRole)
          .limit(1);
      if (rows.isNotEmpty) return effectiveRole([rows.first['Accessrights']]);
    } catch (e) {
      debugPrint('อ่านสิทธิ์ไม่สำเร็จ: $e');
    }
    return direct;
  }

  Future<void> _save(
    Map<String, dynamic> user,
    String role, {
    required bool remember,
    required String username,
    required String password,
    required String citizenId,
  }) async {
    final idUser = user['id_user'];
    user
      ..['role'] = role
      ..['permission'] = role
      ..['id'] = (user['firebase_uid'] ?? idUser ?? '').toString();

    final prefs = await SharedPreferences.getInstance();
    if (remember) {
      await prefs.setBool('remember_me', true);
      await prefs.setString('saved_username', username);
      await prefs.setString('saved_password', password);
      if (SchoolInfo.currentSchoolId != null) {
        await prefs.setString(_schoolKey, SchoolInfo.fullName);
      }
      if (citizenId.isNotEmpty) {
        await prefs.setString('saved_citizen_id', citizenId);
      }
    } else {
      for (final k in const [
        'remember_me',
        'saved_username',
        'saved_password',
        'saved_citizen_id',
        _schoolKey,
      ]) {
        await prefs.remove(k);
      }
    }

    await _service.logLogin(idUser);
    // เติมชื่อตำแหน่ง / กลุ่มสาระ / วิทยฐานะ เพราะแถวดิบเก็บเป็นรหัส
    final full = {
      ...await _service.enrichTeacher(user),
      'id': user['id'],
      'role': role,
      'permission': role,
    };
    await prefs.setString(
        'userFullDataJson',
        jsonEncode(full,
            toEncodable: (v) =>
                v is DateTime ? v.toIso8601String() : v.toString()));
    await prefs.setString('currentUser',
        (user['fullName'] ?? user['name'] ?? 'ผู้ใช้งาน').toString());
    await prefs.setString('userRole', role);
    await prefs.setInt('loginAt', DateTime.now().millisecondsSinceEpoch);
    await prefs.setBool('isLoggedIn', true);
  }
}
