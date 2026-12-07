import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flashcard_quiz_app/core/errors/app_exceptions.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/domain/document_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Computes normalized token recall against expected golden tokens.
double _tokenRecall(String extracted, List<String> expectedTokens) {
  final actualTokens = extracted
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .split(' ')
      .where((t) => t.isNotEmpty)
      .toList();
  final counts = <String, int>{};
  for (final t in actualTokens) {
    counts[t] = (counts[t] ?? 0) + 1;
  }
  var matched = 0;
  for (final exp in expectedTokens) {
    final c = counts[exp] ?? 0;
    if (c > 0) {
      matched++;
      counts[exp] = c - 1;
    }
  }
  return expectedTokens.isEmpty ? 1.0 : matched / expectedTokens.length;
}

/// Computes Longest Common Subsequence reading-order fidelity in [0, 1].
double _lcsOrderScore(List<String> actual, List<String> expected) {
  if (expected.isEmpty) return 1.0;
  final m = actual.length;
  final n = expected.length;
  final dp = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));
  for (var i = 1; i <= m; i++) {
    for (var j = 1; j <= n; j++) {
      if (actual[i - 1] == expected[j - 1]) {
        dp[i][j] = dp[i - 1][j - 1] + 1;
      } else {
        dp[i][j] = dp[i - 1][j] >= dp[i][j - 1] ? dp[i - 1][j] : dp[i][j - 1];
      }
    }
  }
  return dp[m][n] / n;
}

void _writeZip(File target, Map<String, String> entries) {
  final archive = Archive();
  for (final e in entries.entries) {
    final bytes = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, bytes.length, bytes));
  }
  target.writeAsBytesSync(ZipEncoder().encode(archive));
}

/// Builds a valid minimal ISO-32000 PDF with optional FlateDecode streams,
/// ToUnicode Arabic CMap, scanned image page, or /Encrypt dictionary.
List<int> _buildMinimalPdf({
  required List<String> pageContents,
  bool compressStreams = false,
  bool includeArabicCmap = false,
  int? scannedImagePageIndex,
  bool encrypted = false,
}) {
  final buf = BytesBuilder();
  void writeStr(String s) => buf.add(latin1.encode(s));

  writeStr('%PDF-1.4\n');

  // Object 1: Catalog, Object 2: Pages
  final pageObjIds = <int>[];
  var nextId = 3;
  final fontObjId = nextId++;
  final cmapObjId = includeArabicCmap ? nextId++ : -1;
  final imageObjId = scannedImagePageIndex != null ? nextId++ : -1;

  final bodyObjects = <int, List<int>>{};

  // Font object
  if (includeArabicCmap) {
    bodyObjects[fontObjId] = latin1.encode(
      '<< /Type /Font /Subtype /Type0 /BaseFont /ArabicTest /ToUnicode $cmapObjId 0 R >>',
    );
    // CMap mapping 0x0001..0x0005 -> Arabic letters ق و ا ع د
    const cmap = '''
/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
1 begincodespacerange
<0001> <00FF>
endcodespacerange
6 beginbfchar
<0001> <0642>
<0002> <0648>
<0003> <0627>
<0004> <0639>
<0005> <062F>
<0006> <0020>
endbfchar
endcmap
''';
    final cmapBytes = latin1.encode(cmap);
    bodyObjects[cmapObjId] = [
      ...latin1.encode('<< /Length ${cmapBytes.length} >>\nstream\n'),
      ...cmapBytes,
      ...latin1.encode('\nendstream'),
    ];
  } else {
    bodyObjects[fontObjId] = latin1.encode(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    );
  }

  if (imageObjId != -1) {
    bodyObjects[imageObjId] = latin1.encode(
      '<< /Type /XObject /Subtype /Image /Width 100 /Height 100 >>',
    );
  }

  for (var i = 0; i < pageContents.length; i++) {
    final pageId = nextId++;
    final streamId = nextId++;
    pageObjIds.add(pageId);

    final isScanned = scannedImagePageIndex == i;
    final xObjPart = isScanned ? '/XObject << /Im1 $imageObjId 0 R >>' : '';
    bodyObjects[pageId] = latin1.encode(
      '<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 $fontObjId 0 R >> $xObjPart >> /Contents $streamId 0 R >>',
    );

    final rawStream = latin1.encode(pageContents[i]);
    if (compressStreams) {
      final compressed = zlib.encode(rawStream);
      bodyObjects[streamId] = [
        ...latin1.encode(
          '<< /Filter /FlateDecode /Length ${compressed.length} >>\nstream\n',
        ),
        ...compressed,
        ...latin1.encode('\nendstream'),
      ];
    } else {
      bodyObjects[streamId] = [
        ...latin1.encode('<< /Length ${rawStream.length} >>\nstream\n'),
        ...rawStream,
        ...latin1.encode('\nendstream'),
      ];
    }
  }

  bodyObjects[1] = latin1.encode('<< /Type /Catalog /Pages 2 0 R >>');
  final kids = pageObjIds.map((id) => '$id 0 R').join(' ');
  bodyObjects[2] = latin1.encode(
    '<< /Type /Pages /Kids [ $kids ] /Count ${pageObjIds.length} >>',
  );

  final sortedIds = bodyObjects.keys.toList()..sort();
  for (final id in sortedIds) {
    writeStr('$id 0 obj\n');
    buf.add(bodyObjects[id]!);
    writeStr('\nendobj\n');
  }

  final encryptPart = encrypted ? '/Encrypt << /Filter /Standard >>' : '';
  writeStr('trailer\n<< /Root 1 0 R $encryptPart >>\n%%EOF\n');
  return buf.toBytes();
}

