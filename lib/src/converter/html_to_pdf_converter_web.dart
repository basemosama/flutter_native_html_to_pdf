import 'package:flutter/services.dart';

import '../models/pdf_exceptions.dart';
import '../models/pdf_options.dart';
import '../utils/html_pdf_helper.dart';
import '../web/flutter_native_html_to_pdf_web.dart';

class HtmlToPdfConverter {
  /// Not supported on web. Use [convertHtmlToPdfBytes] instead.
  ///
  /// Throws [UnsupportedError] because web has no filesystem.
  Future<Never> convertHtmlToPdf({
    required String html,
    required String targetDirectory,
    required String targetName,
    PdfOptions? options,
  }) {
    throw UnsupportedError(
      'convertHtmlToPdf is not supported on web. '
      'Use convertHtmlToPdfBytes instead.',
    );
  }

  /// Converts [html] to PDF bytes in the browser.
  ///
  /// [onProgress] receives `(donePages, totalPages)` after every page.
  /// Throws a [PdfTooLargeException] when `PdfWebOptions.maxPages` is set and
  /// the document needs more pages.
  Future<Uint8List> convertHtmlToPdfBytes({
    required String html,
    PdfOptions? options,
    void Function(int done, int total)? onProgress,
  }) async {
    final pageSize = options?.pageSize;
    final wrapOptions = options?.wrapOptions;
    final preparedHtml = wrapOptions != null
        ? HtmlPdfHelper.wrapHtml(
            html,
            options: wrapOptions,
            pageSize: options!.pageSize,
          )
        : html;
    final webOptions = options?.webOptions ?? const PdfWebOptions();
    return convertHtmlToPdfBytesOnWeb(
      html: preparedHtml,
      pageWidth: pageSize?.width,
      pageHeight: pageSize?.height,
      avoidBreakSelectors: wrapOptions?.avoidBreakInsideSelectors ?? const [],
      breakPadding: wrapOptions?.pageBreakPadding ?? 12.0,
      imageFormat: webOptions.imageFormat.name,
      jpegQuality: webOptions.jpegQuality,
      flattenVisualEffects: webOptions.flattenVisualEffectsForLargeDocuments,
      largeDocumentPageThreshold: webOptions.largeDocumentPageThreshold,
      yieldBetweenPages: webOptions.yieldBetweenPages,
      maxPages: webOptions.maxPages,
      keepWithNextSelectors: wrapOptions?.keepWithNextSelectors ?? const [],
      onProgress: onProgress,
    );
  }
}

@Deprecated('Use HtmlToPdfConverter instead')
class FlutterNativeHtmlToPdf {
  final _converter = HtmlToPdfConverter();

  Future<Never> convertHtmlToPdf({
    required String html,
    required String targetDirectory,
    required String targetName,
    PdfOptions? options,
  }) {
    throw UnsupportedError(
      'convertHtmlToPdf is not supported on web. '
      'Use convertHtmlToPdfBytes instead.',
    );
  }

  Future<Uint8List?> convertHtmlToPdfBytes({
    required String html,
    PdfOptions? options,
  }) async {
    return _converter.convertHtmlToPdfBytes(
      html: html,
      options: options,
    );
  }
}
