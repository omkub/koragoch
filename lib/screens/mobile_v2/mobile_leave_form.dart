/// ฟอร์มยื่นใบลา / แก้ไขใบลาของแบบใหม่ (mobile_v2)
///
/// แถบเขียว (ชื่อ + วันลาที่ใช้ไป) → ประเภท → วันที่ → ช่วงเวลา → เหตุผล → ส่ง
/// ส่งแล้วขึ้นแผ่นสรุป เลือกยื่นต่อหรือไปดูประวัติ
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/firebase_service.dart';
import '../../services/official_trip_service.dart';
import '../../utils/leave_days.dart';
import '../../utils/staff_status.dart';
import '../../widgets/leave_form_page.dart';
import '../../utils/leave_permissions.dart';
import 'leave_actions.dart';
import 'leave_usage.dart';
import 'theme/m_tokens.dart';
import 'widgets/applicant_picker.dart';
import 'widgets/leave_type_picker.dart';
import 'widgets/leave_usage_card.dart';
import 'widgets/m_date_picker.dart';

class MobileLeaveFormV2 extends StatefulWidget {
  final Map<String, dynamic>? initialData;

  /// บันทึกสำเร็จ (ใบใหม่หรือแก้ไข) — ให้หน้าอื่นโหลดข้อมูลใหม่
  final VoidCallback onSaved;

  /// ไปหน้าใบลา (หลังส่ง / บันทึกการแก้ไข / ยกเลิกการแก้ไข)
  final VoidCallback onOpenLeaves;

  const MobileLeaveFormV2({
    super.key,
    this.initialData,
    required this.onSaved,
    required this.onOpenLeaves,
  });

  @override
  State<MobileLeaveFormV2> createState() => _MobileLeaveFormV2State();
}

class _MobileLeaveFormV2State extends State<MobileLeaveFormV2> {
  final FirebaseService _firebaseService = FirebaseService();
  final ScrollController _scrollController = ScrollController();

  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _medicalLinkController = TextEditingController();

  String get _fiscalYearText =>
      OfficialTripService.fiscalYearOf(_startDate).toString();

  Map<String, dynamic>? _selectedUser;
  String? _userRole;
  String? _selectedLeaveType;
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  bool _isHalfDay = false;
  String _halfDayPeriod = 'morning';
  bool _isSubmitting = false;
  List<Map<String, dynamic>> _allUsers = [];
  List<String> _leaveTypeNames = [];
  String? _editRequestId;
  bool _typesLoaded = false;

  /// ชื่อคนที่ล็อกอินอยู่ (แอดมินอาจกำลังแก้ใบของคนอื่น)
  String _loginName = '';

  /// แก้ใบของตัวเองที่ไม่อนุมัติ = บันทึกแล้วส่งพิจารณาใหม่
  bool get _isResubmit {
    final leave = widget.initialData;
    return leave != null &&
        LeaveStatus.of(leave) == LeaveStatus.returnTo &&
        LeavePermissions.isOwn(leave, myName: _loginName);
  }
  bool _linkMode = false;

  LeaveUsage? _usage;
  String _usageFor = '';
  VoidCallback? _stopLive;

  String get _userName => (_selectedUser?['fullName'] ?? '').toString().trim();

  /// เบอร์จากข้อมูลบุคลากร (ใบลาไม่ได้เก็บเบอร์แยก)
  String get _phone =>
      (_selectedUser?['phone'] ?? _selectedUser?['phoneNumber'] ?? '')
          .toString()
          .trim();

  static String get _currentFiscalYear =>
      OfficialTripService.fiscalYearOf(DateTime.now()).toString();

