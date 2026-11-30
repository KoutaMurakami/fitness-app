// マイトレの画面(一覧: MyTrainingListScreen / 編集: MyTrainingListEditScreen)のウィジェットテスト。
//
// マイトレは、これまで画面を通したテストが1件も無かった。リストの作成・編集・削除と、
// 「開始」からセット記録画面に進むところまでを、ここで確かめる。
//
// アプリのコードは変えず、いまの動きを、そのまま確かめる。データベースは、ファイルを作らない
// インメモリを使う(食品データの取り込みは要らないので、速い)。
//
// 注意: 一覧・編集・種目選択の画面は、データベースの変化を監視している(StreamBuilder)。
// テストの側からデータベースへ書き込むのは、画面を開く前だけにする
// (画面の監視中に書き込むと、待ち合わせが固まるため)。画面を開いたあとの変更は、画面の操作で行う。

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/my_training_list_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

void main() {
  late AppDatabase db;
  late int benchId; // 種目「ベンチプレス」
  late int squatId; // 種目「スクワット」
  late int deadId; // 種目「デッドリフト」

  setUp(() async {
    db = AppDatabase.forTesting();
    Future<int> addExercise(String name, String bodyPart) => db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: name, bodyPart: bodyPart));
    benchId = await addExercise('ベンチプレス', '胸');
    squatId = await addExercise('スクワット', '脚');
    deadId = await addExercise('デッドリフト', '背中');
  });

  // --- テスト用のデータを作る道具(画面を開く前に使う) ---

  Future<int> addList(String name) => db
      .into(db.myTrainingLists)
      .insert(MyTrainingListsCompanion.insert(name: name));

  Future<void> addItem(
    int listId,
    int exerciseId, {
    int sets = 3,
    String reps = '8–12',
    int order = 0,
    String setType = 'ストレート',
  }) => db
      .into(db.myTrainingListItems)
      .insert(
        MyTrainingListItemsCompanion.insert(
          listId: listId,
          exerciseId: exerciseId,
          targetSets: sets,
          targetReps: reps,
          orderIndex: order,
          setType: Value(setType),
        ),
      );

  // 縦に長い画面にする(セット記録画面に、複数の種目が並んでも、全部が描かれるように)。
  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  // マイトレの一覧画面を開き、目印の文字が出るまで待つ。
  Future<void> openList(WidgetTester tester, String waitForText) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: MyTrainingListScreen(database: db),
      ),
    );
    await pumpUntilFound(tester, find.text(waitForText));
    await tester.pumpAndSettle();
  }

  // 画面を破棄してから、DBを閉じる(データベースの監視の後片付けのため、少し待つ)。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 画面での操作のあと、データベースへの保存が終わるのを待つ。
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  // データベースの中身を読む(画面がデータベースを監視している間は、runAsync の中で読む)。
  Future<T?> read<T>(WidgetTester tester, Future<T> Function() query) =>
      tester.runAsync(query);

  // 編集画面の、リスト名の入力欄の、いまの文字。
  String titleText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  // 一覧の、指定したリストの「編集」を押して、編集画面を開き、名前の読み込みが終わるまで待つ。
  Future<void> openEdit(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(OutlinedButton, '編集').first);
    await tester.pumpAndSettle();
    await pumpUntil(tester, () => titleText(tester).isNotEmpty);
    await tester.pumpAndSettle();
  }

  group('一覧', () {
    testWidgets('リストが無い時は、案内が出る', (tester) async {
      await openList(tester, 'まだマイトレリストがありません');

      expect(find.text('マイトレ'), findsOneWidget);
      expect(find.text('＋ 新しいリストを作成'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('リスト名と、種目・セット形式・「セット数 × 回数」が出る。種目が無いリストは「種目未登録」', (
      tester,
    ) async {
      final push = await addList('胸と脚の日');
      await addItem(push, benchId, sets: 3, reps: '8–12', order: 0);
      await addItem(
        push,
        squatId,
        sets: 5,
        reps: '5',
        order: 1,
        setType: 'ドロップ',
      );
      await addList('空のリスト');

      await openList(tester, '胸と脚の日');
      await pumpUntilFound(tester, find.text('5セット × 5回'));
      await tester.pumpAndSettle();

      expect(find.text('胸と脚の日'), findsOneWidget);
      expect(find.text('ベンチプレス'), findsOneWidget);
      expect(find.text('ストレート'), findsOneWidget);
      expect(find.text('3セット × 8–12回'), findsOneWidget);
      expect(find.text('スクワット'), findsOneWidget);
      expect(find.text('ドロップ'), findsOneWidget);
      expect(find.text('5セット × 5回'), findsOneWidget);
      expect(find.text('空のリスト'), findsOneWidget);
      expect(find.text('種目未登録'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('「＋ 新しいリストを作成」で、「新しいリスト」ができて、編集画面が開く', (tester) async {
      await openList(tester, 'まだマイトレリストがありません');

      await tester.tap(find.text('＋ 新しいリストを作成'));
      await tester.pumpAndSettle();
      await pumpUntil(tester, () => find.text('＋ 種目を追加').evaluate().isNotEmpty);
      await tester.pumpAndSettle();

      // 編集画面が開いて、名前の欄に「新しいリスト」が入っている。
      expect(find.text('＋ 種目を追加'), findsOneWidget);
      expect(titleText(tester), '新しいリスト');
      final lists = await read(
        tester,
        () => db.select(db.myTrainingLists).get(),
      );
      expect(lists!.map((l) => l.name), ['新しいリスト']);

      // 「完了」で一覧に戻ると、作ったリストが並ぶ。
      await tester.tap(find.text('完了'));
      await pumpUntilFound(tester, find.text('種目未登録'));
      await tester.pumpAndSettle();
      expect(find.text('マイトレ'), findsOneWidget);
      expect(find.text('新しいリスト'), findsOneWidget);
      expect(find.text('種目未登録'), findsOneWidget);

      await finish(tester);
    });
  });

  group('編集', () {
    testWidgets('名前を変えて「完了」を押すと、保存されて、一覧に戻る', (tester) async {
      await addList('A');
      await openList(tester, 'A');
      await openEdit(tester);
      expect(titleText(tester), 'A');

      await tester.enterText(find.byType(TextField), '背中の日');
      await tester.tap(find.text('完了'));
      await settle(tester);

      final lists = await read(
        tester,
        () => db.select(db.myTrainingLists).get(),
      );
      expect(lists!.single.name, '背中の日');
      // 一覧に戻って、新しい名前が出ている。
      expect(find.text('マイトレ'), findsOneWidget);
      expect(find.text('背中の日'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('「＋ 種目を追加」で種目を選ぶと、「3セット × 8–12回」で追加される', (tester) async {
      await addList('A');
      await openList(tester, 'A');
      await openEdit(tester);

      // 1つ目: ベンチプレス。
      await tester.tap(find.text('＋ 種目を追加'));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.text('ベンチプレス'));
      expect(find.text('種目を選ぶ'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'ベンチプレス'));
      await settle(tester);

      // 2つ目: スクワット。
      await tester.tap(find.text('＋ 種目を追加'));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.text('スクワット'));
      await tester.tap(find.widgetWithText(ListTile, 'スクワット'));
      await settle(tester);

      // 編集画面に、2種目が並ぶ(どちらも3セット)。
      expect(find.text('種目を選ぶ'), findsNothing);
      expect(find.text('ベンチプレス'), findsOneWidget);
      expect(find.text('スクワット'), findsOneWidget);
      expect(find.text('3セット'), findsNWidgets(2));
      // データベースには、3セット・8–12回・ストレートで、追加した順の番号で入る。
      final items = await read(
        tester,
        () => (db.select(
          db.myTrainingListItems,
        )..orderBy([(t) => OrderingTerm.asc(t.orderIndex)])).get(),
      );
      expect(items!.map((i) => i.exerciseId), [benchId, squatId]);
      expect(items.map((i) => i.orderIndex), [0, 1]);
      expect(items.map((i) => i.targetSets), [3, 3]);
      expect(items.map((i) => i.targetReps), ['8–12', '8–12']);
      expect(items.map((i) => i.setType), ['ストレート', 'ストレート']);

      await finish(tester);
    });

    testWidgets('セット数を増減できる。1セットの時は、減らすボタンが押せない', (tester) async {
      final list = await addList('A');
      await addItem(list, benchId, sets: 2);
      await openList(tester, 'A');
      await openEdit(tester);
      await pumpUntilFound(tester, find.text('2セット'));
      Future<int> savedSets() async => (await read(
        tester,
        () => db.select(db.myTrainingListItems).get(),
      ))!.single.targetSets;
      bool canRemove() =>
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.remove_circle_outline),
              )
              .onPressed !=
          null;

      expect(canRemove(), isTrue);

      // 2 → 1。1セットになると、減らすボタンは押せなくなる。
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await settle(tester);
      expect(find.text('1セット'), findsOneWidget);
      expect(canRemove(), isFalse);
      expect(await savedSets(), 1);

      // 1 → 2 → 3。
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await settle(tester);
      expect(find.text('3セット'), findsOneWidget);
      expect(canRemove(), isTrue);
      expect(await savedSets(), 3);

      await finish(tester);
    });

    testWidgets('セット形式のチップを選ぶと、保存される', (tester) async {
      final list = await addList('A');
      await addItem(list, benchId);
      await openList(tester, 'A');
      await openEdit(tester);
      await pumpUntilFound(tester, find.widgetWithText(ChoiceChip, 'ドロップ'));
      bool selected(String label) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
          .selected;

      expect(selected('ストレート'), isTrue);
      expect(selected('ドロップ'), isFalse);

      await tester.tap(find.widgetWithText(ChoiceChip, 'ドロップ'));
      await settle(tester);

      expect(selected('ドロップ'), isTrue);
      expect(selected('ストレート'), isFalse);
      final items = await read(
        tester,
        () => db.select(db.myTrainingListItems).get(),
      );
      expect(items!.single.setType, 'ドロップ');

      await finish(tester);
    });

    testWidgets('種目の削除ボタンで、その種目だけが消える', (tester) async {
      final list = await addList('A');
      await addItem(list, benchId, order: 0);
      await addItem(list, squatId, order: 1);
      await openList(tester, 'A');
      await openEdit(tester);
      await pumpUntilFound(tester, find.text('スクワット'));
      expect(find.byIcon(Icons.delete_outline), findsNWidgets(2));

      // 1つ目(ベンチプレス)を削除する。
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await settle(tester);

      expect(find.text('ベンチプレス'), findsNothing);
      expect(find.text('スクワット'), findsOneWidget);
      final items = await read(
        tester,
        () => db.select(db.myTrainingListItems).get(),
      );
      expect(items!.single.exerciseId, squatId);

      await finish(tester);
    });
  });

  group('開始', () {
    testWidgets('種目が無いリストで「開始」を押すと、案内が出て、トレーニングは始まらない', (tester) async {
      await addList('空のリスト');
      await openList(tester, '空のリスト');

      await tester.tap(find.widgetWithText(FilledButton, '開始'));
      await pumpUntilFound(tester, find.text('種目が登録されていません'));
      await tester.pumpAndSettle();

      expect(find.text('種目が登録されていません'), findsOneWidget);
      expect(find.text('● 記録中'), findsNothing);
      final sessions = await read(
        tester,
        () => db.select(db.workoutSessions).get(),
      );
      expect(sessions, isEmpty);

      await finish(tester);
    });

    testWidgets('「開始」で、記録が始まり、セット数ぶんの行が並んだセット記録画面が開く', (tester) async {
      useTallScreen(tester);
      final list = await addList('今日のメニュー');
      await addItem(
        list,
        benchId,
        sets: 3,
        reps: '6–10',
        order: 0,
        setType: 'ドロップ',
      );
      await addItem(list, squatId, sets: 2, reps: '12', order: 1);
      // 回数に数字が無い時は、初期値の10回になる。
      await addItem(
        list,
        deadId,
        sets: 1,
        reps: 'できるだけ',
        order: 2,
        setType: 'ジャイアント',
      );
      await openList(tester, '今日のメニュー');
      await pumpUntilFound(tester, find.text('3セット × 6–10回'));

      await tester.tap(find.widgetWithText(FilledButton, '開始'));
      await pumpUntilFound(tester, find.text('● 記録中'));
      await pumpUntilFound(tester, find.byType(TextField));
      await tester.pumpAndSettle();

      // セット記録画面に、3種目と、そのセット形式が並び、セット数ぶん(3+2+1=6行)の入力欄がある。
      expect(find.text('ベンチプレス'), findsOneWidget);
      expect(find.text('スクワット'), findsOneWidget);
      expect(find.text('デッドリフト'), findsOneWidget);
      expect(find.text('ドロップ セット'), findsOneWidget);
      expect(find.text('ストレート セット'), findsOneWidget);
      expect(find.text('ジャイアント セット'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(12)); // 6セット × (重量・回数)

      // データベースには、終わっていないトレーニングが1つ、種目ごとのグループとセットが入る。
      final sessions = await read(
        tester,
        () => db.select(db.workoutSessions).get(),
      );
      expect(sessions, hasLength(1));
      expect(sessions!.single.endedAt, isNull);
      final groups = await read(
        tester,
        () => (db.select(
          db.workoutSetGroups,
        )..orderBy([(t) => OrderingTerm.asc(t.orderInSession)])).get(),
      );
      expect(groups!.map((g) => g.groupType), [
        'drop_set',
        'normal',
        'giant_set',
      ]);
      expect(groups.map((g) => g.sessionId).toSet(), {sessions.single.id});
      final sets = await read(
        tester,
        () => (db.select(
          db.workoutSets,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get(),
      );
      expect(sets, hasLength(6));
      // 重量は0。回数は、「6–10」なら最初の数字の6、「12」なら12、数字が無ければ10。
      expect(sets!.map((s) => s.weightKg).toSet(), {0});
      expect(sets.map((s) => s.reps), [6, 6, 6, 12, 12, 10]);
      expect(sets.map((s) => s.exerciseId), [
        benchId,
        benchId,
        benchId,
        squatId,
        squatId,
        deadId,
      ]);

      await finish(tester);
    });
  });
}
