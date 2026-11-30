import 'package:flutter/material.dart';

import '../data/meal_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import 'meal_list_edit_screen.dart';

// --- 食事マイリストの管理画面 ---
//
// マイリストの一覧。新しいリストの作成、タップして編集、削除ができる。
// 食事を記録する画面の「マイリスト」タブにある「リストを管理」から開く。
class MealListManageScreen extends StatefulWidget {
  const MealListManageScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<MealListManageScreen> createState() => _MealListManageScreenState();
}

class _MealListManageScreenState extends State<MealListManageScreen> {
  late final MealRepository _repo = MealRepository(widget.database);

  Future<void> _create() async {
    final id = await createMealListWithDialog(context, _repo);
    if (id == null || !mounted) return;
    await _openEdit(id);
  }

  Future<void> _openEdit(int listId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MealListEditScreen(database: widget.database, listId: listId),
      ),
    );
    // 編集画面から戻ったら、中身(食品・合計kcal)の表示を読み直す。
    if (mounted) setState(() {});
  }

  Future<void> _confirmDelete(MealList list) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${list.name}」を削除しますか?'),
        content: const Text('リストの中身も一緒に削除されます。これまでに記録した食事は変わりません。'),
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
    if (ok == true) await _repo.deleteMealList(list.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('マイリストの管理')),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<MealList>>(
              stream: _repo.watchMealLists(),
              builder: (context, snapshot) {
                final lists = snapshot.data ?? const <MealList>[];
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (lists.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'マイリストはまだありません。\n下のボタンで作れます',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final list in lists)
                      FutureBuilder<List<DraftItem>>(
                        future: _repo.loadMealListItems(list.id),
                        builder: (context, itemsSnap) {
                          final items = itemsSnap.data ?? const <DraftItem>[];
                          final kcal = items.fold<double>(
                            0,
                            (a, b) => a + b.amount('kcal'),
                          );
                          return Card(
                            child: ListTile(
                              title: Text(list.name),
                              subtitle: Text(
                                items.isEmpty
                                    ? '食品なし'
                                    : '${items.map((e) => e.food.food.name).join('、')}\n'
                                          '${kcal.round()}kcal',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: items.isNotEmpty,
                              onTap: () => _openEdit(list.id),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'このリストを削除',
                                onPressed: () => _confirmDelete(list),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _create,
                  child: const Text('＋ 新しいリストを作成'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
