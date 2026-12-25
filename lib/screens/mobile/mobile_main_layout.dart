import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/firebase_service.dart';
import '../../services/push_service.dart';
import '../dashboard_screen.dart';
import '../official_trip_screen.dart';
import '../attendance_screen.dart';
import '../../services/attendance_service.dart';
import '../login_logs_screen.dart';
import '../personnel_screen.dart';
import '../report_overview_screen.dart';
import '../user_management_screen.dart';
import 'mobile_calendar_screen.dart';
import 'mobile_history_screen.dart';
import 'mobile_leave_form_screen.dart';
import 'mobile_profile_screen.dart';
import '../../utils/school_info.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/school_logo.dart';

class MobileMainLayout extends StatefulWidget {
  const MobileMainLayout({super.key});

  @override
  State<MobileMainLayout> createState() => _MobileMainLayoutState();
}

class _MobileMainLayoutState extends State<MobileMainLayout> {
  int _selectedMenuIndex = 2;
  String _currentUser = '';
  String _userRole = 'ครู';
  bool _isLoading = true;
  Map<String, dynamic>? _editData;
  Map<String, dynamic>? _permissionData;
  // เมนูลงเวลาแสดงเมื่อโรงเรียนเปิดใช้ระบบที่ web แล้วเท่านั้น
  bool _attendanceEnabled = false;
  final _firebaseService = FirebaseService();

  bool get _isAdmin =>
      _userRole.contains('ผู้ดูแลระบบ') || _currentUser == 'ผู้ดูแลระบบ';

  @override
  void initState() {
    super.initState();
    _loadUserRole();
  }

  Future<void> _loadUserRole() async {
    final prefs = await SharedPreferences.getInstance();
    _currentUser = prefs.getString('currentUser') ?? '';
    _userRole = prefs.getString('userRole') ?? 'ครู';
    _isLoading = false;
    if (mounted) setState(() {});
    _loadPermissions();
    if (mounted) PushService.instance.offerOnce(context, isAdmin: _isAdmin);
    _loadAttendanceEnabled();
  }

  Future<void> _loadAttendanceEnabled() async {
    final enabled = await AttendanceService().isEnabled();
    if (mounted && enabled != _attendanceEnabled) {
      setState(() => _attendanceEnabled = enabled);
    }
  }

  Future<void> _loadPermissions() async {
    var data = await _firebaseService.getPermissionDocFromSupabase(
        'MobilePermissions', _userRole);
    data ??= await _firebaseService.getPermissionDocFromSupabase(
        'Permissions', _userRole);
    if (mounted) setState(() => _permissionData = data);
  }

  List<int> _defaultAllowedMenus() {
    final allowed = _isAdmin
        ? [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, -1]
        // โหลดสิทธิ์ไม่ได้: สรุปผลเฉพาะผู้บริหาร (สิทธิ์อื่นตั้งที่หน้ากำหนดสิทธิ์)
        : [if (_userRole.contains('ผู้บริหาร')) 0, 2, 3, 9, 10, -1];
    if (!_attendanceEnabled) allowed.remove(10);
    return allowed;
  }

  static bool _isTruthy(dynamic v) {
    if (v == null) return false;
    if (v == true || v == 1) return true;
    final s = v.toString().trim().toUpperCase();
    return s == 'TRUE' || s == '1';
  }

  List<int> _allowedMenusFromData(Map<String, dynamic> data) {
    final allowed = <int>[];
    for (int i = 0; i <= 10; i++) {
      if (i == 6) continue;
      final val = data[i.toString()];
      if (_isTruthy(val)) {
        allowed.add(i);
      }
    }

    final oldMapping = <String, int>{
      'แดชบอร์ด': 0,
      'รายงานสรุปการลา': 1,
      'ส่งใบลา': 2,
      'ประวัติการลา': 3,
      'จัดการระบบ (รายชื่อบุคลากร)': 4,
      'จัดการระบบ': 4,
      'บุคลากร (กลุ่มสาระ)': 5,
      'ประวัติการเข้าใช้งาน': 7,
      'ปฏิทินกิจกรรมส่วนกลาง': 8,
    };

    oldMapping.forEach((key, index) {
      final val = data[key];
      if (!allowed.contains(index) && _isTruthy(val)) {
        allowed.add(index);
      }
    });

    final hasAccountField = data.containsKey('-1') || data.containsKey('บัญชี');
    final accountValue = data['-1'] ?? data['บัญชี'];
    if (hasAccountField) {
      if (_isTruthy(accountValue)) {
        allowed.add(-1);
      }
    } else {
      allowed.add(-1);
    }

    if (_isAdmin && !allowed.contains(4)) allowed.add(4);
    if (!_attendanceEnabled) allowed.remove(10);
    allowed.sort((a, b) {
      if (a == -1) return 1;
      if (b == -1) return -1;
      return a.compareTo(b);
    });
    return allowed.isEmpty ? _defaultAllowedMenus() : allowed;
  }

