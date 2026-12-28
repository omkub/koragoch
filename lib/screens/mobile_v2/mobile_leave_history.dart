/// ประวัติการลาของแบบใหม่ (mobile_v2) และหน้าอนุมัติของแอดมิน
///
/// ค้นหา + รอบปีงบ → ชิปสถานะพร้อมจำนวน → การ์ดใบลา แตะเพื่อดูรายละเอียด
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/firebase_service.dart';
import 'leave_actions.dart';
import 'menu_access.dart';
import 'mobile_leave_detail.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_round_picker.dart';

class MobileLeaveHistory extends StatefulWidget {
  final MenuAccess access;
  final ValueChanged<Map<String, dynamic>> onEdit;

  /// เริ่มที่ใบลาทั้งโรงเรียน (ใช้กับแท็บอนุมัติของแอดมิน)
  final bool startAll;

  /// ตัวกรองสถานะตอนเปิดหน้า (null = ทั้งหมด)
  final LeaveStatusGroup? startFilter;

  /// ใบลาถูกอนุมัติ / แก้ / ลบ จากหน้ารายละเอียด
  final VoidCallback? onChanged;

  const MobileLeaveHistory({
    super.key,
    required this.access,
    required this.onEdit,
    this.startAll = false,
    this.startFilter,
    this.onChanged,
  });

  @override
  State<MobileLeaveHistory> createState() => _MobileLeaveHistoryState();
}

class _MobileLeaveHistoryState extends State<MobileLeaveHistory> {
  final _service = FirebaseService();

  bool _canViewAll = false;
  bool _showAll = false;
  late LeaveStatusGroup? _filter = widget.startFilter;
  final _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _rounds = [];
  Map<String, dynamic>? _round;

  List<Map<String, dynamic>> _leaves = [];
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  String? _error;

  String get _myName => widget.access.currentUser.trim();
  VoidCallback? _stopLive;

  @override
  void initState() {
    super.initState();
    _init();
    _stopLive = _service.onLeavesChanged(() => _load(quiet: true));
  }

