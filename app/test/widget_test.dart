// このファイルはFlutterの「ウィジェットテスト」の例。
// 実際に画面を組み立てて、ボタン操作などをシミュレートしながら
// 期待通りに動くかを確認できる。
//
// flutter create のテンプレートに入っていたカウンターアプリ用のテストを、
// 体重記録画面(WeightScreen)向けに書き換えている。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/main.dart';

import 'helpers/test_foods.dart';

// DBの読み込みは実時間で進む非同期処理なので、pumpAndSettle だけだと
// 結果が届く前に「落ち着いた」と判定されることがある。
// 目的のウィジェットが現れるまで少しずつ時間を進めて待つ。
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 50; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

// 食事タブから「食事を記録する」画面を開く(検索タブが表示されるところまで)。
Future<void> openMealRecordScreen(
  WidgetTester tester,
  AppDatabase database,
) async {
  await tester.pumpWidget(FitnessApp(database: database));
  await tester.pump();
  await tester.tap(find.widgetWithText(NavigationDestination, '食事'));
  await pumpUntilFound(tester, find.text('＋ 食事を記録する'));
  await tester.scrollUntilVisible(
    find.text('＋ 食事を記録する'),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('＋ 食事を記録する'));
  await pumpUntilFound(tester, find.text('自分の食品を登録'));
  await tester.pumpAndSettle(); // 画面遷移が終わり、前の画面(食事タブ)が隠れるまで待つ
}

