import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../database/app_database.dart';
import '../screens/my_training_list_edit_screen.dart' show setTypeOptions;
import '../theme/app_theme.dart';

// --- セット記録画面の部品 ---
//
// workout_logging_screen.dart から切り出した、種目ごとのカード(GroupCard)・1セットの行(SetRow)と、
// それらが使う画面表示用のデータ(GroupVM / SetVM)。
// 画面本体は、読み込み時にDBの内容をこのデータに組み立て直し、以後はこれを正として編集する。

const Map<String, String> assistByLabels = {
  'partner': 'パートナー',
  'trainer': 'トレーナー',
  'self': 'セルフ（片手補助）',
};

class GroupVM {
  GroupVM({
    required this.groupId,
    required this.exerciseId,
    required this.exerciseName,
    required this.setType,
    required this.sets,
  });

  final int groupId;
  final int exerciseId;
  final String exerciseName;
  String setType;
  final List<SetVM> sets;
}

class SetVM {
  SetVM({
    required this.id,
    required this.weightController,
    required this.repsController,
    required this.isDone,
    required this.previousLabel,
    required this.previousWeight,
    required this.assist,
  });

  final int id;
  final TextEditingController weightController;
  final TextEditingController repsController;
  bool isDone;
  String previousLabel;
  double? previousWeight;
  WorkoutSetAssist? assist;
}

class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.restEnabled,
    required this.activeRestSetId,
    required this.restRemaining,
    required this.onToggleDone,
    required this.onAddSet,
    required this.onChangeSetType,
    required this.onWeightChanged,
    required this.onRepsChanged,
    required this.onStartRest,
    required this.onOpenAssist,
  });

  final GroupVM group;
  final bool restEnabled;
  final int? activeRestSetId;
  final int restRemaining;
  final void Function(SetVM set) onToggleDone;
  final VoidCallback onAddSet;
  final void Function(String setType) onChangeSetType;
  final void Function(SetVM set) onWeightChanged;
  final void Function(SetVM set) onRepsChanged;
  final void Function(SetVM set, {int seconds}) onStartRest;
  final void Function(SetVM set) onOpenAssist;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(group.exerciseName,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                DropdownButton<String>(
                  value: group.setType,
                  items: setTypeOptions
                      .map((t) => DropdownMenuItem(
                          value: t, child: Text('$t セット')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onChangeSetType(v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < group.sets.length; i++)
              SetRow(
                index: i + 1,
                set: group.sets[i],
                restEnabled: restEnabled,
                isResting:
                    activeRestSetId == group.sets[i].id,
                restRemaining: restRemaining,
                onToggleDone: () => onToggleDone(group.sets[i]),
                onWeightChanged: () => onWeightChanged(group.sets[i]),
                onRepsChanged: () => onRepsChanged(group.sets[i]),
                onStartRest: () => onStartRest(group.sets[i]),
                onOpenAssist: () => onOpenAssist(group.sets[i]),
              ),
            TextButton(
              onPressed: onAddSet,
              child: const Text('＋ セットを追加'),
            ),
          ],
        ),
      ),
    );
  }
}

class SetRow extends StatelessWidget {
  const SetRow({
    super.key,
    required this.index,
    required this.set,
    required this.restEnabled,
    required this.isResting,
    required this.restRemaining,
    required this.onToggleDone,
    required this.onWeightChanged,
    required this.onRepsChanged,
    required this.onStartRest,
    required this.onOpenAssist,
  });

  final int index;
  final SetVM set;
  final bool restEnabled;
  final bool isResting;
  final int restRemaining;
  final VoidCallback onToggleDone;
  final VoidCallback onWeightChanged;
  final VoidCallback onRepsChanged;
  final VoidCallback onStartRest;
  final VoidCallback onOpenAssist;

  @override
  Widget build(BuildContext context) {
    final hasAssist = set.assist != null;
    // 前回(同じ種目・同じ番号のセット)との重量の比較。重量だけで比べる。
    // 重量が未入力・0の時は、印を出さない(マイトレから始めた直後は0なので、
    // 全セットに「↓」が出てしまうのを避けるため)。
    final weight = double.tryParse(set.weightController.text) ?? 0;
    final previous = set.previousWeight;
    final up = previous != null && weight > previous;
    final down = previous != null && weight > 0 && weight < previous;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: onOpenAssist,
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: hasAssist
                      ? Theme.of(context).colorScheme.tertiaryContainer
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Text('$index', style: const TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: set.weightController,
                  textAlign: TextAlign.center,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  ],
                  decoration: const InputDecoration(
                      isDense: true, suffixText: 'kg'),
                  onChanged: (_) => onWeightChanged(),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: set.repsController,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      isDense: true, suffixText: '回'),
                  onChanged: (_) => onRepsChanged(),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 64,
                child: Text(
                  (up ? '↑' : (down ? '↓' : '')) + set.previousLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    // 重い(↑)は深緑、軽い(↓)はテラコッタ、同じ・前回なしは灰色。
                    color: up
                        ? Theme.of(context).colorScheme.primary
                        : (down ? AppColors.meal : AppColors.textTertiary),
                  ),
                ),
              ),
              IconButton(
                icon: Icon(
                  set.isDone ? Icons.check_circle : Icons.check_circle_outline,
                  color: set.isDone ? Theme.of(context).colorScheme.primary : null,
                ),
                onPressed: onToggleDone,
              ),
              if (restEnabled)
                SizedBox(
                  width: 48,
                  child: TextButton(
                    onPressed: onStartRest,
                    child: Text(
                      isResting ? '$restRemaining' : '休憩',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
            ],
          ),
          if (hasAssist)
            Padding(
              padding: const EdgeInsets.only(left: 32, top: 2),
              child: Text(
                set.assist!.scope == 'full'
                    ? 'セット全体を補助 · ${assistByLabels[set.assist!.assistedBy]}'
                    : '補助 +${set.assist!.assistedReps ?? 0}回 · '
                        '${assistByLabels[set.assist!.assistedBy]}',
                style: const TextStyle(fontSize: 11, color: AppColors.mealText),
              ),
            ),
        ],
      ),
    );
  }
}
