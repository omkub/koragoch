/// ของจริงสำหรับเว็บ — ใช้ DOM และ JS interop
///
/// โค้ดในไฟล์นี้ย้ายมาจากหน้าจอ/service เดิมแบบยกมาทั้งดุ้น พฤติกรรมจึงเหมือนเดิม
/// ทุกประการ เปลี่ยนแค่ "ที่อยู่" ให้มารวมกันจุดเดียว
/// ดูเหตุผลที่ต้องแยกไฟล์ได้ที่ web_platform.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;

/// ยิง GET แบบ no-cors ทิ้งไว้ ไม่สนใจผลลัพธ์
///
/// ใช้กับ Apps Script ที่ตอบกลับเป็น HTTP 302 เสมอ จึงอ่านผลไม่ได้อยู่แล้ว
/// ขอแค่ให้คำสั่งไปถึงปลายทางก็พอ
void fireAndForgetGet(String url) {
  final String jsCode =
      "fetch(${jsonEncode(url)}, {method:'GET', mode:'no-cors'}).catch(function(){});";
  globalContext.callMethod<JSAny>('eval'.toJS, jsCode.toJS);
}

/// เรียก Apps Script แล้วรอผลกลับมาเป็น JSON ผ่านเทคนิค JSONP
///
/// บนเว็บเรียก http.get ตรง ๆ ไม่ได้เพราะติด CORS จึงต้องแทรก <script> แล้วให้
/// ปลายทางเรียก callback กลับมาแทน
Future<Map<String, dynamic>> jsonpGet(
  String url, {
  Duration timeout = const Duration(seconds: 45),
}) async {
  final completer = Completer<String>();
  final callbackName = 'lineCb_${DateTime.now().microsecondsSinceEpoch}';
  final separator = url.contains('?') ? '&' : '?';
  final callbackUrl = '$url${separator}callback=$callbackName';

  globalContext[callbackName] = ((JSAny? data) {
    if (!completer.isCompleted) {
      completer.complete(
          data != null ? jsonEncode((data as JSObject).dartify()) : '{}');
    }
  }).toJS;

  final script = web.document.createElement('script') as web.HTMLScriptElement
    ..src = callbackUrl
    ..async = true;

  script.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.complete(jsonEncode({
        'status': 'error',
        'message': 'Cannot reach Apps Script',
      }));
    }
  });

  web.document.body?.append(script);

  Future.delayed(timeout, () {
    if (!completer.isCompleted) {
      completer.complete(jsonEncode({
        'status': 'error',
        'message': 'Apps Script timeout',
      }));
    }
  });

  try {
    final result = await completer.future;
    final decoded = jsonDecode(result);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    if (decoded is List) {
      return {'status': 'error', 'isList': true, 'data': decoded};
    }
    return <String, dynamic>{'status': 'error', 'message': 'Invalid response'};
  } finally {
    globalContext[callbackName] = null;
    script.remove();
  }
}

/// ข้อมูลเบราว์เซอร์ของผู้ใช้ สำหรับเก็บลงประวัติการเข้าใช้งาน
String get platformUserAgent => web.window.navigator.userAgent;

