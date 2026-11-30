// 筋トレの記録の読み書き(WorkoutRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、トレーニングの中身の読み込み・
// 前回の記録の探し方・セットや補助の保存・終了を確かめる。

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/workout_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late WorkoutRepository repo;
  late int benchId;
  late int squatId;

  setUp(() async {
    db = AppDatabase.forTesting();
    repo = WorkoutRepository(db);
    benchId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'ベンチプレス', bodyPart: '胸'));
    squatId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'スクワット', bodyPart: '脚'));
  });

  tearDown(() => db.close());

  // --- テスト用のデータを作る道具 ---

  Future<int> addSession(DateTime startedAt) => db
      .into(db.workoutSessions)
      .insert(WorkoutSessionsCompanion.insert(startedAt: startedAt));

  Future<int> addGroup(
    int sessionId,
    int order, {
    String groupType = 'normal',
  }) => db
      .into(db.workoutSetGroups)
      .insert(
        WorkoutSetGroupsCompanion.insert(
          sessionId: sessionId,
          orderInSession: order,
          groupType: Value(groupType),
        ),
      );

  Future<int> addSetRow(
    int groupId,
    int exerciseId,
    int order,
    double kg,
    int reps,
  ) => db
      .into(db.workoutSets)
      .insert(
        WorkoutSetsCompanion.insert(
          groupId: groupId,
          exerciseId: exerciseId,
          orderInGroup: order,
          weightKg: kg,
          reps: reps,
        ),
      );

  Future<WorkoutSet> setById(int id) =>
      (db.select(db.workoutSets)..where((t) => t.id.equals(id))).getSingle();

  group('トレーニングの中身の読み込み', () {
    test('まとまりの順に、種目・セット(並び順)をそろえて読む。補助も、そのセットに付く', () async {
      final session = await addSession(DateTime(2026, 11, 20));
      // 並び順の番号と、作った順を、わざと変えておく。
      final squatGroup = await addGroup(session, 1);
      final benchGroup = await addGroup(session, 0, groupType: 'drop_set');
      await addSetRow(squatGroup, squatId, 0, 100, 5);
      await addSetRow(benchGroup, benchId, 1, 55, 10);
      final firstBench = await addSetRow(benchGroup, benchId, 0, 60, 8);
      await db
          .into(db.workoutSetAssists)
          .insert(
            WorkoutSetAssistsCompanion.insert(
              setId: firstBench,
              scope: 'part',
              assistedBy: 'partner',
              assistedReps: const Value(2),
            ),
          );

      final groups = await repo.loadSessionGroups(session);

      expect(groups.map((g) => g.exercise.name), ['ベンチプレス', 'スクワット']);
      expect(groups.first.group.groupType, 'drop_set');
      // ベンチプレスのセットは、並び順(60kg → 55kg)。補助は1セット目にだけ付く。
      expect(groups.first.sets.map((s) => s.set.weightKg), [60, 55]);
      expect(groups.first.sets.first.assist?.assistedReps, 2);
      expect(groups.first.sets.last.assist, isNull);
      expect(groups.last.sets.single.set.weightKg, 100);
    });

    test('セットが無いまとまりは飛ばす。ほかのトレーニングの中身は混ざらない', () async {
      final session = await addSession(DateTime(2026, 11, 20));
      await addGroup(session, 0); // セットが無いまとまり
      final g = await addGroup(session, 1);
      await addSetRow(g, benchId, 0, 60, 8);
      final other = await addSession(DateTime(2026, 11, 21));
      final og = await addGroup(other, 0);
      await addSetRow(og, squatId, 0, 100, 5);

      final groups = await repo.loadSessionGroups(session);

      expect(groups, hasLength(1));
      expect(groups.single.exercise.name, 'ベンチプレス');
    });
  });

  group('前回の記録', () {
    test('同じ種目の、今回以外でいちばん新しいトレーニングのセットを、並び順で返す', () async {
      // 古い前回(11/1)と、新しい前回(11/10)。
      final older = await addSession(DateTime(2026, 11, 1));
      await addSetRow(await addGroup(older, 0), benchId, 0, 40, 10);
      final newer = await addSession(DateTime(2026, 11, 10));
      final ng = await addGroup(newer, 0);
      await addSetRow(ng, benchId, 1, 55, 6);
      await addSetRow(ng, benchId, 0, 55, 8);
      // 今回(11/20)。今回の分は、前回として扱わない。
      final current = await addSession(DateTime(2026, 11, 20));
      await addSetRow(await addGroup(current, 0), benchId, 0, 60, 8);

      final previous = await repo.loadPreviousSets(
        exerciseId: benchId,
        excludeSessionId: current,
      );

      expect(previous.map((s) => '${s.weightKg}×${s.reps}'), [
        '55.0×8',
        '55.0×6',
      ]);
    });

    test('前回が無い時(今回が初めて・別の種目しか無い)は、空の一覧', () async {
      final other = await addSession(DateTime(2026, 11, 10));
      await addSetRow(await addGroup(other, 0), squatId, 0, 100, 5);
      final current = await addSession(DateTime(2026, 11, 20));
      await addSetRow(await addGroup(current, 0), benchId, 0, 60, 8);

      expect(
        await repo.loadPreviousSets(
          exerciseId: benchId,
          excludeSessionId: current,
        ),
        isEmpty,
      );
    });
  });

  group('セットの保存', () {
    test('重量・回数・完了を保存する', () async {
      final session = await addSession(DateTime(2026, 11, 20));
      final setId = await addSetRow(
        await addGroup(session, 0),
        benchId,
        0,
        60,
        8,
      );

      await repo.updateSet(setId, weightKg: 62.5, reps: 6, isDone: true);

      final row = await setById(setId);
      expect(row.weightKg, 62.5);
      expect(row.reps, 6);
      expect(row.isDone, isTrue);
    });

    test('セットを追加すると、未完了で入り、番号が返る', () async {
      final session = await addSession(DateTime(2026, 11, 20));
      final groupId = await addGroup(session, 0);
      await addSetRow(groupId, benchId, 0, 60, 8);

      final newId = await repo.addSet(
        groupId: groupId,
        exerciseId: benchId,
        orderInGroup: 1,
        weightKg: 60,
        reps: 8,
      );

      final row = await setById(newId);
      expect(row.groupId, groupId);
      expect(row.orderInGroup, 1);
      expect(row.weightKg, 60);
      expect(row.reps, 8);
      expect(row.isDone, isFalse);
    });

    test('セット形式を保存する', () async {
      final session = await addSession(DateTime(2026, 11, 20));
      final groupId = await addGroup(session, 0);

      await repo.updateGroupType(groupId, 'pyramid_set');

      final group = await (db.select(
        db.workoutSetGroups,
      )..where((t) => t.id.equals(groupId))).getSingle();
      expect(group.groupType, 'pyramid_set');
    });
  });

  group('補助', () {
    Future<int> oneSet() async {
      final session = await addSession(DateTime(2026, 11, 20));
      return addSetRow(await addGroup(session, 0), benchId, 0, 60, 8);
    }

    test('初めて保存すると追加される。メモが空なら「メモなし」(null)', () async {
      final setId = await oneSet();

      final saved = await repo.saveAssist(
        setId: setId,
        scope: 'part',
        assistedReps: 2,
        assistedBy: 'trainer',
        memo: '',
      );

      expect(saved.setId, setId);
      expect(saved.scope, 'part');
      expect(saved.assistedReps, 2);
      expect(saved.assistedBy, 'trainer');
      expect(saved.memo, isNull);
      expect(await db.select(db.workoutSetAssists).get(), hasLength(1));
    });

    test('すでにある補助は、上書きされる(行は増えない)', () async {
      final setId = await oneSet();
      final first = await repo.saveAssist(
        setId: setId,
        scope: 'part',
        assistedReps: 2,
        assistedBy: 'partner',
        memo: '',
      );

      final updated = await repo.saveAssist(
        setId: setId,
        existingAssistId: first.id,
        scope: 'full',
        assistedReps: 8,
        assistedBy: 'self',
        memo: '最後きつい',
      );

      expect(updated.id, first.id);
      expect(updated.scope, 'full');
      expect(updated.assistedReps, 8);
      expect(updated.assistedBy, 'self');
      expect(updated.memo, '最後きつい');
      expect(await db.select(db.workoutSetAssists).get(), hasLength(1));
    });

    test('削除すると、消える', () async {
      final setId = await oneSet();
      final saved = await repo.saveAssist(
        setId: setId,
        scope: 'part',
        assistedReps: 1,
        assistedBy: 'partner',
        memo: '',
      );

      await repo.deleteAssist(saved.id);

      expect(await db.select(db.workoutSetAssists).get(), isEmpty);
    });
  });

  group('開始', () {
    test('種目を選んで始めると、まとまり1つと、1セット(重量0・10回)ができる', () async {
      final sessionId = await repo.startSessionWithExercise(benchId);

      final session = await (db.select(
        db.workoutSessions,
      )..where((t) => t.id.equals(sessionId))).getSingle();
      expect(session.endedAt, isNull);
      final groups = await repo.loadSessionGroups(sessionId);
      expect(groups, hasLength(1));
      expect(groups.single.group.groupType, 'normal');
      expect(groups.single.group.orderInSession, 0);
      expect(groups.single.exercise.name, 'ベンチプレス');
      expect(groups.single.sets.single.set.weightKg, 0);
      expect(groups.single.sets.single.set.reps, 10);
    });

    test('マイトレのリストから始めると、種目ごとのまとまりと、セット数ぶんのセットができる', () async {
      // リストの中身を、直接作る(マイトレの担当クラスは使わない)。
      final listId = await db
          .into(db.myTrainingLists)
          .insert(MyTrainingListsCompanion.insert(name: 'A'));
      Future<MyTrainingListItem> item(
        int exerciseId,
        int sets,
        String reps,
        int order,
        String setType,
      ) async {
        final id = await db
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
        return (db.select(
          db.myTrainingListItems,
        )..where((t) => t.id.equals(id))).getSingle();
      }

      final items = [
        await item(benchId, 3, '6–10', 0, 'ドロップ'),
        await item(squatId, 2, 'できるだけ', 1, 'ストレート'),
      ];

      final sessionId = await repo.startSessionFromMyTraining(items);

      final groups = await repo.loadSessionGroups(sessionId);
      expect(groups.map((g) => g.exercise.name), ['ベンチプレス', 'スクワット']);
      expect(groups.map((g) => g.group.groupType), ['drop_set', 'normal']);
      // 回数の初期値は、「6–10」なら6、数字が無ければ10。重量は0。
      expect(groups.first.sets.map((s) => s.set.reps), [6, 6, 6]);
      expect(groups.last.sets.map((s) => s.set.reps), [10, 10]);
      expect(groups.expand((g) => g.sets).map((s) => s.set.weightKg).toSet(), {
        0,
      });
    });

    test('セット形式の呼び方の変換: 知らない呼び方は normal', () {
      expect(groupTypeForSetType('ドロップ'), 'drop_set');
      expect(groupTypeForSetType('ピラミッド'), 'pyramid_set');
      expect(groupTypeForSetType('スーパー'), 'super_set');
      expect(groupTypeForSetType('ジャイアント'), 'giant_set');
      expect(groupTypeForSetType('ストレート'), 'normal');
      expect(groupTypeForSetType('なにか'), 'normal');
    });

    test('セット形式の逆の変換: 知らない形式は「ストレート」。呼び方に戻すと、元に戻る', () {
      expect(setTypeForGroupType('drop_set'), 'ドロップ');
      expect(setTypeForGroupType('pyramid_set'), 'ピラミッド');
      expect(setTypeForGroupType('super_set'), 'スーパー');
      expect(setTypeForGroupType('giant_set'), 'ジャイアント');
      expect(setTypeForGroupType('normal'), 'ストレート');
      expect(setTypeForGroupType('なにか'), 'ストレート');
      for (final setType in ['ストレート', 'ドロップ', 'ピラミッド', 'スーパー', 'ジャイアント']) {
        expect(setTypeForGroupType(groupTypeForSetType(setType)), setType);
      }
    });

    test('回数の初期値の読み取り: 最初の数字。数字が無ければ10', () {
      expect(initialRepsFrom('6–10'), 6);
      expect(initialRepsFrom('12'), 12);
      expect(initialRepsFrom('8–12回'), 8);
      expect(initialRepsFrom('できるだけ'), 10);
      expect(initialRepsFrom(''), 10);
    });
  });

  group('筋トレのホーム', () {
    test('中断中のトレーニングが無ければ null。あれば、いちばん新しく始めたもの', () async {
      expect(await repo.findPausedSession(), isNull);

      final ended = await addSession(DateTime(2026, 11, 26));
      await repo.completeSession(ended);
      final older = await addSession(DateTime(2026, 11, 24));
      final newer = await addSession(DateTime(2026, 11, 25));

      final paused = await repo.findPausedSession();
      expect(paused?.id, newer);
      expect(paused?.id, isNot(older));
    });

    test('中断中のカードの中身: 最初のセットの種目名・完了したセット数・全セット数', () async {
      final session = await addSession(DateTime(2026, 11, 25));
      final g = await addGroup(session, 0);
      final first = await addSetRow(g, benchId, 0, 60, 8);
      await addSetRow(g, benchId, 1, 60, 8);
      await repo.updateSet(first, weightKg: 60, reps: 8, isDone: true);

      final summary = await repo.loadPausedSummary(session);

      expect(summary.exerciseName, 'ベンチプレス');
      expect(summary.done, 1);
      expect(summary.total, 2);
    });

    test('セットが1つも無い中断中のトレーニングは、種目名が null で、0 / 0', () async {
      final session = await addSession(DateTime(2026, 11, 25));

      final summary = await repo.loadPausedSummary(session);

      expect(summary.exerciseName, isNull);
      expect(summary.done, 0);
      expect(summary.total, 0);
    });

    test('「ここまでで終了」で、終了日時と「途中終了」が保存される', () async {
      final session = await addSession(DateTime(2026, 11, 25));

      await repo.abortSession(session);

      final row = await (db.select(
        db.workoutSessions,
      )..where((t) => t.id.equals(session))).getSingle();
      expect(row.endedAt, isNotNull);
      expect(row.status, 'aborted');
    });

    test('履歴: 終わったトレーニングだけを新しい順に。セットが無いものは飛ばす', () async {
      final older = await addSession(DateTime(2026, 11, 20));
      final og = await addGroup(older, 0);
      await addSetRow(og, benchId, 0, 60, 8);
      await addSetRow(og, benchId, 1, 60, 8);
      await repo.completeSession(older);
      final newer = await addSession(DateTime(2026, 11, 22));
      final ng = await addGroup(newer, 0);
      await addSetRow(ng, squatId, 0, 100, 5);
      await repo.abortSession(newer);
      // セットが無い終わったトレーニングと、中断中のトレーニングは、履歴に出ない。
      final empty = await addSession(DateTime(2026, 11, 23));
      await repo.completeSession(empty);
      final paused = await addSession(DateTime(2026, 11, 24));
      await addSetRow(await addGroup(paused, 0), benchId, 0, 60, 8);

      final history = await repo.loadHistory();

      expect(history.map((h) => h.session.id), [newer, older]);
      expect(history.first.exercises.map((e) => e.name), ['スクワット']);
      expect(history.first.totalSets, 1);
      expect(history.last.exercises.map((e) => e.name), ['ベンチプレス']);
      expect(history.last.totalSets, 2);
    });

    test('履歴は、指定した件数までしか読まない', () async {
      for (var day = 1; day <= 3; day++) {
        final s = await addSession(DateTime(2026, 11, day));
        await addSetRow(await addGroup(s, 0), benchId, 0, 60, 8);
        await repo.completeSession(s);
      }

      expect(await repo.loadHistory(limit: 2), hasLength(2));
      expect(await repo.loadHistory(), hasLength(3));
    });
  });

  group('終了', () {
    test('終了すると、終了日時と「完了」が保存される', () async {
      final session = await addSession(DateTime(2026, 11, 20));

      await repo.completeSession(session);

      final row = await (db.select(
        db.workoutSessions,
      )..where((t) => t.id.equals(session))).getSingle();
      expect(row.endedAt, isNotNull);
      expect(row.status, 'completed');
    });
  });
}
