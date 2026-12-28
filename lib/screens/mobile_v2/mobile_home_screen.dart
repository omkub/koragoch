/// หน้า "สรุปผล" ของแบบใหม่ (mobile_v2) — แอดมินและผู้บริหาร
///
/// ตัวเลขของรอบปีงบ 4 ช่อง → งานอื่นที่ค้าง → วันนี้ → สัดส่วนการลา
/// → ใบลารออนุมัติ (เฉพาะแอดมิน อนุมัติได้จากหน้านี้เลย)
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/firebase_service.dart';
import '../../services/official_trip_service.dart';
import 'leave_actions.dart';
import 'leave_overview.dart';
import 'menu_access.dart';
import 'mobile_leave_detail.dart';
import 'mobile_nav.dart';
import 'mobile_pages.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_confirm.dart';

class MobileHomeScreen extends StatefulWidget {
  final MenuAccess access;
  final ValueChanged<MobileTab> onGoTab;
  final ValueChanged<Map<String, dynamic>> onEdit;

  /// อนุมัติ / ไม่อนุมัติ / แก้ใบลาจากหน้านี้ — ให้หน้าอื่นโหลดใหม่
  final VoidCallback onChanged;

  /// เปลี่ยนค่า = มีใบลาเปลี่ยนจากหน้าอื่น ให้โหลดใหม่
  final int version;

  const MobileHomeScreen({
    super.key,
    required this.access,
    required this.onGoTab,
    required this.onEdit,
    required this.onChanged,
    this.version = 0,
  });

