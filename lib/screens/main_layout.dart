import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../forms/form_template.dart';
import '../services/firebase_service.dart';
import '../services/form_template_service.dart';
import '../services/push_service.dart';
import '../utils/school_info.dart';
import '../utils/web_platform.dart' as platform;
import 'dashboard_screen.dart';
import 'leave_form_screen.dart';
import 'leave_history_screen.dart';
import 'user_management_screen.dart';
import 'personnel_screen.dart';
import 'report_overview_screen.dart';
import 'login_screen.dart';
import 'mobile/mobile_profile_screen.dart';
import 'login_logs_screen.dart'; // นำเข้าหน้าประวัติการเข้าใช้งาน
import 'calendar_screen.dart'; // นำเข้าหน้าปฏิทินกิจกรรม
import 'official_trip_screen.dart';
import 'attendance_screen.dart';
import 'school_web_tab_screen.dart';
import '../services/attendance_service.dart';
import '../utils/profile_image.dart';
import '../widgets/notification_bell.dart';
import '../widgets/school_logo.dart';
import '../theme/app_tokens.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _selectedIndex = 0;
  String _currentUser = 'ผู้ดูแลระบบ';
  String _userRole = 'ครู';
  List<int>? _allowedMenus;
  int _pendingResetCount = 0;
  Map<String, dynamic>? _editData;
  // ไปราชการที่กำลังแก้ในแท็บบันทึกไปราชการ (null = บันทึกใหม่)
  Map<String, dynamic>? _editTrip;
  Map<String, dynamic>? _permissionData;
  // เมนูลงเวลาแสดงเมื่อโรงเรียนเปิดใช้ระบบที่ web แล้วเท่านั้น
  bool _attendanceEnabled = false;
  bool _schoolWebEnabled = true;
  bool? _userSchoolWebTabOverride;
  final _firebaseService = FirebaseService();
  late final List<Widget> _cachedScreens = _buildScreens();

  // 🔍 ระดับการซูมของเนื้อหา (body) — ไม่กระทบแถบเมนูด้านซ้าย
  static const double _minZoom = 0.6;
  static const double _maxZoom = 1.6;
  static const double _zoomStep = 0.1;
  double _bodyZoom = 1.0;

  // ข้อมูลผู้ใช้ที่ล็อกอิน สำหรับการ์ดโปรไฟล์ท้ายแถบเมนู
  String _userFullName = '';
  String _userAcademicStanding = '';
  String _userProfileImage = '';
  // ตัวระบุตัวตนจาก cache ใช้หาแถวใน Teachers ตอนรีเฟรชข้อมูลจากคลาวด์
  dynamic _cachedIdUser;
  String _cachedUsername = '';

  void _changeZoom(double delta) {
    final next = (_bodyZoom + delta).clamp(_minZoom, _maxZoom);
    if (next != _bodyZoom) setState(() => _bodyZoom = next);
  }

  void _resetZoom() {
    if (_bodyZoom != 1.0) setState(() => _bodyZoom = 1.0);
  }

  /// ห่อเนื้อหาให้ย่อ/ขยายได้ โดยยังจัด layout ตามพื้นที่จริง
  /// (ให้ความรู้สึกเหมือนซูมของเบราว์เซอร์ ไม่ใช่แค่ขยายภาพจนล้นขอบ)
  ///
  /// สำคัญ: หลายหน้าจัด layout จาก MediaQuery.size ไม่ใช่ constraints
  /// (เช่น ความกว้างตารางในหน้าประวัติการลา) ถ้าไม่ขยาย MediaQuery ให้ด้วย
  /// เนื้อหาจะถูกย่อลงแต่ไม่ขยายกลับมาเต็มกรอบ เหลือพื้นที่ว่างด้านข้าง
  Widget _buildZoomableBody(Widget child) {
    if (_bodyZoom == 1.0) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final mq = MediaQuery.of(context);
        final logicalWidth = constraints.maxWidth / _bodyZoom;
        final logicalHeight = constraints.maxHeight / _bodyZoom;

        // ใช้ FittedBox แทน Transform + OverflowBox:
        // Transform ส่ง constraints เดิมต่อให้ลูก ต้องปลดด้วย OverflowBox ก่อน
        // แต่ OverflowBox มีขนาดเท่าพื้นที่จริง ทำให้การกดใกล้ขอบขวา/ล่าง
        // ถูกตีว่าอยู่นอกกรอบจนกดไม่ติด (เช่น ปุ่มสามจุดท้ายแถว)
        // FittedBox ให้ลูกกำหนดขนาดเองแล้วย่อทั้งก้อน พร้อมแปลงพิกัดสัมผัส
        // ให้ตรงกับที่เห็นบนจอ ทุกจุดจึงกดได้ตามปกติ
        return FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: logicalWidth,
            height: logicalHeight,
            child: MediaQuery(
              data: mq.copyWith(
                size: Size(
                    mq.size.width / _bodyZoom, mq.size.height / _bodyZoom),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Future<void> _clearSessionPrefs(SharedPreferences prefs) async {
    await prefs.remove('isLoggedIn');
    await prefs.remove('loginAt');
    await prefs.remove('currentUser');
    await prefs.remove('userRole');
    await prefs.remove('userFullDataJson');
    platform.clearBrowserSsoStorage();
  }

  @override
  void initState() {
    super.initState();
    // ถามเปิดแจ้งเตือนครั้งเดียวต่อเครื่อง หลังรู้สิทธิ์แล้ว
    _loadUser().then((_) {
      if (mounted) PushService.instance.offerOnce(context, isAdmin: _isAdminUser);
    });
    _loadPendingResets();
    // แจ้งลืมรหัสใหม่ / อนุมัติแล้ว → badge อัปเดตเองไม่ต้องรีเฟรช
    _stopResetLive =
        _firebaseService.onPasswordResetRequestsChanged(_loadPendingResets);
    _loadAttendanceEnabled();
    // โหลดแม่แบบใบลาไว้ก่อน กดพิมพ์ครั้งแรกจะได้ไม่ต้องรอ
    FormTemplateService.instance.resolve(FormType.leave);
  }

  Future<void> _loadAttendanceEnabled() async {
    final enabled = await AttendanceService().isEnabled();
    if (mounted && enabled != _attendanceEnabled) {
      setState(() => _attendanceEnabled = enabled);
    }
  }

  VoidCallback? _stopResetLive;

  @override
  void dispose() {
    _stopResetLive?.call();
    super.dispose();
  }

  Future<void> _loadPendingResets() async {
    final count = await _firebaseService.getPendingResetCountFromSupabase();
    if (mounted) setState(() => _pendingResetCount = count);
  }

  Future<void> _loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    String cUser = prefs.getString('currentUser') ?? 'ผู้ดูแลระบบ';
    String role = prefs.getString('userRole') ?? '';

    if (role.isEmpty) role = 'ครู';

    // ข้อมูลเต็มของผู้ใช้ถูกเก็บไว้ตอนเข้าสู่ระบบ และอัปเดตทุกครั้งที่แก้โปรไฟล์
    String fullName = '';
    String standing = '';
    String photo = '';
    final cachedJson = prefs.getString('userFullDataJson');
    if (cachedJson != null && cachedJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(cachedJson) as Map<String, dynamic>;
        _cachedIdUser = decoded['id_user'];
        _cachedUsername = (decoded['username'] ?? '').toString().trim();
        fullName =
            (decoded['fullName'] ?? decoded['name'] ?? '').toString().trim();
        standing = (decoded['academicStanding'] ??
                decoded['วิทยฐานะ'] ??
                '')
            .toString()
            .trim();
        photo = (decoded['profileImage'] ?? '').toString().trim();
      } catch (e) {
        debugPrint('⚠️  อ่านข้อมูลผู้ใช้จากเครื่องไม่สำเร็จ: $e');
      }
    }

    setState(() {
      _currentUser = cUser;
      _userRole = role;
      _userFullName = fullName;
      _userAcademicStanding = standing;
      _userProfileImage = photo;
    });

    _loadPermissions();
    _refreshUserFromCloud(cUser);
  }

  /// ข้อมูลใน SharedPreferences เป็นสแนปช็อตตอนล็อกอิน ถ้าผู้ใช้เพิ่งอัปโหลด
  /// รูปโปรไฟล์ (หรือแอดมินเพิ่งตั้งให้) รูปจะยังไม่ขึ้นจนกว่าจะล็อกอินใหม่
  /// จึงดึงข้อมูลล่าสุดจาก Supabase มาทับเบื้องหลังครับ 🥇🏆
  Future<void> _refreshUserFromCloud(String fullName) async {
    try {
      final serverData = await _firebaseService.findTeacher(
        idUser: _cachedIdUser,
        username: _cachedUsername,
        fullName: fullName.isNotEmpty ? fullName : _userFullName,
      );
      if (serverData == null || !mounted) return;

      final photo = (serverData['profileImage'] ?? '').toString().trim();
      if (photo != _userProfileImage) {
        setState(() => _userProfileImage = photo);
      }

      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString('userFullDataJson');
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map) {
          final merged = Map<String, dynamic>.from(decoded)
            ..['profileImage'] = photo;
          await prefs.setString('userFullDataJson', jsonEncode(merged));
        }
      }
    } catch (e) {
      debugPrint('⚠️  รีเฟรชรูปโปรไฟล์จากคลาวด์ไม่สำเร็จ: $e');
    }
  }

  bool get _isAdminUser =>
      _userRole.contains('ผู้ดูแลระบบ') || _currentUser == 'ผู้ดูแลระบบ';

  /// ชื่อที่แสดงในการ์ดโปรไฟล์ — ใช้ชื่อ-นามสกุลจริงถ้ามี
  String get _displayName =>
      _userFullName.isNotEmpty ? _userFullName : _currentUser;

  /// บรรทัดใต้ชื่อ: "ครู ชำนาญการพิเศษ" (ถ้าไม่มีวิทยฐานะก็แสดงแค่บทบาท)
  String get _displaySubtitle {
    final role = _currentUser == 'ผู้ดูแลระบบ' ? 'ผู้ดูแลระบบ' : _userRole;
    if (_userAcademicStanding.isEmpty ||
        _userAcademicStanding.contains('ไม่มี') ||
        _userAcademicStanding.contains('เลือก')) {
      return role;
    }
    return '$role $_userAcademicStanding';
  }

  Future<void> _loadPermissions() async {
    // โหลดสิทธิ์การเข้าถึงเมนูและสถานะการเปิดเว็บโรงเรียนของโรงเรียนนี้
    final results = await Future.wait([
      _firebaseService.getPermissionDocFromSupabase('Permissions', _userRole),
      _firebaseService.isSchoolWebEnabledForSchool(),
      _firebaseService.getUserSchoolWebTabOverride(_cachedIdUser),
    ]);
    if (mounted) {
      setState(() {
        _permissionData = results[0] as Map<String, dynamic>?;
        _schoolWebEnabled = results[1] as bool;
        _userSchoolWebTabOverride = results[2] as bool?;
      });
    }
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearSessionPrefs(prefs);

    // ต้องออกจาก Supabase Auth ด้วย ไม่ใช่ล้างแค่ข้อมูลในเครื่อง
    // ไม่งั้น session ยังอยู่ และคนที่มาใช้เครื่องต่อยังอ่านฐานข้อมูลได้
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('⚠️  ออกจากระบบ Supabase ไม่สำเร็จ: $e');
    }
    SchoolInfo.reset();
    FormTemplateService.instance.clearCache();
    if (mounted) {
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (ctx) => const LoginScreen()));
    }
  }

  List<Widget> _buildScreens() {
    return [
      DashboardScreen(
        onNavigate: (index) {
          if (mounted) {
            setState(() {
              _selectedIndex = index;
            });
          }
        },
      ),
      const ReportOverviewScreen(),
      const SizedBox.shrink(), // placeholder — LeaveFormScreen สร้างแยกเพราะมี editData
      LeaveHistoryScreen(
        onEdit: (data) {
          setState(() {
            _editData = data;
            _selectedIndex = 2;
          });
        },
      ),
      const UserManagementScreen(),
      const PersonnelScreen(),
      SchoolWebTabScreen(onPermissionsChanged: _loadPermissions),
      const LoginLogsScreen(),
      const CalendarScreen(),
      OfficialTripScreen(
        onCreate: () => setState(() {
          _editTrip = null;
          _selectedIndex = _tripFormIndex;
        }),
        onEdit: (trip) => setState(() {
          _editTrip = trip;
          _selectedIndex = _tripFormIndex;
        }),
      ),
      const AttendanceScreen(),
      const SizedBox.shrink(), // placeholder — OfficialTripFormScreen สร้างแยกเพราะมี editTrip
    ];
  }

  /// แท็บบันทึกไปราชการ — ไม่มีสิทธิ์แยก ใช้สิทธิ์เมนู 9 (ไปราชการ / ประชุม)
  static const int _tripFormIndex = 11;

  Widget _getScreen(int index) {
    if (index == _tripFormIndex) {
      return OfficialTripFormScreen(
        key: ValueKey('trip_${_editTrip?['id_trip'] ?? 'new'}'),
        trip: _editTrip,
        onComplete: () => setState(() {
          _editTrip = null;
          _selectedIndex = 9;
        }),
      );
    }
    if (index == 2) {
      return LeaveFormScreen(
        key: ValueKey('edit_${_editData?['requestId'] ?? 'new'}'),
        initialData: _editData,
        onComplete: () {
          setState(() {
            _editData = null;
            _selectedIndex = 3;
          });
        },
      );
    }
    return _cachedScreens[index];
  }

  @override
  Widget build(BuildContext context) {
    bool isMobile = MediaQuery.of(context).size.width < 1100;

    return Scaffold(
      backgroundColor: AppColors.raised,
      appBar: isMobile
          ? AppBar(
              backgroundColor: Colors.white,
              elevation: 0.5,
              iconTheme: const IconThemeData(color: AppColors.text),
              centerTitle: true,
              title: Text('ระบบวันลา',
                  style: GoogleFonts.sarabun(
                      color: AppColors.text,
                      fontWeight: FontWeight.w600,
                      fontSize: 18)),
              actions: [
                IconButton(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded,
                      size: 20, color: AppColors.textSecondary),
                ),
              ],
            )
          : null,
      body: Builder(
          builder: (context) {
            int effectiveIndex = _selectedIndex;
            if (effectiveIndex >= _cachedScreens.length) effectiveIndex = 0;

            if (_permissionData == null) {
              final defaultAllowed = (_userRole.contains('ผู้ดูแลระบบ') ||
                      _currentUser == 'ผู้ดูแลระบบ')
                  ? [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
                  // โหลดสิทธิ์ไม่ได้: สรุปผลเฉพาะผู้บริหาร
                  : [if (_userRole.contains('ผู้บริหาร')) 0, 2, 3, 6, 9, 10];
              // ไม่มีสิทธิ์เห็นสรุปผล → เปิดหน้าส่งใบลาแทน
              if (effectiveIndex == 0 && !defaultAllowed.contains(0)) {
                effectiveIndex = 2;
              }
              if (!_attendanceEnabled) defaultAllowed.remove(10);
              if (_userSchoolWebTabOverride == true &&
                  (_schoolWebEnabled || SchoolInfo.isSuperAdmin)) {
                if (!defaultAllowed.contains(6)) defaultAllowed.add(6);
              } else if (_userSchoolWebTabOverride == false) {
                defaultAllowed.remove(6);
              }
              if (!_schoolWebEnabled && !SchoolInfo.isSuperAdmin) {
                defaultAllowed.remove(6);
              }
              if (defaultAllowed.contains(9)) defaultAllowed.add(_tripFormIndex);
              return Row(
                children: [
                  if (!isMobile) _buildSidebar(true, defaultAllowed),
                  Expanded(
                    child: Material(
                      color: AppColors.raised,
                      child: SizedBox(
                        width: double.infinity,
                        height: double.infinity,
                        child: _buildZoomableBody(_selectedIndex == -1
                            ? const MobileProfileScreen()
                            : _getScreen(effectiveIndex)),
                      ),
                    ),
                  ),
                ],
              );
            }

            final data = _permissionData!;
            List<int> allowed = [];

            bool isTruthy(dynamic v) {
              if (v == null) return false;
              if (v == true || v == 1) return true;
              final s = v.toString().trim().toUpperCase();
              return s == 'TRUE' || s == '1';
            }

            for (int i = 0; i <= 10; i++) {
              if (i == 6) {
                if (data.containsKey('6') || data.containsKey('เว็บโรงเรียน')) {
                  if (isTruthy(data['6']) || isTruthy(data['เว็บโรงเรียน'])) {
                    allowed.add(6);
                  }
                } else {
                  allowed.add(6);
                }
                continue;
              }
              final val = data[i.toString()];
              if (isTruthy(val)) allowed.add(i);
            }

            final Map<String, int> oldMapping = {
              'แดชบอร์ด': 0,
              'รายงานสรุปการลา': 1,
              'ส่งใบลา': 2,
              'ประวัติการลา': 3,
              'จัดการระบบ (รายชื่อบุคลากร)': 4,
              'จัดการระบบ': 4,
              'บุคลากร (กลุ่มสาระ)': 5,
              'เว็บโรงเรียน': 6,
              'ประวัติการเข้าใช้งาน': 7,
              'ปฏิทินกิจกรรมส่วนกลาง': 8,
            };
            oldMapping.forEach((key, idx) {
              if (!allowed.contains(idx) && isTruthy(data[key])) {
                allowed.add(idx);
              }
            });

            if (_userRole.contains('ผู้ดูแลระบบ') ||
                _currentUser == 'ผู้ดูแลระบบ') {
              if (!allowed.contains(4)) allowed.add(4);
              if (!allowed.contains(6)) allowed.add(6);
            }
            if (!_attendanceEnabled) allowed.remove(10);
            if (_userSchoolWebTabOverride == true &&
                (_schoolWebEnabled || SchoolInfo.isSuperAdmin)) {
              if (!allowed.contains(6)) allowed.add(6);
            } else if (_userSchoolWebTabOverride == false) {
              allowed.remove(6);
            }
            if (!_schoolWebEnabled && !SchoolInfo.isSuperAdmin) {
              allowed.remove(6);
            }
            if (allowed.contains(9)) allowed.add(_tripFormIndex);
            allowed.sort();
            // สรุปผลเปิด/ปิดตามหน้ากำหนดสิทธิ์ (เดิมซ่อนจากชื่อ "ครู" ตายตัว)
            if (effectiveIndex == 0 && !allowed.contains(0)) effectiveIndex = 2;

            return Row(
              children: [
                if (!isMobile) _buildSidebar(true, allowed),
                Expanded(
                  child: Material(
                    color: AppColors.raised,
                    child: SizedBox(
                      width: double.infinity,
                      height: double.infinity,
                      child: _buildZoomableBody(_selectedIndex == -1
                          ? const MobileProfileScreen()
                          : _getScreen(effectiveIndex)),
                    ),
                  ),
                ),
              ],
            );
          }),
      bottomNavigationBar: isMobile
          ? Container(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, -2))
                ],
              ),
              child: BottomNavigationBar(
                currentIndex: _getMobileIndex(_selectedIndex),
                onTap: (index) =>
                    setState(() => _selectedIndex = _getGlobalIndex(index)),
                type: BottomNavigationBarType.fixed,
                backgroundColor: Colors.white,
                selectedItemColor: AppColors.text,
                unselectedItemColor: Colors.black26,
                selectedLabelStyle: GoogleFonts.sarabun(
                    fontSize: 12, fontWeight: FontWeight.w600),
                unselectedLabelStyle: GoogleFonts.sarabun(fontSize: 12),
                items: const [
                  BottomNavigationBarItem(
                      icon: Icon(Icons.add_circle_outline),
                      activeIcon: Icon(Icons.add_circle),
                      label: 'ส่งใบลา'),
                  BottomNavigationBarItem(
                      icon: Icon(Icons.history),
                      activeIcon: Icon(Icons.history_rounded),
                      label: 'ประวัติการลา'),
                ],
              ),
            )
          : null,
    );
  }

  int _getMobileIndex(int index) {
    if (index == 2) return 0;
    if (index == 3) return 1;
    return 0;
  }

  int _getGlobalIndex(int mobileIndex) {
    if (mobileIndex == 0) return 2;
    if (mobileIndex == 1) return 3;
    return 2;
  }

  // 🔍 ปุ่มย่อ/ขยายเนื้อหา — มีผลเฉพาะ body ไม่กระทบแถบเมนูนี้
  Widget _buildZoomBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildZoomButton(
            icon: Icons.remove_rounded,
            tooltip: 'ย่อขนาดเนื้อหา',
            onPressed: _bodyZoom > _minZoom ? () => _changeZoom(-_zoomStep) : null,
          ),
          Expanded(
            child: InkWell(
              onTap: _resetZoom,
              borderRadius: BorderRadius.circular(8),
              child: Tooltip(
                message: 'คลิกเพื่อกลับเป็น 100%',
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    '${(_bodyZoom * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sarabun(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _buildZoomButton(
            icon: Icons.add_rounded,
            tooltip: 'ขยายขนาดเนื้อหา',
            onPressed: _bodyZoom < _maxZoom ? () => _changeZoom(_zoomStep) : null,
          ),
        ],
      ),
    );
  }

  Widget _buildZoomButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: enabled ? Colors.white : AppColors.raised,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
          ),
          child: Icon(icon,
              size: 20,
              color: enabled ? AppColors.text : Colors.black26),
        ),
      ),
    );
  }

  Widget _buildSidebar(bool isWeb, List<int> allowedMenus) {
    return Container(
      width: 280,
      height: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
      decoration: BoxDecoration(
        color: Colors.white,
        border: isWeb
            ? Border(right: BorderSide(color: Colors.black.withValues(alpha: 0.05)))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      color: AppColors.raised,
                      borderRadius: BorderRadius.circular(10)),
                  clipBehavior: Clip.antiAlias,
                  // โลโก้โรงเรียนของผู้ใช้ (ตั้งที่เว็บส่วนกลาง) — ไม่มี = ไอคอนกลาง
                  child: Center(
                      child: SchoolLogo(dataUrl: SchoolInfo.logo, size: 36)),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ระบบวันลา',
                        style: GoogleFonts.sarabun(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text)),
                    Text('ระบบข้อมูลสำหรับครู',
                        style: GoogleFonts.sarabun(
                            fontSize: 11,
                            color: Colors.black38,
                            fontWeight: FontWeight.w500)),
                  ],
                ),
                const Spacer(),
                // 🔔 แจ้งเตือน — ผู้ดูแลระบบ: ใบลาใหม่ · ทุกคน: ผลการอนุมัติใบลาของตัวเอง
                NotificationBell(
                    onOpenLeaves: () => setState(() => _selectedIndex = 3),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 48),

          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (allowedMenus.contains(0))
                  _buildMenuItem(0, Icons.dashboard_outlined, 'แดชบอร์ด'),
                if (allowedMenus.contains(1))
                  _buildMenuItem(1, Icons.bar_chart_rounded, 'รายงานสรุปการลา'),
                if (allowedMenus.contains(2))
                  _buildMenuItem(2, Icons.add_circle_outline, 'ส่งใบลา'),
                if (allowedMenus.contains(3))
                  _buildMenuItem(3, Icons.history_rounded, 'ประวัติการลา'),
                if (allowedMenus.contains(4))
                  _buildMenuItem(4, Icons.settings_outlined, 'จัดการระบบ',
                      badge: _pendingResetCount),
                if (allowedMenus.contains(5))
                  _buildMenuItem(
                      5, Icons.people_outline, 'บุคลากร (กลุ่มสาระ)'),
                if (allowedMenus.contains(6))
                  _buildMenuItem(
                      6, Icons.account_balance_outlined, 'เว็บโรงเรียน'),
                if (allowedMenus.contains(7))
                  _buildMenuItem(
                      7, Icons.security_rounded, 'ประวัติการเข้าใช้งาน'),
                if (allowedMenus.contains(8))
                  _buildMenuItem(
                      8, Icons.calendar_month_rounded, 'ปฏิทินกิจกรรมส่วนกลาง'),
                if (allowedMenus.contains(_tripFormIndex))
                  _buildMenuItem(_tripFormIndex, Icons.post_add_rounded,
                      'บันทึกไปราชการ / ประชุม',
                      onTap: () => _editTrip = null),
                if (allowedMenus.contains(9))
                  _buildMenuItem(9, Icons.business_center_outlined,
                      'ประวัติไปราชการ / ประชุม'),
                if (allowedMenus.contains(10))
                  _buildMenuItem(10, Icons.fingerprint_rounded, 'ลงเวลา'),
              ],
            ),
          ),

          // 🔍 แถบปรับขนาดเนื้อหา
          _buildZoomBar(),
          const SizedBox(height: 12),

          // Footer Profile
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _selectedIndex == -1
                  ? AppColors.accentSoft
                  : AppColors.page,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _selectedIndex = -1),
                    borderRadius: BorderRadius.circular(12),
                    child: Row(
                      children: [
                        ProfileAvatar(
                          imageUrl: _userProfileImage,
                          size: 36,
                          name: _displayName.isNotEmpty ? _displayName : '?',
                          backgroundColor: AppColors.line,
                          foregroundColor: Colors.black87,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_displayName,
                                  style: GoogleFonts.sarabun(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                  overflow: TextOverflow.ellipsis),
                              Text(_displaySubtitle,
                                  style: GoogleFonts.sarabun(
                                      fontSize: 11, color: Colors.black38),
                                  overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded,
                      size: 18, color: Colors.black38),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItem(int index, IconData icon, String label,
      {int badge = 0, VoidCallback? onTap}) {
    bool isSelected = _selectedIndex == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () {
          // กลับออกจากหน้าโปรไฟล์ = อาจเพิ่งเปลี่ยนรูป จึงโหลดข้อมูลใหม่
          final wasOnProfile = _selectedIndex == -1;
          setState(() {
            onTap?.call();
            _selectedIndex = index;
          });
          if (wasOnProfile) _loadUser();
          if (Navigator.canPop(context)) Navigator.pop(context);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.page : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: isSelected
                ? const Border(
                    left: BorderSide(color: AppColors.accent, width: 3))
                : null,
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 22,
                  color: isSelected ? AppColors.accent : AppColors.textMuted),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.sarabun(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color:
                        isSelected ? AppColors.text : Colors.black45,
                  ),
                ),
              ),
              // 🔴 Badge แจ้งเตือนจำนวนคำขอรีเซ็ตรหัสที่รออยู่
              if (badge > 0)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.negative,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge > 9 ? '9+' : '$badge',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
