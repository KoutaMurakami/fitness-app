// 体重・体脂肪率・筋肉量の記録の読み書き(BodyMeasurementRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、追加・削除・並び順・変更の監視を確かめる。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/body_measurement_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late BodyMeasurementRepository repo;

  setUp(() {
    db = AppDatabase.forTesting();
    repo = BodyMeasurementRepository(db);
  });

  tearDown(() => db.close());

  group('追加', () {
    test('体重だけを追加すると、体脂肪率と筋肉量は未入力(null)で保存される', () async {
      final id = await repo.add(
        measuredAt: DateTime(2026, 11, 1, 7, 30),
        weightKg: 62.4,
      );

      final rows = await repo.watchNewestFirst().first;
      expect(rows, hasLength(1));
      expect(rows.single.id, id);
      expect(rows.single.measuredAt, DateTime(2026, 11, 1, 7, 30));
      expect(rows.single.weightKg, 62.4);
      expect(rows.single.bodyFatPct, isNull);
      expect(rows.single.muscleMassKg, isNull);
    });

    test('体脂肪率と筋肉量を指定すると、そのまま保存される', () async {
      await repo.add(
        measuredAt: DateTime(2026, 11, 1),
        weightKg: 62.4,
        bodyFatPct: 18.5,
        muscleMassKg: 48.2,
      );

      final rows = await repo.watchNewestFirst().first;
      expect(rows.single.bodyFatPct, 18.5);
      expect(rows.single.muscleMassKg, 48.2);
    });

    test('追加するたびに、別の行の番号が返る', () async {
      final a = await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);
      final b = await repo.add(measuredAt: DateTime(2026, 11, 2), weightKg: 61);

      expect(a, isNot(b));
    });
  });

  group('一覧', () {
    test('記録が無い時は、空の一覧になる', () async {
      expect(await repo.watchNewestFirst().first, isEmpty);
    });

    test('新しい日時が先に並ぶ(追加した順ではない)', () async {
      // 追加の順番と、日時の順番を、わざと変えておく。
      await repo.add(measuredAt: DateTime(2026, 11, 2), weightKg: 61);
      await repo.add(measuredAt: DateTime(2026, 11, 3), weightKg: 62);
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);

      final rows = await repo.watchNewestFirst().first;

      expect(rows.map((r) => r.weightKg), [62, 61, 60]);
    });
  });

  group('最新の1件', () {
    test('記録が無い時は、null になる', () async {
      expect(await repo.loadLatest(), isNull);
    });

    test('記録が1件なら、その1件が返る', () async {
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);

      final latest = await repo.loadLatest();

      expect(latest?.weightKg, 60);
    });

    test('追加した順ではなく、日時がいちばん新しい記録が返る', () async {
      // 追加の順番と、日時の順番を、わざと変えておく。
      await repo.add(measuredAt: DateTime(2026, 11, 3), weightKg: 62);
      await repo.add(measuredAt: DateTime(2026, 11, 5), weightKg: 64);
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);

      final latest = await repo.loadLatest();

      expect(latest?.weightKg, 64);
      expect(latest?.measuredAt, DateTime(2026, 11, 5));
    });

    test('体脂肪率・筋肉量も、そのまま返る', () async {
      await repo.add(
        measuredAt: DateTime(2026, 11, 1),
        weightKg: 60,
        bodyFatPct: 17.5,
        muscleMassKg: 47.0,
      );

      final latest = await repo.loadLatest();

      expect(latest?.bodyFatPct, 17.5);
      expect(latest?.muscleMassKg, 47.0);
    });
  });

  group('古い順の全件', () {
    test('記録が無い時は、空の一覧になる', () async {
      expect(await repo.loadOldestFirst(), isEmpty);
    });

    test('古い日時が先に並ぶ(追加した順ではない)', () async {
      await repo.add(measuredAt: DateTime(2026, 11, 2), weightKg: 61);
      await repo.add(measuredAt: DateTime(2026, 11, 3), weightKg: 62);
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);

      final rows = await repo.loadOldestFirst();

      expect(rows.map((r) => r.weightKg), [60, 61, 62]);
    });
  });

  group('削除', () {
    test('指定した1件だけが消え、ほかの記録は残る', () async {
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);
      final target = await repo.add(
        measuredAt: DateTime(2026, 11, 2),
        weightKg: 61,
      );
      await repo.add(measuredAt: DateTime(2026, 11, 3), weightKg: 62);

      await repo.delete(target);

      final rows = await repo.watchNewestFirst().first;
      expect(rows.map((r) => r.weightKg), [62, 60]);
    });

    test('存在しない番号を指定しても、エラーにならず、記録も変わらない', () async {
      await repo.add(measuredAt: DateTime(2026, 11, 1), weightKg: 60);

      await repo.delete(9999);

      expect(await repo.watchNewestFirst().first, hasLength(1));
    });
  });

  group('変更の監視', () {
    test('追加・削除のたびに、新しい一覧が流れてくる', () async {
      final iterator = StreamIterator(repo.watchNewestFirst());

      // 最初は空の一覧。
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);

      // 追加すると、1件の一覧が流れてくる。
      final id = await repo.add(
        measuredAt: DateTime(2026, 11, 1),
        weightKg: 60,
      );
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, hasLength(1));

      // 削除すると、空の一覧が流れてくる。
      await repo.delete(id);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);

      await iterator.cancel();
    });
  });
}
