import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../data/workout_repository.dart';
import '../database/app_database.dart';
import '../widgets/workout_group_card.dart';

// --- セット記録画面 ---
//
// 1回のトレーニング(WorkoutSession)の中で、種目ごとのセットを記録していく画面。
// docs/design/README.md 「5. セット記録」に対応する、今回の実装で一番複雑な画面。
//
// 設計方針: DB上の正規化されたテーブル(groups/sets/assists)をそのまま画面に出すと
// 扱いづらいので、読み込み時に「画面表示用のまとまり」(GroupVM/SetVM)に組み立て直し、
// 以後はこのローカル状態を正として編集 → 都度DBへ書き込む、という流れにしている。
// (README: 「セット記録は1セットごとに即保存」という要件に対応)
class WorkoutLoggingScreen extends StatefulWidget {
  const WorkoutLoggingScreen({
    super.key,
    required this.database,
    required this.sessionId,
  });

  final AppDatabase database;
  final int sessionId;

  @override
  State<WorkoutLoggingScreen> createState() => _WorkoutLoggingScreenState();
}

class _WorkoutLoggingScreenState extends State<WorkoutLoggingScreen> {
  // 筋トレの記録の読み書きは、画面から直接DBを触らず、この担当クラスに任せる。
  late final WorkoutRepository _repo = WorkoutRepository(widget.database);

  List<GroupVM>? _groups;
  bool _restEnabled = true;

