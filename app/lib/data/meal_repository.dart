import 'package:drift/drift.dart'
    show BooleanExpressionOperators, ComparableExpr, OrderingTerm, Value;

import '../database/app_database.dart';
import 'custom_food.dart';
import 'food_search.dart';
import 'nutrition_targets.dart';

// --- 食事データの読み書きをまとめた層 ---
//
// 画面側(MealScreen/MealRecordScreen)にDriftのクエリを直接書くと、
// 「栄養素は100gあたりの量×食べたグラム数」という計算が画面ごとに重複してしまう。
// そこで、食事まわりのDB操作と栄養計算はこのクラスに集約している。

// 栄養素コード(kcal/p/f/c/ca/...)→量 のまとまり。
typedef NutrientAmounts = Map<String, double>;

// 食品1件と、その100gあたり栄養素量。
class FoodInfo {
  const FoodInfo({required this.food, required this.per100g});

  final Food food;
  final NutrientAmounts per100g;

  // 指定グラム数あたりの栄養素量。
  double amountFor(String key, double grams) =>
      (per100g[key] ?? 0) * grams / 100;

  // 「1食分」あたりの栄養素量。
  double perServing(String key) => amountFor(key, food.servingG);
}

// 記録前(ドラフト)の1品。
class DraftItem {
  DraftItem({required this.food, required this.quantityG});

  final FoodInfo food;
  double quantityG;

  double amount(String key) => food.amountFor(key, quantityG);
}

// マイリストの中の1品(編集画面用)。itemId は meal_list_items の行の番号で、
// 量の変更や削除の対象を指すのに使う。
class MealListEntry {
  MealListEntry({
    required this.itemId,
    required this.food,
    required this.quantityG,
  });

  final int itemId;
  final FoodInfo food;
  double quantityG;

  double amount(String key) => food.amountFor(key, quantityG);
}

// 記録済みの食事の中の1品(画面表示用)。
class MealItemView {
  const MealItemView({
    required this.name,
    required this.quantityG,
    required this.kcal,
    required this.p,
  });

  final String name;
  final double quantityG;
  final double kcal;
  final double p;
}

// 記録済みの1回の食事(画面表示用)。
class MealEntry {
  const MealEntry({
    required this.id,
    required this.eatenAt,
    required this.items,
  });

  final int id;
  final DateTime eatenAt;
  final List<MealItemView> items;

  double get kcal => items.fold(0, (a, b) => a + b.kcal);
  double get p => items.fold(0, (a, b) => a + b.p);
}

// 1日分の摂取量と食事一覧。
class DayIntake {
  const DayIntake({required this.totals, required this.meals});

  final NutrientAmounts totals;
  final List<MealEntry> meals;

  double of(String key) => totals[key] ?? 0;
}

// マイ食事リストに書いてある、ある食品の量(どのリストの量か、も持つ)。
class ListedAmount {
  const ListedAmount({required this.grams, required this.listName});

  final double grams;
  final String listName;
}

// 過去の1回の食事(食品と量つき)。「昨日の食事をコピー」で、下書きに入れるために使う。
class PastMeal {
  PastMeal({required this.id, required this.eatenAt, required this.items});

  final int id;
  final DateTime eatenAt;
  final List<DraftItem> items;

  double get kcal => items.fold(0, (a, b) => a + b.amount('kcal'));
  double get p => items.fold(0, (a, b) => a + b.amount('p'));
}

// おすすめ表示用: 食品と「どの栄養素をどれだけ補えるか」のタグ。
class RecommendedFood {
  const RecommendedFood({required this.info, this.tag});

  final FoodInfo info;
  final String? tag; // 例: "カルシウム +220mg"
}

// 食品検索の結果。foods は表示する分(上限あり)、total は条件に合った全件数。
class FoodSearchResult {
  const FoodSearchResult({required this.foods, required this.total});

  final List<FoodInfo> foods;
  final int total;
}

class MealRepository {
  MealRepository(this.db);

  final AppDatabase db;

  // ---- 食品 ----

