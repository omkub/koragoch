import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/firebase_service.dart';
import '../theme/app_tokens.dart';

class LoginLogsScreen extends StatefulWidget {
  /// หน้าตาใหม่บนมือถือ: รายการการ์ดต่อการเข้าใช้งาน แทนตารางกว้าง + คอลัมน์ข้าง
  /// (ตัวกรองรอบงบ / ค้นหาใช้ของเดิม) — false = หน้าตาเดิม (จอคอม)
  final bool appStyle;

  const LoginLogsScreen({super.key, this.appStyle = false});

  @override
  State<LoginLogsScreen> createState() => _LoginLogsScreenState();
}

class _LoginLogsScreenState extends State<LoginLogsScreen> {
  final FirebaseService _firebaseService = FirebaseService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  String _timeFilter = 'ทั้งหมด';
  String _departmentFilter = 'ทั้งหมด';
  String _roleFilter = 'ทั้งหมด';
  List<String> _departmentOptions = const ['ทั้งหมด'];
  Map<String, String> _departmentByUsername = {};
  Map<String, String> _departmentByFullName = {};
  List<Map<String, dynamic>> _allRounds = [];
  Map<String, dynamic>? _selectedRound;
  Stream<List<Map<String, dynamic>>>? _loginLogsStream;
  bool _isRoundsLoading = true;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _refreshLoginLogsStream() {
    _loginLogsStream = _firebaseService.getLoginLogsStream(
      startDate: _selectedRoundStart,
      endDate: _selectedRoundEnd,
    );
  }

