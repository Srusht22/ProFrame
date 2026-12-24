import 'page_mark_stub.dart'
    if (dart.library.js_interop) 'page_mark_web.dart'
    as page;

/// The mark on the page the browser shows while the application loads
/// (`web/index.html`), handed over to the application's own.
abstract final class PageMark {
  /// Whether there is such a page: in a browser, and nowhere else.
  static bool get isThere => page.isThere;

  /// Completes once the application's first picture is really on the screen,
  /// and has the page fade away then. Flutter's own word for it,
  /// `flutter-first-frame`, comes as soon as the frame has been asked for,
  /// which on a slow device is a second before there is anything to see.
  static Future<void> takeOver() => page.takeOver();
}
