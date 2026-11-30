import 'package:flutter/material.dart';

import '../data/meal_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import 'custom_food_form_screen.dart';

// --- 自分の食品の管理画面 ---
//
// 自分で登録した食品の一覧。タップして編集、削除、新しく登録ができる。
class CustomFoodManageScreen extends StatefulWidget {
  const CustomFoodManageScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<CustomFoodManageScreen> createState() => _CustomFoodManageScreenState();
}

class _CustomFoodManageScreenState extends State<CustomFoodManageScreen> {
  late final MealRepository _repo = MealRepository(widget.database);
  List<FoodInfo> _foods = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final foods = await _repo.loadCustomFoods();
    if (!mounted) return;
    setState(() {
      _foods = foods;
      _loading = false;
    });
  }

  Future<void> _openForm({FoodInfo? editing}) async {
    await Navigator.push<FoodInfo>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CustomFoodFormScreen(database: widget.database, editing: editing),
      ),
    );
    await _load();
  }

  Future<void> _confirmDelete(FoodInfo info) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${info.food.name}」を削除しますか?'),
        content: const Text('検索には出なくなります。これまでに記録した食事の内容は変わりません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.deleteCustomFood(info.food.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('自分の食品の管理')),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _foods.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        '自分の食品はまだありません。\n下のボタンから登録できます',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final info in _foods)
                        Card(
                          child: ListTile(
                            title: Text(info.food.name),
                            subtitle: Text(
                              '${info.food.servingLabel} · '
                              '${info.perServing('kcal').round()}kcal · '
                              'P ${info.perServing('p').round()}g',
                            ),
                            onTap: () => _openForm(editing: info),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'この食品を削除',
                              onPressed: () => _confirmDelete(info),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => _openForm(),
                  child: const Text('＋ 自分の食品を登録'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
