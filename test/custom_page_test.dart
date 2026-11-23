import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helm/helm.dart';
import 'package:helm/src/pages.dart';
import 'package:material_ui/material_ui.dart';

Route<Object?> _fadeRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    PageRouteBuilder<Object?>(
      settings: settings,
      pageBuilder: (context, _, _) => buildChild(context),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    );

Route<Object?> _noSettingsRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) =>
    PageRouteBuilder<Object?>(pageBuilder: (context, _, _) => buildChild(context));

Route<Object?> _eagerRoute(BuildContext context, RouteSettings settings, WidgetBuilder buildChild) {
  final child = buildChild(context);
  return PageRouteBuilder<Object?>(settings: settings, pageBuilder: (_, _, _) => child);
}

enum _R with Routable {
  home('/'),
  fade('/fade', PageType.custom(_fadeRoute)),
  host('/host', PageType.custom(_fadeRoute)),
  a('/a'),
  b('/b'),
  dialog('/dialog', PageType.dialog),
  sheet('/sheet', PageType.bottomSheet),
  noSettings('/no-settings', PageType.custom(_noSettingsRoute)),
  eager('/eager', PageType.custom(_eagerRoute));

  const _R(this.path, [this.pageType = PageType.material]);

  @override
  final String path;
  @override
  final PageType pageType;

  @override
  Widget builder(Map<String, String> pathParams, Map<String, String> queryParams) => switch (this) {
    home => const Scaffold(body: Text('Home')),
    fade => Scaffold(body: Text('Fade ${queryParams['n'] ?? ''}')),
    host => NestedNavigator(
      initialRoute: _R.a,
      builder: (context, child) => Scaffold(
        body: Column(
          children: [
            const Text('Host'),
            Expanded(child: child),
          ],
        ),
      ),
    ),
    a => const Text('Page A'),
    b => const Text('Page B'),
    dialog => AlertDialog(content: Text('Dialog ${queryParams['n'] ?? ''}')),
    sheet => Text('Sheet ${queryParams['n'] ?? ''}'),
    noSettings => const Text('No settings'),
    eager => const Text('Eager'),
  };
}

Future<HelmRouter> _pump(WidgetTester tester) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async => null);
  final router = HelmRouter(routes: _R.values, enableLogs: false);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

BuildContext _home(WidgetTester tester) => tester.element(find.text('Home'));

