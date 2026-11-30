import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/citizen_id_service.dart';
import '../services/firebase_service.dart';
import '../services/migration_service.dart';
import '../services/mobile_permission_migration.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../utils/web_platform.dart' as platform;
import 'line_settings_screen.dart';
import 'calendar_settings_tab.dart';
import 'school_settings_tab.dart';
import 'attendance_import_tab.dart';
import '../utils/admin_position.dart';
import '../utils/profile_image.dart';
import '../utils/school_info.dart';
import '../utils/staff_status.dart';
import '../widgets/thai_buddhist_calendar_widget.dart';
import '../theme/app_tokens.dart';

class UserManagementScreen extends StatefulWidget {
  final VoidCallback? onBack;
  const UserManagementScreen({super.key, this.onBack});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final FirebaseService _firebaseService = FirebaseService();
  late Stream<List<Map<String, dynamic>>> _usersStream =
      _firebaseService.getUsersStream();
  StateSetter? _formDialogSetState;
  BuildContext? _formDialogContext;
  bool _isSavingUser = false;
  String? _userFormError;
  int _usersPage = 0;
  int _usersPageSize = 10; // 0 means all matching users.

  /// true = แสดงเฉพาะคนที่ลาออก/เกษียณ/ย้าย, false = เฉพาะคนที่ยังทำงาน — ดู StaffStatus
  bool _showInactive = false;

  /// จำนวนคนพ้นสภาพในรายชื่อ (นับตอนกรอง ใช้แสดงบนปุ่มตัวกรอง)
  int _inactiveCount = 0;

