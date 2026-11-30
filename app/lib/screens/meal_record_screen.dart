import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../data/meal_repository.dart';
import '../data/nutrition_targets.dart';
import '../database/app_database.dart';
import '../widgets/meal_draft_section.dart';
import '../widgets/meal_list_tab.dart';
import '../widgets/meal_search_tab.dart';
import '../widgets/previous_meals_sheet.dart';
import '../widgets/remaining_card.dart';
import 'custom_food_form_screen.dart';
import 'custom_food_manage_screen.dart';
import 'meal_list_manage_screen.dart';

enum _SourceTab { myList, search, photo }

// --- 食事を記録する画面 ---
//
// docs/design/README.md「7. 食事を記録」に対応。
// 食品を「追加」していくと、その場で「記録した後の残り」がプレビューされ、
// 「記録する」で初めてDBに保存される(それまでは下書き = ドラフトとして画面内だけで持つ)。
class MealRecordScreen extends StatefulWidget {
  const MealRecordScreen({
    super.key,
    required this.database,
    required this.day,
  });

  final AppDatabase database;

  // 記録する対象の日付。過去の日を表示中に開いた場合はその日に記録する。
  final DateTime day;

  @override
  State<MealRecordScreen> createState() => _MealRecordScreenState();
}

class _MealRecordScreenState extends State<MealRecordScreen> {
  late final MealRepository _repo = MealRepository(widget.database);

  NutritionTargets? _targets;
  DayIntake? _alreadyEaten;
  List<FoodInfo> _foods = [];

  // マイ食事リストに書いてある、食品ごとの量(食品の番号 → 量の一覧)。
  // 検索が空の時の先頭の欄、検索結果の並び順、追加する時の量に使う。
  Map<int, List<ListedAmount>> _listAmounts = {};

