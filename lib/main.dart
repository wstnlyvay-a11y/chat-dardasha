import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final configured = _url.isNotEmpty && _anonKey.isNotEmpty;
  if (configured) {
    await Supabase.initialize(url: _url, anonKey: _anonKey);
  }
  runApp(ChatDardashaApp(configured: configured));
}

class ChatDardashaApp extends StatelessWidget {
  const ChatDardashaApp({super.key, required this.configured});
  final bool configured;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'شات دردشة',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xff087f70),
            surface: const Color(0xfff7faf9),
          ),
          scaffoldBackgroundColor: const Color(0xfff7faf9),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xffe2e9e7)),
            ),
          ),
        ),
        home: configured ? const AuthGate() : const SetupScreen(),
      );
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.chat_bubble_rounded, size: 56, color: Color(0xff087f70)),
              SizedBox(height: 16),
              Text('مرحباً بك في شات دردشة',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              SizedBox(height: 12),
              Text(
                'للبدء، شغّل التطبيق مع SUPABASE_URL وSUPABASE_ANON_KEY. راجع تعليمات الإعداد في README.',
                textAlign: TextAlign.center,
              ),
            ]),
          ),
        ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) {
          final session = Supabase.instance.client.auth.currentSession;
          return session == null ? const EmailOtpScreen() : const ProfileScreen();
        },
      );
}

class EmailOtpScreen extends StatefulWidget {
  const EmailOtpScreen({super.key});

