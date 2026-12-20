import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_picker/file_picker.dart';

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: AuthScreen(),
  ));
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _pinController = TextEditingController();
  final LocalAuthentication auth = LocalAuthentication();
  String _savedPin = "1234";
  bool _useBiometric = true;

  @override
  void initState() {
    super.initState();
    _loadSecuritySettings();
  }

  Future<void> _loadSecuritySettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _savedPin = prefs.getString('app_pin') ?? "1234";
      _useBiometric = prefs.getBool('use_bio') ?? true;
    });
    if (_useBiometric) {
      _authenticateBiometric();
    }
  }

  Future<void> _authenticateBiometric() async {
    try {
      bool canCheck = await auth.canCheckBiometrics && await auth.isDeviceSupported();
      if (canCheck) {
        bool authenticated = await auth.authenticate(
          localizedReason: 'استخدم البصمة لفتح مدير الحسابات',
          options: const AuthenticationOptions(biometricOnly: true),
        );
        if (authenticated && mounted) {
          _goToHome();
        }
      }
    } catch (e) {}
  }

  void _checkPin() {
    if (_pinController.text == _savedPin) {
      _goToHome();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('كلمة المرور غير صحيحة! (الافتراضية: 1234)')),
      );
    }
  }

  void _goToHome() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const HomeScreen()),
    );
  }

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
              controller: _pinController,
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
            if (_useBiometric) ...[
              const SizedBox(height: 15),
              IconButton(
                icon: const Icon(Icons.fingerprint, size: 50, color: Colors.blue),
                onPressed: _authenticateBiometric,
              ),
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
  List<Map<String, dynamic>> _filteredAccounts = [];
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString('accounts_data');
    if (data != null) {
      setState(() {
        _accounts = List<Map<String, dynamic>>.from(json.decode(data));
        _filteredAccounts = _accounts;
      });
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('accounts_data', json.encode(_accounts));
    _filterSearch(_searchController.text);
  }

  void _filterSearch(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredAccounts = _accounts;
      } else {
        final q = query.toLowerCase();
        _filteredAccounts = _accounts.where((acc) {
          final nameMatch = (acc['name'] ?? '').toString().toLowerCase().contains(q);
          final emailMatch = (acc['email'] ?? '').toString().toLowerCase().contains(q);
          final sitesMatch = (acc['sites'] as List).any((s) => s.toString().toLowerCase().contains(q));
          final cardsMatch = (acc['cards'] as List).any((c) => c.toString().toLowerCase().contains(q));
          return nameMatch || emailMatch || sitesMatch || cardsMatch;
        }).toList();
      }
    });
  }

  Future<void> _exportToTxt() async {
    if (_accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد بيانات لتصديرها!')));
      return;
    }

    await Permission.storage.request();

    StringBuffer buffer = StringBuffer();
    for (var acc in _accounts) {
      buffer.writeln("الاسم: ${acc['name'] ?? 'بدون اسم'}");
      buffer.writeln("الإيميل: ${acc['email']}");
      buffer.writeln("كلمة السر: ${acc['password']}");
      buffer.writeln("المواقع: ${(acc['sites'] as List).join(' | ')}");
      buffer.writeln("البطاقات: ${(acc['cards'] as List).join(' | ')}");
      buffer.writeln("===================================");
    }

    try {
      Directory baseDir = Directory('/storage/emulated/0/Download');
      if (!await baseDir.exists()) {
        baseDir = (await getExternalStorageDirectory())!;
      }

      final backupFolder = Directory('${baseDir.path}/MyEmailsBackup');
      if (!await backupFolder.exists()) {
        await backupFolder.create(recursive: true);
      }

      final fileName = 'emails_backup_${DateTime.now().year}_${DateTime.now().month}_${DateTime.now().day}.txt';
      final file = File('${backupFolder.path}/$fileName');
      await file.writeAsString(buffer.toString());

      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('تم التصدير بنجاح ✅'),
            content: Text(
              'تم إنشاء مجلد خاص وحفظ الملف بداخله:\n\n'
              'المسار:\nDownload/MyEmailsBackup/$fileName\n\n'
              'احتفظ بهذا المجلد أو انقله قبل فرمتة الهاتف لتتمكن من استيراده لاحقاً.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً')),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في التصدير: $e')));
      }
    }
  }

  Future<void> _importFromTxt() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt'],
      );

      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final content = await file.readAsString();
        final blocks = content.split('===================================');

        int importedCount = 0;
        for (var block in blocks) {
          if (block.trim().isEmpty) continue;
          final lines = block.trim().split('\n');
          String name = '', email = '', password = '';
          List<String> sites = [], cards = [];

          for (var line in lines) {
            if (line.startsWith('الاسم: ')) name = line.replaceFirst('الاسم: ', '').trim();
            if (line.startsWith('الإيميل: ')) email = line.replaceFirst('الإيميل: ', '').trim();
            if (line.startsWith('كلمة السر: ')) password = line.replaceFirst('كلمة السر: ', '').trim();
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
            _accounts.add({
              'name': name.isEmpty ? 'حساب مستورد' : name,
              'email': email,
              'password': password,
              'sites': sites,
              'cards': cards,
            });
            importedCount++;
          }
        }

        await _saveData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تم استيراد $importedCount حساب بنجاح!')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر قراءة الملف: $e')));
      }
    }
  }

  void _showAddDialog([int? index]) {
    final isEdit = index != null;
    final nameCtrl = TextEditingController(text: isEdit ? _accounts[index]['name'] : '');
    final emailCtrl = TextEditingController(text: isEdit ? _accounts[index]['email'] : '');
    final passCtrl = TextEditingController(text: isEdit ? _accounts[index]['password'] : '');
    final sitesCtrl = TextEditingController(text: isEdit ? (_accounts[index]['sites'] as List).join(', ') : '');
    final cardsCtrl = TextEditingController(text: isEdit ? (_accounts[index]['cards'] as List).join(', ') : '');

    showDialog(
      context: context,
