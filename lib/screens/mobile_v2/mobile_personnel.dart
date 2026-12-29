/// บุคลากรตามกลุ่มสาระ + ทำเนียบผู้บริหาร (เมนู 5)
/// แสดงเฉพาะข้อมูลชุดเดียวกับหน้าเดิม — ไม่แสดงเบอร์โทร / อีเมล
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../services/official_trip_service.dart';
import '../../utils/admin_position.dart';
import '../../utils/profile_image.dart';
import '../../utils/staff_status.dart';
import '../../utils/teacher_sort.dart';
import 'mobile_pages.dart';
import 'personnel_data.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_load_error.dart';
import 'widgets/m_person_card.dart';
import 'widgets/m_pick_sheet.dart';
import 'widgets/m_search_field.dart';

class MobilePersonnel extends StatelessWidget {
  const MobilePersonnel({super.key});

  @override
  Widget build(BuildContext context) =>
      Theme(data: buildMobileTheme(), child: const _Personnel());
}

class _Personnel extends StatefulWidget {
  const _Personnel();

  @override
  State<_Personnel> createState() => _PersonnelState();
}

class _PersonnelState extends State<_Personnel> {
  final _search = TextEditingController();
  List<Person>? _people;
  bool _failed = false;

  /// '' = ทุกกลุ่มสาระ
  String _group = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final users = (await fetchPeople()).where(StaffStatus.isListed);
      if (!mounted) return;
      setState(() {
        _people = realPeople(users);
        _failed = false;
        // กลุ่มที่เลือกไว้ไม่มีคนแล้วหลังโหลดใหม่ → กลับไปทุกกลุ่ม
        if (!_people!.any((u) => groupOf(u) == _group)) _group = '';
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _pickGroup() async {
    final all = groupPeople(_people!);
    final picked = await showMPicker(context,
        title: 'เลือกกลุ่มสาระ',
        current: _group,
        options: [
          (value: '', label: 'ทุกกลุ่มสาระ (${_people!.length})'),
          for (final e in all.entries)
            (value: e.key, label: '${e.key} (${e.value.length})'),
        ]);
    if (picked != null && mounted) setState(() => _group = picked);
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    if (people == null) {
      return _failed
          ? MLoadError(onRetry: () {
              setState(() => _failed = false);
              _load();
            })
          : const Center(child: CircularProgressIndicator());
    }
    final groups = groupPeople(people, group: _group, query: _search.text);
    final count = groups.values.fold(0, (n, g) => n + g.length);
    // หัวข้อกลุ่ม (String) สลับกับคน (Map) — สร้างเฉพาะแถวที่เห็น
    final rows = <Object>[
      for (final e in groups.entries) ...[e.key, ...e.value]
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: MSearchField(
              controller: _search,
              hint: 'ค้นหาชื่อ หรือตำแหน่ง',
              onChanged: () => setState(() {})),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: MPickerButton(
              label: _group.isEmpty ? 'ทุกกลุ่มสาระ' : _group,
              onTap: _pickGroup),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(children: [
            Expanded(child: Text('$count คน', style: MText.secondary)),
            TextButton(
              onPressed: () => Navigator.of(context).push(CupertinoPageRoute(
                  builder: (_) => Theme(
                      data: buildMobileTheme(),
                      child: const MobileSubPage(
                          title: 'ทำเนียบผู้บริหาร', child: MobileRoster())))),
              child: const Text('ทำเนียบผู้บริหาร'),
            ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: rows.isEmpty
                ? ListView(children: [
                    const SizedBox(height: 48),
                    Text(
                        people.isEmpty
                            ? 'ยังไม่มีรายชื่อบุคลากร'
                            : 'ไม่พบคนที่ค้นหา',
                        textAlign: TextAlign.center,
                        style: MText.title),
                  ])
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    itemCount: rows.length,
                    itemBuilder: (_, i) => switch (rows[i]) {
                      final String g => Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                          child: MobileSectionHeader(
                              title: g,
                              trailingText: '${groups[g]!.length} คน'),
                        ),
                      final Object u => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _card(u as Person),
                        ),
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _card(Person u) => MPersonCard(
        name: _nameOf(u),
        imageUrl: u['profileImage'],
        details: [
          adminRoleOf(u),
          [positionOf(u), academicLabel(u)]
              .where((s) => s.isNotEmpty)
              .join(' · '),
        ],
        onTap: () => showPersonDetail(context, u),
      );
}

String _nameOf(Person u) {
  final n = (u['fullName'] ?? '').toString().trim();
  return n.isEmpty ? 'ไม่ระบุชื่อ' : n;
}

/// รายละเอียดของคนหนึ่งคน — แผ่นจากล่างจอ
Future<void> showPersonDetail(BuildContext context, Person u) {
  Widget field(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 112, child: Text(label, style: MText.secondary)),
          Expanded(
              child: Text(value.isEmpty ? '-' : value, style: MText.label)),
        ]),
      );
  final history = AdminPosition.historyOf(u).reversed.toList();
  final name = _nameOf(u);
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: MColors.card,
    builder: (_) => Theme(
      data: buildMobileTheme(),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ProfileAvatar(
                  imageUrl: u['profileImage'],
                  name: name,
                  size: 88,
                  backgroundColor: MColors.accentSoft,
                  foregroundColor: MColors.accent,
                ),
              ),
              const SizedBox(height: 12),
              Text(name,
                  textAlign: TextAlign.center,
                  style: MText.style(20, weight: FontWeight.w600)),
              const SizedBox(height: 12),
              field('ตำแหน่ง', positionOf(u)),
              field('วิทยฐานะ', academicLabel(u)),
              field('กลุ่มสาระ', groupOf(u)),
              field('ตำแหน่งบริหาร', adminRoleOf(u)),
              if (history.isNotEmpty) ...[
                const Divider(height: 24),
                Text('ประวัติตำแหน่งบริหาร', style: MText.section),
                for (final p in history)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.role, style: MText.body),
                        Text(periodText(p), style: MText.secondary),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// ทำเนียบผู้บริหาร: ใครดำรงตำแหน่งบริหารอะไร ในปีงบไหน
class MobileRoster extends StatefulWidget {
  const MobileRoster({super.key});

  @override
  State<MobileRoster> createState() => _MobileRosterState();
}

class _MobileRosterState extends State<MobileRoster> {
  final int _thisYear = OfficialTripService.fiscalYearOf(DateTime.now());
  late int _year = _thisYear;

  /// รวมคนที่พ้นสภาพแล้ว — ผู้บริหารปีก่อนๆ จะได้ไม่หาย
  late Future<List<Person>> _users = fetchPeople();

  Future<void> _pickYear() async {
    final y = await showMPicker(context,
        title: 'เลือกปีงบประมาณ',
        current: _year,
        options: [
          for (var y = _thisYear; y > _thisYear - 6; y--)
            (value: y, label: 'ปีงบ $y'),
        ]);
    if (y != null && mounted) setState(() => _year = y);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _users,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return MLoadError(
                onRetry: () => setState(
                    () => _users = fetchPeople()));
          }
          final roster = rosterFor(snap.data!, _year);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              MPickerButton(label: 'ปีงบ $_year', onTap: _pickYear),
              const SizedBox(height: 16),
              if (roster.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text('ไม่มีประวัติตำแหน่งบริหารในปีงบ $_year',
                      textAlign: TextAlign.center, style: MText.title),
                ),
              for (final e in roster.entries) ...[
                MobileSectionHeader(title: e.key),
                for (final p in e.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: MPersonCard(
                      name: p.name,
                      imageUrl: p.image,
                      details: [p.period.isEmpty ? 'ตลอดปีงบ' : p.period],
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ],
          );
        },
      );
}