  @override
  State<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends State<EmailOtpScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  int _resendSeconds = 0;
  int _attempts = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _resendSeconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      _message('أدخل بريداً إلكترونياً صحيحاً.');
      return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.auth.signInWithOtp(
        email: email,
        shouldCreateUser: true,
      );
      if (!mounted) return;
      setState(() => _sent = true);
      _startCooldown();
      _message('أرسلنا رمز التحقق إلى بريدك الإلكتروني.');
    } on AuthException catch (e) {
      _message(_friendlyError(e.message));
    } catch (_) {
      _message('تعذر إرسال الرمز. تحقق من الاتصال وإعداد البريد ثم حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyCode() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _message('أدخل رمزاً مكوّناً من 6 أرقام.');
      return;
    }
    if (_attempts >= 5) {
      _message('وصلت إلى الحد الأقصى لهذه الجلسة. اطلب رمزاً جديداً لاحقاً.');
      return;
    }
    setState(() {
      _busy = true;
      _attempts++;
    });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        email: _email.text.trim(),
        token: code,
        type: OtpType.email,
      );
    } on AuthException catch (e) {
      _message(_friendlyError(e.message));
    } catch (_) {
      _message('تعذر التحقق من الرمز. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  String _friendlyError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('expired') || lower.contains('invalid')) {
      return 'الرمز غير صحيح أو انتهت صلاحيته. تحقق منه أو اطلب رمزاً جديداً.';
    }
    if (lower.contains('rate') || lower.contains('too many')) {
      return 'طلبات كثيرة. انتظر قليلاً ثم حاول مجدداً.';
    }
    return 'حدث خطأ أثناء تسجيل الدخول. حاول مجدداً.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 28),
                    const CircleAvatar(
                      radius: 38,
                      backgroundColor: Color(0xffdff3ed),
                      child: Icon(Icons.chat_bubble_rounded,
                          size: 38, color: Color(0xff087f70)),
                    ),
                    const SizedBox(height: 22),
                    const Text('أهلاً بك 👋',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 29, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                      _sent
                          ? 'أدخل الرمز المكوّن من 6 أرقام الذي أرسلناه إلى بريدك.'
                          : 'سجّل الدخول أو أنشئ حساباً جديداً ببريدك الإلكتروني.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade700, height: 1.5),
                    ),
                    const SizedBox(height: 30),
                    TextField(
                      controller: _email,
                      enabled: !_sent && !_busy,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني',
                        prefixIcon: Icon(Icons.email_outlined),
                        hintText: 'name@example.com',
                      ),
                    ),
                    if (_sent) ...[
                      const SizedBox(height: 14),
                      TextField(
                        controller: _code,
                        enabled: !_busy && _attempts < 5,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'رمز التحقق',
                          prefixIcon: Icon(Icons.lock_outline),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _busy || _attempts >= 5 ? null : _verifyCode,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('تحقق وتابع'),
                      ),
                      TextButton(
                        onPressed: _busy || _resendSeconds > 0 ? null : _sendCode,
                        child: Text(_resendSeconds > 0
                            ? 'إعادة إرسال الرمز بعد $_resendSeconds ثانية'
                            : 'إعادة إرسال الرمز'),
                      ),
                      if (_attempts > 0)
                        Text('المحاولات في هذه الجلسة: $_attempts من 5',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                    ] else ...[
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _busy ? null : _sendCode,
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.arrow_back),
                        label: const Text('إرسال رمز التحقق'),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Text('بمتابعتك، أنت توافق على شروط الاستخدام وسياسة الخصوصية.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    _email = user.email ?? '';
    try {
      final row = await client
          .from('profiles')
          .select('display_name, phone')
          .eq('id', user.id)
          .maybeSingle();
      if (row != null) {
        _name.text = row['display_name'] as String? ?? '';
        _phone.text = row['phone'] as String? ?? '';
      }
    } catch (_) {
      _toast('تعذر تحميل الملف الشخصي. تحقق من تشغيل ترحيل قاعدة البيانات.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveProfile() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 60) {
      _toast('يرجى إدخال اسم من 1 إلى 60 حرفاً.');
      return;
    }
    final phone = _phone.text.trim();
    if (phone.isNotEmpty && !RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(phone)) {
      _toast('تحقق من صيغة رقم الهاتف. استخدم رمز الدولة مثل +963.');
      return;
    }
    setState(() => _saving = true);
    try {
      await Supabase.instance.client.from('profiles').upsert({
        'id': user.id,
        'display_name': name,
        'phone': phone.isEmpty ? null : phone,
        'phone_verified': false,
      });
      _toast('تم حفظ الملف الشخصي. رقم الهاتف غير موثق.');
    } on PostgrestException catch (e) {
      _toast(e.code == '42501'
          ? 'ليس لديك صلاحية لتعديل هذا الملف.'
          : 'تعذر الحفظ. تأكد من إعداد قاعدة البيانات ثم حاول مجدداً.');
    } catch (_) {
      _toast('تعذر حفظ الملف الشخصي. تحقق من الاتصال بالإنترنت.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _signOut() async => Supabase.instance.client.auth.signOut();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('ملفي الشخصي'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const CircleAvatar(
                            radius: 42,
                            backgroundColor: Color(0xffdff3ed),
                            child: Icon(Icons.person, size: 44, color: Color(0xff087f70)),
                          ),
                          const SizedBox(height: 24),
                          TextField(
                            controller: _name,
                            textDirection: TextDirection.rtl,
                            maxLength: 60,
                            decoration: const InputDecoration(
                              labelText: 'الاسم الظاهر',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: TextEditingController(text: _email),
                            readOnly: true,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            decoration: const InputDecoration(
                              labelText: 'البريد الإلكتروني',
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            decoration: const InputDecoration(
                              labelText: 'رقم الهاتف (اختياري)',
                              hintText: '+963 9xx xxx xxx',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Card(
                            color: Color(0xfffff5df),
                            child: Padding(
                              padding: EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.info_outline, color: Color(0xff946200)),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'رقم الهاتف غير موثق. ستتمكن من استخدام ميزات التحقق عبر SMS أو WhatsApp بعد إضافتها لاحقاً.',
                                      style: TextStyle(height: 1.4),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          FilledButton(
                            onPressed: _saving ? null : _saveProfile,
                            child: _saving
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Text('حفظ التعديلات'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      );
}