  // 同時に走らせるレストタイマーは1つだけ、という前提(README通り)。
  Timer? _restTimer;
  int? _activeRestSetId;
  int _restRemaining = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    for (final g in _groups ?? const <GroupVM>[]) {
      for (final s in g.sets) {
        s.weightController.dispose();
        s.repsController.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    final loaded = await _repo.loadSessionGroups(widget.sessionId);

    final groups = <GroupVM>[];
    for (final g in loaded) {
      final exercise = g.exercise;

      final previous = await _repo.loadPreviousSets(
        exerciseId: exercise.id,
        excludeSessionId: widget.sessionId,
      );

      final sets = <SetVM>[];
      for (var i = 0; i < g.sets.length; i++) {
        final row = g.sets[i].set;
        final prev = i < previous.length ? previous[i] : null;
        sets.add(SetVM(
          id: row.id,
          weightController:
              TextEditingController(text: _formatNum(row.weightKg)),
          repsController: TextEditingController(text: row.reps.toString()),
          isDone: row.isDone,
          previousLabel: prev == null
              ? '—'
              : '${_formatNum(prev.weightKg)}×${prev.reps}',
          previousWeight: prev?.weightKg,
          assist: g.sets[i].assist,
        ));
      }

      groups.add(GroupVM(
        groupId: g.group.id,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        setType: setTypeForGroupType(g.group.groupType),
        sets: sets,
      ));
    }

    if (mounted) setState(() => _groups = groups);
  }

  Future<void> _persistSet(SetVM set) async {
    final weight = double.tryParse(set.weightController.text) ?? 0;
    final reps = int.tryParse(set.repsController.text) ?? 0;
    await _repo.updateSet(
      set.id,
      weightKg: weight,
      reps: reps,
      isDone: set.isDone,
    );
  }

  Future<void> _toggleDone(SetVM set) async {
    setState(() => set.isDone = !set.isDone);
    await _persistSet(set);
  }

  Future<void> _addSet(GroupVM group) async {
    final last = group.sets.last;
    final newId = await _repo.addSet(
      groupId: group.groupId,
      exerciseId: group.exerciseId,
      orderInGroup: group.sets.length,
      weightKg: double.tryParse(last.weightController.text) ?? 0,
      reps: int.tryParse(last.repsController.text) ?? 0,
    );
    setState(() {
      group.sets.add(SetVM(
        id: newId,
        weightController:
            TextEditingController(text: last.weightController.text),
        repsController: TextEditingController(text: last.repsController.text),
        isDone: false,
        previousLabel: '—',
        previousWeight: null,
        assist: null,
      ));
    });
  }

  Future<void> _changeSetType(GroupVM group, String setType) async {
    setState(() => group.setType = setType);
    await _repo.updateGroupType(
      group.groupId,
      groupTypeForSetType(setType),
    );
  }

  void _startRest(SetVM set, {int seconds = 90}) {
    _restTimer?.cancel();
    setState(() {
      _activeRestSetId = set.id;
      _restRemaining = seconds;
    });
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_restRemaining <= 1) {
        timer.cancel();
        setState(() {
          _restRemaining = 0;
          _activeRestSetId = null;
        });
      } else {
        setState(() => _restRemaining -= 1);
      }
    });
  }

  void _skipRest() {
    _restTimer?.cancel();
    setState(() => _activeRestSetId = null);
  }

  Future<void> _openAssistSheet(SetVM set) async {
    final reps = int.tryParse(set.repsController.text) ?? 0;
    var scope = set.assist?.scope ?? 'part';
    var assistedReps = set.assist?.assistedReps ?? 0;
    var assistedBy = set.assist?.assistedBy ?? 'partner';
    final memoController =
        TextEditingController(text: set.assist?.memo ?? '');

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('フォーストレップ（補助レップ）',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'part', label: Text('最後の数回だけ補助')),
                      ButtonSegment(value: 'full', label: Text('セット全体を補助')),
                    ],
                    selected: {scope},
                    onSelectionChanged: (s) =>
                        setSheetState(() => scope = s.first),
                  ),
                  const SizedBox(height: 12),
                  if (scope == 'part') ...[
                    Row(
                      children: [
                        const Text('補助してもらった回数'),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: assistedReps > 0
                              ? () => setSheetState(() => assistedReps -= 1)
                              : null,
                        ),
                        Text('$assistedReps'),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => setSheetState(() => assistedReps += 1),
                        ),
                      ],
                    ),
                    Text(
                      '自力 ${(reps - assistedReps).clamp(0, reps)}回 '
                      '＋ 補助 $assistedReps回 = 計 $reps回',
                      style: const TextStyle(color: AppColors.textTertiary, fontSize: 12),
                    ),
                  ] else
                    Text(
                      'このセットの $reps回 すべてを補助ありとして記録します'
                      '（自己ベスト・前回比較の対象から除外）',
                      style: const TextStyle(color: AppColors.textTertiary, fontSize: 12),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: assistByLabels.entries
                        .map(
                          (e) => ChoiceChip(
                            label: Text(e.value),
                            selected: assistedBy == e.key,
                            onSelected: (_) =>
                                setSheetState(() => assistedBy = e.key),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: memoController,
                    decoration: const InputDecoration(labelText: 'メモ'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (set.assist != null)
                        TextButton(
                          onPressed: () async {
                            await _repo.deleteAssist(set.assist!.id);
                            setState(() => set.assist = null);
                            if (context.mounted) Navigator.pop(context);
                          },
                          child: const Text('補助なしに戻す'),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('閉じる'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          await _saveAssist(
                            set,
                            scope: scope,
                            assistedReps: scope == 'part' ? assistedReps : reps,
                            assistedBy: assistedBy,
                            memo: memoController.text.trim(),
                          );
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _saveAssist(
    SetVM set, {
    required String scope,
    required int assistedReps,
    required String assistedBy,
    required String memo,
  }) async {
    // そのセットに補助がまだ無ければ追加、あれば上書きして、保存した行を受け取る。
    final saved = await _repo.saveAssist(
      setId: set.id,
      existingAssistId: set.assist?.id,
      scope: scope,
      assistedReps: assistedReps,
      assistedBy: assistedBy,
      memo: memo,
    );
    setState(() => set.assist = saved);
  }

  Future<void> _pause() async {
    // 「中断して保存」: endedAt はセットせず、セッションを開いたまま画面だけ閉じる。
    // ここまでのセットは既に1セットごとに保存済みなので、追加の書き込みは不要。
    if (mounted) Navigator.pop(context);
  }

  Future<void> _finish() async {
    await _repo.completeSession(widget.sessionId);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _pause,
          tooltip: '中断して保存',
        ),
        title: const Text('● 記録中'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const Text('レスト', style: TextStyle(fontSize: 12)),
                Switch(
                  value: _restEnabled,
                  onChanged: (v) => setState(() => _restEnabled = v),
                ),
              ],
            ),
          ),
        ],
      ),
      body: groups == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_activeRestSetId != null)
                  Container(
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    child: Row(
                      children: [
                        Text(
                          '残り ${(_restRemaining ~/ 60).toString().padLeft(1, '0')}:'
                          '${(_restRemaining % 60).toString().padLeft(2, '0')}',
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: _skipRest,
                          child: const Text('スキップ'),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final group in groups)
                        GroupCard(
                          group: group,
                          restEnabled: _restEnabled,
                          activeRestSetId: _activeRestSetId,
                          restRemaining: _restRemaining,
                          onToggleDone: _toggleDone,
                          onAddSet: () => _addSet(group),
                          onChangeSetType: (t) => _changeSetType(group, t),
                          onWeightChanged: (set) {
                            // 重量が変わると、前回との比較の印(↑・↓)も変わるので、画面を作り直す。
                            setState(() {});
                            _persistSet(set);
                          },
                          onRepsChanged: (set) => _persistSet(set),
                          onStartRest: _startRest,
                          onOpenAssist: _openAssistSheet,
                        ),
                      const SizedBox(height: 80),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _finish,
                        child: const Text('トレーニングを終了'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

String _formatNum(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toString();
}
