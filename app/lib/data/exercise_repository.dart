import 'package:drift/drift.dart' show OrderingTerm, Value;

import '../database/app_database.dart';

// --- 種目(ベンチプレスなど)の読み書きをまとめた層 ---
//
// 食事・体重・マイトレ・筋トレの記録の担当クラスと同じく、画面にDriftのクエリを直接書かず、
// 種目の一覧・手入力の種目の追加・種目の読み込みを、このクラスに集約している。
// (これまでは、種目選択画面とマイトレの編集画面が、DBを直接操作していた)
//
// 種目の初期データ(起動時に流し込む分)は、database/exercise_seed.dart が担当する。
class ExerciseRepository {
  ExerciseRepository(this.db);

  final AppDatabase db;

  // 種目の一覧(名前の順)の監視。手入力で種目を追加すると、自動で新しい一覧が流れてくる。
  Stream<List<Exercise>> watchAllByName() {
    return (db.select(
      db.exercises,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();
  }

  // 「リストにない種目を手入力する」: 自分の種目(isCustom)として追加し、追加した種目を返す。
  Future<Exercise> addCustomExercise({
    required String name,
    required String bodyPart,
  }) async {
    final id = await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            name: name,
            bodyPart: bodyPart,
            isCustom: const Value(true),
          ),
        );
    return loadExercise(id);
  }

  // 種目を1つ読む。
  Future<Exercise> loadExercise(int id) =>
      (db.select(db.exercises)..where((t) => t.id.equals(id))).getSingle();
}
