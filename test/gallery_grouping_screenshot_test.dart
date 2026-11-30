import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plana_app/core/store/app_stores.dart';
import 'package:plana_app/core/theme/app_theme.dart';
import 'package:plana_app/features/gallery/models.dart';
import 'package:plana_app/features/gallery/widgets/gallery_grid_sheet.dart';
import 'package:plana_app/l10n/app_localizations.dart';

const _screenshotKey = ValueKey('gallery-screenshot-root');

Widget _app(ProviderContainer container, {String? fontFamily}) {
  final baseTheme = AppTheme.light();
  final theme = fontFamily == null
      ? baseTheme
      : baseTheme.copyWith(
          textTheme: baseTheme.textTheme.apply(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['GalleryShotCjk'],
          ),
          primaryTextTheme: baseTheme.primaryTextTheme.apply(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['GalleryShotCjk'],
          ),
        );
  return UncontrolledProviderScope(
    container: container,
    child: RepaintBoundary(
      key: _screenshotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme,
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('图库')),
            body: Center(
              child: TextButton(
                onPressed: () => showGalleryGrid(context),
                child: const Text('打开图库'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<String?> _loadTestFonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final loader = FontLoader(family)
      ..addFont(
        Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    await loader.load();
  }

  const latinPath = '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf';
  const cjkPath = '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf';
  const iconsPath =
      '/workspace/.tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (!File(latinPath).existsSync() || !File(cjkPath).existsSync()) return null;
  await load('GalleryShotCjk', cjkPath);
  await load('GalleryShotLatin', latinPath);
  await load('MaterialIcons', iconsPath);
  return 'GalleryShotLatin';
}

Future<Uint8List> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screenshotKey),
  );
  final pngBytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final pngData = await image.toByteData(format: ui.ImageByteFormat.png);
      return pngData!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  return pngBytes!;
}

void main() {
  testWidgets('保存相册首页和全部相册分组选项的 Flutter 实际渲染截图', (tester) async {
    final fontFamily = await _loadTestFonts();
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final stores = AppStores.ephemeral();
    final bytes = File('assets/app_icon.png').readAsBytesSync();
    final now = DateTime.now().millisecondsSinceEpoch;
    stores.gallery.initialResults = [
      for (var i = 0; i < 8; i++)
        ResultImage(
          id: 'screenshot-$i',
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
      overrides: [appStoresProvider.overrideWithValue(stores)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_app(container, fontFamily: fontFamily));
    await tester.tap(find.text('打开图库'));
    await tester.pumpAndSettle();
    expect(find.text('新建'), findsOneWidget);
    expect(find.text('全部相册'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('回收站'), findsOneWidget);
    final homeShot = File('previews/gallery_album_home.png')
      ..createSync(recursive: true);
    homeShot.writeAsBytesSync(await _capture(tester));
    expect(homeShot.lengthSync(), greaterThan(10_000));

    await tester.tap(find.text('全部相册'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gallery-group-style')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('gallery-group-character')),
      findsOneWidget,
    );
    final characterChip = find.byKey(const ValueKey('gallery-group-character'));
    final artistChip = find.byKey(const ValueKey('gallery-group-style'));
    expect(
      tester.getTopLeft(characterChip).dx,
      lessThan(tester.getTopLeft(artistChip).dx),
    );
    expect(find.text('按画师串'), findsOneWidget);
    expect(find.text('按角色'), findsOneWidget);
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('日期'), findsOneWidget);
    expect(find.byKey(const ValueKey('gallery-date-filter')), findsOneWidget);
    final allAlbumsShot = File('previews/gallery_all_albums_grouping.png')
      ..createSync(recursive: true);
    allAlbumsShot.writeAsBytesSync(await _capture(tester));
    expect(allAlbumsShot.lengthSync(), greaterThan(10_000));

    await tester.tap(find.byTooltip('回到相册'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
