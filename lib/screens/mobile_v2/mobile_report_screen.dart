/// หน้า "รายงานสรุปการลา" ของแบบใหม่ (mobile_v2)
///
/// รอบปีงบ + ส่งออก PDF / Excel → ค้นหา → การ์ดรายคน (ไม่ต้องเลื่อนตารางแนวนอน)
library;

import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import '../../services/official_trip_service.dart';
import '../../utils/web_platform.dart' as platform;
import '../../widgets/leave_form_data.dart';
import 'leave_report.dart';
import 'report_export.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_round_picker.dart';

class MobileReportScreen extends StatefulWidget {
  final String currentUser;

  /// เปลี่ยนค่า = มีใบลาเปลี่ยนจากหน้าอื่น ให้โหลดใหม่
  final int version;

  const MobileReportScreen(
      {super.key, required this.currentUser, this.version = 0});

  @override
  State<MobileReportScreen> createState() => _MobileReportScreenState();
}

class _MobileReportScreenState extends State<MobileReportScreen> {
  final _service = FirebaseService();
  final _tripService = OfficialTripService();
  final _search = TextEditingController();

  bool _canViewAll = false;
  List<Map<String, dynamic>> _teachers = [];
  List<Map<String, dynamic>> _leaves = [];
  List<Map<String, dynamic>> _rounds = [];

  /// null = โหลดไม่ได้
  List<Map<String, dynamic>>? _trips;
  Map<String, dynamic>? _round;

  List<LeaveReportRow> _rows = [];
  bool _loading = true;
  bool _failed = false;
  VoidCallback? _stopLive;

  @override
  void initState() {
    super.initState();
    _load();
    _stopLive = _service.onLeavesChanged(_load);
  }

  @override
  void didUpdateWidget(MobileReportScreen old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  @override
  void dispose() {
    _stopLive?.call();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object?>([
        _service.canViewAllLeaves(),
        _service.getUsersFromSupabase(),
        _service.getLeaveRequestsFromSupabase(throwOnError: true),
        _service.getFiscalRounds(),
        _service.getActiveFiscalRound(),
      ]);
      final rounds = results[3] as List<Map<String, dynamic>>;
      final trips = await _loadTrips(rounds);
      if (!mounted) return;
      final wanted = (_round ?? results[4] as Map<String, dynamic>?)?['id'];
      setState(() {
        _canViewAll = results[0] as bool;
        _teachers = results[1] as List<Map<String, dynamic>>;
        _leaves = results[2] as List<Map<String, dynamic>>;
        _rounds = rounds;
        _trips = trips;
        _round = rounds.where((r) => r['id'] == wanted).firstOrNull ??
            rounds.firstOrNull;
        // ได้ใบลาแต่ไม่ได้ทะเบียน = เน็ตหลุดกลางทาง อย่าแสดงรายงานที่ขาดคน
        _failed = _canViewAll && _teachers.isEmpty;
        _loading = false;
        _rebuildRows();
      });
    } catch (e) {
      debugPrint('โหลดรายงานไม่สำเร็จ: $e');
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  /// ไปราชการครอบทุกรอบครั้งเดียว เปลี่ยนรอบแล้วไม่ต้องโหลดใหม่
  Future<List<Map<String, dynamic>>?> _loadTrips(
      List<Map<String, dynamic>> rounds) async {
    final days = [
      for (final r in rounds) ...[
        LeaveFormData.parseDate(r['startDate']),
        LeaveFormData.parseDate(r['endDate']),
      ]
    ].whereType<DateTime>().toList()
      ..sort();
    if (days.isEmpty) return null;
    try {
      return await _tripService.getTrips(from: days.first, to: days.last);
    } catch (e) {
      debugPrint('โหลดไปราชการไม่สำเร็จ: $e');
      return null;
    }
  }

  void _rebuildRows() {
    final round = _round;
    _rows = round == null
        ? []
        : buildLeaveReport(
            teachers: _teachers,
            leaves: _leaves,
            trips: _trips,
            round: round,
            today: DateTime.now(),
            onlyName: _canViewAll ? null : widget.currentUser.trim(),
          );
  }

  Future<void> _pickRound() async {
    final picked =
        await pickRound(context, rounds: _rounds, current: _round);
    if (picked == null || !mounted) return;
    setState(() {
      _round = picked.round;
      _rebuildRows();
    });
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // ส่งออกครบทุกคนเสมอ ไม่ขึ้นกับคำค้นหา — ต้องเปิดหน้าต่างทันทีที่แตะ
  // (มี await คั่น เบราว์เซอร์มือถือจะบล็อก)
  void _exportPdf() {
    if (!platform.openHtmlInNewTab(buildReportHtml(_rows, _round!))) {
      _toast('เบราว์เซอร์บล็อกหน้าต่าง PDF กรุณาอนุญาต pop-up');
    }
  }

  void _exportExcel() {
    final ok = platform.downloadBytes(buildReportXlsx(_rows, _round!),
        reportFileName(_round!), reportXlsxMime);
    _toast(ok ? 'ดาวน์โหลดไฟล์ Excel แล้ว' : 'ดาวน์โหลดไฟล์ได้เฉพาะบนเว็บ');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return _message('โหลดรายงานไม่สำเร็จ', 'ตรวจอินเทอร์เน็ตแล้วลองใหม่',
          retry: true);
    }
    final round = _round;
    if (round == null) {
      return _message('ยังไม่มีรอบปีงบประมาณ',
          'ผู้ดูแลระบบเพิ่มรอบได้ที่ app PC เมนูจัดการระบบ');
    }

    final query = _search.text.trim();
    final visible = _rows.where((r) => r.matches(query)).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        itemCount: visible.isEmpty ? 2 : visible.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i == 0) return _top(round, visible.length, query);
          if (visible.isEmpty) return _noMatch();
          return _ReportCard(visible[i - 1]);
        },
      ),
    );
  }

  Widget _top(Map<String, dynamic> round, int count, String query) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            onPressed: _pickRound,
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16)),
            child: Row(children: [
              Expanded(
                child: Text(
                    'ปีงบ ${round['year']} · รอบที่ ${round['round']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              const Icon(Icons.expand_more_rounded, size: 20),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('PDF'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _exportExcel,
                icon: const Icon(Icons.table_view_outlined, size: 18),
                label: const Text('Excel'),
              ),
            ),
          ]),
          if (_canViewAll) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              style: MText.body,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'ค้นหาชื่อ หรือกลุ่มสาระ',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'ล้างคำค้นหา',
                        onPressed: () => setState(_search.clear),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
              query.isEmpty
                  ? '$count คน · นับเฉพาะใบที่อนุมัติแล้ว'
                  : 'พบ $count คน · ไฟล์ที่ส่งออกมีครบทุกคน',
              style: MText.secondary),
        ],
      );

  Widget _noMatch() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(children: [
          Text(_rows.isEmpty ? 'ยังไม่มีรายชื่อในรอบนี้' : 'ไม่พบรายชื่อที่ค้นหา',
              style: MText.title),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            OutlinedButton(
                onPressed: () => setState(_search.clear),
                child: const Text('ดูทั้งหมด')),
          ],
        ]),
      );

  Widget _message(String title, String text, {bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: MText.title),
            const SizedBox(height: 4),
            Text(text, textAlign: TextAlign.center, style: MText.secondary),
            if (retry) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() => _loading = true);
                  _load();
                },
                child: const Text('ลองใหม่'),
              ),
            ],
          ]),
        ),
      );
}

