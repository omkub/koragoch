/// ไฟล์ PDF (หน้าพิมพ์) และ Excel ของรายงานสรุปการลา
///
/// รูปแบบตรงกับปุ่มเดียวกันใน app PC (report_overview_screen.dart)
/// แยกมาเพราะไฟล์นั้นใช้ร่วมกับ PC และมือถือแบบเดิม
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../services/firebase_service.dart';
import 'leave_report.dart';

String reportFileName(Map<String, dynamic> round) =>
    'สรุปการลา_งบประมาณ_${round['year'] ?? ''}_รอบที่_${round['round'] ?? ''}.xlsx';

const reportXlsxMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Uint8List buildReportXlsx(
    List<LeaveReportRow> rows, Map<String, dynamic> round) {
  Uint8List bytes(String v) => Uint8List.fromList(utf8.encode(v.trim()));
  return _ZipWriter.store({
    '[Content_Types].xml': bytes(_contentTypesXml),
    '_rels/.rels': bytes(_rootRelsXml),
    'xl/workbook.xml': bytes(_workbookXml),
    'xl/_rels/workbook.xml.rels': bytes(_workbookRelsXml),
    'xl/styles.xml': bytes(_stylesXml),
    'xl/worksheets/sheet1.xml': bytes(_worksheetXml(rows, round)),
  });
}

String _esc(dynamic value) =>
    const HtmlEscape().convert(value?.toString() ?? '');

/// หน้า A4 แนวนอน เปิดแล้วสั่งพิมพ์ / บันทึก PDF ให้เอง
String buildReportHtml(List<LeaveReportRow> rows, Map<String, dynamic> round) {
  final roundTitle =
      'ปีงบ ${_esc(round['year'])} - รอบที่ ${_esc(round['round'])}';
  final dateRange =
      '${_esc(FirebaseService.formatThaiDate(round['startDate']))} - ${_esc(FirebaseService.formatThaiDate(round['endDate']))}';
  String n(num v) => v == 0 ? '-' : formatCount(v);

  final body = rows.map((r) => '''
        <tr>
          <td class="name"><strong>${_esc(r.name)}</strong><br><span>${_esc(r.subtitle)}</span></td>
          <td>${n(r.sick.times)}</td>
          <td>${n(r.sick.days)}</td>
          <td>${n(r.personal.times)}</td>
          <td>${n(r.personal.days)}</td>
          <td>${n(r.maternity.times)}</td>
          <td>${n(r.maternity.days)}</td>
          <td><strong>${r.totalTimes} / ${formatCount(r.totalDays)}</strong></td>
        </tr>
      ''').join();

  return '''
<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=900">
  <title>รายงานสรุปการลา</title>
  <style>
    @page { size: A4 landscape; margin: 12mm; }
    body { font-family: "Sarabun", Arial, sans-serif; color: #0f172a; margin: 0; }
    .toolbar { padding: 12px; background: #0f172a; text-align: right; }
    .toolbar button { background: white; border: 0; border-radius: 8px; padding: 9px 14px; font-weight: 700; cursor: pointer; }
    h1 { margin: 18px 0 4px; font-size: 22px; text-align: center; }
    .subtitle { text-align: center; color: #475569; margin-bottom: 18px; font-size: 13px; }
    table { width: 100%; border-collapse: collapse; font-size: 12px; }
    th, td { border: 1px solid #cbd5e1; padding: 7px 8px; text-align: center; vertical-align: middle; }
    th { background: #f1f5f9; font-weight: 700; }
    .name { text-align: left; min-width: 190px; }
    .name span { color: #64748b; font-size: 11px; }
    @media print { .toolbar { display: none; } h1 { margin-top: 0; } }
  </style>
</head>
<body>
  <div class="toolbar"><button onclick="window.print()">พิมพ์ / บันทึก PDF</button></div>
  <h1>รายงานสรุปการลา</h1>
  <div class="subtitle">$roundTitle<br>ช่วงวันที่ $dateRange</div>
  <table>
    <thead>
      <tr>
        <th rowspan="2">ชื่อ - สกุล / ตำแหน่ง</th>
        <th colspan="2">ลาป่วย</th>
        <th colspan="2">ลากิจ</th>
        <th colspan="2">ลาคลอด</th>
        <th rowspan="2">รวม (ครั้ง / วัน)</th>
      </tr>
      <tr>
        <th>ครั้ง</th><th>วัน</th>
        <th>ครั้ง</th><th>วัน</th>
        <th>ครั้ง</th><th>วัน</th>
      </tr>
    </thead>
    <tbody>$body</tbody>
  </table>
  <script>setTimeout(function(){ window.print(); }, 400);</script>
</body>
</html>
''';
  }

String _cellRef(int row, int col) {
  var column = '';
  var n = col;
  while (n > 0) {
    final remainder = (n - 1) % 26;
    column = String.fromCharCode(65 + remainder) + column;
    n = (n - remainder - 1) ~/ 26;
  }
  return '$column$row';
}

