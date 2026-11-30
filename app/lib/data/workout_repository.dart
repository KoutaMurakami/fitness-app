import 'package:drift/drift.dart' show OrderingTerm, Value;

import '../database/app_database.dart';

// --- 筋トレの記録(トレーニング・セット・補助)の読み書きをまとめた層 ---
//
// 食事(MealRepository)・体重(BodyMeasurementRepository)・マイトレ(MyTrainingRepository)と
// 同じく、画面にDriftのクエリを直接書かず、筋トレの記録の読み書きを、このクラスに集約している。
// (これまでは、セット記録画面などが、DBを直接操作していた)
//
// DB上は、トレーニング(workout_sessions)→ 種目のまとまり(workout_set_groups)→
// セット(workout_sets)→ 補助(workout_set_assists)と、正規化したテーブルに分かれている。
// 画面に出しやすいよう、読み込みでは、まとまりごとに種目・セット・補助をそろえて返す。

// セット1つと、そのセットの補助(補助が無ければ null)。
class LoggedSet {
  const LoggedSet({required this.set, required this.assist});

  final WorkoutSet set;
  final WorkoutSetAssist? assist;
}

// マイトレのセット形式の呼び方(「ドロップ」など)を、DBのセット形式(drop_set など)に変える。
// 知らない呼び方は、通常のセット(normal)にする。
String groupTypeForSetType(String setType) {
  switch (setType) {
    case 'ドロップ':
      return 'drop_set';
    case 'ピラミッド':
      return 'pyramid_set';
    case 'スーパー':
      return 'super_set';
    case 'ジャイアント':
      return 'giant_set';
    default:
      return 'normal';
  }
}

// 上の逆。DBのセット形式(drop_set など)を、画面に出す呼び方(「ドロップ」など)に変える。
// 通常のセット(normal)や知らない形式は、「ストレート」にする。
String setTypeForGroupType(String groupType) {
  switch (groupType) {
    case 'drop_set':
      return 'ドロップ';
    case 'pyramid_set':
      return 'ピラミッド';
    case 'super_set':
      return 'スーパー';
    case 'giant_set':
      return 'ジャイアント';
    default:
      return 'ストレート';
  }
}

// マイトレの回数("6–10" のような範囲表記)から、最初の数値だけを取り出して、回数の初期値にする。
// 数字が無ければ10回。
int initialRepsFrom(String targetReps) {
  final repsMatch = RegExp(r'\d+').firstMatch(targetReps);
  return repsMatch != null ? int.parse(repsMatch.group(0)!) : 10;
}

// 中断中のトレーニングのカードに出す中身。セットが1つも無ければ、種目名は null。
class PausedSummary {
  const PausedSummary({
    required this.exerciseName,
    required this.done,
    required this.total,
  });

  final String? exerciseName;
  final int done; // 完了したセット数
  final int total; // 全セット数
}

// 履歴の1件(終わったトレーニングと、その種目・セット数)。
class HistorySession {
  const HistorySession({
    required this.session,
    required this.exercises,
    required this.totalSets,
  });

  final WorkoutSession session;
  final List<Exercise> exercises;
  final int totalSets;
}

// 種目のまとまり1つと、その種目・セット(並び順)。
class LoggedGroup {
  const LoggedGroup({
    required this.group,
    required this.exercise,
    required this.sets,
  });

  final WorkoutSetGroup group;
  final Exercise exercise;
  final List<LoggedSet> sets;
}

class WorkoutRepository {
  WorkoutRepository(this.db);

  final AppDatabase db;

  // トレーニングの中身を、種目のまとまりの順に読む。セットは並び順、補助つき。
  // セットが1つも無いまとまりは、飛ばす(種目が決められないため)。
  Future<List<LoggedGroup>> loadSessionGroups(int sessionId) async {
    final groupRows =
        await (db.select(db.workoutSetGroups)
              ..where((t) => t.sessionId.equals(sessionId))
              ..orderBy([(t) => OrderingTerm.asc(t.orderInSession)]))
            .get();

    final result = <LoggedGroup>[];
    for (final g in groupRows) {
      final setRows =
          await (db.select(db.workoutSets)
                ..where((t) => t.groupId.equals(g.id))
                ..orderBy([(t) => OrderingTerm.asc(t.orderInGroup)]))
              .get();
      if (setRows.isEmpty) continue;

      final exercise = await (db.select(
        db.exercises,
      )..where((t) => t.id.equals(setRows.first.exerciseId))).getSingle();

      final sets = <LoggedSet>[];
      for (final row in setRows) {
        final assistRows = await (db.select(
          db.workoutSetAssists,
        )..where((t) => t.setId.equals(row.id))).get();
        sets.add(
          LoggedSet(
            set: row,
            assist: assistRows.isEmpty ? null : assistRows.first,
          ),
        );
      }

      result.add(LoggedGroup(group: g, exercise: exercise, sets: sets));
    }
    return result;
  }

