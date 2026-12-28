/// ปฏิทินการลาของแบบใหม่ (mobile_v2): จุด = มีคนลา · แตะวันเพื่อดูรายชื่อ
///
/// ไม่แสดงใบที่ไม่อนุมัติ และแสดงเหตุผลเฉพาะแอดมินกับเจ้าของใบ
/// (เหตุผลลาป่วยเป็นเรื่องส่วนตัว)
library;

import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import '../../services/official_trip_service.dart';
import '../../utils/leave_days.dart';
import '../../utils/leave_permissions.dart';
import '../../widgets/leave_form_data.dart';
import 'leave_actions.dart';
import 'menu_access.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_month_grid.dart';

/// จัดใบลาลงแต่ละวัน — ข้ามใบที่ไม่อนุมัติ และใบที่อ่านวันไม่ได้
Map<String, List<Map<String, dynamic>>> leavesByDay(
    Iterable<Map<String, dynamic>> leaves) {
  final out = <String, List<Map<String, dynamic>>>{};
  for (final l in leaves) {
    if (LeaveStatus.group(LeaveStatus.of(l)) == LeaveStatusGroup.returned) {
      continue;
    }
    final start = LeaveFormData.parseDate(l['startDate']);
    if (start == null) continue;
    final end = LeaveFormData.parseDate(l['endDate']) ?? start;
    // ข้อมูลปีผิดไม่ให้วนยาว: ใบลาหนึ่งใบไม่เกิน 366 วัน
    for (var i = 0; i < 366; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      if (i > 0 && d.isAfter(end)) break;
      out.putIfAbsent(LeaveDays.dateKey(d), () => []).add(l);
    }
  }
  return out;
}

class MobileCalendarV2 extends StatefulWidget {
  final MenuAccess? access;

  const MobileCalendarV2({super.key, this.access});

  @override
  State<MobileCalendarV2> createState() => _MobileCalendarV2State();
}

class _MobileCalendarV2State extends State<MobileCalendarV2> {
  final _service = FirebaseService();

  MenuAccess? _access;
  Map<String, List<Map<String, dynamic>>> _days = {};
  Set<String> _holidays = {};
  Set<String> _workingDays = {};
  bool _loading = true;
  DateTime _month = DateTime.now();
  DateTime _selected = DateTime.now();
  VoidCallback? _stopLive;

  @override
  void initState() {
    super.initState();
    _access = widget.access;
    if (_access == null) {
      MenuAccess.load().then((a) {
        if (mounted) setState(() => _access = a);
      });
    }
    OfficialTripService().getSpecialDates().then((d) {
      if (!mounted) return;
      setState(() {
        _holidays = d.holidays;
        _workingDays = d.workingDays;
      });
    });
    _load();
    _stopLive = _service.onLeavesChanged(_load);
  }

  @override
  void dispose() {
    _stopLive?.call();
    super.dispose();
  }

  Future<void> _load() async {
    final leaves = await _service.getCalendarActivitiesFromSupabase();
    if (!mounted) return;
    setState(() {
      _days = leavesByDay(leaves);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final events = _days[LeaveDays.dateKey(_selected)] ?? const [];
    final onToday = DateUtils.isSameDay(_selected, now) &&
        DateUtils.isSameMonth(_month, now);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            decoration: mCardDecoration(),
            child: Column(
              children: [
                MMonthGrid(
                  month: _month,
                  selected: _selected,
                  holidays: _holidays,
                  workingDays: _workingDays,
                  marked: _days.keys.toSet(),
                  onMonthChanged: (m) => setState(() => _month = m),
                  onPick: (d) => setState(() => _selected = d),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('จุด = มีคนลา · สีแดง = วันหยุด',
                            style: MText.meta),
                      ),
                      if (!onToday)
                        TextButton(
                          onPressed: () => setState(() {
                            _month = now;
                            _selected = now;
                          }),
                          child: const Text('วันนี้'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(FirebaseService.formatThaiDate(_selected),
                    style: MText.section),
              ),
              if (!_loading)
                Text(events.isEmpty ? '' : 'ลา ${events.length} คน',
                    style: MText.secondary),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (events.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: mCardDecoration(),
              child: Text(
                  isDayOff(_selected, _holidays, _workingDays)
                      ? 'วันหยุด ไม่มีคนลา'
                      : 'ไม่มีคนลาในวันนี้',
                  style: MText.secondary),
            )
          else
            for (final l in events)
              Padding(
                  padding: const EdgeInsets.only(bottom: 8), child: _card(l)),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> l) {
    final access = _access;
    final reason = (l['reason'] ?? '').toString().trim();
    final showReason = reason.isNotEmpty &&
        access != null &&
        (access.isAdmin ||
            LeavePermissions.isOwn(l, myName: access.currentUser));
    final name = (l['fullName'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: mCardDecoration(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isEmpty ? 'ไม่ระบุชื่อ' : name, style: MText.label),
                const SizedBox(height: 2),
                Text('${l['leaveType'] ?? ''} · ${leaveRangeText(l)}',
                    style: MText.secondary),
                if (showReason) ...[
                  const SizedBox(height: 2),
                  Text(reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MText.meta),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          LeaveStatus.stamp(LeaveStatus.of(l)),
        ],
      ),
    );
  }
}
