/// ชุดสี ตัวอักษร และป้ายสถานะของ app มือถือ "แบบใหม่" (mobile_v2) เท่านั้น
///
/// แยกจาก lib/theme/app_tokens.dart เพราะ app PC และมือถือแบบเดิมใช้ชุดนั้นอยู่
/// ห้ามแก้ชุดกลางเพื่อปรับหน้าตาแบบใหม่ — แก้ที่ไฟล์นี้ที่เดียว
///
/// - สีหลักเขียวเข้ม #005139 · พื้นขาวอมเขียว · เส้นขอบเขียวเทา
/// - หัวข้อ / ปุ่ม / ตัวเลข = IBM Plex Sans Thai · เนื้อความ = Noto Sans Thai
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class MColors {
  MColors._();

  // ── พื้นผิว ──
  static const page = Color(0xFFF7FAF6);
  static const card = Color(0xFFFFFFFF);
  static const low = Color(0xFFF1F5F0);
  static const raised = Color(0xFFEBEFEA);
  static const line = Color(0xFFBEC9C1);

  // ── ตัวอักษร ──
  static const text = Color(0xFF181D1A);
  static const textSecondary = Color(0xFF3F4943);
  static const textMuted = Color(0xFF3F4943);

  // ── สีหลัก ──
  static const accent = Color(0xFF005139);
  static const accentDeep = Color(0xFF0F6B4E);
  static const accentLight = Color(0xFF86D7B3);
  static const accentSoft = Color(0xFFC9EAD8);
  static const onAccentSoft = Color(0xFF19362A);

  // ── สีความหมาย (พื้นอ่อน + ตัวอักษรบนพื้นอ่อน) ──
  static const positive = Color(0xFF15803D);
  static const positiveSoft = Color(0xFFDCFCE7);
  static const onPositiveSoft = Color(0xFF14532D);
  static const pending = Color(0xFFB45309);
  static const pendingSoft = Color(0xFFFEF3C7);
  static const onPendingSoft = Color(0xFF78350F);
  static const negative = Color(0xFFBA1A1A);
  static const negativeSoft = Color(0xFFFFDAD6);
  static const onNegativeSoft = Color(0xFF93000A);
}

/// ขนาดตัวอักษร: 11 / 12 / 14 / 16 / 20 / 24 / 28
class MText {
  MText._();

  /// ตัวหนาตั้งแต่ 500 ขึ้นไป = ฟอนต์หัวข้อ · บางกว่านั้น = ฟอนต์เนื้อความ
  static TextStyle font({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
  }) {
    final heading = (fontWeight ?? FontWeight.w400).value >= 500;
    return heading
        ? GoogleFonts.ibmPlexSansThai(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            height: height)
        : GoogleFonts.notoSansThai(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            height: height);
  }

  static TextStyle style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = MColors.text,
    double? height,
  }) =>
      font(fontSize: size, fontWeight: weight, color: color, height: height);

  /// ตัวเลข — ความกว้างหลักเท่ากัน ให้เรียงตรงกัน
  static TextStyle figure(double size,
          {Color color = MColors.text, FontWeight weight = FontWeight.w600}) =>
      style(size, weight: weight, color: color)
          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// หัวข้อหน้า
  static TextStyle get headline =>
      style(24, weight: FontWeight.w600, height: 32 / 24);
  static TextStyle get title => style(16, weight: FontWeight.w600);
  static TextStyle get section => style(16, weight: FontWeight.w600);
  static TextStyle get body => style(14);
  static TextStyle get label => style(14, weight: FontWeight.w600);
  static TextStyle get secondary => style(13, color: MColors.textSecondary);
  static TextStyle get meta => style(12, color: MColors.textMuted);
}

class MRadius {
  MRadius._();

  static const control = 8.0;
  static const card = 12.0;
  static const sheet = 20.0;
}

/// กรอบการ์ดมาตรฐาน: พื้นขาว + เส้นขอบ ไม่มีเงา
BoxDecoration mCardDecoration({double radius = MRadius.card}) => BoxDecoration(
      color: MColors.card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: MColors.line),
    );

/// สถานะ 3 กลุ่มของใบลา
enum MTone { approved, pending, returned }

/// ป้ายสถานะแบบเม็ดยา: ไอคอน + ข้อความ บนพื้นสีอ่อนตามความหมาย
class MStatusPill extends StatelessWidget {
  final String text;
  final MTone tone;
  final bool large;

  const MStatusPill(this.text,
      {super.key, required this.tone, this.large = false});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (tone) {
      MTone.approved => (
          MColors.positiveSoft,
          MColors.onPositiveSoft,
          Icons.check_circle_outline_rounded
        ),
      MTone.pending => (
          MColors.pendingSoft,
          MColors.onPendingSoft,
          Icons.schedule_rounded
        ),
      MTone.returned => (
          MColors.negativeSoft,
          MColors.onNegativeSoft,
          Icons.cancel_outlined
        ),
    };
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: large ? 12 : 8, vertical: large ? 6 : 4),
      decoration: BoxDecoration(
          color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: large ? 16 : 13, color: fg),
          const SizedBox(width: 4),
          Text(text,
              maxLines: 1,
              style: MText.style(large ? 14 : 12,
                  weight: FontWeight.w500, color: fg)),
        ],
      ),
    );
  }
}

/// ThemeData ของแบบใหม่ — ครอบเฉพาะหน้าใน mobile_v2 ไม่ใช่ทั้ง app
ThemeData buildMobileTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: MColors.accent,
    primary: MColors.accent,
    onPrimary: Colors.white,
    secondaryContainer: MColors.accentSoft,
    onSecondaryContainer: MColors.onAccentSoft,
    surface: MColors.card,
    onSurface: MColors.text,
    onSurfaceVariant: MColors.textSecondary,
    outline: MColors.line,
    outlineVariant: MColors.line,
    error: MColors.negative,
  );
  final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MRadius.control));
  final buttonText = MText.font(fontSize: 14, fontWeight: FontWeight.w600);
  const minSize = Size(64, 48);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(MRadius.control),
        borderSide: BorderSide(color: c, width: w),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: MColors.page,
    textTheme: GoogleFonts.notoSansThaiTextTheme()
        .apply(bodyColor: MColors.text, displayColor: MColors.text),
    dividerTheme: const DividerThemeData(color: MColors.line, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          backgroundColor: MColors.accent,
          foregroundColor: Colors.white,
          shape: shape,
          textStyle: buttonText,
          minimumSize: minSize),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
          backgroundColor: MColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: shape,
          textStyle: buttonText,
          minimumSize: minSize),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          backgroundColor: MColors.card,
          foregroundColor: MColors.accent,
          side: const BorderSide(color: MColors.line),
          shape: shape,
          textStyle: buttonText,
          minimumSize: minSize),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
          foregroundColor: MColors.accent,
          shape: shape,
          textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MColors.card,
      hintStyle: MText.body.copyWith(color: MColors.textMuted),
      border: border(MColors.line),
      enabledBorder: border(MColors.line),
      focusedBorder: border(MColors.accent, 1.5),
      errorBorder: border(MColors.negative),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: MColors.text,
      contentTextStyle: MText.style(14, color: MColors.page),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MRadius.card)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: MColors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MRadius.sheet)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: MColors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(MRadius.sheet)),
      ),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: MColors.accent),
  );
}