  // 同じ種目をやった、このトレーニング以外で一番新しいトレーニングのセットを、並び順で読む。
  // (「前回同種目との比較表示」要件のための処理。docs/requirements-fitness-app.md 2.1)
  //
  // Driftのjoin構文を使わず、2〜3段のシンプルなクエリを順番に投げる形にしている。
  // ホビー規模の個人アプリでは記録件数が多くないため、素直な書き方を優先した。
  Future<List<WorkoutSet>> loadPreviousSets({
    required int exerciseId,
    required int excludeSessionId,
  }) async {
    final allSetsForExercise = await (db.select(
      db.workoutSets,
    )..where((t) => t.exerciseId.equals(exerciseId))).get();
    if (allSetsForExercise.isEmpty) return [];

    final groupIds = allSetsForExercise.map((s) => s.groupId).toSet();
    final groups = await (db.select(
      db.workoutSetGroups,
    )..where((t) => t.id.isIn(groupIds))).get();
    final groupById = {for (final g in groups) g.id: g};

    final sessionIds = groups.map((g) => g.sessionId).toSet()
      ..remove(excludeSessionId);
    if (sessionIds.isEmpty) return [];

    final sessions =
        await (db.select(db.workoutSessions)
              ..where((t) => t.id.isIn(sessionIds))
              ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
            .get();
    if (sessions.isEmpty) return [];
    final latestSessionId = sessions.first.id;

    final latestGroupIds = groupIds.where(
      (id) => groupById[id]?.sessionId == latestSessionId,
    );

    final previousSets =
        allSetsForExercise
            .where((s) => latestGroupIds.contains(s.groupId))
            .toList()
          ..sort((a, b) => a.orderInGroup.compareTo(b.orderInGroup));
    return previousSets;
  }

  // セットの重量・回数・完了を保存する(セット記録は1セットごとに即保存)。
  Future<void> updateSet(
    int setId, {
    required double weightKg,
    required int reps,
    required bool isDone,
  }) async {
    await (db.update(db.workoutSets)..where((t) => t.id.equals(setId))).write(
      WorkoutSetsCompanion(
        weightKg: Value(weightKg),
        reps: Value(reps),
        isDone: Value(isDone),
      ),
    );
  }

  // セットを1つ追加する(未完了)。追加したセットの番号を返す。
  Future<int> addSet({
    required int groupId,
    required int exerciseId,
    required int orderInGroup,
    required double weightKg,
    required int reps,
  }) {
    return db
        .into(db.workoutSets)
        .insert(
          WorkoutSetsCompanion.insert(
            groupId: groupId,
            exerciseId: exerciseId,
            orderInGroup: orderInGroup,
            weightKg: weightKg,
            reps: reps,
          ),
        );
  }

  // 種目のまとまりのセット形式(normal / drop_set など)を保存する。
  Future<void> updateGroupType(int groupId, String groupType) async {
    await (db.update(db.workoutSetGroups)..where((t) => t.id.equals(groupId)))
        .write(WorkoutSetGroupsCompanion(groupType: Value(groupType)));
  }

  // 補助(フォーストレップ)を保存して、保存した行を返す。
  // そのセットに補助がまだ無ければ追加し、あれば(existingAssistId)上書きする。
  // メモが空なら、「メモなし」(null)として保存する。
  Future<WorkoutSetAssist> saveAssist({
    required int setId,
    int? existingAssistId,
    required String scope,
    required int assistedReps,
    required String assistedBy,
    required String memo,
  }) async {
    final memoValue = Value(memo.isEmpty ? null : memo);
    if (existingAssistId != null) {
      await (db.update(
        db.workoutSetAssists,
      )..where((t) => t.id.equals(existingAssistId))).write(
        WorkoutSetAssistsCompanion(
          scope: Value(scope),
          assistedReps: Value(assistedReps),
          assistedBy: Value(assistedBy),
          memo: memoValue,
        ),
      );
      return (db.select(
        db.workoutSetAssists,
      )..where((t) => t.id.equals(existingAssistId))).getSingle();
    }

    final id = await db
        .into(db.workoutSetAssists)
        .insert(
          WorkoutSetAssistsCompanion.insert(
            setId: setId,
            scope: scope,
            assistedReps: Value(assistedReps),
            assistedBy: assistedBy,
            memo: memoValue,
          ),
        );
    return (db.select(
      db.workoutSetAssists,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  // 補助を削除する(「補助なしに戻す」)。
  Future<void> deleteAssist(int assistId) async {
    await (db.delete(
      db.workoutSetAssists,
    )..where((t) => t.id.equals(assistId))).go();
  }

  // トレーニングを「最後までやり切った」として終える(終了日時と 'completed' を保存する)。
  Future<void> completeSession(int sessionId) async {
    await (db.update(
      db.workoutSessions,
    )..where((t) => t.id.equals(sessionId))).write(
      WorkoutSessionsCompanion(
        endedAt: Value(DateTime.now()),
        status: const Value('completed'),
      ),
    );
  }

  // トレーニングを「途中で終えた」として終える(終了日時と 'aborted' を保存する)。
  // 筋トレのホームの、中断中のカードの「ここまでで終了」で使う。
  Future<void> abortSession(int sessionId) async {
    await (db.update(
      db.workoutSessions,
    )..where((t) => t.id.equals(sessionId))).write(
      WorkoutSessionsCompanion(
        endedAt: Value(DateTime.now()),
        status: const Value('aborted'),
      ),
    );
  }

  // --- 開始 ---

  // 種目を1つ選んで、トレーニングを始める。まとまり1つと、1セット(重量0・10回)を作る。
  // 作ったトレーニングの番号を返す。
  Future<int> startSessionWithExercise(int exerciseId) async {
    final sessionId = await db
        .into(db.workoutSessions)
        .insert(WorkoutSessionsCompanion.insert(startedAt: DateTime.now()));
    final groupId = await db
        .into(db.workoutSetGroups)
        .insert(
          WorkoutSetGroupsCompanion.insert(
            sessionId: sessionId,
            orderInSession: 0,
          ),
        );
    await db
        .into(db.workoutSets)
        .insert(
          WorkoutSetsCompanion.insert(
            groupId: groupId,
            exerciseId: exerciseId,
            orderInGroup: 0,
            weightKg: 0,
            reps: 10,
          ),
        );
    return sessionId;
  }

  // マイトレのリストの中身から、トレーニングを始める。作ったトレーニングの番号を返す。
  // 種目ごとに、リストのセット形式でまとまりを作り、セット数ぶんのセット(重量0・回数は初期値)を作る。
  // 「よく使う種目構成を、毎回入力し直さずワンタップで開始できる」というマイトレリストの
  // 目的(docs/requirements-fitness-app.md 2.1)を実現する部分。
  Future<int> startSessionFromMyTraining(List<MyTrainingListItem> items) async {
    final sessionId = await db
        .into(db.workoutSessions)
        .insert(WorkoutSessionsCompanion.insert(startedAt: DateTime.now()));

    var orderInSession = 0;
    for (final item in items) {
      final groupId = await db
          .into(db.workoutSetGroups)
          .insert(
            WorkoutSetGroupsCompanion.insert(
              sessionId: sessionId,
              groupType: Value(groupTypeForSetType(item.setType)),
              orderInSession: orderInSession++,
            ),
          );

      final initialReps = initialRepsFrom(item.targetReps);
      for (var i = 0; i < item.targetSets; i++) {
        await db
            .into(db.workoutSets)
            .insert(
              WorkoutSetsCompanion.insert(
                groupId: groupId,
                exerciseId: item.exerciseId,
                orderInGroup: i,
                weightKg: 0,
                reps: initialReps,
              ),
            );
      }
    }
    return sessionId;
  }

  // --- 筋トレのホーム ---

  // 中断中のトレーニング(終了日時が無いもの)のうち、いちばん新しく始めたもの。無ければ null。
  Future<WorkoutSession?> findPausedSession() async {
    final rows =
        await (db.select(db.workoutSessions)
              ..where((t) => t.endedAt.isNull())
              ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.first;
  }

  // 中断中のトレーニングのカードに出す中身(最初のセットの種目名・完了したセット数・全セット数)。
  Future<PausedSummary> loadPausedSummary(int sessionId) async {
    final groups = await (db.select(
      db.workoutSetGroups,
    )..where((t) => t.sessionId.equals(sessionId))).get();
    final groupIds = groups.map((g) => g.id).toSet();
    final sets = groupIds.isEmpty
        ? <WorkoutSet>[]
        : await (db.select(
            db.workoutSets,
          )..where((t) => t.groupId.isIn(groupIds))).get();
    final exerciseName = sets.isEmpty
        ? null
        : (await (db.select(
                db.exercises,
              )..where((t) => t.id.equals(sets.first.exerciseId))).getSingle())
              .name;
    return PausedSummary(
      exerciseName: exerciseName,
      done: sets.where((s) => s.isDone).length,
      total: sets.length,
    );
  }

  // 履歴: 終わったトレーニングを、新しく始めた順に(最大 limit 件)、種目・セット数と一緒に読む。
  // まとまり・セットが1つも無いトレーニングは飛ばす。
  Future<List<HistorySession>> loadHistory({int limit = 30}) async {
    final sessions =
        await (db.select(db.workoutSessions)
              ..where((t) => t.endedAt.isNotNull())
              ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
              ..limit(limit))
            .get();

    final result = <HistorySession>[];
    for (final session in sessions) {
      final groups = await (db.select(
        db.workoutSetGroups,
      )..where((t) => t.sessionId.equals(session.id))).get();
      final groupIds = groups.map((g) => g.id).toSet();
      if (groupIds.isEmpty) continue;

      final sets = await (db.select(
        db.workoutSets,
      )..where((t) => t.groupId.isIn(groupIds))).get();
      if (sets.isEmpty) continue;

      final exerciseIds = sets.map((s) => s.exerciseId).toSet();
      final exercises = await (db.select(
        db.exercises,
      )..where((t) => t.id.isIn(exerciseIds))).get();

      result.add(
        HistorySession(
          session: session,
          exercises: exercises,
          totalSets: sets.length,
        ),
      );
    }
    return result;
  }
}
