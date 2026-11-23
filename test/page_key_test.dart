import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helm/helm.dart';
import 'package:material_ui/material_ui.dart';

enum _R with Routable {
  home('/'),
  search('/search'),
  other('/other'),
  confirm('/confirm', PageType.dialog);

  const _R(this.path, [this.pageType = PageType.material]);

  @override
  final String path;
  @override
  final PageType pageType;

  @override
  Widget builder(Map<String, String> pathParams, Map<String, String> queryParams) => switch (this) {
    home => const Scaffold(body: Text('Home')),
    search => _CounterPage(label: 'Search ${queryParams['q'] ?? ''}'),
    other => _CounterPage(label: 'Other ${queryParams['q'] ?? ''}'),
    confirm => const AlertDialog(content: Text('Confirm')),
  };
}

class _CounterPage extends StatefulWidget {
  const _CounterPage({required this.label});

  final String label;

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  var _count = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text(widget.label),
        TextButton(onPressed: () => setState(() => _count++), child: Text('${widget.label}: $_count')),
      ],
    ),
  );
}

Future<HelmRouter> _pump(WidgetTester tester, {List<NavigationGuard> guards = const []}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async => null);
  final router = HelmRouter(routes: _R.values, guards: guards, enableLogs: false);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

Future<void> _openLink(WidgetTester tester, String url) async {
  final message = SystemChannels.navigation.codec.encodeMethodCall(
    MethodCall('pushRouteInformation', {'location': url}),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', message, (_) {});
  await tester.pumpAndSettle();
}

Route<dynamic>? _routeOf(WidgetTester tester, String text) =>
    ModalRoute.of(tester.element(find.text(text, skipOffstage: false)));

void main() {
  testWidgets('a removed page with a key takes its own route and state away', (tester) async {
    final router = await _pump(tester);
    final a = _R.search.page(queryParams: {'q': 'a'}, key: const ValueKey('a'));
    final b = _R.search.page(queryParams: {'q': 'b'}, key: const ValueKey('b'));
    router.delegate.change((_) => [_R.home.page(), a, b]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search b: 0'));
    await tester.pump();
    expect(find.text('Search b: 1'), findsOneWidget);
    final routeB = _routeOf(tester, 'Search b');

    router.delegate.change((_) => [_R.home.page(), b]);
    await tester.pumpAndSettle();

    expect(find.text('Search a', skipOffstage: false), findsNothing);
    expect(_routeOf(tester, 'Search b'), same(routeB));
    expect(find.text('Search b: 1'), findsOneWidget);
  });

  testWidgets('popping a keyed page removes it from the state', (tester) async {
    final router = await _pump(tester);
    HelmRouter.push(tester.element(find.text('Home')), _R.search, key: const ValueKey('first'));
    await tester.pumpAndSettle();
    expect(router.delegate.currentConfiguration, [_R.home.page(), _R.search.page(key: const ValueKey('first'))]);

    await HelmRouter.pop(tester.element(find.text('Search ')));
    await tester.pumpAndSettle();

    expect(router.delegate.currentConfiguration, [_R.home.page()]);
  });

  testWidgets('the same key on different routes does not reuse the Flutter route', (tester) async {
    final router = await _pump(tester);
    const sharedKey = ValueKey('slot');
    router.delegate.change((_) => [_R.home.page(), _R.search.page(key: sharedKey)]);
    await tester.pumpAndSettle();
    final searchRoute = _routeOf(tester, 'Search ');
    expect(searchRoute, isA<MaterialPageRoute<Object?>>());

    // Another Material route with the same key must still get its own route.
    router.delegate.change((_) => [_R.home.page(), _R.other.page(key: sharedKey)]);
    await tester.pumpAndSettle();
    final otherRoute = _routeOf(tester, 'Other ');
    expect(otherRoute, isNot(same(searchRoute)));
    expect(otherRoute, isA<MaterialPageRoute<Object?>>());

    router.delegate.change((_) => [_R.home.page(), _R.confirm.page(key: sharedKey)]);
    await tester.pumpAndSettle();
    final confirmRoute = _routeOf(tester, 'Confirm');
    expect(confirmRoute, isNot(same(otherRoute)));
    expect(confirmRoute, isA<DialogRoute<Object?>>());
  });

  testWidgets('duplicate explicit keys on the same route in one stack throw without mutating state', (tester) async {
    final router = await _pump(tester);
    const dup = ValueKey('dup');
    HelmRouter.push(tester.element(find.text('Home')), _R.search, key: dup);
    await tester.pumpAndSettle();
    final before = router.delegate.currentConfiguration;

    expect(() => HelmRouter.push(tester.element(find.text('Search ')), _R.search, key: dup), throwsArgumentError);
    expect(router.delegate.currentConfiguration, before);

    expect(
      () => router.delegate.change(
        (_) => [
          _R.home.page(
            children: [
              _R.search.page(key: dup),
              _R.search.page(key: dup),
            ],
          ),
        ],
      ),
      throwsArgumentError,
    );
    expect(router.delegate.currentConfiguration, before);
  });

  testWidgets('a keyed page coexists with an unkeyed page of the same route and name', (tester) async {
    final router = await _pump(tester);
    router.delegate.change((_) => [_R.home.page(), _R.search.page(), _R.search.page(key: const ValueKey('k'))]);
    await tester.pumpAndSettle();

    expect(router.delegate.currentConfiguration.length, 3);
    await HelmRouter.pop(tester.element(find.text('Search ').last));
    await tester.pumpAndSettle();
    expect(router.delegate.currentConfiguration, [_R.home.page(), _R.search.page()]);
  });

  testWidgets('a keyed page keeps its route and state across platform URL re-parse', (tester) async {
    final router = await _pump(
      tester,
      guards: [
        (pages) => pages.isNotEmpty && pages.first.route != _R.home ? [_R.home.page(), ...pages] : pages,
      ],
    );
    const k = ValueKey('saved');
    router.delegate.change((_) => [_R.home.page(), _R.search.page(key: k), _R.other.page()]);
    await tester.pumpAndSettle();
    final searchRoute = _routeOf(tester, 'Search ');

    // Simulate browser back to /search (parsed pages have null keys; guard prepends home).
    await _openLink(tester, '/search');

    expect(router.delegate.currentConfiguration, [_R.home.page(), _R.search.page(key: k)]);
    expect(_routeOf(tester, 'Search '), same(searchRoute));

    await tester.tap(find.text('Search : 0'));
    await tester.pump();
    expect(find.text('Search : 1'), findsOneWidget);

    // Re-delivering the same URL keeps both the route and counter state.
    await _openLink(tester, '/search');

    expect(router.delegate.currentConfiguration, [_R.home.page(), _R.search.page(key: k)]);
    expect(_routeOf(tester, 'Search '), same(searchRoute));
    expect(find.text('Search : 1'), findsOneWidget);
  });

  testWidgets('HelmRouter.replaceWithRoute passes key through', (tester) async {
    final router = await _pump(tester);
    HelmRouter.replaceWithRoute(tester.element(find.text('Home')), _R.search, key: const ValueKey('only'));
    await tester.pumpAndSettle();

    expect(router.delegate.currentConfiguration, [_R.search.page(key: const ValueKey('only'))]);
  });

  test('the key is part of page equality and preserved by copyWith and withChildren', () {
    final page = _R.search.page(key: const ValueKey(1));
    expect(page, _R.search.page(key: const ValueKey(1)));
    expect(page.hashCode, _R.search.page(key: const ValueKey(1)).hashCode);
    expect(page, isNot(_R.search.page(key: const ValueKey(2))));
    expect(page.copyWith(queryParams: {'q': 'x'}).key, const ValueKey(1));
    expect(page.withChildren([_R.home.page()]).key, const ValueKey(1));
    expect([page].toPrettyString, contains('[<1>]'));
  });
}
