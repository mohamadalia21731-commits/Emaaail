import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: AuthScreen()));

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _pinCtrl = TextEditingController();
  final auth = LocalAuthentication();
  String _savedPin = "1234";
  bool _useBio = true;

  @override
  void initState() {
    super.initState();
    _loadSecurity();
  }

  Future<void> _loadSecurity() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _savedPin = prefs.getString('app_pin') ?? "1234";
      _useBio = prefs.getBool('use_bio') ?? true;
    });
    if (_useBio) _authBio();
  }

  Future<void> _authBio() async {
    try {
      if (await auth.canCheckBiometrics && await auth.isDeviceSupported()) {
        bool ok = await auth.authenticate(
          localizedReason: 'استخدم البصمة لفتح مدير الحسابات',
          options: const AuthenticationOptions(biometricOnly: true),
        );
        if (ok && mounted) _goHome();
      }
    } catch (_) {}
  }

  void _checkPin() {
    if (_pinCtrl.text == _savedPin) {
      _goHome();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('كلمة المرور غير صحيحة! (الافتراضية: 1234)')));
    }
  }

  void _goHome() => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, size: 80, color: Colors.blue),
            const SizedBox(height: 20),
            const Text('أدخل كلمة المرور للدخول', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            TextField(
              controller: _pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'الرمز الافتراضي 1234'),
            ),
            const SizedBox(height: 15),
            ElevatedButton(
              onPressed: _checkPin,
              style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
              child: const Text('دخول'),
            ),
            if (_useBio) ...[
              const SizedBox(height: 15),
              IconButton(icon: const Icon(Icons.fingerprint, size: 50, color: Colors.blue), onPressed: _authBio),
            ]
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _filtered = [];
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('accounts_data');
    if (data != null) {
      setState(() {
        _accounts = List<Map<String, dynamic>>.from(json.decode(data));
        _filtered = _accounts;
      });
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('accounts_data', json.encode(_accounts));
    _filter(_searchCtrl.text);
  }

  void _filter(String query) {
    setState(() {
      if (query.isEmpty) {
        _filtered = _accounts;
      } else {
        final q = query.toLowerCase();
        _filtered = _accounts.where((acc) {
          return (acc['name'] ?? '').toString().toLowerCase().contains(q) ||
              (acc['email'] ?? '').toString().toLowerCase().contains(q) ||
              (acc['sites'] as List).any((s) => s.toString().toLowerCase().contains(q)) ||
              (acc['cards'] as List).any((c) => c.toString().toLowerCase().contains(q));
        }).toList();
      }
    });
  }

  Future<void> _exportTxt() async {
    if (_accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد بيانات لتصديرها!')));
      return;
    }
    await Permission.storage.request();
    final buf = StringBuffer();
    for (var acc in _accounts) {
      buf.writeln("الاسم: ${acc['name'] ?? 'بدون اسم'}");
      buf.writeln("الإيميل: ${acc['email']}");
      buf.writeln("كلمة السر: ${acc['password']}");
      buf.writeln("المواقع: ${(acc['sites'] as List).join(' | ')}");
      buf.writeln("البطاقات: ${(acc['cards'] as List).join(' | ')}");
      buf.writeln("===================================");
    }
    try {
      Directory dir = Directory('/storage/emulated/0/Download');
      if (!await dir.exists()) dir = (await getExternalStorageDirectory())!;
      final folder = Directory('${dir.path}/MyEmailsBackup');
      if (!await folder.exists()) await folder.create(recursive: true);
      final name = 'emails_backup_${DateTime.now().year}_${DateTime.now().month}_${DateTime.now().day}.txt';
      await File('${folder.path}/$name').writeAsString(buf.toString());
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('تم التصدير بنجاح ✅'),
            content: Text('تم الحفظ في:\nDownload/MyEmailsBackup/$name'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
          ),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    }
  }

  Future<void> _importTxt() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['txt']);
      if (res != null && res.files.single.path != null) {
        final content = await File(res.files.single.path!).readAsString();
        int count = 0;
        for (var block in content.split('===================================')) {
          if (block.trim().isEmpty) continue;
          String name = '', email = '', pass = '';
          List<String> sites = [], cards = [];
          for (var line in block.trim().split('\n')) {
            if (line.startsWith('الاسم: ')) name = line.replaceFirst('الاسم: ', '').trim();
            if (line.startsWith('الإيميل: ')) email = line.replaceFirst('الإيميل: ', '').trim();
            if (line.startsWith('كلمة السر: ')) pass = line.replaceFirst('كلمة السر: ', '').trim();
            if (line.startsWith('المواقع: ')) {
              final s = line.replaceFirst('المواقع: ', '').trim();
              if (s.isNotEmpty) sites = s.split(' | ');
            }
            if (line.startsWith('البطاقات: ')) {
              final c = line.replaceFirst('البطاقات: ', '').trim();
              if (c.isNotEmpty) cards = c.split(' | ');
            }
          }
          if (email.isNotEmpty) {
            _accounts.add({'name': name.isEmpty ? 'حساب مستورد' : name, 'email': email, 'password': pass, 'sites': sites, 'cards': cards});
            count++;
          }
        }
        await _saveData();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم استيراد $count حساب بنجاح!')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    }
  }

  void _showAddDialog([int? idx]) {
    final isEdit = idx != null;
    final nameCtrl = TextEditingController(text: isEdit ? _accounts[idx]['name'] : '');
    final emailCtrl = TextEditingController(text: isEdit ? _accounts[idx]['email'] : '');
    final passCtrl = TextEditingController(text: isEdit ? _accounts[idx]['password'] : '');
    final sitesCtrl = TextEditingController(text: isEdit ? (_accounts[idx]['sites'] as List).join(', ') : '');
    final cardsCtrl = TextEditingController(text: isEdit ? (_accounts[idx]['cards'] as List).join(', ') : '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEdit ? 'تعديل الحساب' : 'إضافة حساب جديد'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'الاسم أو التصنيف')),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'الإيميل')),
              TextField(controller: passCtrl, decoration: const InputDecoration(labelText: 'كلمة السر')),
              TextField(controller: sitesCtrl, decoration: const InputDecoration(labelText: 'المواقع (افصل بفاصلة ,)')),
              TextField(controller: cardsCtrl, decoration: const InputDecoration(labelText: 'أكواد البطاقات (افصل بفاصلة ,)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              if (emailCtrl.text.trim().isEmpty) return;
              final item = {
                'name': nameCtrl.text.trim().isEmpty ? 'بدون اسم' : nameCtrl.text.trim(),
                'email': emailCtrl.text.trim(),
                'password': passCtrl.text.trim(),
