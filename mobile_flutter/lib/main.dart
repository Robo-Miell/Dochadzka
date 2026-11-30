import 'ui_language.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'quality_page.dart';
import 'presence_panel.dart';

const apiBase = String.fromEnvironment(
  'API_URL',
  defaultValue: 'https://dochadzka1.onrender.com',
);

const brandGreen = Color(0xFF4DBB43);
const skMonths = <String>[
  'Január',
  'Február',
  'Marec',
  'Apríl',
  'Máj',
  'Jún',
  'Júl',
  'August',
  'September',
  'Október',
  'November',
  'December',
];

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String displayDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

String displayIsoDate(String value) {
  final d = DateTime.tryParse(value);
  return d == null ? value : displayDate(d);
}

String monthTitle(DateTime d) => '${tr(skMonths[d.month - 1])} ${d.year}';
DateTime monthStart(DateTime d) => DateTime(d.year, d.month, 1);
DateTime monthEnd(DateTime d) => DateTime(d.year, d.month + 1, 0);

TimeOfDay parseTime(String? value, TimeOfDay fallback) {
  if (value == null) return fallback;
  final parts = value.split(':');
  if (parts.length != 2) return fallback;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return fallback;
  return TimeOfDay(hour: h, minute: m);
}

String formatTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadUiLanguage();
  runApp(const AttendanceApp());
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(valueListenable: uiLanguage, builder: (context, language, _) => MaterialApp(
      locale: Locale(language),
      supportedLocales: const [Locale("sk"), Locale("en"), Locale("hu")],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      title: tr('MIELL Dochádzka'),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brandGreen),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: const RootPage(),
    ));
  }
}

class Api {
  String? token;

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
  }) async {
    final uri = Uri.parse('$apiBase$path');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    final payload = body == null ? null : jsonEncode(body);

    late http.Response response;
    switch (method) {
      case 'POST':
        response = await http.post(uri, headers: headers, body: payload);
        break;
      case 'PATCH':
        response = await http.patch(uri, headers: headers, body: payload);
        break;
      case 'DELETE':
        response = await http.delete(uri, headers: headers);
        break;
      default:
        response = await http.get(uri, headers: headers);
    }

    if (response.statusCode >= 400) {
      String message = 'Chyba ${response.statusCode}';
      try {
        final parsed = jsonDecode(utf8.decode(response.bodyBytes));
        message = parsed['detail']?.toString() ?? message;
      } catch (_) {}
      throw Exception(message);
    }
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}

final api = Api();

String cleanError(Object e) => e.toString().replaceFirst('Exception: ', '');

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  String confirmText = 'Odstrániť',
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(title)),
          content: Text(tr(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Zrušiť')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(confirmText)),
            ),
          ],
        ),
      ) ??
      false;
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(tr(cleanError(error)))),
  );
}

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> {
  bool loading = true;
  Map<String, dynamic>? user;

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    api.token = prefs.getString('token');
    if (api.token != null) {
      try {
        user = Map<String, dynamic>.from(await api.request('/api/me'));
      } catch (_) {
        api.token = null;
        await prefs.remove('token');
      }
    }
    if (mounted) setState(() => loading = false);
  }

  void loggedIn(Map<String, dynamic> value) {
    setState(() => user = value);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    api.token = null;
    if (mounted) setState(() => user = null);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (user == null) return LoginPage(onLogin: loggedIn);
    return ModuleHome(user: user!, onLogout: logout);
  }
}

class ModuleHome extends StatelessWidget {
  final Map<String, dynamic> user;
  final Future<void> Function() onLogout;
  const ModuleHome({super.key, required this.user, required this.onLogout});

  Future<void> open(BuildContext context, Widget page) async {
    final expired = await Navigator.push<bool>(
      context, MaterialPageRoute(builder: (_) => page),
    );
    if (expired == true) await onLogout();
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
    appBar: AppBar(title: const BrandAppTitle('MIELL'), actions: [
      const LanguagePicker(),
      IconButton(onPressed: onLogout, tooltip: tr('Odhlásiť'), icon: const Icon(Icons.logout)),
    ]),
    body: ListView(padding: const EdgeInsets.all(24), children: [
      Text(user['name']?.toString() ?? '', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 24),
      Text(tr('Vyber modul')),
      const SizedBox(height: 12),
      Card(child: ListTile(
        contentPadding: const EdgeInsets.all(20),
        leading: const Icon(Icons.access_time), title: Text(tr('Dochádzka')),
        subtitle: Text(tr('Príchody, odchody a odpracované hodiny')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => open(context, user['role'] == 'admin'
          ? AdminHome(user: user, onLogout: () async { Navigator.pop(context, true); })
          : EmployeeHome(user: user, onLogout: () async { Navigator.pop(context, true); })),
      )),
      Card(child: ListTile(
        contentPadding: const EdgeInsets.all(20),
        leading: const Icon(Icons.fact_check_outlined), title: Text(tr('Kvalita')),
        subtitle: Text(tr('Zákazky a zadávanie záznamov kvality')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          if (kIsWeb) {
            launchUrl(Uri.parse('$apiBase/quality/'), webOnlyWindowName: '_self');
          } else {
            open(context, QualityPage(baseUrl: apiBase, token: api.token!));
          }
        },
      )),
    ]),
  );
  }
}

class LoginPage extends StatefulWidget {
  final void Function(Map<String, dynamic>) onLogin;
  const LoginPage({super.key, required this.onLogin});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final login = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    login.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = Map<String, dynamic>.from(
        await api.request(
          '/api/auth/login',
          method: 'POST',
          body: {'login': login.text.trim(), 'password': password.text},
        ),
      );
      api.token = data['access_token']?.toString();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('token', api.token!);
      widget.onLogin(Map<String, dynamic>.from(data['user']));
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                const Align(alignment: Alignment.centerRight, child: LanguagePicker()),
                Image.asset(
                  'assets/miell_quality.png',
                  height: 125,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 20),
                Text(
                  tr('Dochádzka'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  tr('Prihlás sa svojím firemným účtom.'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: login,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: tr('Login')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(labelText: tr('Heslo')),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    tr(error!),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Prihlásiť')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BrandAppTitle extends StatelessWidget {
  final String title;
  const BrandAppTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/miell_quality.png',
          width: 92,
          height: 36,
          fit: BoxFit.contain,
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(tr(title))),
      ],
    );
  }
}