void main() {
  testWidgets('a custom page type gives the page its own route', (tester) async {
    await _pump(tester);

    HelmRouter.push(_home(tester), _R.fade);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final content = find.text('Fade ');
    expect(ModalRoute.of(tester.element(content)), isA<PageRouteBuilder<Object?>>());
    final fade = tester.widget<FadeTransition>(find.ancestor(of: content, matching: find.byType(FadeTransition)).first);
    expect(fade.opacity.value, inExclusiveRange(0, 1));
  });

  testWidgets('a custom page updates its content in the same route', (tester) async {
    final router = await _pump(tester);
    HelmRouter.push(_home(tester), _R.fade, queryParams: {'n': '1'});
    await tester.pumpAndSettle();
    final route = ModalRoute.of(tester.element(find.text('Fade 1')));

    router.delegate.change(
      (pages) => [
        pages.first,
        _R.fade.page(queryParams: {'n': '2'}),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('Fade 1'), findsNothing);
    expect(ModalRoute.of(tester.element(find.text('Fade 2'))), same(route));
  });

  testWidgets('a nested navigator in a custom page follows state changes', (tester) async {
    final router = await _pump(tester);
    HelmRouter.push(_home(tester), _R.host);
    await tester.pumpAndSettle();
    expect(find.text('Page A'), findsOneWidget);

    HelmRouter.push(tester.element(find.text('Page A')), _R.b);
    await tester.pumpAndSettle();
    expect(find.text('Page B'), findsOneWidget);
    expect(router.delegate.currentConfiguration, [
      _R.home.page(),
      _R.host.page(children: [_R.a.page(), _R.b.page()]),
    ]);

    await HelmRouter.pop(tester.element(find.text('Page B')));
    await tester.pumpAndSettle();
    expect(find.text('Page B'), findsNothing);
    expect(router.delegate.currentConfiguration, [
      _R.home.page(),
      _R.host.page(children: [_R.a.page()]),
    ]);
  });

  testWidgets('popping a custom page removes it from the state', (tester) async {
    final router = await _pump(tester);
    HelmRouter.push(_home(tester), _R.fade);
    await tester.pumpAndSettle();

    await HelmRouter.pop(tester.element(find.text('Fade ')));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(router.delegate.currentConfiguration, [_R.home.page()]);
  });

  testWidgets('a route builder that drops the settings fails with StateError', (tester) async {
    await _pump(tester);
    final page = buildPages([_R.noSettings.page()], const []).single;

    expect(() => page.createRoute(_home(tester)), throwsStateError);
  });

  testWidgets('a route builder that builds the child eagerly fails', (tester) async {
    await _pump(tester);
    final page = buildPages([_R.eager.page()], const []).single;

    expect(() => page.createRoute(_home(tester)), throwsStateError);
  });

  test('unstable inline-closure pageType fails debug assertion', () {
    final unstable = _UnstablePageTypeRoute();
    expect(() => buildPages([unstable.page()], const []), throwsAssertionError);
  });

  testWidgets('dialog and bottomSheet update content in place through the shared route builder', (tester) async {
    final router = await _pump(tester);

    HelmRouter.push(_home(tester), _R.dialog, queryParams: {'n': '1'});
    await tester.pumpAndSettle();
    final dialogRoute = ModalRoute.of(tester.element(find.text('Dialog 1')));
    expect(dialogRoute, isA<DialogRoute<Object?>>());

    router.delegate.change(
      (pages) => [
        pages.first,
        _R.dialog.page(queryParams: {'n': '2'}),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Dialog 1'), findsNothing);
    expect(ModalRoute.of(tester.element(find.text('Dialog 2'))), same(dialogRoute));

    router.delegate.change(
      (pages) => [
        pages.first,
        _R.sheet.page(queryParams: {'n': '1'}),
      ],
    );
    await tester.pumpAndSettle();
    final sheetRoute = ModalRoute.of(tester.element(find.text('Sheet 1')));
    expect(sheetRoute, isA<ModalBottomSheetRoute<Object?>>());

    router.delegate.change(
      (pages) => [
        pages.first,
        _R.sheet.page(queryParams: {'n': '2'}),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Sheet 1'), findsNothing);
    expect(ModalRoute.of(tester.element(find.text('Sheet 2'))), same(sheetRoute));
  });

  test('PageType compares by route builder', () {
    // ignore: prefer_const_constructors
    expect(PageType.custom(_fadeRoute), PageType.custom(_fadeRoute));
    // ignore: prefer_const_constructors
    expect(PageType.custom(_fadeRoute).hashCode, PageType.custom(_fadeRoute).hashCode);
    expect(const PageType.custom(_fadeRoute), isNot(PageType.material));
  });

  testWidgets('changing a route pageType invalidates page cache and creates a new Flutter route', (tester) async {
    final adaptive = _MutablePageTypeRoute('/adaptive', PageType.material);
    final home = _MutablePageTypeRoute('/', PageType.material);
    final sibling = _MutablePageTypeRoute('/sibling', PageType.material);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async => null);
    final router = HelmRouter(routes: [home, adaptive, sibling], enableLogs: false);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    final adaptivePage = adaptive.page();
    router.delegate.change((pages) => [pages.first, adaptivePage]);
    await tester.pumpAndSettle();
    final firstRoute = ModalRoute.of(tester.element(find.text('Route /adaptive')));
    expect(firstRoute, isA<MaterialPageRoute<Object?>>());

    // Keep the exact same HelmPage instance so _pageCache is hit and must check pageType.
    adaptive.pageType = PageType.dialog;
    router.delegate.change((pages) => [pages.first, sibling.page(), adaptivePage]);
    await tester.pumpAndSettle();
    final secondRoute = ModalRoute.of(tester.element(find.text('Route /adaptive')));
    expect(secondRoute, isNot(same(firstRoute)));
    expect(secondRoute, isA<DialogRoute<Object?>>());
  });
}

class _UnstablePageTypeRoute with Routable {
  @override
  String get path => '/unstable';

  @override
  PageType get pageType => PageType.custom(
    (context, settings, buildChild) => MaterialPageRoute<Object?>(settings: settings, builder: buildChild),
  );

  @override
  Widget builder(Map<String, String> pathParams, Map<String, String> queryParams) => const SizedBox();
}

class _MutablePageTypeRoute with Routable {
  _MutablePageTypeRoute(this.path, this.pageType);

  @override
  final String path;

  @override
  PageType pageType;

  @override
  Widget builder(Map<String, String> pathParams, Map<String, String> queryParams) =>
      Scaffold(body: Text('Route $path'));
}
