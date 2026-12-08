# Localization

The app is written in English and translated into German (`de`), Spanish
(`es`), French (`fr`), Italian (`it`, added 2026-12-08 after a request from
the field), Japanese (`ja`), Korean (`ko`) and Simplified Chinese
(`zh-Hans`). iOS, iPadOS and macOS pick the language from the system or the
per-app language setting; there is no picker in the app. The web app
(openshape-cloud) uses the same translations and has its own picker in
Settings.

All translations are in one file: `openshape3d/Localizable.xcstrings`. The
English sentence is the key.

## Writing text that people see

| Where the text is | What to write | Why |
| --- | --- | --- |
| A literal given straight to SwiftUI: `Text("Done")`, `Button("Cancel")`, `Label`, `Toggle`, `.navigationTitle`, `.help`, `.accessibilityLabel` … | nothing extra | SwiftUI looks it up itself |
| Any plain `String`: a command title, a status line, an error message, a label passed to one of our own views, a ternary or a `+` of literals even inside `Text(...)` | `L("Select a face first")` | a `String` is shown as it is |
| A sentence with values | `L("Imported \(count) parts")` | the values are kept apart, so a translation can move them |
| One thing or several | `LCount(n, one: "\(n) face selected", other: "\(n) faces selected")` | never build a plural by adding "s" |
| A `String(format:)` with words | `String(format: LFormat("Within %.2f mm"), tolerance)` | the translation keeps the specifiers |
| A name that is stored or compared in English (a material preset, an environment, an enum raw value used in files or by assistants) | keep the English as the identity; mark it with `LMark("Brushed Steel")` (or list it in `Localization.rawValueNames`) and show it with `LKey(name)` | the stored name must not change with the language |

`L`, `LCount`, `LFormat`, `LMark` and `LKey` are in
`openshape3d/Model/Localization.swift`. In English, `L("...")` returns exactly
what the plain literal returned, so tests and saved documents are unaffected.

Not translated on purpose: accessibility identifiers, log lines, file formats
and file contents, the assistant protocol (`Agent/`, the assistant's wire
formats and prompts), technical parser errors, product names, units.

Things that still read English in every language, and why:

- Numbers use a decimal point, and lengths are typed with one.
- Default names created before the language changed (bodies, sketches,
  features) stay as they were made; they are part of the document.
- Sample designs keep their English names (the Demos folder is found by name).

## The tools (`scripts/l10n/`)

```sh
# After adding or changing text: build, then bring the catalog in step with the source.
xcodebuild build -scheme openshape3d -destination 'platform=iOS Simulator,id=<UDID>' -derivedDataPath <DD>
python3 scripts/l10n/catalog.py sync <DD>/Build/Intermediates.noindex/openshape3d.build/Debug-iphonesimulator/openshape3d.build/Objects-normal/arm64

python3 scripts/l10n/catalog.py missing de > de-todo.json   # what German still lacks
python3 scripts/l10n/catalog.py merge de de-done.json       # take { "English": "Deutsch" } back in
python3 scripts/l10n/catalog.py check                       # every key, every language, placeholders intact
```

- `catalog.py sync` reads the `L()` family's keys from the source and, given
  the build's objects folder, the keys the compiler collected from SwiftUI
  literals (`*.stringsdata`). Keys no longer used are removed.
- `classify.py` / `wrap.py` are the audit that introduced `L()`: they list
  every string literal that looks like prose and is neither translated by
  SwiftUI nor wrapped, so new text can be checked the same way
  (`python3 scripts/l10n/classify.py <objects> --only review`). `rules.py`
  holds what counts as visible text.

`scripts/l10n/glossaries/<lang>.md` is each language's term list (tool names,
geometry words, interface conventions). New text is translated against it so
the same tool keeps the same name.

`LocalizationTests` checks the helper, that the app carries every language,
and that every name shown through `LKey` is in the catalog.

## Placeholders in translations

- `%@` in an `L()` key stands for an interpolated value; a translation may
  reorder them with `%1$@`, `%2$@`. `%%` is a percent sign.
- SwiftUI keys use the system's specifiers (`%lld`, `%@`); keep them.
- `LFormat` keys are `printf` formats; keep each specifier as it is, in order.

## The web app

The web engine is this same Swift code, so `L()` works there too: without an
app bundle it reads `Localization.table`, which the page fills from
`web/src/lib/i18n/<lang>.json`. `openshape-cloud/core/scripts/sync_i18n.py`
writes those files from this catalog plus the few strings only the web app
has. After changing translations here, run it there.
