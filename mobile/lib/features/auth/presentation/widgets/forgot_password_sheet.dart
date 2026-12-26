import 'package:flutter/material.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';

/// Forgotten password: the student writes the email, receives a 6-digit code, then picks a new
/// password. Pops with the email once the password is changed.
class ForgotPasswordSheet extends StatefulWidget {
  final String initialEmail;
  final ApiClient? apiClient;

  const ForgotPasswordSheet({super.key, this.initialEmail = '', this.apiClient});

  static Future<String?> show(BuildContext context, {String initialEmail = ''}) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF0F172A),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => ForgotPasswordSheet(initialEmail: initialEmail),
      );

  @override
  State<ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<ForgotPasswordSheet> {
  late final _api = widget.apiClient ?? ApiClient();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _codeSent = false;
  bool _busy = false;
  bool _hidden = true;
  String? _info;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      _error = e is ServerException ? e.message : 'تعذر الاتصال. تأكد من الإنترنت ثم حاول مرة أخرى.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _sendCode() {
    final email = _email.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'أدخل بريداً إلكترونياً صحيحاً.');
      return;
    }
    _run(() async {
      final res = await _api.post(ApiConstants.forgotPasswordEndpoint, body: {'email': email});
      _info = res is Map ? res['message']?.toString() : null;
      _codeSent = true;
    });
  }

  void _changePassword() {
    final code = _code.text.trim();
    final problem = !RegExp(r'^[0-9]{6}$').hasMatch(code)
        ? 'اكتب الرمز المكوّن من 6 أرقام.'
        : _password.text.length < 8
            ? 'كلمة السر 8 أحرف على الأقل.'
            : _password.text != _confirm.text
                ? 'كلمتا السر غير متطابقتين.'
                : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    _run(() async {
      final email = _email.text.trim();
      await _api.post(ApiConstants.resetPasswordEndpoint, body: {
        'email': email,
        'code': code,
        'password': _password.text,
        'password_confirmation': _confirm.text,
      });
      if (mounted) Navigator.of(context).pop(email);
    });
  }

  Widget _field(
    String key,
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    bool secret = false,
    bool enabled = true,
    Iterable<String>? autofill,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: Key(key),
          controller: controller,
          enabled: enabled,
          keyboardType: keyboard,
          obscureText: secret && _hidden,
          autofillHints: autofill,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(color: Colors.white60),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.06),
            suffixIcon: secret
                ? IconButton(
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        color: Colors.white54, size: 18),
                  )
                : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('استرجاع كلمة السر',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                  _codeSent
                      ? _info ?? 'اكتب الرمز الذي وصلك بالبريد.'
                      : 'اكتب بريد حسابك، ونرسل إليه رمزاً من 6 أرقام لتغيير كلمة السر.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.6),
                ),
                const SizedBox(height: 16),
                _field('forgot_email', _email, 'البريد الإلكتروني',
                    keyboard: TextInputType.emailAddress, enabled: !_codeSent, autofill: const [AutofillHints.email]),
                if (_codeSent) ...[
                  _field('forgot_code', _code, 'الرمز (6 أرقام)',
                      keyboard: TextInputType.number, autofill: const [AutofillHints.oneTimeCode]),
                  _field('forgot_password', _password, 'كلمة السر الجديدة',
                      secret: true, autofill: const [AutofillHints.newPassword]),
                  _field('forgot_confirm', _confirm, 'أعد كتابة كلمة السر', secret: true),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5)),
                  ),
                FilledButton(
                  key: const Key('forgot_submit'),
                  onPressed: _busy ? null : (_codeSent ? _changePassword : _sendCode),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _busy ? 'لحظة...' : (_codeSent ? 'تغيير كلمة السر' : 'أرسل الرمز'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (_codeSent)
                  TextButton(
                    key: const Key('forgot_again'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _codeSent = false;
                              _error = null;
                              _code.clear();
                            }),
                    child: const Text('لم يصلك الرمز؟ صحّح البريد أو اطلب رمزاً جديداً بعد دقيقة'),
                  ),
              ],
            ),
          ),
        ),
      );
}
