import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dochadzka_mobile/main.dart';
import 'package:dochadzka_mobile/ui_language.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    uiLanguage.value = 'sk';
  });
  tearDown(() => uiLanguage.value = 'sk');

  test(
      'language persists, invalid values are ignored and dynamic values survive',
      () async {
    await setUiLanguage('hu');
    expect(tr('Nový záznam'), 'Új bejegyzés');
    expect(tr('Osobné číslo: 001234'), 'Törzsszám: 001234');
    expect(tr('ZKW Topoľčany'), 'ZKW Topoľčany');
    expect(monthTitle(DateTime(2026, 10)), 'Október 2026');
    uiLanguage.value = 'sk';
    await loadUiLanguage();
    expect(uiLanguage.value, 'hu');
    await setUiLanguage('de');
    expect(uiLanguage.value, 'hu');
    await setUiLanguage('en');
    expect(monthTitle(DateTime(2026, 10)), 'October 2026');
    expect(tr('Od 06:00 do 14:00'), 'From 06:00 to 14:00');
  });

  testWidgets(
      'login language picker updates labels and preserves entered credentials',
      (tester) async {
    await tester.pumpWidget(ValueListenableBuilder<String>(
      valueListenable: uiLanguage,
      builder: (context, value, child) => MaterialApp(
        locale: Locale(value),
        supportedLocales: const [Locale('sk'), Locale('en'), Locale('hu')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: LoginPage(onLogin: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'operator-test');
    await tester.enterText(find.byType(TextField).last, 'not-a-real-password');
    await tester.tap(find.byType(LanguagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HU · Magyar'));
    await tester.pumpAndSettle();
    expect(find.text('Jelszó'), findsOneWidget);
    expect(find.text('Bejelentkezés'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'operator-test');
    expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        'not-a-real-password');
    await setUiLanguage('en');
    await tester.pumpAndSettle();
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets(
      'attendance type labels translate but values stay compatible with API',
      (tester) async {
    await setUiLanguage('hu');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('hu'),
      supportedLocales: const [Locale('sk'), Locale('en'), Locale('hu')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: AddAttendancePage(locations: const [
        {'id': 1, 'name': 'Práca', 'km_enabled': true}
      ], defaultLocationId: 1),
    ));
    await tester.pumpAndSettle();
    final dropdown = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>).first);
    expect(dropdown.initialValue, 'Práca');
    expect(find.text('Munka'), findsWidgets);
    expect(find.text('Práca'), findsWidgets); // raw site name is not translated
  });
}
