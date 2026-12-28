/// หน้าหลักของแบบใหม่ และเมนูล่าง 4 ปุ่มตามบทบาท
library;

import 'package:flutter/material.dart';

import 'menu_access.dart';
import 'theme/m_tokens.dart';

enum MobileTab {
  summary('สรุปผล', Icons.dashboard_outlined, Icons.dashboard_rounded),
  leave('ส่งใบลา', Icons.add_circle_outline_rounded, Icons.add_circle_rounded),
  history('ประวัติ', Icons.history_rounded, Icons.history_rounded),
  approve('อนุมัติ', Icons.fact_check_outlined, Icons.fact_check_rounded),
  report('รายงาน', Icons.bar_chart_rounded, Icons.bar_chart_rounded),
  calendar('ปฏิทิน', Icons.calendar_month_outlined,
      Icons.calendar_month_rounded),
  more('เพิ่มเติม', Icons.apps_rounded, Icons.apps_rounded),
  manage('จัดการ', Icons.tune_rounded, Icons.tune_rounded),
  account('บัญชี', Icons.person_outline_rounded, Icons.person_rounded);

  final String label;
  final IconData icon;
  final IconData activeIcon;

  const MobileTab(this.label, this.icon, this.activeIcon);
}

/// ปุ่มในเมนูล่าง — แสดงเฉพาะเมนูที่มีสิทธิ์
///
/// - แอดมิน: สรุปผล · อนุมัติ · รายงาน · จัดการ
/// - ผู้บริหาร (ดูภาพรวมได้ แต่อนุมัติไม่ได้): สรุปผล · ส่งใบลา · รายงาน · เพิ่มเติม
/// - ครู / แอดมินที่สลับมาดูมุมมองครู: ส่งใบลา · ประวัติ · ปฏิทิน · เพิ่มเติม
List<MobileTab> mobileNavTabs(MenuAccess access, {bool personalView = false}) {
  if (access.isAdmin && !personalView) {
    return [
      MobileTab.summary,
      MobileTab.approve,
      if (access.can(1)) MobileTab.report,
      MobileTab.manage,
    ];
  }
  if (access.seesSchoolOverview && !access.isAdmin) {
    return [
      MobileTab.summary,
      if (access.can(2)) MobileTab.leave,
      if (access.can(1)) MobileTab.report,
      MobileTab.more,
    ];
  }
  return [
    if (access.can(2)) MobileTab.leave,
    if (access.can(3)) MobileTab.history,
    if (access.can(8)) MobileTab.calendar,
    MobileTab.more,
  ];
}

/// เมนูล่าง: ปุ่มที่เลือกเป็นพื้นเขียวอ่อน + ไอคอนทึบ
class MobileNavBar extends StatelessWidget {
  final List<MobileTab> tabs;
  final MobileTab current;
  final Map<MobileTab, int> badges;
  final ValueChanged<MobileTab> onTap;

  const MobileNavBar({
    super.key,
    required this.tabs,
    required this.current,
    required this.onTap,
    this.badges = const {},
  });

  @override
  Widget build(BuildContext context) {
    // หน้าที่ไม่อยู่ในเมนูล่าง (เช่น บัญชี) เปิดจากปุ่มสุดท้าย
    final active = tabs.contains(current) ? current : tabs.last;
    return Container(
      decoration: const BoxDecoration(
        color: MColors.card,
        border: Border(top: BorderSide(color: MColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              for (final (i, t) in tabs.indexed) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(child: _item(t, t == active, badges[t] ?? 0)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(MobileTab t, bool selected, int badge) {
    final color = selected ? MColors.accent : MColors.textMuted;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? MColors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(MRadius.control),
        child: InkWell(
          borderRadius: BorderRadius.circular(MRadius.control),
          onTap: () => onTap(t),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: MColors.negative,
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  child: Icon(selected ? t.activeIcon : t.icon,
                      size: 22, color: color),
                ),
                const SizedBox(height: 2),
                Text(t.label,
                    maxLines: 1,
                    style: MText.style(12,
                        weight: FontWeight.w500, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
