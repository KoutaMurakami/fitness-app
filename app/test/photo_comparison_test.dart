// 進捗写真の比較(最初・前回・最新)を決める計算(photo_comparison.dart)のテスト。
//
// 画面やDBを使わず、渡したデータだけで計算する部分なので、データクラスを直接作って確かめる。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/photo_comparison.dart';
import 'package:fitness_app/data/progress_photo_repository.dart';
import 'package:fitness_app/database/app_database.dart';

ProgressPhoto photo(int id, DateTime takenAt, {String pose = photoPoseFront}) =>
    ProgressPhoto(
      id: id,
      takenAt: takenAt,
      pose: pose,
      fileName: '$id.jpg',
      note: null,
    );

BodyMeasurement weight(int id, DateTime measuredAt, double kg) =>
    BodyMeasurement(id: id, measuredAt: measuredAt, weightKg: kg);

void main() {
  group('比べる写真の決め方', () {
    test('写真が無い時・同じ向きが1枚だけの時は、比べられない', () {
      expect(buildPhotoComparison(photos: [], measurements: []), isNull);
      expect(
        buildPhotoComparison(
          photos: [photo(1, DateTime(2026, 8, 1))],
          measurements: [],
        ),
        isNull,
      );
    });

    test('最新の向きの写真が1枚だけなら、他の向きがあっても、比べられない', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1)),
          photo(2, DateTime(2026, 9, 1)),
          photo(3, DateTime(2026, 11, 1), pose: photoPoseSide),
        ],
        measurements: [],
      );

      expect(result, isNull);
    });

    test('同じ向きが2枚なら、最初と最新だけ(前回は無し)', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1)),
          photo(2, DateTime(2026, 11, 1)),
        ],
        measurements: [],
      )!;

      expect(result.first.photo.id, 1);
      expect(result.latest.photo.id, 2);
      expect(result.previous, isNull);
      expect(result.previousToLatest, isNull);
      expect(result.firstToPrevious, isNull);
    });

    test('3枚以上なら、最初=いちばん古い、前回=最新の1つ前、最新', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1)),
          photo(2, DateTime(2026, 9, 11)),
          photo(3, DateTime(2026, 10, 15)),
          photo(4, DateTime(2026, 11, 20)),
        ],
        measurements: [],
      )!;

      expect(result.first.photo.id, 1);
      expect(result.previous!.photo.id, 3);
      expect(result.latest.photo.id, 4);
    });

    test('最新と同じ向きの写真の中だけで選ぶ(他の向きは無視する)', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1), pose: photoPoseSide),
          photo(2, DateTime(2026, 8, 2)), // 正面
          photo(3, DateTime(2026, 9, 1), pose: photoPoseSide),
          photo(4, DateTime(2026, 10, 1)), // 正面
          photo(5, DateTime(2026, 11, 1), pose: photoPoseSide),
          photo(6, DateTime(2026, 11, 2)), // 正面(これが最新)
        ],
        measurements: [],
      )!;

      // 最新は正面。正面の写真(2, 4, 6)から選ぶ。
      expect(
        [
          result.first.photo.id,
          result.previous!.photo.id,
          result.latest.photo.id,
        ],
        [2, 4, 6],
      );
    });

    test('渡す順番に関係なく、日付で決まる。同じ日は、後から追加したもの(番号が大きい方)が新しい', () {
      final result = buildPhotoComparison(
        photos: [
          photo(4, DateTime(2026, 11, 20)),
          photo(1, DateTime(2026, 8, 1)),
          photo(3, DateTime(2026, 11, 20)),
          photo(2, DateTime(2026, 9, 11)),
        ],
        measurements: [],
      )!;

      expect(result.first.photo.id, 1);
      expect(result.previous!.photo.id, 3); // 同じ日の、先に追加した方
      expect(result.latest.photo.id, 4); // 同じ日の、後から追加した方
    });
  });

  group('その日の体重', () {
    final day = DateTime(2026, 8, 10);

    test('その日の記録があれば、それを使う(複数なら、いちばん遅い時刻)', () {
      final kg = weightOnOrBefore([
        weight(1, DateTime(2026, 8, 10, 7), 74.2),
        weight(2, DateTime(2026, 8, 10, 22), 73.8),
        weight(3, DateTime(2026, 8, 9, 23), 75.0),
      ], day);

      expect(kg, 73.8);
    });

    test('その日の記録が無ければ、その日より前のいちばん近い記録を使う', () {
      final kg = weightOnOrBefore([
        weight(1, DateTime(2026, 8, 1), 76.0),
        weight(2, DateTime(2026, 8, 8, 12), 75.0),
      ], day);

      expect(kg, 75.0);
    });

    test('その日より後の記録は使わない(翌日の0時ちょうども、使わない)', () {
      final kg = weightOnOrBefore([
        weight(1, DateTime(2026, 8, 11), 70.0),
        weight(2, DateTime(2026, 8, 12, 9), 69.0),
      ], day);

      expect(kg, isNull);
    });

    test('その日の終わり(23:59)の記録は、その日に含める', () {
      final kg = weightOnOrBefore([
        weight(1, DateTime(2026, 8, 10, 23, 59), 74.0),
      ], day);

      expect(kg, 74.0);
    });

    test('記録が1件も無ければ null', () {
      expect(weightOnOrBefore([], day), isNull);
    });

    test('比較の結果に、各写真の日付の時点の体重が入る', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1)),
          photo(2, DateTime(2026, 10, 1)),
          photo(3, DateTime(2026, 11, 20)),
        ],
        measurements: [
          weight(1, DateTime(2026, 8, 1, 8), 74.2),
          weight(2, DateTime(2026, 9, 20), 72.9), // 10/1 の写真は、この直前の記録を使う
          weight(3, DateTime(2026, 11, 20, 7), 72.0),
        ],
      )!;

      expect(result.first.weightKg, 74.2);
      expect(result.previous!.weightKg, 72.9);
      expect(result.latest.weightKg, 72.0);
    });
  });

  group('増減と日数', () {
    ComparisonShot shot(DateTime day, double? kg) =>
        ComparisonShot(photo: photo(1, day), weightKg: kg);

    test('体重の増減(後 − 前)と、日数', () {
      final step = ComparisonStep(
        from: shot(DateTime(2026, 8, 1), 74.2),
        to: shot(DateTime(2026, 10, 1), 72.9),
      );

      expect(step.weightDiffKg, closeTo(-1.3, 1e-9));
      expect(step.days, 61);
    });

    test('どちらかの体重が無ければ、増減は null(日数は出せる)', () {
      final step = ComparisonStep(
        from: shot(DateTime(2026, 8, 1), null),
        to: shot(DateTime(2026, 8, 31), 72.9),
      );

      expect(step.weightDiffKg, isNull);
      expect(step.days, 30);
    });

    test('同じ日なら、日数は0', () {
      final step = ComparisonStep(
        from: shot(DateTime(2026, 8, 1), 74.0),
        to: shot(DateTime(2026, 8, 1, 18), 73.9),
      );

      expect(step.days, 0);
    });

    test('3枚の間の変化: 最初→前回、前回→最新、最初→最新', () {
      final result = buildPhotoComparison(
        photos: [
          photo(1, DateTime(2026, 8, 1)),
          photo(2, DateTime(2026, 10, 1)),
          photo(3, DateTime(2026, 11, 20)),
        ],
        measurements: [
          weight(1, DateTime(2026, 8, 1), 74.2),
          weight(2, DateTime(2026, 10, 1), 72.9),
          weight(3, DateTime(2026, 11, 20), 72.0),
        ],
      )!;

      expect(result.firstToPrevious!.days, 61);
      expect(result.firstToPrevious!.weightDiffKg, closeTo(-1.3, 1e-9));
      expect(result.previousToLatest!.days, 50);
      expect(result.previousToLatest!.weightDiffKg, closeTo(-0.9, 1e-9));
      expect(result.firstToLatest.days, 111);
      expect(result.firstToLatest.weightDiffKg, closeTo(-2.2, 1e-9));
    });
  });

  group('自分で選んだ2枚の間の変化', () {
    final measurements = [
      weight(1, DateTime(2026, 8, 1, 8), 74.2),
      weight(2, DateTime(2026, 10, 1, 8), 72.9),
    ];

    test('日付の古い方が from、新しい方が to になる(渡す順番は問わない)', () {
      final older = photo(1, DateTime(2026, 8, 1));
      final newer = photo(2, DateTime(2026, 10, 1));

      for (final step in [
        buildStepBetween(a: older, b: newer, measurements: measurements),
        buildStepBetween(a: newer, b: older, measurements: measurements),
      ]) {
        expect(step.from.photo.id, 1);
        expect(step.to.photo.id, 2);
        expect(step.from.weightKg, 74.2);
        expect(step.to.weightKg, 72.9);
        expect(step.weightDiffKg, closeTo(-1.3, 1e-9));
        expect(step.days, 61);
      }
    });

    test('同じ日の2枚は、番号が小さい方(先に追加した方)が古い方', () {
      final first = photo(3, DateTime(2026, 10, 1));
      final second = photo(5, DateTime(2026, 10, 1));

      final step = buildStepBetween(
        a: second,
        b: first,
        measurements: measurements,
      );

      expect(step.from.photo.id, 3);
      expect(step.to.photo.id, 5);
      expect(step.days, 0);
    });

    test('体重の記録が無ければ、体重と増減は null(日数は出せる)', () {
      final step = buildStepBetween(
        a: photo(1, DateTime(2026, 8, 1)),
        b: photo(2, DateTime(2026, 8, 31)),
        measurements: [],
      );

      expect(step.from.weightKg, isNull);
      expect(step.weightDiffKg, isNull);
      expect(step.days, 30);
    });

    test('向きが違う写真どうしでも、計算はできる(向きの制限は画面側で行う)', () {
      final step = buildStepBetween(
        a: photo(1, DateTime(2026, 8, 1)),
        b: photo(2, DateTime(2026, 10, 1), pose: photoPoseSide),
        measurements: measurements,
      );

      expect(step.days, 61);
    });

    test('同じ写真を2回渡すと、エラーになる', () {
      final p = photo(1, DateTime(2026, 8, 1));

      expect(
        () => buildStepBetween(a: p, b: p, measurements: measurements),
        throwsArgumentError,
      );
    });
  });

  group('表示', () {
    test('体重の増減: 符号つきで、小数第1位まで。0に近ければ「±0.0kg」', () {
      expect(weightDiffLabel(-1.3), '−1.3kg');
      expect(weightDiffLabel(0.5), '+0.5kg');
      expect(weightDiffLabel(-2.2), '−2.2kg');
      expect(weightDiffLabel(0.04), '±0.0kg');
      expect(weightDiffLabel(-0.04), '±0.0kg');
    });

    test('日数', () {
      expect(daysLabel(61), '61日間');
      expect(daysLabel(1), '1日間');
      expect(daysLabel(0), '同じ日');
    });
  });
}
