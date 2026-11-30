// 種目の読み書き(ExerciseRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、一覧の並び・手入力の種目の追加・
// 種目の読み込みを確かめる。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/exercise_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late ExerciseRepository repo;

  setUp(() {
    db = AppDatabase.forTesting();
    repo = ExerciseRepository(db);
  });

  tearDown(() => db.close());

  Future<int> add(String name, String bodyPart) => db
      .into(db.exercises)
      .insert(ExercisesCompanion.insert(name: name, bodyPart: bodyPart));

  test('一覧は、名前の順に並ぶ(作った順ではない)', () async {
    await add('ベンチプレス', '胸');
    await add('スクワット', '脚');
    await add('デッドリフト', '背中');

    final list = await repo.watchAllByName().first;

    expect(list.map((e) => e.name), ['スクワット', 'デッドリフト', 'ベンチプレス']);
  });

  test('手入力の種目を追加すると、自分の種目として保存され、追加した種目が返る', () async {
    final added = await repo.addCustomExercise(
      name: 'ブルガリアンスクワット',
      bodyPart: '脚',
    );

    expect(added.name, 'ブルガリアンスクワット');
    expect(added.bodyPart, '脚');
    expect(added.isCustom, isTrue);
    expect((await repo.loadExercise(added.id)).name, 'ブルガリアンスクワット');
  });

  test('初期データ(手入力ではない)の種目は、自分の種目として扱わない', () async {
    final id = await add('ベンチプレス', '胸');

    final exercise = await repo.loadExercise(id);

    expect(exercise.name, 'ベンチプレス');
    expect(exercise.isCustom, isFalse);
  });

  test('一覧の監視: 手入力で追加するたびに、新しい一覧が流れてくる', () async {
    await add('ベンチプレス', '胸');
    final iterator = StreamIterator(repo.watchAllByName());

    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current.map((e) => e.name), ['ベンチプレス']);

    await repo.addCustomExercise(name: 'アームカール', bodyPart: '腕');
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current.map((e) => e.name), ['アームカール', 'ベンチプレス']);

    await iterator.cancel();
  });
}