class MonthSelector extends StatelessWidget {
  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPick;
  final VoidCallback? onCurrent;

  const MonthSelector({
    super.key,
    required this.month,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
    this.onCurrent,
  });

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: tr('Predchádzajúci mesiac'),
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onPick,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Text(
                        tr(monthTitle(month)),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        tr('Ťukni pre výber mesiaca'),
                        style: TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Nasledujúci mesiac'),
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right),
            ),
            if (onCurrent != null)
              IconButton(
                tooltip: tr('Aktuálny mesiac'),
                onPressed: onCurrent,
                icon: const Icon(Icons.today),
              ),
          ],
        ),
      ),
    );
  }
}

class EmployeeHome extends StatefulWidget {
  final Map<String, dynamic> user;
  final Future<void> Function() onLogout;
  const EmployeeHome({super.key, required this.user, required this.onLogout});

  @override
  State<EmployeeHome> createState() => _EmployeeHomeState();
}

class _EmployeeHomeState extends State<EmployeeHome> {
  List<dynamic> attendance = [];
  List<dynamic> locations = [];
  bool loading = true;
  bool exportingPdf = false;
  String? error;
  DateTime selectedMonth = monthStart(DateTime.now());

  @override
  void initState() {
    super.initState();
    refresh();
  }

  String get attendancePath =>
      '/api/attendance?date_from=${isoDate(monthStart(selectedMonth))}&date_to=${isoDate(monthEnd(selectedMonth))}';

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        api.request(attendancePath),
        api.request('/api/locations'),
      ]);
      attendance = List<dynamic>.from(results[0]);
      locations = List<dynamic>.from(results[1]);
    } catch (e) {
      error = cleanError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> changeMonth(int delta) async {
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month + delta, 1);
    await refresh();
  }

  Future<void> pickMonth() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      initialDate: selectedMonth,
      helpText: 'Vyber deň v požadovanom mesiaci',
    );
    if (picked != null) {
      selectedMonth = DateTime(picked.year, picked.month, 1);
      await refresh();
    }
  }

  Future<void> exportPdf() async {
    if (exportingPdf) return;
    setState(() => exportingPdf = true);
    try {
      final data = await api.request(
        '/api/my/export-link?date_from=${isoDate(monthStart(selectedMonth))}&date_to=${isoDate(monthEnd(selectedMonth))}',
      );
      final path = data?['url']?.toString();
      if (path == null || path.isEmpty) {
        throw Exception('Server nevrátil odkaz na PDF');
      }
      final uri = Uri.parse(path.startsWith('http') ? path : '$apiBase$path');
      final opened = kIsWeb
          ? await launchUrl(uri, webOnlyWindowName: '_self')
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) throw Exception('PDF sa nepodarilo otvoriť');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => exportingPdf = false);
    }
  }

  double get approvedHours {
    double total = 0;
    for (final item in attendance) {
      if (item['status'] == 'approved') {
        total += (item['hours'] as num?)?.toDouble() ?? 0;
      }
    }
    return total;
  }

  int get pendingCount =>
      attendance.where((item) => item['status'] == 'pending').length;

  Future<void> deletePending(Map<String, dynamic> item) async {
    final yes = await confirmDialog(
      context,
      title: 'Odstrániť záznam?',
      text: '${displayIsoDate(item['work_date'].toString())} – ${tr(item['type'].toString())}',
    );
    if (!yes) return;
    try {
      await api.request('/api/attendance/${item['id']}', method: 'DELETE');
      await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> openChangePassword() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ChangePasswordPage()),
    );
    if (changed == true && mounted) {
      await widget.onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const BrandAppTitle('Moja dochádzka'),
        actions: [
          IconButton(onPressed: refresh, tooltip: tr('Obnoviť'), icon: const Icon(Icons.refresh)),
          IconButton(onPressed: openChangePassword, tooltip: tr('Zmeniť heslo'), icon: const Icon(Icons.password_outlined)),
          IconButton(onPressed: widget.onLogout, tooltip: tr('Odhlásiť'), icon: const Icon(Icons.logout)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: locations.isEmpty
            ? null
            : () async {
                final saved = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddAttendancePage(
                      locations: locations,
                      defaultLocationId: widget.user['location_id'],
                    ),
                  ),
                );
                if (saved == true) await refresh();
              },
        icon: const Icon(Icons.add),
        label: Text(tr('Pridať')),
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              widget.user['name']?.toString() ?? '',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              tr('Osobné číslo: ${widget.user['personal_number']}'),
            ),
            const SizedBox(height: 12),
            PresencePanel(request:(path,method,body)=>api.request(path,method:method,body:body)),
            MonthSelector(
              month: selectedMonth,
              onPrevious: () => changeMonth(-1),
              onNext: () => changeMonth(1),
              onPick: pickMonth,
              onCurrent: () async {
                selectedMonth = monthStart(DateTime.now());
                await refresh();
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: exportingPdf ? null : exportPdf,
                icon: exportingPdf
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: Text(tr(exportingPdf ? 'Generujem PDF…' : 'PDF za ${monthTitle(selectedMonth)}')),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Metric(
                    title: 'Schválené hodiny',
                    value: '${approvedHours.toStringAsFixed(1)} h',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Metric(title: 'Čaká', value: '$pendingCount'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (loading) const Center(child: CircularProgressIndicator()),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  tr(error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (!loading && error == null && attendance.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text(tr('V tomto mesiaci nie sú žiadne záznamy.'))),
              ),
            ...attendance.map(
              (item) => AttendanceCard(
                item: Map<String, dynamic>.from(item),
                onDelete: item['status'] == 'pending'
                    ? () => deletePending(Map<String, dynamic>.from(item))
                    : null,
              ),
            ),
            const SizedBox(height: 90),
          ],
        ),
      ),
    );
  }
}

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final currentPassword = TextEditingController();
  final newPassword = TextEditingController();
  final confirmPassword = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    currentPassword.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final current = currentPassword.text;
    final next = newPassword.text;
    final confirmation = confirmPassword.text;
    if (current.isEmpty) {
      setState(() => error = 'Zadaj aktuálne heslo');
      return;
    }
    if (next.length < 8) {
      setState(() => error = 'Nové heslo musí mať aspoň 8 znakov');
      return;
    }
    if (next != confirmation) {
      setState(() => error = 'Nové heslá sa nezhodujú');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '/api/me/change-password',
        method: 'POST',
        body: {'current_password': current, 'new_password': next},
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(tr('Heslo zmenené')),
          content: Text(tr('Heslo bolo úspešne zmenené. Prihlás sa znova novým heslom.')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('OK')),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(title: const BrandAppTitle('Zmeniť heslo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tr('Pre zmenu hesla zadaj svoje aktuálne heslo a potom nové heslo.')),
          const SizedBox(height: 18),
          TextField(
            controller: currentPassword,
            obscureText: true,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: tr('Aktuálne heslo')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: newPassword,
            obscureText: true,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: tr('Nové heslo'),
              helperText: 'Minimálne 8 znakov',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: confirmPassword,
            obscureText: true,
            onSubmitted: (_) => save(),
            decoration: InputDecoration(labelText: tr('Zopakovať nové heslo')),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: busy ? null : save,
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.password_outlined),
            label: Text(tr('Zmeniť heslo')),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String title;
  final String value;
  const _Metric({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(title), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Text(tr(value), style: Theme.of(context).textTheme.headlineSmall),
          ],
        ),
      ),
    );
  }
}

class AttendanceCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  const AttendanceCard({
    super.key,
    required this.item,
    this.onTap,
    this.onDelete,
  });

  String statusText(String value) {
    switch (value) {
      case 'approved':
        return tr('Schválené');
      case 'rejected':
        return tr('Zamietnuté');
      default:
        return tr('Čaká na schválenie');
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final from = item['time_from'];
    final to = item['time_to'];
    final time = from == null ? '' : '$from${to == null ? '' : ' – $to'}';
    final hours = (item['hours'] as num?)?.toDouble() ?? 0;
    final note = (item['note'] ?? '').toString();
    final km = (item['km'] as num?)?.toInt() ?? 0;

    return Card(
      child: ListTile(
        onTap: onTap,
        title: Text(tr('${displayIsoDate(item['work_date'].toString())} • ${tr(item['type'].toString())}')),
        subtitle: Text(
          tr('${time.isEmpty ? '' : '$time • '}${hours.toStringAsFixed(2)} h${km > 0 ? ' • $km km' : ''}\n'
          '${statusText(item['status']?.toString() ?? 'pending')}${note.isEmpty ? '' : ' • $note'}'),
        ),
        isThreeLine: true,
        trailing: onDelete == null
            ? (onTap == null ? null : const Icon(Icons.edit_outlined))
            : IconButton(
                tooltip: tr('Odstrániť čakajúci záznam'),
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              ),
      ),
    );
  }
}

class AddAttendancePage extends StatefulWidget {
  final List<dynamic> locations;
  final dynamic defaultLocationId;
  const AddAttendancePage({
    super.key,
    required this.locations,
    required this.defaultLocationId,
  });

  @override
  State<AddAttendancePage> createState() => _AddAttendancePageState();
}

class _AddAttendancePageState extends State<AddAttendancePage> {
  DateTime day = DateTime.now();
  String type = 'Práca';
  int? locationId;
  TimeOfDay from = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay to = const TimeOfDay(hour: 16, minute: 0);
  final breakCtrl = TextEditingController(text: '30');
  bool deductBreak = true;
  final kmCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  bool busy = false;
  String? error;
  bool billingConfirmed = false;

  List<dynamic> shifts = [];
  int? selectedShiftId;
  bool customWorkTime = true;
  bool loadingShifts = false;

  static const types = [
    'Práca',
    'Dovolenka',
    'Lekár',
    'PN',
    'OČR',
    'Náhradné voľno',
    'Iné',
  ];

  @override
  void initState() {
    super.initState();
    locationId = widget.defaultLocationId as int?;
    if (locationId == null && widget.locations.isNotEmpty) {
      locationId = widget.locations.first['id'] as int;
    }
    loadShifts();
  }

