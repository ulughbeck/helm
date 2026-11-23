# Changelog

## 0.0.3

- **Breaking**: `PageType` is now a `final class` instead of an `enum` (so exhaustive switches, `.values`, `.name`, `.index`, `const` sets/maps, and subclassing no longer work, and built-in types use `MaterialPageRoute`, `CupertinoPageRoute`, `DialogRoute`, and `ModalBottomSheetRoute` with Helm's `Page` as `Route.settings`). Removed per-route `Routable.transitionDelegate` in favor of `PageType.custom` (navigator-level `defaultTransitionDelegate`, `NestedNavigator.transitionDelegate`, and `NestedTabsNavigator.transitionDelegate` remain). Custom `Routable.page` overrides must accept optional `LocalKey? key`. Route validation now throws `ArgumentError` in release builds too. Migrated from `package:flutter/material.dart` and `package:flutter/cupertino.dart` to `package:material_ui` and `package:cupertino_ui` (requires Dart 3.13 and Flutter 3.47).
- **Added**: `PageType.custom(HelmRouteBuilder)` for custom routes, transitions, and dialog/sheet options; optional unique-per-route `key` on `HelmPage`, `route.page()`, `HelmRouter.push()`, and `HelmRouter.replaceWithRoute()` (preserved across `setNewRoutePath`); instance navigation methods (`push`, `pop`, `popUntilRoot`, `changeQueryParams`, `replaceAll`, `replaceWithRoute`) on `HelmRouterDelegate` for navigating without a `BuildContext`; idempotent `HelmRouter.dispose()`; and `NavigationState.visitPages` for pre-order traversal.
- **Fixed**: pre-order query param collection in `currentQueryParams` and `restoreUri` so child query params win over parent ones; `NestedTabsNavigator(cacheTabState: false)` pruning inactive tabs on programmatic and deep-link switches; URL prefix elision verifying registered trie ancestry and `parseUri` skipping already-present parent pages; and route validation rejecting colliding trie nodes (such as `/a/{x}` with `/a/{x+}` or `/a` with `/a/`).

## 0.0.2

- **Breaking**: `NavigationState` is an immutable `List<HelmPage>` with value equality. `route.page()` returns `HelmPage` and has no `key`. `$RouteMeta`, `page.meta`, `$DialogPage`, and `$BottomSheetPage` are removed. `HelmRouter.pop` returns `Future<bool>` and acts like system back. `NestedTabsNavigator.observers` is now `observersBuilder`. A missing or empty path param throws instead of writing `-`. Nested navigators outside a Helm page throw. Route paths cannot contain `!` or `~`. Helm no longer sets the web URL strategy: call `usePathUrlStrategy()` yourself. `HelmRouteParser`, `HelmRouteInformationParser`, and `FadeTransitionDelegate` are no longer exported. The delegate methods `prepareNestedNavigator`, `setInitialNestedRoute`, and `replaceNestedStack` are removed: use `HelmRouter.change` with `updateAt` or `mapPages`. `currentUri` is read-only. `Routable.build` is removed and `restorePathForRoute` is now `restorePath`. A no-animation delegate is in the example app.
- **Changed**: param values are percent-encoded in URLs, and a `{name+}` sequence ends with a `~` segment. `push` adds only missing parents, with params by position. Log settings belong to each router. The unique param name rule is removed.
- **Added**: several params in one segment (`/map/@{lat},{lng},{zoom}z`). `mapPages`, `updateAt`, `updateDeepest`, `deepestPath`, and `HelmRouter.delegate`. Visited tabs keep their state. Normalized URLs (initial link, guard redirect, nested fill) replace the history entry. State restoration with `restorationScopeId`.
- **Fixed**: the initial route under a `<base href>` sub-path, a parser hang on malformed URLs, system back emptying a nested stack or sticking at a tab root, `PopScope` being ignored, stale dialog and bottom sheet content, and `refresh` guards running one frame late.
- **Dependencies**: removed `flutter_web_plugins` and `web`.
- **Tests**: 66 unit tests, plus a browser test for history, back and forward, and `<base href>`.

## 0.0.1

- Initial release.
