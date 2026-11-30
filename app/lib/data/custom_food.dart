import 'nutrition_targets.dart';

// --- 自分で登録する食品(手入力) ---
//
// 成分表に無い食品(プロテイン・サプリメント・市販の商品など)を、
// パッケージの「栄養成分表示」を見ながら自分で登録するための部品。
// 画面やDBに依存しない処理(入力値の検証・換算)だけをここにまとめ、単体でテストできるようにしている。

// 必ず入力してもらう栄養素。栄養成分表示に必ず載っている4つ。
const requiredCustomNutrients = ['kcal', 'p', 'f', 'c'];

// 任意で入力できる栄養素(食物繊維・ミネラル・ビタミン)。画面の表示順。
const optionalCustomNutrients = [
  'fib',
  'ca',
  'fe',
  'vc',
  'vd',
  'mg',
  'zn',
  'va',
  'vb1',
  'vb2',
  'vb6',
  'vb12',
  'fol',
  've',
  'vk',
  'k',
];

// 「自分の食品」の食品群名(成分表の食品群と並べて表示するための名前)。
const customFoodCategory = '自分の食品';

// 食品の出どころ(foods.source)の値。
const sourceCustom = 'custom'; // ユーザーが登録した食品
const sourceRetired = 'retired'; // 削除したが、食事の記録・マイリストで使われているので残している食品

// 登録フォームに入力された内容。
class CustomFoodInput {
  const CustomFoodInput({
    required this.name,
    required this.servingName,
    required this.servingG,
    required this.perServing,
    required this.values,
  });

  final String name;

  // 1食の呼び方(例: 「1杯」「1本」)。空なら「1食」。
  final String servingName;

  // 1食の量(g)。
  final double servingG;

  // true = values は「1食あたり」の数値、false = 「100gあたり」の数値。
  // 栄養成分表示は商品によって基準が違う(1食あたり / 100gあたり)ため、どちらでも入力できる。
  final bool perServing;

  // 入力された栄養素(コード → 数値)。空欄の栄養素は含めない。
  final Map<String, double> values;
}

// 入力内容に問題があれば、利用者に見せるメッセージを返す。問題が無ければ null。
String? validateCustomFood(CustomFoodInput input) {
  if (input.name.trim().isEmpty) return '食品名を入力してください';
  if (input.servingG <= 0) return '1食の量(g)は、0より大きい数値を入力してください';
  for (final key in requiredCustomNutrients) {
    if (!input.values.containsKey(key)) {
      return '${nutrientLabels[key]!.$1}を入力してください';
    }
  }
  for (final entry in input.values.entries) {
    if (!nutrientLabels.containsKey(entry.key)) {
      return '未知の栄養素です: ${entry.key}';
    }
    if (entry.value < 0) {
      return '${nutrientLabels[entry.key]!.$1}に、マイナスの数値は入力できません';
    }
  }

  // 入力ミス(1食あたりと100gあたりの取り違えなど)に気づけるよう、常識的な範囲を確かめる。
  final per100g = toPer100g(input);
  if (per100g['kcal']! > 900) {
    return 'エネルギーが大きすぎます(100gあたり900kcalを超えています)。'
        '「1食あたり」と「100gあたり」の選択や、量(g)を確認してください';
  }
  final macroGrams = per100g['p']! + per100g['f']! + per100g['c']!;
  if (macroGrams > 100.5) {
    return 'たんぱく質・脂質・炭水化物の合計が、100gあたり100gを超えています。'
        '「1食あたり」と「100gあたり」の選択や、量(g)を確認してください';
  }
  return null;
}

// 入力された数値を、データベースに保存する形(100gあたり)に換算する。
// 「1食あたり」で入力された場合は、1食の量(g)で割って100g分にする。
//   例: 1食(30g)あたりたんぱく質24g → 100gあたり 24 × 100 ÷ 30 = 80g
Map<String, double> toPer100g(CustomFoodInput input) {
  final factor = input.perServing ? 100 / input.servingG : 1.0;
  return {
    for (final e in input.values.entries) e.key: _round(e.value * factor),
  };
}

// 「1食」の表示名。例: 「1杯 30g」。呼び方が空で100gの時は「100g」。
String servingLabelOf(CustomFoodInput input) {
  final g = formatAmount(input.servingG);
  final name = input.servingName.trim();
  if (name.isEmpty) return input.servingG == 100 ? '100g' : '1食 ${g}g';
  return '$name ${g}g';
}

// 保存済みの食品を編集する時に、フォームへ入れ直す値(1食あたり)を作る。
Map<String, double> perServingValues(
  Map<String, double> per100g,
  double servingG,
) {
  return {
    for (final e in per100g.entries) e.key: _round(e.value * servingG / 100),
  };
}

// 「1杯 30g」から、呼び方(「1杯」)だけを取り出す。「100g」「1食 30g」は空にする。
String servingNameFromLabel(String label, double servingG) {
  final suffix = ' ${formatAmount(servingG)}g';
  if (label.endsWith(suffix)) {
    final name = label.substring(0, label.length - suffix.length);
    return name == '1食' ? '' : name;
  }
  return '';
}

// 70.0 → "70"、70.5 → "70.5"(画面表示・入力欄用)。
String formatAmount(double v) {
  final r = _round(v);
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString();
}

// 小数第3位までに丸める(100/30 のような割り算で出る長い小数を整えるため)。
double _round(double v) => (v * 1000).round() / 1000;
