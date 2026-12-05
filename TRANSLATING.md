# Translations

The app currently includes English, Russian, Spanish and Simplified Chinese. The Mac app keeps its own copies in `macos/Sources/KillSwitchMac/locales` and started from these files. Update both places when a shared string changes, and keep Mac-only wording (helper, tunnel, packet filter) in the Mac copies. These are initial translations; community language review is welcome, especially for protection and error messages. They have not been certified by professional translators.

The app follows the current user's Windows UI language, not regional date/number settings. A regional language such as es-MX falls back to es. An unsupported language falls back to English. There is no language selector in the window. Restart the app after changing the Windows UI language.

## Add a language

1. Copy `src/locales/en.xml` to `<culture-code>.xml`, for example `de.xml` or `pt-BR.xml`. Use a culture code recognized by .NET Framework on the target Windows version.
2. Translate each `<s>` value. Keep every key and every numbered placeholder (`{0}`, `{1}`) unchanged. Preserve the actual meaning of protection states and the exceptions described in help.
3. Escape XML characters, e.g. `&amp;`. Use UTF-8. Set the root's `language` attribute to the culture code for clarity.
4. Run `tests/run.ps1`, `tests/locales.ps1` and `build.ps1`. The build embeds all locale files; the app discovers them automatically. No code changes are needed.
5. Render layouts with the non-elevated preview build: `build.ps1 -Preview`, then `output\build\KillSwitch.Preview.exe --render degraded output\preview\de.png de`. Review longer labels, status/error text, tray menus, service messages and help. Preview does not change firewall rules or register a service.

Brand name, adapter names, server addresses and protocol names are not translated. Errors originating in Windows retain their original text, under a localized introduction; app-owned errors use language-neutral codes in the engine and are translated in the UI. Missing translation keys fall back to English.
