// 進捗写真の比較カード(2枚ずつ切り替える案)のウィジェットテスト。
//
// 進捗写真の画面に、写真と体重の記録を入れて、比較カードの表示を確かめる。
// 写真は、中身が適当なダミーのファイルで、本物は使わない(画像の見た目は確かめず、
// 「どの写真が並ぶか」「日付・体重・増減・日数の表示」「切り替え」を確かめる)。

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:fitness_app/data/progress_photo_repository.dart';
import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/progress_photos_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

void main() {
  late AppDatabase db;
  late Directory root;
  late Directory photoDir;
  late Directory pickedDir;
  var counter = 0;

  File dummyImage() {
    counter++;
    final file = File(p.join(pickedDir.path, '$counter.jpg'));
    file.writeAsBytesSync([0xFF, 0xD8, 0xFF, counter]);
    return file;
  }

  setUp(() {
    db = AppDatabase.forTesting();
    root = Directory.systemTemp.createTempSync('fitness_compare_');
    photoDir = Directory(p.join(root.path, 'progress_photos'));
    pickedDir = Directory(p.join(root.path, 'picked'))..createSync();
  });

  tearDown(() => deleteTempDir(root));

  // 写真と体重の記録をDBに入れておく(ファイルとDBの読み書きは実時間で進むので、runAsync の中で行う)。
  Future<void> seed(
    WidgetTester tester, {
    required List<(DateTime, String)> photos,
    List<(DateTime, double)> weights = const [],
  }) async {
    final repo = ProgressPhotoRepository(db, photoDir);
    await tester.runAsync(() async {
      for (final (day, pose) in photos) {
        await repo.addPhoto(source: dummyImage(), takenAt: day, pose: pose);
      }
      for (final (at, kg) in weights) {
        await db
            .into(db.bodyMeasurements)
            .insert(
              BodyMeasurementsCompanion.insert(measuredAt: at, weightKg: kg),
            );
      }
    });
  }

  // 比較カードが縦に長いので、スマホくらいの縦長の画面でテストする。
  Future<void> openScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ProgressPhotosScreen(database: db, photoDirectory: photoDir),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.byKey(const Key('compare-card')));
    // 体重の記録は別の読み込みなので、届くまで少し待つ。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 比較カードの中だけから探す(下の「すべての写真」の一覧と、文字がかぶっても区別するため)。
  Finder inCard(Finder finder) => find.descendant(
    of: find.byKey(const Key('compare-card')),
    matching: finder,
  );

  // 指定した Key のウィジェットの中だけから探す(例: 増減の表示 compare-summary)。
  Finder inKey(String key, Finder finder) =>
      find.descendant(of: find.byKey(Key(key)), matching: finder);

  final photos3 = [
    (DateTime(2026, 8, 1), photoPoseFront),
    (DateTime(2026, 10, 1), photoPoseFront),
    (DateTime(2026, 11, 20), photoPoseFront),
  ];
  final weights3 = [
    (DateTime(2026, 8, 1, 8), 74.2),
    (DateTime(2026, 10, 1, 8), 72.9),
    (DateTime(2026, 11, 20, 7), 72.0),
  ];

  testWidgets('3枚以上ある時は、最初と最新を並べて、「前回 ↔ 最新」に切り替えられる', (tester) async {
    await seed(tester, photos: photos3, weights: weights3);
    await openScreen(tester);

    // 初期表示: 最初 ↔ 最新。日付と体重、増減と日数が出る。
    expect(inCard(find.text('最初')), findsOneWidget);
    expect(inCard(find.text('最新')), findsOneWidget);
    expect(inCard(find.text('8/1 · 74.2kg')), findsOneWidget);
    expect(inCard(find.text('11/20 · 72.0kg')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('compare-summary')),
        matching: find.text('−2.2kg / 111日間'),
      ),
      findsOneWidget,
    );

    // 「前回 ↔ 最新」に切り替える。
    await tester.tap(find.text('前回 ↔ 最新'));
    await tester.pumpAndSettle();

    expect(inCard(find.text('前回')), findsOneWidget);
    expect(inCard(find.text('最初')), findsNothing);
    expect(inCard(find.text('10/1 · 72.9kg')), findsOneWidget);
    expect(inCard(find.text('11/20 · 72.0kg')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('compare-summary')),
        matching: find.text('−0.9kg / 50日間'),
      ),
      findsOneWidget,
    );

    await finish(tester);
  });

  testWidgets('同じ向きが2枚だけの時は、切り替えは出さず、最初と最新だけを比べる', (tester) async {
    await seed(
      tester,
      photos: [photos3.first, photos3.last],
      weights: weights3,
    );
    await openScreen(tester);

    expect(find.text('前回 ↔ 最新'), findsNothing);
    expect(inCard(find.text('最初')), findsOneWidget);
    expect(inCard(find.text('最新')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('compare-summary')),
        matching: find.text('−2.2kg / 111日間'),
      ),
      findsOneWidget,
    );

    await finish(tester);
  });

  testWidgets('写真が1枚だけの時は、比べられない旨の案内を出す', (tester) async {
    await seed(tester, photos: [photos3.first], weights: weights3);
    await openScreen(tester);

    expect(inCard(find.textContaining('同じ向きの写真が2枚以上')), findsOneWidget);
    expect(find.byKey(const Key('compare-summary')), findsNothing);

    await finish(tester);
  });

  testWidgets('体重の記録が無い時は、日付と日数だけを出す', (tester) async {
    await seed(tester, photos: photos3);
    await openScreen(tester);

    expect(inCard(find.text('8/1')), findsOneWidget);
    expect(inCard(find.text('11/20')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('compare-summary')),
        matching: find.text('111日間'),
      ),
      findsOneWidget,
    );

    await finish(tester);
  });

  testWidgets('最新と同じ向きの写真だけを比べる(他の向きは混ぜない)', (tester) async {
    await seed(
      tester,
      photos: [
        (DateTime(2026, 8, 1), photoPoseSide),
        (DateTime(2026, 8, 2), photoPoseFront), // 正面は、別の向き
        (DateTime(2026, 11, 1), photoPoseSide), // これが最新(横)
      ],
      weights: [(DateTime(2026, 8, 1), 74.0), (DateTime(2026, 11, 1), 72.0)],
    );
    await openScreen(tester);

    expect(inCard(find.text('向き: 横')), findsOneWidget);
    expect(inCard(find.text('8/1 · 74.0kg')), findsOneWidget);
    expect(inCard(find.text('11/1 · 72.0kg')), findsOneWidget);
    // 正面の写真(8/2)は、比較に入らない。
    expect(inCard(find.textContaining('8/2')), findsNothing);

    await finish(tester);
  });

  testWidgets('比較カードの写真をタップすると、拡大表示が開く', (tester) async {
    await seed(tester, photos: photos3, weights: weights3);
    await openScreen(tester);

    await tester.tap(inCard(find.text('最新')));
    await tester.pumpAndSettle();

    expect(find.text('2026年11月20日'), findsOneWidget);

    await finish(tester);
  });

  group('選んだ2枚で比べる', () {
    bool compareEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.byKey(const Key('pick-compare-button')))
            .onPressed !=
        null;

    // 「選んだ2枚」を押して、2枚を選ぶ画面を開く。
    Future<void> openPicker(WidgetTester tester) async {
      await tester.tap(find.text('選んだ2枚'));
      await tester.pumpAndSettle();
    }

    testWidgets('2枚を選んで「比較する」を押すと、選んだ2枚が、古い方を左にして並ぶ', (tester) async {
      await seed(tester, photos: photos3, weights: weights3);
      await openScreen(tester);

      await openPicker(tester);
      expect(find.text('比べる2枚を選ぶ'), findsOneWidget);
      expect(compareEnabled(tester), isFalse); // まだ選んでいない

      await tester.tap(find.text('10/1 正面')); // 新しい方から選んでも、並びは日付順
      await tester.pump();
      expect(find.text('「正面」の写真から、もう1枚選んでください。'), findsOneWidget);
      expect(compareEnabled(tester), isFalse); // 1枚だけでは押せない

      await tester.tap(find.text('8/1 正面'));
      await tester.pump();
      expect(find.text('2枚選べました。「比較する」を押してください。'), findsOneWidget);
      expect(compareEnabled(tester), isTrue);

      await tester.tap(find.byKey(const Key('pick-compare-button')));
      await tester.pumpAndSettle();

      expect(inCard(find.text('古い方')), findsOneWidget);
      expect(inCard(find.text('新しい方')), findsOneWidget);
      expect(inCard(find.text('8/1 · 74.2kg')), findsOneWidget);
      expect(inCard(find.text('10/1 · 72.9kg')), findsOneWidget);
      expect(
        inKey('compare-summary', find.text('−1.3kg / 61日間')),
        findsOneWidget,
      );

      await finish(tester);
    });

    testWidgets('1枚目を選ぶと、違う向きの写真は選べなくなる', (tester) async {
      await seed(
        tester,
        photos: [
          (DateTime(2026, 8, 1), photoPoseFront),
          (DateTime(2026, 8, 2), photoPoseSide), // 別の向き
          (DateTime(2026, 11, 1), photoPoseFront), // これが最新(正面)
        ],
      );
      await openScreen(tester);
      await openPicker(tester);

      await tester.tap(find.text('8/1 正面'));
      await tester.pump();
      // 横の写真をタップしても、選ばれない。
      await tester.tap(find.text('8/2 横'));
      await tester.pump();
      expect(find.text('2枚選べました。「比較する」を押してください。'), findsNothing);
      expect(compareEnabled(tester), isFalse);

      // 同じ向きの写真なら、選べる。
      await tester.tap(find.text('11/1 正面'));
      await tester.pump();
      expect(compareEnabled(tester), isTrue);

      await finish(tester);
    });

    testWidgets('2枚選んだ後に、3枚目を選ぶと、先に選んだ方が外れる', (tester) async {
      await seed(tester, photos: photos3, weights: weights3);
      await openScreen(tester);
      await openPicker(tester);

      await tester.tap(find.text('8/1 正面'));
      await tester.pump();
      await tester.tap(find.text('10/1 正面'));
      await tester.pump();
      await tester.tap(find.text('11/20 正面')); // 8/1 が外れて、10/1 と 11/20 になる
      await tester.pump();

      await tester.tap(find.byKey(const Key('pick-compare-button')));
      await tester.pumpAndSettle();

      expect(inCard(find.text('10/1 · 72.9kg')), findsOneWidget);
      expect(inCard(find.text('11/20 · 72.0kg')), findsOneWidget);
      expect(inCard(find.text('8/1 · 74.2kg')), findsNothing);
      expect(
        inKey('compare-summary', find.text('−0.9kg / 50日間')),
        findsOneWidget,
      );

      await finish(tester);
    });

    testWidgets('選ぶのをやめて戻ると、元の比べ方のまま。「最初 ↔ 最新」にも戻せる', (tester) async {
      await seed(tester, photos: photos3, weights: weights3);
      await openScreen(tester);

      // 選ばずに戻る。
      await openPicker(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(inCard(find.text('最初')), findsOneWidget); // 元の「最初 ↔ 最新」のまま
      expect(inCard(find.text('古い方')), findsNothing);

      // 2枚を選んで比べてから、「最初 ↔ 最新」に戻す。
      await openPicker(tester);
      await tester.tap(find.text('8/1 正面'));
      await tester.pump();
      await tester.tap(find.text('10/1 正面'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pick-compare-button')));
      await tester.pumpAndSettle();
      expect(inCard(find.text('古い方')), findsOneWidget);

      await tester.tap(find.text('最初 ↔ 最新'));
      await tester.pumpAndSettle();
      expect(inCard(find.text('最初')), findsOneWidget);
      expect(inCard(find.text('11/20 · 72.0kg')), findsOneWidget);

      await finish(tester);
    });

    testWidgets('「2枚を選び直す」で、前に選んだ2枚が選ばれた状態で、選ぶ画面が開く', (tester) async {
      await seed(tester, photos: photos3, weights: weights3);
      await openScreen(tester);
      await openPicker(tester);
      await tester.tap(find.text('8/1 正面'));
      await tester.pump();
      await tester.tap(find.text('10/1 正面'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pick-compare-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('repick-pair')));
      await tester.pumpAndSettle();

      expect(find.text('比べる2枚を選ぶ'), findsOneWidget);
      expect(find.text('2枚選べました。「比較する」を押してください。'), findsOneWidget);
      expect(compareEnabled(tester), isTrue);

      await finish(tester);
    });
  });
}
