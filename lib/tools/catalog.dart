import 'package:flutter/material.dart';

import '../ui.dart';

enum ToolId {
  merge,
  split,
  removePages,
  extractPages,
  organize,
  scan,
  compress,
  repair,
  ocr,
  jpgToPdf,
  wordToPdf,
  pptToPdf,
  excelToPdf,
  htmlToPdf,
  pdfToJpg,
  pdfToWord,
  pdfToPpt,
  pdfToExcel,
  pdfToPdfa,
  rotate,
  pageNumbers,
  watermark,
  crop,
  edit,
  unlock,
  protect,
  sign,
  redact,
  compare,
  summarize,
  translate,
}

class ToolDef {
  const ToolDef(this.id, this.title, this.subtitle, this.icon, this.color, {this.ready = true});
  final ToolId id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;

  /// false = shown with a "Soon" badge (needs the online service).
  final bool ready;
}

class ToolGroup {
  const ToolGroup(this.title, this.tools);
  final String title;
  final List<ToolDef> tools;
}

const toolGroups = [
  ToolGroup('Organize', [
    ToolDef(ToolId.merge, 'Merge PDF', 'Join several PDFs into one, in the order you want.', Icons.call_merge_rounded, Duo.red),
    ToolDef(ToolId.split, 'Split PDF', 'Break a PDF into separate files by pages or ranges.', Icons.call_split_rounded, Duo.red),
    ToolDef(ToolId.removePages, 'Remove pages', 'Pick the pages you don\'t want and drop them.', Icons.delete_sweep_rounded, Duo.red),
    ToolDef(ToolId.extractPages, 'Extract pages', 'Pull chosen pages out into a new PDF.', Icons.file_copy_rounded, Duo.red),
    ToolDef(ToolId.organize, 'Organize PDF', 'Reorder, rotate and delete pages by dragging.', Icons.dashboard_customize_rounded, Duo.red),
    ToolDef(ToolId.scan, 'Scan to PDF', 'Use the camera to scan paper into a clean PDF.', Icons.document_scanner_rounded, Duo.red),
  ]),
  ToolGroup('Optimize', [
    ToolDef(ToolId.compress, 'Compress PDF', 'Make the file smaller while keeping it sharp.', Icons.compress_rounded, Duo.green),
    ToolDef(ToolId.repair, 'Repair PDF', 'Fix a damaged PDF and recover what it can.', Icons.healing_rounded, Duo.green),
    ToolDef(ToolId.ocr, 'OCR PDF', 'Turn scanned pages into searchable text.', Icons.text_snippet_rounded, Duo.green, ready: false),
  ]),
  ToolGroup('Convert to PDF', [
    ToolDef(ToolId.jpgToPdf, 'JPG to PDF', 'Turn photos and pictures into a PDF.', Icons.image_rounded, Duo.yellow),
    ToolDef(ToolId.wordToPdf, 'Word to PDF', 'Convert DOC and DOCX files to PDF.', Icons.description_rounded, Duo.blue, ready: false),
    ToolDef(ToolId.pptToPdf, 'PowerPoint to PDF', 'Convert slides to PDF.', Icons.slideshow_rounded, Duo.orange, ready: false),
    ToolDef(ToolId.excelToPdf, 'Excel to PDF', 'Convert spreadsheets to PDF.', Icons.grid_on_rounded, Duo.green, ready: false),
    ToolDef(ToolId.htmlToPdf, 'HTML to PDF', 'Save a web page as a PDF.', Icons.language_rounded, Duo.yellow, ready: false),
  ]),
  ToolGroup('Convert from PDF', [
    ToolDef(ToolId.pdfToJpg, 'PDF to JPG', 'Save each page as a picture, or pull out the pictures.', Icons.photo_library_rounded, Duo.yellow),
    ToolDef(ToolId.pdfToWord, 'PDF to Word', 'Get an editable DOCX file.', Icons.description_rounded, Duo.blue, ready: false),
    ToolDef(ToolId.pdfToPpt, 'PDF to PowerPoint', 'Get editable slides.', Icons.slideshow_rounded, Duo.orange, ready: false),
    ToolDef(ToolId.pdfToExcel, 'PDF to Excel', 'Pull tables into a spreadsheet.', Icons.grid_on_rounded, Duo.green, ready: false),
    ToolDef(ToolId.pdfToPdfa, 'PDF to PDF/A', 'Archive-safe PDF for long-term storage.', Icons.inventory_2_rounded, Duo.blue, ready: false),
  ]),
  ToolGroup('Edit', [
    ToolDef(ToolId.edit, 'Edit PDF', 'Change text in its original font, add text, draw.', Icons.edit_document, Duo.purple),
    ToolDef(ToolId.rotate, 'Rotate PDF', 'Turn pages the right way up.', Icons.rotate_right_rounded, Duo.purple),
    ToolDef(ToolId.pageNumbers, 'Page numbers', 'Add page numbers where you want them.', Icons.format_list_numbered_rounded, Duo.purple),
    ToolDef(ToolId.watermark, 'Watermark', 'Stamp text or a picture over the pages.', Icons.water_drop_rounded, Duo.purple),
    ToolDef(ToolId.crop, 'Crop PDF', 'Trim the edges of the pages.', Icons.crop_rounded, Duo.purple),
  ]),
  ToolGroup('Security', [
    ToolDef(ToolId.unlock, 'Unlock PDF', 'Remove the password from a PDF you can open.', Icons.lock_open_rounded, Duo.blue),
    ToolDef(ToolId.protect, 'Protect PDF', 'Add a password so only you can open it.', Icons.lock_rounded, Duo.blue),
    ToolDef(ToolId.sign, 'Sign PDF', 'Draw your signature once and place it anywhere.', Icons.draw_rounded, Duo.blue),
    ToolDef(ToolId.redact, 'Redact PDF', 'Permanently black out private details.', Icons.format_strikethrough_rounded, Duo.blue),
    ToolDef(ToolId.compare, 'Compare PDF', 'See what text changed between two versions.', Icons.compare_rounded, Duo.blue),
  ]),
  ToolGroup('AI', [
    ToolDef(ToolId.summarize, 'AI Summarizer', 'Get the key points of a long PDF.', Icons.auto_awesome_rounded, Duo.orange, ready: false),
    ToolDef(ToolId.translate, 'Translate PDF', 'Translate a PDF into another language.', Icons.translate_rounded, Duo.orange, ready: false),
  ]),
];

ToolDef toolDef(ToolId id) => toolGroups.expand((g) => g.tools).firstWhere((t) => t.id == id);
