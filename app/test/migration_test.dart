// データベースのアップデート処理(マイグレーション)のテスト。
//
// ファイルを作らないテスト用のDBではなく、実際のSQLiteのファイルを作り、
// 「古いバージョンで作られた状態」にしてから開き直す。アプリのアップデート後に
// 初めて起動した時と同じ経路(onUpgrade)が動くことを確かめる。

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/custom_food.dart';
import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/database/app_database.dart';

import 'helpers/test_foods.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('fitness_migration_');
    file = File('${dir.path}${Platform.pathSeparator}fitness_app.sqlite');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  AppDatabase open() => AppDatabase.forTestingWith(NativeDatabase(file));

  test('バージョン5(漢字の検索ができない古い検索キー)のファイルを開くと、検索キーが作り直される', () async {
    // 1. 新しいバージョンで作って食品を取り込み、食事の記録・自分の食品も入れておく。
    var db = open();
    await importTestFoods(db);
    var repo = MealRepository(db);
    var foods = await repo.loadSearchableFoods();
    final natto = foodByCode(foods, codeNatto);
    await repo.saveMeal([
      DraftItem(food: natto, quantityG: 40),
    ], DateTime.now());
    final custom = await repo.saveCustomFood(
      const CustomFoodInput(
        name: 'ホエイプロテイン',
        servingName: '1杯',
        servingG: 30,
        perServing: true,
        values: {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2},
      ),
    );

    // 2. 古いバージョン(5)で作られた状態にする: 検索キーは名前のまま、バージョン番号は5。
    await db.customStatement(
      "UPDATE foods SET search_key = name WHERE source = 'mext2023'",
    );
    await db.customStatement('PRAGMA user_version = 5');
    await db.close();

    // 3. 開き直す(=アプリをアップデートして、初めて起動した時)。
    db = open();
    repo = MealRepository(db);
    foods = await repo.loadSearchableFoods();

    // 検索キーが作り直されて、漢字・ひらがなでも見つかる。
    expect(repo.searchFoods(foods, '枝豆').total, 3);
    expect(repo.searchFoods(foods, 'とうふ').total, greaterThan(0));
    expect(repo.searchFoods(foods, 'ゆで卵').foods.first.food.sourceCode, '12005');
    expect(repo.searchFoods(foods, '鶏むね肉').total, greaterThan(0));
    // 誤ヒットも無い(「いか」で「すいか」が出ない)。
    expect(
      repo
          .searchFoods(foods, 'いか', limit: 5000)
          .foods
          .any((f) => f.food.name.contains('すいか')),
      isFalse,
    );

    // 食事の記録と、自分の食品は、そのまま残っている。
    final intake = await repo.loadDayIntake(DateTime.now());
    expect(intake.meals, hasLength(1));
    final customAgain = foods.where((f) => f.food.id == custom.food.id);
    expect(customAgain, hasLength(1));
    expect(
      repo.searchFoods(foods, 'ホエイ').foods.map((f) => f.food.name),
      contains('ホエイプロテイン'),
    );

    // 作り直しが終わると、バージョンは新しくなる(次回以降は作り直さない)。
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), db.schemaVersion);
    await db.close();
  });

  test('最新バージョンのファイルを開き直しても、検索キーは変わらない', () async {
    var db = open();
    await importTestFoods(db);
    var repo = MealRepository(db);
    final before = [
      for (final f in await repo.loadSearchableFoods()) f.food.searchKey,
    ];
    await db.close();

    db = open();
    repo = MealRepository(db);
    final after = [
      for (final f in await repo.loadSearchableFoods()) f.food.searchKey,
    ];
    expect(after, before);
    await db.close();
  });

  test('バージョン6(進捗写真が無い)のファイルを開くと、進捗写真のテーブルが追加され、既存の記録は残る', () async {
    // 1. 新しいバージョンで作って、体重の記録を1件入れておく。
    var db = open();
    await db
        .into(db.bodyMeasurements)
        .insert(
          BodyMeasurementsCompanion.insert(
            measuredAt: DateTime(2026, 11, 1),
            weightKg: 70.5,
          ),
        );

    // 2. 古いバージョン(6)で作られた状態にする: 進捗写真のテーブルは無く、バージョン番号は6。
    await db.customStatement('DROP TABLE progress_photos');
    await db.customStatement('PRAGMA user_version = 6');
    await db.close();

    // 3. 開き直す(=アプリをアップデートして、初めて起動した時)。
    db = open();

    // 進捗写真のテーブルができていて、写真の記録を追加できる。
    expect(await db.select(db.progressPhotos).get(), isEmpty);
    await db
        .into(db.progressPhotos)
        .insert(
          ProgressPhotosCompanion.insert(
            takenAt: DateTime(2026, 11, 2),
            fileName: 'dummy.jpg',
          ),
        );
    expect(await db.select(db.progressPhotos).get(), hasLength(1));

    // 体重の記録は、そのまま残っている。
    final weights = await db.select(db.bodyMeasurements).get();
    expect(weights.single.weightKg, 70.5);

    // バージョンは新しくなる。
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), db.schemaVersion);
    await db.close();
  });
}
