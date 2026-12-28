/// หน้าล็อกอินของแบบใหม่ (mobile_v2) — ชื่อผู้ใช้ หรือเลขบัตรประชาชน
///
/// เลขบัตร: เริ่มด้วยเลขบัตรอย่างเดียว server ตอบว่าต้องใช้รหัสผ่านจึงขึ้นช่องให้กรอก
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/citizen_id_service.dart';
import '../../widgets/install_app_button.dart';
import '../../widgets/school_logo.dart';
import '../responsive_layout.dart';
import 'mobile_login_service.dart';
import 'theme/m_tokens.dart';
import 'widgets/m_login_sheets.dart';

class MobileLoginScreen extends StatelessWidget {
  const MobileLoginScreen({super.key});

  // ครอบชุดสีไว้นอก State ให้แผ่นที่เปิดจากในหน้าได้สีเดียวกัน
  @override
  Widget build(BuildContext context) =>
      Theme(data: buildMobileTheme(), child: const _LoginView());
}

class _LoginView extends StatefulWidget {
  const _LoginView();

  @override
  State<_LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<_LoginView> {
  final _service = MobileLoginService();
  final _username = TextEditingController();
  final _citizenId = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _citizen = true;
  bool _needPassword = false;
  bool _remember = false;
  bool _hidden = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  String? _logo;
  String _school = '';

  bool get _showPassword => !_citizen || _needPassword;

  @override
  void initState() {
    super.initState();
    MobileLoginService.saved().then((s) {
      if (!mounted || !s.remember) return;
      setState(() {
        _remember = true;
        _username.text = s.username;
        _password.text = s.password;
        _citizenId.text = CitizenIdService.format(s.citizenId);
        _logo = s.logo;
        _school = s.school;
      });
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _citizenId.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _setMode(bool citizen) {
    if (_citizen == citizen || _busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _citizen = citizen;
      _needPassword = false;
      _error = null;
      _notice = null;
    });
  }

  Future<void> _login() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final entered = await _service.login(
        citizen: _citizen,
        identifier: _citizen ? _citizenId.text : _username.text,
        password: _password.text,
        needPassword: _needPassword,
        remember: _remember,
        askNewPassword: () => askNewPassword(context),
        askCidChoice: () => askCidResetChoice(context),
      );
      if (!mounted) return;
      if (entered) {
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const ResponsiveLayout()));
        return;
      }
      setState(() => _busy = false);
    } on LoginProblem catch (e) {
      if (!mounted) return;
      final opening = e.askPassword && !_needPassword;
      setState(() {
        _busy = false;
        if (opening) {
          _needPassword = true;
          _notice = e.message;
        } else {
          _error = e.message;
        }
      });
      if (opening) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _passwordFocus.requestFocus());
      }
    }
  }

  Future<void> _forgot() async {
    final sent = await showForgotPassword(context,
        initial: _citizen ? _citizenId.text : _username.text);
    if (sent == null || !mounted) return;
    setState(() {
      _password.clear();
      _error = null;
      _notice = sent;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            _header(),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _tabs(),
                      const SizedBox(height: 16),
                      _form(),
                      const SizedBox(height: 16),
                      // ซ่อนเองถ้าเปิดจากแอปที่ติดตั้งแล้ว
                      const InstallAppButton(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: EdgeInsets.fromLTRB(
          24, MediaQuery.paddingOf(context).top + 32, 24, 24),
      decoration: const BoxDecoration(
        color: MColors.accent,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // โลโก้โรงเรียนมีหลายสี วางบนพื้นขาวให้เห็นชัด
              color: _logo == null ? MColors.accentDeep : MColors.card,
              shape: BoxShape.circle,
              border: Border.all(color: MColors.accentLight),
            ),
            child: ClipOval(
              child: SchoolLogo(
                  dataUrl: _logo,
                  size: _logo == null ? 36 : 56,
                  iconColor: Colors.white),
            ),
          ),
          const SizedBox(height: 12),
          Text('ระบบวันลา',
              style: MText.style(28,
                  weight: FontWeight.w600, color: Colors.white)),
          const SizedBox(height: 4),
          Text('ใบลาและไปราชการของครูและบุคลากร',
              textAlign: TextAlign.center,
              style: MText.style(14, color: MColors.accentSoft)),
          if (_school.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(_school,
                textAlign: TextAlign.center,
                style: MText.style(12,
                    weight: FontWeight.w500, color: MColors.accentLight)),
          ],
        ],
      ),
    );
  }

  Widget _tabs() {
    Widget tab(String label, bool citizen) {
      final on = _citizen == citizen;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _setMode(citizen),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? MColors.card : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border:
                    Border.all(color: on ? MColors.line : Colors.transparent),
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
      child: Row(
          children: [tab('เลขบัตรประชาชน', true), tab('ชื่อผู้ใช้งาน', false)]),
    );
  }

  Widget _form() => Container(
        padding: const EdgeInsets.all(16),
        decoration: mCardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_citizen)
              LoginField(
                key: const ValueKey('cid'),
                label: 'เลขประจำตัวประชาชน 13 หลัก',
                hint: 'x-xxxx-xxxxx-xx-x',
                icon: Icons.badge_outlined,
                controller: _citizenId,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                onChanged: _formatCitizenId,
                onSubmitted: _login,
              )
            else
              LoginField(
                key: const ValueKey('user'),
                label: 'ชื่อผู้ใช้งาน',
                hint: 'ชื่อผู้ใช้ที่ได้จากโรงเรียน',
                icon: Icons.person_outline_rounded,
                controller: _username,
                enabled: !_busy,
                onSubmitted: _passwordFocus.requestFocus,
              ),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              _Banner(_notice!, error: false),
            ],
            if (_showPassword) ...[
              const SizedBox(height: 16),
              LoginField(
                key: const ValueKey('pass'),
                label: 'รหัสผ่าน',
                icon: Icons.lock_outline_rounded,
                controller: _password,
                focusNode: _passwordFocus,
                enabled: !_busy,
                hidden: _hidden,
                onToggleHidden: () => setState(() => _hidden = !_hidden),
                onSubmitted: _login,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(MRadius.control),
                    onTap: () => setState(() => _remember = !_remember),
                    child: Row(children: [
                      Checkbox(
                        value: _remember,
                        visualDensity: VisualDensity.compact,
                        onChanged: (v) =>
                            setState(() => _remember = v ?? false),
                      ),
                      Flexible(
                          child:
                              Text('จำการเข้าสู่ระบบ', style: MText.secondary)),
                    ]),
                  ),
                ),
                TextButton(
                    onPressed: _busy ? null : _forgot,
                    child: const Text('ลืมรหัสผ่าน?')),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              _Banner(_error!, error: true),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('เข้าสู่ระบบ'),
            ),
          ],
        ),
      );

  void _formatCitizenId(String v) {
    // เปลี่ยนเลข = คนละบัญชี ให้ server ตัดสินใหม่ว่าต้องใช้รหัสผ่านไหม
    if (_needPassword) {
      setState(() {
        _needPassword = false;
        _notice = null;
        _password.clear();
      });
    }
    final f = CitizenIdService.format(v);
    if (f != v) {
      _citizenId.value = TextEditingValue(
          text: f, selection: TextSelection.collapsed(offset: f.length));
    }
  }
}

class _Banner extends StatelessWidget {
  final String text;
  final bool error;
  const _Banner(this.text, {required this.error});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: error ? MColors.negativeSoft : MColors.accentSoft,
            borderRadius: BorderRadius.circular(MRadius.control),
          ),
          child: Text(text,
              style: MText.style(14,
                  color:
                      error ? MColors.onNegativeSoft : MColors.onAccentSoft)),
        ),
      );
}
