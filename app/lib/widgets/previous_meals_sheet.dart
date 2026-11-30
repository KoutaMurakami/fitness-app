import 'package:flutter/material.dart';

import '../data/meal_repository.dart';
import '../theme/app_theme.dart';

// --- 前の日の食事から、コピーする食事を選ぶシート ---
//
// 食事を記録する画面の「昨日の食事をコピー」で出す。
// 選んだ食事(複数も可)は、Navigator.pop で呼び出し元に返す。呼び出し側が、食品を量ごと下書きに入れる。
class PreviousMealsSheet extends StatelessWidget {
  const PreviousMealsSheet({
    super.key,
    required this.dayWord,
    required this.meals,
  });

  // 画面に出す日の呼び方(「昨日」か「前日」)。
  final String dayWord;
  final List<PastMeal> meals;

  String _timeOf(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$dayWordの食事をコピー',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              '追加する食事を選んでください。量はそのまま下書きに入ります(あとで直せます)',
              style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 12),
            if (meals.length > 1) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, meals),
                  child: Text('$dayWordのすべての食事を追加'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final meal in meals)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_timeOf(meal.eatenAt)} · ${meal.items.length}品 · '
                              '${meal.kcal.round()}kcal · P ${meal.p.round()}g',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              meal.items.map((e) => e.food.food.name).join('、'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textTertiary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.tonal(
                                onPressed: () => Navigator.pop(context, [meal]),
                                child: const Text('この食事を追加'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
