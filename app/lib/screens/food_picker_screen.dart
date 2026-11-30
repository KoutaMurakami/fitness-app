import 'package:flutter/material.dart';

import '../data/custom_food.dart';
import '../data/meal_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import '../widgets/search_suggestions.dart';

// --- 食品を1つ選ぶ画面 ---
//
// 食品を検索して1つ選ぶだけの画面。選んだ食品(FoodInfo)を Navigator.pop で呼び出し元に返す。
// 種目選択画面(ExerciseSelectScreen)と同じ作りで、マイリストの編集など
// 「食べた記録」とは別の場面で食品を選びたい時に使う。
class FoodPickerScreen extends StatefulWidget {
  const FoodPickerScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<FoodPickerScreen> createState() => _FoodPickerScreenState();
}

class _FoodPickerScreenState extends State<FoodPickerScreen> {
  late final MealRepository _repo = MealRepository(widget.database);
  List<FoodInfo> _foods = [];
  // マイ食事リストに入っている食品の番号(検索結果の先頭に出すため)。
  Set<int> _mealListFoodIds = {};
  bool _loading = true;
  String _query = '';
  final _searchController = TextEditingController();

  // 画面に出す最大件数。約2,500品目を全部並べると重いので、絞り込みを促す。
  static const _maxShown = 40;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final foods = await _repo.loadSearchableFoods();
    final listFoodIds = await _repo.loadMealListFoodIds();
    if (!mounted) return;
    setState(() {
      _foods = foods;
      _mealListFoodIds = listFoodIds.toSet();
      _loading = false;
    });
  }

  // 検索欄に言葉を入れて検索する(予測候補のチップをタップした時)。
  void _searchFor(String term) {
    setState(() {
      _searchController.text = term;
      _searchController.selection = TextSelection.collapsed(
        offset: term.length,
      );
      _query = term;
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim();
    // マイ食事リストに入っている食品は、検索結果の先頭に出す。
    final result = q.isEmpty
        ? const FoodSearchResult(foods: [], total: 0)
        : _repo.searchFoods(
            _foods,
            q,
            limit: _maxShown,
            priorityFoodIds: _mealListFoodIds,
          );

    return Scaffold(
      appBar: AppBar(title: const Text('食品を選ぶ')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _searchController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '食品を検索(例: 鶏むね、ごはん、納豆)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
                if (q.isNotEmpty)
                  SearchSuggestions(
                    query: q,
                    extraTerms: [
                      for (final f in _foods)
                        if (f.food.source == sourceCustom) f.food.name,
                    ],
                    onSelected: _searchFor,
                  ),
                const SizedBox(height: 8),
                if (q.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        '食品名を入力してください',
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                    ),
                  )
                else if (result.foods.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('該当する食品がありません')),
                  ),
                for (final info in result.foods)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(info.food.name),
                    subtitle: Text(
                      '${info.food.category ?? ''} · ${info.food.servingLabel} · '
                      '${info.perServing('kcal').round()}kcal · '
                      'P ${info.perServing('p').round()}g',
                    ),
                    trailing: const Icon(Icons.add_circle_outline),
                    onTap: () => Navigator.pop(context, info),
                  ),
                if (result.total > result.foods.length)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'ほか ${result.total - result.foods.length} 件あります。語を足して絞り込んでください',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
