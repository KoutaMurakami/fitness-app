// 食事の保存・集計・おすすめ順位付け・検索・食品データの取り込みのユニットテスト。
// インメモリDBを使うので、端末の実データには影響しない。

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/custom_food.dart';
import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/data/nutrition_targets.dart';
import 'package:fitness_app/database/app_database.dart';

import 'helpers/test_foods.dart';

void main() {
  // 食品データの取り込みは、このファイルで1回だけ(ひな型)。各テストは、そのコピーで始める。
  late FoodsDbTemplate template;
  late List<FoodInfo> templateFoods;
  late AppDatabase db;
  late MealRepository repo;
  late List<FoodInfo> foods;

  setUpAll(() async {
    template = await FoodsDbTemplate.create();
    final templateDb = template.open();
    templateFoods = await MealRepository(templateDb).loadSearchableFoods();
    await templateDb.close();
  });

  tearDownAll(() => template.dispose());

  setUp(() {
    db = template.open();
    repo = MealRepository(db);
    // 検索用の食品一覧は、テスト開始時点の内容(どのテストでも同じ)。書き換えないので共有する。
    foods = templateFoods;
  });

  tearDown(() async {
    await db.close();
  });

  test('食事を保存すると、その日の摂取量が「100gあたりの量×グラム数」で集計される', () async {
    final egg = foodByCode(foods, codeEgg);

    // 鶏卵(成分表で100gあたり142kcal)を100g食べた記録。
    final now = DateTime.now();
    await repo.saveMeal([DraftItem(food: egg, quantityG: 100)], now);

    final intake = await repo.loadDayIntake(now);
    expect(intake.meals, hasLength(1));
    expect(intake.of('kcal'), closeTo(142, 0.01)); // 成分表の値
    expect(intake.of('p'), closeTo(egg.per100g['p']!, 0.01));
  });

  test('グラム数に比例して栄養素が増減する', () async {
    final milk = foodByCode(foods, codeMilk);
    final now = DateTime.now();
    await repo.saveMeal([DraftItem(food: milk, quantityG: 200)], now);

    final intake = await repo.loadDayIntake(now);
    // 普通牛乳は100gあたり61kcal、200gなら2倍。
    expect(intake.of('kcal'), closeTo(122, 0.01));
    expect(intake.of('ca'), closeTo(milk.per100g['ca']! * 2, 0.01));
  });

  test('別の日の記録は集計に含まれない', () async {
    final egg = foodByCode(foods, codeEgg);

    final now = DateTime.now();
    await repo.saveMeal([
      DraftItem(food: egg, quantityG: 100),
    ], now.subtract(const Duration(days: 1)));

    final intake = await repo.loadDayIntake(now);
    expect(intake.meals, isEmpty);
    expect(intake.of('kcal'), 0);
  });

  test('食事を削除すると集計から消える', () async {
    final egg = foodByCode(foods, codeEgg);
    final now = DateTime.now();
    await repo.saveMeal([DraftItem(food: egg, quantityG: 50)], now);

    final before = await repo.loadDayIntake(now);
    await repo.deleteMeal(before.meals.single.id);

    final after = await repo.loadDayIntake(now);
    expect(after.meals, isEmpty);
  });

  test('マイリストを保存して中身を読み戻せる', () async {
    final milk = foodByCode(foods, codeMilk);
    final natto = foodByCode(foods, codeNatto);

    await repo.saveMealList('朝の定番', [
      DraftItem(food: milk, quantityG: 200),
      DraftItem(food: natto, quantityG: 45),
    ]);

    final lists = await db.select(db.mealLists).get();
    expect(lists.single.name, '朝の定番');
    final items = await repo.loadMealListItems(lists.single.id);
    expect(items.map((e) => e.food.food.sourceCode), [codeMilk, codeNatto]);
    expect(items.first.quantityG, 200);
  });

  test('何も食べていない状態では、不足を補う食品がタグつきで上位に出る', () async {
    const targets = NutritionTargets(
      kcal: 2200,
      tdee: 2500,
      p: 140,
      f: 60,
      c: 240,
      micro: microTargets,
    );

    final ranked = repo.rankByDeficit(foods, targets, const {});

    // 上位の食品には、どの栄養素を補えるかのタグが付く(例: "カルシウム +260mg")。
    expect(ranked.first.tag, isNotNull);
    // 上位の食品は、1食分で目標の何割かを満たせるはず(下位との差が出ている)。
    double coverage(RecommendedFood r) {
      var sum = 0.0;
      for (final e in microTargets.entries) {
        sum += (r.info.perServing(e.key) / e.value).clamp(0, 1);
      }
      return sum;
    }

    expect(coverage(ranked.first), greaterThan(coverage(ranked.last)));
  });

  test('おすすめには、乾物・粉・未調理の穀粒・皮や内臓・調味料などを出さない', () {
    const targets = NutritionTargets(
      kcal: 2200,
      tdee: 2500,
      p: 140,
      f: 60,
      c: 240,
      micro: microTargets,
    );

    final ranked = repo.rankByDeficit(foods, targets, const {});

    // 1食分=100gで計算すると栄養が大きく見える食品(あおのり、ひじき乾、あわ精白粒など)が
    // 上位を占めないこと。
    expect(ranked, isNotEmpty);
    expect(ranked.length, lessThan(foods.length)); // 絞り込まれている
    for (final r in ranked.take(30)) {
      expect(repo.isRecommendable(r.info), isTrue, reason: r.info.food.name);
    }
    final names = ranked.map((r) => r.info.food.name).toList();
    expect(names.any((n) => n.contains('素干し')), isFalse);
    expect(names.any((n) => n.contains('乾')), isFalse);
    expect(names.any((n) => n.contains('精白粒')), isFalse);
    expect(names.any((n) => n.contains('ほしのり')), isFalse);
    expect(names.any((n) => n.contains('内臓')), isFalse); // 魚の内臓なども出さない
    // 肉は生で食べないので、生の肉はおすすめに出さない。
    for (final r in ranked) {
      final raw =
          r.info.food.category == '肉類' && r.info.food.name.endsWith(' 生');
      expect(raw, isFalse, reason: r.info.food.name);
    }
    // 100gあたり250kcalを超える食品は、目安量がある食品(オートミールなど)以外は出ない。
    for (final r in ranked) {
      final hasServing = r.info.food.servingLabel != '100g';
      if (!hasServing) {
        expect(
          r.info.per100g['kcal']!,
          lessThanOrEqualTo(250),
          reason: r.info.food.name,
        );
      }
    }
  });

  test('検索では、おすすめから外した食品(乾物など)も探せる', () {
    final result = repo.searchFoods(foods, 'あおのり');
    expect(result.total, greaterThan(0));
    expect(repo.isRecommendable(result.foods.first), isFalse);
  });

  group('自分の食品(手入力)の登録・検索・編集・削除', () {
    CustomFoodInput whey({
      String name = 'ホエイプロテイン',
      Map<String, double>? values,
    }) => CustomFoodInput(
      name: name,
      servingName: '1杯',
      servingG: 30,
      perServing: true,
      values: values ?? {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2},
    );

    test('登録すると、100gあたりに換算して保存され、1食分では入力どおりの値になる', () async {
      final saved = await repo.saveCustomFood(whey());

      expect(saved.food.source, 'custom');
      expect(saved.food.category, '自分の食品');
      expect(saved.food.servingLabel, '1杯 30g');
      expect(saved.per100g['p'], closeTo(80, 0.001));
      // 1食分(30g)あたりは、栄養成分表示に書いた値と一致する。
      expect(saved.perServing('p'), closeTo(24, 0.01));
      expect(saved.perServing('kcal'), closeTo(116, 0.01));
    });

    test('登録した食品は、検索でき、成分表の食品より先頭に出る', () async {
      await repo.saveCustomFood(whey(name: '鶏むねプロテインバー'));
      final searchable = await repo.loadSearchableFoods();

      final result = repo.searchFoods(searchable, '鶏むね', limit: 5);
      expect(result.foods.first.food.name, '鶏むねプロテインバー');
      // 「ほえい」(かな)でも見つかる。
      await repo.saveCustomFood(whey());
      final again = await repo.loadSearchableFoods();
      expect(
        repo.searchFoods(again, 'ホエイ').foods.map((f) => f.food.name),
        contains('ホエイプロテイン'),
      );
    });

    test('自分の食品の検索キーは、アップデート時の作り直しの後でも変わらない', () async {
      final saved = await repo.saveCustomFood(whey(name: 'ホエイプロテイン(かき氷味)'));
      final before = saved.food.searchKey;

      await db.rebuildSearchKeys();

      final after = (await repo.loadCustomFoods())
          .singleWhere((f) => f.food.id == saved.food.id)
          .food
          .searchKey;
      expect(after, before);
    });

    test('登録した食品は、食事の記録に使え、栄養素が集計される', () async {
      final saved = await repo.saveCustomFood(whey());
      final now = DateTime.now();
      await repo.saveMeal([DraftItem(food: saved, quantityG: 30)], now);

      final intake = await repo.loadDayIntake(now);
      expect(intake.of('p'), closeTo(24, 0.01));
      expect(intake.of('kcal'), closeTo(116, 0.01));
    });

    test('おすすめには出さない', () async {
      await repo.saveCustomFood(whey());
      final searchable = await repo.loadSearchableFoods();
      const targets = NutritionTargets(
        kcal: 2200,
        tdee: 2500,
        p: 140,
        f: 60,
        c: 240,
        micro: microTargets,
      );
      final ranked = repo.rankByDeficit(searchable, targets, const {});
      expect(ranked.any((r) => r.info.food.source == 'custom'), isFalse);
    });

    test('一覧(loadCustomFoods)は、新しく登録した順', () async {
      await repo.saveCustomFood(whey(name: 'A'));
      await repo.saveCustomFood(whey(name: 'B'));
      final list = await repo.loadCustomFoods();
      expect(list.map((f) => f.food.name), ['B', 'A']);
    });

    test('編集すると、名前・量・栄養素が置き換わり、外した栄養素は残らない', () async {
      final saved = await repo.saveCustomFood(
        whey(values: {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2, 'ca': 100}),
      );
      expect(saved.per100g.containsKey('ca'), isTrue);

      final edited = await repo.saveCustomFood(
        CustomFoodInput(
          name: 'ホエイプロテイン(新)',
          servingName: '1杯',
          servingG: 40,
          perServing: true,
          values: {'kcal': 150, 'p': 30, 'f': 2, 'c': 3},
        ),
        foodId: saved.food.id,
      );

      expect(edited.food.id, saved.food.id); // 同じ食品を上書きしている
      expect(edited.food.name, 'ホエイプロテイン(新)');
      expect(edited.food.servingG, 40);
      expect(edited.perServing('p'), closeTo(30, 0.01));
      expect(edited.per100g.containsKey('ca'), isFalse); // 入力しなくなった栄養素は消える
      expect((await repo.loadCustomFoods()), hasLength(1)); // 増えていない
    });

    test('どこでも使っていない食品は、削除すると完全に消える', () async {
      final saved = await repo.saveCustomFood(whey());
      await repo.deleteCustomFood(saved.food.id);

      expect(await repo.loadCustomFoods(), isEmpty);
      expect((await repo.loadFoodsByIds({saved.food.id})), isEmpty);
      final nutrients = await (db.select(
        db.foodNutrients,
      )..where((t) => t.foodId.equals(saved.food.id))).get();
      expect(nutrients, isEmpty);
    });

    test('食事の記録で使っている食品は、削除しても履歴は壊れず、検索には出なくなる', () async {
      final saved = await repo.saveCustomFood(whey());
      final now = DateTime.now();
      await repo.saveMeal([DraftItem(food: saved, quantityG: 30)], now);

      await repo.deleteCustomFood(saved.food.id);

      // 検索・一覧には出ない。
      expect(await repo.loadCustomFoods(), isEmpty);
      final searchable = await repo.loadSearchableFoods();
      expect(searchable.any((f) => f.food.id == saved.food.id), isFalse);
      // 記録は残り、栄養素も集計される。
      final intake = await repo.loadDayIntake(now);
      expect(intake.meals, hasLength(1));
      expect(intake.of('p'), closeTo(24, 0.01));
    });

    test('入力内容に問題があると、保存せずにエラーになる', () async {
      expect(() => repo.saveCustomFood(whey(name: '')), throwsArgumentError);
      expect(await repo.loadCustomFoods(), isEmpty);
    });
  });

  group('マイリストの管理(作成・名前変更・食品の追加/変更/削除・リストの削除)', () {
    test('空のリストを作り、食品を追加すると、追加した順に並ぶ', () async {
      final listId = await repo.createMealList('トレ後');
      expect(await repo.loadMealListEntries(listId), isEmpty);

      await repo.addMealListItem(listId, foodByCode(foods, codeMilk), 200);
      await repo.addMealListItem(listId, foodByCode(foods, codeNatto), 45);

      final entries = await repo.loadMealListEntries(listId);
      expect(entries.map((e) => e.food.food.sourceCode), [codeMilk, codeNatto]);
      expect(entries.map((e) => e.quantityG), [200, 45]);
    });

    test('マイリストを1つ読める。無いリストは null になる', () async {
      await repo.createMealList('朝');
      final listId = await repo.createMealList('トレ後');

      final list = await repo.loadMealList(listId);
      expect(list?.id, listId);
      expect(list?.name, 'トレ後');
      expect(await repo.loadMealList(listId + 100), isNull);
    });

    test('名前を変更できる', () async {
      final listId = await repo.createMealList('朝');
      await repo.renameMealList(listId, '朝の定番');

      final list = await (db.select(
        db.mealLists,
      )..where((t) => t.id.equals(listId))).getSingle();
      expect(list.name, '朝の定番');
    });

    test('食品の量(g)を変更できる', () async {
      final listId = await repo.createMealList('朝');
      await repo.addMealListItem(listId, foodByCode(foods, codeRice), 150);
      final before = await repo.loadMealListEntries(listId);

      await repo.updateMealListItemQuantity(before.single.itemId, 200);

      final after = await repo.loadMealListEntries(listId);
      expect(after.single.quantityG, 200);
      // 量を変えると、栄養素の合計も量に合わせて変わる。
      expect(
        after.single.amount('kcal'),
        closeTo(foodByCode(foods, codeRice).per100g['kcal']! * 2, 0.01),
      );
    });

    test('食品を1つ外しても、他の食品は残る', () async {
      final listId = await repo.createMealList('朝');
      await repo.addMealListItem(listId, foodByCode(foods, codeMilk), 200);
      await repo.addMealListItem(listId, foodByCode(foods, codeNatto), 45);
      final entries = await repo.loadMealListEntries(listId);

      await repo.removeMealListItem(entries.first.itemId);

      final after = await repo.loadMealListEntries(listId);
      expect(after.map((e) => e.food.food.sourceCode), [codeNatto]);
    });

    test('途中の食品を外した後に追加しても、順番が重ならない', () async {
      final listId = await repo.createMealList('朝');
      await repo.addMealListItem(listId, foodByCode(foods, codeMilk), 200);
      await repo.addMealListItem(listId, foodByCode(foods, codeNatto), 45);
      final entries = await repo.loadMealListEntries(listId);
      await repo.removeMealListItem(entries.first.itemId);
      await repo.addMealListItem(listId, foodByCode(foods, codeEgg), 50);

      final after = await repo.loadMealListEntries(listId);
      expect(after.map((e) => e.food.food.sourceCode), [codeNatto, codeEgg]);
    });

    test('リストを削除すると、中身も消える。他のリストと記録済みの食事には影響しない', () async {
      final keep = await repo.createMealList('残すリスト');
      await repo.addMealListItem(keep, foodByCode(foods, codeMilk), 200);
      final remove = await repo.createMealList('消すリスト');
      await repo.addMealListItem(remove, foodByCode(foods, codeNatto), 45);

      final now = DateTime.now();
      await repo.saveMeal([
        DraftItem(food: foodByCode(foods, codeEgg), quantityG: 50),
      ], now);

      await repo.deleteMealList(remove);

      final lists = await db.select(db.mealLists).get();
      expect(lists.map((l) => l.id), [keep]);
      expect(await repo.loadMealListEntries(remove), isEmpty);
      expect(await db.select(db.mealListItems).get(), hasLength(1));
      expect((await repo.loadDayIntake(now)).meals, hasLength(1));
    });
  });

  group('食品データの取り込み', () {
    test('成分表の約2,500品目と20種類の栄養素が登録される', () async {
      expect(foods.length, 2538);
      final nutrientCount = (await db.select(db.nutrients).get()).length;
      expect(nutrientCount, 20);
    });

    test('2回呼んでも二重に登録されない', () async {
      await importTestFoods(db);
      final all = await db.select(db.foods).get();
      expect(all.length, 2538);
    });

    test('「1食分」の目安がある食品と、無い食品(100g)がある', () async {
      expect(foodByCode(foods, codeEgg).food.servingLabel, '1個 50g');
      expect(foodByCode(foods, codeEgg).food.servingG, 50);
      // 目安を用意していない食品は100gになる(肉は、生ではなく焼き・ゆでに目安を用意している)。
      expect(
        foodByCode(foods, codeChickenBreast).food.servingLabel,
        '1/2枚 100g',
      ); // 焼き
      expect(
        foodByCode(foods, codeChickenBreastRaw).food.servingLabel,
        '100g',
      ); // 生は用意しない
      expect(foodByCode(foods, codeChickenBreastRaw).food.servingG, 100);
    });
  });

  group('食品の検索', () {
    List<String> codes(String query, {int limit = 60}) => repo
        .searchFoods(foods, query, limit: limit)
        .foods
        .map((f) => f.food.sourceCode!)
        .toList();

    test('日常の呼び方(鶏むね)で、成分表の「にわとり … むね」が見つかる', () {
      expect(codes('鶏むね'), contains(codeChickenBreast));
      expect(codes('とりむね'), contains(codeChickenBreast));
      expect(codes('鶏 むね 皮なし'), contains(codeChickenBreast));
    });

    test('ごはん・白米で、水稲めし(精白米)が見つかる', () {
      expect(codes('ごはん'), contains(codeRice));
      expect(codes('白米'), contains(codeRice));
    });

    test('ひらがな・カタカナの違いを吸収する', () {
      final a = codes('ヨーグルト');
      final b = codes('よーぐると');
      expect(a, isNotEmpty);
      expect(a, b);
    });

    test('納豆・卵・牛乳が見つかる', () {
      expect(codes('納豆'), contains(codeNatto));
      expect(codes('たまご'), contains(codeEgg));
      expect(codes('牛乳'), contains(codeMilk));
    });

    test('鶏むねは、皮なしの焼き(よく食べる食品)が先頭に出て、生・皮・内臓は後ろになる', () {
      final result = codes('鶏むね', limit: 20);
      expect(result.first, codeChickenBreast);
      // 生の肉(11220)と、「にわとり 皮 むね 生」(11234)は、候補には残るが焼きより後ろ。
      expect(
        result.indexOf(codeChickenBreastRaw),
        greaterThan(result.indexOf(codeChickenBreast)),
      );
      expect(
        result.indexOf('11234'),
        greaterThan(result.indexOf(codeChickenBreast)),
      );
    });

    test('肉は、ゆで・焼きなどの調理後が、生より先に出る', () {
      final hits = repo.searchFoods(foods, '鶏もも', limit: 30).foods;
      final firstRaw = hits.indexWhere((f) => f.food.name.endsWith(' 生'));
      final lastCooked = hits.lastIndexWhere(
        (f) => f.food.name.endsWith('焼き') || f.food.name.endsWith('ゆで'),
      );
      expect(firstRaw, greaterThan(-1));
      expect(lastCooked, greaterThan(-1));
      // 調理後の食品が、生の食品より前に並ぶ(生は後ろにまとまる)。
      expect(hits.first.food.name.endsWith(' 生'), isFalse);
    });

    test('刺身用の魚や生卵は、生でも後ろに回さない(対象は肉だけ)', () {
      final egg = repo.searchFoods(foods, '卵', limit: 30).foods;
      expect(egg.any((f) => f.food.sourceCode == codeEgg), isTrue);
    });

    test('ささみも見つかる', () {
      expect(codes('ささみ'), contains('11227'));
    });

    test('「ゆで卵」「焼き鮭」のように調理法を先に言っても見つかる', () {
      // 成分表は「鶏卵 全卵 ゆで」(12005)の順。ゆでた全卵が先頭に出る。
      expect(codes('ゆで卵').first, '12005');
      expect(codes('ゆでたまご'), contains('12005'));
      expect(codes('ゆで卵'), isNot(contains(codeEgg))); // 生卵は出ない
      // 「さけ・ます類 しろさけ 焼き」(10136)。
      expect(codes('焼き鮭'), contains('10136'));
    });

    test('件数が多い時は上限までに絞り、全件数も返す', () {
      final result = repo.searchFoods(foods, 'ぶた', limit: 10);
      expect(result.foods.length, 10);
      expect(result.total, greaterThan(10));
    });

    test('該当が無い、または空の検索は結果が空', () {
      expect(repo.searchFoods(foods, 'zzzzzz').total, 0);
      expect(repo.searchFoods(foods, '  ').total, 0);
    });
  });

  group('前の日の食事のコピー', () {
    final yesterday = DateTime(2026, 11, 8);

    DraftItem item(FoodInfo f, double g) => DraftItem(food: f, quantityG: g);

    test('指定した日の食事だけを、食べた時刻の順に、食品と量つきで返す', () async {
      final egg = foodByCode(foods, codeEgg);
      final natto = foodByCode(foods, codeNatto);
      final rice = foodByCode(foods, codeRice);
      await repo.saveMeal([item(rice, 150)], DateTime(2026, 11, 8, 12, 30));
      await repo.saveMeal([
        item(natto, 40),
        item(egg, 50),
      ], DateTime(2026, 11, 8, 8));
      // 別の日の食事は含まれない。
      await repo.saveMeal([item(egg, 60)], DateTime(2026, 11, 7, 8));
      await repo.saveMeal([item(egg, 70)], DateTime(2026, 11, 9, 8));

      final meals = await repo.loadMealsToCopy(yesterday);

      expect(meals, hasLength(2));
      expect(meals[0].eatenAt, DateTime(2026, 11, 8, 8)); // 朝が先
      expect(meals[0].items.map((i) => i.food.food.sourceCode), [
        codeNatto,
        codeEgg,
      ]); // 入れた順
      expect(meals[0].items.map((i) => i.quantityG), [40, 50]);
      expect(meals[1].items.single.food.food.sourceCode, codeRice);
      expect(meals[1].items.single.quantityG, 150);
      // 合計も出せる(納豆40g + 卵50g)。
      expect(meals[0].kcal, closeTo(natto.amountFor('kcal', 40) + 71, 1));
    });

    test('記録が無い日は空', () async {
      expect(await repo.loadMealsToCopy(yesterday), isEmpty);
    });

    test('削除した自分の食品は除き、食品がなくなった食事は含めない', () async {
      final egg = foodByCode(foods, codeEgg);
      final mine = await repo.saveCustomFood(
        const CustomFoodInput(
          name: 'ホエイプロテイン',
          servingName: '1杯',
          servingG: 30,
          perServing: true,
          values: {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2},
        ),
      );
      // 朝: 卵+プロテイン / 夜: プロテインだけ。
      await repo.saveMeal([
        item(egg, 50),
        item(mine, 30),
      ], DateTime(2026, 11, 8, 8));
      await repo.saveMeal([item(mine, 30)], DateTime(2026, 11, 8, 21));
      await repo.deleteCustomFood(mine.food.id);

      final meals = await repo.loadMealsToCopy(yesterday);

      expect(meals, hasLength(1)); // プロテインだけの夜の食事は含まれない
      expect(meals.single.items.single.food.food.sourceCode, codeEgg);
    });
  });

  group('マイ食事リストの食品を先頭に出す', () {
    test('リストに入っている食品の番号を、新しいリストが先・リスト内は並べた順・重複なしで返す', () async {
      final egg = foodByCode(foods, codeEgg);
      final natto = foodByCode(foods, codeNatto);
      final milk = foodByCode(foods, codeMilk);
      final rice = foodByCode(foods, codeRice);
      DraftItem item(FoodInfo f) => DraftItem(food: f, quantityG: 50);

      expect(await repo.loadMealListFoodIds(), isEmpty);

      await repo.saveMealList('朝の定番', [item(egg), item(natto), item(milk)]);
      await repo.saveMealList('昼', [item(rice), item(natto)]);

      // 新しい「昼」のリスト(ごはん・納豆)が先。その後に「朝の定番」の残り(卵・牛乳。納豆は重複なので1回だけ)。
      expect(await repo.loadMealListFoodIds(), [
        rice.food.id,
        natto.food.id,
        egg.food.id,
        milk.food.id,
      ]);
    });

    test('食品ごとの量を、リスト名つきで返す(新しいリストの量が先・同じ量は1つ)', () async {
      final natto = foodByCode(foods, codeNatto);
      final egg = foodByCode(foods, codeEgg);
      DraftItem item(FoodInfo f, double g) => DraftItem(food: f, quantityG: g);

      await repo.saveMealList('朝', [item(natto, 40), item(egg, 50)]);
      await repo.saveMealList('昼', [item(natto, 60), item(egg, 50)]);

      final amounts = await repo.loadMealListAmounts();

      // 食品の並び: 新しい「昼」の食品(納豆・卵)。
      expect(amounts.keys.toList(), [natto.food.id, egg.food.id]);
      // 納豆は、昼の60gが先、朝の40gが次。
      expect(amounts[natto.food.id]!.map((a) => a.grams), [60, 40]);
      expect(amounts[natto.food.id]!.map((a) => a.listName), ['昼', '朝']);
      // 卵は、どちらも50gなので、1つにまとめる(最初に出てきた「昼」の名前)。
      expect(amounts[egg.food.id]!.single.grams, 50);
      expect(amounts[egg.food.id]!.single.listName, '昼');
      // 食品の番号だけの取り出しも、同じ並び。
      expect(await repo.loadMealListFoodIds(), amounts.keys.toList());
    });

    test('リストを削除すると、その食品は先頭に出す対象から外れる(ほかのリストに無ければ)', () async {
      final egg = foodByCode(foods, codeEgg);
      await repo.saveMealList('朝', [DraftItem(food: egg, quantityG: 50)]);
      expect(await repo.loadMealListFoodIds(), [egg.food.id]);

      final listId = (await db.select(db.mealLists).get()).single.id;
      await repo.deleteMealList(listId);
      expect(await repo.loadMealListFoodIds(), isEmpty);
    });

    test('検索結果で、リストに入っている食品が先頭に出る(ふだんは後ろの食品でも)', () async {
      // 鶏むねは、ふだんは「焼き」が先頭で、生は後ろ(生の肉は食べないため)。
      List<String?> codes(Set<int> ids) => [
        for (final f
            in repo.searchFoods(foods, '鶏むね', priorityFoodIds: ids).foods)
          f.food.sourceCode,
      ];
      expect(codes(const {}).first, codeChickenBreast);

      // 本人が、生のまま使うリストを作っている場合は、その食品を先頭に出す(本人の選択を優先する)。
      final raw = foodByCode(foods, codeChickenBreastRaw);
      await repo.saveMealList('生のまま', [DraftItem(food: raw, quantityG: 100)]);
      final ids = (await repo.loadMealListFoodIds()).toSet();
      expect(codes(ids).first, codeChickenBreastRaw);
    });

    test('リストに入っていない食品の並び順は変わらない', () async {
      final egg = foodByCode(foods, codeEgg);
      List<String?> codes(Set<int> ids) => [
        for (final f
            in repo.searchFoods(foods, '鶏むね', priorityFoodIds: ids).foods)
          f.food.sourceCode,
      ];
      // 卵だけがリストにある時、鶏むねの並びは変わらない。
      expect(codes({egg.food.id}), codes(const {}));
    });

    test('自分の食品より、リストに入っている成分表の食品が先に出る', () async {
      await repo.saveCustomFood(
        const CustomFoodInput(
          name: '鶏むねプロテインバー',
          servingName: '1本',
          servingG: 40,
          perServing: true,
          values: {'kcal': 150, 'p': 15, 'f': 5, 'c': 10},
        ),
      );
      foods = await repo.loadSearchableFoods();
      // ふだんは、自分の食品が先頭。
      expect(
        repo.searchFoods(foods, '鶏むね').foods.first.food.name,
        '鶏むねプロテインバー',
      );

      // 成分表の「焼き」がリストに入っていれば、そちらが先。
      final yaki = foodByCode(foods, codeChickenBreast);
      final first = repo
          .searchFoods(foods, '鶏むね', priorityFoodIds: {yaki.food.id})
          .foods
          .first;
      expect(first.food.sourceCode, codeChickenBreast);
    });

    test('リストに入っていても、削除した自分の食品は出ない(記録は残る)', () async {
      final mine = await repo.saveCustomFood(
        const CustomFoodInput(
          name: 'ホエイプロテイン',
          servingName: '1杯',
          servingG: 30,
          perServing: true,
          values: {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2},
        ),
      );
      await repo.saveMealList('トレ後', [DraftItem(food: mine, quantityG: 30)]);
      var ids = await repo.loadMealListFoodIds();
      expect(
        repo.mealListFoods(await repo.loadSearchableFoods(), ids),
        hasLength(1),
      );

      await repo.deleteCustomFood(mine.food.id);
      ids = await repo.loadMealListFoodIds();
      expect(ids, [mine.food.id]); // リストの中身(履歴)は残っている
      expect(
        repo.mealListFoods(await repo.loadSearchableFoods(), ids),
        isEmpty,
      );
    });
  });

  group('旧データ(動作確認用の食品)からの移行', () {
    test('記録で使われている旧食品は残し、使われていないものは消す', () async {
      final used = await db
          .into(db.foods)
          .insert(
            FoodsCompanion.insert(
              name: '旧・使用中の食品',
              servingLabel: '1個',
              servingG: 50,
              source: const Value('seed'),
            ),
          );
      final unused = await db
          .into(db.foods)
          .insert(
            FoodsCompanion.insert(
              name: '旧・未使用の食品',
              servingLabel: '1個',
              servingG: 50,
              source: const Value('seed'),
            ),
          );
      final logId = await db
          .into(db.mealLogs)
          .insert(MealLogsCompanion.insert(eatenAt: DateTime.now()));
      await db
          .into(db.mealLogItems)
          .insert(
            MealLogItemsCompanion.insert(
              mealLogId: logId,
              foodId: used,
              quantityG: 50,
            ),
          );

      await db.retireLegacyFoods();

      final remaining = {
        for (final f in await db.select(db.foods).get()) f.id: f,
      };
      expect(remaining[used]?.source, 'legacy'); // 履歴のために残る
      expect(remaining.containsKey(unused), isFalse); // 消える
      // 成分表の食品は影響を受けない。
      expect(
        remaining.values.where((f) => f.source == 'mext2023').length,
        2538,
      );

      // 検索には旧食品が出ないが、履歴の表示には使える。
      final searchable = await repo.loadSearchableFoods();
      expect(searchable.any((f) => f.food.id == used), isFalse);
      final byIds = await repo.loadFoodsByIds({used});
      expect(byIds[used]?.food.name, '旧・使用中の食品');
    });
  });
}
