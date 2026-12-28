/// กระดิ่งแจ้งเตือนของแบบใหม่ — ข้อมูลชุดเดียวกับ widgets/notification_bell.dart
/// (ตาราง AppNotifications แบบ realtime) แต่แสดงเป็นแผ่นเลื่อนขึ้นจากล่าง
/// แยกไฟล์เพราะตัวเดิมใช้อยู่ใน app PC และมือถือแบบเดิม
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme/m_tokens.dart';

class MobileBell extends StatefulWidget {
  /// กดแจ้งเตือนใบลา → ไปหน้าใบลา
  final VoidCallback onOpenLeaves;

  const MobileBell({super.key, required this.onOpenLeaves});

  @override
  State<MobileBell> createState() => _MobileBellState();
}

class _MobileBellState extends State<MobileBell> {
  static const _limit = 50;

  SupabaseClient get _client => Supabase.instance.client;

  int? _myId;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  int? _latestSeenId; // กันเด้งข้อความซ้ำ / ไม่เด้งของเก่าตอนเปิด app

  /// แผ่นแจ้งเตือนที่เปิดอยู่ฟังค่านี้ด้วย รายการใหม่จึงขึ้นทันที
  final _list = ValueNotifier<List<Map<String, dynamic>>>(const []);
  List<Map<String, dynamic>> get _items => _list.value;
  int get _unread => _items.where((n) => n['read_at'] == null).length;

  void _set(List<Map<String, dynamic>> items) {
    if (mounted) setState(() => _list.value = items);
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _list.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final cached = prefs.getString('userFullDataJson');
      final raw = cached == null ? null : (jsonDecode(cached) as Map)['id_user'];
      _myId = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    } catch (_) {}
    if (_myId == null || !mounted) return;
    setState(() {});

