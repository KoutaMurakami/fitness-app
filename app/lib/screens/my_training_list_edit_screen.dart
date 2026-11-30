import 'package:flutter/material.dart';

import '../data/exercise_repository.dart';
import '../data/my_training_repository.dart';
import '../database/app_database.dart';
import 'exercise_select_screen.dart';

// セット形式のチップ。種目選択・セット記録画面と共通の5種類。
// docs/design/README.md の setTypes() に対応。
const List<String> setTypeOptions = ['ストレート', 'ピラミッド', 'ドロップ', 'スーパー', 'ジャイアント'];

// --- マイトレリスト編集画面 ---
class MyTrainingListEditScreen extends StatefulWidget {
  const MyTrainingListEditScreen({
    super.key,
    required this.database,
    required this.listId,
  });

  final AppDatabase database;
  final int listId;

  @override
  State<MyTrainingListEditScreen> createState() =>
      _MyTrainingListEditScreenState();
}

class _MyTrainingListEditScreenState extends State<MyTrainingListEditScreen> {
  // マイトレの読み書きは、画面から直接DBを触らず、この担当クラスに任せる。
  late final MyTrainingRepository _repo = MyTrainingRepository(widget.database);
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _loadName();
  }

  Future<void> _loadName() async {
    final list = await _repo.loadList(widget.listId);
    _nameController.text = list.name;
    if (mounted) setState(() {});
  }

  Future<void> _saveName(String name) => _repo.renameList(widget.listId, name);

  Future<void> _addExercise() async {
    final exercise = await Navigator.push<Exercise>(
      context,
      MaterialPageRoute(
        builder: (_) => ExerciseSelectScreen(database: widget.database),
      ),
    );
    if (exercise == null) return;

    await _repo.addItem(widget.listId, exercise.id);
  }

  Future<void> _removeItem(int itemId) => _repo.removeItem(itemId);

  Future<void> _updateItem(
    MyTrainingListItem item, {
    int? targetSets,
    String? setType,
  }) => _repo.updateItem(item.id, targetSets: targetSets, setType: setType);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _nameController,
          decoration: const InputDecoration(border: InputBorder.none),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          onSubmitted: _saveName,
          onEditingComplete: () => _saveName(_nameController.text),
        ),
        actions: [
          TextButton(
            onPressed: () {
              _saveName(_nameController.text);
              Navigator.pop(context);
            },
            child: const Text('完了'),
          ),
        ],
      ),
      body: StreamBuilder<List<MyTrainingListItem>>(
        stream: _repo.watchItems(widget.listId),
        builder: (context, snapshot) {
          final items = snapshot.data ?? const [];
          return ListView(
            children: [
              for (final item in items)
                _EditableItemTile(
                  database: widget.database,
                  item: item,
                  onRemove: () => _removeItem(item.id),
                  onChanged: (sets, setType) =>
                      _updateItem(item, targetSets: sets, setType: setType),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton(
                  onPressed: _addExercise,
                  child: const Text('＋ 種目を追加'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EditableItemTile extends StatelessWidget {
  const _EditableItemTile({
    required this.database,
    required this.item,
    required this.onRemove,
    required this.onChanged,
  });

  final AppDatabase database;
  final MyTrainingListItem item;
  final VoidCallback onRemove;
  final void Function(int? sets, String? setType) onChanged;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Exercise>(
      future: ExerciseRepository(database).loadExercise(item.exerciseId),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? '...';
        return ListTile(
          title: Text(name),
          subtitle: Wrap(
            spacing: 6,
            children: setTypeOptions
                .map(
                  (t) => ChoiceChip(
                    label: Text(t, style: const TextStyle(fontSize: 11)),
                    selected: item.setType == t,
                    onSelected: (_) => onChanged(null, t),
                    visualDensity: VisualDensity.compact,
                  ),
                )
                .toList(),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: item.targetSets > 1
                    ? () => onChanged(item.targetSets - 1, null)
                    : null,
              ),
              Text('${item.targetSets}セット'),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => onChanged(item.targetSets + 1, null),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: onRemove,
              ),
            ],
          ),
        );
      },
    );
  }
}
