import 'package:flutter/widgets.dart';

import 'pages.dart';
import 'state.dart';

/// Describes a route: its URL template, how it is shown, and how it is built.
mixin Routable {
  /// URL template. It must start with `/`.
  ///
  /// Use `{name}` for one segment and `{name+}` for one or more segments.
  String get path;

  PageType get pageType => PageType.material;

  Widget builder(Map<String, String> pathParams, Map<String, String> queryParams);

  /// Creates a page of this route.
  HelmPage page({
    Map<String, String> pathParams = const {},
    Map<String, String> queryParams = const {},
    NavigationState? children,
    LocalKey? key,
  }) => HelmPage(route: this, pathParams: pathParams, queryParams: queryParams, children: children, key: key);

  /// Whether the path has a `{name+}` parameter.
  bool get isArbitrary => arbitraryParam != null;

  /// Name of the `{name+}` parameter, or null.
  String? get arbitraryParam => _arbitraryParamRegex.firstMatch(path)?.group(1);

  /// Fills the path template with [pathParams].
  ///
  /// Throws an [ArgumentError] when a param is missing or empty, because the page would have
  /// no valid URL. With [encode], values are percent-encoded so that they stay one URL segment.
  String restorePath(Map<String, String> pathParams, {bool encode = false}) =>
      path.replaceAllMapped(paramRegex, (match) {
        final name = match.group(1)!;
        final value = pathParams[name];
        if (value == null || value.isEmpty) {
          throw ArgumentError.value(pathParams, 'pathParams', 'Route "$path" needs a non-empty value for "$name"');
        }
        return encode ? encodePathSegment(value) : value;
      });
}

final paramRegex = RegExp(r'\{(\w+)\+?\}');
final _arbitraryParamRegex = RegExp(r'\{(\w+)\+\}');

/// Percent-encodes a path param value. `!` is encoded too because Helm uses it in its URL grammar.
String encodePathSegment(String value) => Uri.encodeComponent(value).replaceAll('!', '%21');

/// Builds the Flutter route of a page, for example with a custom transition.
///
/// Give the route [settings] as its `settings`. Build its content with [buildChild] when the route builds,
/// not before: a page can update without a new route, and [buildChild] always gives the current content.
///
/// Use a top-level or static function rather than an inline closure when building a [PageType.custom]
/// inside a getter, so [PageType] equality stays stable across rebuilds.
typedef HelmRouteBuilder = Route<Object?> Function(
  BuildContext context,
  RouteSettings settings,
  WidgetBuilder buildChild,
);

/// Defines how a [Routable] is shown.
final class PageType {
  /// A page with the route that [buildRoute] makes.
  ///
  /// Pass a top-level or static [buildRoute] function (or store the [PageType] in a field) so its
  /// identity stays stable across rebuilds. A page whose [Routable.pageType] changes gets a new Flutter route.
  ///
  /// ```dart
  /// const fade = PageType.custom(fadeRoute);
  ///
  /// Route<Object?> fadeRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
  ///     PageRouteBuilder(
  ///       settings: settings,
  ///       pageBuilder: (context, _, _) => buildChild(context),
  ///       transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
  ///     );
  /// ```
  const PageType.custom(this.buildRoute);

  /// Builds the route of a page of this type.
  final HelmRouteBuilder buildRoute;

  /// A full-screen page that uses `MaterialPageRoute`.
  static const material = PageType.custom(materialRoute);

  /// A full-screen page that uses `CupertinoPageRoute`.
  static const cupertino = PageType.custom(cupertinoRoute);

  /// A modal dialog that uses `DialogRoute`.
  static const dialog = PageType.custom(dialogRoute);

  /// A modal bottom sheet that uses `ModalBottomSheetRoute`.
  static const bottomSheet = PageType.custom(bottomSheetRoute);

  @override
  bool operator ==(Object other) => identical(this, other) || other is PageType && other.buildRoute == buildRoute;

  @override
  int get hashCode => buildRoute.hashCode;
}
