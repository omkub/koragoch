/// รายชื่อผู้ใช้งาน: ค้นหา กรองคนพ้นสภาพ / คนแจ้งลืมรหัสผ่าน
library;

import 'package:flutter/material.dart';

import '../../services/firebase_service.dart';
import '../../utils/school_info.dart';
import '../../utils/staff_status.dart';
import 'personnel_data.dart';
import 'theme/m_tokens.dart';
import 'user_list_data.dart';
import 'widgets/m_filter_chips.dart';
import 'widgets/m_load_error.dart';
import 'widgets/m_person_card.dart';
import 'widgets/m_search_field.dart';

/// เปิดเมนูของคนที่แตะ · [resetRequest] = คำขอลืมรหัสผ่านที่ค้างอยู่ (ถ้ามี)
/// คืน true เมื่อมีการแก้ข้อมูล (รายชื่อจะโหลดใหม่)
typedef OpenUser = Future<bool> Function(
    BuildContext context, Person user, Person? resetRequest);

class MobileUserList extends StatelessWidget {
  final OpenUser onUser;
  final Future<bool> Function(BuildContext context) onAdd;

  const MobileUserList({super.key, required this.onUser, required this.onAdd});

  @override
  Widget build(BuildContext context) => Theme(
      data: buildMobileTheme(), child: _UserList(onUser: onUser, onAdd: onAdd));
}

class _UserList extends StatefulWidget {
  final OpenUser onUser;
  final Future<bool> Function(BuildContext context) onAdd;
  const _UserList({required this.onUser, required this.onAdd});

  @override
  State<_UserList> createState() => _UserListState();
}

class _UserListState extends State<_UserList> {
  final _service = FirebaseService();
  final _search = TextEditingController();
  List<Person>? _users;
  bool _failed = false;
  Map<String, Person> _resets = {};
  UserFilter _filter = UserFilter.active;
  late final VoidCallback _stopLive;

  @override
  void initState() {
    super.initState();
    _load();
    // แจ้งลืมรหัสเข้ามา → ขึ้นบนสุดเองไม่ต้องดึงรายชื่อใหม่
    _stopLive = _service.onPasswordResetRequestsChanged(_loadResets);
  }

  @override
  void dispose() {
    _stopLive();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final resets = _loadResets();
    try {
      final all = await fetchPeople();
      if (!mounted) return;
      setState(() {
        _users = schoolUsers(all, superAdmin: SchoolInfo.isSuperAdmin);
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (_users == null) {
        setState(() => _failed = true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('โหลดรายชื่อใหม่ไม่สำเร็จ แสดงข้อมูลเดิมอยู่')));
      }
    }
    await resets;
  }

  Future<void> _loadResets() async {
    final rows = await _service.getPendingResetsFromSupabase();
    if (!mounted) return;
    setState(() =>
        _resets = {for (final r in rows) (r['id_user'] ?? '').toString(): r});
  }

  Future<void> _then(Future<bool> action) async {
    if (await action && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    if (users == null) {
      return _failed
          ? MLoadError(onRetry: () {
              setState(() => _failed = false);
              _load();
            })
          : const Center(child: CircularProgressIndicator());
    }
    final waiting = _resets.keys.toSet();
    final active = users.where(StaffStatus.isActive).length;
    final asking = users.where((u) => waiting.contains(userKey(u))).length;
    // อนุมัติครบแล้ว ปุ่มกรองหายไป → กลับไปรายชื่อปกติ
    final filter = _filter == UserFilter.reset && asking == 0
        ? UserFilter.active
        : _filter;
    final visible = visibleUsers(users,
        filter: filter, waiting: waiting, query: _search.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: MSearchField(
              controller: _search,
              hint: 'ค้นหาชื่อ หรือชื่อผู้ใช้',
              onChanged: () => setState(() {})),
        ),
        MFilterChips(
          current: filter,
          onChanged: (f) => setState(() => _filter = f),
          items: [
            (value: UserFilter.active, label: 'ปฏิบัติงาน', count: active),
            if (asking > 0)
              (value: UserFilter.reset, label: 'แจ้งลืมรหัส', count: asking),
            (
              value: UserFilter.inactive,
              label: 'พ้นสภาพ',
              count: users.length - active
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Expanded(
                child: Text('${visible.length} คน', style: MText.secondary)),
            FilledButton.icon(
              onPressed: () => _then(widget.onAdd(context)),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('เพิ่มผู้ใช้'),
            ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: visible.isEmpty
                ? ListView(children: [
                    const SizedBox(height: 48),
                    Text(
                        _search.text.trim().isNotEmpty
                            ? 'ไม่พบคนที่ค้นหา'
                            : filter == UserFilter.inactive
                                ? 'ไม่มีคนพ้นสภาพ'
                                : 'ยังไม่มีผู้ใช้งาน',
                        textAlign: TextAlign.center,
                        style: MText.title),
                  ])
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    itemCount: visible.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _card(visible[i]),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _card(Person u) {
    final request = _resets[userKey(u)];
    final scheduled = leaveScheduled(u);
    final name = (u['fullName'] ?? u['name'] ?? '').toString().trim();
    return MPersonCard(
      name: name.isEmpty ? 'ไม่ระบุชื่อ' : name,
      imageUrl: u['profileImage'],
      details: [
        [(u['username'] ?? '').toString(), userRoleOf(u), groupOf(u)]
            .where((s) => s.trim().isNotEmpty && s != '-')
            .join(' · '),
        if (!scheduled) employmentText(u),
      ],
      badge: request == null && !scheduled
          ? null
          : Wrap(spacing: 6, runSpacing: 4, children: [
              if (request != null)
                const MStatusPill('แจ้งลืมรหัสผ่าน', tone: MTone.pending),
              if (scheduled)
                MStatusPill(employmentText(u), tone: MTone.pending),
            ]),
      onTap: () => _then(widget.onUser(context, u, request)),
    );
  }
}