  @override
  void dispose() {
    breakCtrl.dispose();
    kmCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  bool get kmEnabledForLocation {
    final loc = widget.locations.cast<dynamic>().firstWhere((x) => x?['id'] == locationId, orElse: () => null);
    return loc?['km_enabled'] == true;
  }

  Future<void> loadShifts() async {
    final loc = locationId;
    if (loc == null) {
      if (mounted) {
        setState(() {
          shifts = [];
          selectedShiftId = null;
          customWorkTime = true;
          deductBreak = true;
        });
      }
      return;
    }
    if (mounted) setState(() => loadingShifts = true);
    try {
      final data = await api.request('/api/shifts?location_id=$loc');
      final items = List<dynamic>.from(data as List);
      if (!mounted) return;
      setState(() {
        shifts = items;
        if (items.isEmpty) {
          selectedShiftId = null;
          customWorkTime = true;
          deductBreak = true;
        } else {
          customWorkTime = false;
          selectedShiftId = items.first['id'] as int;
          from = parseTime(items.first['time_from']?.toString(), from);
          to = parseTime(items.first['time_to']?.toString(), to);
          breakCtrl.text = '${items.first['break_minutes'] ?? 0}';
          deductBreak = items.first['deduct_break'] != false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        shifts = [];
        selectedShiftId = null;
        customWorkTime = true;
        deductBreak = true;
      });
    } finally {
      if (mounted) setState(() => loadingShifts = false);
    }
  }

  void applyShift(int? id) {
    if (id == null) return;
    final item = shifts.cast<dynamic>().firstWhere(
          (x) => x?['id'] == id,
          orElse: () => null,
        );
    if (item == null) return;
    setState(() {
      selectedShiftId = id;
      from = parseTime(item['time_from']?.toString(), from);
      to = parseTime(item['time_to']?.toString(), to);
      breakCtrl.text = '${item['break_minutes'] ?? 0}';
      deductBreak = item['deduct_break'] != false;
    });
  }

  Future<void> save() async {
    if (locationId == null) return;
    if (!billingConfirmed) {
      setState(() {
        error = 'Pred odoslaním musíš potvrdiť správnosť zadaných údajov.';
      });
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '/api/attendance',
        method: 'POST',
        body: {
          'work_date': isoDate(day),
          'location_id': locationId,
          'type': type,
          'time_from': (type == 'Práca' || type == 'Lekár') ? formatTime(from) : null,
          'time_to': (type == 'Práca' || type == 'Lekár') ? formatTime(to) : null,
          'break_minutes': type == 'Práca' ? int.tryParse(breakCtrl.text) ?? 0 : 0,
          'deduct_break': type == 'Práca' ? deductBreak : false,
          'km': type == 'Práca' && kmEnabledForLocation ? int.tryParse(kmCtrl.text) ?? 0 : 0,
          'billing_confirmed': billingConfirmed,
          'note': noteCtrl.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final showManualTime = type == 'Lekár' ||
        (type == 'Práca' && (customWorkTime || shifts.isEmpty));
    return Scaffold(
      appBar: AppBar(title: const BrandAppTitle('Nový záznam')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Dátum')),
            subtitle: Text(tr(displayDate(day))),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035, 12, 31),
                initialDate: day,
              );
              if (picked != null) setState(() => day = picked);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: InputDecoration(labelText: tr('Typ')),
            items: types
                .map((value) => DropdownMenuItem(value: value, child: Text(tr(value))))
                .toList(),
            onChanged: (value) => setState(() => type = value!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: locationId,
            decoration: InputDecoration(labelText: tr('Prevádzka')),
            items: widget.locations
                .map<DropdownMenuItem<int>>(
                  (item) => DropdownMenuItem<int>(
                    value: item['id'] as int,
                    child: Text(item['name'].toString()),
                  ),
                )
                .toList(),
            onChanged: (value) async {
              setState(() { locationId = value; if (!kmEnabledForLocation) kmCtrl.clear(); });
              await loadShifts();
            },
          ),
          if (type == 'Práca') ...[
            const SizedBox(height: 12),
            if (loadingShifts)
              const LinearProgressIndicator()
            else if (shifts.isNotEmpty) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Vlastný časový úsek')),
                subtitle: Text(
                  tr(customWorkTime
                      ? 'Čas zadáš ručne.'
                      : 'Používa sa prednastavená zmena.'),
                ),
                value: customWorkTime,
                onChanged: (value) {
                  setState(() {
                    customWorkTime = value;
                    if (value) deductBreak = true;
                  });
                  if (!value && selectedShiftId != null) {
                    applyShift(selectedShiftId);
                  }
                },
              ),
              if (!customWorkTime) ...[
                const SizedBox(height: 4),
                DropdownButtonFormField<int>(
                  key: ValueKey('shift-$selectedShiftId-${shifts.length}'),
                  initialValue: selectedShiftId,
                  decoration: InputDecoration(labelText: tr('Pracovná zmena')),
                  items: shifts
                      .map<DropdownMenuItem<int>>(
                        (item) => DropdownMenuItem<int>(
                          value: item['id'] as int,
                          child: Text(
                            '${item['name']}  ${item['time_from']} – ${item['time_to']} · prestávka ${item['break_minutes'] ?? 0} min',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: applyShift,
                ),
              ],
            ] else
              Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    tr('Pre túto prevádzku nie sú prednastavené zmeny. Zadaj vlastný čas.'),
                  ),
                ),
              ),
          ],
          if (showManualTime) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.login),
                    onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: from);
                      if (picked != null) setState(() => from = picked);
                    },
                    label: Text(tr('Od ${formatTime(from)}')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.logout),
                    onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: to);
                      if (picked != null) setState(() => to = picked);
                    },
                    label: Text(tr('Do ${formatTime(to)}')),
                  ),
                ),
              ],
            ),
          ],
          if (type == 'Práca' && !showManualTime && selectedShiftId != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(tr('Od ${formatTime(from)} do ${formatTime(to)}')),
                subtitle: Text(tr('Prestávka ${breakCtrl.text} min · ${tr(deductBreak ? 'odpočíta sa z pracovného času' : 'neodpočíta sa z pracovného času')}')),
              ),
            ),
          ],
          if (type == 'Práca') ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Odpočítať prestávku')),
              value: deductBreak,
              onChanged: (value) => setState(() => deductBreak = value ?? true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: breakCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('Prestávka v minútach'),
                helperText: 'Odpočet prestávky môžeš zapnúť alebo vypnúť.',
              ),
            ),
          ],
          if (type == 'Práca' && kmEnabledForLocation) ...[
            const SizedBox(height: 12),
            TextField(controller: kmCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Kilometre (km)'), suffixText: 'km')),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: noteCtrl,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('Poznámka')),
          ),
          const SizedBox(height: 14),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: billingConfirmed,
            onChanged: busy
                ? null
                : (value) => setState(() {
                      billingConfirmed = value ?? false;
                      if (billingConfirmed) error = null;
                    }),
            title: Text(
              tr('Potvrdzujem správnosť zadaných údajov a beriem na vedomie ich použitie ako podklad pre fakturáciu.'),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy || !billingConfirmed ? null : save,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr('Odoslať na schválenie')),
          ),
        ],
      ),
    );
  }
}

