# UI languages

The portal and Flutter app share Slovak, English and Hungarian UI translations.
Edit `ui.tsv` (source | English | Hungarian | optional Slovak override for legacy English labels), then run
`python tools/build_ui_locales.py`. Commit both generated catalogues.
Numeric placeholders such as `{0}` preserve dynamic values. Avoid broad
word replacement: job descriptions, employee/site names and notes are data.

Web: `ui-i18n.js` translates text and accessible labels from the catalogue,
including asynchronously inserted forms. It remembers the original source
text for repeat language changes. Input values and option values are never
translated; options without an explicit value have their original value pinned.
Mark new user-content nodes with `translate="no"`. `ui-i18n.css` places language
selectors in page headers and on login screens. The preference is stored under
`miell_language`; other tabs receive storage updates.

Android: `ui_language.dart` persists the same preference with SharedPreferences,
localises Material date/time controls, and rebuilds screens without discarding
form controllers. Quality receives the native preference before it loads; a
same-origin JavaScript channel returns changes made inside Quality to Flutter.
Install APK version 0.7.0 or later for the native attendance screens.

Generated reports, emails, uploaded instructions, Quality alerts and chart
artifacts retain their original language. No external translation service is
called and no business data is sent to a translation provider.

Validation:

- `node --test test_ui_languages.cjs` (Playwright and Chrome required): mocked
  admin/operator screens, persistence across UI changes, protected data and
  all OKtoRUN questions. No real records or emails are created.
- `flutter test test/ui_language_test.dart`: saved preference, login form state,
  attendance display labels and unchanged API enum values.
