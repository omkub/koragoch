/// หน้าจอมือถือแบบใหม่ (จอแคบกว่า 1100px — ดู ResponsiveLayout)
///
/// - แถบหัว: โลโก้ + ชื่อโรงเรียน + บทบาท + กระดิ่ง
/// - เมนูล่าง 4 ปุ่มตามบทบาท (ดู mobile_nav.dart)
/// - ครอบด้วยชุดสีเขียวของแบบใหม่
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/firebase_service.dart';
import '../../services/push_service.dart';
import '../../utils/school_info.dart';
import '../../widgets/school_logo.dart';
import 'leave_actions.dart';
import 'menu_access.dart';
import 'mobile_bell.dart';
import 'mobile_calendar.dart';
import 'mobile_home_screen.dart';
import 'mobile_leave_form.dart';
import 'mobile_leave_history.dart';
import 'mobile_more_screen.dart';
import 'mobile_nav.dart';
import 'mobile_profile.dart';
import 'mobile_report_screen.dart';
import 'theme/m_tokens.dart';

class MobileShell extends StatefulWidget {
  const MobileShell({super.key});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  MenuAccess? _access;
  MobileTab _tab = MobileTab.leave;

  /// แอดมินสลับมาดูมุมมองครู (ใบลาของตัวเอง)
  bool _personalView = false;

  /// หน้าที่เคยเปิดแล้ว — สร้างเมื่อเปิดครั้งแรก แล้วเก็บไว้ไม่โหลดซ้ำ
  final Set<MobileTab> _opened = {};

  /// ใบลาที่กำลังแก้ (เปิดจากประวัติ) — null = ใบใหม่
  Map<String, dynamic>? _editData;

  /// เพิ่มเมื่อส่งใบลาเสร็จ ให้หน้าประวัติโหลดใหม่
  int _historyVersion = 0;

  /// เพิ่มเมื่อใบลาเปลี่ยนจากหน้าอื่น ให้หน้าสรุปผลโหลดใหม่
  int _summaryVersion = 0;

  /// เพิ่มเมื่ออนุมัติจากหน้าสรุปผล ให้รายงานโหลดใหม่
  int _reportVersion = 0;

  /// จำนวนใบลารอพิจารณา (ตัวเลขบนปุ่มอนุมัติของแอดมิน)
  int _pendingCount = 0;
  VoidCallback? _stopLive;

  @override
  void initState() {
    super.initState();
    MenuAccess.load().then((a) {
      if (!mounted) return;
      setState(() {
        _access = a;
        _tab = mobileNavTabs(a).first;
      });
      PushService.instance.offerOnce(context, isAdmin: a.isAdmin);
      _listenPendingCount(a);
    });
  }

  @override
  void dispose() {
    _stopLive?.call();
    super.dispose();
  }

  void _listenPendingCount(MenuAccess access) {
    if (!access.isAdmin) return;
    final service = FirebaseService();
    _fetchPending(service);
    _stopLive = service.onLeavesChanged(() => _fetchPending(service));
  }

  Future<void> _fetchPending(FirebaseService service) async {
    try {
      final leaves = await service.getLeaveRequestsFromSupabase();
      if (!mounted) return;
      setState(() => _pendingCount = leaves
          .where((l) =>
              LeaveStatus.group(LeaveStatus.of(l)) == LeaveStatusGroup.pending)
          .length);
    } catch (_) {}
  }

  void _refreshPending() {
    if (_access?.isAdmin ?? false) _fetchPending(FirebaseService());
  }

  /// ใบลาเปลี่ยนจากหน้าประวัติ / อนุมัติ
  void _leavesChanged() {
    if (!mounted) return;
    setState(() => _summaryVersion++);
    _refreshPending();
  }

  void _go(MobileTab tab) {
    if (_tab == tab) return;
    HapticFeedback.lightImpact();
    setState(() {
      // กด "ส่งใบลา" จากหน้าอื่น = ยื่นใบใหม่เสมอ ไม่ค้างใบที่เคยกดแก้ไข
      if (tab == MobileTab.leave) _editData = null;
      _tab = tab;
    });
  }

  /// หน้าใบลาที่บทบาทนี้ใช้ (แอดมิน = หน้าอนุมัติ)
  MobileTab get _leavesTab => _access!.isAdmin && !_personalView
      ? MobileTab.approve
      : MobileTab.history;

  void _switchView() {
    HapticFeedback.lightImpact();
    setState(() {
      _personalView = !_personalView;
      _tab = mobileNavTabs(_access!, personalView: _personalView).first;
    });
  }