    _sub = _client
        .from('AppNotifications')
        .stream(primaryKey: ['id_notification'])
        .eq('recipient_id', _myId!)
        .order('createdAt')
        .limit(_limit)
        .listen(_onData, onError: (Object e) {
      debugPrint('⚠️  ฟังแจ้งเตือนไม่สำเร็จ: $e');
    });
  }

  void _onData(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final sorted = [...rows]
      ..sort((a, b) => (b['id_notification'] as int)
          .compareTo(a['id_notification'] as int));
    final newest = sorted.isEmpty ? null : sorted.first['id_notification'] as int;

    // ไม่ใช่รอบแรก + มีแจ้งเตือนใหม่ที่ยังไม่อ่าน → เด้งข้อความ
    if (_latestSeenId != null && newest != null && newest > _latestSeenId!) {
      final fresh = sorted.where((n) =>
          (n['id_notification'] as int) > _latestSeenId! && n['read_at'] == null);
      if (fresh.isNotEmpty) _toast(fresh.first, fresh.length);
    }
    _latestSeenId = newest ?? _latestSeenId ?? 0;
    _set(sorted);
  }

  void _toast(Map<String, dynamic> n, int count) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(count > 1
          ? '${n['title']} และอีก ${count - 1} รายการ'
          : n['title'].toString()),
      action: SnackBarAction(
          label: 'ดู', textColor: MColors.accentLight, onPressed: _openSheet),
    ));
  }

  Future<void> _markRead(Iterable<int> ids) async {
    if (ids.isEmpty) return;
    final now = DateTime.now().toUtc().toIso8601String();
    // อัปเดตบนจอทันที ไม่ต้องรอ realtime
    _set([
      for (final n in _items)
        ids.contains(n['id_notification']) && n['read_at'] == null
            ? {...n, 'read_at': now}
            : n
    ]);
    try {
      await _client
          .from('AppNotifications')
          .update({'read_at': now})
          .inFilter('id_notification', ids.toList())
          .isFilter('read_at', null);
    } catch (e) {
      debugPrint('⚠️  บันทึกว่าอ่านแล้วไม่สำเร็จ: $e');
    }
  }

  Future<void> _clearRead() async {
    _set(_items.where((n) => n['read_at'] == null).toList());
    try {
      await _client
          .from('AppNotifications')
          .delete()
          .eq('recipient_id', _myId!)
          .not('read_at', 'is', null);
    } catch (e) {
      debugPrint('⚠️  ลบแจ้งเตือนไม่สำเร็จ: $e');
    }
  }

  void _openSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75),
      builder: (ctx) => SafeArea(
        child: ValueListenableBuilder(
          valueListenable: _list,
          builder: (ctx, items, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: Text('การแจ้งเตือน',
                        style: MText.style(20, weight: FontWeight.w600)),
                  ),
                  if (_unread > 0)
                    TextButton(
                      onPressed: () => _markRead(items
                          .where((n) => n['read_at'] == null)
                          .map((n) => n['id_notification'] as int)
                          .toList()),
                      child: const Text('อ่านทั้งหมด'),
                    ),
                  if (items.any((n) => n['read_at'] != null))
                    TextButton(
                        onPressed: _clearRead,
                        child: const Text('ล้างที่อ่านแล้ว')),
                ]),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 48),
                  child: Text('ยังไม่มีแจ้งเตือน', style: MText.secondary),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _row(ctx, items[i]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext sheet, Map<String, dynamic> n) {
    final unread = n['read_at'] == null;
    final body = (n['body'] ?? '').toString();
    final (bg, fg) = !unread
        ? (MColors.low, MColors.textSecondary)
        : switch (n['type']) {
            'leave_approved' => (MColors.positiveSoft, MColors.onPositiveSoft),
            'leave_returned' => (MColors.negativeSoft, MColors.onNegativeSoft),
            _ => (MColors.pendingSoft, MColors.onPendingSoft),
          };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(MRadius.control),
      child: InkWell(
        borderRadius: BorderRadius.circular(MRadius.control),
        onTap: () {
          _markRead([n['id_notification'] as int]);
          Navigator.pop(sheet);
          if (n['ref_table'] == 'Leaves') widget.onOpenLeaves();
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_iconFor(n['type']), size: 20, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n['title'].toString(),
                        style: MText.style(14,
                            weight:
                                unread ? FontWeight.w600 : FontWeight.w500,
                            color: fg)),
                    if (body.isNotEmpty)
                      Text(body, style: MText.style(12, color: fg)),
                    Text(_ago(n['createdAt']),
                        style: MText.style(12, color: fg)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(dynamic type) => switch (type) {
        'leave_approved' => Icons.check_circle_rounded,
        'leave_returned' => Icons.undo_rounded,
        _ => Icons.event_note_rounded,
      };

  static String _ago(dynamic iso) {
    final t = DateTime.tryParse(iso?.toString() ?? '')?.toLocal();
    if (t == null) return '';
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return 'เมื่อสักครู่';
    if (diff.inHours < 1) return '${diff.inMinutes} นาทีที่แล้ว';
    if (diff.inDays < 1) return '${diff.inHours} ชั่วโมงที่แล้ว';
    if (diff.inDays < 7) return '${diff.inDays} วันที่แล้ว';
    return '${t.day}/${t.month}/${t.year + 543}';
  }

  @override
  Widget build(BuildContext context) {
    if (_myId == null) return const SizedBox(width: 40, height: 40);
    final unread = _unread;
    return IconButton(
      tooltip: unread > 0 ? 'แจ้งเตือนใหม่ $unread รายการ' : 'การแจ้งเตือน',
      onPressed: _openSheet,
      style: IconButton.styleFrom(
          backgroundColor: MColors.low, fixedSize: const Size(40, 40)),
      icon: Badge(
        isLabelVisible: unread > 0,
        backgroundColor: MColors.negative,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_rounded,
            size: 22, color: MColors.text),
      ),
    );
  }
}