  void _changeUsersPage(int page) {
    setState(() => _usersPage = page);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _refreshUsers() {
    if (mounted) {
      setState(() {
        _usersPage = 0;
        _usersStream = _firebaseService.getUsersStream();
      });
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }
  }

  void _updateUserForm(VoidCallback update) {
    if (!mounted) return;
    setState(update);
    _formDialogSetState?.call(() {});
  }

  Future<void> _openUserForm({Map<String, dynamic>? user}) async {
    _userFormError = null;
    if (user == null) {
      _resetForm();
    } else {
      _editUser(user);
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          _formDialogContext = dialogContext;
          _formDialogSetState = updateDialog;
          return PopScope(
            canPop: !_isSavingUser && !_isUploading,
            child: Dialog(
              insetPadding: const EdgeInsets.all(16),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: SizedBox(
                width: 600,
                child: SingleChildScrollView(child: _buildAddForm(true)),
              ),
            ),
          );
        },
      ),
    );
    _formDialogSetState = null;
    _formDialogContext = null;
    if (mounted) _resetForm();
  }

  Future<List<Map<String, dynamic>>>? _permsFuture;

  // Controllers
  final _nameController = TextEditingController();
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  final _adminPosController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  // เลขบัตรประชาชน (ตาราง TeacherCitizenIds แยกจาก Teachers)
  final _citizenController = TextEditingController();
  String _originalCitizen = '';
  final _photoController =
      TextEditingController(); // 📸 ตัวแปรสำหรับลิ้งค์รูปภาพโปรไฟล์จาก Drive ครับ
  bool _isUploading = false; // 🔄 สถานะกำลังอัปโหลดรูปขึ้น Cloud ครับ 🥇🏆
  final _scriptUrl =
      'https://script.google.com/macros/s/AKfycbx480ohowHypG_MdHVx_BBjNZ54bkZ-cMY4ryntLwbfK-qi8T30JFe3dU6EMVET_0OP/exec';
  final _profileFolderId =
      '1Gor8_V0nRjHU5qLYGke4EE86L1c2dB2k'; // โฟลเดอร์สำหรับเก็บรูปโปรไฟล์โดยเฉพาะครับ
  final _syncUrlController = TextEditingController(
      text:
          'https://docs.google.com/spreadsheets/d/1rei51ixTtvXGhxHkrApum6M_lpfGxDGr-QFMqB0_4c4/edit?gid=1827790500#gid=1827790500');
  final _scrollController = ScrollController();
  final _syncHorizontalScrollController =
      ScrollController(); // สำหรับตารางนำเข้าข้อมูลครับ 🥇

  String? _selectedPos = '---เลือก---';
  String? _selectedDept = '---เลือก---';
  String? _selectedRank = '---เลือก---';
  String? _selectedRole = 'ครู';
  bool _isEditing = false;
  String? _editingId;
  String _oldPhotoUrl =
      ''; // ตัวแปรเก็บลิ้งค์รูปภาพเดิมเพื่อเปรียบเทียบตอนลบขยะจากโฮสต์ครับ

  // Sync State
  List<Map<String, dynamic>> _syncPreview = [];
  bool _isFetchingSync = false;
  bool _isPerformingSync = false;
  String? _syncStatusMsg;
  final Set<String> _selectedMigrationCollections = <String>{};
  bool _migrationSelectionTouched = false;
  bool _isClearingImportTables = false;

  int _currentTab =
      0; // 0: ผู้ใช้งาน, 1: ข้อมูลพื้นฐาน, 2: สิทธิ์การเข้าถึง, 3: นำเข้าข้อมูล, 4: LINE, 5: ปีงบประมาณ, 6: วันหยุด, 7: วันทำงานพิเศษ
  int _permissionViewTab = 0; // 0: หน้า PC, 1: หน้ามือถือ

  // สีหลักตามสไตล์พรีเมียม
  final Color primaryColor = AppColors.text; // Slate 900
  final Color accentColor = const Color(0xFF3B82F6); // Blue 500
  final Color bgColor = AppColors.raised; // Slate 100
  final Color cardColor = Colors.white;

  List<String> _positions = ['---เลือก---'];
  List<String> _departments = ['---เลือก---'];
  Map<String, int> _masterOrderByKey = {};
  List<String> _ranks = ['---เลือก---'];
  List<String> _roles = ['ครู'];
  List<String> _adminPositions = ['ไม่มีตำแหน่งบริหาร'];

  // ── เปลี่ยนตำแหน่งบริหารในฟอร์ม (supabase/admin_position_history.sql) ──
  /// รายชื่อล่าสุดที่หน้าจอได้มา — ใช้บอกว่าใครดำรงตำแหน่งที่จะตั้งอยู่
  List<Map<String, dynamic>> _latestUsers = [];

  /// ตำแหน่งตอนเปิดฟอร์ม — เปลี่ยนจากค่านี้เท่านั้นจึงบันทึกเป็นประวัติ
  String _originalAdminPos = '';

  /// วันที่ตำแหน่งใหม่มีผล
  DateTime _adminPosEffective = DateTime.now();

  /// คนเดิมที่ดำรงตำแหน่งนี้พ้นตำแหน่งตั้งแต่วันเดียวกัน
  bool _adminPosReplace = true;

  /// id_user ของคนที่กำลังแก้ (user['id'] บางแถวเป็นรหัสจาก Firebase)
  int? _editingIdUser;

  /// ประวัติตำแหน่งของคนที่กำลังแก้ — แสดงในฟอร์ม ลบรายการที่บันทึกผิดได้
  List<AdminPositionPeriod> _editingAdminHistory = [];

  bool get _adminPosChanged =>
      _normAdminPos(_adminPosController.text) != _normAdminPos(_originalAdminPos);

  static String _normAdminPos(String v) =>
      AdminPosition.isNone(v) ? '' : v.trim();
  List<String> _leaveTypes = []; // 🔥 ตัวแปรสำหรับประเภทการลาครับ 🥇🏆
  List<String> _leaveReasons = []; // 📝 เหตุผลการลาที่ใช้เป็นตัวเลือกด่วน
  bool _isLoadingDropdowns = true;
  String _searchText = ''; // ตัวแปรสำหรับค้นหาแบบ Real-time ครับ
  int _masterSubTab = 0; // 🔥 ตัวแปรสำหรับสลับหมวดหมู่ข้อมูลพื้นฐานครับ 🥇🏆

  // 🔢 นิยามรหัสเมนูมาตรฐาน (ID Mapping) เพื่อความเสถียรครับ 🥇🏆🏎️
  final Map<int, String> _menuIdMapping = {
    0: 'แดชบอร์ด',
    1: 'รายงานสรุปการลา',
    2: 'ส่งใบลา',
    3: 'ประวัติการลา',
    4: 'จัดการระบบ', // ปรับชื่อให้ตรงกับ Sidebar ด้านซ้าย 100% ครับ
    5: 'บุคลากร (กลุ่มสาระ)',
    6: 'เว็บโรงเรียน',
    7: 'ประวัติการเข้าใช้งาน',
    8: 'ปฏิทินกิจกรรมส่วนกลาง',
    9: 'ไปราชการ / ประชุม',
    10: 'ลงเวลา',
  };

  final Map<int, String> _mobileMenuIdMapping = {
    0: 'สรุปผล',
    1: 'รายงาน',
    2: 'ส่งใบลา',
    3: 'ประวัติ',
    4: 'ระบบ',
    5: 'บุคลากร',
    7: 'เข้าใช้งาน',
    8: 'ปฏิทิน',
    9: 'ราชการ',
    10: 'ลงเวลา',
    -1: 'บัญชี',
  };

  // 🔥 รายชื่อเมนู/สิทธิ์ที่ต้องการควบคุมครับ 🔐
  final List<Map<String, dynamic>> _appFeatures = [
    {
      'id': 'user_mgmt',
      'name': 'การจัดการผู้ใช้',
      'icon': Icons.people_rounded
    },
    {
      'id': 'base_data',
      'name': 'ข้อมูลพื้นฐานระบบ',
      'icon': Icons.storage_rounded
    },
    {
      'id': 'approve_leave',
      'name': 'พิจารณาการลา',
      'icon': Icons.fact_check_rounded
    },
    {'id': 'reports', 'name': 'ดูรายงานสรุป', 'icon': Icons.assessment_rounded},
    {
      'id': 'calendar',
      'name': 'ปฏิทินส่วนกลาง',
      'icon': Icons.calendar_month_rounded
    },
  ];

  /// สิทธิ์ที่โรงเรียนนี้ใช้ได้ (ID_Roles, Accessrights, id_school)
  /// id_school ว่าง = สิทธิ์หลักของระบบ ใช้ทุกโรงเรียน — ดู roles_per_school.sql
  List<Map<String, dynamic>> _roleRows = [];

  /// ชื่อสิทธิ์หลักของระบบ (แก้ชื่อ/ลบไม่ได้)
  Set<String> get _coreRoleNames => {
        for (final r in _roleRows)
          if (r['id_school'] == null)
            (r['Accessrights'] ?? '').toString().trim()
      };

  int? _roleIdByName(String name) {
    for (final r in _roleRows) {
      if ((r['Accessrights'] ?? '').toString().trim() == name) {
        final id = r['ID_Roles'];
        return id is int ? id : int.tryParse('$id');
      }
    }
    return null;
  }

  /// คอลัมน์ตารางกำหนดสิทธิ์ — ตามตาราง roles ของโรงเรียนนี้
  /// สิทธิ์หลักเรียงแบบเดิมไว้หน้า แล้วตามด้วยสิทธิ์ที่โรงเรียนเพิ่มเอง
  List<String> get _permissionRoles {
    const coreOrder = ['ผู้ดูแลระบบ', 'ผู้บริหาร', 'ครู'];
    final names = _roleRows
        .map((r) => (r['Accessrights'] ?? '').toString().trim())
        .where((n) => n.isNotEmpty)
        .toList();
    if (names.isEmpty) return coreOrder;
    return [
      ...coreOrder.where(names.contains),
      ...names.where((n) => !coreOrder.contains(n)),
    ];
  }

  /// ข้อมูลพื้นฐานที่ใช้ร่วมกันทุกโรงเรียน: ตำแหน่ง / วิทยฐานะ / ประเภทการลา
  /// แก้ได้เฉพาะผู้ดูแลส่วนกลาง (ฐานข้อมูลบังคับด้วย RLS)
  bool get _masterTabIsShared =>
      _masterSubTab == 0 || _masterSubTab == 1 || _masterSubTab == 5;

  // 🔥 เก็บสถานะสิทธิ์การเข้าถึงแบบ Real-time ครับ (Page ID -> Role -> bool) 🥇🏆
  final Map<String, Map<String, bool>> _rolePermsState = {};

  @override
  void initState() {
    super.initState();
    _syncCurrentUserRole().whenComplete(_loadDropdownData);
    _loadLineSettings();
  }

  Future<void> _loadLineSettings() async {
    // ย้ายไปที่ LineSettingsScreen แล้วครับ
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

  Future<bool> _syncCurrentUserRole() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentUser = (prefs.getString('currentUser') ?? '').trim();
      final cachedJson = prefs.getString('userFullDataJson') ?? '';
      Map<String, dynamic> cachedUser = <String, dynamic>{};
      if (cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map) cachedUser = Map<String, dynamic>.from(decoded);
      }

      final cachedDocId = (cachedUser['id'] ?? '').toString().trim();
      final cachedUsername = (cachedUser['username'] ?? '').toString().trim();
      final cachedRole = _resolveEffectiveRole([
        cachedUser['role'],
        cachedUser['permission'],
        prefs.getString('userRole'),
      ]);

      final users = await _firebaseService.getUsersFromSupabase();
      Map<String, dynamic>? matchedUser;

      if (cachedDocId.isNotEmpty) {
        matchedUser = users.firstWhere(
          (u) => (u['id'] ?? '').toString().trim() == cachedDocId,
          orElse: () => {},
        );
      }
      if ((matchedUser == null || matchedUser.isEmpty) &&
          cachedUsername.isNotEmpty) {
        matchedUser = users.firstWhere(
          (u) => (u['username'] ?? '').toString().trim() == cachedUsername,
          orElse: () => {},
        );
      }
      if ((matchedUser == null || matchedUser.isEmpty) &&
          currentUser.isNotEmpty) {
        matchedUser = users.firstWhere(
          (u) =>
              (u['fullName'] ?? u['name'] ?? '').toString().trim() ==
              currentUser,
          orElse: () => {},
        );
      }

      if (matchedUser != null && matchedUser.isNotEmpty) {
        final role = _resolveEffectiveRole([
          matchedUser['role'],
          matchedUser['permission'],
          cachedRole,
        ]);
        await prefs.setString('userRole', role);
        await prefs.setString('userFullDataJson', jsonEncode(matchedUser));
        return true;
      }

      return currentUser.isNotEmpty;
    } catch (e) {
      debugPrint('Role sync failed: $e');
    }
    return false;
  }

  String _masterIdFieldForCollection(String collection) {
    switch (collection) {
      case 'Positions':
        return 'ID_Positions';
      case 'Academics':
        return 'ID_Academics';
      case 'Departments':
        return 'ID_Departments';
      case 'Roles':
        return 'ID_Roles';
      case 'AdminRoles':
        return 'ID_AdminRoles';
      case 'LeaveTypes':
        return 'id_leaveType';
      case 'LeaveReasons':
        return 'id_leaveReason';
      default:
        return '';
    }
  }

  String _masterNameFieldForCollection(String collection) {
    switch (collection) {
      case 'Positions':
        return 'ตำแหน่ง';
      case 'Academics':
        return 'วิทยฐานะ';
      case 'Departments':
        return 'แผนก_กลุ่มสาระ';
      case 'Roles':
        return 'สิทธิ์การเข้าถึง';
      case 'AdminRoles':
        return 'ตำแหน่งบริหาร';
      case 'LeaveTypes':
        return 'ประเภทการลา';
      case 'LeaveReasons':
        return 'เหตุผลการลา';
      default:
        return 'Value';
    }
  }

  String _masterOrderKey(String collection, String value) {
    return '$collection::$value';
  }

  Future<Map<String, int>> _loadMasterOrderByKey() async {
    const collections = [
      'Positions',
      'Academics',
      'Departments',
      'Roles',
      'AdminRoles',
      'LeaveTypes',
      'LeaveReasons',
    ];
    final orders = <String, int>{};
    final client = Supabase.instance.client;

    for (final collection in collections) {
      final idField = _masterIdFieldForCollection(collection);
      final nameField = _masterNameFieldForCollection(collection);
      try {
        final rows = await client
            .from(_supabaseTableAndNameField(collection).$1)
            .select();
        for (final row in (rows as List)) {
          final name = (row[nameField] ?? row['Value'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          final order = _toIntValue(row[idField]);
          if (order > 0) {
            orders[_masterOrderKey(collection, name)] = order;
          }
        }
      } catch (_) {}
    }

    return orders;
  }

  Future<void> _loadDropdownData() async {
    try {
      // 🛡️ ดึงข้อมูลทั้งหมดแบบ "ขนาน" (Parallel) เพื่อความรวดเร็วสูงสุดครับ 🏎️🚀
      final results = await Future.wait([
        _firebaseService.getPositions(),
        _firebaseService.getDepartments(),
        _firebaseService.getAcademics(),
        _firebaseService.getPermissions(),
        _firebaseService.getAdminRoles(),
        _firebaseService.getLeaveTypes(),
        _firebaseService.getLeaveReasons(),
        _loadMasterOrderByKey(),
        _firebaseService.getRoleRowsFromSupabase(),
      ]);

      final pos = results[0] as List<String>;
      final dep = results[1] as List<String>;
      final rnk = results[2] as List<String>;
      final pms = results[3] as List<String>;
      final adm = results[4] as List<String>;
      final lvt = results[5] as List<String>;
      final lvr = results[6] as List<String>;
      final masterOrders = results[7] as Map<String, int>;
      final roleRows = results[8] as List<Map<String, dynamic>>;

      setState(() {
        if (roleRows.isNotEmpty) _roleRows = roleRows;
        if (pos.isNotEmpty) _positions = ['---เลือก---', ...pos];
        if (dep.isNotEmpty) _departments = ['---เลือก---', ...dep];
        _masterOrderByKey = masterOrders;
        if (rnk.isNotEmpty) _ranks = ['---เลือก---', ...rnk];
        if (pms.isNotEmpty) _roles = pms;
        if (adm.isNotEmpty) _adminPositions = adm;
        if (lvt.isNotEmpty) _leaveTypes = lvt; // 🥇 เชื่อมต่อข้อมูล
        _leaveReasons = lvr;

        // 🔥 เริ่มต้นสถานะสิทธิ์สำหรับแต่ละบทบาทครับ
        for (var role in _roles) {
          if (role.contains('เลือก')) continue;
          _rolePermsState[role] = {};
          for (var feature in _appFeatures) {
            String fid = feature['id'];
            // ค่าเริ่มต้น: แอดมินได้หมด ครู/ทำได้แค่บางส่วน
            bool hasInitial = role == 'ผู้ดูแลระบบ' ||
                (role == 'ผู้บริหาร' && fid != 'user_mgmt');
            _rolePermsState[role]![fid] = hasInitial;
          }
        }

        _isLoadingDropdowns = false;
      });
    } catch (e) {
      debugPrint("Error loading dropdowns: $e");
      if (mounted) {
        setState(() => _isLoadingDropdowns = false);
      }
    }
  }

  Future<void> _saveUser() async {
    if (_isSavingUser || _isUploading) return;
    if (_nameController.text.isEmpty ||
        _userController.text.isEmpty ||
        (!_isEditing && _passController.text.isEmpty) ||
        _selectedDept == '---เลือก---' ||
        _selectedPos == '---เลือก---') {
      _updateUserForm(() => _userFormError = 'กรุณากรอกข้อมูลให้ครบถ้วนครับ');
      return;
    }
    final citizenProblem = CitizenIdService.problem(_citizenController.text);
    if (citizenProblem != null) {
      _updateUserForm(
          () => _userFormError = 'เลขบัตรประชาชน: $citizenProblem');
      return;
    }
    final citizenChanged =
        CitizenIdService.clean(_citizenController.text) != _originalCitizen;

    final data = {
      'fullName': _nameController.text,
      'username': _userController.text,
      'password': _passController.text,
      'position': _selectedPos,
      'department': _selectedDept,
      'academicStanding': _selectedRank,
      'ID_Academics': _selectedRank,
      'วิทยฐานะ': _selectedRank,
      'role': _selectedRole,
      'permission': _selectedRole,
      'ตำแหน่งงานบริหาร': _adminPosController.text,
      'email': _emailController.text.trim(),
      'phone': _phoneController.text.trim(),
      'profileImage': _photoController.text,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    // ตอนแก้ไข ช่องรหัสผ่านว่าง = ไม่เปลี่ยน (รหัสเก็บแยกในตาราง
    // TeacherPasswords แล้ว ฟอร์มจึงไม่มีรหัสเดิมให้ส่งกลับ)
    if (_isEditing && _passController.text.isEmpty) data.remove('password');

    _updateUserForm(() {
      _isSavingUser = true;
      _userFormError = null;
    });

    try {
      await _syncCurrentUserRole();

      if (_isEditing && _editingId != null) {
        String newPhoto = _photoController.text;

        if (_oldPhotoUrl.trim().isNotEmpty && _oldPhotoUrl != newPhoto) {
          await _firebaseService.deleteDriveFileStrict(_oldPhotoUrl);
        }

        final updateData = Map<String, dynamic>.from(data);
        updateData.remove('password');
        if (_adminPosChanged && _editingIdUser != null) {
          // บันทึกเป็นประวัติก่อนแก้ทะเบียน — ฐานข้อมูลเก็บตำแหน่งเดิมเป็นประวัติ
          // ช่วงก่อนหน้าให้ก่อน ถ้าแก้ทะเบียนก่อน ตำแหน่งเดิมจะหายไปจากประวัติ
          final recorded = await _firebaseService.assignAdminPosition(
            idUser: _editingIdUser!,
            roleName: _adminPosController.text,
            start: _adminPosEffective,
            replace: _adminPosReplace,
          );
          // บันทึกประวัติแล้ว ฐานข้อมูลตั้งตำแหน่ง "วันนี้" ให้เอง — ถ้าเขียนทับ
          // ตำแหน่งที่ตั้งล่วงหน้าจะมีผลทันทีแทนที่จะรอวันที่มีผล
          if (recorded) updateData.remove('ตำแหน่งงานบริหาร');
        } else if (!_adminPosChanged) {
          // ไม่ได้เปลี่ยนตำแหน่ง — ไม่ต้องเขียน (กันทับตำแหน่งที่ตั้งล่วงหน้าไว้)
          updateData.remove('ตำแหน่งงานบริหาร');
        }
        await _firebaseService.updateUser(_editingId!, updateData);
        if (citizenChanged && _editingIdUser != null) {
          await _saveCitizenId(_editingIdUser!);
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('แก้ไขข้อมูลเรียบร้อยแล้ว')));
        }
      } else {
        // คนใหม่ที่มีตำแหน่งบริหาร: สร้างก่อนแบบไม่มีตำแหน่ง แล้วบันทึกตำแหน่ง
        // เป็นประวัติตามวันที่มีผล — ถ้าใส่ตำแหน่งไปตอนสร้าง ระบบจะถือว่า
        // ดำรงตำแหน่งมาตั้งแต่ก่อนเริ่มบันทึก ใบลาเก่าจะขึ้นชื่อคนใหม่
        final wantsPosition = !AdminPosition.isNone(_adminPosController.text);
        final insertData = {
          ...data,
          'timestamp': DateTime.now().toIso8601String(),
        };
        if (wantsPosition) insertData.remove('ตำแหน่งงานบริหาร');
        final newId = await _firebaseService.addUser(insertData);
        if (citizenChanged && newId != null) await _saveCitizenId(newId);
        if (wantsPosition && newId != null) {
          final recorded = await _firebaseService.assignAdminPosition(
            idUser: newId,
            roleName: _adminPosController.text,
            start: _adminPosEffective,
            replace: _adminPosReplace,
          );
          if (!recorded) {
            // ฐานข้อมูลยังไม่มีระบบประวัติ — บันทึกลงทะเบียนแบบเดิม
            await _firebaseService.updateUser(
                '$newId', {'ตำแหน่งงานบริหาร': _adminPosController.text});
          }
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('บันทึกผู้ใช้ใหม่เรียบร้อยแล้ว')));
        }
      }
      if (!mounted) return;
      _updateUserForm(() => _isSavingUser = false);
      final dialogContext = _formDialogContext;
      if (dialogContext != null && dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      _refreshUsers();
    } catch (e) {
      _updateUserForm(() => _userFormError = 'เกิดข้อผิดพลาด: $e');
    } finally {
      _updateUserForm(() => _isSavingUser = false);
    }
  }

  /// บันทึกเลขบัตรหลังบันทึกผู้ใช้แล้ว — ถ้าไม่ผ่าน ข้อมูลผู้ใช้บันทึกไปแล้ว
  /// แจ้งให้ชัดว่าเหลือแค่เลขบัตร
  Future<void> _saveCitizenId(int idUser) async {
    try {
      await CitizenIdService.save(idUser, _citizenController.text);
      _originalCitizen = CitizenIdService.clean(_citizenController.text);
    } catch (e) {
      throw Exception('บันทึกข้อมูลผู้ใช้แล้ว แต่เลขบัตรประชาชนไม่ถูกบันทึก — '
          '${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _loadCitizenId(int idUser) async {
    final value = await CitizenIdService.fetch(idUser);
    if (!mounted || _editingIdUser != idUser) return;
    _updateUserForm(() {
      _originalCitizen = CitizenIdService.clean(value);
      _citizenController.text = CitizenIdService.format(value);
    });
  }

  void _editUser(Map<String, dynamic> user) {
    setState(() {
      _isEditing = true;
      _editingId = user['id'];
      _nameController.text =
          user['fullName']?.toString() ?? user['name']?.toString() ?? '';
      _userController.text = user['username']?.toString() ?? '';
      // รหัสผ่านไม่อยู่ในแถว Teachers แล้ว (ความปลอดภัยข้อ 3) — ดูได้จากปุ่ม
      // "ดูรหัสผ่าน" ที่ยืนยันตัวตนผ่าน Edge Function แทน
      _passController.clear();
      _selectedPos = user['position'] ?? '---เลือก---';
      _selectedDept = user['department'] ?? '---เลือก---';
      _selectedRank =
          user['academicStanding'] ?? user['วิทยฐานะ'] ?? '---เลือก---';
      _selectedRole = user['role'] ??
          user['permission'] ??
          'ครู'; // ตรวจสอบทั้งสองฟิลด์ครับ
      _adminPosController.text = user['ตำแหน่งงานบริหาร'] ?? '';
      _originalAdminPos = _adminPosController.text;
      _adminPosEffective = DateTime.now();
      _adminPosReplace = true;
      _editingIdUser = int.tryParse('${user['id_user'] ?? ''}');
      _editingAdminHistory = AdminPosition.historyOf(user);
      _emailController.text = user['email']?.toString() ?? '';
      _phoneController.text = user['phone']?.toString() ?? '';
      _photoController.text = user['profileImage'] ?? ''; // ดึงข้อมูลรูปภาพ
      _oldPhotoUrl = _photoController
          .text; // 🥇 เก็บรูปภาพเดิมไว้เผื่อกรณีทีมีการลบ/เปลี่ยนรูป
      _citizenController.clear();
      _originalCitizen = '';
    });
    if (_editingIdUser != null) _loadCitizenId(_editingIdUser!);
  }

  void _resetForm() {
    setState(() {
      _isEditing = false;
      _editingId = null;
      _nameController.clear();
      _userController.clear();
      _passController.clear();
      _adminPosController.clear();
      _selectedPos = '---เลือก---';
      _selectedDept = '---เลือก---';
      _selectedRank = '---เลือก---';
      _selectedRole = 'ครู';
      _adminPosController.text = 'ไม่มีตำแหน่งบริหาร';
      _originalAdminPos = _adminPosController.text;
      _adminPosEffective = DateTime.now();
      _adminPosReplace = true;
      _editingIdUser = null;
      _editingAdminHistory = [];
      _emailController.clear();
      _phoneController.clear();
      _citizenController.clear();
      _originalCitizen = '';
      _photoController.clear(); // 📸 ล้างข้อมูลรูปภาพ
    });
  }

  // 🔥 ฟังก์ชันลบผู้ใช้งานพร้อมระบบยืนยันครับ 🥇🏆
  Future<void> _deleteUser(Map<String, dynamic> user) async {
    String? id = user['id'];
    String name = user['fullName'] ?? '';

    if (id == null) return;

    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ยืนยันการลบ',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
        content: Text(
            'คุณต้องการลบรายชื่อ $name ใช่หรือไม่?\nการดำเนินการนี้ไม่สามารถย้อนกลับได้ครับ',
            style: GoogleFonts.sarabun()),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child:
                  const Text('ยกเลิก', style: TextStyle(color: AppColors.textMuted))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.negative, foregroundColor: Colors.white),
              child: const Text('ยืนยันลบข้อมูล')),
        ],
      ),
    );

    if (confirm == true) {
      try {
        // 🔥 หลังจากลบใน Firebase แล้ว ก็สั่งลบขยะข้ามไปใน Google Drive ทิ้งด้วย 🥇
        final driveUrls = <String>{
          user['profileImage']?.toString() ?? '',
          user['photoUrl']?.toString() ?? '',
          user['profilePhoto']?.toString() ?? '',
          user['medicalCertificate']?.toString() ?? '',
        }..removeWhere((url) => url.trim().isEmpty);

        for (final url in driveUrls) {
          await _firebaseService.deleteDriveFileStrict(url);
        }

        await _firebaseService.deleteUser(id);
        _refreshUsers();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('ลบข้อมูลเรียบร้อยแล้ว')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('เกิดข้อผิดพลาด: $e')));
        }
      }
    }
  }

  // 🔥 ฟังก์ชันเลือกรูปโปรไฟล์และส่งขึ้น Google Drive ผ่าน Script โดยตรงครับ (Real Cloud Storage) 🏎️🚀🏆
  //
  // การเลือกไฟล์และย่อรูปย้ายไปอยู่ใน utils/web_platform.dart แล้ว
  // เพราะต้องใช้ DOM ซึ่งมีเฉพาะบนเว็บ ทำให้ build แอปมือถือไม่ผ่าน
  Future<void> _pickProfileImage() async {
    final compressedData = await platform.pickAndCompressImage();
    if (compressedData == null) return; // ผู้ใช้กดยกเลิก หรือไม่รองรับบนอุปกรณ์นี้

    // 🔄 เริ่มกระบวนการส่งขึ้น Google Drive ครับ 🏎️💨
    _updateUserForm(() => _isUploading = true);

    try {
      final resBody = await _firebaseService.uploadDriveFile(
        fileData: compressedData,
        fileName: "Profile_${DateTime.now().millisecondsSinceEpoch}.jpg",
        mimeType: "image/jpeg",
        folderType: 'profile',
        folderId: _profileFolderId,
      );

      setState(() {
        // 🥇 บันทึกลิ้งค์ Drive จริงๆ ลงฐานข้อมูลครับ
        _photoController.text = resBody['url'];
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('อัปโหลดรูปภาพขึ้น Google Drive สำเร็จ')));
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('เกิดข้อผิดพลาดในการอัปโหลด: $err')));
      }
    } finally {
      if (mounted) _updateUserForm(() => _isUploading = false);
    }
  }

  // 🚀 เมนูเลือกวิธีจัดการรูปโปรไฟล์ครับ 🥇🏆
  void _showPhotoOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: AppColors.raised,
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 24),
            Text('จัดการรูปโปรไฟล์',
                style: GoogleFonts.sarabun(
                    fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 32),
            ListTile(
              leading: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      shape: BoxShape.circle),
                  child: const Icon(Icons.add_a_photo_outlined,
                      color: AppColors.accent)),
              title: Text('เลือกรูปภาพจากเครื่อง (ย่อขนาดอัตโนมัติ)',
                  style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
              subtitle: Text('อัปโหลดไฟล์จากในคอมพิวเตอร์หรือมือถือครับ',
                  style: GoogleFonts.sarabun(fontSize: 12)),
              onTap: () {
                Navigator.pop(ctx);
                _pickProfileImage();
              },
            ),
            const Divider(height: 24),
            ListTile(
              leading: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.1),
                      shape: BoxShape.circle),
                  child: const Icon(Icons.link_rounded, color: AppColors.pending)),
              title: Text('ใช้ลิ้งค์จาก Google Drive',
                  style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
              subtitle: Text(
                  'นำลิ้งก์แชร์จาก Drive มาวางเพื่อใช้งานแบบ Cloud ครับ',
                  style: GoogleFonts.sarabun(fontSize: 12)),
              onTap: () {
                Navigator.pop(ctx); /* เลื่อนไปโฟกัสช่องกรอกข้อมูล */
              },
            ),
            const Divider(height: 24),
            ListTile(
              leading: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      shape: BoxShape.circle),
                  child: const Icon(Icons.delete_outline_rounded,
                      color: AppColors.negative)),
              title: Text('ลบรูปภาพโปรไฟล์',
                  style: GoogleFonts.sarabun(
                      fontWeight: FontWeight.w600, color: AppColors.negative)),
              subtitle: Text(
                  'นำรูปภาพออกจากผู้พัฒนานี้เพื่อกลับไปใช้ค่าเริ่มต้นครับ',
                  style: GoogleFonts.sarabun(fontSize: 12)),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _photoController.clear(); // 🗑️ ล้างลิ้งค์รูปภาพ
                });
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('นำรูปภาพออกเรียบร้อยแล้ว')));
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  // 🔄 Modal Popup แสดงความคืบหน้าการ Export & Import ไป Supabase
  String _migrationTableGroup(String table) {
    switch (table) {
      case 'Teachers':
      case 'UserRoles':
      case 'LoginLogs':
        return 'ผู้ใช้งาน';
      case 'Leaves':
      case 'LeaveTypes':
      case 'FiscalRounds':
      case 'SpecialHolidays':
      case 'SpecialWorkingDays':
        return 'การลา';
      case 'Permissions':
      case 'MobilePermissions':
      case 'Roles':
      case 'AdminRoles':
        return 'สิทธิ์';
      default:
        return 'ข้อมูลพื้นฐาน';
    }
  }

  IconData _migrationTableIcon(String table) {
    switch (table) {
      case 'Teachers':
        return Icons.groups_rounded;
      case 'UserRoles':
        return Icons.manage_accounts_rounded;
      case 'Leaves':
        return Icons.assignment_rounded;
      case 'LoginLogs':
        return Icons.history_rounded;
      case 'Permissions':
      case 'MobilePermissions':
        return Icons.admin_panel_settings_rounded;
      case 'Roles':
      case 'AdminRoles':
        return Icons.badge_rounded;
      case 'LeaveTypes':
      case 'FiscalRounds':
        return Icons.event_note_rounded;
      default:
        return Icons.table_chart_rounded;
    }
  }

  Future<List<String>?> _selectMigrationCollections() async {
    final allCollections = MigrationService.allCollections;
    final selected = {
      for (final c in allCollections)
        c: !_migrationSelectionTouched ||
            _selectedMigrationCollections.contains(c)
    };

    final confirmed = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final selectedCount = selected.values.where((v) => v).length;
          final allChecked = selectedCount == allCollections.length;
          final selectedCollections =
              MigrationService.collectionsFromSelection(selected);

          return Dialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            backgroundColor: Colors.transparent,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final screen = MediaQuery.of(context).size;
                final dialogWidth =
                    screen.width < 1120 ? screen.width - 48 : 1080.0;
                final dialogHeight =
                    screen.height < 720 ? screen.height - 48 : 640.0;

                return Container(
                  width: dialogWidth,
                  height: dialogHeight,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F7FB),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x330F172A),
                        blurRadius: 36,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: AppColors.raised,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(Icons.compare_arrows_rounded,
                                color: AppColors.accent),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('นำเข้าข้อมูลบุคลากร',
                                    style: GoogleFonts.sarabun(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.text)),
                                const SizedBox(height: 3),
                                Text(
                                  'เลือก table จาก Firebase เพื่อนำเข้า Supabase ตามลำดับ dependency อัตโนมัติ',
                                  style: GoogleFonts.sarabun(
                                      fontSize: 13,
                                      color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                                '$selectedCount/${allCollections.length} table',
                                style: GoogleFonts.sarabun(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.accent)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0F0F172A),
                              blurRadius: 18,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: allChecked,
                              activeColor: AppColors.accent,
                              onChanged: (v) => setDialogState(() {
                                for (final c in allCollections) {
                                  selected[c] = v ?? false;
                                }
                              }),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text('เลือกทั้งหมด',
                                  style: GoogleFonts.sarabun(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.text)),
                            ),
                            Text(
                              selectedCollections.isEmpty
                                  ? 'ยังไม่ได้เลือก table'
                                  : 'ลำดับนำเข้า: ${selectedCollections.take(4).join(' → ')}${selectedCollections.length > 4 ? ' → ...' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.sarabun(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: GridView.builder(
                          itemCount: allCollections.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            childAspectRatio: 4.7,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                          itemBuilder: (_, index) {
                            final table = allCollections[index];
                            final checked = selected[table] ?? false;
                            return InkWell(
                              key: ValueKey('migration-dialog-$table'),
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => setDialogState(
                                  () => selected[table] = !checked),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  color: checked
                                      ? AppColors.accentSoft
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: checked
                                        ? const Color(0xFF93C5FD)
                                        : AppColors.line,
                                    width: checked ? 1.4 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: checked,
                                      activeColor: AppColors.accent,
                                      onChanged: (v) => setDialogState(
                                          () => selected[table] = v ?? false),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: checked
                                            ? AppColors.accentSoft
                                            : AppColors.raised,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(_migrationTableIcon(table),
                                          size: 18,
                                          color: checked
                                              ? AppColors.accent
                                              : AppColors.textMuted),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(table,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.sarabun(
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      AppColors.text)),
                                          const SizedBox(height: 2),
                                          Text(_migrationTableGroup(table),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.sarabun(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      AppColors.textMuted)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: selectedCount == 0
                                  ? null
                                  : () => _showMigrationSelectionSummary(
                                      selectedCollections),
                              icon: const Icon(Icons.schema_rounded),
                              label: Text('เปรียบเทียบที่เลือก',
                                  style: GoogleFonts.sarabun(
                                      fontWeight: FontWeight.w600)),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                foregroundColor: AppColors.accent,
                                side:
                                    const BorderSide(color: AppColors.textMuted),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: selectedCount == 0
                                  ? null
                                  : () =>
                                      Navigator.pop(ctx, selectedCollections),
                              icon: const Icon(Icons.cloud_upload_rounded),
                              label: Text('นำเข้าที่เลือก ($selectedCount)',
                                  style: GoogleFonts.sarabun(
                                      fontWeight: FontWeight.w600)),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                elevation: 0,
                                backgroundColor: AppColors.positive,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text('ยกเลิก',
                                style: GoogleFonts.sarabun(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted)),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );

    return confirmed;
  }

  List<String> _migrationInfoLines(List<String> lines) {
    return lines.where((line) {
      final isError = line.contains(' Error:') ||
          line.contains('schema Error:') ||
          line.startsWith('⏸️ ') ||
          line.startsWith(' ');
      return !isError;
    }).toList();
  }

  Map<String, List<int>> _migrationImportedCounts(List<String> lines) {
    final result = <String, List<int>>{};
    final patterns = [
      RegExp(r'^[^A-Za-z]*([A-Za-z]+):\s*(\d+)\s*(?:→|->)\s*(\d+)\s+imported'),
      RegExp(
          r'^[^A-Za-z]*([A-Za-z]+):\s*(\d+)\s+documents\s*(?:→|->)\s*(\d+)\s+menu rows imported'),
      RegExp(
          r'^[^A-Za-z]*([A-Za-z]+):\s*(\d+)\s*(?:→|->)\s*(\d+)\s+menu rows imported'),
      RegExp(
          r'^[^A-Za-z]*([A-Za-z]+):\s*(\d+)\s*(?:→|->)\s*(\d+)\s+role rows imported'),
    ];
    for (final line in lines) {
      for (final pattern in patterns) {
        final match = pattern.firstMatch(line);
        if (match != null) {
          final total = int.tryParse(match[2]!) ?? 0;
          final imported = int.tryParse(match[3]!) ?? 0;
          result[match[1]!] = [imported, total];
          break;
        }
      }
    }
    return result;
  }

  Map<String, List<String>> _migrationErrorsByTable(List<String> lines) {
    final result = <String, List<String>>{};
    for (final line in lines) {
      final isError = line.contains(' Error:') ||
          line.contains('schema Error:') ||
          line.startsWith('⏸️ ') ||
          line.startsWith(' ');
      if (!isError) continue;
      final table = line
          .split(RegExp(r'[:/]'))
          .first
          .replaceAll('⏸️', '')
          .replaceAll('', '')
          .trim();
      result.putIfAbsent(table.isEmpty ? 'ระบบ' : table, () => []).add(line);
    }
    return result;
  }

  Widget _migrationPanel({
    required String title,
    required IconData icon,
    required Color color,
    required Widget child,
    String? subtitle,
    VoidCallback? onCopyAll,
  }) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
            decoration: const BoxDecoration(
              color: Color(0xFFFBFDFF),
              border: Border(bottom: BorderSide(color: AppColors.line)),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: GoogleFonts.sarabun(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.sarabun(
                                fontSize: 12,
                                color: AppColors.textMuted)),
                      ],
                    ],
                  ),
                ),
                if (onCopyAll != null)
                  Tooltip(
                    message: 'คัดลอกข้อความทั้งหมดในช่องนี้',
                    child: InkWell(
                      onTap: onCopyAll,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.raised,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.copy_rounded,
                                size: 14, color: AppColors.textSecondary),
                            const SizedBox(width: 4),
                            Text('Copy ทั้งหมด',
                                style: GoogleFonts.sarabun(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _migrationEmptyState({
    required IconData icon,
    required String title,
    required String detail,
    required Color color,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: GoogleFonts.sarabun(
                    fontWeight: FontWeight.w600,
                    color: AppColors.text)),
            const SizedBox(height: 4),
            Text(detail,
                textAlign: TextAlign.center,
                style: GoogleFonts.sarabun(
                    fontSize: 12, color: AppColors.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _migrationInfoList(List<String> infoLines) {
    if (infoLines.isEmpty) {
      return _migrationEmptyState(
        icon: Icons.cloud_upload_outlined,
        title: 'ยังไม่มีข้อมูลนำเข้า',
        detail: 'รายละเอียดจะเพิ่มเข้ามาระหว่างการทำงาน',
        color: AppColors.accent,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: infoLines.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final line = infoLines[i];
        final isSuccess = line.contains('imported') || line.startsWith('');
        final isNote =
            line.startsWith('ℹ️') || line.contains('INSERT โดยไม่ส่ง PK');
        final color = isSuccess
            ? AppColors.positive
            : isNote
                ? AppColors.accent
                : AppColors.textMuted;
        final icon = isSuccess
            ? Icons.check_circle_rounded
            : isNote
                ? Icons.info_rounded
                : Icons.notes_rounded;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: .16)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(line,
                    style: GoogleFonts.sarabun(
                        fontSize: 12,
                        height: 1.35,
                        color: const Color(0xFF334155))),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: 'คัดลอกข้อความนี้',
                child: InkWell(
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: line));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('คัดลอกข้อความแล้ว',
                              style: GoogleFonts.sarabun()),
                          duration: const Duration(milliseconds: 1200),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.copy_rounded,
                        size: 14, color: AppColors.textMuted),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _migrationErrorList(Map<String, List<String>> errorsByTable) {
    if (errorsByTable.isEmpty) {
      return _migrationEmptyState(
        icon: Icons.verified_rounded,
        title: 'ยังไม่พบปัญหา',
        detail: 'ถ้ามีรายการค้าง จะถูกแยกตาม table ตรงนี้',
        color: AppColors.positive,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: errorsByTable.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, index) {
        final entry = errorsByTable.entries.elementAt(index);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7F7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.negativeSoft),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 18, color: AppColors.negative),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(entry.key,
                        style: GoogleFonts.sarabun(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.negative)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.negativeSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('${entry.value.length} รายการ',
                        style: GoogleFonts.sarabun(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.negative)),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'คัดลอกข้อผิดพลาดของ ${entry.key}',
                    child: InkWell(
                      onTap: () async {
                        final text =
                            '=== ${entry.key} (${entry.value.length} รายการ) ===\n${entry.value.join('\n')}';
                        await Clipboard.setData(ClipboardData(text: text));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                  'คัดลอกข้อผิดพลาดของ ${entry.key} แล้ว',
                                  style: GoogleFonts.sarabun()),
                              duration: const Duration(milliseconds: 1200),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.copy_rounded,
                            size: 15, color: AppColors.negative),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...entry.value.take(30).map((line) => Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ',
                            style: TextStyle(color: Color(0xFFB91C1C))),
                        Expanded(
                          child: Text(line,
                              style: GoogleFonts.sarabun(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: const Color(0xFF7F1D1D))),
                        ),
                      ],
                    ),
                  )),
              if (entry.value.length > 30)
                Text('แสดง 30 รายการแรกจาก ${entry.value.length} รายการ',
                    style: GoogleFonts.sarabun(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB91C1C))),
            ],
          ),
        );
      },
    );
  }

  Widget _migrationCountList(Map<String, List<int>> counts) {
    if (counts.isEmpty) {
      return _migrationEmptyState(
        icon: Icons.table_rows_rounded,
        title: 'ยังไม่มี record สำเร็จ',
        detail: 'จำนวนสำเร็จของแต่ละ table จะแสดงที่นี่',
        color: AppColors.positive,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: counts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, index) {
        final entry = counts.entries.elementAt(index);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.positiveSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.positiveSoft),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(entry.key,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.sarabun(
                        fontWeight: FontWeight.w600,
                        color: AppColors.positive)),
              ),
              Text('${entry.value[0]}/${entry.value[1]}',
                  style: GoogleFonts.sarabun(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.positive)),
              const SizedBox(width: 8),
              Tooltip(
                message: 'คัดลอกผลของ ${entry.key}',
                child: InkWell(
                  onTap: () async {
                    final text =
                        '${entry.key}: ${entry.value[0]}/${entry.value[1]}';
                    await Clipboard.setData(ClipboardData(text: text));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('คัดลอกผลของ ${entry.key} แล้ว',
                              style: GoogleFonts.sarabun()),
                          duration: const Duration(milliseconds: 1200),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.copy_rounded,
                        size: 15, color: AppColors.positive),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openMigrationProgressFromSelection(
      Iterable<String> selection) async {
    try {
      final all = MigrationService.allCollections;
      final selectedTables = selection.isEmpty ? all : selection;
      await _showMigrationProgressDialog(collections: selectedTables.toList());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('เปิดหน้าต่างนำเข้าไม่สำเร็จ: $e'),
          backgroundColor: AppColors.negative,
        ),
      );
    }
  }

  Future<void> _clearImportTablesFromSelection(
      Iterable<String> selection) async {
    if (_isClearingImportTables) return;
    final all = MigrationService.allCollections;
    final selectedTables = selection.isEmpty ? all : selection;
    final orderedTables =
        MigrationService.orderedCollectionsForImport(selectedTables);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('ล้างข้อมูลใน Supabase',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
        content: Text(
          'ต้องการล้างข้อมูล ${orderedTables.length} table ที่เลือกไว้หรือไม่? การล้างนี้จะใช้สิทธิ์ Supabase ของผู้ใช้ปัจจุบัน',
          style: GoogleFonts.sarabun(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('ยกเลิก', style: GoogleFonts.sarabun()),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.delete_sweep_rounded, size: 18),
            label: Text('ล้างข้อมูล',
                style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.negative,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isClearingImportTables = true);
    try {
      final cleared = await MigrationService.clearImportTables(
        collections: orderedTables,
        onLog: debugPrint,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(cleared.isEmpty
              ? 'ไม่พบตารางที่ล้างได้ หรือสิทธิ์ Supabase ไม่อนุญาต'
              : 'ล้างข้อมูลใน Supabase แล้ว ${cleared.length} table'),
          backgroundColor: cleared.isEmpty
              ? AppColors.pending
              : AppColors.positive,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('ล้างข้อมูลใน Supabase ไม่สำเร็จ: $e'),
          backgroundColor: AppColors.negative,
        ),
      );
    } finally {
      if (mounted) setState(() => _isClearingImportTables = false);
    }
  }

  /// 🔐 ยืนยันตัวตนแอดมินสำหรับหน้าต่างนำเข้าข้อมูล (ดึงจาก Firebase ผ่านสิทธิ์ admin)
  Future<void> _ensureFirebaseAuthAdmin({
    required void Function(String message) onLog,
  }) async {
    try {
      final auth = FirebaseAuth.instance;
      if (auth.currentUser != null) {
        onLog(
            ' Firebase Auth: บัญชีพร้อมใช้งาน (${auth.currentUser?.email ?? auth.currentUser?.uid})');
        return;
      }

      onLog(' กำลังยืนยันตัวตนแอดมินกับ Firebase Auth (admin)...');
      // กำหนด username: admin, password: 1234
      const adminEmail = 'admin@rbp.ac.th';
      const passwordsToTry = [
        '1234-SLA2026!',
        '1234',
        '123456',
        'admin1234',
      ];

      for (final pwd in passwordsToTry) {
        try {
          final uc = await auth.signInWithEmailAndPassword(
            email: adminEmail,
            password: pwd,
          );
          if (uc.user != null) {
            onLog(' ยืนยันตัวตน Firebase Auth สำเร็จ ($adminEmail)');
            return;
          }
        } catch (_) {
          // ลองรหัสผ่านรูปแบบอื่น
        }
      }

      // หากยังไม่มีบัญชีใน Firebase Auth ให้ลองสร้างบัญชี
      try {
        final uc = await auth.createUserWithEmailAndPassword(
          email: adminEmail,
          password: '1234-SLA2026!',
        );
        if (uc.user != null) {
          onLog(' สร้างและยืนยันตัวตน Firebase Auth สำเร็จ ($adminEmail)');
          return;
        }
      } catch (_) {
        // ข้ามหากไม่สามารถสร้างได้
      }

      if (auth.currentUser != null) {
        onLog(' Firebase Auth พร้อมใช้งาน (${auth.currentUser?.email})');
      } else {
        onLog(
            ' ไม่สามารถล็อกอิน Firebase Auth อัตโนมัติได้ — ดำเนินการต่อตามปกติ');
      }
    } catch (e) {
      onLog(' แจ้งเตือน Firebase Auth: $e');
    }
  }

  Future<void> _showMigrationProgressDialog({List<String>? collections}) async {
    final targetCollections = collections == null
        ? await _selectMigrationCollections()
        : MigrationService.orderedCollectionsForImport(
            List<String>.of(collections));
    if (targetCollections == null || targetCollections.isEmpty || !mounted) {
      return;
    }
    setState(() {
      _migrationSelectionTouched = true;
      _selectedMigrationCollections
        ..clear()
        ..addAll(targetCollections);
    });

    // สถานะความคืบหน้า (ใช้ ValueNotifier เพื่ออัปเดต UI ใน dialog แบบสด)
    final logs = ValueNotifier<List<String>>([
      'ลำดับนำเข้า: ${MigrationService.importOrderSummary(targetCollections)}',
      'ตารางที่เลือก: ${targetCollections.join(', ')}',
    ]);
    final progress = ValueNotifier<double?>(null); // null = indeterminate
    final currentStep = ValueNotifier<String>('กำลังเตรียมการ...');
    final finished = ValueNotifier<bool>(false);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        backgroundColor: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final screen = MediaQuery.of(context).size;
            final dialogWidth =
                screen.width < 1220 ? screen.width - 48 : 1220.0;
            final dialogHeight =
                screen.height < 760 ? screen.height - 48 : 704.0;
            return Container(
              width: dialogWidth,
              height: dialogHeight,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7FB),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x330F172A),
                    blurRadius: 36,
                    offset: Offset(0, 18),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ValueListenableBuilder<bool>(
                        valueListenable: finished,
                        builder: (_, done, __) => Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: done
                                ? AppColors.positiveSoft
                                : AppColors.raised,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            done
                                ? Icons.check_circle_rounded
                                : Icons.sync_rounded,
                            color: done
                                ? AppColors.positive
                                : const Color(0xFF8B5CF6),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ValueListenableBuilder<bool>(
                              valueListenable: finished,
                              builder: (_, done, __) => Text(
                                done
                                    ? 'นำเข้าเสร็จสิ้น'
                                    : 'กำลังนำเข้าข้อมูล...',
                                style: GoogleFonts.sarabun(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 22,
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            ValueListenableBuilder<String>(
                              valueListenable: currentStep,
                              builder: (_, step, __) => Text(
                                step,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.sarabun(
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ValueListenableBuilder<List<String>>(
                        valueListenable: logs,
                        builder: (_, lines, __) {
                          final counts = _migrationImportedCounts(lines);
                          final total =
                              counts.values.fold<int>(0, (a, b) => a + b[0]);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'สำเร็จ $total records',
                              style: GoogleFonts.sarabun(
                                fontWeight: FontWeight.w600,
                                color: AppColors.positive,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  ValueListenableBuilder<double?>(
                    valueListenable: progress,
                    builder: (_, value, __) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: value,
                            minHeight: 10,
                            backgroundColor: AppColors.line,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Color(0xFF8B5CF6)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          value == null
                              ? 'กำลังเตรียมข้อมูล'
                              : '${(value * 100).toStringAsFixed(0)}%',
                          style: GoogleFonts.sarabun(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ValueListenableBuilder<List<String>>(
                      valueListenable: logs,
                      builder: (_, lines, __) {
                        final infoLines = _migrationInfoLines(lines);
                        final errorsByTable = _migrationErrorsByTable(lines);
                        final counts = _migrationImportedCounts(lines);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 34,
                              child: _migrationPanel(
                                title: 'ข้อมูลนำเข้า',
                                subtitle: 'ขั้นตอนและรายละเอียดที่ถูกนำเข้า',
                                icon: Icons.cloud_upload_rounded,
                                color: AppColors.accent,
                                onCopyAll: infoLines.isEmpty
                                    ? null
                                    : () async {
                                        await Clipboard.setData(ClipboardData(
                                            text: infoLines.join('\n')));
                                        if (mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  'คัดลอกข้อความนำเข้าทั้งหมดแล้ว (${infoLines.length} บรรทัด)',
                                                  style: GoogleFonts.sarabun()),
                                              duration: const Duration(
                                                  milliseconds: 1500),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                        }
                                      },
                                child: _migrationInfoList(infoLines),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: 46,
                              child: _migrationPanel(
                                title: 'ตรวจสอบปัญหา',
                                subtitle: 'แยก error และรายการค้างตาม table',
                                icon: Icons.error_outline_rounded,
                                color: AppColors.negative,
                                onCopyAll: errorsByTable.isEmpty
                                    ? null
                                    : () async {
                                        final buffer = StringBuffer();
                                        errorsByTable.forEach((table, errs) {
                                          buffer.writeln(
                                              '=== $table (${errs.length} รายการ) ===');
                                          for (final e in errs) {
                                            buffer.writeln('• $e');
                                          }
                                          buffer.writeln();
                                        });
                                        await Clipboard.setData(ClipboardData(
                                            text: buffer.toString().trim()));
                                        if (mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  'คัดลอกปัญหาทั้งหมดแล้ว',
                                                  style: GoogleFonts.sarabun()),
                                              duration: const Duration(
                                                  milliseconds: 1500),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                        }
                                      },
                                child: _migrationErrorList(errorsByTable),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: 24,
                              child: _migrationPanel(
                                title: 'สำเร็จต่อ table',
                                subtitle: 'จำนวน record ที่นำเข้าได้',
                                icon: Icons.table_rows_rounded,
                                color: AppColors.positive,
                                onCopyAll: counts.isEmpty
                                    ? null
                                    : () async {
                                        final lines = counts.entries
                                            .map((e) =>
                                                '${e.key}: ${e.value[0]}/${e.value[1]}')
                                            .join('\n');
                                        await Clipboard.setData(
                                            ClipboardData(text: lines));
                                        if (mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  'คัดลอกสรุปจำนวนสำเร็จทั้งหมดแล้ว',
                                                  style: GoogleFonts.sarabun()),
                                              duration: const Duration(
                                                  milliseconds: 1500),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                        }
                                      },
                                child: _migrationCountList(counts),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: finished,
                      builder: (_, done, __) => ElevatedButton.icon(
                        onPressed: done ? () => Navigator.pop(ctx) : null,
                        icon: const Icon(Icons.close_rounded),
                        label: Text(done ? 'ปิด' : 'กำลังทำงาน...',
                            style: GoogleFonts.sarabun(
                                fontWeight: FontWeight.w600)),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(130, 46),
                          elevation: 0,
                          backgroundColor: done
                              ? AppColors.positive
                              : const Color(0xFFCBD5E1),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    // เริ่ม import พร้อมรายงานความคืบหน้าเข้า dialog
    try {
      // ข้อมูลใน Firebase เป็นของโรงเรียนแรก (โรงเรียนต้นทาง) ทั้งหมด
      // นำเข้าได้เฉพาะผู้ดูแลของโรงเรียนนั้นหรือผู้ดูแลส่วนกลาง และปลายทาง
      // ตายตัวเป็นโรงเรียนนั้นเสมอ — กันข้อมูลไปลงผิดโรงเรียน
      currentStep.value = 'กำลังตรวจโรงเรียนปลายทาง...';
      _importSchoolId = await _firebaseSourceSchoolId();
      if (_importSchoolId == null) {
        throw Exception('ไม่พบโรงเรียนในตาราง Schools');
      }
      if (!SchoolInfo.isSuperAdmin &&
          SchoolInfo.currentSchoolId != _importSchoolId) {
        throw Exception('ข้อมูลจาก Firebase เป็นของโรงเรียนต้นทาง '
            'นำเข้าได้เฉพาะผู้ดูแลระบบของโรงเรียนนั้นหรือผู้ดูแลส่วนกลาง');
      }
      logs.value = [
        ...logs.value,
        'ปลายทาง: โรงเรียน id_school $_importSchoolId (โรงเรียนต้นทางของ Firebase)',
      ];

      currentStep.value = 'กำลังยืนยันสิทธิ์ Firebase Auth...';
      await _ensureFirebaseAuthAdmin(
        onLog: (msg) => logs.value = [...logs.value, msg],
      );

      int total = 0;
      const pageHandledTables = {
        'AppConfig',
        'Teachers',
        'UserRoles',
        'Permissions',
        'MobilePermissions',
        'Leaves',
        'LoginLogs',
      };

      for (var i = 0; i < targetCollections.length; i++) {
        final table = targetCollections[i];
        progress.value = i / targetCollections.length;
        currentStep.value =
            'กำลังนำเข้า: $table (${i + 1}/${targetCollections.length})';

        if (pageHandledTables.contains(table)) {
          total += await _importPageHandledMigrationTables(
            [table],
            onLog: (msg) => logs.value = [...logs.value, msg],
            onStep: (_, __, ___) {},
          );
        } else {
          total += await MigrationService.exportAndImportToSupabase(
            collections: [table],
            targetSchoolId: _importSchoolId,
            onLog: (msg) => logs.value = [...logs.value, msg],
            onStep: (_, __, current) {
              if (current.startsWith('ข้าม ')) {
                currentStep.value = current;
              }
            },
          );
        }

        progress.value = (i + 1) / targetCollections.length;
      }

      currentStep.value = total == 0
          ? 'ไม่มีรายการนำเข้าสำเร็จ — ตรวจเหตุผลในบันทึก'
          : 'นำเข้าสำเร็จ $total records';
    } catch (e) {
      logs.value = [...logs.value, ' Error: $e'];
      currentStep.value = 'เกิดข้อผิดพลาด';
      progress.value = 0;
    } finally {
      finished.value = true;
    }
  }

  Future<int> _importPageHandledMigrationTables(
    List<String> tables, {
    required void Function(String message) onLog,
    required void Function(int done, int total, String current) onStep,
  }) async {
    final db = FirebaseFirestore.instanceFor(
      app: Firebase.app(),
      databaseId: 'school',
    );
    final supabase = Supabase.instance.client;
    var imported = 0;

    for (var i = 0; i < tables.length; i++) {
      final table = tables[i];
      onStep(i, tables.length, table);
      if (table == 'AppConfig') {
        imported += await _importAppConfigFromPage(db, supabase, onLog);
      } else if (table == 'Teachers') {
        imported += await _importTeachersFromPage(db, supabase, onLog);
      } else if (table == 'UserRoles') {
        imported += await _importUserRolesFromPage(db, supabase, onLog);
      } else if (table == 'Permissions') {
        imported += await _importPermissionsFromPage(db, supabase, onLog);
      } else if (table == 'MobilePermissions') {
        imported += await _importMobilePermissionsFromPage(db, supabase, onLog);
      } else if (table == 'Leaves') {
        imported += await _importLeavesFromPage(db, supabase, onLog);
      } else if (table == 'LoginLogs') {
        imported += await _importLoginLogsFromPage(db, supabase, onLog);
      }
      onStep(i + 1, tables.length, table);
    }
    return imported;
  }

  Future<int> _importAppConfigFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await supabase
          .from('appconfig')
          .select('ID_AppConfig,Description,"Key AppTitle",Value')
          .limit(0);
    } on PostgrestException catch (e) {
      // ตาราง appconfig ถูกลบไปแล้วในระบบใหม่ (ค่าที่เคยเก็บย้ายไป Settings /
      // AppSecrets) — ข้ามเงียบ ๆ ไม่ใช่ข้อผิดพลาด
      if (e.code == 'PGRST205') {
        onLog('AppConfig: ข้าม — ระบบใหม่ไม่ใช้ตาราง appconfig แล้ว');
      } else {
        onLog('AppConfig: ตรวจ schema ไม่สำเร็จ: $e');
      }
      return 0;
    } catch (e) {
      onLog('AppConfig: ตรวจ schema ไม่สำเร็จ: $e');
      return 0;
    }

    final snap = await db.collection('AppConfig').get();
    var success = 0;
    onLog('AppConfig -> appconfig: document fields -> key/value rows');

    for (final doc in snap.docs) {
      final data = doc.data();
      for (final entry in data.entries) {
        try {
          final key = '${doc.id}.${entry.key}';
          final value = entry.value is Map || entry.value is List
              ? jsonEncode(entry.value)
              : _toSupabaseValue(entry.value)?.toString();
          final record = <String, dynamic>{
            'Description': doc.id,
            'Key AppTitle': key,
            'Value': value,
          }..removeWhere((_, value) => value == null);

          final existing = await supabase
              .from('appconfig')
              .select('ID_AppConfig')
              .eq('"Key AppTitle"', key)
              .limit(1)
              .maybeSingle();
          // มีอยู่แล้วในระบบใหม่ = คงค่าเดิม (ระบบใหม่เป็นเจ้าของค่าตั้งค่า)
          if (existing == null) {
            await supabase.from('appconfig').insert(record);
          }
          success++;
        } catch (e) {
          onLog('AppConfig/${doc.id}.${entry.key} Error: $e');
        }
      }
    }

    onLog(
        'AppConfig: ${snap.docs.length} documents -> $success key/value rows imported');
    return success;
  }

  /// โรงเรียนปลายทางของการนำเข้ารอบนี้ (ตั้งตอนเริ่มนำเข้า)
  int? _importSchoolId;

  /// โรงเรียนต้นทางของข้อมูล Firebase = โรงเรียนแรกในตาราง Schools
  /// (ระบบเดิมบน Firebase มีโรงเรียนเดียว ข้อมูลทั้งหมดเป็นของโรงเรียนนี้)
  Future<int?> _firebaseSourceSchoolId() async {
    final row = await Supabase.instance.client
        .from('Schools')
        .select('id_school')
        .order('id_school')
        .limit(1)
        .maybeSingle();
    final raw = row?['id_school'];
    return raw is int ? raw : int.tryParse(raw?.toString() ?? '');
  }

  /// รหัสผ่านเริ่มต้นของครูที่นำเข้าใหม่จาก Firebase (เจ้าของกำหนด)
  static const String _defaultImportPassword = '123456';

  /// คอลัมน์ Teachers ที่ระบบใหม่เป็นเจ้าของ — นำเข้าซ้ำจาก Firebase ห้ามทับ
  static const Set<String> _teacherColumnsOwnedBySupabase = {
    'username',
    'password',
    'id_role',
    'id_permission',
    'role',
    'permission',
    'id_school',
    'auth_uid',
    'is_super_admin',
    'forgotPasswordStatus',
    'tempResetCode',
    'tempPassword',
    'resetAllowedUntil',
  };

  static String _escapeLikeForMigration(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  Future<int> _importTeachersFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await MigrationService.refreshTableColumns();
    } catch (e) {
      onLog('Teachers schema Error: $e');
      return 0;
    }

    final columns =
        MigrationService.importColumnsForCollection('Teachers')?.toSet() ??
            <String>{};
    if (columns.isEmpty) {
      onLog('Teachers schema Error: ไม่พบคอลัมน์ Teachers จาก Supabase');
      return 0;
    }

    final snap = await db.collection('Teachers').get();
    var success = 0;
    var insertedCount = 0;
    var updated = 0;
    final missingFk = <String>{};
    onLog(
        'Teachers -> Teachers: แปลง text จาก Firebase เป็น FK id_* ก่อนนำเข้า');

    for (final doc in snap.docs) {
      final data = doc.data();
      try {
        final record = <String, dynamic>{};
        void put(String column, dynamic value) {
          if (!columns.contains(column) || value == null) return;
          if (value is String && value.trim().isEmpty) return;
          record[column] = _toSupabaseValue(value);
        }

        put('username', data['username']);
        // ไม่ยกรหัสผ่านจาก Firebase มา — ครูใหม่ได้รหัสเริ่มต้น 123456 (ดูข้างล่าง)
        // ครูที่มีอยู่แล้วคงรหัสเดิมในระบบใหม่ไว้
        put('fullName', data['fullName'] ?? data['name']);
        put('name', data['name'] ?? data['fullName']);
        put('email', data['email']);
        put('firebase_uid', data['firebase_uid'] ?? doc.id);
        put('profileImage', data['profileImage']);
        put('created_at', data['created_at'] ?? data['createdAt']);
        put('updated_at', data['updated_at'] ?? data['updatedAt']);
        put('lastSyncAt', data['lastSyncAt']);

        final roleText = _teacherRoleForMigration(data);
        final idRole = await _tryResolveMasterIdForMigration(
          supabase,
          rawValue: roleText,
          tableName: 'roles',
          idColumn: 'ID_Roles',
          nameColumn: 'Accessrights',
          label: 'role',
          onLog: onLog,
        );
        put('id_role', idRole);

        final positionText = data['id_position'] ?? data['position'];
        final idPosition = await _tryResolveMasterIdForMigration(
          supabase,
          rawValue: positionText,
          tableName: 'positions',
          idColumn: 'ID_Positions',
          nameColumn: 'positionName',
          label: 'position',
          onLog: onLog,
        );
        put('id_position', idPosition);

        final departmentText = data['id_department'] ?? data['department'];
        final idDepartment = await _tryResolveMasterIdForMigration(
          supabase,
          rawValue: departmentText,
          tableName: 'departments',
          idColumn: 'ID_Departments',
          nameColumn: 'DepartmentsName',
          label: 'department',
          onLog: onLog,
        );
        put('id_department', idDepartment);

        final academicText = data['ID_Academics'] ??
            data['id_academic'] ??
            data['id_academics'] ??
            data['academicStanding'] ??
            data['rank'] ??
            data['วิทยฐานะ'];
        final idAcademic = await _tryResolveMasterIdForMigration(
          supabase,
          rawValue: academicText,
          tableName: 'academics',
          idColumn: 'ID_Academics',
          nameColumn: 'AcademicsName',
          label: 'academic',
          onLog: onLog,
        );
        put('ID_Academics', idAcademic);
        put('id_academic', idAcademic);
        put('id_academics', idAcademic);
        put('academicStanding', academicText);

        final adminRoleText = data['id_adminRole'] ??
            data['adminRole'] ??
            data['ตำแหน่งงานบริหาร'];
        final idAdminRole = await _tryResolveMasterIdForMigration(
          supabase,
          rawValue: adminRoleText,
          tableName: 'adminroles',
          idColumn: 'ID_AdminRoles',
          nameColumn: 'AdminRolesName',
          label: 'admin role',
          onLog: onLog,
        );
        put('id_AdminRoles', idAdminRole);
        put('id_adminRole', idAdminRole);
        put('id_adminrole', idAdminRole);
        put('id_adminroles', idAdminRole);
        put('id_permission', idRole);

        if (record.isEmpty) {
          throw const FormatException(
              'ไม่มีฟิลด์ Teachers ที่ตรงกับ Supabase schema');
        }

        final uid = (data['firebase_uid'] ?? doc.id)?.toString();
        final uname = data['username']?.toString().trim();
        var existing = (uid != null && uid.isNotEmpty)
            ? await supabase
                .from('Teachers')
                .select('id_user')
                .eq('firebase_uid', uid)
                .maybeSingle()
            : null;
        // username ไม่ซ้ำทั้งระบบแบบไม่สนตัวพิมพ์ (unique index) — เทียบแบบเดียวกัน
        existing ??= (uname != null && uname.isNotEmpty)
            ? await supabase
                .from('Teachers')
                .select('id_user')
                .ilike('username', _escapeLikeForMigration(uname))
                .limit(1)
                .maybeSingle()
            : null;

        if (existing != null) {
          // ครูที่มีในระบบใหม่แล้ว: อัปเดตเฉพาะข้อมูลส่วนตัวจาก Firebase
          // ค่าที่ระบบใหม่เป็นเจ้าของห้ามทับ — สิทธิ์ (ตัดสินด้วย id_role ในระบบ
          // ใหม่), โรงเรียน, บัญชีเข้าระบบ, รหัสผ่าน, username (ผูกกับอีเมล Auth)
          for (final key in _teacherColumnsOwnedBySupabase) {
            record.remove(key);
          }
          if (record.isNotEmpty) {
            await supabase
                .from('Teachers')
                .update(record)
                .eq('id_user', existing['id_user']);
          }
          updated++;
        } else {
          // ครูใหม่ (มีใน Firebase แต่ยังไม่มีในระบบใหม่): รหัสเริ่มต้น 123456
          // + สร้างบัญชีเข้าระบบให้เลย ไม่งั้นล็อกอินไม่ได้
          record['password'] = _defaultImportPassword;
          if (_importSchoolId != null) record['id_school'] = _importSchoolId;
          final inserted = await supabase
              .from('Teachers')
              .insert(record)
              .select('id_user')
              .single();
          insertedCount++;
          try {
            await _firebaseService.adminCreateAuthAccount(
                inserted['id_user'], _defaultImportPassword);
          } catch (e) {
            onLog('Teachers/${doc.id}: เพิ่มครูแล้ว แต่สร้างบัญชีเข้าระบบไม่สำเร็จ '
                '(กดรีเซ็ตรหัสผ่านให้ครูคนนี้ภายหลัง): $e');
          }
        }
        success++;
      } catch (e) {
        onLog('Teachers/${doc.id} Error: $e');
      }
    }
    onLog('Teachers: ครูใหม่ $insertedCount คน (รหัสเริ่มต้น $_defaultImportPassword), '
        'อัปเดตข้อมูลส่วนตัว $updated คน');

    if (missingFk.isNotEmpty) {
      onLog(
          'Teachers: พบคอลัมน์ ${missingFk.join(', ')} แต่ยังไม่ map เพราะต้องยืนยันว่าชี้ไป table/PK ใด');
    }
    onLog('Teachers: ${snap.docs.length} -> $success imported');
    return success;
  }

  Future<int> _importUserRolesFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    final snap = await db.collection('UserRoles').get();
    var success = 0;
    onLog(
        'UserRoles -> UserRoles: Firebase Auth UID -> Teachers.id_user, role -> roles.ID_Roles -> UserRoles.id_role');

    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        // UserRoles document IDs are Auth UIDs. teacherDocId identifies a
        // Firestore Teachers document and must never be treated as an Auth UID.
        var teacher = await supabase
            .from('Teachers')
            .select('id_user')
            .eq('firebase_uid', doc.id)
            .maybeSingle();
        final teacherDocId = (data['teacherDocId'] ?? '').toString().trim();
        Map<String, dynamic>? sourceData;
        if (teacher == null && teacherDocId.isNotEmpty) {
          final source =
              await db.collection('Teachers').doc(teacherDocId).get();
          sourceData = source.data();
          final uid = (sourceData?['firebase_uid'] ?? '').toString().trim();
          if (uid.isNotEmpty && uid != doc.id) {
            teacher = await supabase
                .from('Teachers')
                .select('id_user')
                .eq('firebase_uid', uid)
                .maybeSingle();
          }
          // Teachers imported before their first login may have no Auth UID.
          // Only accept a unique username from the referenced source teacher.
          final username = (sourceData?['username'] ?? '').toString().trim();
          if (teacher == null && username.isNotEmpty) {
            teacher = await supabase
                .from('Teachers')
                .select('id_user')
                .eq('username', username)
                .maybeSingle();
          }
        }
        final fullNameCandidates = <String>{
          (sourceData?['fullName'] ?? '').toString().trim(),
          (sourceData?['name'] ?? '').toString().trim(),
          (data['fullName'] ?? '').toString().trim(),
          (data['name'] ?? '').toString().trim(),
        }..removeWhere((value) => value.isEmpty);
        for (final fullName in fullNameCandidates) {
          if (teacher != null) break;
          teacher = await supabase
              .from('Teachers')
              .select('id_user')
              .eq('fullName', fullName)
              .maybeSingle();
        }
        final idUser = teacher?['id_user'];
        if (idUser == null) {
          final triedNames = fullNameCandidates.isEmpty
              ? ''
              : ' (ลองค้นชื่อ: ${fullNameCandidates.join(', ')})';
          throw FormatException(
              'ไม่พบครูใน Supabase สำหรับ UserRoles/${doc.id}$triedNames; กรุณานำเข้า Teachers ก่อน');
        }

        final rawRole = data['id_role'] ?? data['role'] ?? data['permission'];
        if (rawRole == null) {
          throw const FormatException('ไม่พบ role/id_role');
        }
        final idRole = await _resolveRoleIdForMigration(supabase, rawRole);
        final record = <String, dynamic>{
          'id_user': idUser,
          'id_role': idRole,
        };
        final lastSyncAt = _toSupabaseValue(data['lastSyncAt']);
        if (lastSyncAt != null) record['lastSyncAt'] = lastSyncAt;

        final existing = await supabase
            .from('UserRoles')
            .select('id_UserRole')
            .eq('id_user', idUser)
            .eq('id_role', idRole)
            .maybeSingle();
        // มีอยู่แล้วในระบบใหม่ = คงค่าเดิม
        if (existing == null) {
          await supabase.from('UserRoles').insert(record);
        }
        success++;
      } catch (e) {
        onLog('UserRoles/${doc.id} Error: $e');
      }
    }

    onLog('UserRoles: ${snap.docs.length} -> $success imported');
    return success;
  }

  Future<int> _importPermissionsFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await supabase
          .from('Permissions')
          .select('id_role,menu_id,status,updatedAt')
          .limit(0);
    } catch (e) {
      onLog(
          'Permissions: ตารางนี้ต้องมีคอลัมน์ id_role, menu_id, status เพื่อเก็บสิทธิ์เมนู 0–8 ให้เท่ากับ Firebase');
      onLog(
          'Permissions: ให้รัน supabase/permissions_menu_id.sql ใน Supabase SQL Editor ก่อนนำเข้าใหม่');
      onLog('Permissions schema Error: $e');
      return 0;
    }

    final snap = await db.collection('Permissions').get();
    var success = 0;
    onLog('Permissions: สิทธิ์แต่ละเมนู -> (id_role, menu_id, status)');

    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        final rawRole =
            data['id_role'] ?? data['role'] ?? data['Role'] ?? doc.id;
        final idRole = await _resolveRoleIdForMigration(supabase, rawRole);
        final records = MobilePermissionMigration.records(
          data,
          idRole,
          aliases: MobilePermissionMigration.pcMenuAliases,
        );
        final updatedAt = _toSupabaseValue(data['updatedAt']);
        for (final record in records) {
          if (updatedAt != null) record['updatedAt'] = updatedAt;
        }
        // เพิ่มเฉพาะสิทธิ์เมนูที่ยังไม่มี — สิทธิ์ที่ปรับในระบบใหม่แล้วห้ามทับ
        await supabase.from('Permissions').upsert(records,
            onConflict: 'id_role,menu_id', ignoreDuplicates: true);
        success += records.length;
      } catch (e) {
        onLog('Permissions/${doc.id} Error: $e');
      }
    }

    onLog(
        'Permissions: ${snap.docs.length} documents -> $success menu rows imported');
    return success;
  }

  Future<int> _importMobilePermissionsFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await supabase
          .from('MobilePermissions')
          .select('id_role,menu_id,status,updatedAt')
          .limit(0);
    } catch (e) {
      onLog(
          'MobilePermissions: ตารางนี้ต้องมีคอลัมน์ menu_id ก่อน เพื่อเก็บสิทธิ์เมนู -1 และ 0–8 ให้เท่ากับ Firebase');
      onLog(
          'MobilePermissions: ให้รัน supabase/mobile_permissions_menu_id.sql ใน Supabase SQL Editor แล้วลบข้อมูล MobilePermissions เดิม 3 แถวก่อนนำเข้าใหม่');
      onLog('MobilePermissions schema Error: $e');
      return 0;
    }

    final snap = await db.collection('MobilePermissions').get();
    var success = 0;
    onLog('MobilePermissions: สิทธิ์แต่ละเมนู -> (id_role, menu_id, status)');

    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        final rawRole =
            data['id_role'] ?? data['role'] ?? data['Role'] ?? doc.id;
        final idRole = await _resolveRoleIdForMigration(supabase, rawRole);
        final records = MobilePermissionMigration.records(data, idRole);
        final updatedAt = _toSupabaseValue(data['updatedAt']);
        for (final record in records) {
          if (updatedAt != null) record['updatedAt'] = updatedAt;
        }
        // เพิ่มเฉพาะสิทธิ์เมนูที่ยังไม่มี — สิทธิ์ที่ปรับในระบบใหม่แล้วห้ามทับ
        await supabase.from('MobilePermissions').upsert(records,
            onConflict: 'id_role,menu_id', ignoreDuplicates: true);
        success += records.length;
      } catch (e) {
        onLog('MobilePermissions/${doc.id} Error: $e');
      }
    }

    onLog(
        'MobilePermissions: ${snap.docs.length} documents -> $success menu rows imported');
    return success;
  }

  Future<int> _importLoginLogsFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await supabase
          .from('LoginLogs')
          .select('id_LoginLogs,id_user,timestamp,platform,userAgent')
          .limit(0);
    } catch (e) {
      onLog('LoginLogs: ตรวจ schema ไม่สำเร็จ: $e');
      return 0;
    }

    final snap = await db.collection('LoginLogs').get();
    var success = 0;
    onLog('LoginLogs -> LoginLogs: uid/username/fullName -> Teachers.id_user');

    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        final idUser = await _resolveTeacherIdForMigration(
          db,
          supabase,
          uid: data['uid']?.toString(),
          teacherDocId: data['teacherDocId']?.toString(),
          username: data['username']?.toString(),
          fullName: (data['fullName'] ?? data['name'])?.toString(),
        );

        if (idUser == null) {
          onLog('LoginLogs/: นำเข้าโดยไม่ผูก user เพราะไม่พบ Teachers.id_user');
        }

        final timestamp = _toSupabaseValue(data['timestamp']);
        final record = <String, dynamic>{
          if (idUser != null) 'id_user': idUser,
          'timestamp': timestamp,
          'platform': data['platform']?.toString(),
          'userAgent': data['userAgent']?.toString(),
        }..removeWhere((_, value) => value == null);

        var existingQuery = supabase
            .from('LoginLogs')
            .select('id_LoginLogs')
            .eq('id_user', idUser ?? -1);
        if (timestamp != null) {
          existingQuery = existingQuery.eq('timestamp', timestamp);
        }
        final platform = record['platform'];
        if (platform != null) {
          existingQuery = existingQuery.eq('platform', platform);
        }
        final existing = await existingQuery.limit(1).maybeSingle();
        if (existing == null) {
          await supabase.from('LoginLogs').insert(record);
        } else {
          await supabase
              .from('LoginLogs')
              .update(record)
              .eq('id_LoginLogs', existing['id_LoginLogs']);
        }
        success++;
      } catch (e) {
        onLog('LoginLogs/${doc.id} Error: $e');
      }
    }

    onLog('LoginLogs: ${snap.docs.length} -> $success imported');
    return success;
  }

  /// สถานะที่ยังไม่ดำเนินการ (ต้องตรงกับ guard_leave_approval ใน admin_role_by_id.sql)
  static const Set<String> _pendingLeaveStatuses = {'รอพิจารณา', 'ยังไม่ส่ง'};

  Future<int> _importLeavesFromPage(
    FirebaseFirestore db,
    SupabaseClient supabase,
    void Function(String message) onLog,
  ) async {
    try {
      await supabase
          .from('Leaves')
          .select(
              'id_leaves,id_user,timestamp,status,lastUpdatedAt,leaveDate,id_leaveType,reason,startDate,endDate,totalDays,id_year,receiveNumber,receiveDate,receiveTime,medicalCertificate,firebase_id')
          .limit(0);
    } catch (e) {
      onLog('Leaves: ตรวจ schema ไม่สำเร็จ: $e '
          '(ถ้าไม่พบ firebase_id ให้รัน supabase/leaves_firebase_id.sql ก่อน)');
      return 0;
    }

    final snap = await db.collection('Leaves').get();
    var success = 0;
    var insertedCount = 0;
    var updated = 0;
    var keptApproval = 0;
    onLog(
        'Leaves -> Leaves: uid/fullName -> Teachers.id_user, leaveType -> LeaveTypes.id_leaveType, date -> FiscalRounds.id_year');

    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        final idUser = await _resolveTeacherIdForMigration(
          db,
          supabase,
          uid: data['uid']?.toString(),
          teacherDocId: data['teacherDocId']?.toString(),
          username: data['username']?.toString(),
          fullName: (data['fullName'] ?? data['name'])?.toString(),
        );
        if (idUser == null) {
          throw FormatException(
              'ไม่พบ Teachers.id_user จาก uid/fullName ของ Leaves/${doc.id}');
        }

        final rawLeaveType = data['id_leaveType'] ?? data['leaveType'];
        if (rawLeaveType == null) {
          throw const FormatException('ไม่พบ leaveType/id_leaveType');
        }
        final idLeaveType = await _resolveLeaveTypeIdForMigration(
          supabase,
          rawLeaveType,
        );

        final leaveDate = _dateForMigration(
          data['leaveDate'] ?? data['startDate'] ?? data['timestamp'],
        );
        final startDate = _dateForMigration(data['startDate'] ?? leaveDate);
        final endDate = _dateForMigration(data['endDate'] ?? startDate);
        final idYear = await _resolveFiscalRoundIdForMigration(
          supabase,
          data,
          startDate ?? leaveDate,
        );

        final record = <String, dynamic>{
          'id_user': idUser,
          'timestamp': _toSupabaseValue(data['timestamp']),
          'status': data['status']?.toString(),
          'lastUpdatedAt': _toSupabaseValue(data['lastUpdatedAt']),
          'leaveDate': leaveDate,
          'id_leaveType': idLeaveType,
          'reason': data['reason']?.toString(),
          'startDate': startDate,
          'endDate': endDate,
          'totalDays': _numericForMigration(data['totalDays']),
          'id_year': idYear,
          'receiveNumber': data['receiveNumber']?.toString(),
          // วันรับ/เวลารับจาก Firebase เก็บเป็นข้อความไทย (8/9/2569, '09:41 น.')
          // ต้องแปลงเป็น ISO ก่อนลงคอลัมน์ date/time ของ Supabase
          'receiveDate': _dateForMigration(data['receiveDate']),
          'receiveTime': _timeForMigration(data['receiveTime']),
          'medicalCertificate': data['medicalCertificate']?.toString(),
        }..removeWhere((_, value) => value == null);

        record['firebase_id'] = doc.id;

        // จับคู่กับใบลาในระบบใหม่: 1) firebase_id ตรงตัว (นำเข้ารอบก่อน)
        // 2) ใบที่นำเข้าไว้ก่อนมีคอลัมน์นี้ — คน + ประเภท + วันที่ (ไม่ใช้เหตุผล
        //    เพราะถ้าแก้เหตุผลในระบบใหม่จะจับคู่ไม่เจอแล้วเกิดใบซ้ำ)
        // ใบที่สร้างในระบบใหม่เอง (firebase_id ว่าง แต่คนละวัน) ไม่ถูกแตะ
        var existing = await supabase
            .from('Leaves')
            .select('id_leaves,status')
            .eq('firebase_id', doc.id)
            .maybeSingle();
        if (existing == null) {
          var legacyQuery = supabase
              .from('Leaves')
              .select('id_leaves,status')
              .isFilter('firebase_id', null)
              .eq('id_user', idUser)
              .eq('id_leaveType', idLeaveType);
          if (startDate != null) {
            legacyQuery = legacyQuery.eq('startDate', startDate);
          }
          if (endDate != null) legacyQuery = legacyQuery.eq('endDate', endDate);
          existing = await legacyQuery.limit(1).maybeSingle();
        }

        if (existing == null) {
          await supabase.from('Leaves').insert(record);
          insertedCount++;
        } else {
          // ใบที่ผู้ดูแลระบบดำเนินการในระบบใหม่แล้ว แต่ในเว็บเก่ายังรอพิจารณา
          // → คงผลการอนุมัติ/เลขรับของระบบใหม่ไว้ ไม่ย้อนกลับเป็นรอพิจารณา
          final currentStatus = (existing['status'] ?? '').toString();
          final incomingStatus = (record['status'] ?? '').toString();
          if (!_pendingLeaveStatuses.contains(currentStatus) &&
              (incomingStatus.isEmpty ||
                  _pendingLeaveStatuses.contains(incomingStatus))) {
            for (final key in const [
              'status',
              'receiveNumber',
              'receiveDate',
              'receiveTime',
            ]) {
              record.remove(key);
            }
            keptApproval++;
          }
          await supabase
              .from('Leaves')
              .update(record)
              .eq('id_leaves', existing['id_leaves']);
          updated++;
        }
        success++;
      } catch (e) {
        onLog('Leaves/${doc.id} Error: $e');
      }
    }

    onLog('Leaves: ${snap.docs.length} -> $success imported '
        '(ใหม่ $insertedCount, อัปเดต $updated, '
        'คงผลอนุมัติของระบบใหม่ $keptApproval)');
    return success;
  }

  dynamic _teacherRoleForMigration(Map<String, dynamic> data) {
    final direct = data['id_role'];
    if (direct != null && direct.toString().trim().isNotEmpty) return direct;

    for (final key in [
      'role',
      'permission',
      'Role',
      'Permission',
      'สิทธิ์การเข้าถึง',
      'สิทธิ์',
    ]) {
      final value = data[key]?.toString().trim();
      if (value != null && value.isNotEmpty && value != '---เลือก---') {
        return _canonicalRoleNameForMigration(value);
      }
    }

    final fullName = (data['fullName'] ?? data['name'] ?? '').toString();
    final username = (data['username'] ?? '').toString().toLowerCase();
    final adminRole =
        (data['ตำแหน่งงานบริหาร'] ?? data['adminRole'] ?? '').toString().trim();

    if (fullName.contains('ผู้ดูแลระบบ') || username.contains('admin')) {
      return 'ผู้ดูแลระบบ';
    }
    if (adminRole.isNotEmpty && adminRole != 'ไม่มีตำแหน่งบริหาร') {
      return 'ผู้บริหาร';
    }
    return 'ครู';
  }

  String _canonicalRoleNameForMigration(String value) {
    final normalized = _normalizeFkTextForMigration(value);
    if (normalized.contains('admin') || normalized.contains('ผู้ดูแล')) {
      return 'ผู้ดูแลระบบ';
    }
    if (normalized.contains('manager') ||
        normalized.contains('director') ||
        normalized.contains('บริหาร') ||
        normalized.contains('ผู้อำนวยการ')) {
      return 'ผู้บริหาร';
    }
    if (normalized.contains('teacher') || normalized.contains('ครู')) {
      return 'ครู';
    }
    return value.trim();
  }

  Future<int?> _tryResolveMasterIdForMigration(
    SupabaseClient supabase, {
    required dynamic rawValue,
    required String tableName,
    required String idColumn,
    required String nameColumn,
    required String label,
    required void Function(String message) onLog,
  }) async {
    if (rawValue == null) return null;
    if (rawValue is int) return rawValue;
    final rawText = rawValue.toString().trim();
    // ค่าว่างในรูปแบบต่าง ๆ ของระบบเดิม ("ไม่มีตำแหน่งบริหาร" = ไม่มี ไม่ใช่ชื่อที่หาไม่เจอ)
    if (rawText.isEmpty ||
        rawText == '---เลือก---' ||
        rawText == '-' ||
        rawText == 'ไม่มีตำแหน่งบริหาร') {
      return null;
    }
    final direct = int.tryParse(rawText);
    if (direct != null) return direct;

    final normalized = _normalizeFkTextForMigration(rawText);
    try {
      // กลุ่มสาระ/ตำแหน่งบริหาร แยกตามโรงเรียน — หาเฉพาะของโรงเรียนปลายทาง
      // (ผู้ดูแลส่วนกลางเห็นทุกโรงเรียน ชื่อซ้ำกันจะจับผิดโรงเรียนได้)
      var query = supabase
          .from(tableName)
          .select(_selectColumnsForMigration([idColumn, nameColumn]));
      if (FirebaseService.schoolScopedTables.contains(tableName)) {
        query = FirebaseService.inSchool(query, schoolId: _importSchoolId);
      }
      final rows = await query;
      for (final row in rows) {
        final name = (row[nameColumn] ?? '').toString().trim();
        if (_normalizeFkTextForMigration(name) == normalized) {
          final value = row[idColumn];
          return value is int ? value : int.tryParse(value?.toString() ?? '');
        }
      }
      onLog('Teachers: ไม่พบ $label ใน $tableName.$nameColumn = $rawText');
      return null;
    } catch (e) {
      onLog('Teachers: resolve $label ไม่สำเร็จ: $e');
      return null;
    }
  }

  String _selectColumnsForMigration(List<String> columns) {
    return columns.map((column) {
      final needsQuotes = RegExp(r'[^A-Za-z0-9_]').hasMatch(column);
      return needsQuotes ? '"$column"' : column;
    }).join(',');
  }

  String _normalizeFkTextForMigration(String value) {
    return value.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
  }

  Future<int?> _resolveTeacherIdForMigration(
    FirebaseFirestore db,
    SupabaseClient supabase, {
    String? uid,
    String? teacherDocId,
    String? username,
    String? fullName,
  }) async {
    Future<int?> idFrom(String column, String? value) async {
      final text = value?.trim();
      if (text == null || text.isEmpty) return null;
      // 1) exact match ก่อน (เร็วและตรงที่สุด)
      // จำกัดเฉพาะครูในโรงเรียนปลายทาง — ชื่อครูซ้ำข้ามโรงเรียนได้
      var teacher = await FirebaseService.inSchool(
              supabase.from('Teachers').select('id_user').eq(column, text),
              schoolId: _importSchoolId)
          .limit(1)
          .maybeSingle();
      // 2) fallback: เทียบแบบไม่สนตัวพิมพ์เล็ก-ใหญ่ (escape ตัว wildcard ของ ilike)
      if (teacher == null) {
        final escaped = text
            .replaceAll('\\', '\\\\')
            .replaceAll('%', '\\%')
            .replaceAll('_', '\\_');
        teacher = await FirebaseService.inSchool(
                supabase.from('Teachers').select('id_user').ilike(column, escaped),
                schoolId: _importSchoolId)
            .limit(1)
            .maybeSingle();
      }
      final raw = teacher?['id_user'];
      return raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    }

    // fullName มี priority สูงสุด เพราะถ้า admin ลาให้ครู uid จะเป็นของ admin
    // แต่ fullName จะเป็นชื่อครูที่ลาจริง
    final byFullName = await idFrom('fullName', fullName);
    if (byFullName != null) return byFullName;

    final directUid = await idFrom('firebase_uid', uid);
    if (directUid != null) return directUid;

    final docId = teacherDocId?.trim();
    if (docId != null && docId.isNotEmpty) {
      final source = await db.collection('Teachers').doc(docId).get();
      final sourceData = source.data();
      final sourceFullName = await idFrom('fullName',
          (sourceData?['fullName'] ?? sourceData?['name'])?.toString());
      if (sourceFullName != null) return sourceFullName;
      final sourceUid =
          await idFrom('firebase_uid', sourceData?['firebase_uid']?.toString());
      if (sourceUid != null) return sourceUid;
      final sourceUsername =
          await idFrom('username', sourceData?['username']?.toString());
      if (sourceUsername != null) return sourceUsername;
    }

    final byUsername = await idFrom('username', username);
    return byUsername;
  }

  Future<int> _resolveLeaveTypeIdForMigration(
    SupabaseClient supabase,
    dynamic rawLeaveType,
  ) async {
    final direct = rawLeaveType is int
        ? rawLeaveType
        : int.tryParse(rawLeaveType.toString());
    if (direct != null) return direct;

    final name = rawLeaveType.toString().trim();
    if (name.isEmpty) throw const FormatException('ไม่พบ leaveType');
    final rows =
        await supabase.from('LeaveTypes').select('id_leaveType,leaveName');
    Map<String, dynamic>? row;
    for (final candidate in rows) {
      final leaveName = (candidate['leaveName'] ?? '').toString().trim();
      if (_sameLeaveTypeForMigration(name, leaveName)) {
        row = Map<String, dynamic>.from(candidate);
        break;
      }
    }
    if (row == null) throw FormatException('ไม่พบ LeaveTypes.leaveName=$name');
    final value = row['id_leaveType'];
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw FormatException('LeaveTypes.id_leaveType ไม่ใช่ตัวเลข: $name');
    }
    return parsed;
  }

  bool _sameLeaveTypeForMigration(String source, String target) {
    final a = _normalizeLeaveTypeForMigration(source);
    final b = _normalizeLeaveTypeForMigration(target);
    if (a == b) return true;
    return a.contains(b) || b.contains(a);
  }

  String _normalizeLeaveTypeForMigration(String value) {
    final text = value
        .replaceAll(' ', '')
        .replaceAll('ประเภท', '')
        .replaceAll('การ', '')
        .replaceAll('ขอ', '')
        .replaceAll('ส่วนตัว', '')
        .trim();
    if (text.contains('ป่วย')) return 'ลาป่วย';
    if (text.contains('กิจ')) return 'ลากิจ';
    if (text.contains('คลอด')) return 'ลาคลอด';
    if (text.contains('พัก')) return 'ลาพักผ่อน';
    return text;
  }

  Future<int?> _resolveFiscalRoundIdForMigration(
    SupabaseClient supabase,
    Map<String, dynamic> data,
    String? dateText,
  ) async {
    final direct = data['id_year'] is int
        ? data['id_year'] as int
        : int.tryParse(data['id_year']?.toString() ?? '');
    if (direct != null) return direct;

    final rows = await supabase
        .from('FiscalRounds')
        .select('id_year,year,round,startDate,endDate');
    final targetDate = DateTime.tryParse(dateText ?? '');

    // 🎯 1. ตรวจสอบช่วงวันที่ของใบลา เทียบกับ startDate และ endDate ของทุกรอบงบประมาณก่อน
    if (targetDate != null) {
      for (final row in rows) {
        final start = DateTime.tryParse(row['startDate']?.toString() ?? '');
        final end = DateTime.tryParse(row['endDate']?.toString() ?? '');
        if (start != null && end != null) {
          final inRange =
              !targetDate.isBefore(start) && !targetDate.isAfter(end);
          if (inRange) return _intValue(row['id_year']);
        }
      }
    }

    // 🎯 2. Fallback: ถ้าหาวันที่ไม่ได้ ให้เทียบปีงบประมาณและรอบ (year + round)
    final rawYear = data['year'] ?? data['fiscalYear'];
    final targetYear =
        rawYear is int ? rawYear : int.tryParse(rawYear?.toString() ?? '');
    final rawRound = data['round'];
    final targetRound =
        rawRound is int ? rawRound : int.tryParse(rawRound?.toString() ?? '');

    if (targetYear != null) {
      for (final row in rows) {
        final rowYear = _intValue(row['year']);
        final rowRound = _intValue(row['round']);
        if (rowYear == targetYear &&
            (targetRound == null || rowRound == targetRound)) {
          return _intValue(row['id_year']);
        }
      }
    }
    return null;
  }

  int? _intValue(dynamic value) {
    return value is int ? value : int.tryParse(value?.toString() ?? '');
  }

  num? _numericForMigration(dynamic value) {
    if (value == null) return null;
    if (value is num) return value;
    return num.tryParse(value.toString());
  }

  /// แปลงเวลารับใบลาเป็นรูปแบบที่คอลัมน์ time รับได้
  /// รองรับ '09:41 น.', '9:41', '09:41:00'
  String? _timeForMigration(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return _timeForMigration(value.toDate());
    if (value is DateTime) {
      return '${value.hour.toString().padLeft(2, '0')}:'
          '${value.minute.toString().padLeft(2, '0')}:'
          '${value.second.toString().padLeft(2, '0')}';
    }
    final text = value.toString().replaceAll('น.', '').trim();
    if (text.isEmpty) return null;
    final match =
        RegExp(r'^(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?$').firstMatch(text);
    if (match == null) return null;
    final h = int.parse(match[1]!);
    final m = int.parse(match[2]!);
    final sec = match[3] == null ? 0 : int.parse(match[3]!);
    if (h > 23 || m > 59 || sec > 59) return null;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${sec.toString().padLeft(2, '0')}';
  }

  String? _dateForMigration(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return _dateForMigration(value.toDate());
    if (value is DateTime) {
      return '${value.year.toString().padLeft(4, '0')}-'
          '${value.month.toString().padLeft(2, '0')}-'
          '${value.day.toString().padLeft(2, '0')}';
    }
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    final slash = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    if (slash != null) {
      final day = int.parse(slash[1]!);
      final month = int.parse(slash[2]!);
      final storedYear = int.parse(slash[3]!);
      final year = storedYear > 2400 ? storedYear - 543 : storedYear;
      final parsed = DateTime(year, month, day);
      if (parsed.year == year && parsed.month == month && parsed.day == day) {
        return _dateForMigration(parsed);
      }
      throw FormatException('วันที่ไม่ถูกต้อง: $text');
    }
    final parsed = DateTime.tryParse(text);
    if (parsed != null) return _dateForMigration(parsed);
    throw FormatException('รูปแบบวันที่ไม่รองรับ: $text');
  }

  Future<int> _resolveRoleIdForMigration(
    SupabaseClient supabase,
    dynamic rawRole,
  ) async {
    final direct = rawRole is int ? rawRole : int.tryParse(rawRole.toString());
    if (direct != null) return direct;

    final roleName = rawRole.toString().trim();
    if (roleName.isEmpty) throw const FormatException('ไม่พบ role/id_role');

    final role = await supabase
        .from('roles')
        .select('ID_Roles')
        .eq('Accessrights', roleName)
        .maybeSingle();
    if (role == null) {
      throw FormatException('ไม่พบ roles.Accessrights=$roleName');
    }

    for (final key in ['id_role', 'id', 'ID_Roles', 'id_Roles']) {
      final value = role[key];
      final parsed =
          value is int ? value : int.tryParse(value?.toString() ?? '');
      if (parsed != null) return parsed;
    }

    throw FormatException('ไม่พบคอลัมน์ id ของ role: $roleName');
  }

  dynamic _toSupabaseValue(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate().toIso8601String();
    if (value is DateTime) return value.toIso8601String();
    return value;
  }

  @override
  Widget build(BuildContext context) {
    bool isWide = MediaQuery.of(context).size.width > 1200;
    bool isMedium = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.raised,
      // หน้านี้อยู่ใน Scaffold ของหน้าหลักอีกชั้น ซึ่งหลบแป้นพิมพ์ให้แล้ว —
      // ถ้าชั้นนี้หลบซ้ำ ความสูงถูกหักสองเท่าจนติดลบ หน้าขาวตอนพิมพ์ค้นหาบนมือถือ
      resizeToAvoidBottomInset: false,
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: _usersStream,
        builder: (context, snapshot) {
          final allUsers = snapshot.data ?? [];
          // ฟอร์มแก้ไขใช้หาว่าใครดำรงตำแหน่งบริหารที่กำลังจะตั้งให้อยู่ตอนนี้
          _latestUsers = allUsers;

          // บัญชีผู้ดูแลส่วนกลางไม่ใช่บุคลากรของโรงเรียน — เห็นเฉพาะส่วนกลางเอง
          final schoolUsers = allUsers
              .where((u) =>
                  SchoolInfo.isSuperAdmin || !StaffStatus.isSuperAdmin(u))
              .toList();
          _inactiveCount =
              schoolUsers.where((u) => !StaffStatus.isActive(u)).length;

          // 🔥 ระบบกรองข้อมูลแบบ Real-time ครับ
          final users = schoolUsers.where((u) {
            // ติ๊ก "พ้นสภาพ" = ดูเฉพาะคนพ้นสภาพ, ไม่ติ๊ก = เฉพาะคนที่ยังทำงาน
            if (StaffStatus.isActive(u) == _showInactive) return false;
            final name = [u['id_user'] ?? u['id'], u['fullName'], u['username']]
                .join(' ')
                .toLowerCase();
            final search = _searchText.trim().toLowerCase();
            return name.contains(search);
          }).toList();

          // 🔥 ปรับปรุงการจัดเรียงข้อมูลตามลำดับความสำคัญ (เวอร์ชันเสถียรที่สุด) 🥇🏆
          users.sort((a, b) {
            int getPriority(Map<String, dynamic> u) {
              // 0. 🔔 ผู้ที่ขอรีเซ็ตรหัสผ่าน (ความสำคัญสูงสุดเฉียบพลัน!) ต้องอยู่บนสุดครับ 🥇🏆
              if (u['forgotPasswordStatus'] == 'waiting') return -1;

              String pos = (u['position'] ?? '').toString();
              String adminPos = (u['ตำแหน่งงานบริหาร'] ?? '').toString();
              String rank = (u['academicStanding'] ?? '').toString();
              String role = (u['permission'] ?? '').toString();

              // 1. ผู้อำนวยการ (เช็คทั้งสองฟิลด์)
              if ((pos.contains('ผู้อำนวยการ') ||
                      adminPos.contains('ผู้อำนวยการ')) &&
                  !(pos.contains('รอง') || adminPos.contains('รอง'))) {
                return 0;
              }

              // 2. รองผู้อำนวยการ
              if (pos.contains('รองผู้อำนวยการ') ||
                  adminPos.contains('รองผู้อำนวยการ')) {
                return 1;
              }

              // 3. หัวหน้ากลุ่มงาน / ตำแหน่งบริหารงาน
              if (adminPos.isNotEmpty) return 2;

              // 4. สิทธิ์ผู้ดูแลระบบ
              if (role == 'ผู้ดูแลระบบ') return 3;

              // 5. วิทยฐานะ
              if (rank.contains('เชี่ยวชาญพิเศษ')) return 10;
              if (rank.contains('เชี่ยวชาญ')) return 20;
              if (rank.contains('ชำนาญการพิเศษ')) return 30;
              if (rank.contains('ชำนาญการ')) return 40;

              return 100; // ทั่วไป / ไม่มีวิทยฐานะ
            }

            return getPriority(a).compareTo(getPriority(b));
          });

          if (_isLoadingDropdowns) {
            return const Center(child: CircularProgressIndicator());
          }
          return Padding(
            // ขอบบน/ล่างบางลง แถบแท็บจึงขยับขึ้นเกือบชิดขอบจอ
            // และการ์ดตารางยืดลงมาเกือบสุดจอครับ 🏎️🏆
            padding: EdgeInsets.fromLTRB(
              isMedium ? 32 : 16,
              12,
              isMedium ? 32 : 16,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(isMedium),
                const SizedBox(height: 16),

                // สลับการแสดงผลตาม Tab ครับ 🕵️‍♂️🏎️🏆
                // แท็บจัดการผู้ใช้ยืดเต็มพื้นที่ที่เหลือ ส่วนแท็บอื่นเลื่อนตามเดิม
                Expanded(
                  child: _currentTab == 0
                      ? _buildUsersTab(users, isWide)
                      : SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_currentTab == 1) _buildMasterTab(),
                              if (_currentTab == 2) _buildPermsTab(),
                              if (_currentTab == 3) _buildSyncTab(isWide),
                              if (_currentTab == 4) const LineSettingsScreen(),
                              if (_currentTab == 5)
                                const CalendarSettingsTab(tabIndex: 0),
                              if (_currentTab == 6)
                                const CalendarSettingsTab(tabIndex: 1),
                              if (_currentTab == 7)
                                const CalendarSettingsTab(tabIndex: 2),
                              if (_currentTab == 8) const SchoolSettingsTab(),
                              if (_currentTab == 9) const AttendanceImportTab(),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==========================================
  // TAB 1: ระบบจัดการผู้ใช้งานแบบเดิม
  // ==========================================
  Widget _buildUsersTab(List<Map<String, dynamic>> users, bool isWide) {
    // ไม่ล็อกความสูงแล้ว ปล่อยให้ยืดเต็มพื้นที่ที่เหลือของจอครับ
    return SizedBox(
        width: double.infinity, child: _buildUserList(false, users));
  }

  Widget _buildMasterTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.settings_suggest, color: primaryColor, size: 28),
            const SizedBox(width: 12),
            Text("ตั้งค่าข้อมูลระบบพื้นฐาน",
                style: GoogleFonts.sarabun(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: primaryColor)),
          ],
        ),
        const SizedBox(height: 8),
        Text("บริหารจัดการตัวเลือกต่างๆ ในระบบให้ทันสมัยอยู่เสมอ",
            style: GoogleFonts.sarabun(color: AppColors.textSecondary, fontSize: 14)),
        const SizedBox(height: 32),

        // แถบสลับหมวดหมู่ย่อย (Sub-Tabs) ครับ 🕵️‍♂️🏎️🏆
        Container(
          height: 50,
          margin: const EdgeInsets.only(bottom: 32),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildSubTabButton(0, "ตำแหน่ง", Icons.work_rounded, AppColors.accent),
              _buildSubTabButton(
                  1, "วิทยฐานะ", Icons.stars_rounded, AppColors.pending),
              _buildSubTabButton(
                  2, "กลุ่มสาระฯ", Icons.domain_rounded, AppColors.accent),
              _buildSubTabButton(
                  3, "สิทธิ์การเข้าถึง", Icons.shield_rounded, AppColors.accent),
              _buildSubTabButton(
                  4, "ตำแหน่งบริหาร", Icons.edit_document, AppColors.pending),
              _buildSubTabButton(
                  5, "ประเภทการลา", Icons.description_rounded, Colors.pink),
              _buildSubTabButton(
                  6, "เหตุผลการลา", Icons.notes_rounded, AppColors.accent),
            ],
          ),
        ),

        // แสดงผลเฉพาะหมวดหมู่ที่เลือกครับ 🥇
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: _buildSelectedMasterView(),
        ),
      ],
    );
  }

  Widget _buildSubTabButton(
      int index, String label, IconData icon, Color color) {
    bool isActive = _masterSubTab == index;
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: InkWell(
        onTap: () => setState(() => _masterSubTab = index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? color.withValues(alpha: 0.1) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isActive ? color : AppColors.raised),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: isActive ? color : AppColors.textSecondary),
              const SizedBox(width: 10),
              Text(label,
                  style: GoogleFonts.sarabun(
                    fontSize: 14,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? color : AppColors.textSecondary,
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedMasterView() {
    switch (_masterSubTab) {
      case 0:
        return _buildMasterCard(
            "จัดการตำแหน่ง", Icons.work_rounded, AppColors.accent, _positions);
      case 1:
        return _buildMasterCard(
            "จัดการวิทยฐานะ", Icons.stars_rounded, AppColors.pending, _ranks);
      case 2:
        return _buildMasterCard("จัดการกลุ่มสาระฯ", Icons.domain_rounded,
            AppColors.accent, _departments);
      case 3:
        return _buildMasterCard("จัดการสิทธิ์การเข้าถึง", Icons.shield_rounded,
            AppColors.accent, _roles);
      case 4:
        return _buildMasterCard("จัดการตำแหน่งบริหาร", Icons.edit_document,
            AppColors.pending, _adminPositions);
      case 5:
        return _buildMasterCard("จัดการประเภทการลา", Icons.description_rounded,
            Colors.pink, _leaveTypes);
      case 6:
        return _buildMasterCard("จัดการเหตุผลการลา", Icons.notes_rounded,
            AppColors.accent, _leaveReasons);
      default:
        return const SizedBox();
    }
  }

  String _masterCollectionForCurrentTab() {
    switch (_masterSubTab) {
      case 0:
        return 'Positions';
      case 1:
        return 'Academics';
      case 2:
        return 'Departments';
      case 3:
        return 'Roles';
      case 4:
        return 'AdminRoles';
      case 5:
        return 'LeaveTypes';
      case 6:
        return 'LeaveReasons';
      default:
        return '';
    }
  }

  List<String> _masterItemsForCurrentTab() {
    switch (_masterSubTab) {
      case 0:
        return _positions;
      case 1:
        return _ranks;
      case 2:
        return _departments;
      case 3:
        return _roles;
      case 4:
        return _adminPositions;
      case 5:
        return _leaveTypes;
      case 6:
        return _leaveReasons;
      default:
        return const [];
    }
  }

  int _toIntValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<int> _nextMasterNumericId(
    String collection,
    String idField,
  ) async {
    final client = Supabase.instance.client;
    // ชื่อตารางต้องมาจาก mapping ไม่ใช่ toLowerCase()
    // เพราะ PostgREST แยกตัวพิมพ์ (เช่น LeaveTypes ไม่ใช่ leavetypes)
    final table = _supabaseTableAndNameField(collection).$1;
    final rows = await client.from(table).select(idField);
    var maxId = 0;
    for (final row in (rows as List)) {
      final current = _toIntValue(row[idField]);
      if (current > maxId) maxId = current;
    }
    return maxId + 1;
  }

  (String, String) _supabaseTableAndNameField(String collection) {
    switch (collection.toLowerCase()) {
      case 'positions':
        return ('positions', 'positionName');
      case 'academics':
        return ('academics', 'AcademicsName');
      case 'departments':
        return ('departments', 'DepartmentsName');
      case 'roles':
        return ('roles', 'Accessrights');
      case 'adminroles':
        return ('adminroles', 'AdminRolesName');
      case 'leavetypes':
        return ('LeaveTypes', 'leaveName');
      case 'leavereasons':
        return ('LeaveReasons', 'reasonName');
      default:
        return (collection, 'Value');
    }
  }

  Future<void> _createMasterItem(
    String collection,
    String value,
  ) async {
    // 🚀 เพิ่มรายการใน Supabase เท่านั้น — ห้ามแตะ Firebase
    final pair = _supabaseTableAndNameField(collection);
    final table = pair.$1;
    final nameField = pair.$2;
    final idField = _masterIdFieldForCollection(collection);

    try {
      final client = _firebaseService.supabaseClient;
      if (client == null) return;

      // สิทธิ์ที่เพิ่มเองเป็นของโรงเรียนนี้ — ฐานข้อมูลออกเลขให้
      // (มองไม่เห็นสิทธิ์ของโรงเรียนอื่น หาเลขถัดไปเองจะชนกัน)
      if (table == 'roles') {
        await client.from(table).insert({
          nameField: value,
          if (SchoolInfo.currentSchoolId != null)
            'id_school': SchoolInfo.currentSchoolId,
        });
        return;
      }

      // กลุ่มสาระ/ตำแหน่งบริหาร แยกตามโรงเรียน — แนบโรงเรียนของผู้ใช้ไปด้วย
      if (idField.isEmpty) {
        await client
            .from(table)
            .insert(FirebaseService.withSchool(table, {nameField: value}));
        return;
      }

      try {
        final nextId = await _nextMasterNumericId(collection, idField);
        await client.from(table).insert(FirebaseService.withSchool(table, {
              idField: nextId,
              nameField: value,
            }));
      } on PostgrestException catch (e) {
        // บางตาราง (เช่น LeaveTypes) ตั้ง PK เป็น identity แบบ GENERATED ALWAYS
        // ฐานข้อมูลออกเลขให้เอง ห้ามส่งค่าไปเอง -> insert ใหม่โดยไม่ใส่ id
        final isIdentityColumn = e.code == '428C9' ||
            e.message.contains('GENERATED ALWAYS') ||
            e.message.contains('identity column');
        if (!isIdentityColumn) rethrow;
        await client
            .from(table)
            .insert(FirebaseService.withSchool(table, {nameField: value}));
      }
    } catch (e) {
      debugPrint('Supabase _createMasterItem error: $e');
      rethrow; // ต้องให้ UI รู้ ไม่งั้นจะขึ้นว่าบันทึกสำเร็จทั้งที่ไม่ได้บันทึก
    }
  }

  /// ตัดช่องว่างซ้ำและอักขระวรรคตอนท้ายออก เพื่อเทียบข้อความอย่างยุติธรรม
  String _normalizeReason(String value) {
    return value
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(RegExp(r'[.,!?ๆฯ]+$'), '')
        .trim();
  }

  /// ระยะห่างของข้อความสองชุด (Levenshtein) ใช้วัดว่าพิมพ์ใกล้เคียงกันแค่ไหน
  int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var previous = List<int>.generate(b.length + 1, (i) => i);
    var current = List<int>.filled(b.length + 1, 0);

    for (var i = 0; i < a.length; i++) {
      current[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
        final deletion = previous[j + 1] + 1;
        final insertion = current[j] + 1;
        final substitution = previous[j] + cost;
        current[j + 1] =
            [deletion, insertion, substitution].reduce((x, y) => x < y ? x : y);
      }
      final swap = previous;
      previous = current;
      current = swap;
    }
    return previous[b.length];
  }

  /// ถือว่า "ใกล้เคียงกัน" เมื่อข้อความเหมือนกันเกิน 85%
  /// หรือข้อความหนึ่งเป็นส่วนหนึ่งของอีกข้อความ (เช่น 'ปวดหัว' กับ 'ปวดหัวมาก')
  bool _isSimilarReason(String a, String b) {
    final x = _normalizeReason(a);
    final y = _normalizeReason(b);
    if (x.isEmpty || y.isEmpty) return false;
    if (x == y) return true;
    if (x.contains(y) || y.contains(x)) return true;

    final longest = x.length > y.length ? x.length : y.length;
    final similarity = 1 - (_levenshtein(x, y) / longest);
    return similarity >= 0.85;
  }

  /// วิเคราะห์เหตุผลที่ครูเคยกรอกใน Leaves แล้วเติมเฉพาะรายการใหม่
  /// ลงตาราง LeaveReasons — ข้ามรายการที่ซ้ำหรือใกล้เคียงกับที่มีอยู่แล้ว
  Future<void> _syncLeaveReasonsFromLeaves() async {
    final used = await _firebaseService.getUsedLeaveReasonsFromLeaves();
    if (used.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('ไม่พบเหตุผลการลาในใบลาที่บันทึกไว้'),
          backgroundColor: AppColors.pending,
        ));
      }
      return;
    }

    final existing = List<String>.from(_leaveReasons);
    final additions = <String>[];

    for (final reason in used) {
      final isDuplicate = existing.any((e) => _isSimilarReason(e, reason)) ||
          additions.any((e) => _isSimilarReason(e, reason));
      if (!isDuplicate) additions.add(reason);
    }

    if (!mounted) return;

    if (additions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'ตรวจแล้ว ${used.length} เหตุผล — ไม่มีรายการใหม่ ทุกรายการซ้ำหรือใกล้เคียงกับที่มีอยู่'),
        backgroundColor: AppColors.textSecondary,
      ));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('พบเหตุผลใหม่ ${additions.length} รายการ',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
        content: SizedBox(
          width: 420,
          height: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'จากใบลาทั้งหมด ${used.length} เหตุผลที่ไม่ซ้ำกัน '
                'รายการด้านล่างยังไม่มีในระบบ',
                style: GoogleFonts.sarabun(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  child: ListView.separated(
                    itemCount: additions.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Text('${i + 1}.',
                              style: GoogleFonts.sarabun(
                                  fontSize: 12, color: AppColors.textMuted)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(additions[i],
                                style: GoogleFonts.sarabun(fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('ยกเลิก', style: GoogleFonts.sarabun()),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent, foregroundColor: Colors.white),
            child: Text('บันทึกทั้งหมด', style: GoogleFonts.sarabun()),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _firebaseService.addLeaveReasons(additions);
    await _loadDropdownData();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('เพิ่มเหตุผลใหม่ ${additions.length} รายการเรียบร้อย'),
        backgroundColor: AppColors.positive,
      ));
    }
  }

  Future<int> _migrateMasterToNumericSchema(String collectionName) async {
    // 🛡️ ปิดการเขียน Firebase ถาวรตามนโยบายความปลอดภัย
    return 0;
  }

  /// ข้อความ error ที่อ่านรู้เรื่อง — ฐานข้อมูลส่งเหตุผลภาษาไทยมาใน message แล้ว
  String _dbError(Object e) => e is PostgrestException
      ? e.message
      : e.toString().replaceFirst('Exception: ', '');

  Future<void> _renameMasterItem(String oldValue, String newValue) async {
    final collection = _masterCollectionForCurrentTab();
    if (collection.isEmpty) return;

    // 🚀 อัปเดตชื่อใน Supabase เท่านั้น — ห้ามแตะ Firebase
    final pair = _supabaseTableAndNameField(collection);
    final table = pair.$1;
    final nameField = pair.$2;

    try {
      final client = _firebaseService.supabaseClient;
      if (client != null) {
        // ค้นด้วยชื่อ — ต้องจำกัดโรงเรียน ไม่งั้นไปเปลี่ยนชื่อของโรงเรียนอื่นด้วย
        var query = client
            .from(table)
            .update({nameField: newValue}).eq(nameField, oldValue);
        if (FirebaseService.schoolScopedTables.contains(table) ||
            table == 'roles') {
          // roles: แก้ได้เฉพาะสิทธิ์ของโรงเรียนนี้ (สิทธิ์หลักล็อกไว้)
          query = FirebaseService.inSchool(query);
        }
        // RLS ไม่ให้แก้ = ไม่มีแถวเปลี่ยน แต่ไม่ error — ต้องบอกผู้ใช้ตามจริง
        final changed = await query.select();
        if ((changed as List).isEmpty) {
          throw Exception('ไม่มีสิทธิ์แก้รายการนี้');
        }
      }
    } catch (e) {
      debugPrint('Supabase _renameMasterItem error: $e');
      await _loadDropdownData();
      rethrow;
    }

    await _loadDropdownData();
  }

  Future<void> _deleteMasterItem(String value) async {
    final collection = _masterCollectionForCurrentTab();
    if (collection.isEmpty) return;

    // 🚀 ลบออกจาก Supabase เท่านั้น — ห้ามแตะ Firebase
    final pair = _supabaseTableAndNameField(collection);
    final table = pair.$1;
    final nameField = pair.$2;

    try {
      final client = _firebaseService.supabaseClient;
      if (client != null) {
        // ลบด้วยชื่อ — ต้องจำกัดโรงเรียน ไม่งั้นไปลบของโรงเรียนอื่นด้วย
        var query = client.from(table).delete().eq(nameField, value);
        if (FirebaseService.schoolScopedTables.contains(table) ||
            table == 'roles') {
          query = FirebaseService.inSchool(query);
        }
        final deleted = await query.select();
        if ((deleted as List).isEmpty) {
          throw Exception('ไม่มีสิทธิ์ลบรายการนี้');
        }
      }
    } catch (e) {
      debugPrint('Supabase _deleteMasterItem error: $e');
      await _loadDropdownData();
      rethrow;
    }

    await _loadDropdownData();
  }

  Future<void> _showEditMasterItemDialog(
      String currentValue, Color color) async {
    final controller = TextEditingController(text: currentValue);
    final newValue = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('แก้ไขรายการ',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'ชื่อรายการ',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: color, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newValue == null || newValue.isEmpty || newValue == currentValue) {
      return;
    }
    if (_masterItemsForCurrentTab().contains(newValue)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('มีรายการนี้อยู่แล้ว'),
          backgroundColor: AppColors.pending,
        ));
      }
      return;
    }

    try {
      await _renameMasterItem(currentValue, newValue);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('แก้ไขรายการเรียบร้อยแล้ว'),
          backgroundColor: AppColors.positive,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('แก้ไขไม่สำเร็จ: ${_dbError(e)}'),
          backgroundColor: AppColors.negative,
        ));
      }
    }
  }

  Widget _buildMasterCard(
      String title, IconData icon, Color color, List<String> currentItems) {
    final TextEditingController masterCtrl = TextEditingController();
    final masterCollection = _masterCollectionForCurrentTab();
    final usesNumericSchema =
        _masterIdFieldForCollection(masterCollection).isNotEmpty;
    final visibleItems = currentItems
        .where((item) => !item.contains('เลือก') && item.trim().isNotEmpty)
        .toList();
    // ตำแหน่ง/วิทยฐานะ/ประเภทการลา ใช้ร่วมกันทุกโรงเรียน — แก้ได้เฉพาะส่วนกลาง
    final readOnly = _masterTabIsShared && !SchoolInfo.isSuperAdmin;
    final isRolesTab = masterCollection == 'Roles';
    final coreRoles = isRolesTab ? _coreRoleNames : const <String>{};
    final String? scopeNote = _masterTabIsShared
        ? 'ข้อมูลกลาง ใช้ร่วมกันทุกโรงเรียน — '
            '${readOnly ? 'แก้ไขได้เฉพาะผู้ดูแลระบบส่วนกลาง' : 'แก้แล้วมีผลกับทุกโรงเรียน'}'
        : isRolesTab
            ? 'สิทธิ์ที่มีรูปกุญแจเป็นสิทธิ์กลาง ใช้ทุกโรงเรียน แก้หรือลบไม่ได้ · '
                'สิทธิ์อื่นเป็นของโรงเรียนนี้ แก้ชื่อ/ลบได้ สิทธิ์ใหม่เริ่มต้นเหมือน "ครู"'
            : (masterCollection == 'Departments' ||
                    masterCollection == 'AdminRoles' ||
                    masterCollection == 'LeaveReasons')
                ? 'ข้อมูลเฉพาะโรงเรียนนี้ ไม่กระทบโรงเรียนอื่น'
                : null;

    return _buildGlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Container(height: 4, width: double.infinity, color: color),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: GoogleFonts.sarabun(
                            fontWeight: FontWeight.w600, fontSize: 16)),
                    Text("รายการทั้งหมด ${visibleItems.length} รายการ",
                        style:
                            const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                  ],
                ),
                const Spacer(),
                if (usesNumericSchema && !readOnly) ...[
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(masterCollection == 'LeaveReasons'
                                ? 'กำลังวิเคราะห์เหตุผลจากใบลาทั้งหมด...'
                                : 'กำลังอัปเดตข้อมูลเดิม...'),
                            duration: const Duration(seconds: 1),
                          ),
                        );

                        // แท็บเหตุผลการลา: วิเคราะห์จากเหตุผลที่ครูเคยกรอกจริง
                        if (masterCollection == 'LeaveReasons') {
                          if (mounted) {
                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          }
                          await _syncLeaveReasonsFromLeaves();
                          return;
                        }

                        final updated = await _migrateMasterToNumericSchema(
                            masterCollection);

                        if (mounted) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'อัปเดตข้อมูลเรียบร้อย $updated รายการ',
                              ),
                              backgroundColor: AppColors.positive,
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('อัปเดตข้อมูลไม่สำเร็จ: $e'),
                              backgroundColor: AppColors.negative,
                            ),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text('อัปเดตข้อมูล'),
                    style: TextButton.styleFrom(
                      foregroundColor: color,
                      textStyle: GoogleFonts.sarabun(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                IconButton(
                    onPressed: _loadDropdownData,
                    icon: const Icon(Icons.refresh_rounded,
                        size: 18, color: AppColors.textSecondary))
              ],
            ),
          ),
          if (scopeNote != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              color: color.withValues(alpha: 0.06),
              child: Row(children: [
                Icon(
                    _masterTabIsShared || isRolesTab
                        ? Icons.public_rounded
                        : Icons.school_rounded,
                    size: 15,
                    color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(scopeNote,
                      style: GoogleFonts.sarabun(
                          fontSize: 12, color: AppColors.textSecondary)),
                ),
              ]),
            ),
          const Divider(height: 1),
          Container(
            height: 400,
            padding: const EdgeInsets.all(20),
            child: visibleItems.isEmpty
                ? Center(
                    child: Text(
                      'ยังไม่มีข้อมูลในหมวดนี้',
                      style: GoogleFonts.sarabun(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  )
                : Scrollbar(
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      child: SizedBox(
                        width: double.infinity,
                        child: DataTable(
                          headingRowColor:
                              WidgetStateProperty.all(AppColors.page),
                          dataRowMinHeight: 48,
                          dataRowMaxHeight: 56,
                          horizontalMargin: 16,
                          columnSpacing: 28,
                          dividerThickness: 0.8,
                          headingTextStyle: GoogleFonts.sarabun(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                          dataTextStyle: GoogleFonts.sarabun(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                          columns: const [
                            DataColumn(label: Text('ลำดับ')),
                            DataColumn(label: Text('รายการ')),
                            DataColumn(label: Text('สถานะ')),
                            DataColumn(label: Text('จัดการ')),
                          ],
                          rows: List.generate(visibleItems.length, (index) {
                            final item = visibleItems[index];
                            final orderKey =
                                _masterOrderKey(masterCollection, item);
                            final displayOrder = usesNumericSchema
                                ? (_masterOrderByKey[orderKey]?.toString() ??
                                    '${index + 1}')
                                : '${index + 1}';
                            final isCoreRole = coreRoles.contains(item);
                            final locked = readOnly || isCoreRole;
                            final (statusText, statusColor) = isRolesTab
                                ? (isCoreRole
                                    ? ('ทุกโรงเรียน', AppColors.accent)
                                    : ('เฉพาะโรงเรียนนี้', AppColors.positive))
                                : ('ใช้งาน', AppColors.positive);
                            return DataRow(
                              color: WidgetStateProperty.resolveWith((states) {
                                return index.isEven
                                    ? Colors.white
                                    : const Color(0xFFFAFBFC);
                              }),
                              cells: [
                                DataCell(Text(displayOrder)),
                                DataCell(
                                  Row(
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: color,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Flexible(
                                        child: Text(
                                          item,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                DataCell(
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color:
                                          statusColor.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                          color: statusColor.withValues(
                                              alpha: 0.16)),
                                    ),
                                    child: Text(
                                      statusText,
                                      style: GoogleFonts.sarabun(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(
                                  locked
                                      ? Tooltip(
                                          message: isCoreRole
                                              ? 'สิทธิ์หลักของระบบ แก้หรือลบไม่ได้'
                                              : 'แก้ไขได้เฉพาะผู้ดูแลระบบส่วนกลาง',
                                          child: Icon(
                                              Icons.lock_outline_rounded,
                                              size: 17,
                                              color: AppColors.textSecondary),
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'แก้ไข',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  _showEditMasterItemDialog(
                                                      item, color),
                                              icon: Icon(Icons.edit_outlined,
                                                  size: 17, color: color),
                                            ),
                                            IconButton(
                                              tooltip: 'ลบ',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () async {
                                                bool confirm = await showDialog(
                                                        context: context,
                                                        builder:
                                                            (ctx) =>
                                                                AlertDialog(
                                                                  title: const Text(
                                                                      'ยืนยันการลบ'),
                                                                  content: Text(
                                                                      'คุณครูแน่ใจนะครับว่าจะลบ "$item"?'),
                                                                  actions: [
                                                                    TextButton(
                                                                        onPressed: () => Navigator.pop(
                                                                            ctx,
                                                                            false),
                                                                        child: const Text(
                                                                            'ยกเลิก')),
                                                                    TextButton(
                                                                        onPressed: () => Navigator.pop(
                                                                            ctx,
                                                                            true),
                                                                        child: const Text(
                                                                            'ลบเลย',
                                                                            style:
                                                                                TextStyle(color: AppColors.negative))),
                                                                  ],
                                                                )) ??
                                                    false;

                                                if (confirm) {
                                                  try {
                                                    await _deleteMasterItem(
                                                        item);
                                                    if (mounted) {
                                                      ScaffoldMessenger.of(
                                                              context)
                                                          .showSnackBar(
                                                              const SnackBar(
                                                        content: Text(
                                                            'ลบรายการเรียบร้อยแล้ว'),
                                                        backgroundColor:
                                                            AppColors.positive,
                                                      ));
                                                    }
                                                  } catch (e) {
                                                    if (mounted) {
                                                      ScaffoldMessenger.of(
                                                              context)
                                                          .showSnackBar(
                                                              SnackBar(
                                                        content: Text(
                                                            'ลบไม่สำเร็จ: ${_dbError(e)}'),
                                                        backgroundColor:
                                                            AppColors.negative,
                                                      ));
                                                    }
                                                  }
                                                }
                                              },
                                              icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 17,
                                                  color: AppColors.negative),
                                            ),
                                          ],
                                        ),
                                ),
                              ],
                            );
                          }),
                        ),
                      ),
                    ),
                  ),
          ),
          if (!readOnly) const Divider(height: 1),
          if (!readOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: TextField(
                        controller: masterCtrl,
                        style: GoogleFonts.sarabun(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: "เพิ่ม $title ใหม่...",
                          hintStyle: GoogleFonts.sarabun(
                              fontSize: 13, color: Colors.black26),
                          filled: true,
                          fillColor: AppColors.page,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 0),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: AppColors.raised)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: AppColors.raised)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: () async {
                      final String val = masterCtrl.text.trim();
                      if (val.isEmpty) return;

                      if (masterCollection.isEmpty) return;

                      try {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(
                          content: Text('กำลังบันทึกข้อมูลลงฐานข้อมูล...'),
                          duration: Duration(seconds: 1),
                        ));

                        await _createMasterItem(masterCollection, val);

                        masterCtrl.clear();
                        if (mounted) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context)
                              .showSnackBar(const SnackBar(
                            content: Text('บันทึกข้อมูลใหม่สำเร็จแล้ว'),
                            backgroundColor: AppColors.positive,
                          ));
                          _loadDropdownData();
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('ล้มเหลว: ${_dbError(e)}'),
                            backgroundColor: AppColors.negative,
                          ));
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: color,
                      minimumSize: const Size(44, 44),
                      padding: EdgeInsets.zero,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Icon(Icons.add_rounded,
                        color: Colors.white, size: 22),
                  )
                ],
              ),
            )
        ],
      ),
    );
  }

  // ==========================================
  // TAB 3: สิทธิ์การเข้าถึง (Permissions)
  // ==========================================
  String get _permissionCollectionName =>
      _permissionViewTab == 0 ? 'Permissions' : 'MobilePermissions';

  String get _permissionViewTitle =>
      _permissionViewTab == 0 ? 'หน้า PC' : 'หน้ามือถือ';

  Map<int, String> get _permissionMenuMapping =>
      _permissionViewTab == 0 ? _menuIdMapping : _mobileMenuIdMapping;

  bool _readPermissionValue(
      Map<String, dynamic> data, String pageId, String pageName) {
    final numericValue = data[pageId];
    final nameValue = data[pageName];
    if (pageId == '6' && numericValue == null && nameValue == null) return true;
    return _isTruthy(numericValue) || _isTruthy(nameValue);
  }

  static bool _isTruthy(dynamic v) {
    if (v == null) return false;
    if (v == true || v == 1) return true;
    final s = v.toString().trim().toUpperCase();
    return s == 'TRUE' || s == '1';
  }

  Widget _buildPermissionScopeButton(int index, IconData icon, String title) {
    final isActive = _permissionViewTab == index;
    return InkWell(
      onTap: () => setState(() {
        _permissionViewTab = index;
        _permsFuture = null;
      }),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: isActive ? AppColors.accentSoft : Colors.transparent),
          boxShadow: isActive
              ? [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 2))
                ]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 18,
                color: isActive ? accentColor : AppColors.textSecondary),
            const SizedBox(width: 8),
            Text(
              title,
              style: GoogleFonts.sarabun(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w600,
                color: isActive ? primaryColor : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermsTab() {
    final menuEntries = _permissionMenuMapping.entries.toList();

    _permsFuture ??= _firebaseService
        .getAllPermissionDocsFromSupabase(_permissionCollectionName);

    return _buildGlassCard(
      padding: EdgeInsets.zero,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _permsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: Padding(
                    padding: EdgeInsets.all(60),
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.textSecondary)));
          }

          final Map<String, Map<String, dynamic>> rolePerms = {};
          if (snapshot.hasData) {
            for (var doc in snapshot.data!) {
              final id = doc['id']?.toString() ?? '';
              if (id.isNotEmpty) rolePerms[id] = doc;
            }
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("การกำหนดสิทธิ์",
                            style: GoogleFonts.sarabun(
                                fontSize: 24,
                                fontWeight: FontWeight.w600,
                                color: primaryColor)),
                        const SizedBox(height: 4),
                        Text(
                            "ตั้งค่าการมองเห็นเมนู$_permissionViewTitle · เฉพาะโรงเรียนนี้",
                            style: const TextStyle(
                                color: AppColors.textSecondary, fontSize: 13)),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.raised,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildPermissionScopeButton(
                                  0, Icons.desktop_windows_rounded, 'หน้า PC'),
                              _buildPermissionScopeButton(
                                  1, Icons.phone_android_rounded, 'หน้ามือถือ'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        // เขียนสิทธิ์ที่แสดงอยู่ตอนนี้ลงฐานข้อมูลใหม่ทั้งหมด
                        //
                        // ตาราง Permissions/MobilePermissions เก็บแบบ
                        // "หนึ่งแถวต่อหนึ่งเมนูต่อหนึ่งสิทธิ์" (id_role, menu_id, status)
                        // ของเดิมเขียนเป็นเอกสารเดียวต่อสิทธิ์แบบ Firebase
                        // และใช้คอลัมน์ 'id' ที่ไม่มีจริง จึงล้มทุกครั้ง แต่ error
                        // ถูกกลืนไว้แล้วขึ้นข้อความว่าสำเร็จ ทั้งที่ไม่ได้บันทึกอะไรเลย
                        final client = _firebaseService.supabaseClient;
                        if (client == null) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'ยังเชื่อมต่อฐานข้อมูลไม่ได้ กรุณาลองใหม่')));
                          }
                          return;
                        }

                        final records = <Map<String, dynamic>>[];
                        final now = DateTime.now().toIso8601String();
                        String? failed;

                        try {
                          for (final role in _permissionRoles) {
                            final currentData = rolePerms[role] ?? {};

                            // ชื่อสิทธิ์ที่แสดงบนหน้าจอ ต้องแปลงเป็น ID_Roles ก่อน
                            final idRole = _roleIdByName(role);
                            if (idRole == null) continue;

                            for (final entry in menuEntries) {
                              final pageId = entry.key.toString();
                              final pageName = entry.value;
                              final allowed = _readPermissionValue(
                                  currentData, pageId, pageName);
                              // เมนูที่เห็นแยกตามโรงเรียน (roles_per_school.sql)
                              records.add(FirebaseService.withSchool(
                                  _permissionCollectionName, {
                                'id_role': idRole,
                                'menu_id': int.tryParse(pageId) ?? 0,
                                'status': allowed ? '1' : '0',
                                'updatedAt': now,
                              }));
                            }
                          }

                          if (records.isNotEmpty) {
                            await client.from(_permissionCollectionName).upsert(
                                records,
                                onConflict: 'id_school,id_role,menu_id');
                          }
                        } catch (e) {
                          // ห้ามกลืน error แล้วบอกว่าสำเร็จ ต้องบอกตามจริง
                          debugPrint('❌ บันทึกสิทธิ์ไม่สำเร็จ: $e');
                          failed = e.toString();
                        }

                        if (mounted) setState(() => _permsFuture = null);

                        // context ตรงนี้มาจาก builder ไม่ใช่ของ State
                        // จึงต้องเช็ก context.mounted ของมันเอง
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            backgroundColor:
                                failed == null ? null : AppColors.negative,
                            content: Text(failed == null
                                ? 'บันทึกสิทธิ์ ${records.length} รายการเรียบร้อย'
                                : 'บันทึกสิทธิ์ไม่สำเร็จ: $failed'),
                          ));
                        }
                      },
                      icon:
                          const Icon(Icons.cleaning_services_rounded, size: 18),
                      label: const Text("บันทึกและล้างข้อมูลเก่า"),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: accentColor,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.raised),

              // 💎 หัวตาราง
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                        bottom:
                            BorderSide(color: AppColors.line, width: 1.5))),
                child: Row(
                  children: [
                    Expanded(
                        flex: 2,
                        child: Text(
                            _permissionViewTab == 0
                                ? 'รายการหน้าเมนูระบบ'
                                : 'รายการหน้าเมนูมือถือ',
                            style: GoogleFonts.sarabun(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: AppColors.textSecondary))),
                    ..._permissionRoles.map((role) => Expanded(
                          child: Center(
                            child: Text(role,
                                style: GoogleFonts.sarabun(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary)),
                          ),
                        )),
                  ],
                ),
              ),

              // 💎 รายการสิทธิ์
              Column(
                children: menuEntries.map((entry) {
                  final idx = entry.key;
                  final pageName = entry.value;
                  final pageId = idx.toString();

                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(
                            bottom: BorderSide(color: AppColors.raised))),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Row(
                            children: [
                              const Icon(Icons.check_circle_outline_rounded,
                                  size: 16, color: AppColors.textMuted),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(pageName,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.sarabun(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF334155))),
                              ),
                            ],
                          ),
                        ),
                        ..._permissionRoles.map((role) {
                          final currentData = rolePerms[role] ?? {};
                          bool hasAccess = _readPermissionValue(
                              currentData, pageId, pageName);
                          bool isLockAdmin =
                              role == 'ผู้ดูแลระบบ' && (idx == 4);

                          return Expanded(
                            child: Center(
                              child: Transform.scale(
                                scale: 0.7,
                                child: Switch(
                                  value: hasAccess,
                                  activeThumbColor: accentColor,
                                  onChanged: isLockAdmin
                                      ? null
                                      : (val) async {
                                          final client =
                                              _firebaseService.supabaseClient;
                                          if (client == null) return;
                                          try {
                                            int? resolvedId = int.tryParse(
                                                currentData['id_role']
                                                        ?.toString() ??
                                                    '');
                                            resolvedId ??= _roleIdByName(role);
                                            if (resolvedId == null) return;
                                            // เมนูที่เห็นแยกตามโรงเรียน
                                            await client
                                                .from(_permissionCollectionName)
                                                .upsert(
                                                    FirebaseService.withSchool(
                                                        _permissionCollectionName,
                                                        {
                                                          'id_role': resolvedId,
                                                          'menu_id':
                                                              int.tryParse(
                                                                      pageId) ??
                                                                  0,
                                                          'status':
                                                              val ? '1' : '0',
                                                          'updatedAt': DateTime
                                                                  .now()
                                                              .toIso8601String(),
                                                        }),
                                                    onConflict:
                                                        'id_school,id_role,menu_id');
                                            if (mounted) {
                                              setState(() {
                                                _permsFuture = null;
                                              });
                                            }
                                          } catch (e) {
                                            debugPrint(
                                                ' Supabase permission toggle error: $e');
                                            if (mounted) {
                                              ScaffoldMessenger.of(this.context)
                                                  .showSnackBar(SnackBar(
                                                backgroundColor:
                                                    AppColors.negative,
                                                content: Text(
                                                    'บันทึกสิทธิ์ไม่สำเร็จ: $e'),
                                              ));
                                            }
                                          }
                                        },
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 48),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(bool isMedium) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 20,
      runSpacing: 20,
      children: [
        if (widget.onBack != null)
          IconButton(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: Colors.black, size: 22),
          ),
        // Segmented Tabs (Glassmorphism style)
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 2))
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildTabButton(0, Icons.manage_accounts, "จัดการผู้ใช้งาน"),
                _buildTabButton(1, Icons.storage, "ข้อมูลพื้นฐานระบบ"),
                _buildTabButton(2, Icons.verified_user, "กำหนดสิทธิ์เข้าถึง"),
                _buildTabButton(3, Icons.cloud_download, "นำเข้าข้อมูล"),
                _buildTabButton(
                    4, Icons.notifications_active_rounded, "ตั้งค่า LINE"),
                _buildTabButton(
                    5, Icons.account_balance_wallet_rounded, "ปีงบประมาณ"),
                _buildTabButton(
                    6, Icons.event_available_rounded, "ตั้งค่าวันหยุด"),
                _buildTabButton(
                    7, Icons.calendar_today_rounded, "ตั้งค่าวันทำงานพิเศษ"),
                _buildTabButton(8, Icons.school_rounded, "ข้อมูลโรงเรียน"),
                _buildTabButton(9, Icons.fingerprint_rounded, "นำเข้าเวลาสแกน"),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabButton(int index, IconData icon, String title) {
    bool isActive = _currentTab == index;
    return InkWell(
      onTap: () {
        setState(() => _currentTab = index);
        if (index == 0) _refreshUsers();
      },
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: isActive ? AppColors.raised : Colors.transparent),
          boxShadow: isActive
              ? [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 4)
                ]
              : [],
        ),
        child: Row(
          children: [
            Icon(icon,
                size: 16,
                color: isActive ? accentColor : AppColors.textSecondary),
            const SizedBox(width: 8),
            Text(
              title,
              style: GoogleFonts.sarabun(
                fontSize: 14,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w600,
                color: isActive ? primaryColor : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddForm(bool isMobile) {
    return Container(
      width: isMobile ? double.infinity : 400,
      padding: const EdgeInsets.all(24), // ปรับระยะ Padding ให้กระชับขึ้นครับ
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 20,
                offset: const Offset(0, 10))
          ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(
                      color: AppColors.pending,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 12),
              Text(_isEditing ? 'แก้ไขผู้ใช้งาน' : 'เพิ่มผู้ใช้งาน',
                  style: GoogleFonts.sarabun(
                      fontSize: 18, fontWeight: FontWeight.w600)),
              const Spacer(),
              IconButton(
                tooltip: 'ปิด',
                onPressed: _isSavingUser || _isUploading
                    ? null
                    : () => Navigator.of(_formDialogContext!).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Center(
            child: InkWell(
              onTap:
                  _showPhotoOptions, // 📸 เปลี่ยนเมนูให้เลือกได้ว่าจะอัปโหลดหรือใช้ลิ้งค์ Drive ครับ
              borderRadius: BorderRadius.circular(50),
              child: Stack(
                children: [
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                        color: AppColors.raised,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 10)
                        ]),
                    clipBehavior: Clip.antiAlias,
                    child: ValueListenableBuilder(
                        valueListenable: _photoController,
                        builder: (context, val, child) {
                          if (_isUploading) {
                            return const Center(
                                child: Padding(
                                    padding: EdgeInsets.all(20),
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: AppColors.accent)));
                          }
                          // แปลงลิงก์ด้วยตัวกลางเดียวกับหน้าอื่น ๆ ครับ
                          final imgUrl = resolveDisplayImageUrl(val.text);
                          if (imgUrl != null) {
                            return Image.network(imgUrl,
                                webHtmlElementStrategy:
                                    WebHtmlElementStrategy.prefer,
                                fit: BoxFit.cover,
                                errorBuilder: (c, e, s) => const Icon(
                                    Icons.people,
                                    size: 50,
                                    color: AppColors.textSecondary));
                          }
                          return const Icon(Icons.people_alt_outlined,
                              color: AppColors.textSecondary, size: 32);
                        }),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                          color: AppColors.accent, shape: BoxShape.circle),
                      child: const Icon(Icons.edit_outlined,
                          color: Colors.white, size: 14),
                    ),
                  )
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildFieldLabel(
              'ลิ้งค์รูปภาพโปรไฟล์ (ใช้ลิ้งค์ Google Drive เพื่อเก็บข้อมูลบน Cloud)'),
          _buildTextField(
              _photoController, 'วางลิ้งค์รูปภาพจาก Google Drive ที่นี่...'),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
                ' แนะนำ: ใช้ลิ้งค์ Google Drive เพื่อการเชื่อมต่อกับ Google Sheets ที่สมบูรณ์แบบครับ',
                style: GoogleFonts.sarabun(
                    fontSize: 11, color: AppColors.pending)),
          ),
          const SizedBox(height: 24),
          _buildFieldLabel('ชื่อ-นามสกุล'),
          _buildTextField(_nameController, 'เช่น ครูสมศรี เรียนดี'),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    _buildFieldLabel('ชื่อผู้ใช้'),
                    _buildTextField(_userController, 'user123')
                  ])),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    _buildFieldLabel('รหัสผ่าน'),
                    _buildTextField(_passController,
                        _isEditing ? 'เว้นว่าง = ไม่เปลี่ยน' : '********',
                        obscure: true)
                  ])),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    _buildFieldLabel('อีเมล'),
                    _buildTextField(_emailController, 'name@example.com',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress)
                  ])),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    _buildFieldLabel('เบอร์โทรติดต่อ'),
                    _buildTextField(_phoneController, '08X-XXX-XXXX',
                        icon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone)
                  ])),
            ],
          ),
          const SizedBox(height: 20),
          _buildFieldLabel('เลขบัตรประชาชน (ใช้ล็อกอินระบบใหม่)'),
          _buildTextField(_citizenController, 'x-xxxx-xxxxx-xx-x',
              icon: Icons.badge_outlined, keyboardType: TextInputType.number),
          const SizedBox(height: 20),
          _buildFieldLabel('ตำแหน่ง'),
          _buildDropdownField(
              items: _positions,
              val: _selectedPos,
              onC: (v) => _updateUserForm(() => _selectedPos = v!),
              icon: Icons.business_center_outlined,
              hint: 'เลือกตำแหน่ง'),
          const SizedBox(height: 20),
          _buildFieldLabel('กลุ่มสาระการเรียนรู้'),
          _buildDropdownField(
              items: _departments,
              val: _selectedDept,
              onC: (v) => _updateUserForm(() => _selectedDept = v!),
              icon: Icons.grid_view_outlined,
              hint: 'เลือกกลุ่มสาระการเรียนรู้'),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('วิทยฐานะ'),
                    _buildDropdownField(
                        items: _ranks,
                        val: _selectedRank,
                        onC: (v) => _updateUserForm(() => _selectedRank = v!),
                        hint: 'เลือกวิทยฐานะ'),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('สิทธิ์ (ROLE)'),
                    _buildDropdownField(
                        items: _roles,
                        val: _selectedRole,
                        onC: (v) => _updateUserForm(() => _selectedRole = v!),
                        hint: 'เลือกสิทธิ์'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              const Icon(Icons.tips_and_updates_outlined,
                  size: 16, color: AppColors.pending),
              const SizedBox(width: 8),
              Text('ตำแหน่งงานบริหาร',
                  style: GoogleFonts.sarabun(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.pending)),
            ],
          ),
          const SizedBox(height: 8),
          _buildDropdownField(
              items: _adminPositions,
              val: _adminPosController.text,
              onC: (v) => _updateUserForm(() => _adminPosController.text = v!),
              icon: Icons.stars_outlined,
              color: AppColors.pendingSoft,
              iconColor: AppColors.pending,
              hint: 'ไม่มีตำแหน่งบริหาร'),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
                'ใช้แสดงชื่อผู้ลงนามท้ายใบลา ตามผู้ที่ดำรงตำแหน่งในวันที่ส่งใบลา',
                style:
                    GoogleFonts.sarabun(fontSize: 11, color: Colors.black26)),
          ),
          if (_adminPosChanged) _buildAdminPositionChange(),
          if (_isEditing && _editingAdminHistory.isNotEmpty)
            _buildAdminPositionHistory(),
          const SizedBox(height: 40),
          if (_userFormError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(_userFormError!,
                  style: GoogleFonts.sarabun(color: AppColors.negative)),
            ),
          ElevatedButton.icon(
            onPressed: _isSavingUser || _isUploading ? null : _saveUser,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(
                _isSavingUser
                    ? 'กำลังบันทึก...'
                    : (_isEditing ? 'แก้ไขข้อมูล' : 'บันทึกข้อมูลผู้ใช้'),
                style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.text,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          )
        ],
      ),
    );
  }

  Widget _buildUserList(bool isMobile, List<Map<String, dynamic>> users) {
    final pageSize = _usersPageSize == 0
        ? (users.isEmpty ? 1 : users.length)
        : _usersPageSize;
    final pageCount = users.isEmpty ? 1 : (users.length / pageSize).ceil();
    final page = _usersPage.clamp(0, pageCount - 1);
    final start = page * pageSize;
    final end = (start + pageSize).clamp(0, users.length);
    final pageUsers = users.sublist(start, end);
    final waitingCount =
        users.where((u) => u['forgotPasswordStatus'] == 'waiting').length;

    return LayoutBuilder(builder: (context, box) {
      // จอแคบ (มือถือ): การ์ดทีละคนแทนตารางกว้าง 1,200px — เดิมส่วนหัว/ท้าย
      // ตัดหลายบรรทัดจนกินความสูงหมด รายชื่อเลยไม่เหลือที่แสดง
      final narrow = box.maxWidth < 700;
      return Container(
        padding: EdgeInsets.all(narrow ? 14 : 24),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          _buildUserListHeader(users, narrow),
          SizedBox(height: narrow ? 10 : 16),
          if (waitingCount > 0) _buildEmergencyAlertBar(waitingCount),
          Expanded(
            child: users.isEmpty
                ? Center(
                    child: Text(_showInactive && _searchText.trim().isEmpty
                        ? 'ไม่มีคนพ้นสภาพ'
                        : 'ไม่พบผู้ใช้งาน'))
                : narrow
                    ? Scrollbar(
                        controller: _scrollController,
                        child: ListView.separated(
                          controller: _scrollController,
                          itemCount: pageUsers.length,
                          separatorBuilder: (_, __) => const Divider(
                              height: 1, color: AppColors.raised),
                          itemBuilder: (context, index) =>
                              _buildUserCard(pageUsers[index]),
                        ),
                      )
                    : LayoutBuilder(builder: (context, constraints) {
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: constraints.maxWidth < 1200
                                ? 1200
                                : constraints.maxWidth,
                            child: Column(children: [
                              _buildUsersTableHeader(),
                              const Divider(height: 1),
                              Expanded(
                                child: Scrollbar(
                                  controller: _scrollController,
                                  thumbVisibility: true,
                                  child: ListView.builder(
                                    controller: _scrollController,
                                    itemCount: pageUsers.length,
                                    itemBuilder: (context, index) =>
                                        _buildUsersTableRow(pageUsers[index]),
                                  ),
                                ),
                              ),
                            ]),
                          ),
                        );
                      }),
          ),
          // ระหว่างพิมพ์ค้นหาบนมือถือ (แป้นพิมพ์เปิด) ซ่อนแถบเลื่อนหน้า ให้รายชื่อมีที่แสดง
          if (!(narrow && MediaQuery.viewInsetsOf(context).bottom > 0)) ...[
            Divider(height: narrow ? 16 : 24),
            _buildUserPager(users.length, start, end, page, pageCount, narrow),
          ],
        ]),
      );
    });
  }

  /// แถบเลื่อนหน้า — มือถือรวมเป็นบรรทัดเดียว
  Widget _buildUserPager(
      int total, int start, int end, int page, int pageCount, bool narrow) {
    final pageSizeDropdown = DropdownButton<int>(
      value: _usersPageSize,
      isDense: true,
      underline: const SizedBox.shrink(),
      items: const [
        DropdownMenuItem(value: 10, child: Text('10')),
        DropdownMenuItem(value: 15, child: Text('15')),
        DropdownMenuItem(value: 20, child: Text('20')),
        DropdownMenuItem(value: 25, child: Text('25')),
        DropdownMenuItem(value: 0, child: Text('ทั้งหมด')),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() => _usersPageSize = value);
        _changeUsersPage(0);
      },
    );
    final nav = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'หน้าก่อนหน้า',
        visualDensity: VisualDensity.compact,
        onPressed: page > 0 ? () => _changeUsersPage(page - 1) : null,
        icon: const Icon(Icons.chevron_left),
      ),
      Text('หน้า ${page + 1} / $pageCount',
          style: GoogleFonts.sarabun(fontSize: narrow ? 13 : 14)),
      IconButton(
        tooltip: 'หน้าถัดไป',
        visualDensity: VisualDensity.compact,
        onPressed:
            page + 1 < pageCount ? () => _changeUsersPage(page + 1) : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ]);

    if (narrow) {
      return Row(children: [
        Text('ต่อหน้า ', style: GoogleFonts.sarabun(fontSize: 13)),
        pageSizeDropdown,
        const Spacer(),
        nav,
      ]);
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('แสดงต่อหน้า'),
            const SizedBox(width: 12),
            pageSizeDropdown,
          ]),
          Text('แสดง ${total == 0 ? 0 : start + 1}–$end จาก $total รายการ'),
          nav,
        ],
      ),
    );
  }

  /// ส่วนหัวรายชื่อ: ชื่อ + จำนวน (+ รีเฟรช) แล้วแถวเดียว: ค้นหา · พ้นสภาพ · เพิ่มผู้ใช้
  Widget _buildUserListHeader(List<Map<String, dynamic>> users, bool narrow) {
    final search = TextField(
      onChanged: (value) {
        setState(() => _searchText = value);
        _changeUsersPage(0);
      },
      decoration: InputDecoration(
        hintText: narrow ? 'ค้นหา' : 'ค้นหา ID ชื่อ หรือ username',
        prefixIcon: const Icon(Icons.search, size: 18),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
      style: GoogleFonts.sarabun(fontSize: 13),
    );
    final inactiveChip = FilterChip(
      label: Text(
          narrow
              ? 'พ้นสภาพ ($_inactiveCount)'
              : 'ดูเฉพาะคนพ้นสภาพ ($_inactiveCount)',
          style: GoogleFonts.sarabun(fontSize: 12)),
      tooltip: 'ดูเฉพาะคนที่ลาออก / เกษียณ / ย้าย (ปกติซ่อนไว้)',
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selected: _showInactive,
      onSelected: (v) {
        setState(() => _showInactive = v);
        _changeUsersPage(0);
      },
    );
    final addButton = narrow
        ? IconButton.filled(
            tooltip: 'เพิ่มผู้ใช้ใหม่',
            onPressed: () => _openUserForm(),
            style: IconButton.styleFrom(backgroundColor: primaryColor),
            icon: const Icon(Icons.person_add_alt_1, size: 20),
          )
        : FilledButton.icon(
            onPressed: () => _openUserForm(),
            icon: const Icon(Icons.person_add_alt_1, size: 18),
            label: const Text('เพิ่มผู้ใช้ใหม่'),
            style: FilledButton.styleFrom(backgroundColor: primaryColor),
          );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('รายชื่อผู้ใช้งาน',
                style: GoogleFonts.sarabun(
                    fontSize: narrow ? 17 : 18, fontWeight: FontWeight.w600)),
            Text(
                _showInactive
                    ? 'คนพ้นสภาพ ${users.length} คน'
                    : 'แสดง ${users.length} คน',
                style:
                    GoogleFonts.sarabun(fontSize: 12, color: AppColors.textSecondary)),
          ]),
        ),
        IconButton(
            tooltip: 'รีเฟรช',
            onPressed: _refreshUsers,
            icon: const Icon(Icons.refresh)),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        if (narrow)
          Expanded(child: search)
        else
          SizedBox(width: 260, child: search),
        const SizedBox(width: 8),
        inactiveChip,
        const SizedBox(width: 8),
        if (!narrow) const Spacer(),
        addButton,
      ]),
    ]);
  }

  /// การ์ดผู้ใช้บนมือถือ — ปุ่มจัดการรวมไว้ในเมนู ⋮
  Widget _buildUserCard(Map<String, dynamic> user) {
    final waiting = user['forgotPasswordStatus'] == 'waiting';
    final active = StaffStatus.isActive(user);
    final name = (user['fullName'] ?? user['name'] ?? '').toString();
    final key = (user['id_user'] ?? user['id'] ?? '').toString();
    final revealed = _revealedPasswords[key];
    final role = (user['permission'] ?? user['role'] ?? '').toString();
    final dept = (user['department'] ?? '').toString();
    final details = [
      (user['username'] ?? '').toString(),
      role,
      dept,
    ].where((s) => s.trim().isNotEmpty && s != '-').join(' · ');

    return Container(
      color: waiting
          ? AppColors.pendingSoft
          : active
              ? null
              : AppColors.page,
      padding: const EdgeInsets.fromLTRB(4, 10, 0, 10),
      child: Row(children: [
        _buildUserProfilePhoto(user),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? '-' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sarabun(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: active ? AppColors.text : AppColors.textSecondary)),
            if (details.isNotEmpty)
              Text(details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.sarabun(
                      fontSize: 12, color: AppColors.textSecondary)),
            if (!active || waiting || revealed != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  if (!active)
                    _userBadge(_employmentStatusText(user), AppColors.textSecondary)
                  else if (_leaveScheduled(user))
                    _userBadge(_employmentStatusText(user), AppColors.pending),
                  if (waiting)
                    _userBadge('ขอรีเซ็ตรหัสผ่าน', AppColors.pending),
                  if (revealed != null)
                    _userBadge('รหัส: $revealed', AppColors.positive),
                ]),
              ),
          ]),
        ),
        PopupMenuButton<String>(
          tooltip: 'จัดการ',
          icon: const Icon(Icons.more_vert),
          onSelected: (action) {
            switch (action) {
              case 'edit':
                _openUserForm(user: user);
              case 'status':
                _editEmploymentStatus(user);
              case 'reset':
                _enablePasswordReset(user);
              case 'password':
                if (revealed != null) {
                  setState(() => _revealedPasswords.remove(key));
                } else {
                  _showViewPasswordDialog(user);
                }
              case 'delete':
                _deleteUser(user);
            }
          },
          itemBuilder: (_) => [
            _userMenuItem('edit', Icons.edit_outlined, 'แก้ไข', AppColors.accent),
            _userMenuItem(
                'status',
                active
                    ? Icons.person_off_outlined
                    : Icons.settings_backup_restore,
                active ? 'พ้นสภาพ (ลาออก / เกษียณ / ย้าย)' : 'แก้สถานะ',
                active ? AppColors.textSecondary : AppColors.accent),
            _userMenuItem(
                'reset',
                Icons.lock_reset,
                waiting ? 'อนุมัติรีเซ็ตรหัสผ่าน' : 'รีเซ็ตรหัสผ่าน',
                AppColors.pending),
            _userMenuItem(
                'password',
                revealed == null
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                revealed == null ? 'ดูรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
                AppColors.textSecondary),
            _userMenuItem(
                'delete', Icons.delete_outline, 'ลบข้อมูล', AppColors.negative),
          ],
        ),
      ]),
    );
  }

  Widget _userBadge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(text,
            style: GoogleFonts.sarabun(
                fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );

  PopupMenuItem<String> _userMenuItem(
          String value, IconData icon, String label, Color color) =>
      PopupMenuItem(
        value: value,
        child: Row(children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Text(label, style: GoogleFonts.sarabun()),
        ]),
      );

  Widget _userTableCell(String value, int flex, {bool heading = false}) {
    return Expanded(
        flex: flex,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: heading
              ? Text(value,
                  style: GoogleFonts.sarabun(
                      fontSize: 12, fontWeight: FontWeight.w600))
              : SelectableText(value.trim().isEmpty ? '-' : value,
                  style: GoogleFonts.sarabun(fontSize: 12)),
        ));
  }

  Widget _buildUsersTableHeader() {
    return Row(children: [
      _userTableCell('ID', 1, heading: true),
      const SizedBox(
          width: 72,
          child: Text('รูปโปรไฟล์',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
      _userTableCell('ชื่อ-นามสกุล', 3, heading: true),
      _userTableCell('Username', 2, heading: true),
      _userTableCell('Password', 2, heading: true),
      _userTableCell('วิทยฐานะ', 2, heading: true),
      _userTableCell('ตำแหน่งบริหาร', 2, heading: true),
      _userTableCell('กลุ่มสาระการเรียนรู้', 3, heading: true),
      _userTableCell('สิทธิ์', 2, heading: true),
      const SizedBox(
          width: 184, child: Text('จัดการ', textAlign: TextAlign.center)),
    ]);
  }

  Widget _buildUsersTableRow(Map<String, dynamic> user) {
    final waiting = user['forgotPasswordStatus'] == 'waiting';
    final active = StaffStatus.isActive(user);
    final name = (user['fullName'] ?? user['name'] ?? '').toString();
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      decoration: BoxDecoration(
        color: waiting
            ? AppColors.pendingSoft
            : active
                ? Colors.white
                : AppColors.raised,
        border: const Border(bottom: BorderSide(color: AppColors.raised)),
      ),
      child: Row(children: [
        _userTableCell((user['id_user'] ?? user['id'] ?? '').toString(), 1),
        SizedBox(width: 72, child: Center(child: _buildUserProfilePhoto(user))),
        _userTableCell(
            active && !_leaveScheduled(user)
                ? name
                : '$name  · ${_employmentStatusText(user)}',
            3),
        _userTableCell((user['username'] ?? '').toString(), 2),
        Expanded(flex: 2, child: _buildPasswordCell(user)),
        _userTableCell(
            (user['academicStanding'] ?? user['วิทยฐานะ'] ?? '').toString(), 2),
        _userTableCell((user['ตำแหน่งงานบริหาร'] ?? '').toString(), 2),
        _userTableCell((user['department'] ?? '').toString(), 3),
        _userTableCell(
            (user['permission'] ?? user['role'] ?? '').toString(), 2),
        SizedBox(
            width: 184,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'แก้ไข',
                  onPressed: () => _openUserForm(user: user),
                  color: AppColors.accent,
                  icon: const Icon(Icons.edit_outlined, size: 20)),
              IconButton(
                  tooltip: active && !_leaveScheduled(user)
                      ? 'พ้นสภาพ (ลาออก / เกษียณ / ย้าย)'
                      : 'สถานะ: ${_employmentStatusText(user)}',
                  onPressed: () => _editEmploymentStatus(user),
                  color: active ? AppColors.textSecondary : AppColors.accent,
                  icon: Icon(
                      active
                          ? Icons.person_off_outlined
                          : Icons.settings_backup_restore,
                      size: 20)),
              IconButton(
                  tooltip: waiting ? 'อนุมัติรีเซ็ต' : 'รีเซ็ตรหัสผ่าน',
                  onPressed: () => _enablePasswordReset(user),
                  color: AppColors.pending,
                  icon: const Icon(Icons.lock_reset, size: 20)),
              IconButton(
                  tooltip: 'ลบข้อมูล',
                  onPressed: () => _deleteUser(user),
                  color: AppColors.negative,
                  icon: const Icon(Icons.delete_outline, size: 20)),
            ])),
      ]),
    );
  }

  /// รหัสผ่านที่เปิดเผยชั่วคราวหลังยืนยันตัวตนผ่านไลน์ (คีย์คือ id_user)
  /// ไม่เก็บถาวร รีเฟรชหน้าหรือกดปิดแล้วต้องขอรหัสยืนยันใหม่
  final Map<String, String> _revealedPasswords = {};

  /// ช่องรหัสผ่านในตาราง — ปิดบังไว้ ต้องยืนยันตัวตนผ่านไลน์ก่อนถึงจะเห็น
  Widget _buildPasswordCell(Map<String, dynamic> user) {
    final key = (user['id_user'] ?? user['id'] ?? '').toString();
    final revealed = _revealedPasswords[key];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: revealed == null
                ? Text('••••••',
                    style: GoogleFonts.sarabun(
                        fontSize: 12,
                        letterSpacing: 1.5,
                        color: AppColors.textSecondary))
                : SelectableText(revealed,
                    style: GoogleFonts.sarabun(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.positive)),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: revealed == null ? 'ขอดูรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
            icon: Icon(
                revealed == null
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
                color: revealed == null ? AppColors.textSecondary : AppColors.positive),
            onPressed: () {
              if (revealed != null) {
                setState(() => _revealedPasswords.remove(key));
              } else {
                _showViewPasswordDialog(user);
              }
            },
          ),
        ],
      ),
    );
  }

  /// ขั้นตอนดูรหัสผ่าน: ขอรหัสยืนยัน → ระบบยิงเข้ากลุ่มไลน์ → กรอกกลับ → เห็นรหัส
  ///
  /// รหัสยืนยันถูกสร้างและตรวจที่ Edge Function เท่านั้น ฝั่งเว็บไม่เคยเห็น
  /// ค่าที่ถูกต้อง จึงเดา/ข้ามด่านจากหน้าเว็บไม่ได้
  /// ขั้นตอนดูรหัสผ่าน: ยืนยันด้วยรหัสผ่านของแอดมินเอง แล้วจึงแสดงรหัสของครู
  ///
  /// เดิมส่งรหัสยืนยัน 6 หลักเข้ากลุ่มไลน์ แต่แพ็กเกจ LINE จำกัดจำนวนข้อความ
  /// ต่อเดือนและต้องแบ่งโควตากับงานหลักคือแจ้งเตือนใบลา จึงเปลี่ยนมาใช้
  /// รหัสผ่านของแอดมินแทน ไม่กินโควตาและไม่ต้องสลับไปเปิดแอปอื่น
  ///
  /// การตรวจรหัสเกิดที่ Edge Function เท่านั้น ฝั่งเว็บไม่ได้ตัดสินใจเอง
  void _showViewPasswordDialog(Map<String, dynamic> user) {
    final idUser = user['id_user'] ?? user['id'];
    final passCtrl = TextEditingController();
    bool verifying = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Future<void> submit() async {
            if (verifying) return; // กันกดรัว
            final ownPassword = passCtrl.text.trim();
            if (ownPassword.isEmpty) {
              setLocal(() => errorText = 'กรุณากรอกรหัสผ่านของคุณครับ');
              return;
            }

            setLocal(() {
              verifying = true;
              errorText = null;
            });

            try {
              final password = await _firebaseService.viewTeacherPassword(
                  idUser, ownPassword);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() => _revealedPasswords[idUser.toString()] =
                    password.isEmpty ? '(ไม่มีข้อมูล)' : password);
              }
            } catch (e) {
              setLocal(() {
                verifying = false;
                errorText = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(children: [
              const Icon(Icons.shield_outlined, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text('ยืนยันตัวตน',
                    style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
              ),
            ]),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ขอดูรหัสผ่านของ ${user['fullName'] ?? '-'}',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, color: AppColors.textSecondary)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: passCtrl,
                    enabled: !verifying,
                    obscureText: true,
                    autofocus: true,
                    onSubmitted: (_) => submit(),
                    style: GoogleFonts.sarabun(fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'รหัสผ่านของคุณ',
                      labelStyle: GoogleFonts.sarabun(fontSize: 13),
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(errorText!,
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: AppColors.negative)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: verifying ? null : () => Navigator.pop(ctx),
                child: Text('ยกเลิก',
                    style: GoogleFonts.sarabun(color: AppColors.textMuted)),
              ),
              ElevatedButton(
                onPressed: verifying ? null : submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: verifying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text('ยืนยัน',
                        style:
                            GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildUserProfilePhoto(Map<String, dynamic> user) {
    return ProfileAvatar(
      imageUrl: user['profileImage'],
      size: 40,
      name: (user['fullName'] ?? user['name'] ?? '').toString(),
    );
  }

  Widget _buildEmergencyAlertBar(int count) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
                color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.notifications_active,
                color: AppColors.negative, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('มีรายการแจ้งลืมรหัสผ่านรอการดำเนินการ',
                    style: GoogleFonts.sarabun(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
                Text('จำนวน $count รายการ กรุณากดรีเซ็ตรหัสผ่านเพื่อจัดการครับ',
                    style: GoogleFonts.sarabun(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 11)),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () {
              // 🎢 เลื่อนไปจุดที่มีแจ้งเตือน (รายชื่อบนสุด) 🥇
              _scrollController.animateTo(0,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColors.negative,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            child: Text('ดูรายการ',
                style: GoogleFonts.sarabun(
                    fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  bool _isClearing = false;

  Widget _buildSyncTab(bool isWide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSyncHeader(),
        const SizedBox(height: 12),
        _buildMigrationSelectionCard(isWide),
        const SizedBox(height: 32),
        _buildClearReceiveNumberCard(),
      ],
    );
  }

  Widget _buildMigrationSelectionCard(bool isWide) {
    final all = MigrationService.allCollections;
    final displayTables = all;
    final effectiveSelected = _migrationSelectionTouched
        ? _selectedMigrationCollections
        : all.toSet();
    final count = effectiveSelected.length;
    final allChecked = count == all.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F172A),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('เปรียบเทียบ Firebase กับ Supabase ก่อนนำเข้า',
                        style: GoogleFonts.sarabun(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text)),
                    const SizedBox(height: 2),
                    Text('เลือก table เดียวหรือหลาย table ด้วย checkbox',
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: AppColors.textMuted)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Text('$count/${all.length} table',
                    style: GoogleFonts.sarabun(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: Checkbox(
                  value: allChecked,
                  activeColor: const Color(0xFF3B5F96),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) => setState(() {
                    _migrationSelectionTouched = true;
                    _selectedMigrationCollections.clear();
                    if (v == true) {
                      _selectedMigrationCollections.addAll(all);
                    }
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Text('เลือกทั้งหมด',
                  style: GoogleFonts.sarabun(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155))),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayTables.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: isWide ? 3 : 1,
              childAspectRatio: isWide ? 9.2 : 10.5,
              crossAxisSpacing: 96,
              mainAxisSpacing: 22,
            ),
            itemBuilder: (_, i) {
              final table = displayTables[i];
              final checked = effectiveSelected.contains(table);
              return InkWell(
                key: ValueKey('migration-card-$table'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() {
                  if (!_migrationSelectionTouched) {
                    _migrationSelectionTouched = true;
                    _selectedMigrationCollections.addAll(all);
                  }
                  if (_selectedMigrationCollections.contains(table)) {
                    _selectedMigrationCollections.remove(table);
                  } else {
                    _selectedMigrationCollections.add(table);
                  }
                }),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: Checkbox(
                        value: checked,
                        activeColor: const Color(0xFF3B5F96),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (v) => setState(() {
                          if (!_migrationSelectionTouched) {
                            _migrationSelectionTouched = true;
                            _selectedMigrationCollections.addAll(all);
                          }
                          if (v == true) {
                            _selectedMigrationCollections.add(table);
                          } else {
                            _selectedMigrationCollections.remove(table);
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      key: ValueKey('migration-order-badge-$table'),
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('${i + 1}',
                          style: GoogleFonts.sarabun(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accent)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(table,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF4B5563))),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: count == 0 || _isClearingImportTables
                      ? null
                      : () =>
                          _clearImportTablesFromSelection(effectiveSelected),
                  icon: _isClearingImportTables
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_sweep_rounded, size: 16),
                  label: Text(
                      _isClearingImportTables ? 'กำลังล้าง...' : 'ล้างข้อมูล',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(34),
                    foregroundColor: AppColors.negative,
                    side: const BorderSide(color: AppColors.negativeSoft),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999)),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: count == 0
                      ? null
                      : () => _showMigrationSelectionSummary(
                          MigrationService.orderedCollectionsForImport(
                              effectiveSelected)),
                  icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                  label: Text('เปรียบเทียบที่เลือก',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(34),
                    foregroundColor: const Color(0xFF3B5F96),
                    side: const BorderSide(color: Color(0xFF9CA3AF)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999)),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: count == 0
                      ? null
                      : () => _openMigrationProgressFromSelection(
                          effectiveSelected),
                  icon: const Icon(Icons.cloud_upload_rounded, size: 16),
                  label: Text('นำเข้าที่เลือก ($count)',
                      style: GoogleFonts.sarabun(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(34),
                    elevation: 0,
                    backgroundColor: AppColors.positive,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999)),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<String> _firebaseFieldsForMigration(String name) {
    const reviewedFields = <String, List<String>>{
      'SpecialWorkingDays': [
        'date',
        'dateValue',
        'title',
        'note',
        'createdAt',
        'updatedAt',
      ],
      'Settings': [
        'appsScriptUrl',
        'driveLeaveFolderId',
        'driveProfileFolderId',
        'secretKey',
        'adminPositions',
        'departments',
        'positions',
        'channelToken',
        'groupId',
        'template',
        'updatedAt',
        'webhookUrl',
        'lastNumber',
        'year',
      ],
      'Roles': ['createdAt', 'updatedAt', 'สิทธิ์การเข้าถึง / Value'],
      'LeaveTypes': ['ประเภทการลา / Value', 'createdAt', 'updatedAt'],
      'Permissions': ['0', '1', '2', '3', '4', '5', '6', '7', '8', 'updatedAt'],
      'MobilePermissions': ['id_role', 'status', 'updatedAt'],
      'Academics': ['createdAt', 'updatedAt', 'วิทยฐานะ / Value'],
      'AdminRoles': ['createdAt', 'updatedAt', 'ตำแหน่งบริหาร / Value'],
      'AppConfig': ['รอตรวจชื่อฟิลด์จาก Firebase'],
      'Departments': ['createdAt', 'updatedAt', 'แผนก_กลุ่มสาระ / Value'],
      'Positions': ['createdAt', 'ตำแหน่ง / Value', 'updatedAt'],
    };
    if (reviewedFields.containsKey(name)) return reviewedFields[name]!;
    const fields = <String, List<String>>{
      'Teachers': [
        'username',
        'password',
        'fullName',
        'email',
        'role',
        'permission',
        'position',
        'department',
        'ตำแหน่งงานบริหาร',
        'วิทยฐานะ',
        'firebase_uid',
        'created_at',
        'updated_at'
      ],
      'Leaves': [
        'uid',
        'requestId',
        'timestamp',
        'status',
        'lastUpdatedAt',
        'fullName',
        'userId',
        'role',
        'position',
        'department',
        'leaveDate',
        'leaveType',
        'reason',
        'startDate',
        'endDate',
        'days',
        'totalDays',
        'year',
        'receiveNumber',
        'receiveDate',
        'receiveTime',
        'medicalCertificate'
      ],
      'UserRoles': [
        'teacherDocId',
        'lastSyncAt',
      ],
      'FiscalRounds': [
        'year',
        'round',
        'startDate',
        'endDate',
        'isActive',
        'createdAt'
      ],
      'SpecialHolidays': [
        'date',
        'dateValue',
        'title',
        'note',
        'source',
        'createdAt',
        'updatedAt'
      ],
      'LoginLogs': [
        'username',
        'fullName',
        'role',
        'timestamp',
        'platform',
        'userAgent'
      ],
    };
    return fields[name] ?? ['รอตรวจจาก Firebase'];
  }

  List<String> _supabaseColumnsForMigration(String name) {
    if (name == 'UserRoles') {
      return const ['id_user', 'lastSyncAt'];
    }
    final importColumns = MigrationService.importColumnsForCollection(name);
    if (importColumns != null) {
      return importColumns.isEmpty
          ? [
              MigrationService.importBlockerForCollection(name) ??
                  'รอยืนยัน schema'
            ]
          : importColumns;
    }
    return const <String>[];
  }

  Future<void> _showMigrationSelectionSummary(List<String> collections) async {
    if (collections.contains('Teachers')) {
      try {
        await MigrationService.refreshTableColumns();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('โหลด schema Teachers ไม่สำเร็จ: $e')),
        );
      }
      if (!mounted) return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('เปรียบเทียบข้อมูลที่เลือก',
            style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
        content: SizedBox(
          width: 780,
          height: 520,
          child: ListView(
            children: collections.map((table) {
              final firebase = _firebaseFieldsForMigration(table);
              final supabase = _supabaseColumnsForMigration(table);
              final blocker = table == 'UserRoles'
                  ? null
                  : MigrationService.importBlockerForCollection(table);
              final rows = <DataRow>[];
              for (var i = 0; i < firebase.length || i < supabase.length; i++) {
                rows.add(DataRow(cells: [
                  DataCell(Text(i < firebase.length ? firebase[i] : '',
                      style: GoogleFonts.sarabun(fontSize: 12))),
                  DataCell(Text(i < supabase.length ? supabase[i] : '',
                      style: GoogleFonts.sarabun(fontSize: 12))),
                ]));
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(table,
                          style: GoogleFonts.sarabun(
                              fontWeight: FontWeight.w600,
                              fontSize: 16,
                              color: primaryColor)),
                      if (blocker != null)
                        Text(blocker,
                            style: GoogleFonts.sarabun(
                                fontSize: 12, color: AppColors.pending)),
                      const SizedBox(height: 4),
                      DataTable(
                        headingRowColor:
                            WidgetStateProperty.all(AppColors.line),
                        columnSpacing: 34,
                        columns: [
                          DataColumn(
                              label: Text('Firebase field',
                                  style: GoogleFonts.sarabun(
                                      fontWeight: FontWeight.w600))),
                          DataColumn(
                              label: Text('Supabase column',
                                  style: GoogleFonts.sarabun(
                                      fontWeight: FontWeight.w600))),
                        ],
                        rows: rows,
                      ),
                    ]),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('ปิด', style: GoogleFonts.sarabun()))
        ],
      ),
    );
  }

  Widget _buildClearReceiveNumberCard() {
    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.cleaning_services_rounded, color: AppColors.negative, size: 24),
            const SizedBox(width: 12),
            Text('ล้างเลขรับใบลาทั้งหมด',
                style: GoogleFonts.sarabun(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: primaryColor)),
          ]),
          const SizedBox(height: 8),
          Text(
              'ลบเลขรับที่/วันที่/เวลา ออกจากใบลาทั้งหมด เพื่อให้ admin อนุมัติใหม่แล้วระบบเติมเลขรับให้อัตโนมัติ',
              style: GoogleFonts.sarabun(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isClearing
                ? null
                : () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('ยืนยันการล้างข้อมูล',
                            style: GoogleFonts.sarabun(
                                fontWeight: FontWeight.w600)),
                        content: Text(
                            'ต้องการล้างเลขรับใบลาทั้งหมดหรือไม่?\nข้อมูลเลขรับ/วันที่/เวลา จะถูกลบออกทั้งหมด',
                            style: GoogleFonts.sarabun()),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('ยกเลิก')),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.negative,
                                foregroundColor: Colors.white),
                            child: const Text('ยืนยันล้างข้อมูล'),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true) return;
                    setState(() => _isClearing = true);
                    try {
                      await _firebaseService.clearAllReceiveNumbers();
                      if (mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(
                          content: Text(' ล้างเลขรับใบลาทั้งหมดเรียบร้อย'),
                          backgroundColor: AppColors.positive,
                          behavior: SnackBarBehavior.floating,
                        ));
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(' เกิดข้อผิดพลาด: $e'),
                          backgroundColor: AppColors.negative,
                          behavior: SnackBarBehavior.floating,
                        ));
                      }
                    } finally {
                      if (mounted) setState(() => _isClearing = false);
                    }
                  },
            icon: _isClearing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.delete_sweep_rounded),
            label:
                Text(_isClearing ? 'กำลังล้างข้อมูล...' : 'ล้างเลขรับทั้งหมด'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.negative,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncHeader() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.cloud_sync_rounded,
              color: AppColors.accent, size: 28),
        ),
        const SizedBox(width: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("นำเข้าข้อมูลบุคลากร",
                style: GoogleFonts.sarabun(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: primaryColor)),
            Text("เชื่อมต่อและดึงข้อมูลจาก Google Sheets อัตโนมัติ",
                style:
                    GoogleFonts.sarabun(fontSize: 13, color: AppColors.textSecondary)),
          ],
        ),
      ],
    );
  }

  Widget _buildSyncInputCard() {
    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFieldLabel('Apps Script URL (Web App)'),
          TextField(
            controller: _syncUrlController,
            decoration: InputDecoration(
              hintText: 'https://script.google.com/macros/s/.../exec',
              hintStyle: const TextStyle(fontSize: 11, color: Colors.black26),
              filled: true,
              fillColor: AppColors.page,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
              prefixIcon:
                  const Icon(Icons.link, size: 18, color: AppColors.textSecondary),
            ),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 24),
          if (_syncStatusMsg != null)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: _syncStatusMsg!.contains('สำเร็จ')
                    ? Colors.green.withValues(alpha: 0.05)
                    : Colors.orange.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: _syncStatusMsg!.contains('สำเร็จ')
                        ? Colors.green.withValues(alpha: 0.1)
                        : Colors.orange.withValues(alpha: 0.1)),
              ),
              child: Row(
                children: [
                  Icon(
                    _syncStatusMsg!.contains('สำเร็จ')
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 16,
                    color: _syncStatusMsg!.contains('สำเร็จ')
                        ? AppColors.positive
                        : AppColors.pending,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(_syncStatusMsg!,
                          style: GoogleFonts.sarabun(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _syncStatusMsg!.contains('สำเร็จ')
                                  ? AppColors.positive
                                  : AppColors.pending))),
                ],
              ),
            ),
          ElevatedButton.icon(
            onPressed: _isFetchingSync ? null : _fetchSyncData,
            icon: _isFetchingSync
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.download_rounded, size: 18),
            label: Text(
                _isFetchingSync ? 'กำลังดึงข้อมูล...' : 'ตรวจสอบข้อมูลตัวอย่าง',
                style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
              backgroundColor: accentColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              elevation: 0,
            ),
          ),
          const SizedBox(height: 12),
          if (_syncPreview.isNotEmpty)
            ElevatedButton.icon(
              onPressed: _isPerformingSync ? null : _performSync,
              icon: _isPerformingSync
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(
                  _isPerformingSync
                      ? 'กำลังบันทึก...'
                      : 'บันทึกข้อมูลลงฐานข้อมูล',
                  style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSyncPreviewCard() {
    return _buildGlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('ตัวอย่างข้อมูลที่จะนำเข้า',
                    style: GoogleFonts.sarabun(
                        fontSize: 16, fontWeight: FontWeight.w600)),
                if (_syncPreview.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.blue.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text('${_syncPreview.length} รายการ',
                        style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.accent,
                            fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_syncPreview.isNotEmpty)
            SizedBox(
              height:
                  500, // กำหนดความสูงที่แน่นอนเพื่อให้ DataTable แสดงผลได้ใน ScrollView ครับ 🥇
              child: Scrollbar(
                controller:
                    _syncHorizontalScrollController, // เชื่อมต่อ Controller แนวนอน
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller:
                      _syncHorizontalScrollController, // เชื่อมต่อ Controller แนวนอนเดียวกัน
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      headingRowColor:
                          WidgetStateProperty.all(AppColors.page),
                      dataRowMaxHeight: 50,
                      dataRowMinHeight: 40,
                      columnSpacing: 24,
                      headingTextStyle: GoogleFonts.sarabun(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary),
                      columns: [
                        const DataColumn(label: Text('#')),
                        // เลือกแสดงเฉพาะหัวตารางจริงๆ ที่ดึงมาครับ ไม่เอาคีย์ระบบมาปนให้งง 🥇
                        ...(_syncPreview[0]['_raw_headers'] as List<String>)
                            .map((k) =>
                                DataColumn(label: Text(k.toUpperCase()))),
                      ],
                      rows: List.generate(_syncPreview.length, (index) {
                        final item = _syncPreview[index];
                        final rawHeaders = item['_raw_headers'] as List<String>;

                        return DataRow(
                          cells: [
                            DataCell(Text((index + 1).toString(),
                                style: const TextStyle(
                                    fontSize: 11, color: AppColors.textMuted))),
                            ...rawHeaders.map((h) {
                              String val = item[h]?.toString() ?? '-';
                              bool isMedicalCert =
                                  h.toLowerCase().contains('ใบรับรอง') ||
                                      h.toLowerCase().contains('แพทย์') ||
                                      h.toLowerCase().contains('medical');
                              bool isLink = val.startsWith('http');

                              Widget cellContent;
                              if (isMedicalCert && isLink) {
                                // 🕵️‍♂️ แปลงลิงก์ Google Drive ให้เป็นภาพตัวอย่างครับ 🥇🏆
                                // (uc?export=view ไม่มี CORS header จึงโหลดไม่ขึ้นบนเว็บ)
                                final imgUrl =
                                    resolveDisplayImageUrl(val) ?? val;

                                cellContent = InkWell(
                                  onTap: () => launchUrl(
                                      Uri.parse(val)), // กดเพื่อดูไฟล์จริงครับ
                                  child: Container(
                                    width: 80,
                                    height: 45,
                                    decoration: BoxDecoration(
                                      color: Colors.grey.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                          color: AppColors.textMuted
                                              .withValues(alpha: 0.2)),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Image.network(
                                      imgUrl,
                                      webHtmlElementStrategy:
                                          WebHtmlElementStrategy.prefer,
                                      fit: BoxFit.cover,
                                      errorBuilder: (ctx, err, stack) => Center(
                                          child: Icon(
                                              Icons.insert_drive_file_outlined,
                                              size: 16,
                                              color: AppColors.accent)),
                                      loadingBuilder: (ctx, child, progress) =>
                                          progress == null
                                              ? child
                                              : const Center(
                                                  child: SizedBox(
                                                      width: 12,
                                                      height: 12,
                                                      child:
                                                          CircularProgressIndicator(
                                                              strokeWidth: 2,
                                                              color: Colors
                                                                  .grey))),
                                    ),
                                  ),
                                );
                              } else {
                                cellContent = Text(val,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.sarabun(fontSize: 11));
                              }

                              return DataCell(Container(
                                constraints: BoxConstraints(
                                    maxWidth: isMedicalCert ? 100 : 200),
                                child: cellContent,
                              ));
                            }),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 500,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.table_rows_rounded,
                        size: 48, color: AppColors.raised),
                    const SizedBox(height: 16),
                    Text('ยังไม่มีข้อมูลตัวอย่าง',
                        style: GoogleFonts.sarabun(
                            color: AppColors.textMuted, fontSize: 13)),
                    Text('กรุณากดตรวจสอบข้อมูลด้านซ้ายครับ',
                        style: GoogleFonts.sarabun(
                            color: AppColors.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _fetchSyncData() async {
    String url = _syncUrlController.text.trim();
    if (url.isEmpty) {
      url =
          'https://docs.google.com/spreadsheets/d/1rei51ixTtvXGhxHkrApum6M_lpfGxDGr-QFMqB0_4c4/edit?gid=1827790500#gid=1827790500';
    }

    // 🕵️‍♂️ แปลงลิงก์ปกติให้เป็นลิงก์ Export CSV อัตโนมัติ (รองรับ GID ด้วยครับ) 🥇🏆
    if (url.contains('/spreadsheets/d/')) {
      final regExpId = RegExp(r'/spreadsheets/d/([a-zA-Z0-9-_]+)');
      final regExpGid = RegExp(r'gid=([0-9]+)');

      final matchId = regExpId.firstMatch(url);
      final matchGid = regExpGid.firstMatch(url);

      if (matchId != null) {
        final id = matchId.group(1);
        final gid = matchGid != null ? matchGid.group(1) : '0';
        url =
            'https://docs.google.com/spreadsheets/d/$id/export?format=csv&gid=$gid';
      }
    }

    setState(() {
      _isFetchingSync = true;
      _syncStatusMsg = 'กำลังดึงข้อมูลจาก Google Sheets...';
      _syncPreview = [];
    });

    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        // 🔥 แกะข้อมูล CSV แบบ Super Robust 🥇🏆
        final csvString = utf8.decode(response.bodyBytes);

        // จัดการเรื่อง Line Break (รองรับทุก OS)
        final List<String> lines = csvString.split(RegExp(r'\r?\n'));
        if (lines.isEmpty || (lines.length == 1 && lines[0].trim().isEmpty)) {
          throw Exception('ไม่พบข้อมูลใดๆ ในไฟล์ครับ');
        }

        // ค้นหาหัวตารางและตัวคั่นข้อมูล (Comma หรือ Semicolon)
        String firstLine = lines[0];
        String delimiter = ',';
        if (!firstLine.contains(',') && firstLine.contains(';')) {
          delimiter = ';';
        }

        // ฟังก์ชันช่วย Map หัวตาราง (อัปเกรดให้รองรับข้อมูลการลาครับ! 🥇🏆)
        String mapKey(String h) {
          String raw = h.toLowerCase().trim();
          if (raw.contains('ชื่อ') &&
              (raw.contains('สกุล') || raw.contains('นาม'))) {
            return 'fullName';
          }
          if (raw.contains('ชื่อ') && raw.length <= 5) return 'fullName';
          if (raw.contains('ประเภท') && raw.contains('ลา')) return 'leaveType';
          if (raw.contains('เริ่ม')) return 'startDate';
          if (raw.contains('สิ้นสุด') || raw.contains('ถึง')) return 'endDate';
          if (raw.contains('เหตุผล')) return 'reason';
          if (raw.contains('สถานะ')) return 'status';
          if (raw.contains('id') || raw.contains('รหัส')) return 'requestId';
          if (raw.contains('ปีงบ')) return 'year';
          if (raw.contains('วัน') || raw.contains('total')) return 'days';
          if (raw.contains('ผู้ยื่น') || raw.contains('ผู้ยืน')) {
            return 'submitter';
          }
          if (raw.contains('ข้อมูล') || raw.contains('ติดต่อ')) {
            return 'contact';
          }
          if (raw.contains('ใบรับรอง') || raw.contains('แพทย์')) {
            return 'medicalCertificate';
          }
          if (raw.contains('ผู้ใช้') || raw.contains('username')) {
            return 'username';
          }
          return '';
        }

        // แยกหัวตารางดิบ (ใช้ RegExp เดียวกันกับแถวครับ เพื่อความชัวร์!)
        final RegExp headerExp =
            RegExp(delimiter + r'(?=(?:(?:[^"]*"){2})*[^"]*$)');
        final List<String> rawHeaders = firstLine
            .split(headerExp)
            .map((e) => e.trim().replaceAll('"', ''))
            .toList();
        final List<String> internalKeys =
            rawHeaders.map((e) => mapKey(e)).toList();
        final previewData = <Map<String, dynamic>>[];

        for (var i = 1; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.isEmpty) continue;

          final RegExp rowExp = RegExp(delimiter +
              r'(?=(?:(?:[^**]*"){2})*[^**]*$)'.replaceAll('**', '"'));
          final List<String> rowItems = line
              .split(rowExp)
              .map((e) => e.trim().replaceAll('"', ''))
              .toList();
          if (rowItems.isEmpty || (rowItems.length == 1 && rowItems[0].isEmpty)) {
            continue;
          }

          // 🛠️ คัดแยกและจัดการปัญหาข้อมูลเลื่อน (Shifting Issue) แบบละเอียดครับ 🥇🏆
          var activeHeaders = List<String>.from(rawHeaders);
          var activeKeys = List<String>.from(internalKeys);

          // ตรวจสอบ Timestamp Shift: ถ้า Row 1 Column 1 เป็น "ชื่อ" แต่ Row นี้ Column 1 เป็น "เวลา"
          // หรือถ้าจำนวน Column ข้อมูลมากกว่าหัวตารางจริงๆ ให้ดัน Timestamp เข้าไปครับ
          bool isTimestamp =
              rowItems[0].contains('/') && rowItems[0].contains(':');
          bool headerStartsWithName =
              rawHeaders.isNotEmpty && rawHeaders[0].contains('ชื่อ');

          if (isTimestamp && headerStartsWithName) {
            activeHeaders.insert(0, 'ประทับเวลา');
            activeKeys.insert(0, 'sync_timestamp');
          }

          final Map<String, dynamic> itemMap = {
            '_raw_headers': activeHeaders,
          };

          for (var j = 0; j < rowItems.length; j++) {
            if (j < activeHeaders.length) {
              String val = rowItems[j];
              itemMap[activeHeaders[j]] = val;

              if (j < activeKeys.length) {
                String mappedKey = activeKeys[j];
                if (mappedKey.isNotEmpty) {
                  itemMap[mappedKey] = val;
                }
              }
            }
          }

          // ✨ ระบบเจนรหัส ID อัตโนมัติถ้าไม่มีมาให้ครับ 🥇🏆
          if (itemMap['requestId'] == null ||
              itemMap['requestId'].toString().trim().isEmpty) {
            final now = DateTime.now().millisecondsSinceEpoch;
            itemMap['requestId'] =
                'LV-${now.toString().substring(now.toString().length - 6)}$i';
          }

          if (itemMap.keys.length > 1) {
            previewData.add(itemMap);
          }
        }

        setState(() {
          _syncPreview = previewData;
          _isFetchingSync = false;
          _syncStatusMsg = previewData.isNotEmpty
              ? 'ดึงข้อมูลสำเร็จ พบ ${previewData.length} รายการจาก Sheets'
              : 'ดึงข้อมูลสำเร็จ แต่ตัวแปรในชีตไม่ตรงกับระบบครับ';
        });
      } else {
        throw Exception('ดึงข้อมูลล้มเหลว (Error: ${response.statusCode})');
      }
    } catch (e) {
      setState(() {
        _isFetchingSync = false;
        _syncStatusMsg =
            'เกิดข้อผิดพลาด: $e\n(ตรวจสอบว่าคุณครูเปิดการแชร์ลิงก์เป็นสาธารณะหรือยังครับ)';
      });
    }
  }

  Future<void> _performSync() async {
    if (_syncPreview.isEmpty) return;

    setState(() {
      _isPerformingSync = true;
      _syncStatusMsg = 'กำลังบันทึกข้อมูลลงฐานข้อมูล...';
    });

    int updated = 0;

    try {
      for (var item in _syncPreview) {
        final requestId = item['requestId']?.toString() ?? '';
        final fullName = item['fullName']?.toString() ?? '';

        if (requestId.isEmpty && fullName.isEmpty) continue;

        // 🛠️ ระบบคำนวณจำนวนวันอัตโนมัติ (Date Calculation) ครับ 🥇🏆
        String startDateStr = item['startDate']?.toString() ?? '';
        String endDateStr = item['endDate']?.toString() ?? '';
        String totalDays = item['days']?.toString() ?? '';

        if (totalDays.isEmpty || totalDays == '0') {
          try {
            // พยายามคำนวณจากวันที่ครับ (รองรับ d/m/yyyy)
            final startParts = startDateStr.split('/');
            final endParts = endDateStr.split('/');
            if (startParts.length == 3 && endParts.length == 3) {
              final start = DateTime(int.parse(startParts[2]),
                  int.parse(startParts[1]), int.parse(startParts[0]));
              final end = DateTime(int.parse(endParts[2]),
                  int.parse(endParts[1]), int.parse(endParts[0]));
              final diff = end.difference(start).inDays + 1;
              if (diff > 0) totalDays = diff.toString();
            }
          } catch (e) {
            totalDays = '1';
          }
        }

        final data = {
          'fullName': fullName,
          'leaveType': item['leaveType']?.toString() ?? 'ลาป่วย',
          'startDate': startDateStr,
          'endDate': endDateStr,
          'reason': item['reason']?.toString() ?? '',
          'status': item['status']?.toString() ?? 'ส่งใบลาแล้ว',
          'requestId': requestId,
          'year': item['year']?.toString() ?? '',
          'days': totalDays,
          'totalDays': totalDays,
          'medicalCertificate': item['medicalCertificate']?.toString() ??
              '', // เพิ่มช่องลิ้งค์ใบรับรองแพทย์ครับ
          'updatedAt': FieldValue.serverTimestamp(),
          'timestamp': FieldValue.serverTimestamp(),
        };

        // 🚀 บันทึกข้อมูลลง Supabase เท่านั้น — ห้ามเขียน Firebase
        await _firebaseService.updateLeaveRequest(requestId, data);
        updated++;
      }

      setState(() {
        _isPerformingSync = false;
        _syncStatusMsg =
            'ซิงค์ข้อมูลลงใบบันทึกการลา (Leaves) สำเร็จ (ประมวลผล: $updated รายการ)';
        _syncPreview = [];
      });
    } catch (e) {
      setState(() {
        _isPerformingSync = false;
        _syncStatusMsg = 'เกิดข้อผิดพลาดระหว่างซิงค์ข้อมูล Leaves: $e';
      });
    }
  }

  Widget _buildGlassCard({required Widget child, EdgeInsets? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white),
        boxShadow: [
          BoxShadow(
              color: Colors.blueGrey.withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, 10))
        ],
      ),
      child: child,
    );
  }

  /// คนที่ดำรงตำแหน่ง [role] อยู่ก่อนวันที่ตำแหน่งใหม่มีผล (ไม่นับคนที่กำลังแก้)
  Map<String, dynamic>? _currentHolderOf(String role) {
    final others = _latestUsers.where(
        (u) => '${u['id_user'] ?? ''}' != '${_editingIdUser ?? ''}');
    return AdminPosition.holderOn(others, role,
        _adminPosEffective.subtract(const Duration(days: 1)));
  }

  /// วันที่มีผล + แทนคนเดิม — แสดงเมื่อเปลี่ยนตำแหน่งในฟอร์ม
  Widget _buildAdminPositionChange() {
    final newRole = _adminPosController.text;
    final ending = AdminPosition.isNone(newRole);
    final holder = ending ? null : _currentHolderOf(newRole);
    final holderName = (holder?['fullName'] ?? '').toString();
    final when = FirebaseService.formatThaiDate(_adminPosEffective);

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.pendingSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.pendingSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ending ? 'พ้นตำแหน่งบริหารตั้งแต่วันที่' : 'ตำแหน่งใหม่มีผลตั้งแต่วันที่',
              style: GoogleFonts.sarabun(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.pending)),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: const Icon(Icons.event, size: 18),
            label: Text(when),
            onPressed: () => showDialog(
              context: _formDialogContext ?? context,
              builder: (_) => Center(
                child: ThaiBuddhistCalendarWidget(
                  initialDate: _adminPosEffective,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(DateTime.now().year + 2),
                  onDateSelected: (d) =>
                      _updateUserForm(() => _adminPosEffective = d),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
              'ก่อนวันนี้ใบลายังขึ้นผู้ลงนามตามตำแหน่งเดิม · ใบลาเก่าที่ส่งไปแล้วไม่เปลี่ยน',
              style: GoogleFonts.sarabun(fontSize: 12, color: AppColors.textSecondary)),
          if (!ending && holderName.isNotEmpty) ...[
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: _adminPosReplace,
              onChanged: (v) =>
                  _updateUserForm(() => _adminPosReplace = v ?? true),
              title: Text('แทน $holderName (พ้นตำแหน่งนี้ตั้งแต่ $when)',
                  style: GoogleFonts.sarabun(fontSize: 13)),
              subtitle: Text(
                  'ไม่ติ๊ก = ตำแหน่งนี้มีได้หลายคน ทั้งสองคนดำรงตำแหน่งพร้อมกัน',
                  style: GoogleFonts.sarabun(
                      fontSize: 12, color: AppColors.textSecondary)),
            ),
          ],
        ],
      ),
    );
  }

  /// ประวัติตำแหน่งบริหารของคนที่กำลังแก้ — ลบรายการที่บันทึกผิดได้
  Widget _buildAdminPositionHistory() {
    String range(AdminPositionPeriod p) {
      final from = p.start == null
          ? 'ก่อนเริ่มบันทึก'
          : FirebaseService.formatThaiDate(p.start!);
      final to = p.end == null
          ? 'ปัจจุบัน'
          : FirebaseService.formatThaiDate(
              p.end!.subtract(const Duration(days: 1)));
      return '$from – $to';
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.textMuted),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ประวัติตำแหน่งบริหาร',
              style: GoogleFonts.sarabun(
                  fontSize: 13, fontWeight: FontWeight.w600)),
          for (final p in _editingAdminHistory.reversed)
            Row(children: [
              Expanded(
                child: Text('${p.role} · ${range(p)}',
                    style: GoogleFonts.sarabun(fontSize: 12)),
              ),
              if (p.id != null)
                IconButton(
                  tooltip: 'ลบรายการที่บันทึกผิด',
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: AppColors.negative),
                  onPressed: () => _deleteAdminPositionPeriod(p),
                ),
            ]),
        ],
      ),
    );
  }

  Future<void> _deleteAdminPositionPeriod(AdminPositionPeriod p) async {
    final ok = await showDialog<bool>(
      context: _formDialogContext ?? context,
      builder: (ctx) => AlertDialog(
        title: Text('ลบประวัติตำแหน่ง', style: GoogleFonts.sarabun()),
        content: Text(
            'ลบ "${p.role}" รายการนี้?\n'
            'ถ้ารายการนี้ไปแทนคนเดิม คนเดิมจะกลับมาดำรงตำแหน่งต่อจากวันนั้น',
            style: GoogleFonts.sarabun()),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ลบ')),
        ],
      ),
    );
    if (ok != true || p.id == null) return;
    try {
      await _firebaseService.deleteAdminPosition(p.id!);
      // อ่านใหม่จากฐานข้อมูล — การลบอาจต่อช่วงของรายการอื่นกลับ
      final fresh = await _firebaseService.getUsersFromSupabase();
      final me = fresh.firstWhere(
          (u) => '${u['id_user'] ?? ''}' == '${_editingIdUser ?? ''}',
          orElse: () => const {});
      _updateUserForm(() {
        _editingAdminHistory = AdminPosition.historyOf(me);
        _adminPosController.text =
            (me['ตำแหน่งงานบริหาร'] ?? _adminPosController.text).toString();
        _originalAdminPos = _adminPosController.text;
      });
      _refreshUsers();
    } catch (e) {
      _updateUserForm(() => _userFormError = 'ลบประวัติไม่สำเร็จ: $e');
    }
  }

  // 🔥 ฟังก์ชันสำหรับสร้างหัวตารางให้ตรงแนวครับ
  /// "เกษียณ 1 ต.ค. 2569" — สถานะ + วันที่พ้นสภาพมีผล (ถ้ามี)
  /// ยังไม่ถึงวันที่ = "ย้าย มีผล 26 ต.ค. 2569" ให้รู้ว่าตอนนี้ยังทำงานอยู่
  String _employmentStatusText(Map<String, dynamic> user) {
    final label = StaffStatus.label(StaffStatus.statusOf(user));
    final left = StaffStatus.leftDateOf(user);
    if (left == null) return label;
    final when = FirebaseService.formatThaiDate(left);
    return _leaveScheduled(user) ? '$label มีผล $when' : '$label $when';
  }

  /// ตั้งพ้นสภาพไว้ล่วงหน้า วันนี้ยังปฏิบัติงานอยู่
  ///
  /// ต้องแสดงให้แอดมินเห็น — คนกลุ่มนี้ยังอยู่ในรายชื่อปกติ ถ้าไม่มีป้าย
  /// แอดมินจะนึกว่าบันทึกสถานะไม่ติด แล้วกดตั้งซ้ำ
  bool _leaveScheduled(Map<String, dynamic> user) =>
      StaffStatus.statusOf(user) != StaffStatus.active &&
      StaffStatus.isActive(user);

  /// ตั้งสถานะบุคลากร: ปฏิบัติงาน / ลาออก / เกษียณ / ย้าย + วันที่พ้นสภาพ
  ///
  /// ไม่ลบรายชื่อ ใบลาเก่ายังอยู่ครบ คนพ้นสภาพเข้าระบบไม่ได้และไม่ขึ้นใน
  /// รายชื่อที่ใช้ทำงาน (ดู supabase/staff_status.sql, StaffStatus)
  Future<void> _editEmploymentStatus(Map<String, dynamic> user) async {
    final client = _firebaseService.supabaseClient;
    final idUser = int.tryParse('${user['id_user']}');
    if (client == null || idUser == null) return;

    var status = StaffStatus.statusOf(user);
    var leftDate = StaffStatus.leftDateOf(user) ?? DateTime.now();
    final name = (user['fullName'] ?? '').toString();
    final prefs = await SharedPreferences.getInstance();
    final isSelf = name.isNotEmpty && name == prefs.getString('currentUser');
    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final leaving = status != StaffStatus.active;
          // วันที่มีผลยังไม่ถึง = วันนี้ยังปฏิบัติงานอยู่ (กฎเดียวกับ StaffStatus.isActive)
          final effectiveLater = leaving &&
              StaffStatus.isActive({
                'employment_status': status,
                'left_date': FirebaseService.toIsoDate(leftDate),
              });
          return AlertDialog(
            title: Text('สถานะบุคลากร: $name',
                style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    decoration: const InputDecoration(labelText: 'สถานะ'),
                    items: [
                      for (final s in StaffStatus.all)
                        DropdownMenuItem(
                            value: s, child: Text(StaffStatus.label(s))),
                    ],
                    onChanged: (v) => setDialog(() => status = v ?? status),
                  ),
                  if (leaving) ...[
                    const SizedBox(height: 16),
                    Text('พ้นสภาพตั้งแต่วันที่ (วันแรกที่ไม่ได้ปฏิบัติงาน เช่น เกษียณ 1 ต.ค.)',
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: AppColors.textSecondary)),
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(FirebaseService.formatThaiDate(leftDate)),
                      onPressed: () => showDialog(
                        context: ctx,
                        builder: (_) => Center(
                          child: ThaiBuddhistCalendarWidget(
                            initialDate: leftDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(DateTime.now().year + 2),
                            onDateSelected: (d) =>
                                setDialog(() => leftDate = d),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                        effectiveLater
                            ? 'ก่อนวันที่ ${FirebaseService.formatThaiDate(leftDate)} '
                                'ยังเข้าระบบและอยู่ในรายชื่อได้ตามปกติ '
                                'ตั้งแต่วันนั้นจึงเข้าระบบไม่ได้และไม่ขึ้นในรายชื่อ'
                            : 'เข้าระบบไม่ได้ และไม่ขึ้นในรายชื่อที่ใช้ทำงาน',
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: AppColors.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                        'ใบลาเก่ายังอยู่ครบ รายงานนับเฉพาะปีงบประมาณที่ยังปฏิบัติงาน',
                        style: GoogleFonts.sarabun(
                            fontSize: 12, color: AppColors.textSecondary)),
                    if (isSelf)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            effectiveLater
                                ? ' นี่คือบัญชีของคุณเอง — ตั้งแต่วันที่ '
                                    '${FirebaseService.formatThaiDate(leftDate)} '
                                    'จะเข้าระบบไม่ได้'
                                : ' นี่คือบัญชีของคุณเอง — บันทึกแล้วจะเข้าระบบไม่ได้ทันที',
                            style: GoogleFonts.sarabun(
                                fontSize: 12, color: AppColors.negative)),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('ยกเลิก')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('บันทึก')),
            ],
          );
        },
      ),
    );
    if (ok != true) return;

    final active = status == StaffStatus.active;
    final leftIso = active ? null : FirebaseService.toIsoDate(leftDate);
    final later = !active &&
        StaffStatus.isActive({'employment_status': status, 'left_date': leftIso});
    try {
      await client.from('Teachers').update({
        'employment_status': status,
        'left_date': leftIso,
      }).eq('id_user', idUser);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(active
              ? 'คืนสถานะปฏิบัติงานให้ $name แล้ว'
              : later
                  ? '$name จะเป็น ${StaffStatus.label(status)} '
                      'ตั้งแต่วันที่ ${FirebaseService.formatThaiDate(leftDate)}'
                  : 'ตั้ง $name เป็น ${StaffStatus.label(status)} แล้ว')));
      _refreshUsers();
    } catch (e) {
      if (!mounted) return;
      final missing = e.toString().contains('employment_status');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: AppColors.negative,
          content: Text(missing
              ? 'ยังตั้งสถานะไม่ได้ — ต้องรัน supabase/staff_status.sql ก่อน'
              : 'บันทึกสถานะไม่สำเร็จ: $e')));
    }
  }

  void _enablePasswordReset(Map<String, dynamic> user) async {
    final DateTime expiry = DateTime.now().add(const Duration(hours: 24));
    final String resetCode = FirebaseService.generateResetCode();

    try {
      // 🔐 ตั้งรหัสใหม่ใน Supabase Auth ผ่าน Edge Function
      // (เว็บตั้งรหัสให้คนอื่นเองไม่ได้ ต้องใช้สิทธิ์ระดับแอดมินฝั่งเซิร์ฟเวอร์)
      await _firebaseService.adminResetPassword(
          user['id_user'] ?? user['id'], resetCode);

      // อัปเดตคอลัมน์เดิมไว้ด้วย ให้ทางถอยในหน้าล็อกอินและหน้าจออื่นยังตรงกัน
      await _firebaseService.updateTeacherById(user['id'], {
        'password': resetCode,
        'tempResetCode': resetCode,
        'forgotPasswordStatus': 'reset_by_admin',
        'resetAllowedUntil': expiry.toIso8601String(),
      });
      _refreshUsers();

      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(children: [
              const Icon(Icons.check_circle, color: AppColors.positive),
              const SizedBox(width: 8),
              Text('รีเซ็ตสำเร็จ',
                  style: GoogleFonts.sarabun(fontWeight: FontWeight.w600)),
            ]),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('รหัสชั่วคราวสำหรับ ${user['fullName']}:',
                    style: GoogleFonts.sarabun(color: AppColors.textSecondary)),
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
                  decoration: BoxDecoration(
                    color: AppColors.raised,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SelectableText(resetCode,
                      style: GoogleFonts.sarabun(
                          fontSize: 32,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 4,
                          color: AppColors.accent)),
                ),
                const SizedBox(height: 12),
                Text(
                    'ใช้ได้ถึง ${expiry.day}/${expiry.month}/${expiry.year + 543} ${expiry.hour}:${expiry.minute.toString().padLeft(2, '0')} น.',
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: AppColors.pending)),
                const SizedBox(height: 4),
                Text('กรุณาแจ้งรหัสนี้ให้ครูเจ้าของบัญชีครับ',
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('ตกลง',
                    style: GoogleFonts.sarabun(
                        fontWeight: FontWeight.w600, color: AppColors.positive)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('เกิดข้อผิดพลาด: $e'), backgroundColor: AppColors.negative),
      );
    }
  }

  Widget _buildFieldLabel(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(t,
          style: GoogleFonts.sarabun(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary)));

  Widget _buildTextField(TextEditingController ctrl, String hint,
          {bool obscure = false,
          IconData? icon,
          TextInputType? keyboardType}) =>
      TextField(
          controller: ctrl,
          obscureText: obscure,
          keyboardType: keyboardType,
          decoration: InputDecoration(
              hintText: hint,
              prefixIcon: icon != null
                  ? Icon(icon, size: 18, color: AppColors.textSecondary)
                  : null,
              hintStyle: const TextStyle(fontSize: 12, color: Colors.black26),
              filled: true,
              fillColor: AppColors.page,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.raised)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.raised))),
          style: const TextStyle(fontSize: 13));

  Widget _buildDropdownField({
    required List<String> items,
    required String? val,
    required Function(String?) onC,
    IconData? icon,
    Color? color,
    Color? iconColor,
    String? hint,
  }) =>
      Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
              color: color ?? AppColors.page,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: color != null
                      ? color.withValues(alpha: 0.5)
                      : AppColors.raised)),
          child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
            value: (items.isNotEmpty && val != null && items.contains(val))
                ? val
                : (items.isNotEmpty ? items.first : null),
            isExpanded: true,
            hint: hint != null
                ? Text(hint,
                    style: const TextStyle(fontSize: 12, color: Colors.black26))
                : null,
            icon: const Icon(Icons.keyboard_arrow_down_rounded,
                size: 18, color: Colors.black26),
            items: items
                .map((e) => DropdownMenuItem(
                    value: e,
                    child: Row(
                      children: [
                        if (icon != null) ...[
                          Icon(icon,
                              size: 18, color: iconColor ?? AppColors.textSecondary),
                          const SizedBox(width: 8),
                        ],
                        Text(e, style: const TextStyle(fontSize: 12)),
                      ],
                    )))
                .toList(),
            onChanged: onC,
          )));

  // Tabs 5-7 moved to calendar_settings_tab.dart
}