/// เปิดหน้า HTML ที่สร้างขึ้นเองในแท็บใหม่ (ใช้กับหน้าพิมพ์/ดูตัวอย่างรายงาน)
///
/// คืน false เมื่อเบราว์เซอร์บล็อก pop-up เพื่อให้หน้าจอแจ้งผู้ใช้ได้
bool openHtmlInNewTab(String htmlContent) {
  final blob = web.Blob(
    [htmlContent.toJS].toJS,
    web.BlobPropertyBag(type: 'text/html;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final popup = web.window.open(url, '_blank');

  if (popup == null) {
    web.URL.revokeObjectURL(url);
    return false;
  }

  // ปล่อยให้แท็บใหม่โหลดเสร็จก่อนค่อยคืนหน่วยความจำ
  Future.delayed(
      const Duration(seconds: 20), () => web.URL.revokeObjectURL(url));
  return true;
}

/// สั่งให้เบราว์เซอร์ดาวน์โหลดไฟล์จากข้อมูลในหน่วยความจำ
bool downloadBytes(List<int> bytes, String fileName, String mimeType) {
  final blob = web.Blob(
    [Uint8List.fromList(bytes).toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
  return true;
}

/// เปิดหน้าต่างเลือกรูป แล้วย่อขนาดให้ก่อนคืนเป็น data URL
///
/// ย่อฝั่งผู้ใช้ก่อนอัปโหลดเพื่อไม่ให้ไฟล์ใหญ่เกินจำเป็น
/// คืน null เมื่อผู้ใช้กดยกเลิก
Future<String?> pickAndCompressImage({
  int maxSize = 350,
  double quality = 0.85,
}) {
  final completer = Completer<String?>();

  final uploadInput =
      web.document.createElement('input') as web.HTMLInputElement
        ..type = 'file'
        ..accept = 'image/*';

  uploadInput.onChange.listen((_) {
    final files = uploadInput.files;
    if (files == null || files.length == 0) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }

    final reader = web.FileReader();
    reader.readAsDataURL(files.item(0)!);

    reader.onLoadEnd.listen((_) {
      // แปลงผ่าน JSString ไม่ใช่ cast ตรง ๆ เป็น String
      // เพราะการ cast ข้ามฝั่ง JS/Dart ให้ผลไม่เหมือนกันระหว่าง JS กับ WebAssembly
      final img = web.document.createElement('img') as web.HTMLImageElement
        ..src = (reader.result as JSString).toDart;

      img.onLoad.listen((_) {
        int width = img.naturalWidth;
        int height = img.naturalHeight;
        if (width > height) {
          if (width > maxSize) {
            height = (height * maxSize / width).round();
            width = maxSize;
          }
        } else {
          if (height > maxSize) {
            width = (width * maxSize / height).round();
            height = maxSize;
          }
        }

        final canvas =
            web.document.createElement('canvas') as web.HTMLCanvasElement
              ..width = width
              ..height = height;
        final ctx = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
        ctx.drawImage(img, 0, 0, width.toDouble(), height.toDouble());

        if (!completer.isCompleted) {
          completer.complete(canvas.toDataURL('image/jpeg', quality.toJS));
        }
      });
    });
  });

  uploadInput.click();
  return completer.future;
}

/// ข้อมูลการติดตั้งแอป (PWA) จาก index.html — koragochInstallInfo
/// {canPrompt, installed, standalone, ios, android, inAppBrowser, safari}
Map<String, dynamic> installInfo() {
  try {
    final raw = globalContext.callMethod<JSString?>('koragochInstallInfo'.toJS);
    if (raw == null) return const {};
    return Map<String, dynamic>.from(jsonDecode(raw.toDart) as Map);
  } catch (_) {
    return const {};
  }
}

/// โหลดแอปเวอร์ชันใหม่ — ดึงไฟล์หลักแบบข้ามแคชก่อน แล้วรีโหลดหน้า
/// (koragochReload ใน web/index.html)
void reloadApp() {
  try {
    globalContext.callMethod<JSAny?>('koragochReload'.toJS);
  } catch (_) {
    web.window.location.reload();
  }
}

/// ปิดหน้า "กำลังเข้าสู่ระบบ" ที่คลุมอยู่ตอนกลับเข้า app มือถือ
/// (koragochResumeDone ใน web/index.html — ไม่ได้ขึ้นอยู่ = ไม่ทำอะไร)
void hideResumeScreen() {
  try {
    globalContext.callMethod<JSAny?>('koragochResumeDone'.toJS);
  } catch (_) {}
}

/// สถานะแจ้งเตือนแบบแอปของเครื่องนี้ (koragochPushState ใน web/index.html)
/// 'on' | 'off' | 'denied' | 'unsupported' | 'needs-install'
Future<String> pushState() => _callPromise('koragochPushState');

/// ขอสิทธิ์แจ้งเตือนอย่างเดียว → 'granted' | 'denied' | 'default' | 'unsupported'
/// เรียกทันทีในปุ่มที่ผู้ใช้แตะ ก่อนโหลดอะไร (Safari ต้องการ)
Future<String> pushPermission() => _callPromise('koragochPushPermission');

/// เคยตอบเรื่องแจ้งเตือนแล้วหรือยัง ('default' = ยังไม่เคยถาม)
String pushPermissionState() {
  try {
    return globalContext
        .callMethod<JSString>('koragochPushPermissionState'.toJS)
        .toDart;
  } catch (_) {
    return 'unsupported';
  }
}

/// ขอสิทธิ์ + สมัครรับแจ้งเตือน → JSON ของ subscription หรือ 'denied' / 'error:...'
Future<String> pushEnable(String publicKey) =>
    _callPromise('koragochPushEnable', publicKey);

/// เลิกรับแจ้งเตือนบนเครื่องนี้ → endpoint เดิม (หรือ '')
Future<String> pushDisable() => _callPromise('koragochPushDisable');

Future<String> _callPromise(String fn, [String? arg]) async {
  try {
    final p = arg == null
        ? globalContext.callMethod<JSPromise<JSString>>(fn.toJS)
        : globalContext.callMethod<JSPromise<JSString>>(fn.toJS, arg.toJS);
    return (await p.toDart).toDart;
  } catch (e) {
    return 'error:$e';
  }
}

/// เปิดหน้าต่างติดตั้งของเบราว์เซอร์ (Chrome / Edge บน Android และ PC)
/// คืน 'accepted' | 'dismissed' | 'unavailable' (ไม่มีหน้าต่างนี้ เช่น iPhone)
Future<String> promptInstall() async {
  try {
    final result = globalContext
        .callMethod<JSPromise<JSString>>('koragochPromptInstall'.toJS);
    return (await result.toDart).toDart;
  } catch (_) {
    return 'unavailable';
  }
}


/// สร้างลิงก์เข้าสู่เว็บโรงเรียน (/central/) พร้อมส่งต่อ Supabase Session (Single Sign-On)
/// และรหัสโรงเรียนของผู้ใช้ (id_school) เพื่อให้เปิดเข้าโรงเรียนตัวเองได้ทันทีโดยไม่ต้องล็อกอินซ้ำ
String resolveSchoolWebUrl({
  String? accessToken,
  String? refreshToken,
  int? schoolId,
  bool embedded = true,
  String subPath = '',
}) {
  final origin = web.window.location.origin;
  final cleanSub = subPath.startsWith('/') ? subPath.substring(1) : subPath;
  final basePath = '$origin/central/';

  final queryParts = <String>[
    'embedded=${embedded ? '1' : '0'}',
    if (schoolId != null) 'school_id=$schoolId',
    if (accessToken != null && accessToken.isNotEmpty)
      'sso_access_token=${Uri.encodeComponent(accessToken)}',
    if (refreshToken != null && refreshToken.isNotEmpty)
      'sso_refresh_token=${Uri.encodeComponent(refreshToken)}',
  ];

  final queryStr = queryParts.isNotEmpty ? '?${queryParts.join('&')}' : '';
  final hashStr = cleanSub.isNotEmpty ? '#/$cleanSub' : '';
  return '$basePath$queryStr$hashStr';
}

/// เปิดลิงก์เว็บโรงเรียนในแท็บปัจจุบันหรือแท็บใหม่
void openUrlInBrowser(String url, {bool sameTab = false}) {
  web.window.open(url, sameTab ? '_self' : '_blank');
}

/// ดึง refresh_token จาก URL (sso_refresh_token) หรือจาก localStorage ของเว็บโรงเรียน (/central/)
/// เพื่อให้ระบบวันลาเชื่อมเซสชัน (SSO) เข้าหน้าหลักได้ทันทีโดยไม่ต้องล็อกอินซ้ำ
String? consumeIncomingSsoRefreshToken() {
  try {
    String? tokenFromUrl;

    // 1. ตรวจจาก query (?sso_refresh_token=...) และ hash (#sso_refresh_token=...)
    final search = web.window.location.search;
    if (search.isNotEmpty) {
      final cleanSearch = search.startsWith('?') ? search.substring(1) : search;
      final params = Uri.splitQueryString(cleanSearch);
      tokenFromUrl = params['sso_refresh_token'];
    }

    final hash = web.window.location.hash;
    if ((tokenFromUrl == null || tokenFromUrl.isEmpty) && hash.isNotEmpty) {
      final cleanHash = hash.startsWith('#') ? hash.substring(1) : hash;
      final queryPart =
          cleanHash.contains('?') ? cleanHash.split('?').last : cleanHash;
      try {
        final params = Uri.splitQueryString(queryPart);
        tokenFromUrl = params['sso_refresh_token'];
      } catch (_) {}
    }

    if (tokenFromUrl != null && tokenFromUrl.isNotEmpty) {
      // ล้างพารามิเตอร์ SSO ออกจาก URL บนแถบที่อยู่เพื่อความสะอาดและปลอดภัย
      try {
        final cleanPath = web.window.location.pathname;
        web.window.history.replaceState(null, '', cleanPath);
      } catch (_) {}
      return tokenFromUrl;
    }

    // 2. หากไม่มีใน URL ให้ตรวจจาก localStorage ของเว็บโรงเรียน (koragoch-central-auth)
    final rawSession = web.window.localStorage.getItem('koragoch-central-auth');
    if (rawSession != null && rawSession.isNotEmpty) {
      final decoded = jsonDecode(rawSession);
      if (decoded is Map) {
        final directRefresh = decoded['refresh_token']?.toString();
        if (directRefresh != null && directRefresh.isNotEmpty) {
          return directRefresh;
        }
        final currentSession = decoded['currentSession'];
        if (currentSession is Map) {
          final nestedRefresh = currentSession['refresh_token']?.toString();
          if (nestedRefresh != null && nestedRefresh.isNotEmpty) {
            return nestedRefresh;
          }
        }
      }
    }
  } catch (_) {}
  return null;
}

/// ล้างเซสชัน SSO ใน localStorage ของเบราว์เซอร์เมื่อผู้ใช้ออกจากระบบ
void clearBrowserSsoStorage() {
  try {
    web.window.localStorage.removeItem('koragoch-central-auth');
    web.window.localStorage.removeItem('sb-uziajblqlbrvqmxvizsi-auth-token');
  } catch (_) {}
}