  final List<DraftItem> _draft = [];
  _SourceTab _tab = _SourceTab.search;
  String _query = '';
  final _searchController = TextEditingController();
  late DateTime _eatenAt;
  bool _savedList = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _eatenAt = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day,
      now.hour,
      now.minute,
    );
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // 自分の食品を登録する。登録できたら、食品の一覧を読み直し、登録した食品名で検索した状態にする
  // (すぐ見つけて追加できるように)。
  Future<void> _registerCustomFood() async {
    final saved = await Navigator.push<FoodInfo>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomFoodFormScreen(database: widget.database),
      ),
    );
    if (saved == null) return;
    await _reloadFoods();
    if (!mounted) return;
    setState(() {
      _searchController.text = saved.food.name;
      _query = saved.food.name;
    });
  }

  Future<void> _manageCustomFoods() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomFoodManageScreen(database: widget.database),
      ),
    );
    await _reloadFoods();
  }

  Future<void> _reloadFoods() async {
    final foods = await _repo.loadSearchableFoods();
    if (mounted) setState(() => _foods = foods);
  }

  Future<void> _load() async {
    final targets = await loadTargets(widget.database);
    final eaten = await _repo.loadDayIntake(widget.day);
    final foods = await _repo.loadSearchableFoods();
    final listAmounts = await _repo.loadMealListAmounts();
    if (!mounted) return;
    setState(() {
      _targets = targets;
      _alreadyEaten = eaten;
      _foods = foods;
      _listAmounts = listAmounts;
    });
  }

  // マイ食事リストを作ったり変えたりした後に、リストに入っている食品と量を読み直す。
  Future<void> _reloadMealListFoodIds() async {
    final amounts = await _repo.loadMealListAmounts();
    if (mounted) setState(() => _listAmounts = amounts);
  }

  // 検索欄に言葉を入れて検索する(予測候補のチップをタップした時)。
  void _searchFor(String term) {
    setState(() {
      _searchController.text = term;
      _searchController.selection = TextSelection.collapsed(
        offset: term.length,
      );
      _query = term;
    });
  }

  // 「すでに食べた分 + 下書き」の栄養素合計。残りのプレビューに使う。
  NutrientAmounts get _previewTotals {
    final totals = <String, double>{...?_alreadyEaten?.totals};
    for (final item in _draft) {
      for (final key in nutrientLabels.keys) {
        totals[key] = (totals[key] ?? 0) + item.amount(key);
      }
    }
    return totals;
  }

  void _addFood(FoodInfo info, {double? grams}) {
    setState(() {
      _draft.add(DraftItem(food: info, quantityG: grams ?? info.food.servingG));
      _savedList = false;
    });
  }

  // マイリストの食品を、リストに書いてある量のまま、下書きに入れる。
  void _addListItems(List<DraftItem> items) {
    setState(() {
      for (final it in items) {
        _draft.add(DraftItem(food: it.food, quantityG: it.quantityG));
      }
      _savedList = false;
    });
  }

  Future<void> _editQuantity(DraftItem item) async {
    final controller = TextEditingController(
      text: item.quantityG.round().toString(),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.food.food.name),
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
    if (result != null) setState(() => item.quantityG = result);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_eatenAt),
    );
    if (picked == null) return;
    setState(() {
      _eatenAt = DateTime(
        _eatenAt.year,
        _eatenAt.month,
        _eatenAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _saveAsList() async {
    final controller = TextEditingController(text: 'マイリスト');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('マイリストに保存'),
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
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _repo.saveMealList(name, _draft);
    await _reloadMealListFoodIds();
    if (mounted) setState(() => _savedList = true);
  }

  Future<void> _record() async {
    await _repo.saveMeal(_draft, _eatenAt);
    if (mounted) Navigator.pop(context);
  }

  // 記録する日が今日なら「昨日」、過去の日を表示中なら「前日」。
  String get _previousDayWord {
    final now = DateTime.now();
    final isToday =
        widget.day.year == now.year &&
        widget.day.month == now.month &&
        widget.day.day == now.day;
    return isToday ? '昨日' : '前日';
  }

  // 前の日の食事から選んで、食品を量ごと下書きに入れる(すぐには記録しない。直してから記録できる)。
  Future<void> _copyPreviousDay() async {
    final word = _previousDayWord;
    final previous = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day - 1,
    );
    final meals = await _repo.loadMealsToCopy(previous);
    if (!mounted) return;
    if (meals.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$wordの記録がありません')));
      return;
    }

    final picked = await showModalBottomSheet<List<PastMeal>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PreviousMealsSheet(dayWord: word, meals: meals),
    );
    if (picked == null || !mounted) return;

    var count = 0;
    setState(() {
      for (final meal in picked) {
        for (final item in meal.items) {
          // 下書きの量を直しても、元の記録が変わらないよう、新しい行にして入れる。
          _draft.add(DraftItem(food: item.food, quantityG: item.quantityG));
          count++;
        }
      }
      _savedList = false;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$count品を追加しました。量は、下の一覧でタップして直せます')));
  }

  @override
  Widget build(BuildContext context) {
    final targets = _targets;
    if (targets == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('食事を記録')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final hh = _eatenAt.hour.toString().padLeft(2, '0');
    final mm = _eatenAt.minute.toString().padLeft(2, '0');

    return Scaffold(
      appBar: AppBar(title: const Text('食事を記録')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RemainingCard(
            title: _draft.isEmpty ? '今日の残り' : 'この食事を記録した後の残り',
            targets: targets,
            eaten: _previewTotals,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.access_time, size: 16),
                label: Text('$hh:$mm'),
                onPressed: _pickTime,
              ),
              ActionChip(
                avatar: const Icon(Icons.content_copy, size: 16),
                label: Text('$_previousDayWordの食事をコピー'),
                onPressed: _copyPreviousDay,
              ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<_SourceTab>(
            segments: const [
              ButtonSegment(value: _SourceTab.myList, label: Text('マイリスト')),
              ButtonSegment(value: _SourceTab.search, label: Text('検索')),
              ButtonSegment(value: _SourceTab.photo, label: Text('写真')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
          const SizedBox(height: 8),
          _tabBody(targets),
          const SizedBox(height: 16),
          MealDraftSection(
            draft: _draft,
            savedList: _savedList,
            onEditQuantity: _editQuantity,
            onRemove: (item) => setState(() => _draft.remove(item)),
            onSaveAsList: _saveAsList,
            onRecord: _record,
          ),
        ],
      ),
    );
  }

  Widget _tabBody(NutritionTargets targets) {
    switch (_tab) {
      case _SourceTab.photo:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: Text(
              '写真からの自動認識(AI)は今後対応予定です',
              style: TextStyle(color: AppColors.textTertiary),
            ),
          ),
        );
      case _SourceTab.myList:
        return MealListTab(
          repo: _repo,
          onOpenManage: _openManage,
          onAddItems: _addListItems,
        );
      case _SourceTab.search:
        return MealSearchTab(
          repo: _repo,
          targets: targets,
          eaten: _previewTotals,
          foods: _foods,
          listAmounts: _listAmounts,
          query: _query,
          searchController: _searchController,
          onQueryChanged: (v) => setState(() => _query = v),
          onSearchFor: _searchFor,
          onRegisterCustomFood: _registerCustomFood,
          onManageCustomFoods: _manageCustomFoods,
          onAddFood: _addFood,
        );
    }
  }

  Future<void> _openManage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MealListManageScreen(database: widget.database),
      ),
    );
    // 管理画面で中身を変えたかもしれないので、一覧と、リストに入っている食品を読み直す。
    await _reloadMealListFoodIds();
  }
}