class AdminHome extends StatefulWidget {
  final Map<String, dynamic> user;
  final Future<void> Function() onLogout;
  const AdminHome({super.key, required this.user, required this.onLogout});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int index = 0;
  bool loading = true;
  String? error;
  List<dynamic> users = [];
  List<dynamic> locations = [];
  List<dynamic> attendance = [];
  DateTime selectedMonth = monthStart(DateTime.now());

  @override
  void initState() {
    super.initState();
    refresh();
  }

  String get attendancePath =>
      '/api/attendance?date_from=${isoDate(monthStart(selectedMonth))}&date_to=${isoDate(monthEnd(selectedMonth))}';

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await Future.wait([
        api.request('/api/users'),
        api.request('/api/locations'),
        api.request(attendancePath),
      ]);
      users = List<dynamic>.from(result[0]);
      locations = List<dynamic>.from(result[1]);
      attendance = List<dynamic>.from(result[2]);
    } catch (e) {
      error = cleanError(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> changeMonth(int delta) async {
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month + delta, 1);
    await refresh();
  }

  Future<void> pickMonth() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035, 12, 31),
      initialDate: selectedMonth,
      helpText: 'Vyber deň v požadovanom mesiaci',
    );
    if (picked != null) {
      selectedMonth = DateTime(picked.year, picked.month, 1);
      await refresh();
    }
  }

  Future<void> openEmployee([Map<String, dynamic>? item]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminEmployeePage(employee: item, locations: locations),
      ),
    );
    if (saved == true) await refresh();
  }

  Future<void> openLocation([Map<String, dynamic>? item]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AdminLocationPage(location: item)),
    );
    if (saved == true) await refresh();
  }

  Future<void> openAttendance([Map<String, dynamic>? item]) async {
    if (users.isEmpty || locations.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Najprv vytvor zamestnanca a prevádzku.'))),
      );
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminAttendancePage(
          item: item,
          users: users,
          locations: locations,
        ),
      ),
    );
    if (saved == true) await refresh();
  }

  Future<void> deleteUser(Map<String, dynamic> item) async {
    final yes = await confirmDialog(
      context,
      title: 'Odstrániť zamestnanca?',
      text:
          '${item['name']}\nAk má zamestnanec dochádzku, odstránenie nebude povolené. V takom prípade ho môžeš deaktivovať.',
    );
    if (!yes) return;
    try {
      await api.request('/api/users/${item['id']}', method: 'DELETE');
      await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> toggleUser(Map<String, dynamic> item) async {
    try {
      await api.request('/api/users/${item['id']}/active', method: 'PATCH');
      await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> deleteLocation(Map<String, dynamic> item) async {
    final yes = await confirmDialog(
      context,
      title: 'Odstrániť prevádzku?',
      text:
          '${item['name']}\nPoužitú prevádzku server z bezpečnostných dôvodov neodstráni.',
    );
    if (!yes) return;
    try {
      await api.request('/api/locations/${item['id']}', method: 'DELETE');
      await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> deleteAttendance(Map<String, dynamic> item) async {
    final yes = await confirmDialog(
      context,
      title: 'Odstrániť dochádzku?',
      text: '${displayIsoDate(item['work_date'].toString())} – ${item['user_name']}',
    );
    if (!yes) return;
    try {
      await api.request('/api/attendance/${item['id']}', method: 'DELETE');
      await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    const titles = ['Zamestnanci', 'Prevádzky', 'Dochádzka'];
    return Scaffold(
      appBar: AppBar(
        title: BrandAppTitle('Admin – ${tr(titles[index])}'),
        actions: [
          IconButton(tooltip:tr('Aktuálne v práci'),icon:const Icon(Icons.badge_outlined),onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Scaffold(appBar:AppBar(title:Text(tr('Aktuálne v práci'))),body:SingleChildScrollView(child:PresencePanel(admin:true,request:(path,method,body)=>api.request(path,method:method,body:body))))))),
          IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
          IconButton(onPressed: widget.onLogout, icon: const Icon(Icons.logout)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (index == 0) openEmployee();
          if (index == 1) openLocation();
          if (index == 2) openAttendance();
        },
        icon: const Icon(Icons.add),
        label: Text(tr(index == 0
            ? 'Zamestnanec'
            : index == 1
                ? 'Prevádzka'
                : 'Záznam')),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) => setState(() => index = value),
        destinations: [
          NavigationDestination(icon: Icon(Icons.people_outline), label: tr('Zamestnanci')),
          NavigationDestination(icon: Icon(Icons.factory_outlined), label: tr('Prevádzky')),
          NavigationDestination(icon: Icon(Icons.schedule_outlined), label: tr('Dochádzka')),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(tr(error!)),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: refresh, child: Text(tr('Skúsiť znova'))),
                      ],
                    ),
                  ),
                )
              : IndexedStack(
                  index: index,
                  children: [
                    _adminEmployees(),
                    _adminLocations(),
                    _adminAttendance(),
                  ],
                ),
    );
  }

  Widget _adminEmployees() {
    if (users.isEmpty) {
      return Center(child: Text(tr('Zatiaľ nie sú vytvorení zamestnanci.')));
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
        itemCount: users.length,
        itemBuilder: (context, i) {
          final item = Map<String, dynamic>.from(users[i]);
          final active = item['active'] == true;
          return Card(
            child: ListTile(
              onTap: () => openEmployee(item),
              leading: CircleAvatar(child: Text((item['name']?.toString() ?? '?').substring(0, 1))),
              title: Text(item['name']?.toString() ?? ''),
              subtitle: Text(
                '${item['personal_number']} • ${item['login']}\n${(item['location_names'] is List && (item['location_names'] as List).isNotEmpty) ? (item['location_names'] as List).join(', ') : (item['location_name'] ?? '')} • ${tr(active ? 'Aktívny' : 'Neaktívny')}',
              ),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') openEmployee(item);
                  if (value == 'toggle') toggleUser(item);
                  if (value == 'delete') deleteUser(item);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr('Upraviť / heslo'))),
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(tr(active ? 'Deaktivovať' : 'Aktivovať')),
                  ),
                  PopupMenuItem(value: 'delete', child: Text(tr('Odstrániť'))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _adminLocations() {
    if (locations.isEmpty) {
      return Center(child: Text(tr('Zatiaľ nie sú vytvorené prevádzky.')));
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
        itemCount: locations.length,
        itemBuilder: (context, i) {
          final item = Map<String, dynamic>.from(locations[i]);
          return Card(
            child: ListTile(
              onTap: () => openLocation(item),
              leading: const CircleAvatar(child: Icon(Icons.factory_outlined)),
              title: Text(item['name']?.toString() ?? ''),
              subtitle: Text(
                [item['city'], item['address'], item['km_enabled'] == true ? 'KM povolené' : null]
                    .where((value) => (value ?? '').toString().isNotEmpty)
                    .join(' • '),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') openLocation(item);
                  if (value == 'delete') deleteLocation(item);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr('Upraviť'))),
                  PopupMenuItem(value: 'delete', child: Text(tr('Odstrániť'))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _adminAttendance() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: MonthSelector(
            month: selectedMonth,
            onPrevious: () => changeMonth(-1),
            onNext: () => changeMonth(1),
            onPick: pickMonth,
            onCurrent: () async {
              selectedMonth = monthStart(DateTime.now());
              await refresh();
            },
          ),
        ),
        Expanded(
          child: attendance.isEmpty
              ? Center(child: Text(tr('V tomto mesiaci nie sú záznamy.')))
              : RefreshIndicator(
                  onRefresh: refresh,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 90),
                    itemCount: attendance.length,
                    itemBuilder: (context, i) {
                      final item = Map<String, dynamic>.from(attendance[i]);
                      return Card(
                        child: ListTile(
                          onTap: () => openAttendance(item),
                          title: Text(
                            tr('${displayIsoDate(item['work_date'].toString())} • ${item['user_name']}'),
                          ),
                          subtitle: Text(
                            tr('${item['location_name']} • ${tr(item['type'].toString())}\n'
                            '${item['time_from'] ?? '—'}${item['time_to'] == null ? '' : ' – ${item['time_to']}'} • ${((item['hours'] as num?) ?? 0).toStringAsFixed(2)} h • ${tr(item['status'].toString())}'),
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) {
                              if (value == 'edit') openAttendance(item);
                              if (value == 'delete') deleteAttendance(item);
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'edit', child: Text(tr('Upraviť'))),
                              PopupMenuItem(value: 'delete', child: Text(tr('Odstrániť'))),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class AdminEmployeePage extends StatefulWidget {
  final Map<String, dynamic>? employee;
  final List<dynamic> locations;
  const AdminEmployeePage({
    super.key,
    required this.employee,
    required this.locations,
  });

  @override
  State<AdminEmployeePage> createState() => _AdminEmployeePageState();
}

class _AdminEmployeePageState extends State<AdminEmployeePage> {
  late final TextEditingController personalNumber;
  late final TextEditingController name;
  late final TextEditingController login;
  late final TextEditingController email;
  final password = TextEditingController();
  final Set<int> locationIds = <int>{};
  String role = 'employee';
  bool active = true;
  bool busy = false;
  String? error;

  bool get editing => widget.employee != null;

  @override
  void initState() {
    super.initState();
    final item = widget.employee;
    personalNumber = TextEditingController(text: item?['personal_number']?.toString() ?? '');
    email = TextEditingController(text: item?['email']?.toString() ?? '');
    name = TextEditingController(text: item?['name']?.toString() ?? '');
    login = TextEditingController(text: item?['login']?.toString() ?? '');
    final rawLocationIds = item?['location_ids'];
    if (rawLocationIds is List) {
      locationIds.addAll(rawLocationIds.whereType<num>().map((x) => x.toInt()));
    }
    final legacyLocationId = item?['location_id'];
    if (locationIds.isEmpty && legacyLocationId is num) {
      locationIds.add(legacyLocationId.toInt());
    }
    role = item?['role']?.toString() ?? 'employee';
    active = item?['active'] as bool? ?? true;
  }

  @override
  void dispose() {
    personalNumber.dispose();
    name.dispose();
    email.dispose();
    login.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (locationIds.isEmpty && role != 'admin') {
      setState(() => error = 'Vyber aspoň jednu prevádzku');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = <String, dynamic>{
        'personal_number': personalNumber.text.trim(),
        'name': name.text.trim(),
        'email': email.text.trim(),
        'login': login.text.trim(),
        'location_ids': locationIds.toList()..sort(),
        'active': active,
        'role': role,
      };
      if (!editing) body['password'] = password.text;
      await api.request(
        editing ? '/api/users/${widget.employee!['id']}' : '/api/users',
        method: editing ? 'PATCH' : 'POST',
        body: body,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resetPassword() async {
    if (!editing) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminResetPasswordPage(employee: widget.employee!),
      ),
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Heslo zamestnanca bolo resetované.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: BrandAppTitle(editing ? 'Upraviť zamestnanca' : 'Nový zamestnanec'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: InputDecoration(labelText: tr('Práva')),
            items: [DropdownMenuItem(value: 'employee', child: Text(tr('OPERATOR'))), DropdownMenuItem(value: 'admin', child: Text(tr('ADMIN')))],
            onChanged: (value) => setState(() => role = value ?? 'employee'),
          ),
          const SizedBox(height: 12),
          TextField(controller: personalNumber, decoration: InputDecoration(labelText: tr('Osobné číslo'))),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: InputDecoration(labelText: tr('Meno'))),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: tr('E-mail pre pripomienky'))),
          const SizedBox(height: 12),
          TextField(controller: login, decoration: InputDecoration(labelText: tr('Login'))),
          const SizedBox(height: 12),
          if (!editing)
            TextField(
              controller: password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: tr('Heslo'),
                helperText: 'Minimálne 8 znakov',
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: resetPassword,
              icon: const Icon(Icons.password_outlined),
              label: Text(tr('Resetovať heslo zamestnanca')),
            ),
          const SizedBox(height: 12),
          Text(
            tr('Prevádzky'),
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: widget.locations.map<Widget>((item) {
                final id = (item['id'] as num).toInt();
                final selected = locationIds.contains(id);
                return CheckboxListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(item['name'].toString()),
                  subtitle: (item['city'] ?? '').toString().isEmpty
                      ? null
                      : Text(item['city'].toString()),
                  value: selected,
                  onChanged: (value) {
                    setState(() {
                      if (value == true) {
                        locationIds.add(id);
                      } else {
                        locationIds.remove(id);
                      }
                    });
                  },
                );
              }).toList(),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              tr('Zamestnanec si pri zadávaní dochádzky vyberie jednu z priradených prevádzok.'),
              style: TextStyle(fontSize: 12),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Aktívny účet')),
            value: active,
            onChanged: (value) => setState(() => active = value),
          ),
          if (error != null)
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : save,
            child: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Uložiť')),
          ),
        ],
      ),
    );
  }
}

class AdminResetPasswordPage extends StatefulWidget {
  final Map<String, dynamic> employee;
  const AdminResetPasswordPage({super.key, required this.employee});

  @override
  State<AdminResetPasswordPage> createState() => _AdminResetPasswordPageState();
}

class _AdminResetPasswordPageState extends State<AdminResetPasswordPage> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final next = password.text;
    if (next.length < 8) {
      setState(() => error = 'Nové heslo musí mať aspoň 8 znakov');
      return;
    }
    if (next != confirmation.text) {
      setState(() => error = 'Heslá sa nezhodujú');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '/api/users/${widget.employee['id']}/reset-password',
        method: 'POST',
        body: {'new_password': next},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final employeeName = widget.employee['name']?.toString() ?? '';
    final employeeLogin = widget.employee['login']?.toString() ?? '';
    return Scaffold(
      appBar: AppBar(title: const BrandAppTitle('Resetovať heslo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(employeeName, style: Theme.of(context).textTheme.titleLarge),
          Text(tr('Login: $employeeLogin')),
          const SizedBox(height: 18),
          TextField(
            controller: password,
            obscureText: true,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: tr('Nové heslo'),
              helperText: 'Minimálne 8 znakov',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: confirmation,
            obscureText: true,
            onSubmitted: (_) => save(),
            decoration: InputDecoration(labelText: tr('Zopakovať nové heslo')),
          ),
          const SizedBox(height: 8),
          Text(tr('Po resete sa zamestnanec odhlási zo všetkých aktívnych prihlásení.')),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: busy ? null : save,
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.password_outlined),
            label: Text(tr('Resetovať heslo')),
          ),
        ],
      ),
    );
  }
}

class AdminLocationPage extends StatefulWidget {
  final Map<String, dynamic>? location;
  const AdminLocationPage({super.key, this.location});

  @override
  State<AdminLocationPage> createState() => _AdminLocationPageState();
}

class _AdminLocationPageState extends State<AdminLocationPage> {
  late final TextEditingController name;
  late final TextEditingController city;
  late final TextEditingController address;
  bool kmEnabled = false;
  bool busy = false;
  String? error;

  bool get editing => widget.location != null;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.location?['name']?.toString() ?? '');
    city = TextEditingController(text: widget.location?['city']?.toString() ?? '');
    address = TextEditingController(text: widget.location?['address']?.toString() ?? '');
    kmEnabled = widget.location?['km_enabled'] == true;
  }

  @override
  void dispose() {
    name.dispose();
    city.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        editing ? '/api/locations/${widget.location!['id']}' : '/api/locations',
        method: editing ? 'PATCH' : 'POST',
        body: {
          'name': name.text.trim(),
          'city': city.text.trim(),
          'address': address.text.trim(),
          'km_enabled': kmEnabled,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: BrandAppTitle(editing ? 'Upraviť prevádzku' : 'Nová prevádzka'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: name, decoration: InputDecoration(labelText: tr('Názov'))),
          const SizedBox(height: 12),
          TextField(controller: city, decoration: InputDecoration(labelText: tr('Mesto'))),
          const SizedBox(height: 12),
          TextField(controller: address, decoration: InputDecoration(labelText: tr('Adresa'))),
          const SizedBox(height: 8),
          CheckboxListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Povoliť zadávanie kilometrov')), subtitle: Text(tr('Zamestnanec pri tejto prevádzke uvidí pole KM.')), value: kmEnabled, onChanged: (value) => setState(() => kmEnabled = value ?? false)),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy ? null : save,
            child: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Uložiť')),
          ),
        ],
      ),
    );
  }
}

