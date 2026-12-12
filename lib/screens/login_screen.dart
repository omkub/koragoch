import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart'; // 🚀 ล็อกอินผ่าน Supabase แล้วครับ
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:convert';
import 'responsive_layout.dart';
import '../services/citizen_id_service.dart';
import '../services/firebase_service.dart'; // 🛡️ นำเข้า FirebaseService ครับ 🥇🏆
import '../utils/school_info.dart';
import '../utils/staff_status.dart';
import '../widgets/install_app_button.dart';
import '../widgets/school_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FirebaseService _firebaseService =
      FirebaseService(); // 🛡️ สร้าง Instance ครับ 🥇🏆
  bool _isLoading = false;
  bool _rememberMe = false;

  // จอแคบ < 1100: โรงเรียนที่ตั้งหน้าจอมือถือ "แบบใหม่" ล็อกอินด้วยเลขบัตรประชาชน
  // แบบเดิม / เครื่องที่ยังไม่เคยล็อกอิน ใช้ชื่อผู้ใช้ (ดู _loadSavedCredentials)
  // ลิงก์สลับเปลี่ยนเฉพาะครั้งนี้ ไม่จำ · จอกว้าง (app PC) ใช้ชื่อผู้ใช้เสมอ
  static const double _newSystemMaxWidth = 1100;
  bool _preferUsername = true;
  final TextEditingController _citizenController = TextEditingController();

  bool get _isNewSystemScreen =>
      MediaQuery.of(context).size.width < _newSystemMaxWidth;
  bool get _citizenMode => !_preferUsername && _isNewSystemScreen;

  // เลขบัตร: เริ่มด้วยเลขบัตรอย่างเดียว — server ตอบ need_password (แอดมิน /
  // ผู้บริหาร / โรงเรียนยังไม่เปิดสวิตช์) จึงขึ้นช่องรหัสผ่าน
  bool _needPassword = false;
  bool get _showPassword => !_citizenMode || _needPassword;

  /// โลโก้โรงเรียนที่จำไว้จากการล็อกอินครั้งก่อน (null = ไอคอนกลาง)
  String? _savedLogo;

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _citizenController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    // แบบล็อกอินเริ่มต้นตามรูปแบบหน้าจอมือถือของโรงเรียนที่จำไว้ในเครื่อง
    // (SchoolInfo บันทึก schoolMobileUiOld ตอนล็อกอิน — web บันทึก key เดียวกัน)
    // แบบใหม่ (false) = เลขบัตร · แบบเดิม (true) / ยังไม่เคยล็อกอิน (null) = ชื่อผู้ใช้
    final oldUi = prefs.getBool('schoolMobileUiOld') ?? true;
    if (mounted) setState(() => _preferUsername = oldUi);
    final rememberMe = prefs.getBool('remember_me') ?? false;
    if (!rememberMe) return;

    _citizenController.text =
        CitizenIdService.format(prefs.getString('saved_citizen_id') ?? '');
    _usernameController.text = prefs.getString('saved_username') ?? '';
    _passwordController.text = prefs.getString('saved_password') ?? '';
    // เครื่องที่จำการเข้าระบบไว้ ขึ้นโลโก้โรงเรียนของบัญชีนั้นเลย
    // (ไม่ได้จำ = หน้าล็อกอินกลาง ไม่มีโลโก้ ไม่รู้ว่าเป็นโรงเรียนไหน)
    final logo = await SchoolInfo.savedLogo();

    if (mounted) {
      setState(() {
        _rememberMe = true;
        _savedLogo = logo;
      });
    }
  }

  Future<void> _clearSessionPrefs(SharedPreferences prefs) async {
    await prefs.remove('isLoggedIn');
    await prefs.remove('loginAt');
    await prefs.remove('currentUser');
    await prefs.remove('userRole');
    await prefs.remove('userFullDataJson');
  }

  String _resolveEffectiveRole(Iterable<dynamic> values) {
    final roles = values
        .where((value) => value != null)
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();

    if (roles.contains('ผู้ดูแลระบบ')) return 'ผู้ดูแลระบบ';
    if (roles.contains('ผู้บริหาร')) return 'ผู้บริหาร';
    if (roles.contains('ครู')) return 'ครู';
    return roles.isNotEmpty ? roles.first : 'ครู';
  }

  // 🚀 หา "ชื่อสิทธิ์" (ครู/ผู้บริหาร/ผู้ดูแลระบบ) จาก Supabase ครับ
  // Supabase เก็บสิทธิ์เป็น id_role (FK) ในตาราง Teachers แล้วไปอ้างชื่อจริงที่ roles.Accessrights
  // (คนละแบบกับ Firebase เดิมที่เก็บชื่อสิทธิ์เป็น string ตรงๆ บน Teacher)
  Future<String> _resolveRoleFromSupabase(
    SupabaseClient supabase,
    Map<String, dynamic> userData,
  ) async {
    // เผื่อบางแถวมีชื่อสิทธิ์เก็บตรงๆ อยู่แล้ว ใช้ได้เลย
    final direct = _resolveEffectiveRole([
      userData['role'],
      userData['permission'],
    ]);
    if (direct != 'ครู') return direct;

    final idRole = userData['id_role'];
    if (idRole != null) {
      try {
        final rows = await supabase
            .from('roles')
            .select('Accessrights')
            .eq('ID_Roles', idRole)
            .limit(1);
        if (rows.isNotEmpty) {
          final name = (rows.first['Accessrights'] ?? '').toString().trim();
          if (name.isNotEmpty) return _resolveEffectiveRole([name]);
        }
      } catch (e) {
        debugPrint('resolve role error: $e');
      }
    }
    return direct;
  }

  Future<void> _login() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    try {
      // 🚀 ล็อกอินผ่าน Supabase Auth (รหัสผ่านแฮชด้วย bcrypt)
      // ยังคงอ่านตาราง Teachers เพื่อเอาสิทธิ์/สถานะรีเซ็ตรหัสมาใช้เหมือนเดิม
      final supabase = Supabase.instance.client;

      final bool citizenMode = _citizenMode;
      final String citizenId = CitizenIdService.clean(_citizenController.text);
      String username = _usernameController.text.trim();
      final String password = _passwordController.text.trim();
      // รหัสที่จะจำไว้ในเครื่อง ("จำการเข้าสู่ระบบ") — ถ้าเพิ่งตั้งรหัสใหม่หลังใช้
      // รหัสชั่วคราว ต้องจำรหัสใหม่ ไม่งั้นครั้งหน้าช่องรหัสจะเติมรหัสที่ใช้ไม่ได้แล้ว
      String savedPassword = password;
      bool loginSuccess = false;
      Map<String, dynamic>? userData;

      if (citizenMode) {
        if (citizenId.isEmpty) {
          _showError('กรอกเลขบัตรประชาชน');
          return;
        }
        if (_needPassword && password.isEmpty) {
          _showError('กรอกรหัสผ่าน');
          return;
        }
        final problem = CitizenIdService.problem(citizenId);
        if (problem != null) {
          _showError('เลขบัตรประชาชน: $problem');
          return;
        }
        // ระบบใหม่: Edge Function citizen-login หาบัญชีจากเลขบัตรแล้ว sign in ให้
        // ได้ session แล้วผ่านด่านที่เหลือเหมือนล็อกอินชื่อผู้ใช้ทุกอย่าง
        try {
          final res = await supabase.functions.invoke('citizen-login',
              body: {
                'citizen_id': citizenId,
                'password': _needPassword ? password : '',
              });
          final data = Map<String, dynamic>.from(res.data as Map);
          if (data['need_password'] == true) {
            final wasAsking = _needPassword;
            if (mounted) setState(() => _needPassword = true);
            _showError(wasAsking
                ? 'เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง'
                : 'บัญชีนี้ต้องใส่รหัสผ่าน กรุณากรอกรหัสผ่านแล้วกดเข้าสู่ระบบอีกครั้ง');
            return;
          }
          await supabase.auth.setSession(data['refresh_token'] as String);
          username = (data['username'] ?? '').toString();
        } on FunctionException catch (e) {
          final details = e.details;
          final msg = details is Map ? details['error']?.toString() : null;
          _showError(msg ?? 'เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง');
          return;
        } catch (e) {
          debugPrint('ℹ️  citizen-login: $e');
          _showError('เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง');
          return;
        }
      } else if (username.isEmpty || password.isEmpty) {
        _showError('กรอกชื่อผู้ใช้และรหัสผ่าน');
        return;
      }

      // 🛡️ [ด่านตรวจที่ 1] ตรวจรหัสผ่านด้วย Supabase Auth
      //
      // ต้องทำเป็นขั้นแรกสุดเสมอ เพราะหลังเปิด RLS แล้วผู้ที่ยังไม่ล็อกอิน
      // (anon) อ่านตาราง Teachers ไม่ได้อีกต่อไป — ของเดิมที่ไปอ่านตารางก่อน
      // เพื่อหา username จึงใช้ไม่ได้แล้ว
      //
      // ทางถอยเดิมที่เทียบกับคอลัมน์ password ตรง ๆ ถูกตัดออกแล้ว
      // Supabase Auth (bcrypt) คือทางเดียวที่ใช้ตรวจรหัสผ่าน
      if (!citizenMode) {
        try {
          await supabase.auth.signInWithPassword(
            email: FirebaseService.authEmailForUsername(username),
            password: password,
          );
        } on AuthException catch (e) {
          debugPrint('ℹ️  Supabase Auth ปฏิเสธ: ${e.message}');
          _showError('ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง\n'
              'ถ้าเจ้าหน้าที่อนุมัติลืมรหัสผ่านแล้ว ให้ใช้เลข 6 หลักท้ายของเลขบัตรประชาชน');
          return;
        }
      }

      // 🛡️ [ด่านตรวจที่ 1.5] บุคลากรที่ลาออก/เกษียณ/ย้ายแล้ว เข้าระบบไม่ได้
      //
      // ฐานข้อมูลซ่อนแถวของคนพ้นสภาพอยู่แล้ว (supabase/staff_status.sql)
      // ถ้าไม่ถามตรงนี้ จะขึ้นว่า "ยังไม่ได้ผูกกับข้อมูลบุคลากร" ซึ่งชวนสับสน
      // ยังไม่ได้รัน SQL = ไม่มีฟังก์ชันนี้ = ข้ามไป (ทำงานแบบเดิม)
      final employmentStatus = await FirebaseService.myEmploymentStatus();
      if (employmentStatus != null &&
          employmentStatus != StaffStatus.active) {
        await supabase.auth.signOut();
        _showError('บัญชีนี้พ้นสภาพแล้ว '
            '(${StaffStatus.label(employmentStatus)}) จึงเข้าระบบไม่ได้\n'
            'ถ้าไม่ถูกต้อง กรุณาแจ้งผู้ดูแลระบบของโรงเรียน');
        return;
      }

      // 🛡️ [ด่านตรวจที่ 2] ดึงข้อมูลของตัวเองจากตาราง Teachers
      //
      // ตอนนี้มี session แล้ว จึงอ่านผ่าน RLS ได้ และค้นด้วย auth_uid
      // ซึ่งผูกกับบัญชีที่เพิ่งล็อกอิน ปลอมเป็นคนอื่นไม่ได้
      final authUid = supabase.auth.currentUser?.id;
      final rows = await supabase
          .from('Teachers')
          .select()
          .eq('auth_uid', authUid as Object)
          .limit(1);
      if (rows.isEmpty) {
        await supabase.auth.signOut();
        _showError('บัญชีนี้ยังไม่ได้ผูกกับข้อมูลบุคลากร\n'
            'กรุณาแจ้งผู้ดูแลระบบให้ตรวจสอบให้อีกครั้ง');
        return;
      }
      userData = Map<String, dynamic>.from(rows.first as Map);
      // Supabase ใช้ id_user (เลขรัน) เป็น PK ส่วน doc id เดิมของ Firebase อยู่ที่ firebase_uid
      final teacherPk = userData['id_user'];
      final teacherDocId =
          (userData['firebase_uid'] ?? teacherPk ?? '').toString();

      // 🚀 หาชื่อสิทธิ์จาก id_role -> roles.Accessrights
      final effectiveRole = await _resolveRoleFromSupabase(supabase, userData);

      final forgotStatus = (userData['forgotPasswordStatus'] ?? '').toString();

      // 🔑 [ด่านตรวจที่ 3] เพิ่งใช้ "รหัสชั่วคราว" เข้ามา ต้องตั้งรหัสใหม่ก่อน
      //
      // ตอนแอดมินกดรีเซ็ต ระบบตั้งรหัสชั่วคราวไว้ทั้งใน Auth และคอลัมน์สำเนา
      // ครูจึงผ่านด่านรหัสผ่านมาได้ด้วยรหัสนั้น — บังคับตั้งรหัสใหม่ตรงนี้
      // แล้วพาเข้าระบบต่อเลย ไม่ต้องให้กรอกรหัสใหม่อีกรอบ
      if (forgotStatus == 'reset_by_admin') {
        // เข้าด้วยเลขบัตรอย่างเดียว (ไม่ได้พิมพ์รหัสชั่วคราว) ตั้งรหัสใหม่ไม่ได้
        // เพราะเซิร์ฟเวอร์ต้องตรวจรหัสชั่วคราว → ออก แล้วขอรหัสชั่วคราวก่อน
        if (password.isEmpty) {
          await supabase.auth.signOut();
          if (mounted) setState(() => _needPassword = true);
          _showError('บัญชีนี้อยู่ระหว่างกู้รหัสผ่าน\n'
              'กรุณากรอกรหัสชั่วคราวจากแอดมินในช่องรหัสผ่าน แล้วกดเข้าสู่ระบบ');
          return;
        }

        final newPassword = await _promptNewPasswordAfterReset();
        if (newPassword == null) {
          // ครูกดยกเลิก — ออกจากระบบที่เพิ่งล็อกอินไว้ กันค้างสถานะครึ่ง ๆ กลาง ๆ
          await supabase.auth.signOut();
          return;
        }

        // ใช้ชื่อผู้ใช้ตามที่เก็บในระบบ ไม่ใช่ที่พิมพ์ — ล็อกอินแปลงเป็นตัวเล็กให้
        // (พิมพ์ Somchai ก็เข้าได้) แต่เซิร์ฟเวอร์ค้นชื่อแบบตรงตัว จะหาไม่เจอ
        final storedUsername =
            (userData['username'] ?? '').toString().trim().isNotEmpty
                ? userData['username'].toString().trim()
                : username;
        username = storedUsername;

        try {
          await _firebaseService.completePasswordReset(
              storedUsername, password, newPassword);
        } catch (e) {
          await supabase.auth.signOut();
          final msg = e.toString().replaceFirst('Exception: ', '');
          _showError(msg.contains('หมดอายุ')
              ? 'รหัสชั่วคราวหมดอายุแล้ว (ใช้ได้ 24 ชั่วโมง)\n'
                  'กรุณาแจ้งแอดมินให้กด "รีเซ็ตรหัสผ่าน" ใหม่ แล้วใช้รหัสชั่วคราวชุดใหม่'
              : msg);
          return;
        }
        savedPassword = newPassword;

        // รหัสใน Auth เพิ่งเปลี่ยน เซสชันเดิมใช้ต่อไม่ได้ ต้องเข้าใหม่ด้วยรหัสใหม่
        try {
          await supabase.auth.signInWithPassword(
            email: FirebaseService.authEmailForUsername(username),
            password: newPassword,
          );
        } catch (e) {
          debugPrint('⚠️  เข้าสู่ระบบด้วยรหัสใหม่ไม่สำเร็จ: $e');
        }

        userData['password'] = newPassword;
        if (_rememberMe) _passwordController.text = newPassword;
      }

      // 🔑 [ด่านตรวจที่ 3.1] ลืมรหัส → เจ้าหน้าที่อนุมัติแล้ว รหัส = เลขท้ายบัตร 6 หลัก
      //
      // ให้เลือก "ใช้เลขท้ายบัตรต่อ" หรือ "ตั้งรหัสเอง" ก่อนเข้าระบบ
      // (supabase/functions/password-reset — action choose ล้างสถานะให้)
      if (forgotStatus == 'cid_reset') {
        final choice = await _promptCidResetChoice();
        if (choice == null) {
          await supabase.auth.signOut();
          return;
        }
        if (choice.isNotEmpty) {
          // ตั้งรหัสใหม่แล้ว เซสชันเดิมอาจใช้ต่อไม่ได้ → เข้าใหม่ด้วยรหัสใหม่
          final storedUsername =
              (userData['username'] ?? username).toString().trim();
          try {
            await supabase.auth.signInWithPassword(
              email: FirebaseService.authEmailForUsername(storedUsername),
              password: choice,
            );
          } catch (e) {
            debugPrint('⚠️  เข้าสู่ระบบด้วยรหัสใหม่ไม่สำเร็จ: $e');
          }
          savedPassword = choice;
          userData['password'] = choice;
          if (_rememberMe) _passwordController.text = choice;
        }
        userData['forgotPasswordStatus'] = null;
      }

      // ✅ ผ่านทุกด่าน = ล็อกอินสำเร็จ (ไม่ต้องพึ่ง FirebaseAuth อีกต่อไป)
      loginSuccess = true;

      // ชื่อโรงเรียนมาจากตาราง Schools — อ่านได้ต่อเมื่อล็อกอินแล้ว (RLS)
      // โหลดตรงนี้เพื่อให้ใบลาที่เปิดหลังจากนี้ได้ชื่อจริง ไม่ใช่ค่าสำรอง
      // force: คนก่อนหน้าบนเครื่องนี้อาจอยู่คนละโรงเรียน ห้ามใช้ค่าเก่าค้าง
      await SchoolInfo.load(force: true);
      // เก็บชื่อสิทธิ์ + id ลงใน userData ให้หน้าจออื่นใช้งานต่อได้เหมือนเดิม
      userData['role'] = effectiveRole;
      userData['permission'] = effectiveRole;
      userData['id'] = teacherDocId;

      // --- 🛡️ 5. เซฟเซสชันและเข้าสู่ระบบ ---
      if (loginSuccess) {
        final prefs = await SharedPreferences.getInstance();

        // 🧹 ล้างข้อมูลขยะจาก User คนก่อนหน้าทิ้งให้หมดครับ เพื่อความสะอาด 100% 🥇🏆
        await _clearSessionPrefs(prefs);

        if (_rememberMe) {
          await prefs.setBool('remember_me', true);
          await prefs.setString('saved_username', username);
          await prefs.setString('saved_password', savedPassword);
          if (citizenMode) {
            await prefs.setString('saved_citizen_id', citizenId);
          }
        } else {
          await prefs.remove('remember_me');
          await prefs.remove('saved_username');
          await prefs.remove('saved_password');
          await prefs.remove('saved_citizen_id');
        }

        await prefs.setBool('isLoggedIn', true);
        await prefs.setInt('loginAt', DateTime.now().millisecondsSinceEpoch);
        await prefs.setString('currentUser',
            userData['fullName'] ?? userData['name'] ?? 'ผู้ใช้งาน');
        await prefs.setString('userRole', effectiveRole);

        // 🛡️ บันทึกประวัติการเข้าใช้งานลง Supabase (ใช้ id_user) — ไม่แตะ Firebase
        await _firebaseService.logLogin(teacherPk);

        // 🚀 ขั้นสุดยอด: เซฟข้อมูลทั้งก้อนไว้ในเครื่อง พร้อมระบบป้องกัน JSON Error ขั้นเทพ 🥇🏆🏎️
        //
        // เติมชื่อจริงของ ตำแหน่ง/กลุ่มสาระ/วิทยฐานะ ก่อนเก็บ เพราะแถวดิบจาก
        // Teachers เก็บเป็น FK ตัวเลข หน้าจอที่อ่านแคชนี้ (เช่นการ์ดผู้ยื่นใบลา)
        // จะได้ไม่แสดงเป็น "-" ตอนเปิดหน้าครั้งแรก
        final enrichedUser = await _firebaseService.enrichTeacher(userData);

        final safeJson = jsonEncode({
          ...enrichedUser,
          'id': teacherDocId,
          'role': effectiveRole,
          'permission': effectiveRole,
        }, toEncodable: (item) {
          if (item is DateTime) return item.toIso8601String();
          return item.toString(); // Fallback โหดๆ สำหรับของแปลกครับ
        });

        await prefs.setString('userFullDataJson', safeJson);

        if (mounted) {
          Navigator.pushReplacement(context,
              MaterialPageRoute(builder: (ctx) => const ResponsiveLayout()));
        }
      }
    } catch (e) {
      _showError('เกิดข้อผิดพลาดในการเชื่อมต่อ: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: GoogleFonts.sarabun()),
        backgroundColor: const Color(0xFF0F172A)));
  }

  // 🔥 ฟังก์ชันแสดงหน้าจอ "ตรวจสอบตัวตน" (Forgot Password Dialog) ฉบับอัปเกรดพรีเมียม 100% 🕵️‍♂️🥇🏆
  // 🕵️‍♂️ ปฏิรูประบบกู้คืนรหัสผ่านพรีเมียมแบบ 2-Step ครับ 🥇🏆
  /// หน้าต่าง "แจ้งลืมรหัสผ่าน" — กรอกแค่ชื่อผู้ใช้ช่องเดียว
  ///
  /// ขั้นตอนใหม่: แจ้งแอดมิน -> กลับมาหน้าล็อกอินพร้อมชื่อผู้ใช้ที่กรอกไว้
  /// -> พอได้รหัสชั่วคราวก็พิมพ์ในช่องรหัสผ่านหน้าล็อกอินได้เลย
  /// ระบบจะเด้งให้ตั้งรหัสใหม่เองแล้วพาเข้าระบบต่อทันที (ดูที่ _login)
  void _showForgotPasswordDialog() {
    final recoverUserCtrl =
        TextEditingController(text: _usernameController.text.trim());
    bool isProcessing = false;
    String? errorText;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black.withValues(alpha: 0.6),
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        return Transform.scale(
          scale: Curves.easeOutBack.transform(anim1.value),
          child: Opacity(
            opacity: anim1.value,
            child: Center(
              child: SingleChildScrollView(
                child: StatefulBuilder(builder: (context, setDialogState) {
                  Future<void> submit() async {
                    final identifier = recoverUserCtrl.text.trim();
                    if (identifier.isEmpty) {
                      setDialogState(() => errorText =
                          'กรอกชื่อผู้ใช้ หรือเลขบัตรประชาชน');
                      return;
                    }
                    setDialogState(() {
                      isProcessing = true;
                      errorText = null;
                    });
                    try {
                      final message = await _firebaseService
                          .requestForgotPassword(identifier);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (!mounted) return;
                      // กรอกเป็นชื่อผู้ใช้ → เติมกลับไปที่หน้าล็อกอิน ไม่ต้องพิมพ์ซ้ำ
                      final isCid = RegExp(r'^\d{13}$')
                          .hasMatch(identifier.replaceAll(RegExp(r'[\s-]'), ''));
                      setState(() {
                        if (!isCid) _usernameController.text = identifier;
                        _passwordController.clear();
                      });
                      _showSuccessDialog('ส่งคำขอแล้ว', message);
                    } catch (e) {
                      setDialogState(() {
                        isProcessing = false;
                        errorText =
                            e.toString().replaceFirst('Exception: ', '');
                      });
                    }
                  }

                  return AlertDialog(
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(36)),
                    contentPadding: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    content: SizedBox(
                      width: 420,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildDialogHeader('แจ้งลืมรหัสผ่าน'),
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(36, 28, 36, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'กรอกชื่อผู้ใช้ หรือเลขบัตรประชาชนของคุณ\nแล้วรอเจ้าหน้าที่ติดต่อกลับ',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.sarabun(
                                      fontSize: 14,
                                      color: const Color(0xFF64748B)),
                                ),
                                const SizedBox(height: 20),
                                _buildDialogFieldLabel(
                                    'ชื่อผู้ใช้ หรือเลขบัตรประชาชน 13 หลัก'),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: recoverUserCtrl,
                                  enabled: !isProcessing,
                                  autofocus: true,
                                  onSubmitted: (_) => submit(),
                                  style: GoogleFonts.sarabun(fontSize: 15),
                                  decoration: InputDecoration(
                                    hintText: 'ชื่อผู้ใช้ หรือเลขบัตรประชาชน',
                                    prefixIcon: const Icon(
                                        Icons.person_outline_rounded,
                                        size: 20),
                                    filled: true,
                                    fillColor: const Color(0xFFF8FAFC),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                                if (errorText != null) ...[
                                  const SizedBox(height: 10),
                                  Text(errorText!,
                                      style: GoogleFonts.sarabun(
                                          fontSize: 12,
                                          color: Colors.red.shade700)),
                                ],
                                const SizedBox(height: 24),
                                SizedBox(
                                  width: double.infinity,
                                  height: 52,
                                  child: ElevatedButton(
                                    onPressed: isProcessing ? null : submit,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F172A),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                    ),
                                    child: isProcessing
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white))
                                        : Text('บันทึก',
                                            style: GoogleFonts.sarabun(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 24),
                            child: TextButton(
                              onPressed: isProcessing
                                  ? null
                                  : () => Navigator.pop(ctx),
                              child: Text('ยกเลิกและกลับหน้าเดิม',
                                  style: GoogleFonts.sarabun(
                                      color: const Color(0xFF94A3B8),
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        );
      },
    );
  }

  /// หน้าต่างบังคับตั้งรหัสใหม่ ทันทีหลังครูเข้าระบบด้วยรหัสชั่วคราว
  ///
  /// คืนรหัสใหม่ถ้าตั้งสำเร็จ หรือ null ถ้าครูกดยกเลิก
  Future<String?> _promptNewPasswordAfterReset() async {
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorText;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit() {
            final next = newCtrl.text.trim();
            final confirm = confirmCtrl.text.trim();
            if (next.length < 6) {
              setLocal(() => errorText = 'รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัว');
              return;
            }
            if (next != confirm) {
              setLocal(() => errorText = 'รหัสผ่านใหม่ทั้งสองช่องไม่ตรงกัน');
              return;
            }
            Navigator.pop(ctx, next);
          }

          Widget field(String label, TextEditingController ctrl,
                  {bool autofocus = false}) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: ctrl,
                  obscureText: true,
                  autofocus: autofocus,
                  onSubmitted: (_) => submit(),
                  style: GoogleFonts.sarabun(fontSize: 14),
                  decoration: InputDecoration(
                    labelText: label,
                    labelStyle: GoogleFonts.sarabun(fontSize: 13),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              );

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: Row(children: [
              const Icon(Icons.lock_reset_rounded, color: Color(0xFF0F172A)),
              const SizedBox(width: 10),
              Expanded(
                child: Text('ตั้งรหัสผ่านใหม่',
                    style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
              ),
            ]),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'คุณครูเข้าระบบด้วยรหัสชั่วคราว\nกรุณาตั้งรหัสผ่านใหม่เพื่อใช้งานครั้งต่อไปครับ',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, color: Colors.blueGrey)),
                  const SizedBox(height: 18),
                  field('รหัสผ่านใหม่', newCtrl, autofocus: true),
                  field('ยืนยันรหัสผ่านใหม่', confirmCtrl),
                  if (errorText != null)
                    Text(errorText!,
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: Colors.red.shade700)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: Text('ยกเลิก',
                    style: GoogleFonts.sarabun(color: Colors.grey.shade600)),
              ),
              ElevatedButton(
                onPressed: submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text('บันทึกและเข้าสู่ระบบ',
                    style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// หลังเข้าด้วยเลขท้ายบัตร 6 หลัก (เจ้าหน้าที่อนุมัติลืมรหัสแล้ว)
  ///
  /// คืน '' = ใช้เลขท้ายบัตรต่อ · คืนรหัสใหม่ = ตั้งรหัสเอง · null = ยกเลิก (ออกจากระบบ)
  /// บันทึกที่ server ในหน้าต่างนี้เลย ผิดพลาดก็แสดงในหน้าต่าง ไม่ปิด
  Future<String?> _promptCidResetChoice() async {
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool setOwn = false;
    bool busy = false;
    String? errorText;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Future<void> save(String? newPassword) async {
            if (newPassword != null) {
              if (newPassword.length < 6) {
                setLocal(() => errorText = 'รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัว');
                return;
              }
              if (newPassword != confirmCtrl.text.trim()) {
                setLocal(() => errorText = 'รหัสผ่านและยืนยันรหัสผ่านไม่ตรงกัน');
                return;
              }
            }
            setLocal(() {
              busy = true;
              errorText = null;
            });
            try {
              await _firebaseService.chooseCidResetPassword(
                  newPassword: newPassword);
              if (ctx.mounted) Navigator.pop(ctx, newPassword ?? '');
            } catch (e) {
              setLocal(() {
                busy = false;
                errorText = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          Widget field(String label, TextEditingController ctrl,
                  {bool autofocus = false}) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: ctrl,
                  obscureText: true,
                  autofocus: autofocus,
                  enabled: !busy,
                  onSubmitted: (_) => save(newCtrl.text.trim()),
                  style: GoogleFonts.sarabun(fontSize: 14),
                  decoration: InputDecoration(
                    labelText: label,
                    labelStyle: GoogleFonts.sarabun(fontSize: 13),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              );

          final primaryStyle = ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0F172A),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(46),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          );
          final secondaryStyle = OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          );

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: Row(children: [
              const Icon(Icons.key_rounded, color: Color(0xFF0F172A)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    setOwn ? 'ตั้งรหัสผ่านใหม่' : 'เลือกรหัสผ่านที่จะใช้ต่อ',
                    style: GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
              ),
            ]),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('ตอนนี้คุณเข้าระบบด้วยเลข 6 หลักท้ายของเลขบัตรประชาชน',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, color: Colors.blueGrey)),
                  const SizedBox(height: 18),
                  if (!setOwn) ...[
                    ElevatedButton(
                      onPressed: busy ? null : () => save(null),
                      style: primaryStyle,
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text('ใช้รหัสผ่านเลขท้ายบัตร 6 หลักต่อ',
                              style: GoogleFonts.sarabun(
                                  fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => setLocal(() {
                                setOwn = true;
                                errorText = null;
                              }),
                      style: secondaryStyle,
                      child: Text('ตั้งรหัสผ่านเอง',
                          style:
                              GoogleFonts.sarabun(fontWeight: FontWeight.bold)),
                    ),
                  ] else ...[
                    field('รหัสผ่าน', newCtrl, autofocus: true),
                    field('ยืนยันรหัสผ่าน', confirmCtrl),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => setLocal(() {
                                    setOwn = false;
                                    errorText = null;
                                  }),
                          style: secondaryStyle,
                          child: Text('ย้อนกลับ',
                              style: GoogleFonts.sarabun(
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed:
                              busy ? null : () => save(newCtrl.text.trim()),
                          style: primaryStyle,
                          child: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : Text('บันทึก',
                                  style: GoogleFonts.sarabun(
                                      fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ]),
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(errorText!,
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: Colors.red.shade700)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx, null),
                child: Text('ออกจากระบบ',
                    style: GoogleFonts.sarabun(color: Colors.grey.shade600)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDialogHeader(String title) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
        ),
      ),
      child: Column(
        children: [
          const Icon(Icons.shield_rounded, size: 48, color: Colors.white),
          const SizedBox(height: 16),
          Text(title,
              style: GoogleFonts.sarabun(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
        ],
      ),
    );
  }

  // 🏆 แสดงผลสำเร็จพรีเมียม
  void _showSuccessDialog(String title, String msg) {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_rounded,
                size: 72, color: Colors.green),
            const SizedBox(height: 24),
            Text(title,
                style: GoogleFonts.sarabun(
                    fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(msg,
                textAlign: TextAlign.center,
                style: GoogleFonts.sarabun(color: Colors.blueGrey)),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: () => Navigator.pop(c),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 54),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDialogFieldLabel(String t) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        t,
        style: GoogleFonts.sarabun(
          fontWeight: FontWeight.w600,
          fontSize: 13,
          color: const Color(0xFF64748B),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isMobile = screenWidth < 900;

    return Scaffold(
      backgroundColor:
          isMobile ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      body: Center(
        child: SingleChildScrollView(
          child: Container(
            // 📱 ในมือถือกางให้เต็มจอ 100% เลยครับ 🥇🏆
            width: isMobile ? screenWidth : 1000,
            height: isMobile ? null : 600,
            constraints: isMobile
                ? BoxConstraints(minHeight: MediaQuery.of(context).size.height)
                : null,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius:
                  isMobile ? BorderRadius.zero : BorderRadius.circular(24),
              boxShadow: isMobile
                  ? []
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      )
                    ],
            ),
            clipBehavior: Clip.antiAlias,
            child: isMobile
                ? Column(
                    children: [_buildLeftPanel(true), _buildRightPanel(true)])
                : Row(children: [
                    Expanded(flex: 4, child: _buildLeftPanel(false)),
                    Expanded(flex: 6, child: _buildRightPanel(false))
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _buildLeftPanel(bool isMobile) {
    return Container(
      height: isMobile ? 300 : double.infinity,
      color: const Color(0xFF0F172A),
      child: Stack(
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: DotPainter(),
          ),
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: isMobile ? 100 : 140,
                  height: isMobile ? 100 : 140,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2), width: 1),
                  ),
                  child: ClipOval(
                    child: Center(
                      child: SchoolLogo(
                        dataUrl: _savedLogo,
                        size: isMobile ? 76 : 116,
                        iconColor: Colors.white70,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  'ระบบวันลา',
                  style: GoogleFonts.sarabun(
                    color: Colors.white,
                    fontSize: isMobile ? 28 : 36,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 3,
                  decoration: BoxDecoration(
                    color: Colors.orangeAccent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Text(
                    SchoolInfo.fullName.trim().isEmpty
                        ? 'ยื่นใบลา ขอไปราชการ และพิมพ์แบบฟอร์มของครูและบุคลากร'
                        : 'ใบลาและไปราชการของครูและบุคลากร\n${SchoolInfo.fullName.trim()}',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sarabun(
                      color: Colors.white60,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightPanel(bool isMobile) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 20 : 60,
        vertical:
            isMobile ? 30 : 40, // 📏 ลด Padding แนวตั้งลงเพื่อกันล้นครับ 🥇
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isMobile) ...[
            Text(
              'เข้าสู่ระบบ',
              style: GoogleFonts.sarabun(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'ใช้ชื่อผู้ใช้และรหัสผ่านที่ได้จากผู้ดูแลระบบของโรงเรียน',
              style: GoogleFonts.sarabun(
                color: const Color(0xFF94A3B8),
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 32), // 📏 ลดช่องว่างลงครับ
          ] else
            const SizedBox(height: 10),
          if (_citizenMode) ...[
            _buildFieldLabel('เลขบัตรประชาชน'),
            const SizedBox(height: 6),
            TextField(
              controller: _citizenController,
              keyboardType: TextInputType.number,
              onChanged: (v) {
                if (_needPassword) {
                  setState(() => _needPassword = false);
                  _passwordController.clear();
                }
                final f = CitizenIdService.format(v);
                if (f != v) {
                  _citizenController.value = TextEditingValue(
                      text: f,
                      selection: TextSelection.collapsed(offset: f.length));
                }
              },
              decoration: InputDecoration(
                hintText: 'x-xxxx-xxxxx-xx-x',
                prefixIcon: const Icon(Icons.badge_outlined,
                    size: 20, color: Color(0xFF94A3B8)),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
              style: GoogleFonts.sarabun(color: Colors.black),
            ),
          ] else
            _buildFieldLabel('ชื่อผู้ใช้งาน'),
          if (!_citizenMode) const SizedBox(height: 6),
          if (!_citizenMode)
          TextField(
            controller: _usernameController,
            decoration: InputDecoration(
              hintText: 'ชื่อผู้ใช้',
              prefixIcon: const Icon(Icons.person_outline,
                  size: 20, color: Color(0xFF94A3B8)),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
            style: GoogleFonts.sarabun(color: Colors.black),
          ),
          if (_showPassword) ...[
            const SizedBox(height: 20), // 📏 ลดช่องว่างลงครับ
            _buildFieldLabel('รหัสผ่าน'),
            const SizedBox(height: 6),
            TextField(
              controller: _passwordController,
              obscureText: true,
              autofocus: _citizenMode,
              onSubmitted: (_) => _login(),
              decoration: InputDecoration(
                hintText: '••••••••',
                prefixIcon: const Icon(Icons.lock_outline,
                    size: 20, color: Color(0xFF94A3B8)),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
              style: GoogleFonts.sarabun(color: Colors.black),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _rememberMe,
                      onChanged: (v) =>
                          setState(() => _rememberMe = v ?? false),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                      activeColor: const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'จำการเข้าสู่ระบบ',
                    style: GoogleFonts.sarabun(
                        color: const Color(0xFF64748B), fontSize: 13),
                  ),
                ],
              ),
              TextButton(
                onPressed: _showForgotPasswordDialog,
                child: Text(
                  'ลืมรหัสผ่าน',
                  style: GoogleFonts.sarabun(
                    color: const Color(0xFF1E293B),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32), // 📏 ลดช่องว่างลงครับ
          ElevatedButton(
            onPressed: _isLoading ? null : _login,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              elevation: 0,
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'เข้าสู่ระบบ',
                        style: GoogleFonts.sarabun(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 10),
                      const Icon(Icons.arrow_forward, size: 18),
                    ],
                  ),
          ),
          if (_isNewSystemScreen)
            Center(
              child: TextButton(
                onPressed: _toggleLoginMode,
                child: Text(
                  _citizenMode
                      ? 'เข้าด้วยชื่อผู้ใช้ (แบบเดิม)'
                      : 'เข้าด้วยเลขบัตรประชาชน',
                  style: GoogleFonts.sarabun(
                    color: const Color(0xFF1E293B),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          // ติดตั้งลงเครื่อง (ซ่อนเองถ้าเปิดจากแอปที่ติดตั้งแล้ว)
          const SizedBox(height: 12),
          const InstallAppButton(),
        ],
      ),
    );
  }

  void _toggleLoginMode() {
    setState(() {
      _preferUsername = !_preferUsername;
      _needPassword = false;
    });
  }

  Widget _buildFieldLabel(String t) {
    return Text(
      t,
      style: GoogleFonts.sarabun(
        fontWeight: FontWeight.w600,
        fontSize: 13,
        color: const Color(0xFF64748B),
      ),
    );
  }
}

class DotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1.0;

    const spacing = 15.0;
    for (double x = 0; x < size.width; x += spacing) {
      for (double y = 0; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 0.8, paint);
      }
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