  /// หัวข้อหน้า — null = หน้านั้นมีหัวของตัวเอง
  String? _title(MobileTab tab) => switch (tab) {
        MobileTab.summary => null,
        MobileTab.leave => _editData == null ? 'ยื่นใบลา' : 'แก้ไขใบลา',
        MobileTab.history => 'ประวัติการลา',
        MobileTab.approve => 'อนุมัติใบลา',
        MobileTab.report => 'รายงานสรุปการลา',
        MobileTab.calendar => 'ปฏิทินการลา',
        MobileTab.more => 'เมนูเพิ่มเติม',
        MobileTab.manage => 'จัดการระบบ',
        MobileTab.account => 'บัญชีของฉัน',
      };

  Widget _page(MobileTab tab, List<MobileTab> nav) {
    final access = _access!;
    void edit(Map<String, dynamic> data) => setState(() {
          _editData = data;
          _tab = MobileTab.leave;
        });

    switch (tab) {
      case MobileTab.summary:
        return MobileHomeScreen(
          access: access,
          onGoTab: _go,
          onEdit: edit,
          version: _summaryVersion,
          onChanged: () {
            setState(() {
              _historyVersion++;
              _reportVersion++;
            });
            _refreshPending();
          },
        );
      case MobileTab.leave:
        return MobileLeaveFormV2(
          key: ValueKey('leave_${_editData?['requestId'] ?? 'new'}'),
          initialData: _editData,
          onSaved: () {
            setState(() {
              _historyVersion++;
              _summaryVersion++;
            });
            _refreshPending();
          },
          onOpenLeaves: () => setState(() {
            _editData = null;
            _tab = _leavesTab;
          }),
        );
      case MobileTab.history:
        return MobileLeaveHistory(
          key: ValueKey('history_$_historyVersion'),
          access: access,
          onEdit: edit,
          onChanged: _leavesChanged,
        );
      case MobileTab.approve:
        return MobileLeaveHistory(
          key: ValueKey('approve_$_historyVersion'),
          access: access,
          onEdit: edit,
          onChanged: _leavesChanged,
          startAll: true,
          startFilter: LeaveStatusGroup.pending,
        );
      case MobileTab.report:
        return MobileReportScreen(
            currentUser: access.currentUser, version: _summaryVersion + _reportVersion);
      case MobileTab.calendar:
        return MobileCalendarV2(access: access);
      case MobileTab.more:
      case MobileTab.manage:
        return MobileMoreScreen(
          access: access,
          navTabs: nav,
          personalView: _personalView,
          onGoTab: _go,
          onSwitchView: _switchView,
        );
      case MobileTab.account:
        return const MobileProfileV2();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(data: buildMobileTheme(), child: _buildShell());
  }

  Widget _buildShell() {
    final access = _access;
    if (access == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final nav = mobileNavTabs(access, personalView: _personalView);
    final home = nav.first;
    _opened.add(_tab);
    final title = _title(_tab);

    return PopScope(
      canPop: _tab == home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(home);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(access),
              if (title != null) _titleRow(title, nav),
              Expanded(
                child: IndexedStack(
                  index: _tab.index,
                  children: [
                    for (final t in MobileTab.values)
                      _opened.contains(t)
                          ? _page(t, nav)
                          : const SizedBox.shrink(),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: MobileNavBar(
          tabs: nav,
          current: _tab,
          onTap: _go,
          badges: {MobileTab.approve: _pendingCount},
        ),
      ),
    );
  }

  Widget _header(MenuAccess access) {
    final managing = access.isAdmin && !_personalView;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: MColors.card,
        border: Border(bottom: BorderSide(color: MColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
                color: MColors.accentSoft, shape: BoxShape.circle),
            child: SchoolLogo(dataUrl: SchoolInfo.logo, size: 28),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(SchoolInfo.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MText.title),
                Text(
                  managing
                      ? 'ผู้ดูแลระบบและผู้อนุมัติ'
                      : access.isAdmin
                          ? 'มุมมองครูและบุคลากร'
                          : access.userRole,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: managing
                      ? MText.style(12,
                          weight: FontWeight.w500, color: MColors.accent)
                      : MText.meta,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MobileBell(onOpenLeaves: () => _go(_leavesTab)),
        ],
      ),
    );
  }

  Widget _titleRow(String title, List<MobileTab> nav) {
    final onNav = nav.contains(_tab);
    return Padding(
      padding: EdgeInsets.fromLTRB(onNav ? 16 : 4, 12, 16, 8),
      child: Row(
        children: [
          if (!onNav)
            IconButton(
              tooltip: 'กลับ',
              onPressed: () => _go(nav.last),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MText.headline),
          ),
        ],
      ),
    );
  }
}