void main() {
  late Directory tempDir;
  const pipeline = UnifiedExtractionPipeline();

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase1_golden_corpus_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Golden Corpus — TXT & Markdown (Per-File AR, EN, Mixed)', () {
    test('Arabic Markdown preserves Tashkeel, nested headings H1-H4, and >= 99.5% recall',
        () async {
      const content = '\uFEFF# قَوَاعِدُ البَيَانَاتِ\n\n'
          '## المَفَاتِيحُ\n\n'
          'المفتاح الأساسي يحدد كل صف بدقة.\n\n'
          '### المفتاح الأجنبي\n\n'
          '#### قيود التكامل المرجعي\n\n'
          'تضمن تطابق القيم بين الجداول المرتبطة.';
      final file = File(p.join(tempDir.path, 'ar_nested.md'))
        ..writeAsStringSync(content);

      final res = await pipeline.extractInBackground(
        localPath: file.path,
        fileExt: '.md',
        category: DocumentIngestionCategory.textMarkdown,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.sections.length, 4);
      expect(res.sections.map((s) => s.level).toList(), [1, 2, 3, 4]);
      expect(res.sections[1].parentLocalKey, res.sections[0].localKey);
      expect(res.sections[2].parentLocalKey, res.sections[1].localKey);
      expect(res.sections[3].parentLocalKey, res.sections[2].localKey);

      final fullText = res.chunks.map((c) => c.rawText).join(' ');
      expect(fullText, contains('قَوَاعِدُ البَيَانَاتِ'));
      final recall = _tokenRecall(
        fullText,
        [
          'قَوَاعِدُ',
          'البَيَانَاتِ',
          'المَفَاتِيحُ',
          'المفتاح',
          'الأساسي',
          'يحدد',
          'كل',
          'صف',
          'بدقة.',
          'المفتاح',
          'الأجنبي',
          'قيود',
          'التكامل',
          'المرجعي',
          'تضمن',
          'تطابق',
          'القيم',
          'بين',
          'الجداول',
          'المرتبطة.',
        ],
      );
      expect(recall, greaterThanOrEqualTo(0.995));
    });

    test('English Markdown preserves fenced code blocks without false heading detection',
        () async {
      const content = '# SQL Guide\n\n'
          '```sql\n# not a markdown heading\nSELECT * FROM flashcards;\n```\n\n'
          'Primary keys enforce uniqueness.';
      final file = File(p.join(tempDir.path, 'en_code.md'))
        ..writeAsStringSync(content);

      final res = await pipeline.extractInBackground(
        localPath: file.path,
        fileExt: '.md',
        category: DocumentIngestionCategory.textMarkdown,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.sections.length, 1);
      expect(res.chunks.any((c) => c.contentType == 'code'), isTrue);
      expect(
        res.chunks.map((c) => c.rawText).join(' '),
        contains('SELECT * FROM flashcards;'),
      );
    });
  });

  group('Golden Corpus — CSV (Quoted Multiline, Arabic UTF-8 BOM, Malformed Row)',
      () {
    test('RFC-4180 CSV preserves quoted multiline fields, escaped quotes, and Arabic cells',
        () async {
      const csvText = '\uFEFFالمصطلح,الشرح,Example\r\n'
          '"Primary Key","سطر أول\nسطر ثاني، مع فاصلة","""id"" TEXT PRIMARY KEY"\r\n'
          '"Foreign Key","يربط جدولين","REFERENCES decks(id)"\r\n';
      final file = File(p.join(tempDir.path, 'bilingual.csv'))
        ..writeAsStringSync(csvText);

      final res = await pipeline.extractInBackground(
        localPath: file.path,
        fileExt: '.csv',
        category: DocumentIngestionCategory.csv,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.totalUnits, 3);
      expect(res.extractedUnits, 3);
      final row2Cells = res.chunks[1].sourceLocator['cells'] as List<Object?>;
      expect(row2Cells.length, 3);
      expect(row2Cells[1], 'سطر أول\nسطر ثاني، مع فاصلة');
      expect(row2Cells[2], '"id" TEXT PRIMARY KEY');
    });

    test('Malformed unclosed-quote CSV row logs WARN_CSV_MALFORMED_ROW without silent drop',
        () async {
      const badCsv = 'Term,Def\n"Valid","OK"\n"Broken","unclosed quote';
      final file = File(p.join(tempDir.path, 'malformed.csv'))
        ..writeAsStringSync(badCsv);

      final res = await pipeline.extractInBackground(
        localPath: file.path,
        fileExt: '.csv',
        category: DocumentIngestionCategory.csv,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.extractionStatus, 'partial');
      expect(
        res.unitReports.any((r) => r.warningCode == 'WARN_CSV_MALFORMED_ROW'),
        isTrue,
      );
    });
  });

  group('Golden Corpus — XLSX (Multi-Sheet AR/EN & Cached/Uncached Formulas)', () {
    test('Extracts all sheets, cached formula values, and warns on uncached formulas',
        () async {
      final xlsxFile = File(p.join(tempDir.path, 'study_metrics.xlsx'));
      _writeZip(xlsxFile, {
        'xl/workbook.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="المفاهيم" sheetId="1" r:id="rId1"/>
    <sheet name="Scores" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>''',
        'xl/_rels/workbook.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Target="worksheets/sheet2.xml"/>
</Relationships>''',
        'xl/sharedStrings.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <si><t>المادة</t></si>
  <si><t>الدرجة</t></si>
  <si><t>نظم التشغيل</t></si>
  <si><t>Metric</t></si>
  <si><t>Value</t></si>
  <si><t>Total</t></si>
  <si><t>Average</t></si>
</sst>''',
        'xl/worksheets/sheet1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>
    <row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>95</v></c></row>
  </sheetData>
</worksheet>''',
        'xl/worksheets/sheet2.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1"><c r="A1" t="s"><v>3</v></c><c r="B1" t="s"><v>4</v></c></row>
    <row r="2"><c r="A2" t="s"><v>5</v></c><c r="B2"><f>SUM(B1:B1)</f><v>150</v></c></row>
    <row r="3"><c r="A3" t="s"><v>6</v></c><c r="B3"><f>AVERAGE(B1:B2)</f></c></row>
  </sheetData>
</worksheet>''',
      });

      final res = await pipeline.extractInBackground(
        localPath: xlsxFile.path,
        fileExt: '.xlsx',
        category: DocumentIngestionCategory.xlsx,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.sections.map((s) => s.heading).toList(), ['المفاهيم', 'Scores']);
      final allText = res.chunks.map((c) => c.rawText).join('\n');
      expect(allText, contains('نظم التشغيل'));
      expect(allText, contains('150')); // cached formula value preserved
      expect(allText, contains('=AVERAGE(B1:B2)')); // uncached formula preserved
      expect(
        res.unitReports
            .any((r) => r.warningCode == 'WARN_FORMULA_NO_CACHED_VALUE'),
        isTrue,
      );
    });
  });

  group('Golden Corpus — DOCX (Nested Headings, Tables, Embedded Visual Warning)',
      () {
    test('Extracts bilingual DOCX headings, table grid, order, and embedded visual warning',
        () async {
      final docxFile = File(p.join(tempDir.path, 'bilingual_lecture.docx'));
      _writeZip(docxFile, {
        'word/document.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
      <w:r><w:t>هندسة البرمجيات</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading2"/></w:pPr>
      <w:r><w:t>Architecture Patterns</w:t></w:r>
    </w:p>
    <w:p>
      <w:r><w:t>Repository pattern isolates data access.</w:t></w:r>
    </w:p>
    <w:tbl>
      <w:tr>
        <w:tc><w:p><w:r><w:t>النمط</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>الفائدة</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Offline-First</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>عمل مستمر بلا إنترنت</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:p>
      <w:r><w:drawing/></w:r>
    </w:p>
  </w:body>
</w:document>''',
      });

      final res = await pipeline.extractInBackground(
        localPath: docxFile.path,
        fileExt: '.docx',
        category: DocumentIngestionCategory.docx,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.sections.length, 2);
      expect(res.sections[0].level, 1);
      expect(res.sections[1].level, 2);
      expect(res.sections[1].parentLocalKey, res.sections[0].localKey);

      final actualOrder = res.chunks.map((c) => c.contentType).toList();
      expect(
        _lcsOrderScore(actualOrder, ['heading', 'heading', 'text', 'table']),
        1.0,
      );
      expect(
        res.chunks.where((c) => c.contentType == 'table').single.rawText,
        contains('عمل مستمر بلا إنترنت'),
      );
      expect(
        res.unitReports.any(
          (r) =>
              r.status == ExtractionUnitStatus.needsVisionAi &&
              r.warningCode == 'WARN_EMBEDDED_VISUAL_NEEDS_VISION',
        ),
        isTrue,
      );
    });
  });

  group('Golden Corpus — PPTX (Slides, Speaker Notes, Image-Only Slide)', () {
    test('Extracts slides in order, 100% speaker notes, and flags image-only slide',
        () async {
      final pptxFile = File(p.join(tempDir.path, 'fsrs_slides.pptx'));
      _writeZip(pptxFile, {
        'ppt/presentation.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
                xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <p:sldIdLst>
    <p:sldId id="256" r:id="rId1"/>
    <p:sldId id="257" r:id="rId2"/>
  </p:sldIdLst>
</p:presentation>''',
        'ppt/_rels/presentation.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Target="slides/slide1.xml"/>
  <Relationship Id="rId2" Target="slides/slide2.xml"/>
</Relationships>''',
        'ppt/slides/slide1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
       xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree>
    <p:sp><p:txBody><a:p><a:r><a:t>التكرار المتباعد FSRS-5</a:t></a:r></a:p></p:txBody></p:sp>
  </p:spTree></p:cSld>
</p:sld>''',
        'ppt/slides/_rels/slide1.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide1.xml"/>
</Relationships>''',
        'ppt/notesSlides/notesSlide1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<p:notes xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
         xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree>
    <p:sp><p:txBody><a:p><a:r><a:t>ملاحظة المحاضر: راجع منحنى النسيان بدقة.</a:t></a:r></a:p></p:txBody></p:sp>
  </p:spTree></p:cSld>
</p:notes>''',
        'ppt/slides/slide2.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
  <p:cSld><p:spTree><p:pic/></p:spTree></p:cSld>
</p:sld>''',
      });

      final res = await pipeline.extractInBackground(
        localPath: pptxFile.path,
        fileExt: '.pptx',
        category: DocumentIngestionCategory.pptx,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.totalUnits, 2);
      expect(res.extractedUnits, 1);

      final notesChunks =
          res.chunks.where((c) => c.contentType == 'slide_note').toList();
      expect(notesChunks.length, 1);
      expect(notesChunks.single.sourceLocator['slide'], 1);
      expect(
        notesChunks.single.rawText,
        contains('ملاحظة المحاضر: راجع منحنى النسيان بدقة.'),
      );

      final slide2Report = res.unitReports.firstWhere((r) => r.unitIndex == 2);
      expect(slide2Report.status, ExtractionUnitStatus.needsOcr);
      expect(slide2Report.warningCode, 'WARN_SCANNED_PAGE_NEEDS_OCR');
      expect(slide2Report.isRecoverable, isTrue);
    });
  });

  group('Golden Corpus — Digital PDF (EN FlateDecode, AR CMap, Scanned, Garbled, Encrypted, Damaged)',
      () {
    test('Clean multi-page English FlateDecode PDF achieves >= 99% recall and exact page locators',
        () async {
      final pdfFile = File(p.join(tempDir.path, 'en_digital.pdf'))
        ..writeAsBytesSync(
          _buildMinimalPdf(
            compressStreams: true,
            pageContents: [
              'BT /F1 12 Tf (Relational databases enforce schema integrity) Tj ET',
              'BT /F1 12 Tf (Transactions guarantee ACID properties) Tj ET',
            ],
          ),
        );

      final res = await pipeline.extractInBackground(
        localPath: pdfFile.path,
        fileExt: '.pdf',
        category: DocumentIngestionCategory.pdf,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.totalUnits, 2);
      expect(res.extractedUnits, 2);
      expect(res.chunks[0].sourceLocator['page'], 1);
      expect(res.chunks[1].sourceLocator['page'], 2);
      expect(
        _tokenRecall(
          res.chunks.map((c) => c.rawText).join(' '),
          [
            'Relational',
            'databases',
            'enforce',
            'schema',
            'integrity',
            'Transactions',
            'guarantee',
            'ACID',
            'properties',
          ],
        ),
        1.0,
      );
    });

    test('Clean Arabic digital PDF decodes UTF-16BE ToUnicode CMap accurately',
        () async {
      final pdfFile = File(p.join(tempDir.path, 'ar_digital.pdf'))
        ..writeAsBytesSync(
          _buildMinimalPdf(
            includeArabicCmap: true,
            pageContents: [
              'BT /F1 12 Tf <00010002000300040005> Tj ET', // قواعد
            ],
          ),
        );

      final res = await pipeline.extractInBackground(
        localPath: pdfFile.path,
        fileExt: '.pdf',
        category: DocumentIngestionCategory.pdf,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.extractedUnits, 1);
      expect(res.chunks.single.rawText, 'قواعد');
    });

    test('Hybrid PDF extracts digital page and logs WARN_SCANNED_PAGE_NEEDS_OCR for scanned page',
        () async {
      final pdfFile = File(p.join(tempDir.path, 'hybrid.pdf'))
        ..writeAsBytesSync(
          _buildMinimalPdf(
            scannedImagePageIndex: 1,
            pageContents: [
              'BT /F1 12 Tf (Page one native text layer) Tj ET',
              'q 100 0 0 100 0 0 cm /Im1 Do Q',
            ],
          ),
        );

      final res = await pipeline.extractInBackground(
        localPath: pdfFile.path,
        fileExt: '.pdf',
        category: DocumentIngestionCategory.pdf,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.totalUnits, 2);
      expect(res.extractedUnits, 1);
      final p2 = res.unitReports.firstWhere((r) => r.unitIndex == 2);
      expect(p2.status, ExtractionUnitStatus.needsOcr);
      expect(p2.warningCode, 'WARN_SCANNED_PAGE_NEEDS_OCR');
      expect(p2.isRecoverable, isTrue);
    });

    test('Corrupted Arabic font encoding logs WARN_ARABIC_FONT_GARBLE', () async {
      final pdfFile = File(p.join(tempDir.path, 'garbled.pdf'))
        ..writeAsBytesSync(
          _buildMinimalPdf(
            pageContents: [
              // UTF-16BE replacement characters FFFD representing missing ToUnicode CMap
              'BT /F1 12 Tf <FEFFFFFDFFFDFFFDFFFD> Tj ET',
            ],
          ),
        );

      final res = await pipeline.extractInBackground(
        localPath: pdfFile.path,
        fileExt: '.pdf',
        category: DocumentIngestionCategory.pdf,
      );

      expect(res.satisfiesZeroSilentDrop, isTrue);
      expect(res.extractedUnits, 0);
      expect(res.unitReports.single.status, ExtractionUnitStatus.needsOcr);
      expect(res.unitReports.single.warningCode, 'WARN_ARABIC_FONT_GARBLE');
      expect(res.unitReports.single.isRecoverable, isTrue);
    });

    test('Encrypted PDF logs WARN_UNIT_ENCRYPTED_OR_CORRUPT and damaged PDF throws ExtractionException',
        () async {
      final encPdf = File(p.join(tempDir.path, 'encrypted.pdf'))
        ..writeAsBytesSync(
          _buildMinimalPdf(
            encrypted: true,
            pageContents: ['BT (Secret) Tj ET'],
          ),
        );

      final encRes = await pipeline.extractInBackground(
        localPath: encPdf.path,
        fileExt: '.pdf',
        category: DocumentIngestionCategory.pdf,
      );
      expect(encRes.satisfiesZeroSilentDrop, isTrue);
      expect(encRes.unitReports.single.warningCode, 'WARN_UNIT_ENCRYPTED_OR_CORRUPT');
      expect(encRes.unitReports.single.isRecoverable, isTrue);

      final corruptPdf = File(p.join(tempDir.path, 'corrupt.pdf'))
        ..writeAsStringSync('NOT_A_VALID_PDF_BINARY');
      await expectLater(
        () => pipeline.extractInBackground(
          localPath: corruptPdf.path,
          fileExt: '.pdf',
          category: DocumentIngestionCategory.pdf,
        ),
        throwsA(isA<ExtractionException>()),
      );
    });
  });

  group('Phase 1 Image & Audio Ingestion Boundaries (No OCR/STT Execution)', () {
    test('Image and .aac audio return explicit needs_ocr / needs_stt reports',
        () async {
      final img = File(p.join(tempDir.path, 'scan.png'))
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final imgRes = await pipeline.extractInBackground(
        localPath: img.path,
        fileExt: '.png',
        category: DocumentIngestionCategory.image,
      );
      expect(imgRes.satisfiesZeroSilentDrop, isTrue);
      expect(imgRes.unitReports.single.status, ExtractionUnitStatus.needsOcr);
      expect(imgRes.unitReports.single.warningCode, 'WARN_IMAGE_PENDING_OCR');

      final aac = File(p.join(tempDir.path, 'voice.aac'))
        ..writeAsBytesSync([0xFF, 0xF1, 0x50, 0x80, 0x01]);
      final aacRes = await pipeline.extractInBackground(
        localPath: aac.path,
        fileExt: '.aac',
        category: DocumentIngestionCategory.audio,
      );
      expect(aacRes.satisfiesZeroSilentDrop, isTrue);
      expect(aacRes.unitReports.single.status, ExtractionUnitStatus.needsStt);
      expect(aacRes.unitReports.single.warningCode, 'WARN_AUDIO_PENDING_STT');
    });
  });
}
