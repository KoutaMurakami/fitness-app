import '../database/app_database.dart';

// --- 進捗写真の比較(最初・前回・最新)を決める計算 ---
//
// 画面に出す「どの写真を比べるか」と「その時の体重・体重の増減・日数」を、
// 写真の一覧と体重の記録から割り出す。画面やDBには依存しない(渡されたデータだけで計算する)ので、
// 単体でテストできる。画面は、この結果を並べて見せるだけにする。
//
// 比べる写真の決め方:
//   - 基準は、いちばん新しい写真(日付が新しい順。同じ日なら、後から追加したもの)。
//   - 向き(正面/横/背中)が違う写真を比べても意味が無いので、最新の写真と同じ向きの写真の中から選ぶ。
//   - 最初 = その向きでいちばん古い写真、前回 = 最新の1つ前の写真。
//   - 同じ向きの写真が1枚しか無ければ、比べられない(null)。2枚なら、前回は無し(最初と最新だけ)。

// 比べる写真1枚と、その写真の日付の時点の体重。
class ComparisonShot {
  const ComparisonShot({required this.photo, required this.weightKg});

  final ProgressPhoto photo;

  // 体重(kg)。体重の記録が無い時は null。
  final double? weightKg;
}

// 2枚の写真の間の変化(古い方 → 新しい方)。
class ComparisonStep {
  const ComparisonStep({required this.from, required this.to});

  final ComparisonShot from;
  final ComparisonShot to;

  // 2枚の間の日数(日付の差。同じ日なら0)。
  int get days =>
      _dayOnly(to.photo.takenAt)
          .difference(_dayOnly(from.photo.takenAt))
          .inDays;

  // 体重の増減(kg。増えたら正、減ったら負)。どちらかの体重が無い時は null。
  double? get weightDiffKg {
    final a = from.weightKg;
    final b = to.weightKg;
    if (a == null || b == null) return null;
    return b - a;
  }
}

// 最初・前回・最新の3枚(前回が無い場合もある)。
class PhotoComparison {
  const PhotoComparison({
    required this.first,
    required this.previous,
    required this.latest,
  });

  final ComparisonShot first;

  // 最新の1つ前。同じ向きの写真が2枚しか無い時は null。
  final ComparisonShot? previous;

  final ComparisonShot latest;

  // 最初 → 最新。
  ComparisonStep get firstToLatest => ComparisonStep(from: first, to: latest);

  // 前回 → 最新。前回が無い時は null。
  ComparisonStep? get previousToLatest {
    final p = previous;
    return p == null ? null : ComparisonStep(from: p, to: latest);
  }

  // 最初 → 前回。前回が無い時は null。
  ComparisonStep? get firstToPrevious {
    final p = previous;
    return p == null ? null : ComparisonStep(from: first, to: p);
  }
}

// 写真の一覧(並び順は問わない)と体重の記録(並び順は問わない)から、比較する写真を決める。
// 比べられない時(最新と同じ向きの写真が2枚未満)は null。
PhotoComparison? buildPhotoComparison({
  required List<ProgressPhoto> photos,
  required List<BodyMeasurement> measurements,
}) {
  if (photos.isEmpty) return null;

  // 古い順に並べる(同じ日は、追加した順)。
  final sorted = [...photos]..sort(_byDateThenId);
  final latestPhoto = sorted.last;
  final samePose = [
    for (final p in sorted)
      if (p.pose == latestPhoto.pose) p,
  ];
  if (samePose.length < 2) return null;

  ComparisonShot shot(ProgressPhoto p) => _shotOf(p, measurements);

  return PhotoComparison(
    first: shot(samePose.first),
    // 2枚の時は、最初と最新が前回を兼ねるので、前回は無しにする。
    previous: samePose.length >= 3 ? shot(samePose[samePose.length - 2]) : null,
    latest: shot(samePose.last),
  );
}

// 自分で選んだ2枚の間の変化。日付の古い方を from、新しい方を to にする
// (渡す順番は問わない。同じ日なら、番号が小さい方=先に追加した方を古い方とする)。
// 同じ写真を2回渡した時は、比べる意味が無いので、エラーにする。
ComparisonStep buildStepBetween({
  required ProgressPhoto a,
  required ProgressPhoto b,
  required List<BodyMeasurement> measurements,
}) {
  if (a.id == b.id) {
    throw ArgumentError('同じ写真どうしは、比べられません');
  }
  final aIsOlder = _byDateThenId(a, b) < 0;
  return ComparisonStep(
    from: _shotOf(aIsOlder ? a : b, measurements),
    to: _shotOf(aIsOlder ? b : a, measurements),
  );
}

// 写真1枚と、その日付の時点の体重。
ComparisonShot _shotOf(ProgressPhoto p, List<BodyMeasurement> measurements) =>
    ComparisonShot(
      photo: p,
      weightKg: weightOnOrBefore(measurements, p.takenAt),
    );

// 指定した日の体重。その日の記録があれば(複数なら、いちばん遅い時刻のもの)それを、
// 無ければ、その日より前のいちばん近い記録を返す。その日より後の記録は使わない。
// 記録が1件も無ければ null。
double? weightOnOrBefore(List<BodyMeasurement> measurements, DateTime day) {
  // その日の終わり(=翌日の0時)。記録の日時は端末のローカル時間なので、境目も同じローカル時間で作る
  // (UTCで作ると、日本では9時間ずれて、翌日の朝の記録を「その日」に入れてしまう)。
  final end = DateTime(day.year, day.month, day.day + 1);

  BodyMeasurement? best;
  for (final m in measurements) {
    if (!m.measuredAt.isBefore(end)) continue; // その日より後は使わない
    if (best == null ||
        m.measuredAt.isAfter(best.measuredAt) ||
        (m.measuredAt == best.measuredAt && m.id > best.id)) {
      best = m;
    }
  }
  return best?.weightKg;
}

// 体重の増減の表示(例: 「−1.3kg」「+0.5kg」)。小数第1位で丸めて、0なら「±0.0kg」。
String weightDiffLabel(double diffKg) {
  final rounded = double.parse(diffKg.toStringAsFixed(1));
  if (rounded == 0) return '±0.0kg';
  final sign = rounded < 0 ? '−' : '+';
  return '$sign${rounded.abs().toStringAsFixed(1)}kg';
}

// 日数の表示(例: 「61日間」)。同じ日なら「同じ日」。
String daysLabel(int days) => days == 0 ? '同じ日' : '$days日間';

int _byDateThenId(ProgressPhoto a, ProgressPhoto b) {
  final byDate = a.takenAt.compareTo(b.takenAt);
  return byDate != 0 ? byDate : a.id.compareTo(b.id);
}

// 時刻を切り捨てた、日付だけの値。日数の計算が、夏時間などで1日ずれないように、UTCにそろえる。
DateTime _dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);