/// การ์ดหนึ่งคน: ชื่อ + ยอดรวม แล้วแยกประเภท 4 ช่อง (วัน / ครั้ง)
class _ReportCard extends StatelessWidget {
  final LeaveReportRow row;
  const _ReportCard(this.row);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: mCardDecoration(),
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
                    Text(row.name, style: MText.title),
                    const SizedBox(height: 2),
                    Text(row.subtitle, style: MText.secondary),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: row.totalTimes == 0
                      ? MColors.raised
                      : MColors.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('รวม ${formatCount(row.totalDays)} วัน',
                    style: MText.figure(12, color: MColors.onAccentSoft)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(children: [
            _cell('ป่วย', row.sick),
            const SizedBox(width: 4),
            _cell('กิจ', row.personal),
            const SizedBox(width: 4),
            _cell('คลอด', row.maternity),
            const SizedBox(width: 4),
            _cell('ราชการ', row.trips),
          ]),
          if (row.other.times > 0) ...[
            const SizedBox(height: 8),
            Text(
                'ลาประเภทอื่น ${row.other.times} ครั้ง '
                '${formatCount(row.other.days)} วัน (ไม่รวมในยอด)',
                style: MText.meta),
          ],
        ],
      ),
    );
  }

  Widget _cell(String label, LeaveTally? v) {
    final used = v != null && v.times > 0;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: MColors.low,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(children: [
          Text(label, maxLines: 1, style: MText.meta),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(v == null ? '–' : '${formatCount(v.days)} วัน',
                style: MText.figure(16,
                    color: used ? MColors.text : MColors.textMuted,
                    weight: used ? FontWeight.w600 : FontWeight.w400)),
          ),
          Text(v == null ? 'โหลดไม่ได้' : '${v.times} ครั้ง',
              maxLines: 1, style: MText.meta),
        ]),
      ),
    );
  }
}
