import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;

import '../models/pdf_exceptions.dart';

@JS('window.__flutterHtmlToPdf')
external JSPromise<JSAny?> _callHelper(
  JSString html,
  JSNumber width,
  JSNumber height,
  JSArray<JSString> avoidBreakSelectors,
  JSNumber pageBreakPadding,
  JSString imageFormat,
  JSNumber jpegQuality,
  JSBoolean flattenVisualEffects,
  JSNumber largeDocumentPageThreshold,
  JSBoolean yieldBetweenPages,
  JSNumber maxPages,
  JSArray<JSString> keepWithNextSelectors,
  JSFunction? onProgress,
);

/// Converts [html] to PDF bytes in the browser.
///
/// Calls the renderer directly (not through the method channel) so that
/// [onProgress] can be passed in; it receives `(donePages, totalPages)` after
/// every page. Throws [PdfTooLargeException] when the document needs more
/// than [maxPages] pages (null or 0 = no limit).
Future<Uint8List> convertHtmlToPdfBytesOnWeb({
  required String html,
  double? pageWidth,
  double? pageHeight,
  List<String> avoidBreakSelectors = const [],
  double breakPadding = 12.0,
  String imageFormat = 'auto',
  double jpegQuality = 0.86,
  bool flattenVisualEffects = true,
  int largeDocumentPageThreshold = 8,
  bool yieldBetweenPages = true,
  int? maxPages,
  List<String> keepWithNextSelectors = const [],
  void Function(int done, int total)? onProgress,
}) async {
  final width = pageWidth ?? 595.2;
  final height = pageHeight ?? 841.8;

  await _ensureHelperLoaded();

  final progress = onProgress == null
      ? null
      : ((JSNumber done, JSNumber total) {
          onProgress(done.toDartInt, total.toDartInt);
        }).toJS;

  final result = await _callHelper(
    html.toJS,
    width.toJS,
    height.toJS,
    avoidBreakSelectors.map((s) => s.toJS).toList().toJS,
    breakPadding.toJS,
    imageFormat.toJS,
    jpegQuality.toJS,
    flattenVisualEffects.toJS,
    largeDocumentPageThreshold.toJS,
    yieldBetweenPages.toJS,
    (maxPages ?? 0).toJS,
    keepWithNextSelectors.map((s) => s.toJS).toList().toJS,
    progress,
  ).toDart;

  if (result == null) {
    throw PlatformException(
      code: 'PDF_ERROR',
      message: 'html2pdf.js returned null.',
    );
  }
  if (result.isA<JSArrayBuffer>()) {
    return (result as JSArrayBuffer).toDart.asUint8List();
  }

  final info = result as JSObject;
  final code = info['code'];
  if (code.isA<JSString>() && (code as JSString).toDart == 'PDF_TOO_LARGE') {
    throw PdfTooLargeException(
      pages: (info['pages'] as JSNumber).toDartInt,
      maxPages: (info['maxPages'] as JSNumber).toDartInt,
    );
  }
  throw PlatformException(
    code: 'PDF_ERROR',
    message: 'Unexpected result from the web PDF renderer.',
  );
}

class FlutterNativeHtmlToPdfWeb {
  static void registerWith(Registrar registrar) {
    final channel = MethodChannel(
      'flutter_native_html_to_pdf',
      const StandardMethodCodec(),
      registrar,
    );
    final instance = FlutterNativeHtmlToPdfWeb();
    channel.setMethodCallHandler(instance.handleMethodCall);
  }

