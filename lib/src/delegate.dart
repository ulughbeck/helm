import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'pages.dart';
import 'parser.dart';
import 'route.dart';
import 'state.dart';

/// Transforms the navigation state on every change. Guards run in order.
typedef NavigationGuard = NavigationState Function(NavigationState pages);

/// Holds the navigation state and builds the root [Navigator].
class HelmRouterDelegate extends RouterDelegate<NavigationState> with ChangeNotifier {
  HelmRouterDelegate({
    required this.routeParser,
    this.guards = const [],
    this.observers = const [],
    Listenable? refresh,
    TransitionDelegate<Object?> defaultTransitionDelegate = const DefaultTransitionDelegate<Object?>(),
  }) : transitionDelegate = defaultTransitionDelegate,
       // ignore: prefer_initializing_formals
       _refresh = refresh {
    _refresh?.addListener(_revalidate);
  }

  final HelmRouteParser routeParser;
  final List<NavigationGuard> guards;
  final List<NavigatorObserver> observers;

  /// Transition delegate used by the root [Navigator] and by nested navigators without their own.
  final TransitionDelegate<Object?> transitionDelegate;

  final Listenable? _refresh;
  final navigatorKey = GlobalKey<NavigatorState>();

  NavigationState _pages = const [];
  Uri? _currentUri;

  /// The URL of the current state.
  Uri? get currentUri => _currentUri;

  @override
  NavigationState get currentConfiguration => _pages;

  /// Query params of all pages. A later page in tree order (parent before children) wins for a repeated key.
  Map<String, String> get currentQueryParams {
    final result = <String, String>{};
    _pages.visitPages((page) => result.addAll(page.queryParams));
    return result;
  }

  /// Path params of all pages. Keys get the occurrence index, for example `id-0` and `id-1`.
  Map<String, String> get currentPathParams {
    final result = <String, String>{};
    final counts = <String, int>{};
    _pages.visitPages((page) {
      page.pathParams.forEach((key, value) {
        result['$key-${counts.update(key, (n) => n + 1, ifAbsent: () => 0)}'] = value;
      });
    });
    return result;
  }

  @override
  Future<void> setNewRoutePath(NavigationState configuration) {
    _update(configuration, reconcileKeys: true);
    return SynchronousFuture(null);
  }

  /// Replaces the state with the result of [fn], then runs the guards.
  void change(NavigationGuard fn) {
    if (_update(fn(List.of(_pages)))) notifyListeners();
  }

  /// Sets query params on all pages. An empty value removes the key.
  void changeQueryParams({required Map<String, String> queryParams}) => change(
    (pages) => pages.mapPages((page) {
      final updated = {...page.queryParams};
      queryParams.forEach((key, value) => value.isEmpty ? updated.remove(key) : updated[key] = value);
      return mapEquals(updated, page.queryParams) ? page : page.copyWith(queryParams: updated);
    }),
  );

  /// Pushes [route] on the deepest active stack, or on the root stack when [rootNavigator] is true.
  ///
  /// Parent routes that are not in the target stack are added first, for example `/products`
  /// before `/products/{pid}`. Current query params are merged into the new pages.
  void push(
    Routable route, {
    Map<String, String> pathParams = const <String, String>{},
    Map<String, String> queryParams = const <String, String>{},
    LocalKey? key,
    bool rootNavigator = false,
  }) => change((pages) {
    final query = {...currentQueryParams, ...queryParams};
    final page = route.page(pathParams: pathParams, queryParams: query, key: key);
    return pages.updateAt(rootNavigator ? const [] : pages.deepestPath, (stack) {
      if (route.isArbitrary && stack.lastOrNull?.route == route) return [...stack, page];
      final names = {for (final p in stack) p.name};
      final parents = routeParser.parentPagesFor(route, pathParams: pathParams, queryParams: query);
      return [...stack, ...parents.where((p) => !names.contains(p.name)), page];
    });
  });

  /// Pops like the system back button. Returns false when nothing was popped.
  Future<bool> pop() => popRoute();

  /// Replaces the state with the root route.
  void popUntilRoot() => change((_) => routeParser.parseUri(Uri(path: '/')));