  Future<void> _loadInitialData() async {
    try {
      final departments = await _firebaseService.getDepartments();
      final users = await _firebaseService.getUsers();
      final rounds = await _firebaseService.getFiscalRounds();
      final activeRound = await _firebaseService.getActiveFiscalRound();
      final byUsername = <String, String>{};
      final byFullName = <String, String>{};

      for (final user in users) {
        final department = _userDepartment(user);
        if (department == null) continue;

        final username = user['username']?.toString().trim();
        if (username != null && username.isNotEmpty) {
          byUsername[username] = department;
        }

        final fullName = user['fullName']?.toString().trim();
        if (fullName != null && fullName.isNotEmpty) {
          byFullName[fullName] = department;
        }
      }

      if (!mounted) return;
      setState(() {
        _departmentOptions = ['ทั้งหมด', ...departments];
        _departmentByUsername = byUsername;
        _departmentByFullName = byFullName;
        _allRounds = rounds;
        if (activeRound != null) {
          _selectedRound = rounds.firstWhere(
            (round) => round['id'] == activeRound['id'],
            orElse: () => activeRound,
          );
        } else if (rounds.isNotEmpty) {
          _selectedRound = rounds.first;
        }
        _refreshLoginLogsStream();
        _isRoundsLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading login log lookups: $e');
      if (mounted) {
        setState(() {
          _isRoundsLoading = false;
          // มือถือ: โหลดรอบงบไม่ได้ก็ยังแสดงรายการ ไม่หมุนค้าง
          if (widget.appStyle) _refreshLoginLogsStream();
        });
      }
    }
  }

  /// หน้าตาบนมือถือ (แบบใหม่ + แบบเดิม) — คอลัมน์เดียว แยกรายการตามวัน
  /// สร้างแถวเฉพาะที่เห็นบนจอ (SliverList.builder) รายการเยอะก็ไม่กินหน่วยความจำ
  Widget _buildAppStyle() {
    if (_loginLogsStream == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _loginLogsStream,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final allLogs = loading
            ? const <Map<String, dynamic>>[]
            : (snapshot.data ?? [])
                .where((log) => log['fullName'] != 'ผู้ดูแลระบบ')
                .toList();
        // ผ่านทุกตัวกรองยกเว้นช่วงเวลา — ตัวเลขบนแถบช่วงเวลาจึงตรงกับรายการเสมอ
        final anyTime = allLogs.where(_matchesExceptTime).toList();
        final logs =
            anyTime.where((log) => _inTimeRange(log, _timeFilter)).toList();

        // หัววัน (String) สลับกับรายการของวันนั้น
        final rows = <Object>[];
        String? lastDay;
        for (final log in logs) {
          final day = _dayHeading(log);
          if (day != lastDay) {
            rows.add(day);
            lastDay = day;
          }
          rows.add(log);
        }

        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async => setState(_refreshLoginLogsStream),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_isRoundsLoading && _allRounds.isNotEmpty) ...[
                        _buildMobileRoundPicker(),
                        const SizedBox(height: 12),
                      ],
                      _buildMobileTimeTabs(anyTime, loading: loading),
                      const SizedBox(height: 12),
                      _buildMobileSearchRow(allLogs),
                    ],
                  ),
                ),
              ),
              if (loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (rows.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                        allLogs.isEmpty
                            ? 'ยังไม่มีการเข้าใช้งานในรอบนี้'
                            : 'ไม่พบรายการตามตัวกรอง',
                        style: AppText.secondary),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      if (row is String) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 20, bottom: 8),
                          child: Text(row, style: AppText.section),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildLogCard(row as Map<String, dynamic>),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _dayHeading(Map<String, dynamic> log) {
    final date = _logDate(log);
    if (date == null) return 'ไม่ระบุวันที่';
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(date.year, date.month, date.day))
        .inDays;
    final text = _formatLogThaiDate(log);
    if (days == 0) return 'วันนี้ $text';
    if (days == 1) return 'เมื่อวาน $text';
    return text;
  }

  Widget _buildMobileRoundPicker() {
    final selectedId = _selectedRound?['id'];
    final index = _allRounds.indexWhere((r) => r['id'] == selectedId);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          const Icon(Icons.calendar_month_rounded,
              size: 20, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: index < 0 ? null : index,
                isExpanded: true,
                itemHeight: 60,
                borderRadius: BorderRadius.circular(AppRadius.card),
                icon: const Icon(Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textMuted),
                hint: Text('เลือกรอบงบประมาณ', style: AppText.secondary),
                items: [
                  for (var i = 0; i < _allRounds.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'ปีงบ ${_allRounds[i]['year']} รอบที่ ${_allRounds[i]['round']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.section),
                          Text(
                              '${FirebaseService.formatThaiDate(_allRounds[i]['startDate'])} - ${FirebaseService.formatThaiDate(_allRounds[i]['endDate'])}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.meta),
                        ],
                      ),
                    ),
                ],
                onChanged: (i) {
                  if (i == null) return;
                  setState(() {
                    _selectedRound = _allRounds[i];
                    _timeFilter = 'ทั้งหมด';
                    _refreshLoginLogsStream();
                  });
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// ช่วงเวลา + จำนวนรายการ — แตะเพื่อกรอง
  Widget _buildMobileTimeTabs(List<Map<String, dynamic>> logs,
      {required bool loading}) {
    const labels = {
      'วันนี้': 'วันนี้',
      '7 วันล่าสุด': '7 วัน',
      'เดือนนี้': 'เดือนนี้',
      'ทั้งหมด': 'ทั้งรอบ',
    };
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          for (final e in labels.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: _timeFilter == e.key,
                child: Material(
                  color: _timeFilter == e.key
                      ? AppColors.accentSoft
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    onTap: () => setState(() => _timeFilter = e.key),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          Text(
                              loading
                                  ? '-'
                                  : '${logs.where((l) => _inTimeRange(l, e.key)).length}',
                              style: AppText.figure(18,
                                  weight: FontWeight.w600,
                                  color: _timeFilter == e.key
                                      ? AppColors.accent
                                      : AppColors.text)),
                          Text(e.value,
                              style: AppText.style(12,
                                  color: _timeFilter == e.key
                                      ? AppColors.accent
                                      : AppColors.textMuted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMobileSearchRow(List<Map<String, dynamic>> logs) {
    final filterCount = (_departmentFilter != 'ทั้งหมด' ? 1 : 0) +
        (_roleFilter != 'ทั้งหมด' ? 1 : 0);
    final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        borderSide: const BorderSide(color: AppColors.line));
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            onChanged: (v) => setState(() => _searchQuery = v),
            // 16 = Safari บน iPhone ไม่ซูมหน้าตอนแตะช่องค้นหา
            style: AppText.style(16),
            decoration: InputDecoration(
              hintText: 'ค้นหาชื่อหรือชื่อผู้ใช้',
              hintStyle: AppText.style(14, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded,
                  size: 20, color: AppColors.textMuted),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'ล้างคำค้นหา',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() {
                        _searchController.clear();
                        _searchQuery = '';
                      }),
                    ),
              filled: true,
              fillColor: AppColors.card,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: border,
              enabledBorder: border,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Badge(
          isLabelVisible: filterCount > 0,
          label: Text('$filterCount'),
          backgroundColor: AppColors.accent,
          child: IconButton(
            tooltip: 'ตัวกรอง',
            onPressed: () => _openMobileFilters(logs),
            icon: const Icon(Icons.tune_rounded, size: 20),
            style: IconButton.styleFrom(
              fixedSize: const Size(48, 48),
              backgroundColor: AppColors.card,
              foregroundColor: AppColors.accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                side: const BorderSide(color: AppColors.line),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openMobileFilters(List<Map<String, dynamic>> logs) {
    final departments =
        _filterItems(logs, _logDepartment, baseItems: _departmentOptions);
    final roles = _filterItems(logs, (log) => log['role']?.toString() ?? 'ครู');
    // รอบที่เพิ่งเปลี่ยนอาจไม่มีค่าที่เลือกไว้ — ช่องเลือกต้องมีค่านั้นในรายการเสมอ
    if (!departments.contains(_departmentFilter)) {
      departments.add(_departmentFilter);
    }
    if (!roles.contains(_roleFilter)) roles.add(_roleFilter);
    _searchFocusNode.unfocus();

    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        void apply(VoidCallback change) {
          setState(change);
          setSheet(() {});
        }

        Widget field(String label, String value, List<String> items,
            ValueChanged<String> onChanged) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.label),
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                key: ValueKey('$label-$value'),
                initialValue: value,
                isExpanded: true,
                style: AppText.body,
                decoration: InputDecoration(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                items: [
                  for (final item in items)
                    DropdownMenuItem(
                        value: item,
                        child: Text(item,
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ],
          );
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ตัวกรอง', style: AppText.title),
                const SizedBox(height: 16),
                field('กลุ่มสาระ', _departmentFilter, departments,
                    (v) => apply(() => _departmentFilter = v)),
                const SizedBox(height: 16),
                field('สิทธิ์', _roleFilter, roles,
                    (v) => apply(() => _roleFilter = v)),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => apply(() {
                          _departmentFilter = 'ทั้งหมด';
                          _roleFilter = 'ทั้งหมด';
                        }),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            foregroundColor: AppColors.accent),
                        child: Text('ล้างค่า', style: GoogleFonts.sarabun()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: AppColors.accent),
                        child: Text('ดูผลลัพธ์', style: GoogleFonts.sarabun()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildLogCard(Map<String, dynamic> log) {
    // platform เป็น 'Web' ทุกแถว (app build เป็นเว็บ) — แยกมือถือ / คอมจาก userAgent
    final onPhone = RegExp(r'iphone|ipad|android|mobile', caseSensitive: false)
        .hasMatch((log['userAgent'] ?? '').toString());
    final name = (log['fullName'] ?? '').toString().trim();
    final username = (log['username'] ?? '').toString().trim();
    final date = _logDate(log);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.raised,
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
            child: Icon(
                onPhone
                    ? Icons.smartphone_rounded
                    : Icons.desktop_windows_outlined,
                semanticLabel: onPhone ? 'เข้าจากมือถือ' : 'เข้าจากคอมพิวเตอร์',
                color: AppColors.textSecondary,
                size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isEmpty ? 'ไม่ระบุชื่อ' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.section),
                Text(
                    '${log['role'] ?? 'ครู'} · ${username.isEmpty ? '-' : username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.meta),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(date == null ? '-' : '${DateFormat('HH:mm').format(date)} น.',
              style: AppText.figure(13, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.appStyle) {
      return Material(
          color: AppColors.page, child: _buildAppStyle());
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      body: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _loginLogsStream == null
                  ? const Center(child: CircularProgressIndicator())
                  : StreamBuilder<List<Map<String, dynamic>>>(
                      stream: _loginLogsStream,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }

                        final allLogs = (snapshot.data ?? [])
                            .where((log) => log['fullName'] != 'ผู้ดูแลระบบ')
                            .toList();
                        final activityLogs =
                            allLogs.where(_matchesFilters).toList();
                        final timelineLogs = allLogs;

                        return SingleChildScrollView(
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  if (!_isRoundsLoading &&
                                      _allRounds.isNotEmpty)
                                    _buildRoundSelector(),
                                  if (!_isRoundsLoading &&
                                      _allRounds.isNotEmpty)
                                    const SizedBox(width: 12),
                                  Expanded(child: _buildSummaryCards(allLogs)),
                                ],
                              ),
                              const SizedBox(height: 16),
                              if (allLogs.isEmpty)
                                SizedBox(height: 420, child: _buildEmptyState())
                              else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        children: [
                                          _buildFilterPanel(allLogs),
                                          const SizedBox(height: 16),
                                          _buildActivityTable(activityLogs),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    SizedBox(
                                      width: 260,
                                      child: Column(
                                        children: [
                                          _buildRecentTimeline(timelineLogs),
                                          const SizedBox(height: 16),
                                          _buildSecurityCard(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.history_toggle_off_rounded,
              size: 64, color: AppColors.textMuted),
          const SizedBox(height: 16),
          Text('ไม่พบประวัติการเข้าใช้งานครับ',
              style: GoogleFonts.sarabun(color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _buildSearchBox() {
    return SizedBox(
      width: 300,
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocusNode,
        onChanged: (v) => setState(() => _searchQuery = v),
        decoration: InputDecoration(
          hintText: 'ค้นหาชื่อ หรือ Username...',
          prefixIcon: const Icon(Icons.search, size: 20),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  Widget _buildRoundSelector() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0E3E6)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.calendar_month_rounded,
                size: 18, color: Color(0xFF005DAC)),
            const SizedBox(width: 10),
            DropdownButtonHideUnderline(
              child: DropdownButton<Map<String, dynamic>>(
                value: _selectedRound,
                borderRadius: BorderRadius.circular(12),
                icon: const Icon(Icons.keyboard_arrow_down_rounded,
                    color: Color(0xFF717783)),
                style: GoogleFonts.sarabun(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF191C1E),
                ),
                items: _allRounds
                    .map(
                      (round) => DropdownMenuItem(
                        value: round,
                        child: Text(
                            'ปีงบ ${round['year']} - รอบที่ ${round['round']}'),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  setState(() {
                    _selectedRound = value;
                    _timeFilter = 'ทั้งหมด';
                    _departmentFilter = 'ทั้งหมด';
                    _roleFilter = 'ทั้งหมด';
                  });
                },
              ),
            ),
            if (_selectedRound != null) ...[
              const SizedBox(width: 12),
              Text(
                '${FirebaseService.formatThaiDate(_selectedRound!['startDate'])} - ${FirebaseService.formatThaiDate(_selectedRound!['endDate'])}',
                style: GoogleFonts.sarabun(
                    fontSize: 12, color: const Color(0xFF717783)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCards(List<Map<String, dynamic>> logs) {
    final now = DateTime.now();
    final todayCount = logs.where((log) {
      final date = _logDate(log);
      return date != null &&
          date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }).length;
    final sevenDaysCount = logs.where((log) {
      final date = _logDate(log);
      return date != null &&
          date.isAfter(now.subtract(const Duration(days: 7)));
    }).length;
    final monthCount = logs.where((log) {
      final date = _logDate(log);
      return date != null &&
          date.isAfter(now.subtract(const Duration(days: 30)));
    }).length;
    final onlineUsers = logs
        .where((log) {
          final date = _logDate(log);
          return date != null &&
              date.isAfter(now.subtract(const Duration(minutes: 15)));
        })
        .map((log) => log['username']?.toString() ?? '')
        .where((username) => username.isNotEmpty)
        .toSet()
        .length;

    return Row(
      children: [
        _buildSummaryCard('ทั้งหมด', logs.length.toString(), 'รายการ',
            Icons.trending_up_rounded, const Color(0xFF005DAC)),
        const SizedBox(width: 12),
        _buildSummaryCard('วันนี้', todayCount.toString(), 'รายการ',
            Icons.person_outline_rounded, const Color(0xFF4854BB)),
        const SizedBox(width: 12),
        _buildSummaryCard('7 วัน', sevenDaysCount.toString(), 'รายการ',
            Icons.date_range_rounded, const Color(0xFF005DAC)),
        const SizedBox(width: 12),
        _buildSummaryCard('1 เดือน', monthCount.toString(), 'รายการ',
            Icons.calendar_month_rounded, const Color(0xFF944700)),
        const SizedBox(width: 12),
        _buildSummaryCard('สถานะออนไลน์', onlineUsers.toString(), 'ออนไลน์',
            Icons.circle_rounded, AppColors.positive),
      ],
    );
  }

  Widget _buildSummaryCard(
    String label,
    String value,
    String caption,
    IconData icon,
    Color color, {
    bool showBar = false,
  }) {
    return Expanded(
      child: Container(
        height: 110,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0E3E6)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: GoogleFonts.sarabun(
                    fontSize: 12, color: const Color(0xFF414752))),
            const SizedBox(height: 4),
            Text(value,
                style: GoogleFonts.sarabun(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF191C1E))),
            const Spacer(),
            if (showBar)
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: 0.35,
                  minHeight: 3,
                  backgroundColor: const Color(0xFFECEEF1),
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              )
            else
              Row(
                children: [
                  Icon(icon, size: 14, color: color),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sarabun(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: color)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterPanel(List<Map<String, dynamic>> logs) {
    final departments =
        _filterItems(logs, _logDepartment, baseItems: _departmentOptions);
    final roles = _filterItems(logs, (log) => log['role']?.toString() ?? 'ครู');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0E3E6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.filter_list_rounded,
                  size: 18, color: Color(0xFF191C1E)),
              const SizedBox(width: 8),
              Text('ตัวกรองข้อมูล',
                  style: GoogleFonts.sarabun(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF191C1E))),
              const Spacer(),
              OutlinedButton(
                onPressed: () => setState(() {
                  _timeFilter = 'ทั้งหมด';
                  _departmentFilter = 'ทั้งหมด';
                  _roleFilter = 'ทั้งหมด';
                }),
                child: Text('ล้างค่า', style: GoogleFonts.sarabun()),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => setState(() {}),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF005DAC),
                  foregroundColor: Colors.white,
                ),
                child: Text('แสดงผลลัพธ์', style: GoogleFonts.sarabun()),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(width: 280, child: _buildSearchBox()),
              const SizedBox(width: 12),
              Expanded(
                child: _buildFilterDropdown(
                  label: 'ช่วงเวลา',
                  value: _timeFilter,
                  items: const ['ทั้งหมด', 'วันนี้', '7 วันล่าสุด', 'เดือนนี้'],
                  onChanged: (value) => setState(() => _timeFilter = value),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildFilterDropdown(
                  label: 'กลุ่มสาระ',
                  value: _departmentFilter,
                  items: departments,
                  onChanged: (value) =>
                      setState(() => _departmentFilter = value),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildFilterDropdown(
                  label: 'สิทธิ์',
                  value: _roleFilter,
                  items: roles,
                  onChanged: (value) => setState(() => _roleFilter = value),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: GoogleFonts.sarabun(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF717783))),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFF7F9FC),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE0E3E6)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE0E3E6)),
            ),
          ),
          items: items
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
          style:
              GoogleFonts.sarabun(fontSize: 12, color: const Color(0xFF191C1E)),
        ),
      ],
    );
  }

  Widget _buildActivityTable(List<Map<String, dynamic>> logs) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0E3E6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Text('รายการกิจกรรม',
                    style: GoogleFonts.sarabun(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF191C1E))),
                const SizedBox(width: 10),
                IconButton(
                  tooltip: 'รีเฟรช',
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECEEF1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('พบทั้งหมด ${logs.length} รายการ',
                      style: GoogleFonts.sarabun(
                          fontSize: 12, color: const Color(0xFF414752))),
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xFFF2F4F7),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                _buildHeaderCell('ผู้ใช้งาน', flex: 3),
                _buildHeaderCell('บทบาท', flex: 2),
                _buildHeaderCell('โมดูล', flex: 2),
                _buildHeaderCell('กิจกรรม', flex: 2),
                _buildHeaderCell('วันเวลา', flex: 2, align: TextAlign.right),
                const SizedBox(width: 32),
              ],
            ),
          ),
          if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text('ไม่พบข้อมูลตามตัวกรองครับ',
                  style: GoogleFonts.sarabun(color: AppColors.textMuted)),
            )
          else
            SizedBox(
              height: 400,
              child: Scrollbar(
                thumbVisibility: true,
                child: ListView.separated(
                  itemCount: logs.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1, color: Color(0xFFECEEF1)),
                  itemBuilder: (context, index) =>
                      _buildLogTableRow(logs[index]),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Text('หน้า 1 จาก 1',
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: const Color(0xFF717783))),
                const Spacer(),
                _buildPagerButton(Icons.chevron_left_rounded),
                const SizedBox(width: 8),
                _buildPagerNumber('1', selected: true),
                const SizedBox(width: 8),
                _buildPagerButton(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCell(String text,
      {required int flex, TextAlign align = TextAlign.left}) {
    return Expanded(
      flex: flex,
      child: Text(text,
          textAlign: align,
          style: GoogleFonts.sarabun(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF717783))),
    );
  }

  Widget _buildLogTableRow(Map<String, dynamic> log) {
    final dateStr = _formatLogThaiDate(log);
    final timeStr = _formatLogClock(log);
    final role = log['role'] ?? 'ครู';
    final isWeb = log['platform'] == 'Web';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isWeb
                        ? const Color(0xFFDFF0FF)
                        : const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    isWeb
                        ? Icons.desktop_windows_outlined
                        : Icons.smartphone_rounded,
                    color: isWeb ? const Color(0xFF0084FF) : AppColors.positive,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(log['fullName'] ?? 'ไม่ระบุชื่อ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF191C1E))),
                      Text('Username: ${log['username'] ?? '-'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                              fontSize: 11, color: const Color(0xFF717783))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(flex: 2, child: _buildRoleBadge(role)),
          Expanded(
            flex: 2,
            child: Text('Auth System',
                style: GoogleFonts.sarabun(
                    fontSize: 12, color: const Color(0xFF414752))),
          ),
          Expanded(
            flex: 2,
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 3,
                  backgroundColor: Color(0xFF005DAC),
                ),
                const SizedBox(width: 8),
                Text('เข้าสู่ระบบ',
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: const Color(0xFF005DAC))),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(dateStr,
                    textAlign: TextAlign.right,
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: const Color(0xFF414752))),
                Text(timeStr,
                    textAlign: TextAlign.right,
                    style: GoogleFonts.sarabun(
                        fontSize: 11, color: const Color(0xFF717783))),
              ],
            ),
          ),
          const SizedBox(
              width: 32,
              child:
                  Icon(Icons.chevron_right_rounded, color: Color(0xFFC1C6D4))),
        ],
      ),
    );
  }

  Widget _buildRoleBadge(String role) {
    final isAdmin = role.contains('ผู้ดูแลระบบ');
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: 120,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isAdmin ? const Color(0xFFD4E3FF) : const Color(0xFFECEEF1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(role,
            textAlign: TextAlign.center,
            style: GoogleFonts.sarabun(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isAdmin
                    ? const Color(0xFF005DAC)
                    : const Color(0xFF414752))),
      ),
    );
  }

  Widget _buildPagerButton(IconData icon) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFC1C6D4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: const Color(0xFF414752)),
    );
  }

  Widget _buildPagerNumber(String text, {bool selected = false}) {
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF005DAC) : Colors.white,
        border: Border.all(color: const Color(0xFFC1C6D4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text,
          style: GoogleFonts.sarabun(
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF414752))),
    );
  }

  Widget _buildRecentTimeline(List<Map<String, dynamic>> logs) {
    final recent = logs.take(4).toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0E3E6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timeline_rounded,
                  size: 18, color: Color(0xFF005DAC)),
              const SizedBox(width: 8),
              Text('กิจกรรมล่าสุด',
                  style: GoogleFonts.sarabun(
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF191C1E))),
            ],
          ),
          const SizedBox(height: 16),
          if (recent.isEmpty)
            Text('ไม่มีกิจกรรมล่าสุด',
                style: GoogleFonts.sarabun(color: const Color(0xFF717783)))
          else
            ...recent.map((log) => _buildTimelineItem(log)),
        ],
      ),
    );
  }

  Widget _buildTimelineItem(Map<String, dynamic> log) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(top: 5),
            decoration: const BoxDecoration(
              color: Color(0xFF005DAC),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_relativeTime(log),
                    style: GoogleFonts.sarabun(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF005DAC))),
                Text('${log['fullName'] ?? '-'} เข้าสู่ระบบ',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.sarabun(
                        fontSize: 12, color: const Color(0xFF191C1E))),
                Text('Username: ${log['username'] ?? '-'}',
                    style: GoogleFonts.sarabun(
                        fontSize: 11, color: const Color(0xFF717783))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF005DAC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ระบบตรวจสอบอัจฉริยะ',
              style: GoogleFonts.sarabun(
                  color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('ขณะนี้ระบบกำลังตรวจสอบพฤติกรรมการเข้าใช้งานที่ผิดปกติ',
              style: GoogleFonts.sarabun(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_open_rounded,
                    size: 20, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('สถานะความปลอดภัย',
                          style: GoogleFonts.sarabun(
                              fontSize: 11, color: Colors.white70)),
                      Text('เสถียร (Stable)',
                          style: GoogleFonts.sarabun(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _matchesDepartmentAndRole(Map<String, dynamic> log) {
    if (_departmentFilter != 'ทั้งหมด' &&
        _logDepartment(log) != _departmentFilter) {
      return false;
    }

    return _roleFilter == 'ทั้งหมด' ||
        (log['role']?.toString() ?? 'ครู') == _roleFilter;
  }

  bool _inTimeRange(Map<String, dynamic> log, String range) {
    if (range == 'ทั้งหมด') return true;
    final date = _logDate(log);
    if (date == null) return false;

    final now = DateTime.now();
    if (range == 'วันนี้') {
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }
    if (range == '7 วันล่าสุด') {
      return date.isAfter(now.subtract(const Duration(days: 7)));
    }
    if (range == 'เดือนนี้') {
      return date.year == now.year && date.month == now.month;
    }
    return true;
  }

  bool _matchesExceptTime(Map<String, dynamic> log) {
    final search = _searchQuery.trim();
    final matchesSearch = search.isEmpty ||
        log['fullName'].toString().contains(search) ||
        log['username'].toString().contains(search);
    return matchesSearch && _matchesDepartmentAndRole(log);
  }

  bool _matchesFilters(Map<String, dynamic> log) =>
      _matchesExceptTime(log) && _inTimeRange(log, _timeFilter);

  List<String> _filterItems(
    List<Map<String, dynamic>> logs,
    String Function(Map<String, dynamic>) getter, {
    List<String> baseItems = const ['ทั้งหมด'],
  }) {
    final values = {
      ...baseItems,
      ...logs.map(getter).where((value) => value.isNotEmpty),
    }..remove('ทั้งหมด');
    final sortedValues = values.toList()..sort();
    return ['ทั้งหมด', ...sortedValues];
  }

  String? _userDepartment(Map<String, dynamic> user) {
    final value = user['department'] ??
        user['subjectGroup'] ??
        user['group'] ??
        user['กลุ่มสาระ'] ??
        user['กลุ่มสาระการเรียนรู้'];
    final department = value?.toString().trim();
    return department == null || department.isEmpty ? null : department;
  }

  String _logDepartment(Map<String, dynamic> log) {
    final direct = _userDepartment(log);
    if (direct != null) return direct;

    final username = log['username']?.toString().trim();
    if (username != null &&
        username.isNotEmpty &&
        _departmentByUsername.containsKey(username)) {
      return _departmentByUsername[username]!;
    }

    final fullName = log['fullName']?.toString().trim();
    if (fullName != null &&
        fullName.isNotEmpty &&
        _departmentByFullName.containsKey(fullName)) {
      return _departmentByFullName[fullName]!;
    }

    return 'ไม่ระบุ';
  }

  DateTime? _logDate(Map<String, dynamic> log) {
    final timestamp = log['timestamp'];
    if (timestamp is String) return DateTime.tryParse(timestamp);
    return null;
  }

  String _formatLogThaiDate(Map<String, dynamic> log) {
    final date = _logDate(log);
    if (date == null) return '-';
    const months = [
      'มกราคม',
      'กุมภาพันธ์',
      'มีนาคม',
      'เมษายน',
      'พฤษภาคม',
      'มิถุนายน',
      'กรกฎาคม',
      'สิงหาคม',
      'กันยายน',
      'ตุลาคม',
      'พฤศจิกายน',
      'ธันวาคม',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year + 543}';
  }

  String _formatLogClock(Map<String, dynamic> log) {
    final date = _logDate(log);
    return date != null ? DateFormat('HH:mm:ss').format(date) : '-';
  }

  String _relativeTime(Map<String, dynamic> log) {
    final date = _logDate(log);
    if (date == null) return '-';
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return 'เมื่อสักครู่';
    if (diff.inMinutes < 60) return '${diff.inMinutes} นาทีที่แล้ว';
    if (diff.inHours < 24) return '${diff.inHours} ชั่วโมงที่แล้ว';
    return DateFormat('dd/MM/yyyy').format(date);
  }

  DateTime? get _selectedRoundStart {
    final raw = _selectedRound?['startDate']?.toString() ?? '';
    final date = _parseFiscalDate(raw);
    return date == null ? null : DateTime(date.year, date.month, date.day);
  }

  DateTime? get _selectedRoundEnd {
    final raw = _selectedRound?['endDate']?.toString() ?? '';
    final date = _parseFiscalDate(raw);
    return date == null
        ? null
        : DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
  }

  DateTime? _parseFiscalDate(String value) {
    try {
      final parts = value.trim().replaceAll(' ', '').split('/');
      if (parts.length != 3) return null;
      var year = int.parse(parts[2]);
      if (year > 2400) year -= 543;
      return DateTime(year, int.parse(parts[1]), int.parse(parts[0]));
    } catch (_) {
      return null;
    }
  }
}