void main() {
  // 食品データの取り込みは、このファイルで1回だけ(ひな型)。食品データを使うテストは、そのコピーで始める。
  // (以前は、13個のテストごとに約2.5秒の取り込みをやり直していた)
  late FoodsDbTemplate template;
  setUpAll(() async {
    template = await FoodsDbTemplate.create();
  });
  tearDownAll(() => template.dispose());

  testWidgets('体重を入力して記録すると一覧に表示される', (WidgetTester tester) async {
    // テスト用に、実ファイルを使わないインメモリのDBを用意する。
    // (drift の NativeDatabase.memory() を使うとファイルを作らずに済み、
    //  テストが端末の実データに影響を与えない)
    final database = AppDatabase.forTesting();

    await tester.pumpWidget(FitnessApp(database: database));
    // StreamBuilder は DB からの最初のデータが届くまで一瞬「読み込み中」の状態になる。
    // pump() で1フレーム進めて、Stream の最初の値(空の一覧)が反映されるのを待つ。
    await tester.pump();

    // ボトムナビの初期表示タブは「ホーム」なので、まず「からだ」タブに切り替える。
    await tester.tap(find.widgetWithText(NavigationDestination, 'からだ'));
    await tester.pump();

    // 起動直後は「まだ記録がありません」と表示される想定。
    expect(find.text('まだ記録がありません'), findsOneWidget);

    // 体重の入力欄に「65.5」と入力する。
    await tester.enterText(
      find.widgetWithText(TextField, '体重 (kg) *必須'),
      '65.5',
    );

    // 「記録する」ボタンをタップする。
    await tester.tap(find.text('記録する'));
    // pumpAndSettle で、保存処理やアニメーションが落ち着くまで待つ。
    await tester.pumpAndSettle();

    // 一覧に入力した体重が表示されているか確認する。
    expect(find.text('65.5 kg'), findsOneWidget);
    expect(find.text('まだ記録がありません'), findsNothing);

    // Drift の Stream(watch())は、購読解除された時に後片付け用のタイマーを
    // 一瞬だけ発生させる。テストが終わってウィジェットツリーが破棄される
    // タイミングでこれが起きると、flutter_test が「未処理のタイマーが残っている」
    // と判定してテストを失敗にしてしまう。
    // そのため、テストの最後で明示的にウィジェットツリーを空にして破棄を発生させ、
    // 実時間を少しだけ進める pump を挟んで、そのタイマーを確実に処理しきってから
    // DBを閉じる(この順番が重要: 先にウィジェットを破棄→pump→DBを閉じる)。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('種目を選んでトレーニングを終了すると履歴に残る', (WidgetTester tester) async {
    final database = AppDatabase.forTesting();
    // 種目選択画面が空では何も選べないので、本番と同じ初期データを入れておく。
    await database.seedExercisesIfEmpty();

    await tester.pumpWidget(FitnessApp(database: database));
    await tester.pump();

    // 初期表示タブは「ホーム」なので、「筋トレ」タブに切り替える。
    await tester.tap(find.widgetWithText(NavigationDestination, '筋トレ'));
    await tester.pump();
    await tester.tap(find.text('＋ 種目を選んで記録する'));
    await tester.pumpAndSettle();

    // 種目選択画面で「ベンチプレス」を検索して選ぶ。
    await tester.enterText(find.byType(TextField), 'ベンチプレス');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'ベンチプレス'));
    await tester.pumpAndSettle();

    // セット記録画面に遷移し、種目名が表示されていることを確認。
    expect(find.text('ベンチプレス'), findsOneWidget);

    // 何も入力しないまま終了しても、セッションが履歴に記録されることを確認する。
    await tester.tap(find.text('トレーニングを終了'));
    await tester.pumpAndSettle();

    // 筋トレ画面に戻り、履歴に「ベンチプレス」のセッションが表示されるはず。
    expect(find.text('ベンチプレス'), findsOneWidget);
    expect(find.text('まだ記録がありません'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('食品を検索して記録すると、食事タブの一覧に表示される', (WidgetTester tester) async {
    // 食事タブは縦に長いので、ListViewの下の方も描画されるよう画面を縦長にする。
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();

    await tester.pumpWidget(FitnessApp(database: database));
    await tester.pump();

    await tester.tap(find.widgetWithText(NavigationDestination, '食事'));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('まだ記録がありません'));
    expect(find.text('まだ記録がありません'), findsOneWidget);

    await tester.tap(find.text('＋ 食事を記録する'));
    await tester.pumpAndSettle();

    // 「検索」タブで「納豆」を探して追加する。
    // 成分表の正式な名前は「だいず 納豆類 糸引き納豆」。
    await tester.enterText(find.byType(TextField), '納豆');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'だいず 納豆類 糸引き納豆'));
    await tester.pumpAndSettle();

    // ドラフトに入り、記録後の残りがプレビューされる。
    expect(find.text('この食事を記録した後の残り'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, '記録する'));
    await tester.tap(find.widgetWithText(FilledButton, '記録する'));
    // 保存→画面を閉じる、が終わって食事タブに戻るまで待つ。
    await pumpUntilFound(tester, find.text('＋ 食事を記録する'));
    await tester.pumpAndSettle();

    // 食事タブに戻り、タイムラインに納豆が出る。
    expect(find.text('だいず 納豆類 糸引き納豆'), findsOneWidget);
    expect(find.text('まだ記録がありません'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('ホーム画面に体重の推移と今日の栄養が表示される', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    // 体重を2件(1週間前と今日)記録しておく。
    final now = DateTime.now();
    await database
        .into(database.bodyMeasurements)
        .insert(
          BodyMeasurementsCompanion.insert(
            measuredAt: now.subtract(const Duration(days: 6)),
            weightKg: 72.0,
          ),
        );
    await database
        .into(database.bodyMeasurements)
        .insert(
          BodyMeasurementsCompanion.insert(measuredAt: now, weightKg: 70.5),
        );

    await tester.pumpWidget(FitnessApp(database: database));
    await pumpUntilFound(tester, find.text('体重の推移'));
    await pumpUntilFound(tester, find.text('今日の栄養'));

    // 最新の体重と、期間内の増減(72.0 → 70.5 = −1.5kg)が出る。
    expect(find.text('70.5'), findsOneWidget);
    expect(find.text('−1.5kg'), findsOneWidget);
    // 食事を何も記録していないので、摂取は0kcal。
    expect(find.text('摂取'), findsOneWidget);
    expect(find.text('不足を補う食事を記録'), findsOneWidget);

    // 不足している栄養素は、初期は上位5件。「すべての栄養素を見る」で16種類すべてに広がる。
    expect(find.text('すべての栄養素を見る(16種)'), findsOneWidget);
    expect(find.text('マグネシウム'), findsNothing); // 食事ゼロでも充足率の並びで5件に入らない栄養素
    await tester.tap(find.text('すべての栄養素を見る(16種)'));
    await tester.pumpAndSettle();
    expect(find.text('マグネシウム'), findsOneWidget);
    expect(find.text('主な5つだけ表示'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('自分の食品を登録すると、検索して食事に追加でき、管理画面から削除できる', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();

    await tester.pumpWidget(FitnessApp(database: database));
    await tester.pump();
    await tester.tap(find.widgetWithText(NavigationDestination, '食事'));
    await pumpUntilFound(tester, find.text('＋ 食事を記録する'));
    await tester.scrollUntilVisible(
      find.text('＋ 食事を記録する'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('＋ 食事を記録する'));
    await pumpUntilFound(tester, find.text('自分の食品を登録'));

    // 登録フォームを開いて入力する(ホエイプロテイン 1杯30g)。
    await tester.tap(find.text('自分の食品を登録'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '食品名'), 'ホエイプロテイン');
    await tester.enterText(find.widgetWithText(TextField, '1食の呼び方(任意)'), '1杯');
    await tester.enterText(find.widgetWithText(TextField, '1食の量 *'), '30');
    await tester.enterText(find.widgetWithText(TextField, 'エネルギー *'), '116');
    await tester.enterText(find.widgetWithText(TextField, 'たんぱく質 *'), '24');
    await tester.enterText(find.widgetWithText(TextField, '脂質 *'), '1.5');
    await tester.enterText(find.widgetWithText(TextField, '炭水化物 *'), '2');
    await tester.ensureVisible(find.text('登録する'));
    await tester.tap(find.text('登録する'));

    // 登録後は、食事を記録する画面に戻り、登録した食品名で検索した状態になる。
    await pumpUntilFound(tester, find.textContaining('1杯 30g'));
    await tester.pumpAndSettle();
    expect(find.text('ホエイプロテイン'), findsWidgets);

    // 食品をタップして、下書きに追加する(1食分のたんぱく質は入力どおり24g)。
    await tester.tap(find.widgetWithText(ListTile, 'ホエイプロテイン').first);
    await tester.pumpAndSettle();
    expect(find.text('このミールに追加済み'), findsOneWidget);
    expect(
      find.text('30g · 116kcal · P 24g'),
      findsOneWidget,
    ); // 追加済みの行(検索結果の行は別の文字列)

    // 管理画面から削除する。
    await tester.tap(find.text('自分の食品を管理'));
    await tester.pumpAndSettle();
    expect(find.text('自分の食品の管理'), findsOneWidget);
    await tester.tap(find.byTooltip('この食品を削除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('を削除しますか'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await pumpUntilFound(tester, find.textContaining('自分の食品はまだありません'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('食品検索の入力中に予測候補が出て、タップするとその言葉で検索される', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    await openMealRecordScreen(tester, database);

    // 「鶏」と入力すると、候補が出る。
    await tester.enterText(find.byType(TextField), '鶏');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, '鶏むね'), findsOneWidget);

    // 候補をタップすると、その言葉で検索される。
    await tester.tap(find.widgetWithText(ActionChip, '鶏むね'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '鶏むね',
    );
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.textContaining('むね'),
      ),
      findsWidgets,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('マイ食事リストに入っている食品が、検索が空の時に先頭に出る', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();

    // マイ食事リスト「朝の定番」(納豆・卵)を作っておく。
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    await repo.saveMealList('朝の定番', [
      DraftItem(food: foodByCode(foods, codeNatto), quantityG: 40),
      DraftItem(food: foodByCode(foods, codeEgg), quantityG: 50),
    ]);

    await openMealRecordScreen(tester, database);

    // 検索が空の時は、リストに入っている食品が「マイ食事リストの食品」として先頭に出る(重複なし)。
    expect(find.text('マイ食事リストの食品'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'だいず 納豆類 糸引き納豆'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '鶏卵 全卵 生'), findsOneWidget);

    // 食品を入力して検索している間は、この欄は出ない(検索結果の先頭に並ぶ)。
    await tester.enterText(find.byType(TextField), '納豆');
    await tester.pumpAndSettle();
    expect(find.text('マイ食事リストの食品'), findsNothing);
    expect(find.widgetWithText(ListTile, 'だいず 納豆類 糸引き納豆'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('マイ食事リストの食品は、リストに書いた量で追加され、量を選ぶこともできる', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    // 納豆は、標準の1食分が45g。リストには、朝は40g・昼は60gと書いてある。
    final natto = foodByCode(foods, codeNatto);
    await repo.saveMealList('朝', [DraftItem(food: natto, quantityG: 40)]);
    await repo.saveMealList('昼', [DraftItem(food: natto, quantityG: 60)]);

    await openMealRecordScreen(tester, database);

    // 行には、新しいリスト(昼)の量が出る。
    expect(find.textContaining('60g(昼)'), findsOneWidget);

    // 行をタップすると、その量(60g)で下書きに入る。標準の1食分(45g)ではない。
    await tester.tap(find.widgetWithText(ListTile, 'だいず 納豆類 糸引き納豆'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('60g ·'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('60g ·'), findsOneWidget);
    expect(find.textContaining('45g ·'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('「+」から量を選ぶと、別のリストの量や標準の1食分で追加できる', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    final natto = foodByCode(foods, codeNatto); // 標準の1食分は45g
    await repo.saveMealList('朝', [DraftItem(food: natto, quantityG: 40)]);
    await repo.saveMealList('昼', [DraftItem(food: natto, quantityG: 60)]);

    await openMealRecordScreen(tester, database);

    // 「+」を押すと、リストの量(昼の60g・朝の40g)と、標準の1食分(45g)が選べる。
    await tester.tap(find.byTooltip('量を選んで追加').first);
    await tester.pumpAndSettle();
    expect(find.text('60g(昼の量)'), findsOneWidget);
    expect(find.text('40g(朝の量)'), findsOneWidget);
    expect(find.textContaining('標準の1食分'), findsOneWidget);

    // 朝の量(40g)を選ぶと、その量で下書きに入る。
    await tester.tap(find.text('40g(朝の量)'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('40g ·'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('40g ·'), findsOneWidget);
    expect(find.textContaining('60g ·'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('リストの量が標準の1食分と同じ時は、「標準の1食分」を重ねて出さない', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    final natto = foodByCode(foods, codeNatto);
    // リストの量が、標準の1食分と同じ(45g)。
    await repo.saveMealList('朝', [
      DraftItem(food: natto, quantityG: natto.food.servingG),
    ]);

    await openMealRecordScreen(tester, database);
    await tester.tap(find.byTooltip('量を選んで追加').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('の量)'), findsOneWidget);
    expect(find.textContaining('標準の1食分'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('マイ食事リストが無い時は、「マイ食事リストの食品」の欄を出さない', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    await openMealRecordScreen(tester, database);

    expect(find.text('マイ食事リストの食品'), findsNothing);
    expect(find.text('不足を補うおすすめ'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('昨日の食事をコピーすると、食品が量ごと下書きに入る(すぐには記録しない)', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();

    // 昨日の朝食(納豆40g・卵50g)と、昼食(ごはん150g)を記録しておく。
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    final y = DateTime.now().subtract(const Duration(days: 1));
    await repo.saveMeal([
      DraftItem(food: foodByCode(foods, codeNatto), quantityG: 40),
      DraftItem(food: foodByCode(foods, codeEgg), quantityG: 50),
    ], DateTime(y.year, y.month, y.day, 8));
    await repo.saveMeal([
      DraftItem(food: foodByCode(foods, codeRice), quantityG: 150),
    ], DateTime(y.year, y.month, y.day, 12, 30));

    await openMealRecordScreen(tester, database);
    expect(find.text('追加済みの食品はまだありません'), findsNothing);

    await tester.tap(find.text('昨日の食事をコピー'));
    await tester.pumpAndSettle();

    // 昨日の2回の食事が、時刻つきで並ぶ。「すべての食事を追加」もある。
    expect(find.textContaining('08:00 · 2品'), findsOneWidget);
    expect(find.textContaining('12:30 · 1品'), findsOneWidget);
    expect(find.text('昨日のすべての食事を追加'), findsOneWidget);

    // 朝食だけを追加すると、量(40g・50g)のまま、下書きに入る。
    await tester.tap(find.text('この食事を追加').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('2品を追加しました'), findsOneWidget);
    // 下書きの欄は画面の下の方にあるので、見えるところまでスクロールする。
    await tester.scrollUntilVisible(
      find.textContaining('40g ·'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('40g ·'), findsOneWidget);
    expect(find.textContaining('50g ·'), findsOneWidget);
    expect(find.textContaining('150g ·'), findsNothing); // 昼食は入っていない

    // まだ記録はされていない(今日の記録は0件のまま)。
    final today = await repo.loadDayIntake(DateTime.now());
    expect(today.meals, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('昨日の食事をすべて追加すると、2回分の食品が下書きに入る', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    final y = DateTime.now().subtract(const Duration(days: 1));
    await repo.saveMeal([
      DraftItem(food: foodByCode(foods, codeNatto), quantityG: 40),
    ], DateTime(y.year, y.month, y.day, 8));
    await repo.saveMeal([
      DraftItem(food: foodByCode(foods, codeRice), quantityG: 150),
    ], DateTime(y.year, y.month, y.day, 12, 30));

    await openMealRecordScreen(tester, database);
    await tester.tap(find.text('昨日の食事をコピー'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('昨日のすべての食事を追加'));
    await tester.pumpAndSettle();

    expect(find.textContaining('2品を追加しました'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('40g ·'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('40g ·'), findsOneWidget);
    expect(find.textContaining('150g ·'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('昨日の記録が無い時は、その旨を出して、何も追加しない', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    await openMealRecordScreen(tester, database);

    await tester.tap(find.text('昨日の食事をコピー'));
    await tester.pumpAndSettle();

    expect(find.text('昨日の記録がありません'), findsOneWidget);
    expect(find.text('この食事を追加'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('「マイリスト」タブの「追加」を押すと、リストの食品が、書いてある量のまま下書きに入る', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();
    final repo = MealRepository(database);
    final foods = await repo.loadSearchableFoods();
    // マイリスト「朝の定番」(納豆40g・卵50g)を作っておく。
    await repo.saveMealList('朝の定番', [
      DraftItem(food: foodByCode(foods, codeNatto), quantityG: 40),
      DraftItem(food: foodByCode(foods, codeEgg), quantityG: 50),
    ]);

    await openMealRecordScreen(tester, database);

    // 「マイリスト」タブを開くと、リストが出る(中身の食品名は、読み込みが終わってから出る)。
    // 検索タブは食品が長く並んで、下書きが画面の外になるので、タブを開いてから、下書きが空なことを確かめる。
    await tester.tap(find.text('マイリスト'));
    await pumpUntilFound(tester, find.text('朝の定番'));
    await pumpUntilFound(tester, find.textContaining('糸引き納豆、'));
    await tester.pumpAndSettle();
    expect(find.text('食品を追加するとここに並びます'), findsOneWidget);

    // 「追加」を押すと、リストの食品が、リストに書いた量(40g・50g)のまま下書きに入る。
    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('40g ·'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('食品を追加するとここに並びます'), findsNothing);
    expect(find.text('だいず 納豆類 糸引き納豆'), findsOneWidget);
    expect(find.textContaining('40g ·'), findsOneWidget);
    expect(find.text('鶏卵 全卵 生'), findsOneWidget);
    expect(find.textContaining('50g ·'), findsOneWidget);

    // 下書きに入ったので、「記録する」が押せる。
    final record = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '記録する'),
    );
    expect(record.onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('マイリストを作成・編集・削除できる', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final database = template.open();

    await tester.pumpWidget(FitnessApp(database: database));
    await tester.pump();
    await tester.tap(find.widgetWithText(NavigationDestination, '食事'));
    await pumpUntilFound(tester, find.text('＋ 食事を記録する'));
    await tester.scrollUntilVisible(
      find.text('＋ 食事を記録する'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('＋ 食事を記録する'));
    await pumpUntilFound(tester, find.text('マイリスト'));

    // 「マイリスト」タブ → 「リストを管理」を開く。
    await tester.tap(find.text('マイリスト'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('リストを管理'));
    await tester.pumpAndSettle();
    expect(find.text('マイリストはまだありません。\n下のボタンで作れます'), findsOneWidget);

    // 新しいリストを作る(名前を入れて作成 → そのまま編集画面が開く)。
    await tester.tap(find.text('＋ 新しいリストを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '朝の定番');
    await tester.tap(find.text('作成'));
    await tester.pumpAndSettle();
    expect(find.text('マイリストの編集'), findsOneWidget);

    // 食品を追加する(検索して選ぶ)。
    await tester.tap(find.text('＋ 食品を追加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '納豆');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'だいず 納豆類 糸引き納豆'));
    // 選ぶ画面が閉じて、編集画面に戻り、合計が出るまで待つ。
    await pumpUntilFound(tester, find.textContaining('合計'));
    await tester.pumpAndSettle();
    expect(find.textContaining('45g ·'), findsOneWidget); // 目安量(1パック45g)で入る

    // 量を変更する。
    await tester.tap(find.text('だいず 納豆類 糸引き納豆'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '90');
    await tester.tap(find.text('決定'));
    await pumpUntilFound(tester, find.textContaining('90g ·'));
    expect(find.textContaining('90g ·'), findsOneWidget);

    // 名前を変更して、完了。
    await tester.enterText(find.byType(TextField).first, '朝食セット');
    await tester.tap(find.text('完了'));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('朝食セット'));
    expect(find.text('朝食セット'), findsOneWidget);
    expect(find.text('朝の定番'), findsNothing);

    // 削除する(確認ダイアログあり)。
    await tester.tap(find.byTooltip('このリストを削除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('を削除しますか'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await pumpUntilFound(tester, find.text('マイリストはまだありません。\n下のボタンで作れます'));
    expect(find.text('朝食セット'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });

  testWidgets('基本情報を入力して保存すると、再度開いた時も値が残っている', (WidgetTester tester) async {
    final database = AppDatabase.forTesting();

    await tester.pumpWidget(FitnessApp(database: database));
    await tester.pump();

    // ホームタブの設定ボタンから基本情報画面を開く。
    await tester.tap(find.widgetWithText(NavigationDestination, 'ホーム'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '年齢'), '30');
    await tester.enterText(find.widgetWithText(TextField, '身長'), '175');
    await tester.enterText(find.widgetWithText(TextField, '体重'), '70');
    await tester.pump();

    // 入力に応じてサマリカードの目標摂取kcalが再計算されて表示されることを確認。
    expect(find.textContaining('kcal'), findsWidgets);

    await tester.tap(find.text('保存する').first);
    await tester.pumpAndSettle();
    expect(find.text('保存しました'), findsOneWidget);

    // 画面を出てから再度開き、入力した値が読み込まれることを確認する。
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '30'), findsOneWidget);
    expect(find.widgetWithText(TextField, '70'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });
}