  /// Replaces the entire navigation state with [pages].
  void replaceAll(NavigationState pages) => change((_) => pages);

  /// Replaces the entire navigation state with a single page for [route].
  void replaceWithRoute(
    Routable route, {
    Map<String, String> pathParams = const <String, String>{},
    Map<String, String> queryParams = const <String, String>{},
    LocalKey? key,
  }) => change((_) => [route.page(pathParams: pathParams, queryParams: queryParams, key: key)]);

  bool _update(NavigationState pages, {bool reconcileKeys = false}) {
    var next = guards.fold(pages, (current, guard) => guard(current));
    if (reconcileKeys) next = _reconcileKeys(next, _pages);
    validatePageKeys(next);
    if (listEquals(next, _pages)) return false;
    _pages = List.unmodifiable(next);
    _currentUri = routeParser.restoreUri(_pages);
    routeParser.logger
      ..msg('current path: $_currentUri')
      ..stack(_pages);
    return true;
  }

  void _revalidate() => change((pages) => pages);

  /// Pops the deepest active navigator. A navigator with one page passes the pop to its parent.
  ///
  /// It uses [NavigatorState.maybePop], so [PopScope] and pageless routes such as dialogs work.
  @override
  Future<bool> popRoute() async {
    for (final navigator in _activeNavigators().reversed) {
      if (await navigator.maybePop()) return true;
    }
    return false;
  }

  /// The root navigator and the nested navigators on the active path, root first.
  List<NavigatorState> _activeNavigators() {
    final root = navigatorKey.currentState;
    if (root == null) return const [];
    final result = [root];
    final hosts = nestedHosts(this);
    final path = <int>[];
    NavigationState stack = _pages;
    while (stack.isNotEmpty && stack.last.children != null) {
      path.add(stack.length - 1);
      final host = hosts.where((h) => listEquals(h.stackPath, path)).firstOrNull;
      final navigator = host?.navigator;
      if (host == null || navigator == null || !(ModalRoute.isCurrentOf(host.context) ?? false)) break;
      result.add(navigator);
      stack = stack.last.children!;
    }
    return result;
  }

  @override
  void dispose() {
    _refresh?.removeListener(_revalidate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pages.isEmpty) return const SizedBox.shrink();
    return Navigator(
      key: navigatorKey,
      pages: buildPages(_pages, const []),
      transitionDelegate: transitionDelegate,
      observers: observers,
      onDidRemovePage: (page) => removePage(this, const [], page),
    );
  }
}

/// Preserves explicit keys from [current] for unkeyed pages in [next] that match by route and name.
NavigationState _reconcileKeys(NavigationState next, NavigationState current) {
  if (current.isEmpty || next.isEmpty) return next;

  final buckets = <(Routable, String), List<HelmPage>>{};
  for (final page in current) {
    (buckets[(page.route, page.name)] ??= <HelmPage>[]).add(page);
  }
  final offsets = <(Routable, String), int>{};
  final usedKeys = <(Routable, LocalKey)>{
    for (final page in next)
      if (page.key case final key?) (page.route, key),
  };

  var changed = false;
  final result = <HelmPage>[];
  for (final page in next) {
    final bucketKey = (page.route, page.name);
    final bucket = buckets[bucketKey];
    HelmPage? match;
    if (bucket != null) {
      final offset = offsets[bucketKey] ?? 0;
      if (offset < bucket.length) {
        match = bucket[offset];
        offsets[bucketKey] = offset + 1;
      }
    }

    var key = page.key;
    if (key == null && match?.key != null && usedKeys.add((page.route, match!.key!))) {
      key = match.key;
    }

    final nextChildren = page.children;
    final reconciledChildren = nextChildren != null && match?.children != null
        ? _reconcileKeys(nextChildren, match!.children!)
        : nextChildren;

    if (key != page.key || !identical(reconciledChildren, nextChildren)) {
      changed = true;
      result.add(
        HelmPage(
          route: page.route,
          pathParams: page.pathParams,
          queryParams: page.queryParams,
          children: reconciledChildren,
          key: key,
        ),
      );
    } else {
      result.add(page);
    }
  }
  return changed ? result : next;
}