  Future<dynamic> handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'convertHtmlToPdfBytes':
        final args = call.arguments as Map;
        try {
          return await convertHtmlToPdfBytesOnWeb(
            html: args['html'] as String,
            pageWidth: args['pageWidth'] as double?,
            pageHeight: args['pageHeight'] as double?,
            avoidBreakSelectors:
                (args['avoidBreakSelectors'] as List?)?.cast<String>() ?? [],
            breakPadding: (args['pageBreakPadding'] as num?)?.toDouble() ?? 12.0,
            imageFormat: (args['webImageFormat'] as String?) ?? 'auto',
            jpegQuality: (args['webJpegQuality'] as num?)?.toDouble() ?? 0.86,
            flattenVisualEffects:
                args['webFlattenVisualEffects'] as bool? ?? true,
            largeDocumentPageThreshold:
                (args['webLargeDocumentPageThreshold'] as num?)?.toInt() ?? 8,
            yieldBetweenPages: args['webYieldBetweenPages'] as bool? ?? true,
            maxPages: (args['webMaxPages'] as num?)?.toInt(),
            keepWithNextSelectors:
                (args['keepWithNextSelectors'] as List?)?.cast<String>() ?? [],
          );
        } on PdfTooLargeException catch (e) {
          throw PlatformException(
            code: 'PDF_TOO_LARGE',
            message: e.toString(),
            details: {'pages': e.pages, 'maxPages': e.maxPages},
          );
        }
      case 'convertHtmlToPdf':
        throw PlatformException(
          code: 'UNSUPPORTED',
          message:
              'convertHtmlToPdf is not supported on web. Use convertHtmlToPdfBytes instead.',
        );
      default:
        throw PlatformException(
          code: 'UNIMPLEMENTED',
          message: '${call.method} is not implemented on web.',
        );
    }
  }
}

bool _html2PdfLoaded = false;
bool _helperLoaded = false;

