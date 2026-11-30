import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../data/my_training_repository.dart';
import '../data/workout_repository.dart';
import '../database/app_database.dart';
import 'my_training_list_edit_screen.dart';
import 'workout_logging_screen.dart';

// --- マイトレリスト一覧画面 ---
//
// よく使う種目の組み合わせ(MyTrainingLists + MyTrainingListItems)を
// 一覧表示し、「開始」でそのままトレーニングを始められるようにする画面。
class MyTrainingListScreen extends StatelessWidget {
  const MyTrainingListScreen({super.key, required this.database});

  final AppDatabase database;

  // マイトレの読み書きは、画面から直接DBを触らず、この担当クラスに任せる。
  MyTrainingRepository get _repo => MyTrainingRepository(database);

  Future<void> _createList(BuildContext context) async {
    final id = await _repo.createList();
    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              MyTrainingListEditScreen(database: database, listId: id),
        ),
      );
    }
  }

  // マイトレリストの内容から新しいWorkoutSessionを作り、セット記録画面に遷移する。
  // 「よく使う種目構成を、毎回入力し直さずワンタップで開始できる」というマイトレリストの
  // 目的(docs/requirements-fitness-app.md 2.1)を実現する部分。
  Future<void> _startFromList(BuildContext context, int listId) async {
    final items = await _repo.loadItems(listId);

    if (items.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('種目が登録されていません')),
        );
      }
      return;
    }

    // リストの中身から、トレーニング(種目ごとのまとまりと、セット数ぶんのセット)を作る。
    final sessionId = await WorkoutRepository(
      database,
    ).startSessionFromMyTraining(items);

    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              WorkoutLoggingScreen(database: database, sessionId: sessionId),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('マイトレ')),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'よく使うメニューを保存して、ワンタップで開始。'
                '「編集」で種目ごとのセット方式を選べます',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<MyTrainingList>>(
              stream: _repo.watchLists(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final lists = snapshot.data!;
                if (lists.isEmpty) {
                  return const Center(child: Text('まだマイトレリストがありません'));
                }
                return ListView.builder(
                  itemCount: lists.length,
                  itemBuilder: (context, i) {
                    final list = lists[i];
                    return _MyTrainingListTile(
                      database: database,
                      list: list,
                      onStart: () => _startFromList(context, list.id),
                      onEdit: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MyTrainingListEditScreen(
                            database: database,
                            listId: list.id,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton(
                onPressed: () => _createList(context),
                child: const Text('＋ 新しいリストを作成'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyTrainingListTile extends StatelessWidget {
  const _MyTrainingListTile({
    required this.database,
    required this.list,
    required this.onStart,
    required this.onEdit,
  });

  final AppDatabase database;
  final MyTrainingList list;
  final VoidCallback onStart;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(list.name,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            FutureBuilder<List<MyTrainingItemWithExercise>>(
              future: MyTrainingRepository(database).loadItemsWithExercises(
                list.id,
              ),
              builder: (context, snapshot) {
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const Text('種目未登録', style: TextStyle(color: AppColors.textTertiary));
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: items
                      .map(
                        (it) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Expanded(child: Text(it.exercise.name)),
                              Chip(
                                label: Text(it.item.setType,
                                    style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              const SizedBox(width: 6),
                              Text('${it.item.targetSets}セット × ${it.item.targetReps}回'),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(onPressed: onStart, child: const Text('開始')),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(onPressed: onEdit, child: const Text('編集')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
