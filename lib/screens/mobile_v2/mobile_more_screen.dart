/// หน้า "เพิ่มเติม" (ครู / ผู้บริหาร) และ "จัดการ" (แอดมิน)
/// รวมเมนูทุกอย่างที่ไม่ได้อยู่บนเมนูล่าง — แสดงเฉพาะที่มีสิทธิ์
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'menu_access.dart';
import 'mobile_logout.dart';
import 'mobile_master_data.dart';
import 'mobile_nav.dart';
import 'mobile_pages.dart';
import 'mobile_rounds.dart';
import 'theme/m_tokens.dart';

class MobileMoreScreen extends StatelessWidget {
  final MenuAccess access;

  /// ปุ่มที่อยู่บนเมนูล่างแล้ว — ไม่ต้องแสดงซ้ำ
  final List<MobileTab> navTabs;
  final bool personalView;
  final ValueChanged<MobileTab> onGoTab;

  /// สลับมุมมองแอดมิน / ครู (เฉพาะแอดมิน)
  final VoidCallback onSwitchView;

  const MobileMoreScreen({
    super.key,
    required this.access,
    required this.navTabs,
    required this.personalView,
    required this.onGoTab,
    required this.onSwitchView,
  });

  @override
  Widget build(BuildContext context) {
    // เมนูที่มีเป็นปุ่มล่าง / หน้าหลักของแบบใหม่แล้ว
    final onNav = {
      0,
      if (navTabs.contains(MobileTab.report)) 1,
      if (navTabs.contains(MobileTab.calendar)) 8,
    };
    final managing = access.isAdmin && !personalView;

    Widget go(MobileTab t, String label) =>
        MobileMenuRow(label: label, icon: t.icon, onTap: () => onGoTab(t));

    final work = <Widget>[
      if (access.can(2) && !navTabs.contains(MobileTab.leave))
        go(MobileTab.leave, 'ส่งใบลา'),
      if (access.can(3) && !managing && !navTabs.contains(MobileTab.history))
        go(MobileTab.history, 'ประวัติการลา'),
      for (final s in mobileShortcuts)
        if (s.group == MobileShortcutGroup.work &&
            access.can(s.menu) &&
            !onNav.contains(s.menu))
          _shortcut(context, s),
    ];
    final management = <Widget>[
      if (!personalView)
        for (final s in mobileShortcuts)
          if (s.group == MobileShortcutGroup.management &&
              access.can(s.menu) &&
              !onNav.contains(s.menu))
            _shortcut(context, s),
      if (!personalView && access.can(4))
        MobileMenuRow(
          label: 'ข้อมูลพื้นฐาน',
          icon: Icons.storage_rounded,
          onTap: () => Navigator.of(context).push(CupertinoPageRoute(
            builder: (_) => Theme(
                data: buildMobileTheme(),
                child: MobileSubPage(
                    title: 'ข้อมูลพื้นฐาน',
                    child: MobileMasterData(isAdmin: access.isAdmin))),
          )),
        ),
      if (managing)
        MobileMenuRow(
          label: 'รอบปีงบประมาณ',
          icon: Icons.date_range_outlined,
          onTap: () => Navigator.of(context).push(CupertinoPageRoute(
            builder: (_) => Theme(
                data: buildMobileTheme(),
                child: const MobileSubPage(
                    title: 'รอบปีงบประมาณ', child: MobileRounds())),
          )),
        ),
      if (managing)
        MobileMenuRow(
          label: 'อนุมัติคำขอลืมรหัสผ่าน',
          icon: Icons.lock_reset_rounded,
          onTap: () => openPasswordResets(context),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        if (work.isNotEmpty) ..._group('งานประจำวัน', work),
        if (management.isNotEmpty) ..._group('บริหารและรายงาน', management),
        ..._group('บัญชี', [
          go(MobileTab.account, 'บัญชีของฉัน'),
          if (access.isAdmin)
            MobileMenuRow(
              label: personalView
                  ? 'สลับไปมุมมองผู้ดูแลระบบ'
                  : 'สลับไปมุมมองครู / บุคลากร',
              icon: personalView
                  ? Icons.admin_panel_settings_outlined
                  : Icons.switch_account_outlined,
              onTap: onSwitchView,
            ),
          MobileMenuRow(
            label: 'ออกจากระบบ',
            icon: Icons.logout_rounded,
            danger: true,
            onTap: () => mobileLogout(context),
          ),
        ]),
      ],
    );
  }

  static List<Widget> _group(String title, List<Widget> rows) => [
        MobileSectionHeader(title: title),
        for (final r in rows)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: r),
        const SizedBox(height: 16),
      ];

  Widget _shortcut(BuildContext context, MobileShortcut s) =>
      MobileMenuRow(
          label: s.label, icon: s.icon, onTap: () => openMobileMenu(context, s, access));
}

/// แถวเมนู: ชื่อเมนูซ้าย ไอคอนขวา
class MobileMenuRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool danger;
  final VoidCallback onTap;

  const MobileMenuRow({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.control),
      side: const BorderSide(color: MColors.line),
    );
    return Material(
      color: danger ? MColors.negativeSoft : MColors.card,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MText.title.copyWith(
                        color: danger ? MColors.onNegativeSoft : MColors.text)),
              ),
              Icon(icon,
                  size: 20,
                  color: danger ? MColors.onNegativeSoft : MColors.accent),
            ],
          ),
        ),
      ),
    );
  }
}
