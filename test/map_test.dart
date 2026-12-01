import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_quest/content/curriculum.dart';
import 'package:math_quest/store.dart';
import 'package:math_quest/widgets/island_map.dart';
import 'package:math_quest/widgets/island_video_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProgressStore> freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final store = ProgressStore();
  await store.load();
  store.resetAll();
  return store;
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 2, 844 * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget wrap(ProgressStore store, void Function(MapLevel) onTap) => MaterialApp(
      home: Scaffold(
        body: IslandMap(
          store: store,
          onStartLevel: onTap,
          onPetHouseTap: () {},
        ),
      ),
    );

void main() {
  setUp(() => kIslandVideoEnabled = false);
  tearDown(() => kIslandVideoEnabled = true);

  test('底图按 cover 铺满，10 级台阶都在可见区内', () {
    const box = Size(390, 844);
    final art = coverRect(box, kIslandArtSize);
    expect(art.height, closeTo(844, 0.5));
    expect(art.width, greaterThan(390));
    expect(kLevelSpots.length, 10);

    for (final s in kLevelSpots) {
      final p = Offset(art.left + s.dx * art.width, art.top + s.dy * art.height);
      expect(p.dx, inInclusiveRange(40.0, 350.0), reason: '圆盘要留在屏幕内: $s');
      expect(p.dy, inInclusiveRange(120.0, 800.0), reason: '别被顶部胶囊和底部提示挡住: $s');
    }
    // 台阶是从山脚到山顶排的：后面的应该更高（y 更小）
    for (var i = 1; i < kLevelSpots.length; i++) {
      expect(kLevelSpots[i].dy, lessThan(kLevelSpots[i - 1].dy),
          reason: '第 $i 级台阶应该比上一级高');
      final gap = kLevelSpots[i - 1] - kLevelSpots[i];
      expect(gap.dy >= 0.030 || gap.dx.abs() >= 0.15, isTrue,
          reason: '相邻两级的圆盘不能叠在一起（第 $i 级差 $gap）');
    }
  });

  testWidgets('点圆盘能进关', (tester) async {
    phone(tester);
    final store = await freshStore();
    MapLevel? tapped;
    await tester.pumpWidget(wrap(store, (l) => tapped = l));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey('lvl-0')), warnIfMissed: false);
    await tester.pump();
    expect(tapped?.index, 0);
    expect(tapped?.stage, 0, reason: '阶段索引必须是 0..2，跟 orderedLevelKeys 一致');
    expect(tapped?.unlocked, isTrue);
  });

  testWidgets('一次爬一级台阶：窗口往后挪一关，没有翻页', (tester) async {
    phone(tester);
    final store = await freshStore();
    await tester.pumpWidget(wrap(store, (_) {}));
    await tester.pump(const Duration(milliseconds: 100));

    // 一上来：山脚是第 1 关，上面三级是接下来要过的
    expect(find.byKey(const ValueKey('lvl-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('lvl-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('lvl-10')), findsNothing);
    expect(find.textContaining('第 1 / 78 关'), findsOneWidget);

    // 往上爬一级
    await tester.tap(find.byKey(const ValueKey('step-up')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('lvl-0')), findsNothing);
    expect(find.byKey(const ValueKey('lvl-10')), findsOneWidget);
    expect(find.textContaining('第 1 / 78 关'), findsOneWidget,
        reason: '爬台阶不改变"当前关"，只改变视野');

    // 往下退一级
    await tester.tap(find.byKey(const ValueKey('step-down')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('lvl-0')), findsOneWidget);

    // 最底下一级已经到底了，再退还是原地
    await tester.tap(find.byKey(const ValueKey('step-down')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('lvl-0')), findsOneWidget);
  });

  testWidgets('竖划往上也能爬一级，横划只转岛不换关', (tester) async {
    phone(tester);
    final store = await freshStore();
    await tester.pumpWidget(wrap(store, (_) {}));
    await tester.pump(const Duration(milliseconds: 100));

    // 竖划（手指往上）→ 爬一级
    await tester.drag(find.byType(IslandMap), const Offset(0, -140));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('lvl-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('lvl-0')), findsNothing);

    // 横划（转岛）→ 关卡不变
    final before = find.byKey(const ValueKey('lvl-10')).evaluate().length;
    await tester.drag(find.byType(IslandMap), const Offset(-150, 0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('lvl-10')).evaluate().length, before);
    expect(find.byKey(const ValueKey('lvl-0')), findsNothing);
  });

  testWidgets('进度推进后当前关自动出现在台阶上', (tester) async {
    phone(tester);
    final store = await freshStore();
    for (final k in orderedLevelKeys.take(8)) {
      store.finishLevel(k, 2);
    }
    MapLevel? tapped;
    await tester.pumpWidget(wrap(store, (l) => tapped = l));
    await tester.pump(const Duration(milliseconds: 100));

    // 通到第 9 关（索引 8）：它必须出现在当前视野里
    expect(find.byKey(const ValueKey('lvl-8')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lvl-8')), warnIfMissed: false);
    await tester.pump();
    expect(tapped?.index, 8);
    expect(tapped?.current, isTrue);

    await tester.tap(find.byKey(const ValueKey('lvl-3')), warnIfMissed: false);
    await tester.pump();
    expect(tapped?.stars, 2);
  });

  testWidgets('过关后橙色光点往上跳一级台阶（围着岛往上走）', (tester) async {
    phone(tester);
    final store = await freshStore();
    for (final k in orderedLevelKeys.take(7)) {
      store.finishLevel(k, 3);
    }
    await tester.pumpWidget(wrap(store, (_) {}));
    await tester.pump(const Duration(milliseconds: 100));

    final yCur = tester.getCenter(find.byKey(const ValueKey('lvl-7'))).dy;
    final yPrev = tester.getCenter(find.byKey(const ValueKey('lvl-6'))).dy;
    expect(yCur, lessThan(yPrev), reason: '当前关要比上一关更高');

    // 再通一关：光点应该落到更高的一级
    store.finishLevel(orderedLevelKeys[7], 3);
    await tester.pumpWidget(wrap(store, (_) {}));
    await tester.pump(const Duration(milliseconds: 400));
    final yCur2 = tester.getCenter(find.byKey(const ValueKey('lvl-8'))).dy;
    expect(yCur2, lessThan(yCur), reason: '过关后光点往上走一步');
  });
}