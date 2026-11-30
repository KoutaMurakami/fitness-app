// 筋トレのホーム画面(WorkoutHomeScreen)のウィジェットテスト。
//
// この画面は、これまで「種目を選んで記録→終了→履歴に出る」の1件でしか、通して確かめていなかった
// (widget_test.dart)。履歴の表示(消費kcal・途中終了)と、中断中のトレーニングのカード
// (再開・「ここまでで終了」)、種目を選んで始めた時にできるデータを、ここで確かめる。
//
// アプリのコードは変えず、いまの動きを、そのまま確かめる。データベースは、ファイルを作らない
// インメモリを使う(食品データの取り込みは要らないので、速い)。

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/workout_home_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

void main() {
  late AppDatabase db;
  late int benchId; // 種目「ベンチプレス」
  late int squatId; // 種目「スクワット」

  setUp(() async {
    db = AppDatabase.forTesting();
    benchId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'ベンチプレス', bodyPart: '胸'));
    squatId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'スクワット', bodyPart: '脚'));
  });

  // --- テスト用のデータを作る道具(画面を開く前に使う) ---

  // トレーニングを1回分作る。終了日時が無いものは「中断中」。
  Future<int> addSession({
    required DateTime startedAt,
    DateTime? endedAt,
    String? status,
  }) => db
      .into(db.workoutSessions)
      .insert(
        WorkoutSessionsCompanion.insert(
          startedAt: startedAt,
          endedAt: Value(endedAt),
          status: Value(status),
        ),
      );

  // トレーニングに、種目1つ分のセットを作る(doneCount 件だけ完了にする)。
  Future<void> addSets(
    int sessionId,
    int exerciseId,
    int count, {
    int order = 0,
    int doneCount = 0,
  }) async {
    final groupId = await db
        .into(db.workoutSetGroups)
        .insert(
          WorkoutSetGroupsCompanion.insert(
            sessionId: sessionId,
            orderInSession: order,
          ),
        );
    for (var i = 0; i < count; i++) {
      await db
          .into(db.workoutSets)
          .insert(
            WorkoutSetsCompanion.insert(
              groupId: groupId,
              exerciseId: exerciseId,
              orderInGroup: i,
              weightKg: 60,
              reps: 8,
              isDone: Value(i < doneCount),
            ),
          );
    }
  }

  // 体重の記録を1件作る(消費kcalの計算に使われる)。
  Future<void> addWeight(double kg) => db
      .into(db.bodyMeasurements)
      .insert(
        BodyMeasurementsCompanion.insert(
          measuredAt: DateTime(2026, 11, 1),
          weightKg: kg,
        ),
      );

  // 筋トレのホーム画面を開き、履歴の読み込みが終わるまで待つ。
  Future<void> openHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: WorkoutHomeScreen(database: db),
      ),
    );
    await pumpUntil(
      tester,
      () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
    );
    await tester.pumpAndSettle();
  }

  // 画面を破棄してから、DBを閉じる。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // データベースの中身を読む(画面の操作のあとは、runAsync の中で読む)。
  Future<T?> read<T>(WidgetTester tester, Future<T> Function() query) =>
      tester.runAsync(query);

  group('履歴', () {
    testWidgets('記録が無い時は「まだ記録がありません」が出て、中断中のカードは出ない', (tester) async {
      await openHome(tester);

      expect(find.text('筋トレ'), findsOneWidget);
      expect(find.text('まだ記録がありません'), findsOneWidget);
      expect(find.textContaining('中断中'), findsNothing);

      await finish(tester);
    });

    testWidgets('種目名・日付・種目数・時間・セット数と、体重から計算した消費kcalが出る', (tester) async {
      // 11/20 10:00〜10:45(45分)。ベンチプレス2セット + スクワット1セット。体重は60kg。
      final session = await addSession(
        startedAt: DateTime(2026, 11, 20, 10, 0),
        endedAt: DateTime(2026, 11, 20, 10, 45),
        status: 'completed',
      );
      await addSets(session, benchId, 2, order: 0);
      await addSets(session, squatId, 1, order: 1);
      await addWeight(60);

      await openHome(tester);

      expect(find.text('ベンチプレス / スクワット'), findsOneWidget);
      expect(find.text('11/20 · 2種目 · 45分'), findsOneWidget);
      expect(find.text('3セット'), findsOneWidget);
      // 5.0(METs) × 60kg × 0.75時間 × 1.05 = 236.25 → 236kcal
      expect(find.text('236kcal'), findsOneWidget);
      expect(find.text('まだ記録がありません'), findsNothing);

      await finish(tester);
    });

    testWidgets('途中で終えたトレーニングには「（途中終了）」が付く。体重の記録が無ければ、消費kcalは「—」', (
      tester,
    ) async {
      final session = await addSession(
        startedAt: DateTime(2026, 11, 21, 7, 0),
        endedAt: DateTime(2026, 11, 21, 7, 30),
        status: 'aborted',
      );
      await addSets(session, squatId, 2);

      await openHome(tester);

      expect(find.text('11/21 · 1種目 · 30分（途中終了）'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('新しいトレーニングが上に並ぶ。セットが無いトレーニングは出ない', (tester) async {
      final older = await addSession(
        startedAt: DateTime(2026, 11, 20, 10, 0),
        endedAt: DateTime(2026, 11, 20, 11, 0),
        status: 'completed',
      );
      await addSets(older, benchId, 1);
      final newer = await addSession(
        startedAt: DateTime(2026, 11, 22, 10, 0),
        endedAt: DateTime(2026, 11, 22, 11, 0),
        status: 'completed',
      );
      await addSets(newer, squatId, 1);
      // セットが1つも無いトレーニング(履歴には出さない)。
      await addSession(
        startedAt: DateTime(2026, 11, 23, 10, 0),
        endedAt: DateTime(2026, 11, 23, 11, 0),
        status: 'completed',
      );

      await openHome(tester);

      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.textContaining('11/23'), findsNothing);
      final newerTop = tester.getTopLeft(find.textContaining('11/22')).dy;
      final olderTop = tester.getTopLeft(find.textContaining('11/20')).dy;
      expect(newerTop, lessThan(olderTop));

      await finish(tester);
    });
  });

  group('中断中のトレーニング', () {
    testWidgets('中断中のトレーニングがあると、カードが出る(複数なら、いちばん新しいもの)', (tester) async {
      // 古い中断中(スクワット)と、新しい中断中(ベンチプレス、2セット中1セット完了)。
      final older = await addSession(startedAt: DateTime(2026, 11, 24, 10));
      await addSets(older, squatId, 1);
      final newer = await addSession(startedAt: DateTime(2026, 11, 25, 10));
      await addSets(newer, benchId, 2, doneCount: 1);

      await openHome(tester);
      await pumpUntilFound(tester, find.text('中断中：ベンチプレス'));
      await tester.pumpAndSettle();

      expect(find.text('中断中：ベンチプレス'), findsOneWidget);
      expect(find.text('1 / 2 セット記録済み'), findsOneWidget);
      expect(find.text('中断までの記録は保存されています'), findsOneWidget);
      // 古い方は、カードにも履歴にも出ない(終わっていないので、履歴には入らない)。
      expect(find.textContaining('スクワット'), findsNothing);
      expect(find.text('まだ記録がありません'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('「ここまでで終了」で、途中終了として保存され、カードが消えて、履歴に移る', (tester) async {
      final session = await addSession(startedAt: DateTime(2026, 11, 25, 10));
      await addSets(session, benchId, 2, doneCount: 1);
      await openHome(tester);
      await pumpUntilFound(tester, find.text('中断中：ベンチプレス'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ここまでで終了'));
      await pumpUntilGone(tester, find.text('中断中：ベンチプレス'));
      await pumpUntilFound(tester, find.textContaining('（途中終了）'));
      await tester.pumpAndSettle();

      expect(find.textContaining('中断中'), findsNothing);
      expect(find.textContaining('（途中終了）'), findsOneWidget);
      final row = await read(
        tester,
        () => (db.select(
          db.workoutSessions,
        )..where((t) => t.id.equals(session))).getSingle(),
      );
      expect(row!.status, 'aborted');
      expect(row.endedAt, isNotNull);

      await finish(tester);
    });

    testWidgets('「再開する」でセット記録画面が開き、中断して戻ると、カードが残っている', (tester) async {
      final session = await addSession(startedAt: DateTime(2026, 11, 25, 10));
      await addSets(session, benchId, 2, doneCount: 1);
      await openHome(tester);
      await pumpUntilFound(tester, find.text('中断中：ベンチプレス'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('再開する'));
      await pumpUntilFound(tester, find.text('● 記録中'));
      await pumpUntilFound(tester, find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(4)); // 2セット × (重量・回数)

      // 中断して戻ると、まだ終わっていないので、カードが残っている。
      await tester.tap(find.byTooltip('中断して保存'));
      await pumpUntilFound(tester, find.text('中断中：ベンチプレス'));
      await tester.pumpAndSettle();
      expect(find.text('中断中：ベンチプレス'), findsOneWidget);
      final row = await read(
        tester,
        () => (db.select(
          db.workoutSessions,
        )..where((t) => t.id.equals(session))).getSingle(),
      );
      expect(row!.endedAt, isNull);

      await finish(tester);
    });
  });

  group('種目を選んで開始', () {
    testWidgets('種目を選ぶと、1セット(重量0・10回)のトレーニングが作られ、セット記録画面が開く', (tester) async {
      await openHome(tester);

      await tester.tap(find.text('＋ 種目を選んで記録する'));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.widgetWithText(ListTile, 'ベンチプレス'));
      await tester.tap(find.widgetWithText(ListTile, 'ベンチプレス'));
      await pumpUntilFound(tester, find.text('● 記録中'));
      await pumpUntilFound(tester, find.byType(TextField));
      await tester.pumpAndSettle();

      // セット記録画面に、ベンチプレスの1セット(重量0・10回)が出る。
      expect(find.text('ベンチプレス'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      // データベースには、終わっていないトレーニングが1つ、まとまり1つ、セット1つが入る。
      final sessions = await read(
        tester,
        () => db.select(db.workoutSessions).get(),
      );
      expect(sessions!.single.endedAt, isNull);
      final groups = await read(
        tester,
        () => db.select(db.workoutSetGroups).get(),
      );
      expect(groups!.single.sessionId, sessions.single.id);
      expect(groups.single.groupType, 'normal');
      expect(groups.single.orderInSession, 0);
      final sets = await read(tester, () => db.select(db.workoutSets).get());
      expect(sets!.single.groupId, groups.single.id);
      expect(sets.single.exerciseId, benchId);
      expect(sets.single.weightKg, 0);
      expect(sets.single.reps, 10);
      expect(sets.single.orderInGroup, 0);

      // 「トレーニングを終了」で戻ると、履歴に出る。
      await tester.tap(find.text('トレーニングを終了'));
      await pumpUntilFound(tester, find.text('1セット'));
      await tester.pumpAndSettle();
      expect(find.text('ベンチプレス'), findsOneWidget);
      expect(find.text('1セット'), findsOneWidget);

      await finish(tester);
    });
  });
}
