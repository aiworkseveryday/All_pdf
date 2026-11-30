# Allpdf

An Android PDF editor and toolbox, built with Flutter and a Kotlin engine on PDFBox.

## What it does

- **Edit text in its original font.** Changed letters are drawn with the document's own embedded font, and the background is left untouched. Letters the PDF doesn't contain are borrowed from metric-compatible twins (Carlito, Caladea, Liberation).
- **Sign, draw, highlight, whiteout, add text** and **redact**. Redact deletes the text and blacks out image pixels instead of only covering them.
- **Tools grid:** Merge, Split, Remove or Extract pages, Organize, Rotate, Scan to PDF, Compress, Repair, JPG to PDF, PDF to JPG, Page numbers, Watermark, Crop, Protect, Unlock, Compare.
- **Coming next (online):** OCR, Word, PowerPoint and Excel to and from PDF, HTML to PDF, PDF/A, AI summary and translation.

## Layout

- `lib/`: Flutter UI. `ui.dart` holds the theme and widgets, `editor_screen.dart` the editor, and `tools/` the tool screens.
- `android/app/src/main/kotlin/.../`:
  - `PdfEngine.kt`: text editing and redaction
  - `GlyphScanner.kt`: maps each glyph to its content-stream operator
  - `ToolsEngine.kt`: whole-document tools
  - `MainActivity.kt`: the `paperpen/pdf` method channel

## Build

```bash
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64
```

## Fonts

The bundled fonts are under the SIL Open Font License, plus the Liberation fonts licence. The licence files sit next to the fonts in `android/app/src/main/assets/fonts` and `assets/fonts`.
