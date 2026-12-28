import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:school_leave_app/screens/mobile_v2/leave_report.dart';
import 'package:school_leave_app/screens/mobile_v2/report_export.dart';

Map<String, dynamic> _l(String name, String type, String start, num days,
        [String status = 'ส่งใบแล้ว']) =>
    {
      'fullName': name,
      'leaveType': type,
      'startDate': start,
      'totalDays': days,
      'status': status,
    };

void main() {
  const round = {
    'year': 2570,
    'round': 1,
    'startDate': '01/10/2569',
    'endDate': '31/03/2570'
  };
  final teachers = <Map<String, dynamic>>[
    {'id_user': 1, 'fullName': 'ครูหนึ่ง', 'position': 'ครู', 'department': 'ภาษาไทย'},
    {'id_user': 2, 'fullName': ' ครูสอง ', 'position': 'ครู', 'department': 'คณิตศาสตร์'},
    {'id_user': 9, 'fullName': 'ผู้ดูแลระบบ', 'position': 'ครู'},
  ];
  final leaves = [
    _l('ครูหนึ่ง', 'ลาป่วย', '03/12/2569', 2),
    _l('ครูหนึ่ง', 'ลาป่วย', '10/12/2569', 0.5),
    _l('ครูหนึ่ง', 'ลาพักผ่อน', '11/12/2569', 1),
    _l('ครูหนึ่ง', 'ลากิจส่วนตัว', '12/12/2569', 1, 'รอพิจารณา'),
    _l('ครูหนึ่ง', 'ลากิจส่วนตัว', '13/12/2569', 1, 'ยังไม่ส่ง'),
    _l('ครูหนึ่ง', 'ลากิจส่วนตัว', '30/09/2569', 1), // รอบก่อน
    _l('ครูสอง', 'ลากิจส่วนตัว', '31/03/2570', 1),
    _l('คนนอกทะเบียน', 'ลาป่วย', '05/01/2570', 1),
  ];
  final trips = <Map<String, dynamic>>[
    {'id_user': 1, 'members': [1, 2], 'status': 'อนุมัติ', 'startDate': '2026-12-01', 'totalDays': 2},
    {'id_user': 1, 'members': [], 'status': 'รอพิจารณา', 'startDate': '2026-12-05', 'totalDays': 1},
    {'id_user': 1, 'members': [], 'status': 'ไม่อนุมัติ', 'startDate': '2026-12-06', 'totalDays': 1},
  ];
  List<LeaveReportRow> build({String? only, bool noTrips = false}) =>
      buildLeaveReport(
          teachers: teachers,
          leaves: leaves,
          trips: noTrips ? null : trips,
          round: round,
          today: DateTime(2026, 12, 28),
          onlyName: only);
  LeaveReportRow of(List<LeaveReportRow> rows, String name) =>
      rows.firstWhere((r) => r.name == name);

  test('นับเฉพาะใบที่อนุมัติในรอบ แยกประเภท', () {
    final one = of(build(), 'ครูหนึ่ง');
    expect(one.sick, (times: 2, days: 2.5));
    expect(one.personal, (times: 0, days: 0.0));
    expect(one.other, (times: 1, days: 1.0));
    expect([one.totalTimes, one.totalDays], [2, 2.5]);
    expect(of(build(), 'ครูสอง').personal.times, 1);
  });

  test('ไม่แสดงบัญชีผู้ดูแลระบบ แต่แสดงคนที่มีใบลานอกทะเบียน', () {
    final names = build().map((r) => r.name).toList();
    expect(names, containsAll(['ครูหนึ่ง', 'ครูสอง', 'คนนอกทะเบียน']));
    expect(names, isNot(contains('ผู้ดูแลระบบ')));
  });

  test('ไปราชการนับที่อนุมัติ รวมผู้ร่วมเดินทาง คนละครั้ง', () {
    expect(of(build(), 'ครูหนึ่ง').trips, (times: 1, days: 2.0));
    expect(of(build(), 'ครูสอง').trips, (times: 1, days: 2.0));
    expect(of(build(noTrips: true), 'ครูสอง').trips, isNull);
  });

  test('ดูได้เฉพาะของตัวเอง', () {
    expect(build(only: 'ครูสอง').map((r) => r.name), ['ครูสอง']);
  });

  test('ค้นหาจากชื่อและกลุ่มสาระ', () {
    final rows = build();
    expect(rows.where((r) => r.matches('คณิต')).single.name, 'ครูสอง');
    expect(rows.where((r) => r.matches(' หนึ่ง ')).single.name, 'ครูหนึ่ง');
  });

  test('ไฟล์ส่งออกมีชื่อครบ และชื่อที่มีอักขระพิเศษไม่ทำไฟล์เสีย', () {
    final rows = [...build(), const LeaveReportRow(name: '<b>&"ครู')];
    final html = buildReportHtml(rows, round);
    final xlsx = utf8.decode(buildReportXlsx(rows, round), allowMalformed: true);
    for (final out in [html, xlsx]) {
      expect(out, contains('คนนอกทะเบียน'));
      expect(out, contains('&lt;b&gt;&amp;'));
      expect(out, isNot(contains('<b>&"ครู')));
    }
    expect(html, contains('2 / 2.5'));
  });
}
