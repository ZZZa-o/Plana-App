import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plana_app/core/store/app_stores.dart';
import 'package:plana_app/core/theme/app_theme.dart';
import 'package:plana_app/features/gallery/gallery_groups.dart';
import 'package:plana_app/features/gallery/gallery_search.dart';
import 'package:plana_app/features/gallery/models.dart';
import 'package:plana_app/features/gallery/widgets/gallery_grid_sheet.dart';
import 'package:plana_app/features/gallery/widgets/result_thumb.dart';

class _ScrollGalleryStyles extends GalleryStyleTags {
  @override
  Future<Map<String, List<GroupTag>>> build() async => {
    for (var i = 0; i < 60; i++) 'gen$i': [(key: 'style-$i', label: '画师 $i')],
  };
}

class _FixedGallerySearch extends GallerySearchNotifier {
  @override
  GallerySearchState build() => GallerySearchState(
    byId: {
      'gen1': (
        model: 'NAI 4.5 Curated',
        text: '',
        ids: const [],
        cards: const [],
        folds: const [],
      ),
      'gen2': (
        model: 'NAI 5.0 Full',
        text: '',
        ids: const [],
        cards: const [],
        folds: const [],
      ),
    },
  );
}

void main() {
  testWidgets('全部相册提供角色/画师串分组及模型/日期筛选', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final stores = AppStores.ephemeral();
    final bytes = File('assets/app_icon.png').readAsBytesSync();
    final now = DateTime.now();
    stores.gallery.initialResults = [
      ResultImage(
        id: 'gen2',
        width: 64,
        height: 64,
        seed: 2,
        createdAt: now.millisecondsSinceEpoch,
        bytes: bytes,
      ),
      ResultImage(
        id: 'gen1',
        width: 64,
        height: 64,
        seed: 1,
        createdAt: now
            .subtract(const Duration(days: 20))
            .millisecondsSinceEpoch,
        bytes: bytes,
      ),
    ];
    await tester.runAsync(
      () => stores.prefs.write(key: 'hint_grid_longpress', value: '1'),
    );
    final container = ProviderContainer(
      overrides: [
        appStoresProvider.overrideWithValue(stores),
        gallerySearchProvider.overrideWith(_FixedGallerySearch.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('历史'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('全部相册'), findsOneWidget);
    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();
    final visibleImageIds = tester
        .widgetList<ResultThumb>(find.byType(ResultThumb))
        .map((thumb) => thumb.result.id)
        .toSet();
    expect(visibleImageIds, containsAll(['gen1', 'gen2']));
    final characterChip = find.byKey(const ValueKey('gallery-group-character'));
    final artistChip = find.byKey(const ValueKey('gallery-group-style'));
    expect(find.text('按角色'), findsOneWidget);
    expect(find.text('按画师串'), findsOneWidget);
    expect(
      tester.getTopLeft(characterChip).dx,
      lessThan(tester.getTopLeft(artistChip).dx),
    );
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('日期'), findsOneWidget);
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsOneWidget);
    expect(find.text('按时间'), findsNothing);

    await tester.tap(characterChip);
    await tester.pumpAndSettle();
    final selectedColor = tester.widget<Material>(characterChip).color;
    expect(selectedColor, isNot(tester.widget<Material>(artistChip).color));
    final regroupedImageIds = tester
        .widgetList<ResultThumb>(find.byType(ResultThumb))
        .map((thumb) => thumb.result.id)
        .toSet();
    expect(regroupedImageIds, containsAll(['gen1', 'gen2']));

    await tester.tap(find.text('模型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NAI 4.5 Curated'));
    await tester.pumpAndSettle();
    var filteredImageIds = tester
        .widgetList<ResultThumb>(find.byType(ResultThumb))
        .map((thumb) => thumb.result.id)
        .toSet();
    expect(filteredImageIds, {'gen1'});

    await tester.tap(find.text('NAI 4.5 Curated'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gallery-date-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('近 7 天'));
    await tester.pumpAndSettle();
    filteredImageIds = tester
        .widgetList<ResultThumb>(find.byType(ResultThumb))
        .map((thumb) => thumb.result.id)
        .toSet();
    expect(filteredImageIds, {'gen2'});
    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('相册首页保留新建、全部相册、收藏和回收站入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stores = AppStores.ephemeral();
    final container = ProviderContainer(
      overrides: [appStoresProvider.overrideWithValue(stores)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('历史'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('新建'), findsOneWidget);
    expect(find.text('全部相册'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('回收站'), findsOneWidget);

    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('gallery-group-character')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('gallery-group-style')), findsOneWidget);
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('日期'), findsOneWidget);
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsOneWidget);
    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    expect(find.text('新建'), findsOneWidget);
    expect(find.text('全部相册'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('回收站'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空图库仍显示全部相册，返回键先回相册首页', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stores = AppStores.ephemeral();
    await tester.runAsync(
      () => stores.prefs.write(key: 'hint_grid_longpress', value: '1'),
    );
    final container = ProviderContainer(
      overrides: [appStoresProvider.overrideWithValue(stores)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('历史'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('全部相册'), findsOneWidget);
    // 全部相册、收藏和回收站都是 0 张
    expect(find.text('0 张'), findsNWidgets(3));

    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();
    expect(find.text('图库是空的'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('全部相册'), findsOneWidget);
    expect(find.text('图库是空的'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('全部相册'), findsNothing);
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('全部相册'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('相册首页和全部相册各自保持滚动位置，切换时不跳顶', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stores = AppStores.ephemeral();
    final bytes = File('assets/app_icon.png').readAsBytesSync();
    final now = DateTime.now().millisecondsSinceEpoch;
    stores.gallery.initialResults = [
      for (var i = 0; i < 60; i++)
        ResultImage(
          id: 'gen$i',
          width: 64,
          height: 64,
          seed: i,
          createdAt: now - i * 1000,
          bytes: bytes,
        ),
    ];
    await tester.runAsync(
      () => stores.prefs.write(key: 'hint_grid_longpress', value: '1'),
    );
    final container = ProviderContainer(
      overrides: [
        appStoresProvider.overrideWithValue(stores),
        galleryStyleTagsProvider.overrideWith(_ScrollGalleryStyles.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('历史'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();

    final inner = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    inner.jumpTo(600);
    await tester.pump();
    expect(inner.offset, closeTo(600, 1));
    final innerOffsets = <double>[];
    inner.addListener(() {
      if (inner.hasClients) innerOffsets.add(inner.offset);
    });

    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    expect(innerOffsets.where((offset) => offset < 50), isEmpty);
    expect(find.text('全部相册'), findsOneWidget);
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset,
      0,
    );

    await tester.tap(find.text('全部相册'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset,
      closeTo(600, 1),
    );
    await tester.pumpAndSettle();
    final reopened = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(reopened.offset, closeTo(600, 1));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部相册'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset,
      closeTo(600, 1),
    );
    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('下拉关闭全部相册后重新打开仍停在展开页和原滚动位置', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stores = AppStores.ephemeral();
    final bytes = File('assets/app_icon.png').readAsBytesSync();
    final now = DateTime.now().millisecondsSinceEpoch;
    stores.gallery.initialResults = [
      for (var i = 0; i < 60; i++)
        ResultImage(
          id: 'gen$i',
          width: 64,
          height: 64,
          seed: i,
          createdAt: now - i * 1000,
          bytes: bytes,
        ),
    ];
    await tester.runAsync(
      () => stores.prefs.write(key: 'hint_grid_longpress', value: '1'),
    );
    final container = ProviderContainer(
      overrides: [
        appStoresProvider.overrideWithValue(stores),
        galleryStyleTagsProvider.overrideWith(_ScrollGalleryStyles.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('历史'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();
    final photos = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    photos.jumpTo(600);
    await tester.pump();
    expect(photos.offset, closeTo(600, 1));

    await tester.drag(find.text('全部相册'), const Offset(0, 700));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsNothing);
    expect(find.text('历史'), findsOneWidget);

    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsOneWidget);
    expect(find.byTooltip('回到相册'), findsOneWidget);
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset,
      closeTo(600, 1),
    );

    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('相册'), const Offset(0, 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('相册'), findsOneWidget);
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