  @override
  State<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends State<MobileHomeScreen> {
  /// จำนวนใบในคิวที่แสดงบนหน้านี้ ที่เหลือไปดูที่หน้าอนุมัติ
  static const _queueSize = 3;

  final _service = FirebaseService();
  final _trips = OfficialTripService();

  List<Map<String, dynamic>> _leaves = [];
  List<Map<String, dynamic>> _users = [];
  Map<String, dynamic>? _round;
  LeaveOverview? _data;
  int _onTripToday = 0;
  int _pendingTrips = 0;
  int _resets = 0;
  bool _failed = false;

  /// ใบที่กำลังบันทึกผล
  String? _busyId;
  VoidCallback? _stopLive;

  bool get _isAdmin => widget.access.isAdmin;

  @override
  void initState() {
    super.initState();
    _load();
    _stopLive = _service.onLeavesChanged(_load);
  }

  @override
  void didUpdateWidget(MobileHomeScreen old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  @override
  void dispose() {
    _stopLive?.call();
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // งานรอง: โหลดไม่ได้ก็ยังแสดงตัวเลขใบลา
    _loadSide(today);
    try {
      final results = await Future.wait<Object?>([
        _service.getLeaveRequestsFromSupabase(throwOnError: true),
        _service.getActiveFiscalRound().catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _leaves = results[0] as List<Map<String, dynamic>>;
        _round = results[1] as Map<String, dynamic>?;
        _data = LeaveOverview.of(_leaves, round: _round, today: today);
        _failed = false;
      });
    } catch (e) {
      debugPrint('โหลดหน้าสรุปผลไม่สำเร็จ: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _loadSide(DateTime today) async {
    final year = OfficialTripService.fiscalYearOf(today);
    final results = await Future.wait<Object?>([
      _trips
          .getTrips(from: today, to: today)
          .catchError((_) => <Map<String, dynamic>>[]),
      _isAdmin
          ? _trips
              .getTrips(
                  from: OfficialTripService.fiscalYearStart(year),
                  to: OfficialTripService.fiscalYearEnd(year))
              .catchError((_) => <Map<String, dynamic>>[])
          : Future.value(const <Map<String, dynamic>>[]),
      _isAdmin
          ? _service.getPendingResetCountFromSupabase().catchError((_) => 0)
          : Future.value(0),
    ]);
    if (!mounted) return;
    setState(() {
      _onTripToday = {
        for (final t in results[0] as List)
          if (t['status'] != OfficialTripService.rejected)
            ...(t['members'] as List? ?? const [])
      }.length;
      _pendingTrips = (results[1] as List)
          .where((t) => t['status'] == OfficialTripService.pending)
          .length;
      _resets = results[2] as int;
    });
  }

  Future<void> _refresh() async {
    HapticFeedback.mediumImpact();
    await _load();
  }

  Future<void> _decide(Map<String, dynamic> l, {required bool approve}) async {
    if (_busyId != null) return;
    final ok = approve
        ? await confirmApprove(context, l)
        : await confirmReturn(context, l);
    if (!ok || !mounted) return;
    final id = (l['requestId'] ?? '').toString();
    setState(() => _busyId = id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final String message;
      if (approve) {
        message = 'อนุมัติแล้ว เลขรับ ${await LeaveActions.approve(id)}';
      } else {
        await LeaveActions.returnToApplicant(id);
        message = 'ไม่อนุมัติแล้ว ผู้ลาแก้ไขแล้วส่งใหม่ได้';
      }
      messenger.showSnackBar(SnackBar(content: Text(message)));
      await _load();
      if (mounted) widget.onChanged();
    } catch (e) {
      debugPrint('บันทึกผลใบลาไม่สำเร็จ: $e');
      messenger.showSnackBar(const SnackBar(
          content: Text('บันทึกไม่สำเร็จ ตรวจอินเทอร์เน็ตแล้วลองใหม่'),
          backgroundColor: MColors.negative));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _openDetail(Map<String, dynamic> l) async {
    HapticFeedback.lightImpact();
    if (_users.isEmpty) {
      _users = await _service
          .getUsersFromSupabase()
          .catchError((_) => <Map<String, dynamic>>[]);
      if (!mounted) return;
    }
    final changed = await Navigator.of(context).push<bool>(CupertinoPageRoute(
      builder: (_) => MobileLeaveDetail(
        leave: l,
        access: widget.access,
        allUsers: _users,
        allLeaves: _leaves,
        onEdit: widget.onEdit,
      ),
    ));
    if (changed != true || !mounted) return;
    await _load();
    if (mounted) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _titleRow(),
          const SizedBox(height: 16),
          if (d == null && !_failed)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (d == null)
            _error()
          else ...[
            _tiles(d),
            const SizedBox(height: 12),
            _otherWork(),
            _today(d),
            const SizedBox(height: 12),
            _proportion(d),
            if (_isAdmin) ...[const SizedBox(height: 24), _queue(d)],
          ],
        ],
      ),
    );
  }

  Widget _titleRow() {
    final r = _round;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ภาพรวมวันนี้', style: MText.headline),
              if (_data != null)
                Text(
                    r == null
                        ? 'ทุกรอบปีงบ'
                        : 'ปีงบ ${r['year']} · รอบที่ ${r['round']}',
                    style: MText.secondary),
            ],
          ),
        ),
        // ผู้บริหารมีปุ่มส่งใบลาบนเมนูล่างแล้ว
        if (_isAdmin && widget.access.can(2))
          FilledButton.icon(
            style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: () => widget.onGoTab(MobileTab.leave),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('ส่งใบลา'),
          ),
      ],
    );
  }

  Widget _error() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Column(
          children: [
            Text('โหลดข้อมูลไม่สำเร็จ', style: MText.title),
            const SizedBox(height: 4),
            Text('ตรวจอินเทอร์เน็ตแล้วลองใหม่', style: MText.secondary),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('ลองใหม่')),
          ],
        ),
      );

  // ── ตัวเลข 4 ช่อง ──
  Widget _tiles(LeaveOverview d) {
    Widget pair(Widget a, Widget b) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          ),
        );
    return Column(
      children: [
        pair(
          _tile('รออนุมัติ', d.pending.length, 'ใบ',
              Icons.hourglass_top_rounded,
              iconColor: MColors.onPendingSoft,
              waiting: d.pending.isNotEmpty,
              onTap: _isAdmin ? () => widget.onGoTab(MobileTab.approve) : null),
          _tile('อนุมัติแล้ว', d.approved, 'ใบ',
              Icons.check_circle_outline_rounded,
              iconColor: MColors.positive),
        ),
        const SizedBox(height: 12),
        pair(
          _tile('ลาป่วย', d.sick, 'ครั้ง', Icons.medical_services_outlined),
          _tile('ลากิจ', d.personal, 'ครั้ง', Icons.assignment_outlined),
        ),
      ],
    );
  }

  Widget _tile(String label, int value, String unit, IconData icon,
      {Color iconColor = MColors.accent,
      bool waiting = false,
      VoidCallback? onTap}) {
    final ink = waiting ? MColors.onPendingSoft : MColors.text;
    final soft = waiting ? MColors.onPendingSoft : MColors.textSecondary;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.card),
      side: const BorderSide(color: MColors.line),
    );
    return Material(
      color: waiting ? MColors.pendingSoft : MColors.card,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MText.style(13,
                            weight: FontWeight.w500, color: soft)),
                  ),
                  Icon(icon, size: 20, color: iconColor),
                ],
              ),
              const SizedBox(height: 8),
              Text.rich(TextSpan(children: [
                TextSpan(text: '$value', style: MText.figure(28, color: ink)),
                TextSpan(text: ' $unit', style: MText.style(13, color: soft)),
              ])),
            ],
          ),
        ),
      ),
    );
  }

  // ── งานอื่นที่ค้าง: แสดงเฉพาะเมื่อมี ──
  Widget _otherWork() {
    final rows = [
      if (_pendingTrips > 0 && widget.access.can(9))
        _workRow(Icons.business_center_outlined,
            'ไปราชการรออนุมัติ $_pendingTrips รายการ', () async {
          await openMobileMenu(
              context, mobileShortcuts.firstWhere((s) => s.menu == 9), widget.access);
          if (mounted) _load();
        }),
      if (_resets > 0)
        _workRow(Icons.lock_reset_rounded, 'คำขอลืมรหัสผ่าน $_resets คน',
            () async {
          await openPasswordResets(context);
          if (mounted) _load();
        }),
    ];
    return Column(children: [
      for (final r in rows)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: r),
    ]);
  }

  Widget _workRow(IconData icon, String label, VoidCallback onTap) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.control),
    );
    return Material(
      color: MColors.pendingSoft,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: MColors.onPendingSoft),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label,
                    style: MText.style(14,
                        weight: FontWeight.w500,
                        color: MColors.onPendingSoft)),
              ),
              const Icon(Icons.chevron_right_rounded,
                  size: 20, color: MColors.onPendingSoft),
            ],
          ),
        ),
      ),
    );
  }

  Widget _today(LeaveOverview d) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: mCardDecoration(),
        child: Row(
          children: [
            Expanded(child: Text('วันนี้', style: MText.label)),
            Text('ลา ${d.onLeaveToday} คน · ไปราชการ $_onTripToday คน',
                style: MText.figure(14,
                    weight: FontWeight.w400, color: MColors.textSecondary)),
          ],
        ),
      );

  // ── สัดส่วนการลา ──
  Widget _proportion(LeaveOverview d) {
    final parts = [
      ('ลาป่วย', d.sick, MColors.accent),
      ('ลากิจ', d.personal, MColors.accentLight),
      ('ลาคลอด', d.maternity, MColors.pending),
      if (d.other > 0) ('อื่น ๆ', d.other, MColors.textMuted),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: mCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text('สัดส่วนการลาทั้งโรงเรียน', style: MText.title)),
              Text('รวม ${d.total} ครั้ง',
                  style: MText.figure(13,
                      weight: FontWeight.w500, color: MColors.accent)),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 12,
              color: MColors.raised,
              child: Row(
                children: [
                  for (final (_, n, color) in parts)
                    if (n > 0)
                      Expanded(flex: n, child: ColoredBox(color: color, child: const SizedBox.expand())),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final (label, n, color) in parts)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            color: color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text('$label $n',
                        style: MText.figure(13,
                            weight: FontWeight.w400,
                            color: MColors.textSecondary)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── คิวรออนุมัติ ──
  Widget _queue(LeaveOverview d) {
    final more = d.pending.length - _queueSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('รายการรออนุมัติ',
            style: MText.style(20, weight: FontWeight.w600)),
        const SizedBox(height: 12),
        if (d.pending.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: mCardDecoration(),
            child: Text('ไม่มีใบลาค้าง', style: MText.secondary),
          )
        else
          for (final l in d.pending.take(_queueSize))
            Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _queueCard(l)),
        if (more > 0)
          OutlinedButton(
            onPressed: () => widget.onGoTab(MobileTab.approve),
            child: Text('ดูอีก $more ใบ'),
          ),
      ],
    );
  }

  Widget _queueCard(Map<String, dynamic> l) {
    final reason = (l['reason'] ?? '').toString().trim();
    final busy = _busyId == (l['requestId'] ?? '').toString();
    final locked = _busyId != null;
    return Material(
      color: MColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MRadius.card),
        side: const BorderSide(color: MColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: locked ? null : () => _openDetail(l),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text((l['fullName'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MText.title),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      size: 20, color: MColors.textMuted),
                ],
              ),
              Text(
                  '${l['leaveType']} · ${leaveRangeText(l)} (${FirebaseService.formatLeaveDayCount(l['totalDays'])} วัน)',
                  style: MText.secondary),
              if (reason.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: MColors.low,
                    borderRadius: BorderRadius.circular(MRadius.control),
                  ),
                  child: Text('เหตุผล: $reason',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MText.secondary),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: MColors.negative),
                      onPressed:
                          locked ? null : () => _decide(l, approve: false),
                      child: const Text('ไม่อนุมัติ'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed:
                          locked ? null : () => _decide(l, approve: true),
                      child: Text(busy ? 'กำลังบันทึก...' : 'อนุมัติ'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
