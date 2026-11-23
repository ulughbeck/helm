// Internal: converts the navigation state into Flutter pages. Not exported.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'delegate.dart';
import 'route.dart';
import 'state.dart';

/// Location of a stack in the navigation tree: the indices of its host pages from the root stack.
///
/// Null marks a detached stack, for example the cached stack of an inactive tab.
typedef StackPath = List<int>;

/// Gives a page's content access to its [HelmPage] and to the location of the page's nested stack.
class HelmPageScope extends InheritedWidget {
  const HelmPageScope({required this.page, required this.childrenPath, required super.child, super.key});

  final HelmPage page;

  /// Location of [HelmPage.children]. Null when the page is detached.
  final StackPath? childrenPath;

  static HelmPageScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HelmPageScope>();

  @override
  bool updateShouldNotify(HelmPageScope oldWidget) =>
      page != oldWidget.page || !listEquals(childrenPath, oldWidget.childrenPath);
}

/// A nested navigator widget that system back can pop.
abstract interface class NestedHost {
  BuildContext get context;

  /// Location of the stack that this host shows. Null when detached.
  StackPath? get stackPath;

  NavigatorState? get navigator;
}

final _hosts = Expando<Set<NestedHost>>();

/// Nested navigators that are mounted under [delegate].
Set<NestedHost> nestedHosts(HelmRouterDelegate delegate) => _hosts[delegate] ??= <NestedHost>{};

/// Ensures explicit [HelmPage.key] values are unique per route within each stack.
void validatePageKeys(NavigationState stack) {
  final seen = <(Routable, LocalKey)>{};
  for (final page in stack) {
    if (page.key case final key? when !seen.add((page.route, key))) {
      throw ArgumentError(
        'Duplicate page key $key for route "${page.route.path}" in the same stack. '
        'Explicit keys must be unique per route within a stack.',
      );
    }
    if (page.children case final children?) validatePageKeys(children);
  }
}

/// Keys for the pages of one stack: [HelmPage.route] with [HelmPage.key], or route, name, and
/// occurrence of that name among unkeyed pages in the stack.
///
/// Default keys depend only on the state, so a page keeps its route and widget state when the state is
/// parsed again from a URL.
List<LocalKey> pageKeys(NavigationState stack) {
  final counts = <(Routable, String), int>{};
  final seen = <(Routable, LocalKey)>{};
  final keys = <LocalKey>[];
  for (final page in stack) {
    if (page.key case final key?) {
      if (!seen.add((page.route, key))) {
        throw ArgumentError(
          'Duplicate page key $key for route "${page.route.path}" in the same stack. '
          'Explicit keys must be unique per route within a stack.',
        );
      }
      keys.add(ValueKey((page.route, key)));
    } else {
      keys.add(
        ValueKey((page.route, page.name, counts.update((page.route, page.name), (n) => n + 1, ifAbsent: () => 0))),
      );
    }
  }
  return keys;
}

typedef _CachedPage = ({LocalKey key, StackPath? path, PageType pageType, Page<Object?> page});
final _pageCache = Expando<_CachedPage>();

/// Converts [stack] into Flutter pages. [path] is the location of [stack].
///
/// A page that did not change is reused, so its content does not rebuild.
List<Page<Object?>> buildPages(NavigationState stack, StackPath? path) {
  final keys = pageKeys(stack);
  return [
    for (var i = 0; i < stack.length; i++) _flutterPage(stack[i], keys[i], path == null ? null : [...path, i]),
  ];
}

Page<Object?> _flutterPage(HelmPage page, LocalKey key, StackPath? childrenPath) {
  final pageType = page.route.pageType;
  assert(
    page.route.pageType == pageType,
    'Routable.pageType for "${page.route.path}" must return an equal PageType on every access. '
    'Pass a top-level or static function to PageType.custom, or store the PageType in a field.',
  );
  final cached = _pageCache[page];
  if (cached != null && cached.key == key && cached.pageType == pageType && listEquals(cached.path, childrenPath)) {
    return cached.page;
  }

  final child = HelmPageScope(
    page: page,
    childrenPath: childrenPath,
    child: page.route.builder(page.pathParams, page.queryParams),
  );
  final result = _HelmPage(pageType: pageType, key: key, name: page.name, arguments: page, child: child);
  _pageCache[page] = (key: key, path: childrenPath, pageType: pageType, page: result);
  return result;
}

/// Removes [page] from the stack at [path] after its route was popped.
void removePage(HelmRouterDelegate delegate, StackPath? path, Page<Object?> page) {
  if (path == null) return;
  delegate.change(
    (pages) => pages.updateAt(path, (stack) {
      final index = pageKeys(stack).indexOf(page.key!);
      return index < 0 ? stack : ([...stack]..removeAt(index));
    }),
  );
}

/// The Flutter page of a [HelmPage]. Its route comes from [pageType].
class _HelmPage extends Page<Object?> {
  const _HelmPage({required this.pageType, required this.child, super.key, super.name, super.arguments});

  final PageType pageType;
  final Widget child;

  @override
  bool canUpdate(Page<dynamic> other) => super.canUpdate(other) && other is _HelmPage && other.pageType == pageType;

  @override
  Route<Object?> createRoute(BuildContext context) {
    Route<Object?>? route;
    // Reads the current settings, so an updated page shows its new child.
    Widget buildChild(BuildContext _) => switch (route?.settings) {
      final _HelmPage page => page.child,
      _ => throw StateError(
        route == null
            ? 'Call buildChild when the route builds, not in the HelmRouteBuilder.'
            : 'The route of a HelmRouteBuilder must use the given settings.',
      ),
    };
    final result = route = pageType.buildRoute(context, this, buildChild);
    if (!identical(result.settings, this)) {
      throw StateError('The route of a HelmRouteBuilder must use the given settings.');
    }
    return result;
  }
}

Route<Object?> materialRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    MaterialPageRoute<Object?>(settings: settings, builder: buildChild);

Route<Object?> cupertinoRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    CupertinoPageRoute<Object?>(settings: settings, builder: buildChild);

Route<Object?> dialogRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    DialogRoute<Object?>(context: context, settings: settings, builder: buildChild);

Route<Object?> bottomSheetRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    ModalBottomSheetRoute<Object?>(settings: settings, isScrollControlled: true, builder: buildChild);