String _xlsxCell(int row, int col, dynamic value, {required int style}) {
  final ref = _cellRef(row, col);
  if (value is num) {
    return '<c r="$ref" s="$style"><v>${formatCount(value)}</v></c>';
  }
  return '<c r="$ref" s="$style" t="inlineStr"><is><t>${_esc(value)}</t></is></c>';
}

String _worksheetXml(
  List<LeaveReportRow> rows,
  Map<String, dynamic> currentViewRound,
) {
  final year = (currentViewRound['year'] ?? '').toString();
  final startDate =
      FirebaseService.formatThaiDate(currentViewRound['startDate']);
  final endDate = FirebaseService.formatThaiDate(currentViewRound['endDate']);
  final dateRange = '$startDate - $endDate';
  final buffer = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write('<cols>')
    ..write('<col min="1" max="1" width="8" customWidth="1"/>')
    ..write('<col min="2" max="2" width="32" customWidth="1"/>')
    ..write('<col min="3" max="3" width="8" customWidth="1"/>')
    ..write('<col min="4" max="4" width="12" customWidth="1"/>')
    ..write('<col min="5" max="10" width="8" customWidth="1"/>')
    ..write('<col min="11" max="11" width="18" customWidth="1"/>')
    ..write('</cols>')
    ..write('<sheetData>');

  buffer
    ..write('<row r="1" ht="22" customHeight="1">')
    ..write(_xlsxCell(1, 1, 'แบบสรุปการลา', style: 2))
    ..write('</row>')
    ..write('<row r="2" ht="21" customHeight="1">')
    ..write(_xlsxCell(2, 1, 'ประจำปีงบประมาณ $year ($dateRange)', style: 3))
    ..write('</row>')
    ..write('<row r="3" ht="10" customHeight="1"></row>')
    ..write('<row r="4" ht="22" customHeight="1">')
    ..write(_xlsxCell(4, 5, '( $dateRange )', style: 3))
    ..write(_xlsxCell(4, 6, '', style: 3))
    ..write(_xlsxCell(4, 7, '', style: 3))
    ..write(_xlsxCell(4, 8, '', style: 3))
    ..write(_xlsxCell(4, 9, '', style: 3))
    ..write(_xlsxCell(4, 10, '', style: 3))
    ..write('</row>')
    ..write('<row r="5" ht="28" customHeight="1">')
    ..write(_xlsxCell(5, 1, 'ลำดับที่', style: 1))
    ..write(_xlsxCell(5, 2, 'ชื่อ-สกุล', style: 1))
    ..write(_xlsxCell(5, 3, 'เลข', style: 1))
    ..write(_xlsxCell(5, 4, 'ไปราชการ', style: 1))
    ..write(_xlsxCell(5, 5, 'ลาป่วย', style: 1))
    ..write(_xlsxCell(5, 6, '', style: 1))
    ..write(_xlsxCell(5, 7, 'ลากิจ', style: 1))
    ..write(_xlsxCell(5, 8, '', style: 1))
    ..write(_xlsxCell(5, 9, 'รวมลา', style: 1))
    ..write(_xlsxCell(5, 10, '', style: 1))
    ..write(_xlsxCell(5, 11, 'ลงชื่อ', style: 1))
    ..write('</row>')
    ..write('<row r="6" ht="22" customHeight="1">')
    ..write(_xlsxCell(6, 1, '', style: 1))
    ..write(_xlsxCell(6, 2, '', style: 1))
    ..write(_xlsxCell(6, 3, '', style: 1))
    ..write(_xlsxCell(6, 4, 'ครั้ง', style: 1))
    ..write(_xlsxCell(6, 5, 'ครั้ง', style: 1))
    ..write(_xlsxCell(6, 6, 'วัน', style: 1))
    ..write(_xlsxCell(6, 7, 'ครั้ง', style: 1))
    ..write(_xlsxCell(6, 8, 'วัน', style: 1))
    ..write(_xlsxCell(6, 9, 'ครั้ง', style: 1))
    ..write(_xlsxCell(6, 10, 'วัน', style: 1))
    ..write(_xlsxCell(6, 11, '', style: 1))
    ..write('</row>');

  for (var i = 0; i < rows.length; i++) {
    final rowNumber = i + 7;
    final row = rows[i];
    buffer
      ..write('<row r="$rowNumber" ht="21" customHeight="1">')
      ..write(_xlsxCell(rowNumber, 1, i + 1, style: 0))
      ..write(_xlsxCell(rowNumber, 2, row.name, style: 4))
      ..write(_xlsxCell(rowNumber, 3, 0, style: 0))
      ..write(_xlsxCell(rowNumber, 4, row.trips?.times ?? '', style: 0))
      ..write(_xlsxCell(rowNumber, 5, row.sick.times, style: 0))
      ..write(_xlsxCell(rowNumber, 6, row.sick.days, style: 0))
      ..write(_xlsxCell(rowNumber, 7, row.personal.times, style: 0))
      ..write(_xlsxCell(rowNumber, 8, row.personal.days, style: 0))
      ..write(_xlsxCell(rowNumber, 9, row.totalTimes, style: 0))
      ..write(_xlsxCell(rowNumber, 10, row.totalDays, style: 0))
      ..write(_xlsxCell(rowNumber, 11, '', style: 0))
      ..write('</row>');
  }

  const mergeCount = 10;
  buffer
    ..write('</sheetData>')
    ..write('<mergeCells count="$mergeCount">')
    ..write('<mergeCell ref="A1:K1"/>')
    ..write('<mergeCell ref="A2:K2"/>')
    ..write('<mergeCell ref="E4:J4"/>')
    ..write('<mergeCell ref="A5:A6"/>')
    ..write('<mergeCell ref="B5:B6"/>')
    ..write('<mergeCell ref="C5:C6"/>')
    ..write('<mergeCell ref="E5:F5"/>')
    ..write('<mergeCell ref="G5:H5"/>')
    ..write('<mergeCell ref="I5:J5"/>')
    ..write('<mergeCell ref="K5:K6"/>')
    ..write('</mergeCells>')
    ..write('</worksheet>');
  return buffer.toString();
}