  // 検索・おすすめに使う食品すべて(日本食品標準成分表の約2,500品目と、自分で登録した食品)。
  // 以前の動作確認用データ('legacy')は、検索に出さないので含めない。
  Future<List<FoodInfo>> loadSearchableFoods() async {
    final rows =
        await (db.select(db.foods)
              ..where((t) => t.source.isIn(['mext2023', sourceCustom]))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return _attachNutrients(rows, onlyIds: null);
  }

  // 指定した食品だけを読む(食事の履歴・マイリストの表示用)。
  // 'legacy' の食品も含む。履歴に残っている以前の記録を、これまでどおり表示できるようにするため。
  Future<Map<int, FoodInfo>> loadFoodsByIds(Set<int> ids) async {
    if (ids.isEmpty) return {};
    final rows = await (db.select(
      db.foods,
    )..where((t) => t.id.isIn(ids))).get();
    final infos = await _attachNutrients(rows, onlyIds: ids);
    return {for (final i in infos) i.food.id: i};
  }

  // 食品の行に、100gあたりの栄養素量をひも付ける。
  // onlyIds を渡すと、その食品の栄養素量だけを読む(全件読むと約4.5万行になるため)。
  Future<List<FoodInfo>> _attachNutrients(
    List<Food> foodRows, {
    required Set<int>? onlyIds,
  }) async {
    final nutrientRows = await db.select(db.nutrients).get();
    final keyById = {for (final n in nutrientRows) n.id: n.key};

    final fnQuery = db.select(db.foodNutrients);
    if (onlyIds != null) fnQuery.where((t) => t.foodId.isIn(onlyIds));
    final fnRows = await fnQuery.get();

    final byFood = <int, NutrientAmounts>{};
    for (final fn in fnRows) {
      final key = keyById[fn.nutrientId];
      if (key == null) continue;
      (byFood[fn.foodId] ??= {})[key] = fn.amountPer100g;
    }

    return [
      for (final f in foodRows)
        FoodInfo(food: f, per100g: byFood[f.id] ?? const {}),
    ];
  }

  // 皮・内臓などの、普通は主役にならない部位(成分表では「皮」「心臓」などと表記される)。
  static final _rareParts = RegExp(
    r'(^| )皮( |$)|心臓|肝臓|腎臓|内臓|すなぎも|なんこつ|軟骨|舌|胃|腸',
  );

  // 生の肉(例: 「にわとり 若どり むね 皮なし 生」)か。
  // 刺身用の魚や生卵は食べるので、対象は肉類だけにしている。
  static final _rawSuffix = RegExp(r' 生$');
  bool _isRawMeat(Food f) => f.category == '肉類' && _rawSuffix.hasMatch(f.name);

  // 検索結果の順位の補正(小さいほど上)。
  //  - 「1食分」の目安を用意した食品は、よく食べる食品なので上へ。
  //  - 皮・内臓などの部位は、名前が短くても下へ。
  int _rankBias(Food f) {
    var bias = 0;
    // 自分で登録した食品は、成分表の食品より先に出す(一度登録したら見つけやすいように)。
    if (f.source == sourceCustom) bias -= 1500;
    if (f.servingLabel != '100g') bias -= 300;
    if (_rareParts.hasMatch(f.name)) bias += 500;
    // 肉は生で食べないので、ゆで・焼きなどの調理後の食品を先にする(生は後ろ)。
    if (_isRawMeat(f)) bias += 400;
    // 皮つきと皮なしが並ぶ時は、皮なしをわずかに優先する(減量・筋トレ向けの食材として一般的なため)。
    if (f.name.contains('皮つき')) bias += 20;
    return bias;
  }

  // おすすめに出してよい食品か。
  //
  // 成分表は「100gあたり」の値なので、乾物・粉・調味料のように100gも食べない食品や、
  // 未調理の穀粒、油脂は、1食分=100gで計算すると栄養を大きく補えるように見えてしまう。
  // そのため、そのまま食べる主食・主菜・副菜の食品群だけに絞り、乾物などは外す。
  // (検索では、これらも通常どおり探せる)
  static const _recommendCategories = {
    '穀類',
    'いも及びでん粉類',
    '豆類',
    '種実類',
    '野菜類',
    '果実類',
    'きのこ類',
    '藻類',
    '魚介類',
    '肉類',
    '卵類',
    '乳類',
  };
  static final _notReadyToEat = RegExp(
    r'乾|素干し|干し|ほし|粉|穀粒|精白粒|玄穀|塩蔵|漬|つくだ煮|甘露煮|油漬|バター|クリーム|ラード',
  );

  //
  // 表記ゆれで見逃した乾物などを拾うため、もう1つ条件を足している。
  // 「1食分」の目安を用意していない食品は、100gあたり250kcal以下のものだけを対象にする
  // (乾物・未調理の穀類・ナッツ・油脂は100gあたりのエネルギーが高く、100gは食べないため)。
  bool isRecommendable(FoodInfo info) {
    final f = info.food;
    if (!_recommendCategories.contains(f.category)) return false;
    if (_notReadyToEat.hasMatch(f.name) || _rareParts.hasMatch(f.name)) {
      return false;
    }
    if (_isRawMeat(f)) return false; // 生の肉はおすすめしない
    final hasServing = f.servingLabel != '100g';
    return hasServing || (info.per100g['kcal'] ?? 0) <= 250;
  }

  // 食品を検索する。語は空白区切りで「すべて含む」条件(例: "鶏 むね")。
  // 結果は名前の先頭で一致するもの・名前が短いものを優先し、最大 limit 件だけ返す。
  // total は条件に合った全件数(画面に「ほか○件」と出すため)。
  //
  // priorityFoodIds(マイ食事リストに入っている食品の番号。loadMealListFoodIds の結果)を渡すと、
  // それらの食品を、ほかの並び順の補正より強く、先頭に出す。
  FoodSearchResult searchFoods(
    List<FoodInfo> foods,
    String query, {
    int limit = 60,
    Set<int> priorityFoodIds = const {},
  }) {
    final terms = searchTerms(query);
    if (terms.isEmpty) return const FoodSearchResult(foods: [], total: 0);

    final hits = [
      for (final f in foods)
        if (matchesSearchKey(f.food.searchKey, terms)) f,
    ];
    // 並べ替えの比較のたびに順位を計算し直さないよう、先に1回だけ計算する。
    final ranked = [
      for (final f in hits)
        (
          f,
          searchRank(
            f.food.searchKey,
            f.food.name,
            terms,
            bias:
                _rankBias(f.food) +
                (priorityFoodIds.contains(f.food.id) ? -5000 : 0),
          ),
        ),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return FoodSearchResult(
      foods: [for (final r in ranked.take(limit)) r.$1],
      total: hits.length,
    );
  }

  // マイ食事リストに書いてある、食品ごとの量。食品の番号 → 量の一覧。
  // 食品の並びは、新しく作ったリストの食品が先で、同じリストの中では、リストに並べた順(重複なし)。
  // 量の一覧は、同じ食品が複数のリストにある時、新しいリストの量が先。同じ量は1つにまとめる
  // (最初に出てきたリストの名前を付ける)。
  Future<Map<int, List<ListedAmount>>> loadMealListAmounts() async {
    final rows =
        await (db.select(db.mealListItems)..orderBy([
              (t) => OrderingTerm.desc(t.listId),
              (t) => OrderingTerm.asc(t.orderIndex),
            ]))
            .get();
    final listNames = {
      for (final l in await db.select(db.mealLists).get()) l.id: l.name,
    };

    final result = <int, List<ListedAmount>>{};
    for (final r in rows) {
      final amounts = result[r.foodId] ??= [];
      if (amounts.any((a) => a.grams == r.quantityG)) continue;
      amounts.add(
        ListedAmount(grams: r.quantityG, listName: listNames[r.listId] ?? ''),
      );
    }
    return result;
  }

  // マイ食事リストに入っている食品の番号(重複なし。並びは loadMealListAmounts と同じ)。
  Future<List<int>> loadMealListFoodIds() async =>
      (await loadMealListAmounts()).keys.toList();

  // 食品の番号([ids]。loadMealListFoodIds の結果)に当たる食品を、その順番のまま取り出す。
  // 検索に出せる食品([foods])の中からだけ選ぶので、削除した自分の食品や、
  // 以前の動作確認用データ('legacy')は出ない。
  List<FoodInfo> mealListFoods(List<FoodInfo> foods, List<int> ids) {
    final byId = {for (final f in foods) f.food.id: f};
    return [
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  // 検索が空の時に出す「不足を補うおすすめ」の並び替え。
  //
  // 各食品の「1食分で、今足りていない微量栄養素をどれだけ満たせるか」を
  // (不足量を上限にして目標値で割った割合)の合計でスコア化し、高い順に並べる。
  // タグには、その食品が一番貢献する栄養素を表示する。
  //
  // おすすめに出すのは、そのまま食べる普通の食品だけ(isRecommendable を参照)。
  List<RecommendedFood> rankByDeficit(
    List<FoodInfo> foods,
    NutritionTargets targets,
    NutrientAmounts eaten,
  ) {
    final remaining = <String, double>{
      for (final e in targets.micro.entries)
        e.key: (e.value - (eaten[e.key] ?? 0)).clamp(0, double.infinity),
    };

    final scored = <(RecommendedFood, double)>[];
    for (final info in foods.where(isRecommendable)) {
      var score = 0.0;
      String? bestKey;
      var bestContribution = 0.0;
      for (final e in targets.micro.entries) {
        final left = remaining[e.key] ?? 0;
        if (left <= 0) continue;
        final gained = info.perServing(e.key).clamp(0, left);
        final contribution = gained / e.value;
        score += contribution;
        if (contribution > bestContribution) {
          bestContribution = contribution;
          bestKey = e.key;
        }
      }

      String? tag;
      if (bestKey != null && bestContribution > 0.02) {
        final label = nutrientLabels[bestKey]!;
        final amount = info.perServing(bestKey);
        final amountText = amount >= 10
            ? amount.round().toString()
            : amount.toStringAsFixed(1);
        tag = '${label.$1} +$amountText${label.$2}';
      }
      scored.add((RecommendedFood(info: info, tag: tag), score));
    }

    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.map((e) => e.$1).toList();
  }

  // ---- 食事記録 ----

  // 指定した日の食事の記録(食べた時刻の順)。
  Future<List<MealLog>> _mealLogsOfDay(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return (db.select(db.mealLogs)
          ..where(
            (t) =>
                t.eatenAt.isBiggerOrEqualValue(start) &
                t.eatenAt.isSmallerThanValue(end),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.eatenAt)]))
        .get();
  }

  // 指定した日の食事を、食品と量つきで読む(「昨日の食事をコピー」用)。
  // 削除した自分の食品('retired')は、コピーしても使えないので除く。
  // 食品がすべて除かれた食事は、含めない。
  Future<List<PastMeal>> loadMealsToCopy(DateTime day) async {
    final logs = await _mealLogsOfDay(day);
    if (logs.isEmpty) return [];

    final allItems =
        await (db.select(db.mealLogItems)
              ..where((t) => t.mealLogId.isIn(logs.map((l) => l.id).toList()))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    final foods = await loadFoodsByIds({for (final i in allItems) i.foodId});

    final meals = <PastMeal>[];
    for (final log in logs) {
      final items = <DraftItem>[
        for (final item in allItems)
          if (item.mealLogId == log.id &&
              foods[item.foodId] != null &&
              foods[item.foodId]!.food.source != sourceRetired)
            DraftItem(food: foods[item.foodId]!, quantityG: item.quantityG),
      ];
      if (items.isEmpty) continue;
      meals.add(PastMeal(id: log.id, eatenAt: log.eatenAt, items: items));
    }
    return meals;
  }

  // 指定した日の食事と合計摂取量。
  Future<DayIntake> loadDayIntake(DateTime day) async {
    final logs = await _mealLogsOfDay(day);

    if (logs.isEmpty) {
      return const DayIntake(totals: {}, meals: []);
    }

    // この日の食事の中身をまとめて読み、使われている食品だけを引く。
    final allItems = await (db.select(
      db.mealLogItems,
    )..where((t) => t.mealLogId.isIn(logs.map((l) => l.id).toList()))).get();
    final foods = await loadFoodsByIds({for (final i in allItems) i.foodId});
    final totals = <String, double>{};
    final meals = <MealEntry>[];

    for (final log in logs) {
      final itemRows = allItems.where((i) => i.mealLogId == log.id);
      final views = <MealItemView>[];
      for (final item in itemRows) {
        final info = foods[item.foodId];
        if (info == null) continue;
        for (final key in nutrientLabels.keys) {
          totals[key] =
              (totals[key] ?? 0) + info.amountFor(key, item.quantityG);
        }
        views.add(
          MealItemView(
            name: info.food.name,
            quantityG: item.quantityG,
            kcal: info.amountFor('kcal', item.quantityG),
            p: info.amountFor('p', item.quantityG),
          ),
        );
      }
      meals.add(MealEntry(id: log.id, eatenAt: log.eatenAt, items: views));
    }

    return DayIntake(totals: totals, meals: meals);
  }

  Future<void> saveMeal(List<DraftItem> items, DateTime eatenAt) async {
    if (items.isEmpty) return;
    // ログ本体と中身を同時に保存する(途中で失敗して中身だけ欠ける、を防ぐ)。
    await db.transaction(() async {
      final logId = await db
          .into(db.mealLogs)
          .insert(MealLogsCompanion.insert(eatenAt: eatenAt));
      for (final item in items) {
        await db
            .into(db.mealLogItems)
            .insert(
              MealLogItemsCompanion.insert(
                mealLogId: logId,
                foodId: item.food.food.id,
                quantityG: item.quantityG,
              ),
            );
      }
    });
  }

  Future<void> deleteMeal(int mealLogId) async {
    await db.transaction(() async {
      await (db.delete(
        db.mealLogItems,
      )..where((t) => t.mealLogId.equals(mealLogId))).go();
      await (db.delete(db.mealLogs)..where((t) => t.id.equals(mealLogId))).go();
    });
  }

  // ---- 食事マイリスト ----

  Stream<List<MealList>> watchMealLists() => db.select(db.mealLists).watch();

  Future<List<DraftItem>> loadMealListItems(int listId) async {
    final rows =
        await (db.select(db.mealListItems)
              ..where((t) => t.listId.equals(listId))
              ..orderBy([(t) => OrderingTerm.asc(t.orderIndex)]))
            .get();
    final foods = await loadFoodsByIds({for (final r in rows) r.foodId});
    return [
      for (final r in rows)
        if (foods[r.foodId] != null)
          DraftItem(food: foods[r.foodId]!, quantityG: r.quantityG),
    ];
  }

  Future<void> saveMealList(String name, List<DraftItem> items) async {
    if (items.isEmpty) return;
    await db.transaction(() async {
      final listId = await db
          .into(db.mealLists)
          .insert(MealListsCompanion.insert(name: name));
      for (var i = 0; i < items.length; i++) {
        await db
            .into(db.mealListItems)
            .insert(
              MealListItemsCompanion.insert(
                listId: listId,
                foodId: items[i].food.food.id,
                quantityG: items[i].quantityG,
                orderIndex: i,
              ),
            );
      }
    });
  }

  // ---- 食事マイリストの管理(作成・名前変更・削除・食品の追加/変更/削除) ----

  // 空のマイリストを作る。作ったリストの番号を返す。
  Future<int> createMealList(String name) =>
      db.into(db.mealLists).insert(MealListsCompanion.insert(name: name));

  // マイリストを1つ読む(名前を出すため)。無い時は null。
  Future<MealList?> loadMealList(int listId) => (db.select(
    db.mealLists,
  )..where((t) => t.id.equals(listId))).getSingleOrNull();

  Future<void> renameMealList(int listId, String name) async {
    await (db.update(db.mealLists)..where((t) => t.id.equals(listId))).write(
      MealListsCompanion(name: Value(name)),
    );
  }

  // マイリストを、中身の食品ごと削除する。
  // 中身の行(meal_list_items)を先に消してから、リスト本体を消す(参照が残らないように)。
  Future<void> deleteMealList(int listId) async {
    await db.transaction(() async {
      await (db.delete(
        db.mealListItems,
      )..where((t) => t.listId.equals(listId))).go();
      await (db.delete(db.mealLists)..where((t) => t.id.equals(listId))).go();
    });
  }

  // 編集画面用に、マイリストの中身を行の番号つきで読む。
  Future<List<MealListEntry>> loadMealListEntries(int listId) async {
    final rows =
        await (db.select(db.mealListItems)
              ..where((t) => t.listId.equals(listId))
              ..orderBy([(t) => OrderingTerm.asc(t.orderIndex)]))
            .get();
    final foods = await loadFoodsByIds({for (final r in rows) r.foodId});
    return [
      for (final r in rows)
        if (foods[r.foodId] != null)
          MealListEntry(
            itemId: r.id,
            food: foods[r.foodId]!,
            quantityG: r.quantityG,
          ),
    ];
  }

  // マイリストの末尾に食品を1つ足す。
  Future<void> addMealListItem(
    int listId,
    FoodInfo food,
    double quantityG,
  ) async {
    final existing = await (db.select(
      db.mealListItems,
    )..where((t) => t.listId.equals(listId))).get();
    final nextOrder = existing.isEmpty
        ? 0
        : existing.map((r) => r.orderIndex).reduce((a, b) => a > b ? a : b) + 1;
    await db
        .into(db.mealListItems)
        .insert(
          MealListItemsCompanion.insert(
            listId: listId,
            foodId: food.food.id,
            quantityG: quantityG,
            orderIndex: nextOrder,
          ),
        );
  }

  Future<void> updateMealListItemQuantity(int itemId, double quantityG) async {
    await (db.update(db.mealListItems)..where((t) => t.id.equals(itemId)))
        .write(MealListItemsCompanion(quantityG: Value(quantityG)));
  }

  Future<void> removeMealListItem(int itemId) async {
    await (db.delete(db.mealListItems)..where((t) => t.id.equals(itemId))).go();
  }

  // ---- 自分の食品(手入力)の登録・編集・削除 ----

  // 自分で登録した食品すべて(新しい順)。
  Future<List<FoodInfo>> loadCustomFoods() async {
    final rows =
        await (db.select(db.foods)
              ..where((t) => t.source.equals(sourceCustom))
              ..orderBy([(t) => OrderingTerm.desc(t.id)]))
            .get();
    return _attachNutrients(rows, onlyIds: {for (final r in rows) r.id});
  }

  // 自分の食品を保存する。foodId を渡すと、その食品を上書きする(編集)。
  // 栄養素は「100gあたり」に換算して保存する(成分表の食品と同じ形にそろえるため)。
  // 入力内容に問題がある時は ArgumentError を投げる(画面側で validateCustomFood を先に呼ぶ想定)。
  Future<FoodInfo> saveCustomFood(CustomFoodInput input, {int? foodId}) async {
    final error = validateCustomFood(input);
    if (error != null) throw ArgumentError(error);

    final name = input.name.trim();
    final per100g = toPer100g(input);

    final id = await db.transaction(() async {
      final nutrientIdByKey = {
        for (final n in await db.select(db.nutrients).get()) n.key: n.id,
      };

      int savedId;
      if (foodId == null) {
        savedId = await db
            .into(db.foods)
            .insert(
              FoodsCompanion.insert(
                name: name,
                servingLabel: servingLabelOf(input),
                servingG: input.servingG,
                source: const Value(sourceCustom),
                category: const Value(customFoodCategory),
                // アップデート時の作り直し(rebuildSearchKeys)と同じ作り方にそろえる(食品群も渡す)。
                searchKey: Value(
                  buildSearchKey(name, category: customFoodCategory),
                ),
              ),
            );
      } else {
        savedId = foodId;
        await (db.update(db.foods)..where((t) => t.id.equals(foodId))).write(
          FoodsCompanion(
            name: Value(name),
            servingLabel: Value(servingLabelOf(input)),
            servingG: Value(input.servingG),
            searchKey: Value(
              buildSearchKey(name, category: customFoodCategory),
            ),
          ),
        );
        // 編集の時は、古い栄養素の行を消して入れ直す(消した栄養素が残らないように)。
        await (db.delete(
          db.foodNutrients,
        )..where((t) => t.foodId.equals(foodId))).go();
      }

      for (final e in per100g.entries) {
        await db
            .into(db.foodNutrients)
            .insert(
              FoodNutrientsCompanion.insert(
                foodId: savedId,
                nutrientId: nutrientIdByKey[e.key]!,
                amountPer100g: e.value,
              ),
            );
      }
      return savedId;
    });

    return (await loadFoodsByIds({id}))[id]!;
  }

  // 自分の食品を削除する。
  // 食事の記録・マイリストで使われている食品は、履歴を壊さないよう「削除済み(retired)」にして残し、
  // 検索や一覧には出さない。どこでも使われていない食品は、完全に削除する。
  Future<void> deleteCustomFood(int foodId) async {
    await db.transaction(() async {
      final inLogs =
          await (db.select(db.mealLogItems)
                ..where((t) => t.foodId.equals(foodId))
                ..limit(1))
              .get();
      final inLists =
          await (db.select(db.mealListItems)
                ..where((t) => t.foodId.equals(foodId))
                ..limit(1))
              .get();
      if (inLogs.isNotEmpty || inLists.isNotEmpty) {
        await (db.update(db.foods)..where((t) => t.id.equals(foodId))).write(
          const FoodsCompanion(source: Value(sourceRetired)),
        );
      } else {
        await (db.delete(
          db.foodNutrients,
        )..where((t) => t.foodId.equals(foodId))).go();
        await (db.delete(db.foods)..where((t) => t.id.equals(foodId))).go();
      }
    });
  }
}
