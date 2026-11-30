import 'package:flutter/material.dart';

import '../data/meal_repository.dart';
import '../theme/app_theme.dart';

// --- 食事を記録する画面の「下書き」部分 ---
//
// 「このミールに追加済み」の一覧と、「マイリストに保存」「記録する」のボタン。
// meal_record_screen.dart から切り出した、表示だけの部品。下書きのデータと、
// 量を直す・消す・保存する・記録するの中身は、画面本体が持ち、この部品は「押された」ことを知らせるだけ。
class MealDraftSection extends StatelessWidget {
  const MealDraftSection({
    super.key,
    required this.draft,
    required this.savedList,
    required this.onEditQuantity,
    required this.onRemove,
    required this.onSaveAsList,
    required this.onRecord,
  });

  // 下書き(まだ記録していない、追加済みの食品)。
  final List<DraftItem> draft;

  // 「マイリストに保存しました」の表示中か。
  final bool savedList;

  final void Function(DraftItem item) onEditQuantity;
  final void Function(DraftItem item) onRemove;
  final VoidCallback onSaveAsList;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    final kcal = draft.fold<double>(0, (a, b) => a + b.amount('kcal'));
    final p = draft.fold<double>(0, (a, b) => a + b.amount('p'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'このミールに追加済み',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        if (draft.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '食品を追加するとここに並びます',
              style: TextStyle(color: AppColors.textTertiary),
            ),
          ),
        for (final item in draft)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(item.food.food.name),
            subtitle: Text(
              '${item.quantityG.round()}g · ${item.amount('kcal').round()}kcal · '
              'P ${item.amount('p').round()}g',
            ),
            onTap: () => onEditQuantity(item),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => onRemove(item),
            ),
          ),
        if (draft.isNotEmpty) ...[
          const Divider(),
          Text(
            '合計 ${kcal.round()}kcal · P ${p.round()}g',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: savedList ? null : onSaveAsList,
            child: Text(savedList ? 'マイリストに保存しました' : 'この内容をマイリストに保存'),
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: draft.isEmpty ? null : onRecord,
            child: const Text('記録する'),
          ),
        ),
      ],
    );
  }
}
