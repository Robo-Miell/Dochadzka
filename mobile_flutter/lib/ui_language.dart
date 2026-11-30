import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ui_catalog.dart';

final uiLanguage = ValueNotifier<String>('sk');
const uiLanguages = ['sk', 'en', 'hu'];
const uiLanguageKey = 'miell_language';

Future<void> loadUiLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(uiLanguageKey);
  if (uiLanguages.contains(saved)) uiLanguage.value = saved!;
}

Future<void> setUiLanguage(String value) async {
  if (!uiLanguages.contains(value)) return;
  uiLanguage.value = value;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(uiLanguageKey, value);
}

final _aliases = () {
  final result = <String, List<String>>{};
  for (final entry in uiCatalog.entries) {
    result.putIfAbsent(entry.key, () => entry.value);
    for (final value in entry.value) {
      result.putIfAbsent(value, () => entry.value);
    }
  }
  return result;
}();
final _templates = [
  for (final entry in uiCatalog.entries)
    if (RegExp(r'\{\d+\}').hasMatch(entry.key))
      (
        RegExp(
            '^${entry.key.split(RegExp(r'\{\d+\}')).map(RegExp.escape).join('(.+?)')}\$'),
        RegExp(r'\{(\d+)\}').allMatches(entry.key).map((m) => m[1]!).toList(),
        entry.value,
      ),
]..sort((a, b) => b.$1.pattern.length.compareTo(a.$1.pattern.length));

/// Translate UI text only. API enums and user-written values remain unchanged.
String tr(String value) {
  if (value.startsWith('Exception: ')) return tr(value.substring(11));
  final source = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  final index = uiLanguages.indexOf(uiLanguage.value);
  final entry = _aliases[source];
  if (entry != null) return entry[index];
  for (final template in _templates) {
    final match = template.$1.firstMatch(source);
    if (match != null) {
      return template.$3[index].replaceAllMapped(
          RegExp(r'\{(\d+)\}'), (m) => match[template.$2.indexOf(m[1]!) + 1]!);
    }
  }
  if (source.startsWith('+ ')) return '+ ${tr(source.substring(2))}';
  if (source.endsWith(':') &&
      _aliases.containsKey(source.substring(0, source.length - 1))) {
    return '${tr(source.substring(0, source.length - 1))}:';
  }
  return value;
}

class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: uiLanguage,
        builder: (context, value, _) => PopupMenuButton<String>(
          tooltip: tr('Jazyk'),
          initialValue: value,
          onSelected: setUiLanguage,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'sk', child: Text('SK · Slovenčina')),
            PopupMenuItem(value: 'en', child: Text('EN · English')),
            PopupMenuItem(value: 'hu', child: Text('HU · Magyar')),
          ],
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.language, size: 20),
                const SizedBox(width: 4),
                Text(value.toUpperCase(), style: const TextStyle(fontSize: 13)),
              ])),
        ),
      );
}