  @override
  void dispose() {
    _stopLive?.call();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final results = await Future.wait<Object?>([
      _service.canViewAllLeaves().catchError((_) => false),
      _service.getFiscalRounds().catchError((_) => <Map<String, dynamic>>[]),
      _service.getActiveFiscalRound().catchError((_) => null),
      _service.getUsersFromSupabase().catchError((_) => <Map<String, dynamic>>[]),
    ]);
    if (!mounted) return;
    final rounds = (results[1] as List).cast<Map<String, dynamic>>();
    final active = results[2] as Map<String, dynamic>?;
    setState(() {
      _canViewAll = results[0] as bool;
      _showAll = _canViewAll && widget.startAll;
      _rounds = rounds;
      _round = active == null
          ? (rounds.isNotEmpty ? rounds.first : null)
          : rounds.firstWhere(
              (r) => r['id'] == active['id'],
              orElse: () => rounds.isNotEmpty ? rounds.first : {},
            );
      if (_round?.isEmpty ?? false) _round = null;
      // หน้าอนุมัติเริ่มที่ทุกรอบ ไม่ให้ใบค้างของรอบอื่นหลุดสายตา
      if (_showAll && widget.startAll) _round = null;
      _users = (results[3] as List).cast<Map<String, dynamic>>();
    });
    await _load();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final leaves = _showAll
          ? await _service.getLeaveRequestsFromSupabase(throwOnError: true)
          : await _service.getMyLeaveRequestsFromSupabase(_myName);
      if (!mounted) return;
      setState(() {
        _leaves = leaves;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  bool _inRound(Map<String, dynamic> l) {
    final round = _round;
    return round == null ||
        FirebaseService.isDateInRange(
            (l['startDate'] ?? '').toString(),
            (round['startDate'] ?? '').toString(),
            (round['endDate'] ?? '').toString());
  }

  List<Map<String, dynamic>> get _visible {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _leaves.where((l) {
      if (!_inRound(l)) return false;
      if (_filter != null && LeaveStatus.group(LeaveStatus.of(l)) != _filter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${_showAll ? l['fullName'] : ''} ${l['leaveType']} ${l['reason']}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  Future<void> _openDetail(Map<String, dynamic> leave) async {
    HapticFeedback.lightImpact();
    final changed = await Navigator.of(context).push<bool>(CupertinoPageRoute(
      builder: (_) => MobileLeaveDetail(
        leave: leave,
        access: widget.access,
        allUsers: _users,
        allLeaves: _leaves,
        onEdit: widget.onEdit,
      ),
    ));
    if (changed != true) return;
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _pickRound() async {
    final picked = await pickRound(context,
        rounds: _rounds, current: _round, allowAll: true);
    if (picked != null && mounted) setState(() => _round = picked.round);
  }

  void _setScope(bool all) {
    if (_showAll == all) return;
    HapticFeedback.selectionClick();
    setState(() => _showAll = all);
    _load();
  }

  bool get _filtered =>
      _searchCtrl.text.trim().isNotEmpty || _filter != null || _round != null;

  void _clearFilters() => setState(() {
        _searchCtrl.clear();
        _filter = null;
        _round = null;
      });

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final inRound = _leaves.where(_inRound).toList();
    int count(LeaveStatusGroup? g) => g == null
        ? inRound.length
        : inRound
            .where((l) => LeaveStatus.group(LeaveStatus.of(l)) == g)
            .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_canViewAll)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: MColors.raised,
                borderRadius: BorderRadius.circular(MRadius.control),
              ),
              child: Row(children: [
                _scope('ใบลาของฉัน', false),
                _scope('ทั้งโรงเรียน', true),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            controller: _searchCtrl,
            style: MText.body,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              hintText: _showAll
                  ? 'ค้นหาชื่อ ประเภท หรือเหตุผล'
                  : 'ค้นหาประเภท หรือเหตุผล',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'ล้างคำค้นหา',
                      onPressed: () => setState(_searchCtrl.clear),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              _chip('ทั้งหมด', count(null), null),
              _chip('รอพิจารณา', count(LeaveStatusGroup.pending),
                  LeaveStatusGroup.pending),
              _chip('อนุมัติแล้ว', count(LeaveStatusGroup.approved),
                  LeaveStatusGroup.approved),
              _chip('ไม่อนุมัติ', count(LeaveStatusGroup.returned),
                  LeaveStatusGroup.returned),
            ],
          ),
        ),
        Expanded(child: _list(visible)),
      ],
    );
  }

  Widget _list(List<Map<String, dynamic>> visible) {
    if (_loading && _leaves.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('โหลดใบลาไม่สำเร็จ', style: MText.title),
            const SizedBox(height: 4),
            Text('ตรวจอินเทอร์เน็ตแล้วลองใหม่', style: MText.secondary),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('ลองใหม่')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        // แถวแรก = รอบปีงบ แถวถัดไป = ใบลา (หรือข้อความว่าง)
        itemCount: visible.isEmpty ? 2 : visible.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i == 0) return _roundRow(visible.length);
          return visible.isEmpty ? _empty() : _buildLeaveCard(visible[i - 1]);
        },
      ),
    );
  }

  Widget _roundRow(int n) => Row(
        children: [
          Expanded(child: Text('$n ใบ', style: MText.secondary)),
          TextButton.icon(
            onPressed: _pickRound,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.expand_more_rounded, size: 18),
            label: Text(roundName(_round)),
          ),
        ],
      );

  Widget _empty() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Text(_leaves.isEmpty ? 'ยังไม่มีใบลา' : 'ไม่มีใบลาตามที่เลือก',
                style: MText.title),
            if (_leaves.isNotEmpty && _filtered) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: _clearFilters,
                  child: const Text('ดูใบลาทั้งหมด')),
            ],
          ],
        ),
      );

  Widget _scope(String label, bool all) {
    final on = _showAll == all;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _setScope(all),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? MColors.card : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border:
                  Border.all(color: on ? MColors.line : Colors.transparent),
            ),
            child: Text(label,
                style: MText.label.copyWith(
                    color: on ? MColors.accent : MColors.textSecondary)),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, int count, LeaveStatusGroup? group) {
    final on = _filter == group;
    final color = on ? Colors.white : MColors.textSecondary;
    final shape =
        StadiumBorder(side: BorderSide(color: on ? MColors.accent : MColors.line));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? MColors.accent : MColors.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _filter = group);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text('$label $count',
                  style: MText.figure(13,
                      weight: FontWeight.w500, color: color)),
            ),
          ),
        ),
      ),
    );
  }

  /// การ์ดใบลาหนึ่งใบ: ประเภท + จำนวนวัน · ช่วงวันที่ · ตรายางสถานะ
  Widget _buildLeaveCard(Map<String, dynamic> l) {
    final status = LeaveStatus.of(l);
    final type = (l['leaveType'] ?? '').toString();
    final name = (l['fullName'] ?? '').toString();
    final days =
        FirebaseService.formatLeaveDayCount(l['totalDays'] ?? l['days'] ?? 1);
    final reason = (l['reason'] ?? '').toString().trim();
    final range = leaveRangeText(l);

    return Material(
      color: MColors.card,
      borderRadius: BorderRadius.circular(MRadius.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(MRadius.card),
        onTap: () => _openDetail(l),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MRadius.card),
            border: Border.all(color: MColors.line),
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
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(
                                text: type,
                                style: MText.label.copyWith(fontSize: 14)),
                            TextSpan(
                                text: '  $days วัน',
                                style: MText.figure(13,
                                    color: MColors.textSecondary,
                                    weight: FontWeight.w400)),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(range, style: MText.secondary),
                        if (_showAll && name.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MText.meta),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  LeaveStatus.stamp(status),
                ],
              ),
              if (reason.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MText.meta),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
