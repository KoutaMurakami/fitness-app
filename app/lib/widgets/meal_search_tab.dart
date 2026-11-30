import 'package:flutter/material.dart';

import '../data/custom_food.dart';
import '../data/meal_repository.dart';
import '../data/nutrition_targets.dart';
import '../theme/app_theme.dart';
import 'search_suggestions.dart';

// --- 食事を記録する画面の「検索」タブ ---
//
// 検索欄・予測候補・「自分の食品を登録/管理」のボタンと、食品の一覧(マイ食事リストの食品・
// 自分の食品・不足を補うおすすめ・検索結果)を出す。meal_record_screen.dart から切り出した部品。
// 食品のデータ・検索の言葉・検索欄のコントローラーは画面本体が持ち、
// 「追加」「登録」「管理」などの中身も画面本体にある。この部品は、受け取った値で一覧を組み立て、
// 「押された」「入力された」ことを知らせるだけ。
class MealSearchTab extends StatelessWidget {
  const MealSearchTab({
    super.key,
    required this.repo,
    required this.targets,
    required this.eaten,
    required this.foods,
    required this.listAmounts,
    required this.query,
    required this.searchController,
    required this.onQueryChanged,
    required this.onSearchFor,
    required this.onRegisterCustomFood,
    required this.onManageCustomFoods,
    required this.onAddFood,
  });

  // 食品の並べ替え・検索に使う。
  final MealRepository repo;

  // 栄養の目標と、「すでに食べた分 + 下書き」の合計。不足を補うおすすめの計算に使う。
  final NutritionTargets targets;
  final NutrientAmounts eaten;

  // 検索できる食品の全部。
  final List<FoodInfo> foods;

  // マイ食事リストに書いてある、食品ごとの量(食品の番号 → 量の一覧)。
  final Map<int, List<ListedAmount>> listAmounts;

  // 検索の言葉と、検索欄のコントローラー(画面本体が持つ)。
  final String query;
  final TextEditingController searchController;

  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSearchFor;
  final VoidCallback onRegisterCustomFood;
  final VoidCallback onManageCustomFoods;

  // 食品を下書きに追加する。grams を省くと、標準の1食分。
  final void Function(FoodInfo info, {double? grams}) onAddFood;

  // マイ食事リストに入っている食品の番号(新しいリストの食品が先)。
  List<int> get _mealListFoodIds => listAmounts.keys.toList();

  // 量を「45g」のように表す(小数は四捨五入)。
  String _gramsText(double grams) => '${grams.round()}g';

