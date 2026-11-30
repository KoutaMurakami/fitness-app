import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/custom_food.dart';
import '../data/meal_repository.dart';
import '../data/nutrition_targets.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';

// --- 自分の食品の登録・編集フォーム ---
//
// 成分表に無い食品(プロテインなど)を、パッケージの「栄養成分表示」を見ながら手入力で登録する。
// 一度登録すれば、検索で上位に出てくる。
//
// [editing] を渡すと、その食品の編集画面になる。保存した食品(FoodInfo)を Navigator.pop で返す。
class CustomFoodFormScreen extends StatefulWidget {
  const CustomFoodFormScreen({super.key, required this.database, this.editing});

  final AppDatabase database;
  final FoodInfo? editing;

  @override
  State<CustomFoodFormScreen> createState() => _CustomFoodFormScreenState();
}

class _CustomFoodFormScreenState extends State<CustomFoodFormScreen> {
  late final MealRepository _repo = MealRepository(widget.database);

  final _nameController = TextEditingController();
  final _servingNameController = TextEditingController();
  final _servingGController = TextEditingController();

  // 栄養素ごとの入力欄(コード → コントローラー)。必須の4つと、任意の16種類。
  final Map<String, TextEditingController> _nutrientControllers = {
    for (final key in [...requiredCustomNutrients, ...optionalCustomNutrients])
      key: TextEditingController(),
  };

  // true = 栄養成分表示が「1食あたり」、false = 「100gあたり」。
  bool _perServing = true;
  String? _error;
  bool _saving = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing == null) return;

    // 編集の時は、保存済みの値(100gあたり)を「1食あたり」に直して入れる。
    final food = editing.food;
    _nameController.text = food.name;
    _servingNameController.text = servingNameFromLabel(
      food.servingLabel,
      food.servingG,
    );
    _servingGController.text = formatAmount(food.servingG);
    final values = perServingValues(editing.per100g, food.servingG);
    for (final e in values.entries) {
      _nutrientControllers[e.key]?.text = formatAmount(e.value);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _servingNameController.dispose();
    _servingGController.dispose();
    for (final c in _nutrientControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  // 入力欄の内容から、登録する内容(CustomFoodInput)を作る。空欄の栄養素は含めない。
  CustomFoodInput _buildInput() {
    final values = <String, double>{};
    for (final e in _nutrientControllers.entries) {
      final v = double.tryParse(e.value.text.trim());
      if (v != null) values[e.key] = v;
    }
    // 100gあたりで入力する場合、1食の量が空なら100gとして扱う。
    final servingText = _servingGController.text.trim();
    final servingG = double.tryParse(servingText) ?? (_perServing ? 0 : 100.0);
    return CustomFoodInput(
      name: _nameController.text,
      servingName: _servingNameController.text,
      servingG: servingG,
      // 編集の時は、フォームには「1食あたり」の値を入れているので、基準も「1食あたり」に固定する。
      perServing: _isEditing ? true : _perServing,
      values: values,
    );
  }

  Future<void> _save() async {
    final input = _buildInput();
    final error = validateCustomFood(input);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final saved = await _repo.saveCustomFood(
      input,
      foodId: widget.editing?.food.id,
    );
    if (mounted) Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? '自分の食品を編集' : '自分の食品を登録')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            autofocus: !_isEditing,
            decoration: const InputDecoration(
              labelText: '食品名',
              hintText: '例: ホエイプロテイン(○○社)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          if (!_isEditing) ...[
            const Text(
              '栄養成分表示の基準',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('1食あたり')),
                ButtonSegment(value: false, label: Text('100gあたり')),
              ],
              selected: {_perServing},
              onSelectionChanged: (s) => setState(() => _perServing = s.first),
            ),
            const SizedBox(height: 4),
            Text(
              _perServing
                  ? '商品の栄養成分表示が「1食(30g)あたり」のように書かれている場合'
                  : '商品の栄養成分表示が「100gあたり」のように書かれている場合',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textTertiary,
              ),
            ),
            const SizedBox(height: 16),
          ] else
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                '栄養成分は「1食あたり」の数値で編集します',
                style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _servingNameController,
                  decoration: const InputDecoration(
                    labelText: '1食の呼び方(任意)',
                    hintText: '例: 1杯',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 130,
                child: _numberField(
                  _servingGController,
                  _perServing || _isEditing ? '1食の量 *' : '1食の量(任意)',
                  suffix: 'g',
                  hint: _perServing || _isEditing ? null : '100',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            '栄養成分(* は必須)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final key in requiredCustomNutrients)
            _nutrientField(key, required: true),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('その他の栄養素(任意)'),
            subtitle: const Text(
              '食物繊維・ミネラル・ビタミン。書かれているものだけ入力',
              style: TextStyle(fontSize: 12),
            ),
            children: [
              for (final key in optionalCustomNutrients) _nutrientField(key),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_isEditing ? '保存する' : '登録する'),
          ),
        ],
      ),
    );
  }

  Widget _nutrientField(String key, {bool required = false}) {
    final label = nutrientLabels[key]!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _numberField(
        _nutrientControllers[key]!,
        required ? '${label.$1} *' : label.$1,
        suffix: label.$2,
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    String? suffix,
    String? hint,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}
