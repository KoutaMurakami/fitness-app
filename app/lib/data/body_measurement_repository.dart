import 'package:drift/drift.dart' show OrderingTerm, Value;

import '../database/app_database.dart';

// --- 体重・体脂肪率・筋肉量の記録の読み書きをまとめた層 ---
//
// 食事(MealRepository)や進捗写真(ProgressPhotoRepository)と同じく、画面にDriftのクエリを
// 直接書かず、追加・削除・一覧の取得を、このクラスに集約している。
// (これまでは、体重画面が、DBを直接操作していた)
class BodyMeasurementRepository {
  BodyMeasurementRepository(this.db);

  final AppDatabase db;

  // 記録を1件追加する。追加した行の番号(id)を返す。
  //
  // 体脂肪率・筋肉量は任意項目なので、省くと null のまま保存する。
  // Driftが自動生成した companion クラス(BodyMeasurementsCompanion)で1行分のデータを組み立て、
  // into().insert() でテーブルに追加する。Value(...) で包むのは「この値を明示的に指定する」という
  // 意味(nullを渡すのと「指定しない」を区別するためのDrift独自の仕組み)。
  Future<int> add({
    required DateTime measuredAt,
    required double weightKg,
    double? bodyFatPct,
    double? muscleMassKg,
  }) {
    return db
        .into(db.bodyMeasurements)
        .insert(
          BodyMeasurementsCompanion.insert(
            measuredAt: measuredAt,
            weightKg: weightKg,
            bodyFatPct: Value(bodyFatPct),
            muscleMassKg: Value(muscleMassKg),
          ),
        );
  }

  // 記録を1件削除する。その番号の記録が無くても、エラーにはしない。
  Future<void> delete(int id) async {
    await (db.delete(db.bodyMeasurements)..where((t) => t.id.equals(id))).go();
  }

  // 記録の一覧(新しい日時が先)。
  // watch() が返すのは「変更を監視できるStream」で、追加・削除のたびに、Driftが自動で
  // 新しい一覧を流してくれる。
  Stream<List<BodyMeasurement>> watchNewestFirst() {
    return (db.select(
      db.bodyMeasurements,
    )..orderBy([(t) => OrderingTerm.desc(t.measuredAt)])).watch();
  }

  // いちばん新しい記録を1件。記録が1件も無ければ null。
  // 基本情報や目標摂取量の計算で「体重が未入力なら、最新の記録で補う」時や、
  // 筋トレの消費kcalの計算に使う。
  Future<BodyMeasurement?> loadLatest() {
    return (db.select(db.bodyMeasurements)
          ..orderBy([(t) => OrderingTerm.desc(t.measuredAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  // 記録の全件(古い日時が先)。体重の推移のグラフなど、時間の流れで並べたい時に使う。
  Future<List<BodyMeasurement>> loadOldestFirst() {
    return (db.select(
      db.bodyMeasurements,
    )..orderBy([(t) => OrderingTerm.asc(t.measuredAt)])).get();
  }
}