  String? _attachedFileName;
  String? _attachedFileDataUrl;
  String? _attachedFileType;
  bool _openingPreview = false;
  Set<String> _holidayKeys = {};
  Set<String> _specialWorkingKeys = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      _initializeEditMode(widget.initialData!);
    }
    _loadUser();
    _loadSpecialDates();
    _loadLeaveTypes();
    _stopLive = _firebaseService.onLeavesChanged(_loadUsage);
  }

  /// วันลาที่ใช้ไปของผู้ที่เลือกอยู่
  Future<void> _loadUsage() async {
    final name = _userName;
    if (name.isEmpty) return;
    if (name != _usageFor && mounted) {
      setState(() {
        _usage = null;
        _usageFor = name;
      });
    }
    final leaves = await _firebaseService.getMyLeaveRequestsFromSupabase(name);
    // เปลี่ยนคนระหว่างโหลด = ทิ้งผลเก่า
    if (!mounted || name != _userName) return;
    setState(() => _usage = LeaveUsage.of(leaves, _currentFiscalYear));
  }

  Future<void> _loadLeaveTypes() async {
    List<String> names = const [];
    try {
      final types = await _firebaseService.getLeaveTypesRawFromSupabase();
      names = types
          .map((t) => (t['leaveName'] ?? t['Value'] ?? '').toString().trim())
          .where((n) => n.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('โหลดประเภทการลาไม่สำเร็จ: $e');
    }
    if (!mounted) return;
    setState(() {
      _leaveTypeNames = names;
      _typesLoaded = true;
    });
  }

  /// วันหยุด / วันทำงานพิเศษ ใช้นับจำนวนวันลา (ตัวโหลดเดียวกับ app PC)
  Future<void> _loadSpecialDates() async {
    final dates = await OfficialTripService().getSpecialDates();
    if (!mounted) return;
    setState(() {
      _holidayKeys = dates.holidays;
      _specialWorkingKeys = dates.workingDays;
    });
  }

  void _initializeEditMode(Map<String, dynamic> data) {
    _editRequestId = data['requestId'];
    _selectedLeaveType = data['leaveType'];
    _reasonController.text = data['reason'] ?? '';

    final medicalLink = data['medicalCertificate']?.toString() ?? '';
    if (medicalLink.isNotEmpty) {
      _medicalLinkController.text = medicalLink;
    }

    _startDate = _parseThaiDate(data['startDate']) ?? DateTime.now();
    _endDate = _parseThaiDate(data['endDate']) ?? DateTime.now();
    _isHalfDay = data['isHalfDay'] == true ||
        data['isHalfDay']?.toString().toLowerCase() == 'true';
    _halfDayPeriod = (data['halfDayPeriod'] ?? 'morning').toString();
    if (_isMaternityLeave) {
      _isHalfDay = false;
      _endDate = _maternityEndDateFrom(_startDate);
    }
  }

  Future<void> _loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    final String? editName =
        widget.initialData?['fullName'] ?? widget.initialData?['name'];
    final name = editName ?? prefs.getString('currentUser');
    final role = prefs.getString('userRole');
    _loginName = prefs.getString('currentUser') ?? '';
    final cacheJson = prefs.getString('userFullDataJson');

    if (cacheJson != null && editName == null) {
      try {
        final decoded = jsonDecode(cacheJson);
        if (decoded is Map) {
          final cachedData = Map<String, dynamic>.from(decoded);
          setState(() {
            _selectedUser = cachedData;
            _userRole = role;
          });
        } else {
          setState(() => _userRole = role);
        }
      } catch (_) {
        setState(() => _userRole = role);
      }
    } else {
      setState(() => _userRole = role);
    }
    _loadUsage();

    if (LeavePermissions.canFileForOthers(role)) {
      final teachersCache = prefs.getString('admin_teachers_list_cache');
      if (teachersCache != null) {
        try {
          final List<dynamic> decoded = jsonDecode(teachersCache);
          setState(() => _allUsers = List<Map<String, dynamic>>.from(decoded));
        } catch (_) {}
      }
      _loadAllUsers();
    }

    Map<String, dynamic>? userData;
    if (name != null) {
      userData = await _firebaseService.searchTeacherByName(name);
    }

    final loadedUserData = userData;
    if (loadedUserData != null && mounted) {
      setState(() {
        _selectedUser = loadedUserData;
      });
      await prefs.setString('userFullDataJson', jsonEncode(loadedUserData));

      final fullName = loadedUserData['fullName'];
      if (fullName != null && editName == null) {
        await prefs.setString('currentUser', fullName.toString());
      }
      _loadUsage();
    }
  }

  void _loadAllUsers() async {
    _firebaseService.getUsers().then((users) async {
      if (mounted) {
        setState(() => _allUsers = users);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('admin_teachers_list_cache', jsonEncode(users));
      }
    }).catchError((Object e) {
      debugPrint("Load All Users Error: $e");
    });

    _firebaseService.getUsersStream().listen((users) {
      if (mounted) setState(() => _allUsers = users);
    }, onError: (e) => debugPrint("Stream All Users Error: $e"));
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _stopLive?.call();
    _medicalLinkController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _fetchUserData(String fullName) {
    if (_allUsers.isEmpty) return;
    try {
      final user = _allUsers.firstWhere((u) => u['fullName'] == fullName);
      setState(() {
        _selectedUser = user;
      });
      _loadUsage();
    } catch (_) {}
  }

  String _formatDate(DateTime d) => "${d.day}/${d.month}/${d.year + 543}";

  DateTime? _parseThaiDate(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return null;
    try {
      final parts = dateStr.split('/');
      if (parts.length != 3) return null;
      int day = int.parse(parts[0]);
      int month = int.parse(parts[1]);
      int year = int.parse(parts[2]);
      if (year > 2400) year -= 543;
      return DateTime(year, month, day);
    } catch (e) {
      return null;
    }
  }

  bool _isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool get _isHalfDayActive =>
      _isHalfDay && _isSameCalendarDay(_startDate, _endDate);

  bool get _isMaternityLeave => LeaveDays.isMaternityType(_selectedLeaveType);

  DateTime _maternityEndDateFrom(DateTime start) {
    final first = DateTime(start.year, start.month, start.day);
    return first.add(const Duration(days: 89));
  }

  /// สูตรกลาง — ห้ามเขียนสูตรเองในหน้าจอ (ดู lib/utils/leave_days.dart)
  num _calculatedTotalDays() => LeaveDays.count(_startDate, _endDate,
      halfDay: _isHalfDayActive,
      maternity: _isMaternityLeave,
      holidays: _holidayKeys,
      workingDays: _specialWorkingKeys);

  String _formatLeaveDays(num value) =>
      FirebaseService.formatLeaveDayCount(value);

  void _setStartDate(DateTime date) {
    setState(() {
      _startDate = date;
      if (_isMaternityLeave) {
        _isHalfDay = false;
        _endDate = _maternityEndDateFrom(date);
        return;
      }
      if (_isHalfDay || _endDate.isBefore(_startDate)) {
        _endDate = date;
      }
    });
  }

  void _setEndDate(DateTime date) {
    setState(() {
      if (_isMaternityLeave) {
        _isHalfDay = false;
        _endDate = _maternityEndDateFrom(_startDate);
        return;
      }
      _endDate = date;
      if (_isHalfDay || _endDate.isBefore(_startDate)) {
        _startDate = date;
      }
    });
  }

  bool _hasLeaveConflict(
    Map<String, dynamic> leave,
    DateTime newStart,
    DateTime newEnd,
  ) {
    final existingStart = _parseThaiDate(leave['startDate']);
    final existingEnd = _parseThaiDate(leave['endDate']);
    if (existingStart == null || existingEnd == null) return false;

    final overlaps =
        newStart.isBefore(existingEnd.add(const Duration(days: 1))) &&
            newEnd.isAfter(existingStart.subtract(const Duration(days: 1)));
    if (!overlaps) return false;

    final existingHalfDay = FirebaseService.isHalfDayLeave(leave);
    final existingPeriod = (leave['halfDayPeriod'] ?? '').toString();
    final bothSingleDay = _isSameCalendarDay(newStart, newEnd) &&
        _isSameCalendarDay(existingStart, existingEnd);
    if (_isHalfDayActive &&
        existingHalfDay &&
        bothSingleDay &&
        existingPeriod != _halfDayPeriod) {
      return false;
    }

    return true;
  }

  Future<void> _pickAndUploadMedicalCertificate() async {
    try {
      final ImagePicker picker = ImagePicker();

      final String? choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                  leading: const Icon(Icons.image_rounded, color: MColors.accent),
                  title: Text('เลือกรูปภาพ (แนะนำ - เร็วที่สุด)',
                      style: MText.font(fontWeight: FontWeight.w600)),
                  onTap: () => Navigator.pop(ctx, 'img')),
              ListTile(
                  leading:
                      const Icon(Icons.file_present_rounded, color: MColors.accent),
                  title: Text('เลือกไฟล์ PDF / อื่นๆ',
                      style: MText.font(fontWeight: FontWeight.w600)),
                  onTap: () => Navigator.pop(ctx, 'file')),
              ListTile(
                  leading: const Icon(Icons.link_rounded, color: MColors.accent),
                  title: Text('วางลิงก์ไฟล์',
                      style: MText.font(fontWeight: FontWeight.w600)),
                  onTap: () => Navigator.pop(ctx, 'link')),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (!mounted) return;

      if (choice == 'link') {
        setState(() {
          _clearAttachment();
          _linkMode = true;
        });
      } else if (choice == 'img') {
        final XFile? image = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1200,
          imageQuality: 50,
        );

        if (image != null) {
          final bytes = await image.readAsBytes();
          setState(() {
            _attachedFileName = image.name;
            _attachedFileDataUrl =
                "data:image/${image.name.split('.').last};base64,${base64Encode(bytes)}";
            _attachedFileType = image.name.split('.').last;
            _medicalLinkController.clear();
            _linkMode = false;
          });
        }
      } else if (choice == 'file') {
        FilePickerResult? result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
          withData: true,
        );

        if (result != null && result.files.first.bytes != null) {
          final file = result.files.first;
          setState(() {
            _attachedFileName = file.name;
            _attachedFileDataUrl =
                "data:${_getFileMimeType(file.extension)};base64,${base64Encode(file.bytes!)}";
            _attachedFileType = file.extension;
            _medicalLinkController.clear();
            _linkMode = false;
          });
        }
      }
    } catch (e) {
      debugPrint("Error picking file: $e");
      _showError("ไม่สามารถเลือกไฟล์ได้: $e");
    }
  }

  void _clearAttachment() {
    _attachedFileName = null;
    _attachedFileDataUrl = null;
    _attachedFileType = null;
    _medicalLinkController.clear();
    _linkMode = false;
  }

  String _getFileMimeType(String? ext) {
    switch (ext?.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      default:
        return 'application/octet-stream';
    }
  }

  Future<void> _submitForm() async {
    HapticFeedback.mediumImpact();
    if (_selectedUser == null) {
      _showError("กรุณาเลือกบุคลากร");
      return;
    }
    if (_selectedLeaveType == null) {
      _showError("กรุณาเลือกประเภทการลา");
      return;
    }

    if (_reasonController.text.trim().isEmpty) {
      _showError("กรุณาระบุเหตุผลการลา");
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final String fullName = _selectedUser!['fullName'];
      final history = await _firebaseService.getMyLeaveRequests(fullName);

      final DateTime newStart =
          DateTime(_startDate.year, _startDate.month, _startDate.day);
      final DateTime newEnd =
          DateTime(_endDate.year, _endDate.month, _endDate.day);

      for (var leave in history) {
        if (_editRequestId != null && leave['requestId'] == _editRequestId) {
          continue;
        }

        final String status = (leave['status'] ?? '').toString();
        if (status.contains('รอ') ||
            status.contains('อนุญาต') ||
            status.contains('ส่งใบ')) {
          final DateTime? existingStart = _parseThaiDate(leave['startDate']);
          final DateTime? existingEnd = _parseThaiDate(leave['endDate']);

          if (existingStart != null && existingEnd != null) {
            if (_hasLeaveConflict(leave, newStart, newEnd)) {
              _showError(
                  'ไม่สามารถส่งได้: มีการลาในช่วงวันที่นี้อยู่แล้ว (${leave['startDate']} - ${leave['endDate']})');
              setState(() => _isSubmitting = false);
              return;
            }
          }
        }
      }

      String finalMedicalUrl = _medicalLinkController.text.trim();
      if (_attachedFileDataUrl != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Row(
              children: [
                SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white)),
                SizedBox(width: 16),
                Text('กำลังส่งไฟล์แนบใบรับรองแพทย์...'),
              ],
            ),
            duration: Duration(minutes: 1),
          ));
        }

        final resData = await _firebaseService.uploadDriveFile(
          fileData: _attachedFileDataUrl!,
          fileName:
              '${DateTime.now().millisecondsSinceEpoch}_$_attachedFileName',
          mimeType: _getFileMimeType(_attachedFileType),
          folderType: 'leave',
          folderId: FirebaseService.driveLeaveFolderId,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        finalMedicalUrl = resData['url'];
      }

      final data = {
        'leaveType': _selectedLeaveType,
        'startDate': _formatDate(_startDate),
        'endDate': _formatDate(_endDate),
        'totalDays': _calculatedTotalDays(),
        'isHalfDay': _isHalfDayActive,
        'halfDayPeriod': _isHalfDayActive ? _halfDayPeriod : '',
        'reason': _reasonController.text,
        'phone': _phone,
        'medicalCertificate': finalMedicalUrl,
        'year': _fiscalYearText,
      };

      var resubmitted = false;
      if (_editRequestId != null) {
        if (_isResubmit) {
          resubmitted = await LeaveActions.resubmit(_editRequestId!, data);
        } else {
          await _firebaseService.updateLeaveRequest(_editRequestId!, data);
        }
      } else {
        data['fullName'] = _selectedUser!['fullName'];
        data['position'] = _selectedUser!['position'];
        data['academicStanding'] = _selectedUser!['academicStanding'];
        data['department'] = _selectedUser!['department'] ?? '';
        data['createdAt'] = DateTime.now().toIso8601String();

        await _firebaseService.submitLeaveRequest(data);
        _firebaseService.sendLineNotification(data).catchError((Object e) {
          debugPrint("Submit notify error: $e");
          return false;
        });
      }

      if (mounted) {
        final editing = _editRequestId != null;
        final title =
            '$_selectedLeaveType · ${_formatLeaveDays(_calculatedTotalDays())} วัน';
        final detail = '$_dateRangeText\n${_reasonController.text.trim()}';
        setState(() => _isSubmitting = false);
        widget.onSaved();
        if (editing) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(resubmitted
                      ? 'ส่งใบลาใหม่แล้ว รอพิจารณา'
                      : _isResubmit
                          ? 'บันทึกแล้ว แต่ยังส่งพิจารณาใหม่ไม่ได้ กรุณาแจ้งผู้ดูแลระบบ'
                          : 'บันทึกการแก้ไขแล้ว')));
          widget.onOpenLeaves();
          return;
        }
        _resetForm();
        _loadUsage();
        final openLeaves = await _showSubmitted(title, detail);
        if (!mounted) return;
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
        if (openLeaves) widget.onOpenLeaves();
      }
    } catch (e) {
      _showError("เกิดข้อผิดพลาด: $e");
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _pickDate(
      String title, DateTime initial, ValueChanged<DateTime> onPick) async {
    FocusScope.of(context).unfocus();
    final picked = await showMobileDatePicker(context,
        title: title,
        initial: initial,
        holidays: _holidayKeys,
        workingDays: _specialWorkingKeys);
    if (picked != null && mounted) onPick(picked);
  }

  void _resetForm() {
    setState(() {
      _selectedLeaveType = null;
      _reasonController.clear();
      _clearAttachment();
      _startDate = DateTime.now();
      _endDate = DateTime.now();
      _isHalfDay = false;
      _halfDayPeriod = 'morning';
    });
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        const Icon(Icons.error_outline_rounded, color: Colors.white),
        const SizedBox(width: 8),
        Expanded(child: Text(msg, style: MText.font()))
      ]),
      backgroundColor: MColors.negative,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
    ));
  }

  /// แผ่นสรุปหลังส่งใบลา — คืน true = ไปดูประวัติการลา
  Future<bool> _showSubmitted(String title, String detail) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded,
                      size: 28, color: MColors.positive),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('ส่งใบลาแล้ว',
                        style: MText.style(20, weight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: MColors.low,
                  borderRadius: BorderRadius.circular(MRadius.control),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: MText.title),
                    Text(detail,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: MText.secondary),
                    const SizedBox(height: 8),
                    const MStatusPill('รอพิจารณา', tone: MTone.pending),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('ยื่นใบลาต่อ')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('ดูประวัติการลา')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return result ?? false;
  }

  String get _dateRangeText => _isSameCalendarDay(_startDate, _endDate)
      ? _shortThaiDate(_startDate)
      : '${_shortThaiDate(_startDate)} – ${_shortThaiDate(_endDate)}';

  static String _shortThaiDate(DateTime d) {
    const months = [
      'ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.',
      'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year + 543}';
  }

  Future<void> _openPreview() async {
    if (_openingPreview) return;
    HapticFeedback.lightImpact();
    final user = _selectedUser ?? const <String, dynamic>{};
    final fullName = (user['fullName'] ?? '').toString();
    setState(() => _openingPreview = true);
    final history = fullName.isEmpty
        ? <Map<String, dynamic>>[]
        : await _firebaseService.getMyLeaveRequestsFromSupabase(fullName);
    if (!mounted) return;
    setState(() => _openingPreview = false);
    final leaf = <String, dynamic>{
      if (_editRequestId != null) 'requestId': _editRequestId,
      'fullName': fullName,
      'position': user['position'] ?? '',
      'academicStanding': user['academicStanding'] ?? '',
      'leaveType': _selectedLeaveType ?? '',
      'reason': _reasonController.text,
      'startDate': _formatDate(_startDate),
      'endDate': _formatDate(_endDate),
      'totalDays': _calculatedTotalDays(),
      'phone': _phone,
      'year': _fiscalYearText,
      'timestamp':
          widget.initialData?['timestamp'] ?? DateTime.now().toIso8601String(),
    };
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LeaveFormPage(
        leaf: leaf,
        allUsers: _allUsers,
        allLeaveRequests: history,
        leaveTypeNames: _leaveTypeNames,
      ),
    ));
  }

  String get _selectedUserSummary {
    String valueOf(List<String> keys) {
      for (final key in keys) {
        final value = (_selectedUser?[key] ?? '').toString().trim();
        if (value.isNotEmpty &&
            value != '-' &&
            value != '---เลือก---' &&
            !value.contains('ไม่มีวิทยฐานะ')) {
          return value;
        }
      }
      return '';
    }

    final parts = [
      valueOf(['position', 'ตำแหน่ง']),
      valueOf(['academicStanding', 'วิทยฐานะ']),
      valueOf(['department', 'กลุ่มสาระการเรียนรู้', 'กลุ่มสาระ']),
    ].where((part) => part.isNotEmpty).toList();

    return parts.isEmpty
        ? 'ยังไม่ได้ระบุตำแหน่ง / กลุ่มสาระ'
        : parts.join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final forOthers = LeavePermissions.canFileForOthers(_userRole);
    final editing = _editRequestId != null;
    final days = _calculatedTotalDays();

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (editing) ...[_editBanner(), const SizedBox(height: 16)],
          LeaveUsageCard(
            name: _userName,
            subtitle: _selectedUser == null ? '' : _selectedUserSummary,
            imageUrl: _selectedUser?['profileImage']?.toString(),
            fiscalYear: _currentFiscalYear,
            usage: _usage,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: mCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (forOthers) ...[
                  _label('ผู้ลา (แอดมินยื่นแทนได้)'),
                  if (_allUsers.isEmpty)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    ApplicantPicker(
                      names: [
                        for (final u in _allUsers)
                          if (StaffStatus.isListed(u))
                            u['fullName']?.toString() ?? ''
                      ],
                      selected: _userName == '---เลือก---' ? '' : _userName,
                      enabled: !editing,
                      onSelected: _fetchUserData,
                    ),
                  const SizedBox(height: 16),
                ],
                _label('ประเภทการลา'),
                _typeField(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _dateField('เริ่มวันที่', _startDate,
                          Icons.calendar_today_rounded, _setStartDate),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _dateField('ถึงวันที่', _endDate,
                          Icons.event_rounded, _setEndDate),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!_isMaternityLeave) ...[
                  _label('ช่วงเวลาการลา'),
                  _periodSelector(),
                  const SizedBox(height: 16),
                ],
                _daysSummary(days),
                const SizedBox(height: 16),
                _label('เหตุผลการลา'),
                TextField(
                  controller: _reasonController,
                  minLines: 2,
                  maxLines: 4,
                  style: MText.body,
                  decoration: const InputDecoration(
                      hintText: 'เช่น มีไข้สูง ไปพบแพทย์'),
                ),
                const SizedBox(height: 16),
                _label('ใบรับรองแพทย์ (ถ้ามี)'),
                _attachmentField(),
                const SizedBox(height: 16),
                _phoneRow(),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _isSubmitting ? null : _submitForm,
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              color: MColors.accent, strokeWidth: 2))
                      : Icon(editing ? Icons.save_outlined : Icons.send_rounded,
                          size: 18),
                  label: Text(_isSubmitting
                      ? 'กำลังส่ง...'
                      : editing
                          ? (_isResubmit ? 'บันทึกและส่งใหม่' : 'บันทึกการแก้ไข')
                          : 'ส่งใบลา'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _openingPreview ? null : _openPreview,
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('ดูตัวอย่างใบลา'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: MText.label),
      );

  /// กำลังแก้ใบเดิมอยู่ — ออกจากโหมดแก้ไขได้ตลอด
  Widget _editBanner() => Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: MColors.pendingSoft,
          borderRadius: BorderRadius.circular(MRadius.control),
        ),
        child: Row(
          children: [
            const Icon(Icons.edit_outlined,
                size: 18, color: MColors.onPendingSoft),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  _isResubmit
                      ? 'แก้ไขใบที่ไม่อนุมัติ แล้วส่งใหม่'
                      : 'กำลังแก้ไขใบลาเดิม',
                  style: MText.style(14,
                      weight: FontWeight.w500, color: MColors.onPendingSoft)),
            ),
            TextButton(
              style:
                  TextButton.styleFrom(foregroundColor: MColors.onPendingSoft),
              onPressed: _isSubmitting ? null : widget.onOpenLeaves,
              child: const Text('ยกเลิก'),
            ),
          ],
        ),
      );

  Widget _typeField() {
    final current = _selectedLeaveType;
    // ใบเก่าอาจเป็นประเภทที่โรงเรียนลบไปแล้ว ยังต้องแสดงให้เห็น
    final types = [
      ..._leaveTypeNames,
      if (current != null &&
          current.isNotEmpty &&
          !_leaveTypeNames.contains(current))
        current,
    ];
    if (types.isEmpty) {
      if (!_typesLoaded) return const LinearProgressIndicator(minHeight: 2);
      return OutlinedButton.icon(
        onPressed: () {
          setState(() => _typesLoaded = false);
          _loadLeaveTypes();
        },
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: const Text('โหลดประเภทการลาไม่ได้ แตะเพื่อลองใหม่'),
      );
    }
    return LeaveTypePicker(
      types: types,
      selected: current,
      onChanged: (t) {
        HapticFeedback.selectionClick();
        final wasMaternity = _isMaternityLeave;
        setState(() {
          _selectedLeaveType = t;
          if (_isMaternityLeave) {
            _isHalfDay = false;
            _endDate = _maternityEndDateFrom(_startDate);
          } else if (wasMaternity) {
            // เลิกเลือกลาคลอด: ไม่ค้างช่วง 90 วันไว้กับประเภทอื่น
            _endDate = _startDate;
          }
        });
      },
    );
  }

  Widget _dateField(String label, DateTime value, IconData icon,
      ValueChanged<DateTime> onPick) {
    final radius = BorderRadius.circular(MRadius.control);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(label),
        Material(
          color: MColors.low,
          shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: const BorderSide(color: MColors.line)),
          child: InkWell(
            borderRadius: radius,
            onTap: () => _pickDate(label, value, onPick),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: MColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(_shortThaiDate(value),
                          style: MText.figure(14, weight: FontWeight.w400)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _periodSelector() {
    final mode = _isHalfDayActive ? _halfDayPeriod : 'full';
    Widget segment(String value, String label) {
      final on = mode == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _isHalfDay = value != 'full';
                if (_isHalfDay) {
                  _halfDayPeriod = value;
                  _endDate = _startDate;
                }
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? MColors.card : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: on ? MColors.line : Colors.transparent),
              ),
              child: Text(label,
                  style: MText.label.copyWith(
                      color: on ? MColors.accent : MColors.textSecondary)),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: MColors.raised,
        borderRadius: BorderRadius.circular(MRadius.control),
      ),
      child: Row(children: [
        segment('full', 'เต็มวัน'),
        segment('morning', 'ครึ่งเช้า'),
        segment('afternoon', 'ครึ่งบ่าย'),
      ]),
    );
  }

  Widget _daysSummary(num days) {
    // ช่วงที่เลือกเป็นวันหยุดทั้งหมด
    final none = days == 0;
    final color = none ? MColors.onPendingSoft : MColors.onPositiveSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: none ? MColors.pendingSoft : MColors.positiveSoft,
        borderRadius: BorderRadius.circular(MRadius.control),
      ),
      child: Row(
        children: [
          Icon(none ? Icons.info_outline_rounded : Icons.calculate_outlined,
              size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                none
                    ? 'วันที่เลือกเป็นวันหยุด'
                    : _isMaternityLeave
                        ? 'จำนวนวันที่ลา (นับทุกวัน)'
                        : 'จำนวนวันที่ลา',
                style: MText.label.copyWith(color: color)),
          ),
          Text('${_formatLeaveDays(days)} วัน',
              style: MText.figure(16, color: color)),
        ],
      ),
    );
  }

  Widget _attachmentField() {
    if (_linkMode) {
      return TextField(
        controller: _medicalLinkController,
        keyboardType: TextInputType.url,
        style: MText.body,
        decoration: InputDecoration(
          hintText: 'วางลิงก์ไฟล์ที่นี่',
          suffixIcon: IconButton(
            tooltip: 'เอาออก',
            onPressed: () => setState(_clearAttachment),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ),
      );
    }
    final name = _attachedFileName ??
        (_medicalLinkController.text.trim().isEmpty
            ? null
            : 'มีไฟล์แนบเดิมแล้ว');
    if (name == null) {
      return OutlinedButton.icon(
        onPressed: _pickAndUploadMedicalCertificate,
        icon: const Icon(Icons.attach_file_rounded, size: 18),
        label: const Text('แนบรูปหรือไฟล์'),
      );
    }
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: MColors.accentSoft,
        borderRadius: BorderRadius.circular(MRadius.control),
      ),
      child: Row(
        children: [
          const Icon(Icons.description_outlined,
              size: 18, color: MColors.onAccentSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MText.style(14, color: MColors.onAccentSoft)),
          ),
          IconButton(
            tooltip: 'เอาออก',
            onPressed: () => setState(_clearAttachment),
            icon: const Icon(Icons.close_rounded,
                size: 18, color: MColors.onAccentSoft),
          ),
        ],
      ),
    );
  }

  Widget _phoneRow() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.phone_outlined,
              size: 18, color: MColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('เบอร์ติดต่อ ${_phone.isEmpty ? 'ยังไม่ได้ระบุ' : _phone}',
                    style: MText.body),
                Text('ใช้เบอร์จากข้อมูลบุคลากร แก้ได้ที่หน้าบัญชี',
                    style: MText.meta),
              ],
            ),
          ),
        ],
      );
}