  int _effectiveMenuIndex(List<int> allowedMenus) {
    if (_selectedMenuIndex == -1) return -1;
    if (allowedMenus.contains(_selectedMenuIndex)) return _selectedMenuIndex;
    return allowedMenus.isNotEmpty ? allowedMenus.first : 2;
  }

  Widget _buildPage(int menuIndex) {
    switch (menuIndex) {
      case 0:
        return DashboardScreen(
          onNavigate: (index) => setState(() => _selectedMenuIndex = index),
        );
      case 1:
        return const ReportOverviewScreen();
      case 2:
        return MobileLeaveFormScreen(
          key: ValueKey('edit_${_editData?['requestId'] ?? 'new'}'),
          initialData: _editData,
          onComplete: () {
            setState(() {
              _editData = null;
              _selectedMenuIndex = 3;
            });
          },
        );
      case 3:
        return MobileHistoryScreen(
          onEdit: (data) {
            setState(() {
              _editData = data;
              _selectedMenuIndex = 2;
            });
          },
        );
      case 4:
        return const UserManagementScreen();
      case 5:
        return const PersonnelScreen();
      case 7:
        return const LoginLogsScreen(appStyle: true);
      case 8:
        return const MobileCalendarScreen();
      case 9:
        return const OfficialTripScreen();
      case 10:
        return const AttendanceScreen();
      case -1:
        return const MobileProfileScreen();
      default:
        return const MobileLeaveFormScreen();
    }
  }

  IconData _menuIcon(int menuIndex, {bool active = false}) {
    switch (menuIndex) {
      case 0:
        return active ? Icons.dashboard_rounded : Icons.dashboard_outlined;
      case 1:
        return Icons.bar_chart_rounded;
      case 2:
        return active
            ? Icons.add_circle_rounded
            : Icons.add_circle_outline_rounded;
      case 3:
        return active ? Icons.manage_history_rounded : Icons.history_rounded;
      case 4:
        return active ? Icons.settings_rounded : Icons.settings_outlined;
      case 5:
        return active ? Icons.people_alt_rounded : Icons.people_outline;
      case 7:
        return Icons.security_rounded;
      case 8:
        return active
            ? Icons.calendar_month_rounded
            : Icons.calendar_month_outlined;
      case 9:
        return active
            ? Icons.business_center_rounded
            : Icons.business_center_outlined;
      case 10:
        return active ? Icons.fingerprint_rounded : Icons.fingerprint;
      case -1:
        return active ? Icons.person_rounded : Icons.person_outline_rounded;
      default:
        return Icons.circle_outlined;
    }
  }

  String _menuLabel(int menuIndex) {
    switch (menuIndex) {
      case 0:
        return 'สรุปผล';
      case 1:
        return 'รายงาน';
      case 2:
        return 'ส่งใบลา';
      case 3:
        return 'ประวัติ';
      case 4:
        return 'ระบบ';
      case 5:
        return 'บุคลากร';
      case 7:
        return 'เข้าใช้งาน';
      case 8:
        return 'ปฏิทิน';
      case 9:
        return 'ราชการ';
      case 10:
        return 'ลงเวลา';
      case -1:
        return 'บัญชี';
      default:
        return '';
    }
  }

