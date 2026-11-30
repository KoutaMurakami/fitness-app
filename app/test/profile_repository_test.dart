// 基本情報の保存(ProfileRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、保存した値と、保存で変えない値を確かめる。

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/profile_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late ProfileRepository repo;
  late int profileId;

  setUp(() async {
    db = AppDatabase.forTesting();
    repo = ProfileRepository(db);
    profileId = (await db.loadOrCreateProfile()).id;
  });

  tearDown(() => db.close());

  Future<Profile> load() => (db.select(
    db.profiles,
  )..where((t) => t.id.equals(profileId))).getSingle();

  test('入力した12項目が、そのまま保存される', () async {
    await repo.saveBasicInfo(
      profileId,
      sex: 'female',
      age: 32,
      heightCm: 158.5,
      weightKg: 52.3,
      targetWeightKg: 49,
      bodyFatPct: 24.5,
      activityLevel: 'light',
      goal: '減量',
      experienceLevel: '中級',
      weeklyFreq: 4,
      maintenanceManual: true,
      maintenanceKcalManual: 1850,
    );

    final p = await load();
    expect(p.sex, 'female');
    expect(p.age, 32);
    expect(p.heightCm, 158.5);
    expect(p.weightKg, 52.3);
    expect(p.targetWeightKg, 49);
    expect(p.bodyFatPct, 24.5);
    expect(p.activityLevel, 'light');
    expect(p.goal, '減量');
    expect(p.experienceLevel, '中級');
    expect(p.weeklyFreq, 4);
    expect(p.maintenanceManual, isTrue);
    expect(p.maintenanceKcalManual, 1850);
  });

  test('未入力にした項目は、前の値を残さず、未入力(null)で保存される', () async {
    Future<void> save({int? age, double? bodyFatPct}) => repo.saveBasicInfo(
      profileId,
      sex: 'male',
      age: age,
      heightCm: 170,
      weightKg: 65,
      targetWeightKg: null,
      bodyFatPct: bodyFatPct,
      activityLevel: 'mid',
      goal: '体型維持',
      experienceLevel: '初心者',
      weeklyFreq: 3,
      maintenanceManual: false,
      maintenanceKcalManual: null,
    );
    await save(age: 30, bodyFatPct: 18);

    await save(age: null, bodyFatPct: null);

    final p = await load();
    expect(p.age, isNull);
    expect(p.bodyFatPct, isNull);
    expect(p.heightCm, 170);
  });

  test('保存しても、使っている分割法の結び付きは変わらない', () async {
    final splitId = await db
        .into(db.trainingSplits)
        .insert(TrainingSplitsCompanion.insert(preset: 'PPL'));
    await (db.update(db.profiles)..where((t) => t.id.equals(profileId))).write(
      ProfilesCompanion(activeSplitId: Value(splitId)),
    );

    await repo.saveBasicInfo(
      profileId,
      sex: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 70,
      targetWeightKg: 68,
      bodyFatPct: null,
      activityLevel: 'high',
      goal: '筋肥大',
      experienceLevel: '上級',
      weeklyFreq: 5,
      maintenanceManual: false,
      maintenanceKcalManual: null,
    );

    final p = await load();
    expect(p.activeSplitId, splitId);
    expect(p.goal, '筋肥大');
  });
}