  // マイ食事リストに入っている食品の行。タップすると、**リストに書いた量**で下書きに追加する。
  // 右の「+」を押すと、量を選べる(ほかのリストの量・標準の1食分)。
  // リストの量と、追加する量がずれると、記録の意味がなくなるため。
  Widget _listedFoodTile(
    FoodInfo info,
    List<ListedAmount> amounts, {
    String? tag,
  }) {
    final main = amounts.first;
    final servingG = info.food.servingG;
    // 標準の1食分が、リストの量のどれとも違う時だけ、選択肢に出す。
    final addServing = !amounts.any((a) => a.grams == servingG);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(info.food.name),
      subtitle: Text(
        '${info.food.category ?? ''} · '
        '${_gramsText(main.grams)}(${main.listName}) · '
        '${info.amountFor('kcal', main.grams).round()}kcal · '
        'P ${info.amountFor('p', main.grams).round()}g'
        '${tag == null ? '' : '\n$tag'}',
      ),
      isThreeLine: tag != null,
      trailing: PopupMenuButton<double>(
        icon: const Icon(Icons.add_circle_outline),
        tooltip: '量を選んで追加',
        onSelected: (grams) => onAddFood(info, grams: grams),
        itemBuilder: (_) => [
          for (final a in amounts)
            PopupMenuItem(
              value: a.grams,
              child: Text('${_gramsText(a.grams)}(${a.listName}の量)'),
            ),
          if (addServing)
            PopupMenuItem(
              value: servingG,
              child: Text('標準の1食分 ${info.food.servingLabel}'),
            ),
        ],
      ),
      onTap: () => onAddFood(info, grams: main.grams),
    );
  }

  // 食品1件の行(名前・目安量・kcal・たんぱく質)。タップで下書きに追加する。
  Widget _foodTile(FoodInfo info, {String? tag}) {
    final amounts = listAmounts[info.food.id];
    if (amounts != null && amounts.isNotEmpty) {
      return _listedFoodTile(info, amounts, tag: tag);
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(info.food.name),
      subtitle: Text(
        '${info.food.category ?? ''} · ${info.food.servingLabel} · '
        '${info.perServing('kcal').round()}kcal · '
        'P ${info.perServing('p').round()}g'
        '${tag == null ? '' : '\n$tag'}',
      ),
      isThreeLine: tag != null,
      trailing: const Icon(Icons.add_circle_outline),
      onTap: () => onAddFood(info),
    );
  }

  // 画面に出す食品の最大件数。約2,500品目を全部並べると重いので、絞り込みを促す。
  static const _maxShown = 40;

  // マイ食事リストの食品を、検索が空の時に出す最大件数。多い時は、マイリストのタブから選べる。
  static const _maxListedShown = 10;

  // 食品の一覧の見出し(「マイ食事リストの食品」など)。
  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.textTertiary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    // 自分で登録した食品(新しい順)。
    final customFoods = [
      for (final f in foods)
        if (f.food.source == sourceCustom) f,
    ]..sort((a, b) => b.food.id.compareTo(a.food.id));

    // 検索が空の時は、上から「マイ食事リストの食品」「自分の食品」「不足を補うおすすめ」の順に出す。
    // 同じ食品を何度も並べないよう、上の段に出したものは下の段から除く。
    final listed = q.isEmpty
        ? repo.mealListFoods(foods, _mealListFoodIds)
        : const <FoodInfo>[];
    final listedShown = listed.take(_maxListedShown).toList();
    final shownAbove = {for (final f in listedShown) f.food.id};
    final customRest = [
      for (final f in customFoods)
        if (!shownAbove.contains(f.food.id)) f,
    ];

    final List<RecommendedFood> shown;
    final int total;
    if (q.isEmpty) {
      final ranked = [
        for (final r in repo.rankByDeficit(foods, targets, eaten))
          if (!shownAbove.contains(r.info.food.id)) r,
      ];
      shown = ranked.take(_maxShown).toList();
      total = ranked.length;
    } else {
      // マイ食事リストに入っている食品は、検索結果の先頭に出す。
      final result = repo.searchFoods(
        foods,
        q,
        limit: _maxShown,
        priorityFoodIds: _mealListFoodIds.toSet(),
      );
      shown = [for (final f in result.foods) RecommendedFood(info: f)];
      total = result.total;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: searchController,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: '食品を検索(例: 鶏むね、ごはん、納豆)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: onQueryChanged,
        ),
        // 入力中の言葉に合う、検索の予測候補。自分で登録した食品の名前も候補に入れる。
        if (q.isNotEmpty)
          SearchSuggestions(
            query: q,
            extraTerms: [for (final f in customFoods) f.food.name],
            onSelected: onSearchFor,
          ),
        Row(
          children: [
            TextButton.icon(
              onPressed: onRegisterCustomFood,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('自分の食品を登録'),
            ),
            if (customFoods.isNotEmpty)
              TextButton(
                onPressed: onManageCustomFoods,
                child: const Text('自分の食品を管理'),
              ),
          ],
        ),
        // 検索が空の時は、マイ食事リストに入っている食品を先頭に出す
        // (よく使う食品を、毎回探さなくても、すぐ追加できるように)。
        if (listedShown.isNotEmpty) ...[
          _sectionLabel('マイ食事リストの食品'),
          for (final info in listedShown) _foodTile(info),
          if (listed.length > listedShown.length)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'ほか ${listed.length - listedShown.length} 件は、「マイリスト」のタブから選べます',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
        // 次に、自分で登録した食品(プロテインなど、よく使う物)。
        if (q.isEmpty && customRest.isNotEmpty) ...[
          _sectionLabel('自分の食品'),
          for (final info in customRest.take(10)) _foodTile(info),
          const SizedBox(height: 8),
        ],
        if (q.isEmpty) _sectionLabel('不足を補うおすすめ'),
        if (shown.isEmpty && listedShown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                const Text('該当する食品がありません'),
                if (q.isNotEmpty)
                  TextButton(
                    onPressed: onRegisterCustomFood,
                    child: const Text('見つからない時は、自分の食品として登録できます'),
                  ),
              ],
            ),
          ),
        for (final r in shown) _foodTile(r.info, tag: r.tag),
        if (total > shown.length)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'ほか ${total - shown.length} 件あります。語を足して絞り込んでください',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textTertiary,
              ),
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            '食品成分: 文部科学省「日本食品標準成分表(八訂)増補2023年」(可食部100gあたりの値)',
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }
}