Future<void> _ensureHelperLoaded() async {
  if (_helperLoaded) return;
  await _ensureHtml2PdfLoaded();

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.textContent = r'''window.__flutterHtmlToPdf = async function(
  htmlString,
  pageWidth,
  pageHeight,
  avoidBreakSelectors,
  pageBreakPadding,
  imageFormat,
  jpegQuality,
  flattenVisualEffects,
  largeDocumentPageThreshold,
  yieldBetweenPages,
  maxPages,
  keepWithNextSelectors,
  onProgress
) {
  var cssWidth = pageWidth * 96.0 / 72.0;
  var cssPageHeight = pageHeight * 96.0 / 72.0;
  var padding = pageBreakPadding || 0;

  // The report renders in its own sandboxed iframe: html2canvas then clones
  // only the report (not the host app), report CSS cannot leak into the app,
  // and scripts or inline handlers in the HTML never run.
  if (!/^\s*<!doctype/i.test(htmlString)) {
    htmlString = '<!doctype html>' + htmlString;
  }
  var iframe = document.createElement('iframe');
  iframe.setAttribute('sandbox', 'allow-same-origin');
  iframe.setAttribute('scrolling', 'no');
  iframe.setAttribute('aria-hidden', 'true');
  iframe.tabIndex = -1;
  iframe.style.cssText = 'position:absolute;left:-100000px;top:0;border:0;' +
    'width:' + cssWidth + 'px;height:' + Math.ceil(cssPageHeight) + 'px;';

  var iframeDoc = null;
  var flattenStyle = null;
  var hostFontFaces = [];

  function cleanup() {
    if (iframe.parentNode) {
      iframe.parentNode.removeChild(iframe);
    }
    for (var i = 0; i < hostFontFaces.length; i++) {
      try { document.fonts.delete(hostFontFaces[i]); } catch (e) {}
    }
    hostFontFaces = [];
  }

  function hasTimeBudget(since, ms) {
    return performance.now() - since < ms;
  }

  // rAF is paused in background tabs, so never wait on it while hidden.
  function nextFrame() {
    return new Promise(function(resolve) {
      if (document.hidden) {
        resolve();
        return;
      }
      var done = false;
      function finish() {
        if (!done) {
          done = true;
          resolve();
        }
      }
      requestAnimationFrame(function() {
        requestAnimationFrame(finish);
      });
      setTimeout(finish, 100);
    });
  }

  function yieldToBrowser() {
    return new Promise(function(resolve) {
      if (!yieldBetweenPages || document.hidden) {
        resolve();
        return;
      }
      if (window.requestIdleCallback) {
        window.requestIdleCallback(function() { resolve(); }, { timeout: 16 });
        return;
      }
      setTimeout(resolve, 16);
    });
  }

  function reportProgress(done, total) {
    if (!onProgress) {
      return;
    }
    try {
      onProgress(done, total);
    } catch (e) {}
  }

  function loadIframe() {
    return new Promise(function(resolve) {
      var finished = false;
      function finish() {
        if (!finished) {
          finished = true;
          resolve();
        }
      }
      iframe.onload = finish;
      setTimeout(finish, 30000);
      iframe.srcdoc = htmlString;
      document.body.appendChild(iframe);
    });
  }

  function waitForFonts() {
    var fonts = iframeDoc.fonts;
    if (!fonts || !fonts.ready) {
      return Promise.resolve();
    }
    return Promise.race([
      fonts.ready.catch(function() {}),
      new Promise(function(resolve) { setTimeout(resolve, 15000); })
    ]);
  }

  function collectFontFaceRules(rules, out) {
    for (var i = 0; i < rules.length; i++) {
      var rule = rules[i];
      // 5 = CSSRule.FONT_FACE_RULE
      if (rule.type !== 5) {
        continue;
      }
      var style = rule.style;
      out.push({
        family: style.getPropertyValue('font-family').replace(/^["']|["']$/g, ''),
        src: style.getPropertyValue('src'),
        style: style.getPropertyValue('font-style'),
        weight: style.getPropertyValue('font-weight'),
        stretch: style.getPropertyValue('font-stretch'),
        unicodeRange: style.getPropertyValue('unicode-range')
      });
    }
  }

  // A cross-origin stylesheet (Google Fonts) hides its rules from the page,
  // so its CSS is fetched and parsed instead.
  async function collectRemoteFontFaceRules(href, out) {
    try {
      var response = await Promise.race([
        fetch(href, { mode: 'cors' }),
        new Promise(function(resolve, reject) {
          setTimeout(function() { reject(new Error('timeout')); }, 10000);
        })
      ]);
      var sheet = new CSSStyleSheet();
      sheet.replaceSync(await response.text());
      collectFontFaceRules(sheet.cssRules, out);
    } catch (e) {}
  }

  // html2canvas paints on a canvas of the host page, which cannot see fonts
  // declared only inside the report iframe: the text would fall back to the
  // generic font. Registers the report's fonts on the host page for the
  // render; cleanup() removes them.
  async function mirrorFontsToHost() {
    if (typeof FontFace === 'undefined' || !document.fonts) {
      return;
    }
    var descriptors = [];
    var sheets = iframeDoc.styleSheets;
    for (var i = 0; i < sheets.length; i++) {
      var rules = null;
      try { rules = sheets[i].cssRules; } catch (e) { rules = null; }
      if (rules) {
        collectFontFaceRules(rules, descriptors);
      } else if (sheets[i].href) {
        await collectRemoteFontFaceRules(sheets[i].href, descriptors);
      }
    }

    var loads = [];
    for (var j = 0; j < descriptors.length; j++) {
      var d = descriptors[j];
      if (!d.family || !d.src) {
        continue;
      }
      try {
        var face = new FontFace(d.family, d.src, {
          style: d.style || 'normal',
          weight: d.weight || 'normal',
          stretch: d.stretch || 'normal',
          unicodeRange: d.unicodeRange || 'U+0-10FFFF'
        });
        document.fonts.add(face);
        hostFontFaces.push(face);
        loads.push(face.load().catch(function() {}));
      } catch (e) {}
    }
    await Promise.race([
      Promise.all(loads),
      new Promise(function(resolve) { setTimeout(resolve, 15000); })
    ]);
  }

  function waitForImages() {
    var images = Array.prototype.slice.call(iframeDoc.querySelectorAll('img'));
    return Promise.all(images.map(function(img) {
      if (img.complete) {
        return Promise.resolve();
      }
      return new Promise(function(resolve) {
        img.addEventListener('load', resolve, { once: true });
        img.addEventListener('error', resolve, { once: true });
      });
    }));
  }

  function rasterizeSvgImages() {
    var svgImgs = iframeDoc.querySelectorAll('img[src^="data:image/svg"]');
    var promises = [];
    svgImgs.forEach(function(imgEl) {
      promises.push(new Promise(function(resolve) {
        var w = imgEl.clientWidth || imgEl.offsetWidth;
        var h = imgEl.clientHeight || imgEl.offsetHeight;
        if (!w || !h) {
          resolve();
          return;
        }
        var tmp = new Image();
        tmp.onload = function() {
          var c = document.createElement('canvas');
          var s = 2;
          c.width = w * s;
          c.height = h * s;
          var ctx = c.getContext('2d');
          ctx.scale(s, s);
          ctx.drawImage(tmp, 0, 0, w, h);
          imgEl.src = c.toDataURL('image/png');
          resolve();
        };
        tmp.onerror = function() { resolve(); };
        tmp.src = imgEl.src;
      }));
    });
    return Promise.all(promises);
  }

  function resolveBackgroundColor() {
    var view = iframeDoc.defaultView;
    var colors = [
      view.getComputedStyle(iframeDoc.body).backgroundColor,
      view.getComputedStyle(iframeDoc.documentElement).backgroundColor
    ];
    for (var i = 0; i < colors.length; i++) {
      var color = colors[i];
      if (color && color !== 'rgba(0, 0, 0, 0)' && color !== 'transparent') {
        return color;
      }
    }
    return '#ffffff';
  }

  function computeRenderScale(totalHeight) {
    var estimatedPages = Math.max(1, Math.ceil(totalHeight / cssPageHeight));
    if (estimatedPages > 24) {
      return 1;
    }
    if (estimatedPages > 12) {
      return 1.15;
    }
    if (estimatedPages > 6) {
      return 1.35;
    }
    return 1.75;
  }

  function applyLargeDocumentOptimizations() {
    flattenStyle = iframeDoc.createElement('style');
    flattenStyle.textContent = [
      '* { box-shadow: none !important; text-shadow: none !important; filter: none !important; backdrop-filter: none !important; }',
      '*::before, *::after { box-shadow: none !important; text-shadow: none !important; filter: none !important; backdrop-filter: none !important; }'
    ].join(' ');
    iframeDoc.head.appendChild(flattenStyle);
  }

  function resolveImageSettings(isLargeDocument) {
    var normalized = (imageFormat || 'auto').toLowerCase();
    if (normalized === 'jpeg') {
      return { format: 'JPEG', mimeType: 'image/jpeg', quality: jpegQuality || 0.86 };
    }
    if (normalized === 'png') {
      return { format: 'PNG', mimeType: 'image/png', quality: 1 };
    }
    if (isLargeDocument) {
      return { format: 'JPEG', mimeType: 'image/jpeg', quality: jpegQuality || 0.86 };
    }
    return { format: 'PNG', mimeType: 'image/png', quality: 1 };
  }

  // Elements that must not straddle a page boundary, as [top, bottom] in
  // document pixels. Only reads layout: nothing is moved or written.
  function collectBreakIntervals(pageCap) {
    var out = [];
    var maxHeight = pageCap * 0.85;
    var base = iframeDoc.body.getBoundingClientRect().top;

    function add(top, bottom) {
      var height = bottom - top;
      if (height > 0 && height < maxHeight) {
        out.push([top - base, bottom - base]);
      }
    }

    function addAll(selector) {
      var els = iframeDoc.querySelectorAll(selector);
      for (var i = 0; i < els.length; i++) {
        var r = els[i].getBoundingClientRect();
        add(r.top, r.bottom);
      }
    }

    if (avoidBreakSelectors && avoidBreakSelectors.length > 0) {
      addAll(avoidBreakSelectors.join(', '));
      if (avoidBreakSelectors.indexOf('tr') >= 0) {
        // A rowspan cell keeps all the rows it spans together.
        addAll('td[rowspan], th[rowspan]');
      }
    }

    if (keepWithNextSelectors && keepWithNextSelectors.length > 0) {
      var heads = iframeDoc.querySelectorAll(keepWithNextSelectors.join(', '));
      for (var i = 0; i < heads.length; i++) {
        var r = heads[i].getBoundingClientRect();
        var bottom = r.bottom;
        var next = heads[i].nextElementSibling;
        if (next) {
          var nr = next.getBoundingClientRect();
          bottom = Math.max(bottom, Math.min(nr.bottom, nr.top + 80));
        }
        add(r.top, bottom);
      }
    }

    out.sort(function(a, b) { return a[0] - b[0]; });
    return out;
  }

  // Splits the document into page slices, cutting above any element that
  // would straddle the nominal page end. Slices tile [0, totalHeight].
  function planPages(totalHeight) {
    var intervals = collectBreakIntervals(Math.floor(cssPageHeight));
    var pages = [];
    var total = Math.ceil(totalHeight);
    var start = 0;
    var pad = 0;
    var ptr = 0;

    while (start < total) {
      var end = start + Math.floor(cssPageHeight - pad);
      if (end < total && total - end <= 2) {
        end = total; // never leave a sliver page behind
      }
      var cut = Math.min(end, total);
      var forced = false;

      if (end < total) {
        while (ptr < intervals.length && intervals[ptr][0] <= start) {
          ptr++;
        }
        for (var j = ptr; j < intervals.length && intervals[j][0] < end; j++) {
          if (intervals[j][1] > end) {
            var candidate = Math.floor(intervals[j][0]);
            if (candidate > start) {
              cut = candidate;
              forced = true;
            }
            break;
          }
        }
      }

      pages.push({ top: start, bottom: cut, pad: pad });
      start = cut;
      pad = forced ? padding : 0;
    }
    return pages;
  }

  // Runs inside html2canvas's clone: hides what is far outside the band so
  // html2canvas skips those subtrees. Visibility keeps the layout intact.
  function hideOutsideBand(clonedDoc, bandTop, bandBottom) {
    var body = clonedDoc.body;
    if (!body) {
      return;
    }
    var margin = 40;
    var base = body.getBoundingClientRect().top;
    var hide = [];
    var stack = [];

    function pushChildren(el) {
      for (var c = el.lastElementChild; c; c = c.previousElementSibling) {
        stack.push(c);
      }
    }

    pushChildren(body);
    while (stack.length > 0) {
      var el = stack.pop();
      var r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) {
        pushChildren(el);
        continue;
      }
      var top = r.top - base;
      var bottom = top + Math.max(r.height, el.scrollHeight || 0);
      if (bottom <= bandTop - margin || top >= bandBottom + margin) {
        hide.push(el);
      } else if (top < bandTop || bottom > bandBottom) {
        pushChildren(el);
      }
    }
    for (var i = 0; i < hide.length; i++) {
      hide[i].style.visibility = 'hidden';
    }
  }

  function renderBand(bandTop, bandBottom, renderScale, backgroundColor, isWholeDocument) {
    return html2canvas(iframeDoc.body, {
      scale: renderScale,
      useCORS: true,
      backgroundColor: backgroundColor,
      x: 0,
      y: bandTop,
      width: cssWidth,
      height: bandBottom - bandTop,
      scrollX: 0,
      scrollY: 0,
      windowWidth: Math.ceil(cssWidth),
      windowHeight: Math.ceil(cssPageHeight),
      imageTimeout: 0,
      logging: false,
      removeContainer: true,
      onclone: function(clonedDoc) {
        if (!isWholeDocument) {
          hideOutsideBand(clonedDoc, bandTop, bandBottom);
        }
      }
    });
  }

  try {
    await loadIframe();
    iframeDoc = iframe.contentDocument;
    if (!iframeDoc || !iframeDoc.body) {
      throw new Error('Could not render the report document.');
    }

    var fixStyle = iframeDoc.createElement('style');
    fixStyle.textContent = [
      '* { letter-spacing: normal !important; }',
      '* { animation: none !important; transition: none !important; }',
      'html, body { margin: 0 !important; padding: 0 !important; }'
    ].join(' ');
    iframeDoc.head.appendChild(fixStyle);

    await waitForFonts();
    await mirrorFontsToHost();
    await waitForImages();
    await rasterizeSvgImages();
    await nextFrame();

    // Body measures only: documentElement.scrollHeight is never below the
    // iframe viewport, which would add a blank page to short reports.
    var totalHeight = Math.max(
      iframeDoc.body.scrollHeight,
      iframeDoc.body.offsetHeight,
      Math.ceil(iframeDoc.body.getBoundingClientRect().height)
    );
    var backgroundColor = resolveBackgroundColor();
    var renderScale = computeRenderScale(totalHeight);
    var estimatedPages = Math.max(1, Math.ceil(totalHeight / cssPageHeight));
    var isLargeDocument = estimatedPages >= (largeDocumentPageThreshold || 8);
    var imageSettings = resolveImageSettings(isLargeDocument);

    if (isLargeDocument && flattenVisualEffects) {
      applyLargeDocumentOptimizations();
    }

    var pages = planPages(totalHeight);
    if (maxPages > 0 && pages.length > maxPages) {
      cleanup();
      return { code: 'PDF_TOO_LARGE', pages: pages.length, maxPages: maxPages };
    }

    // Bands keep each canvas within browser limits (Safari: ~16M px).
    var bandCanvasWidth = Math.floor(cssWidth * renderScale);
    var maxBandDevicePx = Math.min(16000, Math.floor(16000000 / bandCanvasWidth));
    var maxBandHeight = Math.max(
      Math.ceil(cssPageHeight),
      Math.floor(maxBandDevicePx / renderScale)
    );

    var pdf = new jspdf.jsPDF({
      unit: 'pt',
      format: [pageWidth, pageHeight],
      orientation: pageWidth > pageHeight ? 'landscape' : 'portrait'
    });

    var pageCanvas = document.createElement('canvas');
    var pageCtx = null;
    var done = 0;
    var lastYield = performance.now();
    reportProgress(0, pages.length);

    var index = 0;
    while (index < pages.length) {
      var bandTop = pages[index].top;
      var last = index;
      while (
        last + 1 < pages.length &&
        pages[last + 1].bottom - bandTop <= maxBandHeight
      ) {
        last++;
      }
      var bandBottom = pages[last].bottom;
      var bandCanvas = await renderBand(
        bandTop,
        bandBottom,
        renderScale,
        backgroundColor,
        pages.length === 1
      );

      if (!pageCtx) {
        pageCanvas.width = bandCanvas.width;
        pageCanvas.height = Math.round(bandCanvas.width * pageHeight / pageWidth);
        pageCtx = pageCanvas.getContext('2d');
      }

      for (var p = index; p <= last; p++) {
        var slice = pages[p];
        var srcY = Math.round((slice.top - bandTop) * renderScale);
        var destY = Math.round(slice.pad * renderScale);
        var sliceHeight = Math.min(
          Math.round((slice.bottom - slice.top) * renderScale),
          bandCanvas.height - srcY,
          pageCanvas.height - destY
        );

        pageCtx.fillStyle = backgroundColor;
        pageCtx.fillRect(0, 0, pageCanvas.width, pageCanvas.height);
        if (sliceHeight > 0) {
          pageCtx.drawImage(
            bandCanvas,
            0, srcY, bandCanvas.width, sliceHeight,
            0, destY, bandCanvas.width, sliceHeight
          );
        }

        if (p > 0) {
          pdf.addPage();
        }
        pdf.addImage(
          pageCanvas.toDataURL(imageSettings.mimeType, imageSettings.quality),
          imageSettings.format,
          0,
          0,
          pageWidth,
          pageCanvas.height * pageWidth / pageCanvas.width,
          undefined,
          'FAST'
        );

        done++;
        reportProgress(done, pages.length);
        if (!hasTimeBudget(lastYield, 60)) {
          await yieldToBrowser();
          lastYield = performance.now();
        }
      }

      bandCanvas.width = 1;
      bandCanvas.height = 1;
      index = last + 1;
      await nextFrame();
      lastYield = performance.now();
    }

    pageCanvas.width = 1;
    pageCanvas.height = 1;
    cleanup();
    return pdf.output('arraybuffer');
  } catch (error) {
    cleanup();
    throw error;
  }
};''';
  web.document.head!.append(script);
  _helperLoaded = true;
}

Future<void> _loadScript(String url) async {
  final completer = Completer<void>();
  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.src = url;
  script.type = 'text/javascript';

  script.onload = ((web.Event _) {
    completer.complete();
  }).toJS;

  script.onerror = ((web.Event _) {
    completer.completeError(
      PlatformException(
        code: 'SCRIPT_LOAD_ERROR',
        message: 'Failed to load $url',
      ),
    );
  }).toJS;

  web.document.head!.append(script);
  return completer.future;
}

Future<void> _ensureHtml2PdfLoaded() async {
  if (_html2PdfLoaded) return;

  final needsHtml2Canvas = globalContext['html2canvas'] == null;
  final needsJsPdf = globalContext['jspdf'] == null;

  final futures = <Future>[];
  if (needsHtml2Canvas) {
    futures.add(
      _loadScript(
        'https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js',
      ),
    );
  }
  if (needsJsPdf) {
    futures.add(
      _loadScript(
        'https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js',
      ),
    );
  }

  await Future.wait(futures);
  _html2PdfLoaded = true;
}
