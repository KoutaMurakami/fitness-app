// セット記録画面(WorkoutLoggingScreen)のウィジェットテスト。
//
// この画面は、これまで「種目を選んで、トレーニングを終了すると、履歴に残る」の1件でしか、
// 通して確かめていなかった(widget_test.dart)。セットの入力・完了・追加・形式の変更・レストタイマー・
// 補助(フォーストレップ)・終了と中断は、ここで確かめる。
//
// アプリのコードは変えず、いまの動きを、そのまま確かめる。データベースは、ファイルを作らない
// インメモリを使う(食品データの取り込みは要らないので、速い)。

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/workout_logging_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

void main() {
  late AppDatabase db;
  late int benchId; // 種目「ベンチプレス」の番号

  setUp(() async {
    db = AppDatabase.forTesting();
    benchId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'ベンチプレス', bodyPart: '胸'));
  });

  // --- テスト用のデータを作る道具 ---

  // トレーニング(セッション)を1回分作る。
  Future<int> addSession({
    DateTime? startedAt,
    DateTime? endedAt,
    String? status,
  }) => db
      .into(db.workoutSessions)
      .insert(
        WorkoutSessionsCompanion.insert(
          startedAt: startedAt ?? DateTime(2026, 11, 20, 10),
          endedAt: Value(endedAt),
          status: Value(status),
        ),
      );

  // セッションに、種目1つ分のセット(重量kg, 回数)を作る。作ったセットの番号の一覧を返す。
  Future<List<int>> addSets(
    int sessionId,
    List<(double, int)> sets, {
    String groupType = 'normal',
  }) async {
    final groupId = await db
        .into(db.workoutSetGroups)
        .insert(
          WorkoutSetGroupsCompanion.insert(
            sessionId: sessionId,
            groupType: Value(groupType),
            orderInSession: 0,
          ),
        );
    final ids = <int>[];
    for (var i = 0; i < sets.length; i++) {
      ids.add(
        await db
            .into(db.workoutSets)
            .insert(
              WorkoutSetsCompanion.insert(
                groupId: groupId,
                exerciseId: benchId,
                orderInGroup: i,
                weightKg: sets[i].$1,
                reps: sets[i].$2,
              ),
            ),
      );
    }
    return ids;
  }

  // 「記録画面を開く」ボタンの画面から、セット記録画面を開く。
  // (終了・中断で、前の画面に戻ることを確かめられるよう、最初の画面の上に重ねて開く)
  Future<void> openLogging(WidgetTester tester, int sessionId) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WorkoutLoggingScreen(
                      database: db,
                      sessionId: sessionId,
                    ),
                  ),
                ),
                child: const Text('記録画面を開く'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('記録画面を開く'));
    await pumpUntilFound(tester, find.text('ベンチプレス'));
    await tester.pumpAndSettle();
  }

  // 画面を破棄してから、DBを閉じる。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 画面の入力欄(上から順に、1セット目の重量・回数、2セット目の重量・回数…)の、いまの文字。
  String fieldText(WidgetTester tester, int index) => tester
      .widget<TextField>(find.byType(TextField).at(index))
      .controller!
      .text;

  // 画面での操作のあと、データベースへの保存が終わるのを待つ。
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  group('開いた時の表示', () {
    testWidgets('種目名と、セットごとの重量・回数が出る', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8), (62.5, 6)]);

      await openLogging(tester, sessionId);

      expect(find.text('● 記録中'), findsOneWidget);
      expect(find.text('ベンチプレス'), findsOneWidget);
      // 入力欄は、1セット目の重量・回数、2セット目の重量・回数の順。整数は「.0」を付けずに出る。
      expect(find.byType(TextField), findsNWidgets(4));
      expect(fieldText(tester, 0), '60');
      expect(fieldText(tester, 1), '8');
      expect(fieldText(tester, 2), '62.5');
      expect(fieldText(tester, 3), '6');
      expect(find.text('ストレート セット'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('保存してあるセット形式(ピラミッド)が、そのまま出る', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)], groupType: 'pyramid_set');

      await openLogging(tester, sessionId);

      expect(find.text('ピラミッド セット'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('同じ種目の前回の記録が出る。前回より重いセットには「↑」、軽いセットには「↓」が付く', (tester) async {
      // 前回(別のトレーニング): 55kg×8、55kg×6。
      final previous = await addSession(
        startedAt: DateTime(2026, 11, 10, 10),
        endedAt: DateTime(2026, 11, 10, 11),
        status: 'completed',
      );
      await addSets(previous, [(55, 8), (55, 6)]);
      // 今回: 60kg(前回より重い)、50kg(前回より軽い)、3セット目は前回に対応する行が無い。
      final current = await addSession();
      await addSets(current, [(60, 8), (50, 8), (50, 8)]);

      await openLogging(tester, current);

      expect(find.text('↑55×8'), findsOneWidget); // 1セット目: 重い → ↑
      expect(find.text('↓55×6'), findsOneWidget); // 2セット目: 軽い → ↓
      expect(find.text('—'), findsOneWidget); // 3セット目: 前回なし

      await finish(tester);
    });
  });

  group('前回との重量の比較の印(↑・↓)', () {
    // 前回(別のトレーニング)は55kg×8。今回は、最初の重量を指定して開く。
    Future<int> openWithPrevious55(
      WidgetTester tester,
      double currentKg,
    ) async {
      final previous = await addSession(
        startedAt: DateTime(2026, 11, 10, 10),
        endedAt: DateTime(2026, 11, 10, 11),
        status: 'completed',
      );
      await addSets(previous, [(55, 8)]);
      final current = await addSession();
      await addSets(current, [(currentKg, 8)]);
      await openLogging(tester, current);
      return current;
    }

    // 前回の表示の文字の色。
    Color? markColor(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    testWidgets('重量を入力した直後に、印が切り替わる(重い→↑、軽い→↓、同じ→なし)', (tester) async {
      await openWithPrevious55(tester, 50); // 開いた時は、前回より軽い
      expect(find.text('↓55×8'), findsOneWidget);

      // 前回(55kg)より重くすると、その場で「↑」になる(ほかの操作は要らない)。
      await tester.enterText(find.byType(TextField).at(0), '60');
      await tester.pump();
      expect(find.text('↑55×8'), findsOneWidget);
      expect(find.text('↓55×8'), findsNothing);

      // 前回と同じ重量にすると、印が消える。
      await tester.enterText(find.byType(TextField).at(0), '55');
      await tester.pump();
      expect(find.text('55×8'), findsOneWidget);

      // 前回より軽くすると、「↓」になる。
      await tester.enterText(find.byType(TextField).at(0), '40');
      await tester.pump();
      expect(find.text('↓55×8'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('「↑」は深緑、「↓」はテラコッタ、印なしは灰色で出る', (tester) async {
      await openWithPrevious55(tester, 60);
      expect(markColor(tester, '↑55×8'), AppColors.primary);

      await tester.enterText(find.byType(TextField).at(0), '40');
      await tester.pump();
      expect(markColor(tester, '↓55×8'), AppColors.meal);

      await tester.enterText(find.byType(TextField).at(0), '55');
      await tester.pump();
      expect(markColor(tester, '55×8'), AppColors.textTertiary);

      await finish(tester);
    });

    testWidgets('重量が0・未入力の時は、「↓」を出さない', (tester) async {
      // マイトレから始めた直後のように、重量が0のセットを開く。
      await openWithPrevious55(tester, 0);
      expect(find.text('55×8'), findsOneWidget);
      expect(find.text('↓55×8'), findsNothing);

      // 入力して「↓」になったあとで、欄を空にすると、また印が消える。
      await tester.enterText(find.byType(TextField).at(0), '40');
      await tester.pump();
      expect(find.text('↓55×8'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '');
      await tester.pump();
      expect(find.text('55×8'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('前回の記録が無いセットは、重量を入力しても、印は出ない', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)]);
      await openLogging(tester, sessionId);
      expect(find.text('—'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), '100');
      await tester.pump();

      expect(find.text('—'), findsOneWidget);
      expect(find.textContaining('↑'), findsNothing);
      expect(find.textContaining('↓'), findsNothing);

      await finish(tester);
    });
  });

  group('入力と保存', () {
    testWidgets('重量と回数を変えると、データベースに保存される', (tester) async {
      final sessionId = await addSession();
      final ids = await addSets(sessionId, [(60, 8), (60, 8)]);
      await openLogging(tester, sessionId);

      await tester.enterText(find.byType(TextField).at(0), '65');
      await settle(tester);
      await tester.enterText(find.byType(TextField).at(1), '10');
      await settle(tester);

      final rows = await db.select(db.workoutSets).get();
      final first = rows.firstWhere((r) => r.id == ids[0]);
      final second = rows.firstWhere((r) => r.id == ids[1]);
      expect(first.weightKg, 65);
      expect(first.reps, 10);
      // 触っていない2セット目は、そのまま。
      expect(second.weightKg, 60);
      expect(second.reps, 8);

      await finish(tester);
    });

    testWidgets('完了ボタンで、完了と未完了が切り替わり、保存される', (tester) async {
      final sessionId = await addSession();
      final ids = await addSets(sessionId, [(60, 8), (60, 8)]);
      await openLogging(tester, sessionId);
      Future<bool> isDone(int id) async => (await (db.select(
        db.workoutSets,
      )..where((t) => t.id.equals(id))).getSingle()).isDone;

      expect(find.byIcon(Icons.check_circle), findsNothing);

      // 1セット目を完了にする。
      await tester.tap(find.byIcon(Icons.check_circle_outline).first);
      await settle(tester);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(await isDone(ids[0]), isTrue);
      expect(await isDone(ids[1]), isFalse);

      // もう一度押すと、未完了に戻る。
      await tester.tap(find.byIcon(Icons.check_circle).first);
      await settle(tester);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(await isDone(ids[0]), isFalse);

      await finish(tester);
    });

    testWidgets('「＋ セットを追加」で、直前のセットと同じ値の行が増え、保存される', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8), (62.5, 6)]);
      await openLogging(tester, sessionId);
      expect(find.byType(TextField), findsNWidgets(4));

      await tester.tap(find.text('＋ セットを追加'));
      await settle(tester);

      // 画面に、3セット目が増え、直前(2セット目)と同じ値が入っている。
      expect(find.byType(TextField), findsNWidgets(6));
      expect(fieldText(tester, 4), '62.5');
      expect(fieldText(tester, 5), '6');
      // データベースにも、3行目が入る(未完了)。
      final rows = await (db.select(
        db.workoutSets,
      )..orderBy([(t) => OrderingTerm.asc(t.orderInGroup)])).get();
      expect(rows, hasLength(3));
      expect(rows.last.orderInGroup, 2);
      expect(rows.last.weightKg, 62.5);
      expect(rows.last.reps, 6);
      expect(rows.last.isDone, isFalse);

      await finish(tester);
    });

    testWidgets('セット形式を変えると、データベースに保存される', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)]);
      await openLogging(tester, sessionId);

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ドロップ セット').last);
      await settle(tester);

      expect(find.text('ドロップ セット'), findsOneWidget);
      final groups = await db.select(db.workoutSetGroups).get();
      expect(groups.single.groupType, 'drop_set');

      await finish(tester);
    });
  });

  group('レストタイマー', () {
    testWidgets('「休憩」を押すと残り時間が出て、時間が減る。「スキップ」で消える', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8), (60, 8)]);
      await openLogging(tester, sessionId);
      expect(find.textContaining('残り'), findsNothing);

      await tester.tap(find.text('休憩').first);
      await tester.pump();
      expect(find.text('残り 1:30'), findsOneWidget);
      // 休憩中のセットは、ボタンの文字が、残りの秒数になる。
      expect(find.text('90'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('残り 1:29'), findsOneWidget);

      await tester.tap(find.text('スキップ'));
      await tester.pump();
      expect(find.textContaining('残り'), findsNothing);
      expect(find.text('休憩'), findsNWidgets(2)); // 2セットとも、元の「休憩」に戻る

      await finish(tester);
    });

    testWidgets('「レスト」のスイッチを切ると、「休憩」ボタンが出なくなる', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8), (60, 8)]);
      await openLogging(tester, sessionId);
      expect(find.text('休憩'), findsNWidgets(2));

      await tester.tap(find.byType(Switch));
      await tester.pump();

      expect(find.text('休憩'), findsNothing);

      await finish(tester);
    });
  });

  group('補助(フォーストレップ)', () {
    testWidgets('補助を保存すると、行の下に出る。「補助なしに戻す」で消える', (tester) async {
      final sessionId = await addSession();
      final ids = await addSets(sessionId, [(60, 8), (60, 8)]);
      await openLogging(tester, sessionId);

      // 1セット目の番号を押すと、補助のシートが開く。
      await tester.tap(find.widgetWithText(CircleAvatar, '1'));
      await tester.pumpAndSettle();
      expect(find.text('フォーストレップ（補助レップ）'), findsOneWidget);

      // 補助してもらった回数を2回にして、補助した人を「トレーナー」にして、保存する。
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      await tester.tap(find.text('トレーナー'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);

      expect(find.text('補助 +2回 · トレーナー'), findsOneWidget);
      var assists = await db.select(db.workoutSetAssists).get();
      expect(assists, hasLength(1));
      expect(assists.single.setId, ids[0]);
      expect(assists.single.scope, 'part');
      expect(assists.single.assistedReps, 2);
      expect(assists.single.assistedBy, 'trainer');

      // もう一度開いて「補助なしに戻す」と、行の表示も、データベースの記録も消える。
      await tester.tap(find.widgetWithText(CircleAvatar, '1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('補助なしに戻す'));
      await settle(tester);

      expect(find.textContaining('補助 +'), findsNothing);
      assists = await db.select(db.workoutSetAssists).get();
      expect(assists, isEmpty);

      await finish(tester);
    });

    testWidgets('「セット全体を補助」で保存すると、回数ぶん全部が補助として入る', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)]);
      await openLogging(tester, sessionId);

      await tester.tap(find.widgetWithText(CircleAvatar, '1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('セット全体を補助'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);

      // 初期の補助した人は「パートナー」。
      expect(find.text('セット全体を補助 · パートナー'), findsOneWidget);
      final assists = await db.select(db.workoutSetAssists).get();
      expect(assists.single.scope, 'full');
      expect(assists.single.assistedReps, 8);
      expect(assists.single.assistedBy, 'partner');

      await finish(tester);
    });
  });

  group('終了と中断', () {
    testWidgets('「トレーニングを終了」で、終了日時と「完了」が保存され、前の画面に戻る', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)]);
      await openLogging(tester, sessionId);

      await tester.tap(find.text('トレーニングを終了'));
      await settle(tester);

      final session = await (db.select(
        db.workoutSessions,
      )..where((t) => t.id.equals(sessionId))).getSingle();
      expect(session.status, 'completed');
      expect(session.endedAt, isNotNull);
      expect(find.text('記録画面を開く'), findsOneWidget);
      expect(find.text('● 記録中'), findsNothing);

      await finish(tester);
    });

    testWidgets('「中断して保存」(戻る)では、終了日時は入らず、前の画面に戻る', (tester) async {
      final sessionId = await addSession();
      await addSets(sessionId, [(60, 8)]);
      await openLogging(tester, sessionId);

      await tester.tap(find.byTooltip('中断して保存'));
      await settle(tester);

      final session = await (db.select(
        db.workoutSessions,
      )..where((t) => t.id.equals(sessionId))).getSingle();
      expect(session.endedAt, isNull);
      expect(session.status, isNull);
      expect(find.text('記録画面を開く'), findsOneWidget);

      await finish(tester);
    });
  });
}