class AdminAttendancePage extends StatefulWidget {
  final Map<String, dynamic>? item;
  final List<dynamic> users;
  final List<dynamic> locations;
  const AdminAttendancePage({
    super.key,
    this.item,
    required this.users,
    required this.locations,
  });

  @override
  State<AdminAttendancePage> createState() => _AdminAttendancePageState();
}

class _AdminAttendancePageState extends State<AdminAttendancePage> {
  DateTime day = DateTime.now();
  int? userId;
  int? locationId;
  String type = 'Práca';
  String status = 'approved';
  TimeOfDay from = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay to = const TimeOfDay(hour: 16, minute: 0);
  late final TextEditingController breakCtrl;
  bool deductBreak = true;
  late final TextEditingController kmCtrl;
  late final TextEditingController noteCtrl;
  bool busy = false;
  String? error;

  static const types = [
    'Práca',
    'Dovolenka',
    'Lekár',
    'PN',
    'OČR',
    'Náhradné voľno',
    'Iné',
  ];

  bool get editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    day = DateTime.tryParse(item?['work_date']?.toString() ?? '') ?? DateTime.now();
    userId = item?['user_id'] as int? ?? (widget.users.isNotEmpty ? widget.users.first['id'] as int : null);
    locationId = item?['location_id'] as int? ??
        (widget.locations.isNotEmpty ? widget.locations.first['id'] as int : null);
    type = item?['type']?.toString() ?? 'Práca';
    status = item?['status']?.toString() ?? 'approved';
    from = parseTime(item?['time_from']?.toString(), const TimeOfDay(hour: 8, minute: 0));
    to = parseTime(item?['time_to']?.toString(), const TimeOfDay(hour: 16, minute: 0));
    breakCtrl = TextEditingController(text: '${item?['break_minutes'] ?? 30}');
    deductBreak = item?['deduct_break'] != false;
    kmCtrl = TextEditingController(text: '${item?['km'] ?? 0}');
    noteCtrl = TextEditingController(text: item?['note']?.toString() ?? '');
  }

  @override
  void dispose() {
    breakCtrl.dispose();
    kmCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  bool get kmEnabledForLocation {
    final loc = widget.locations.cast<dynamic>().firstWhere((x) => x?['id'] == locationId, orElse: () => null);
    return loc?['km_enabled'] == true;
  }

  Future<void> save() async {
    if (userId == null || locationId == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = <String, dynamic>{
        'work_date': isoDate(day),
        'user_id': userId,
        'location_id': locationId,
        'type': type,
        'time_from': (type == 'Práca' || type == 'Lekár') ? formatTime(from) : null,
        'time_to': (type == 'Práca' || type == 'Lekár') ? formatTime(to) : null,
        'break_minutes': type == 'Práca' ? int.tryParse(breakCtrl.text) ?? 0 : 0,
        'deduct_break': type == 'Práca' ? deductBreak : false,
        'km': type == 'Práca' && kmEnabledForLocation ? int.tryParse(kmCtrl.text) ?? 0 : 0,
        'note': noteCtrl.text.trim(),
      };

      if (editing) {
        body['status'] = status;
        await api.request(
          '/api/attendance/${widget.item!['id']}',
          method: 'PATCH',
          body: body,
        );
      } else {
        final created = Map<String, dynamic>.from(
          await api.request('/api/attendance', method: 'POST', body: body),
        );
        if (status != 'approved') {
          await api.request(
            '/api/attendance/${created['id']}',
            method: 'PATCH',
            body: {'status': status},
          );
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final usesTime = type == 'Práca' || type == 'Lekár';
    return Scaffold(
      appBar: AppBar(
        title: BrandAppTitle(editing ? 'Upraviť dochádzku' : 'Nová dochádzka'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Dátum')),
            subtitle: Text(tr(displayDate(day))),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035, 12, 31),
                initialDate: day,
              );
              if (picked != null) setState(() => day = picked);
            },
          ),
          DropdownButtonFormField<int>(
            initialValue: userId,
            decoration: InputDecoration(labelText: tr('Zamestnanec')),
            items: widget.users
                .map<DropdownMenuItem<int>>(
                  (item) => DropdownMenuItem<int>(
                    value: item['id'] as int,
                    child: Text('${item['personal_number']} – ${item['name']}'),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => userId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: locationId,
            decoration: InputDecoration(labelText: tr('Prevádzka')),
            items: widget.locations
                .map<DropdownMenuItem<int>>(
                  (item) => DropdownMenuItem<int>(
                    value: item['id'] as int,
                    child: Text(item['name'].toString()),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() { locationId = value; if (!kmEnabledForLocation) kmCtrl.text = '0'; }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: InputDecoration(labelText: tr('Typ')),
            items: types
                .map((value) => DropdownMenuItem(value: value, child: Text(tr(value))))
                .toList(),
            onChanged: (value) => setState(() => type = value!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: status,
            decoration: InputDecoration(labelText: tr('Stav')),
            items: [
              DropdownMenuItem(value: 'approved', child: Text(tr('Schválené'))),
              DropdownMenuItem(value: 'pending', child: Text(tr('Čaká na schválenie'))),
              DropdownMenuItem(value: 'rejected', child: Text(tr('Zamietnuté'))),
            ],
            onChanged: (value) => setState(() => status = value!),
          ),
          if (usesTime) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: from);
                      if (picked != null) setState(() => from = picked);
                    },
                    child: Text(tr('Od ${formatTime(from)}')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: to);
                      if (picked != null) setState(() => to = picked);
                    },
                    child: Text(tr('Do ${formatTime(to)}')),
                  ),
                ),
              ],
            ),
          ],
          if (type == 'Práca') ...[
            const SizedBox(height: 12),
            TextField(
              controller: breakCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('Prestávka v minútach')),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Odpočítať prestávku z pracovného času')),
              value: deductBreak,
              onChanged: (value) => setState(() => deductBreak = value ?? true),
            ),
            if (kmEnabledForLocation) ...[
              const SizedBox(height: 12),
              TextField(controller: kmCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Kilometre (km)'), suffixText: 'km')),
            ],
          ],
          const SizedBox(height: 12),
          TextField(
            controller: noteCtrl,
            maxLines: 3,
            decoration: InputDecoration(labelText: tr('Poznámka')),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(tr(error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy ? null : save,
            child: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Uložiť')),
          ),
        ],
      ),
    );
  }
}