const String _contentTypesXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>
''';

const String _rootRelsXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>
''';

const String _workbookXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="รายงานสรุปการลา" sheetId="1" r:id="rId1"/></sheets>
</workbook>
''';

const String _workbookRelsXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>
''';

const String _stylesXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="4"><font><sz val="16"/><name val="TH SarabunPSK"/></font><font><b/><sz val="16"/><name val="TH SarabunPSK"/></font><font><b/><sz val="18"/><name val="TH SarabunPSK"/></font><font><b/><sz val="16"/><name val="TH SarabunPSK"/></font></fonts>
  <fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFFFFFFF"/><bgColor indexed="64"/></patternFill></fill></fills>
  <borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/><diagonal/></border></borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="5"><xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf><xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf><xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf><xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf></cellXfs>
</styleSheet>
''';

class _ZipWriter {
  static Uint8List store(Map<String, Uint8List> files) {
    final bytes = <int>[];
    final centralDirectory = <int>[];

    files.forEach((name, data) {
      final nameBytes = utf8.encode(name);
      final offset = bytes.length;
      final crc = _crc32(data);

      _u32(bytes, 0x04034b50);
      _u16(bytes, 20);
      _u16(bytes, 0x0800);
      _u16(bytes, 0);
      _u16(bytes, 0);
      _u16(bytes, 0);
      _u32(bytes, crc);
      _u32(bytes, data.length);
      _u32(bytes, data.length);
      _u16(bytes, nameBytes.length);
      _u16(bytes, 0);
      bytes.addAll(nameBytes);
      bytes.addAll(data);

      _u32(centralDirectory, 0x02014b50);
      _u16(centralDirectory, 20);
      _u16(centralDirectory, 20);
      _u16(centralDirectory, 0x0800);
      _u16(centralDirectory, 0);
      _u16(centralDirectory, 0);
      _u16(centralDirectory, 0);
      _u32(centralDirectory, crc);
      _u32(centralDirectory, data.length);
      _u32(centralDirectory, data.length);
      _u16(centralDirectory, nameBytes.length);
      _u16(centralDirectory, 0);
      _u16(centralDirectory, 0);
      _u16(centralDirectory, 0);
      _u16(centralDirectory, 0);
      _u32(centralDirectory, 0);
      _u32(centralDirectory, offset);
      centralDirectory.addAll(nameBytes);
    });

    final centralDirectoryOffset = bytes.length;
    bytes.addAll(centralDirectory);

    _u32(bytes, 0x06054b50);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, files.length);
    _u16(bytes, files.length);
    _u32(bytes, centralDirectory.length);
    _u32(bytes, centralDirectoryOffset);
    _u16(bytes, 0);

    return Uint8List.fromList(bytes);
  }

  static void _u16(List<int> out, int value) {
    out.add(value & 0xff);
    out.add((value >> 8) & 0xff);
  }

  static void _u32(List<int> out, int value) {
    out.add(value & 0xff);
    out.add((value >> 8) & 0xff);
    out.add((value >> 16) & 0xff);
    out.add((value >> 24) & 0xff);
  }

  static int _crc32(List<int> data) {
    var crc = 0xffffffff;
    for (final byte in data) {
      crc = _crcTable[(crc ^ byte) & 0xff] ^ (crc >> 8);
    }
    return (crc ^ 0xffffffff) & 0xffffffff;
  }

  static final List<int> _crcTable = List<int>.generate(256, (i) {
    var crc = i;
    for (var j = 0; j < 8; j++) {
      crc = (crc & 1) != 0 ? 0xedb88320 ^ (crc >> 1) : crc >> 1;
    }
    return crc;
  });
}
