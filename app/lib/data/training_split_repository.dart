import 'package:drift/drift.dart' show OrderingTerm, Value;

import '../database/app_database.dart';

// 分割法の1日分(例: 「Day1 プッシュ: 胸・肩・三頭」)。
// label が null か空なら、画面で部位名をつなげた表示(例:「胸・三頭」)にする。
class SplitDayData {
  const SplitDayData({this.label, required this.parts});

  final String? label;
  final List<String> parts;
}

// 保存されている分割法(テンプレート名と、日ごとの名前・部位)。
class SavedSplit {
  const SavedSplit({required this.preset, required this.days});

  // '全身法' / '上下2分割' / 'PPL' / '4分割' / '5分割' / 'カスタム'
  final String preset;
  // 日の順番どおり。
  final List<SplitDayData> days;
}

// --- 分割法(何日で、どの日にどの部位を鍛えるか)の読み書きをまとめた層 ---
//
// 食事や筋トレの担当クラスと同じく、画面にDriftのクエリを直接書かず、このクラスに集約している。
// (これまでは、分割法の画面が、DBを直接操作していた)
//
// 分割法は、3つのテーブルに分けて保存している。
//   training_splits  … 分割法そのもの(テンプレート名)
//   split_days       … その中の1日(順番・名前)
//   split_day_parts  … その日に鍛える部位(1日に複数あるため、別のテーブル)
// どの分割法を使っているかは、基本情報(profiles)の activeSplitId で結び付けている。
class TrainingSplitRepository {
  TrainingSplitRepository(this.db);

  final AppDatabase db;

  // 基本情報に結び付いている分割法を読む。まだ設定していなければ null。
  Future<SavedSplit?> loadActiveSplit(int profileId) async {
    final profile = await (db.select(
      db.profiles,
    )..where((t) => t.id.equals(profileId))).getSingleOrNull();
    final splitId = profile?.activeSplitId;
    if (splitId == null) return null;

    final split = await (db.select(
      db.trainingSplits,
    )..where((t) => t.id.equals(splitId))).getSingleOrNull();
    if (split == null) return null;

    final dayRows =
        await (db.select(db.splitDays)
              ..where((t) => t.splitId.equals(splitId))
              ..orderBy([(t) => OrderingTerm.asc(t.orderIndex)]))
            .get();
    final days = <SplitDayData>[];
    for (final d in dayRows) {
      final partRows = await (db.select(
        db.splitDayParts,
      )..where((t) => t.splitDayId.equals(d.id))).get();
      days.add(
        SplitDayData(
          label: d.label,
          parts: partRows.map((p) => p.bodyPart).toList(),
        ),
      );
    }
    return SavedSplit(preset: split.preset, days: days);
  }

  // 分割法を保存する。
  //
  // 既存の分割法が無ければ新しく作って基本情報に結び付け、あれば中身を入れ替える
  // (差分更新ではなく、一度消して作り直す単純な方式にしている)。
  Future<void> saveSplit(
    int profileId, {
    required String preset,
    required List<SplitDayData> days,
  }) async {
    final profile = await (db.select(
      db.profiles,
    )..where((t) => t.id.equals(profileId))).getSingle();

    int splitId;
    if (profile.activeSplitId != null) {
      splitId = profile.activeSplitId!;
      await (db.update(db.trainingSplits)..where((t) => t.id.equals(splitId)))
          .write(TrainingSplitsCompanion(preset: Value(preset)));

      final oldDays = await (db.select(
        db.splitDays,
      )..where((t) => t.splitId.equals(splitId))).get();
      for (final d in oldDays) {
        await (db.delete(
          db.splitDayParts,
        )..where((t) => t.splitDayId.equals(d.id))).go();
      }
      await (db.delete(
        db.splitDays,
      )..where((t) => t.splitId.equals(splitId))).go();
    } else {
      splitId = await db
          .into(db.trainingSplits)
          .insert(TrainingSplitsCompanion.insert(preset: preset));
      await (db.update(db.profiles)..where((t) => t.id.equals(profileId)))
          .write(ProfilesCompanion(activeSplitId: Value(splitId)));
    }

    for (var i = 0; i < days.length; i++) {
      final day = days[i];
      final dayId = await db
          .into(db.splitDays)
          .insert(
            SplitDaysCompanion.insert(
              splitId: splitId,
              orderIndex: i,
              label: Value(day.label),
            ),
          );
      for (final part in day.parts) {
        await db
            .into(db.splitDayParts)
            .insert(
              SplitDayPartsCompanion.insert(splitDayId: dayId, bodyPart: part),
            );
      }
    }
  }
}