  BottomNavigationBarItem _buildNavItem(int menuIndex) {
    return BottomNavigationBarItem(
      icon: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Icon(_menuIcon(menuIndex), size: 24),
      ),
      activeIcon: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Icon(_menuIcon(menuIndex, active: true), size: 26),
      ),
      label: _menuLabel(menuIndex),
    );
  }

  Widget _buildMobileScaffold(Map<String, dynamic>? permissionData) {
    var allowedMenus = _defaultAllowedMenus();
    if (permissionData != null) {
      allowedMenus = _allowedMenusFromData(permissionData);
    }

    final effectiveMenuIndex = _effectiveMenuIndex(allowedMenus);
    final navMenus = allowedMenus;
    final currentNavIndex = navMenus.indexOf(effectiveMenuIndex);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FC),
      body: Column(
        children: [
          // แถบบน: โลโก้ + ชื่อโรงเรียนของผู้ใช้ (ตั้งที่เว็บส่วนกลาง) ทุกหน้า
          // + กระดิ่งแจ้งเตือน (เฉพาะผู้ดูแลระบบ)
          Material(
            color: Colors.white,
            elevation: 0.5,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    SizedBox(
                        width: 28,
                        height: 28,
                        child: SchoolLogo(dataUrl: SchoolInfo.logo, size: 28)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(SchoolInfo.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A))),
                    ),
                    NotificationBell(
                        onOpenLeaves: () =>
                            setState(() => _selectedMenuIndex = 3),
                      ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            // แถบบนกินขอบจอ (status bar) ไปแล้ว หน้าข้างในไม่ต้องเว้นซ้ำ
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: KeyedSubtree(
                  key: ValueKey('mobile_menu_$effectiveMenuIndex'),
                  child: _buildPage(effectiveMenuIndex),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(32),
            topRight: Radius.circular(32),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: MobileNavScroller(
              itemCount: navMenus.length,
              selectedIndex: currentNavIndex < 0 ? 0 : currentNavIndex,
              child: BottomNavigationBar(
                currentIndex: currentNavIndex < 0 ? 0 : currentNavIndex,
                onTap: (index) {
                  setState(() => _selectedMenuIndex = navMenus[index]);
                },
                backgroundColor: Colors.transparent,
                elevation: 0,
                selectedItemColor: const Color(0xFF2563EB),
                unselectedItemColor: const Color(0xFF94A3B8),
                selectedLabelStyle: GoogleFonts.sarabun(
                    fontWeight: FontWeight.w700, fontSize: 11),
                unselectedLabelStyle: GoogleFonts.sarabun(
                    fontWeight: FontWeight.w500, fontSize: 11),
                type: BottomNavigationBarType.fixed,
                items: navMenus.map(_buildNavItem).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return _buildMobileScaffold(_permissionData);
  }
}

/// แถบเมนูล่าง: พอดีจอ = แสดงตามเดิม · เมนูเยอะจนชื่อเบียดกัน (เช่น แอดมิน
/// 10 เมนู) = เลื่อนซ้าย-ขวาได้ โชว์เมนูสุดท้ายครึ่งเดียวให้รู้ว่ายังมีต่อ
/// และเลื่อนให้เห็นเมนูที่เลือกอยู่เสมอ
class MobileNavScroller extends StatefulWidget {
  const MobileNavScroller({
    super.key,
    required this.itemCount,
    required this.selectedIndex,
    required this.child,
  });

  final int itemCount;
  final int selectedIndex;
  final Widget child;

  /// กว้างต่อเมนูที่ชื่อยาวสุด ("เข้าใช้งาน") ยังไม่ถูกตัด
  static const minItemWidth = 58.0;

  /// ความกว้างต่อเมนู — null = พอดีจอ ไม่ต้องเลื่อน
  static double? scrollItemWidth(double width, int count) {
    if (count == 0 || width / count >= minItemWidth) return null;
    final visible = (width / minItemWidth - 0.5).floorToDouble() + 0.5;
    return width / visible;
  }

  @override
  State<MobileNavScroller> createState() => _MobileNavScrollerState();
}

class _MobileNavScrollerState extends State<MobileNavScroller> {
  final _controller = ScrollController();
  double? _itemWidth;

  @override
  void initState() {
    super.initState();
    _showSelected();
  }

  @override
  void didUpdateWidget(MobileNavScroller old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex ||
        old.itemCount != widget.itemCount) {
      _showSelected();
    }
  }

  void _showSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final w = _itemWidth;
      if (!mounted || w == null || !_controller.hasClients) return;
      final position = _controller.position;
      final center = (widget.selectedIndex + 0.5) * w;
      _controller.animateTo(
        (center - position.viewportDimension / 2)
            .clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = MobileNavScroller.scrollItemWidth(
          constraints.maxWidth, widget.itemCount);
      _itemWidth = w;
      if (w == null) return widget.child;
      return SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        child: SizedBox(width: w * widget.itemCount, child: widget.child),
      );
    });
  }
}
