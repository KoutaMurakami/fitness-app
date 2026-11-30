import 'package:drift/drift.dart' show Value;

import '../database/app_database.dart';

// --- 基本情報(性別・年齢・身長・体重・目標など)の保存をまとめた層 ---
//
// 食事や筋トレの担当クラスと同じく、画面にDriftのクエリを直接書かず、このクラスに集約している。
// (これまでは、基本情報の画面が、DBを直接操作していた)
//
// 基本情報を読む処理(1件も無ければ作る)は、ホーム・食事タブなど複数の画面から使うため、
// もともとデータベースの部品(AppDatabase.loadOrCreateProfile)の中にまとまっている。
// ここには、基本情報の画面の「保存する」だけを持たせている。
class ProfileRepository {
  ProfileRepository(this.db);

  final AppDatabase db;

  // 基本情報の画面で入力した内容を保存する。
  //
  // 未入力の項目(null)は、未入力のまま保存する(前の値は残さない)。
  // 使っている分割法(activeSplitId)は、分割法の画面で決めるので、ここでは変えない。
  Future<void> saveBasicInfo(
    int profileId, {
    required String sex,
    required int? age,
    required double? heightCm,
    required double? weightKg,
    required double? targetWeightKg,
    required double? bodyFatPct,
    required String activityLevel,
    required String goal,
    required String experienceLevel,
    required int weeklyFreq,
    required bool maintenanceManual,
    required double? maintenanceKcalManual,
  }) async {
    await (db.update(db.profiles)..where((t) => t.id.equals(profileId))).write(
      ProfilesCompanion(
        sex: Value(sex),
        age: Value(age),
        heightCm: Value(heightCm),
        weightKg: Value(weightKg),
        targetWeightKg: Value(targetWeightKg),
        bodyFatPct: Value(bodyFatPct),
        activityLevel: Value(activityLevel),
        goal: Value(goal),
        experienceLevel: Value(experienceLevel),
        weeklyFreq: Value(weeklyFreq),
        maintenanceManual: Value(maintenanceManual),
        maintenanceKcalManual: Value(maintenanceKcalManual),
      ),
    );
  }
}
