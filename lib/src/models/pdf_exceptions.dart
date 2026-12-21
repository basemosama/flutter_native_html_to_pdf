/// Thrown when a document needs more pages than `PdfWebOptions.maxPages`
/// allows. Nothing was rendered when this is thrown.
class PdfTooLargeException implements Exception {
  /// Pages the document needs.
  final int pages;

  /// The configured limit.
  final int maxPages;

  const PdfTooLargeException({required this.pages, required this.maxPages});

  @override
  String toString() =>
      'PdfTooLargeException: $pages pages exceeds the limit of $maxPages';
}
