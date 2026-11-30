import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/meal_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import 'food_picker_screen.dart';

// --- 食事マイリストの編集画面 ---
//
// 1つのマイリストについて、名前の変更・食品の追加・量(g)の変更・食品の削除ができる。
// 変更は1つずつ、その場でDBに保存する(「保存」ボタンは無い)。
// 他の画面(体重記録・セット記録など)の「入力したら即保存」と同じ方針にしている。
class MealListEditScreen extends StatefulWidget {
  const MealListEditScreen({
    super.key,
    required this.database,
    required this.listId,
  });

  final AppDatabase database;
  final int listId;

  @override
  State<MealListEditScreen> createState() => _MealListEditScreenState();
}

class _MealListEditScreenState extends State<MealListEditScreen> {
  late final MealRepository _repo = MealRepository(widget.database);
  final _nameController = TextEditingController();
  String _savedName = '';
  List<MealListEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _repo.loadMealList(widget.listId);
    final entries = await _repo.loadMealListEntries(widget.listId);
    if (!mounted) return;
    setState(() {
      _savedName = list?.name ?? '';
      _nameController.text = _savedName;
      _entries = entries;
      _loading = false;
    });
  }

  // 名前を保存する。空にされた時は、元の名前に戻す(名前の無いリストを作らないため)。
  Future<void> _saveName() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _nameController.text = _savedName;
      return;
    }
    if (name == _savedName) return;
    await _repo.renameMealList(widget.listId, name);
    _savedName = name;
  }

  Future<void> _addFood() async {
    final info = await Navigator.push<FoodInfo>(
      context,
      MaterialPageRoute(
        builder: (_) => FoodPickerScreen(database: widget.database),
      ),
    );
    if (info == null) return;
    await _repo.addMealListItem(widget.listId, info, info.food.servingG);
    await _load();
  }

  Future<void> _editQuantity(MealListEntry entry) async {
    final controller = TextEditingController(
      text: entry.quantityG.round().toString(),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(entry.food.food.name),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: '量', suffixText: 'g'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(controller.text);
              Navigator.pop(context, v != null && v > 0 ? v : null);
            },
            child: const Text('決定'),
          ),
        ],
      ),
    );
    if (result == null) return;
    await _repo.updateMealListItemQuantity(entry.itemId, result);
    await _load();
  }

  Future<void> _remove(MealListEntry entry) async {
    await _repo.removeMealListItem(entry.itemId);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final kcal = _entries.fold<double>(0, (a, b) => a + b.amount('kcal'));
    final p = _entries.fold<double>(0, (a, b) => a + b.amount('p'));

    // 画面を閉じる時(戻るボタンを含む)に、名前の変更を保存する。
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _saveName();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('マイリストの編集'),
          actions: [
            TextButton(
              onPressed: () async {
                await _saveName();
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('完了'),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'リスト名',
                      border: OutlineInputBorder(),
                    ),
                    onEditingComplete: _saveName,
                    onSubmitted: (_) => _saveName(),
                  ),
                  const SizedBox(height: 16),
                  if (_entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'まだ食品がありません。下のボタンから追加してください',
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                    ),
                  for (final e in _entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.food.food.name),
                      subtitle: Text(
                        '${e.quantityG.round()}g · ${e.amount('kcal').round()}kcal · '
                        'P ${e.amount('p').round()}g',
                      ),
                      onTap: () => _editQuantity(e),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'この食品を外す',
                        onPressed: () => _remove(e),
                      ),
                    ),
                  if (_entries.isNotEmpty) ...[
                    const Divider(),
                    Text(
                      '合計 ${kcal.round()}kcal · P ${p.round()}g',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _addFood,
                    child: const Text('＋ 食品を追加'),
                  ),
                ],
              ),
      ),
    );
  }
}

// 名前を入力して新しいマイリストを作る。作ったリストの番号を返す(キャンセル時は null)。
Future<int?> createMealListWithDialog(
  BuildContext context,
  MealRepository repo,
) async {
  final controller = TextEditingController(text: 'マイリスト');
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('新しいマイリスト'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'リスト名'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('作成'),
        ),
      ],
    ),
  );
  if (name == null || name.isEmpty) return null;
  return repo.createMealList(name);
}
