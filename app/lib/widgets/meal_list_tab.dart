import 'package:flutter/material.dart';

import '../data/meal_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';

// --- 食事を記録する画面の「マイリスト」タブ ---
//
// 上に「リストを管理」(作成・編集・削除)、下にマイリストの一覧を出す。
// meal_record_screen.dart から切り出した部品。「管理を開く」と「リストの食品を下書きに入れる」の
// 中身は、画面本体が持ち、この部品は「押された」ことを知らせるだけ。
class MealListTab extends StatelessWidget {
  const MealListTab({
    super.key,
    required this.repo,
    required this.onOpenManage,
    required this.onAddItems,
  });

  // マイリストの一覧と、リストごとの食品を読み出すために使う。
  final MealRepository repo;

  // 「リストを管理」が押された。
  final VoidCallback onOpenManage;

  // 「追加」が押された。そのリストの食品(リストに書いてある量つき)を渡す。
  final void Function(List<DraftItem> items) onAddItems;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onOpenManage,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('リストを管理'),
          ),
        ),
        _myListBody(),
      ],
    );
  }

  Widget _myListBody() {
    return StreamBuilder<List<MealList>>(
      stream: repo.watchMealLists(),
      builder: (context, snapshot) {
        final lists = snapshot.data ?? const [];
        if (lists.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                'マイリストはまだありません。\n食品を追加して「この内容をマイリストに保存」するか、\n「リストを管理」から作れます',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textTertiary),
              ),
            ),
          );
        }
        return Column(
          children: [
            for (final list in lists)
              FutureBuilder<List<DraftItem>>(
                future: repo.loadMealListItems(list.id),
                builder: (context, itemsSnap) {
                  final items = itemsSnap.data ?? const [];
                  final kcal = items.fold<double>(
                    0,
                    (a, b) => a + b.amount('kcal'),
                  );
                  final p = items.fold<double>(0, (a, b) => a + b.amount('p'));
                  return Card(
                    child: ListTile(
                      title: Text(list.name),
                      subtitle: Text(
                        '${items.map((e) => e.food.food.name).join('、')}\n'
                        '${kcal.round()}kcal · P ${p.round()}g',
                      ),
                      isThreeLine: true,
                      trailing: FilledButton.tonal(
                        onPressed: items.isEmpty
                            ? null
                            : () => onAddItems(items),
                        child: const Text('追加'),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}
