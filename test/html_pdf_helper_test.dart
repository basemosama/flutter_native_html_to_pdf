import 'package:flutter_native_html_to_pdf/flutter_native_html_to_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HtmlPdfHelper.wrapHtml keepWithNextSelectors', () {
    const options = HtmlWrapOptions(
      avoidBreakInsideSelectors: ['tr'],
      keepWithNextSelectors: ['.report-section-title'],
    );

    test('adds break-after: avoid when wrapping a fragment', () {
      final html = HtmlPdfHelper.wrapHtml('<p>x</p>', options: options);

      expect(html, contains('.report-section-title {'));
      expect(html, contains('break-after: avoid;'));
      expect(html, contains('page-break-after: avoid;'));
    });

    test('adds break-after: avoid to an existing document', () {
      final html = HtmlPdfHelper.wrapHtml(
        '<html><head></head><body><p>x</p></body></html>',
        options: options,
      );

      expect(html, contains('.report-section-title {'));
      expect(html, contains('break-after: avoid;'));
    });

    test('emits no break-after rule by default', () {
      final html = HtmlPdfHelper.wrapHtml('<p>x</p>');

      expect(html, isNot(contains('break-after')));
    });
  });

  group('HtmlPdfHelper.injectPageBreakScript', () {
    final injected = HtmlPdfHelper.injectPageBreakScript(
      '<html><body><table><tr><td>x</td></tr></table></body></html>',
      pageHeightPt: 841.8,
      selectors: ['.card', 'tr'],
    );

    test('only lets the script override break-inside on managed elements', () {
      expect(injected, contains('.pdf-pushed-by-script {'));
      // The old override listed every selector, which disabled the native
      // `break-inside: avoid` for table rows the script cannot move.
      expect(injected, isNot(contains('.card,\n  tr {')));
      expect(injected, isNot(contains('\ntr {')));
    });

    test('skips table rows, cells and row groups', () {
      expect(injected, contains("indexOf('table-') === 0"));
      expect(injected, contains("classList.add('pdf-pushed-by-script')"));
    });

    test('returns the HTML untouched without selectors', () {
      const html = '<html><body></body></html>';

      expect(
        HtmlPdfHelper.injectPageBreakScript(
          html,
          pageHeightPt: 841.8,
          selectors: const [],
        ),
        html,
      );
    });
  });

  group('PdfWebOptions', () {
    test('has no page limit by default', () {
      expect(const PdfWebOptions().maxPages, isNull);
    });

    test('rejects a non-positive page limit', () {
      expect(() => PdfWebOptions(maxPages: 0), throwsAssertionError);
      expect(() => PdfWebOptions(maxPages: -1), throwsAssertionError);
    });
  });

  test('PdfTooLargeException reports both page counts', () {
    const error = PdfTooLargeException(pages: 700, maxPages: 600);

    expect(error.toString(), contains('700'));
    expect(error.toString(), contains('600'));
  });
}
