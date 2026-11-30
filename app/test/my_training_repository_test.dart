// マイトレの読み書き(MyTrainingRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、リストと中身の読み書きを確かめる。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/my_training_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late MyTrainingRepository repo;
  late int benchId;
  late int squatId;

  setUp(() async {
    db = AppDatabase.forTesting();
    repo = MyTrainingRepository(db);
    benchId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'ベンチプレス', bodyPart: '胸'));
    squatId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'スクワット', bodyPart: '脚'));
  });

  tearDown(() => db.close());

  // 並び順の番号を指定して、行を直接作る(並び順のテスト用)。
  Future<int> insertItem(int listId, int exerciseId, int order) => db
      .into(db.myTrainingListItems)
      .insert(
        MyTrainingListItemsCompanion.insert(
          listId: listId,
          exerciseId: exerciseId,
          targetSets: 3,
          targetReps: '8–12',
          orderIndex: order,
        ),
      );

  group('リスト', () {
    test('作成すると「新しいリスト」という名前のリストができ、番号が返る', () async {
      final id = await repo.createList();

      final list = await repo.loadList(id);
      expect(list.name, '新しいリスト');
      expect((await repo.watchLists().first).map((l) => l.id), [id]);
    });

    test('名前を変えると、保存される', () async {
      final id = await repo.createList();

      await repo.renameList(id, '胸の日');

      expect((await repo.loadList(id)).name, '胸の日');
    });

    test('リストの一覧の監視: 作成するたびに、新しい一覧が流れてくる', () async {
      final iterator = StreamIterator(repo.watchLists());

      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);

      await repo.createList();
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, hasLength(1));

      await iterator.cancel();
    });
  });

  group('中身', () {
    test('種目を追加すると、3セット・8–12回・ストレートで、いちばん後ろに入る', () async {
      final listId = await repo.createList();

      await repo.addItem(listId, benchId);
      await repo.addItem(listId, squatId);

      final items = await repo.loadItems(listId);
      expect(items.map((i) => i.exerciseId), [benchId, squatId]);
      expect(items.map((i) => i.orderIndex), [0, 1]);
      expect(items.map((i) => i.targetSets), [3, 3]);
      expect(items.map((i) => i.targetReps), ['8–12', '8–12']);
      expect(items.map((i) => i.setType), ['ストレート', 'ストレート']);
    });

    test('中身は、並び順の番号の順に並ぶ。ほかのリストの行は混ざらない', () async {
      final listId = await repo.createList();
      final other = await repo.createList();
      // 並び順の番号と、作った順を、わざと変えておく。
      await insertItem(listId, squatId, 1);
      await insertItem(listId, benchId, 0);
      await insertItem(other, benchId, 0);

      final items = await repo.loadItems(listId);
      expect(items.map((i) => i.exerciseId), [benchId, squatId]);
      expect((await repo.watchItems(listId).first).map((i) => i.exerciseId), [
        benchId,
        squatId,
      ]);
    });

    test('種目と一緒に読むと、並び順で、種目名も分かる', () async {
      final listId = await repo.createList();
      await insertItem(listId, squatId, 1);
      await insertItem(listId, benchId, 0);

      final rows = await repo.loadItemsWithExercises(listId);

      expect(rows.map((r) => r.exercise.name), ['ベンチプレス', 'スクワット']);
      expect(rows.map((r) => r.item.orderIndex), [0, 1]);
    });

    test('中身が無いリストは、空の一覧になる', () async {
      final listId = await repo.createList();

      expect(await repo.loadItems(listId), isEmpty);
      expect(await repo.loadItemsWithExercises(listId), isEmpty);
    });

    test('セット数だけを変えると、セット形式はそのまま', () async {
      final listId = await repo.createList();
      final itemId = await repo.addItem(listId, benchId);

      await repo.updateItem(itemId, targetSets: 5);

      final item = (await repo.loadItems(listId)).single;
      expect(item.targetSets, 5);
      expect(item.setType, 'ストレート');
    });

    test('セット形式だけを変えると、セット数はそのまま', () async {
      final listId = await repo.createList();
      final itemId = await repo.addItem(listId, benchId);

      await repo.updateItem(itemId, setType: 'ドロップ');

      final item = (await repo.loadItems(listId)).single;
      expect(item.setType, 'ドロップ');
      expect(item.targetSets, 3);
    });

    test('削除すると、その行だけが消える', () async {
      final listId = await repo.createList();
      final first = await repo.addItem(listId, benchId);
      await repo.addItem(listId, squatId);

      await repo.removeItem(first);

      final items = await repo.loadItems(listId);
      expect(items.map((i) => i.exerciseId), [squatId]);
    });

    test('途中の種目を外した後に追加しても、並び順の番号が重ならず、いちばん後ろに入る', () async {
      final deadliftId = await db
          .into(db.exercises)
          .insert(ExercisesCompanion.insert(name: 'デッドリフト', bodyPart: '背中'));
      final listId = await repo.createList();
      final first = await repo.addItem(listId, benchId); // 0
      await repo.addItem(listId, squatId); // 1
      await repo.addItem(listId, deadliftId); // 2

      // 先頭を外してから、もう1つ足す(行は2つに減っているが、番号は 2 の次にする)。
      await repo.removeItem(first);
      await repo.addItem(listId, benchId);

      final items = await repo.loadItems(listId);
      expect(items.map((i) => i.orderIndex), [1, 2, 3]);
      expect(items.map((i) => i.exerciseId), [squatId, deadliftId, benchId]);
    });

    test('中身の監視: 追加・削除のたびに、新しい一覧が流れてくる', () async {
      final listId = await repo.createList();
      final iterator = StreamIterator(repo.watchItems(listId));

      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);

      final itemId = await repo.addItem(listId, benchId);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, hasLength(1));

      await repo.removeItem(itemId);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);

      await iterator.cancel();
    });
  });
}
