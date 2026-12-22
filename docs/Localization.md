# Translating Focus Trail

## Model

English strings in the Swift source serve as keys. [Localization.swift](../Sources/Localization.swift) provides `Language`, `L10n` and `tr`. On a fresh install the interface starts in English. The app loads the five [UTF-8 JSON catalogs](../Resources/Languages) from its own bundle. Local checks load the same catalogs from the source tree. Missing entries fall back to English. The language is stored with appearance preferences on the current Mac.

Use `tr("Focus #{0} · {1}", id, title)`. Numbered placeholders can move. Only the template is formatted, so a task titled `Example {0}` remains intact. Keep leading spaces, separators, newlines, key combinations, command prefixes and argument numbers. Avoid translating command names, identifiers, task text or participant names.

[Instructions.swift](../Sources/Instructions.swift) builds the portable eight-rule block and command reference. The running application substitutes available shortcuts and, for the full reference only, meeting names. [Export.swift](../Tools/Export.swift) writes English documents with example names.

New history entries use stable English actions and structured metadata. Display strings reflect the selected language. [Russian.swift](../Sources/Russian.swift) supports earlier input aliases, inflected roster names and known historical formats. Original records remain unchanged. Avoid removing a historical alias or modifying stored action keys to change a display label.

## Add or update a translation

1. For a new string, add an English literal in the UI and the same key in every catalog. Translate values only. Supply translations for dynamic keys such as phase titles too.
2. For a new language, add the language code and native name to `Language`, a complete JSON catalog, the code in `CFBundleLocalizations` and a localized `Resources/<code>.lproj/InfoPlist.strings`. The macOS permission panel uses the system language. Update the picker layout, command hints, language checks, help, README and examples.
3. Check a narrow screen, the light and dark palettes, long labels, accessibility descriptions, batch errors, history and both clipboard actions. Make sure the personal list is hidden in meeting mode.
4. Regenerate the English exports after changing the templates.

```sh
Tools/check-languages
Tools/swift-build Tools/Export.swift -o .build/export
.build/export
Tools/swift-build Tests/Checks.swift -o .build/checks
.build/checks
Tools/check-ui
```

The catalog check rejects duplicate keys, empty translations, missing literal keys and placeholder changes. Runtime checks exercise explicit language selection, old records, literal braces, settings persistence and invalid commands. UI snapshots in `.build` contain fictional tasks. Only use these fixtures for documentation.

## Appearance

[Appearance.swift](../Sources/Appearance.swift) parses a complete command into a temporary value, checks ranges and contrast, then returns it. [AppearanceView.swift](../Sources/AppearanceView.swift) sends the same commands for its presets, color wells, sliders and switches. The driver saves validated settings outside task history. The appearance export is a reusable line beginning with `;language`.

Keep task commands and appearance syntax distinct. `;reset` restores display preferences while preserving the selected language. `/reset` is an alias for the destructive list-clear request and always needs confirmation in the panel.
