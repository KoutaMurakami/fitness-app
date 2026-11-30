import 'package:drift/drift.dart'
    show OrderingTerm, SimpleSelectStatement, Value;

import '../database/app_database.dart';

// --- マイトレ(よく使う種目の組み合わせ)の読み書きをまとめた層 ---
//
// 食事(MealRepository)や体重(BodyMeasurementRepository)と同じく、画面にDriftのクエリを
// 直接書かず、リストと、その中身(1種目ごとの行)の読み書きを、このクラスに集約している。
// (これまでは、マイトレの一覧画面と編集画面が、DBを直接操作していた)
//
// 「開始」でトレーニングを作る処理は、筋トレの記録の側の担当なので、ここには入れていない。

// リストの中身の1行と、その種目。一覧画面のカードで、種目名と一緒に出すために使う。
class MyTrainingItemWithExercise {
  const MyTrainingItemWithExercise({
    required this.item,
    required this.exercise,
  });

  final MyTrainingListItem item;
  final Exercise exercise;
}

class MyTrainingRepository {
  MyTrainingRepository(this.db);

  final AppDatabase db;

  // 「＋ 新しいリストを作成」で作るリストの名前。
  static const newListName = '新しいリスト';

  // 種目を追加した時の、セット数と回数の初期値。
  static const defaultTargetSets = 3;
  static const defaultTargetReps = '8–12';

  // --- リスト ---

  // リストの一覧。作成・名前の変更・削除のたびに、自動で新しい一覧が流れてくる。
  Stream<List<MyTrainingList>> watchLists() =>
      db.select(db.myTrainingLists).watch();

  // 「新しいリスト」という名前で、リストを1つ作る。作ったリストの番号を返す。
  Future<int> createList() => db
      .into(db.myTrainingLists)
      .insert(const MyTrainingListsCompanion(name: Value(newListName)));

  // リストを1つ読む。
  Future<MyTrainingList> loadList(int listId) => (db.select(
    db.myTrainingLists,
  )..where((t) => t.id.equals(listId))).getSingle();

  // リストの名前を変える。
  Future<void> renameList(int listId, String name) async {
    await (db.update(db.myTrainingLists)..where((t) => t.id.equals(listId)))
        .write(MyTrainingListsCompanion(name: Value(name)));
  }

  // --- リストの中身(1種目ごとの行) ---

  // リストの中身(並び順)。
  Future<List<MyTrainingListItem>> loadItems(int listId) =>
      _itemsOf(listId).get();

  // リストの中身(並び順)の監視。追加・変更・削除のたびに、自動で新しい一覧が流れてくる。
  Stream<List<MyTrainingListItem>> watchItems(int listId) =>
      _itemsOf(listId).watch();

  // リストの中身(並び順)を、種目と一緒に読む。
  //
  // 件数の少ないマイトレ項目では、joinを組むより
  // 「項目を取得 → 1件ずつ種目名を引く」という素直な2段クエリの方が読みやすいと判断した。
  Future<List<MyTrainingItemWithExercise>> loadItemsWithExercises(
    int listId,
  ) async {
    final items = await loadItems(listId);
    final result = <MyTrainingItemWithExercise>[];
    for (final item in items) {
      final exercise = await (db.select(
        db.exercises,
      )..where((t) => t.id.equals(item.exerciseId))).getSingle();
      result.add(MyTrainingItemWithExercise(item: item, exercise: exercise));
    }
    return result;
  }

  // 種目を、リストのいちばん後ろに追加する(3セット・8–12回)。追加した行の番号を返す。
  // 並び順の番号は、いまの一番大きい番号+1(空のリストなら0)にする。
  // (行の数にすると、途中の種目を外した後に、残っている行と番号が重なるため。
  //  食事のマイリスト(MealRepository.addMealListItem)と同じ決め方)
  Future<int> addItem(int listId, int exerciseId) async {
    final current = await (db.select(
      db.myTrainingListItems,
    )..where((t) => t.listId.equals(listId))).get();
    final nextOrder = current.isEmpty
        ? 0
        : current.map((r) => r.orderIndex).reduce((a, b) => a > b ? a : b) + 1;
    return db
        .into(db.myTrainingListItems)
        .insert(
          MyTrainingListItemsCompanion.insert(
            listId: listId,
            exerciseId: exerciseId,
            targetSets: defaultTargetSets,
            targetReps: defaultTargetReps,
            orderIndex: nextOrder,
          ),
        );
  }

  // 行のセット数・セット形式を変える。指定しなかった方は、そのまま。
  Future<void> updateItem(
    int itemId, {
    int? targetSets,
    String? setType,
  }) async {
    await (db.update(
      db.myTrainingListItems,
    )..where((t) => t.id.equals(itemId))).write(
      MyTrainingListItemsCompanion(
        targetSets: targetSets != null
            ? Value(targetSets)
            : const Value.absent(),
        setType: setType != null ? Value(setType) : const Value.absent(),
      ),
    );
  }

  // 行を1つ削除する。
  Future<void> removeItem(int itemId) async {
    await (db.delete(
      db.myTrainingListItems,
    )..where((t) => t.id.equals(itemId))).go();
  }

  SimpleSelectStatement<$MyTrainingListItemsTable, MyTrainingListItem> _itemsOf(
    int listId,
  ) {
    return db.select(db.myTrainingListItems)
      ..where((t) => t.listId.equals(listId))
      ..orderBy([(t) => OrderingTerm.asc(t.orderIndex)]);
  }
}
