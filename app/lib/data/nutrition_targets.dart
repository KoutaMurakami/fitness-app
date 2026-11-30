import '../calc/nutrition_calc.dart';
import '../database/app_database.dart';
import 'body_measurement_repository.dart';

// 微量栄養素の1日あたり目標値(16種類)。
// docs/design/Fitness App.dc.html の nutrition() 内の T0 の値をそのまま使っている。
// 並び順はデザイン見本の「すべての栄養素」の表示順。
// 単位は nutrientLabels を参照(日本食品標準成分表の単位に合わせてある)。
const Map<String, double> microTargets = {
  'ca': 650,
  'vc': 100,
  'fe': 7.5,
  'fib': 21,
  'vd': 9,
  'mg': 370,
  'zn': 11,
  'va': 850,
  'vb1': 1.4,
  'vb2': 1.6,
  'vb6': 1.5,
  'vb12': 2.4,
  'fol': 240,
  've': 6.5,
  'vk': 150,
  'k': 3000,
};

// 画面表示用の名前と単位。(コード → (表示名, 単位))
// コードは食品データ(assets/data/foods_mext2023.json)の栄養素コードと同じ。
const Map<String, (String name, String unit)> nutrientLabels = {
  'kcal': ('エネルギー', 'kcal'),
  'p': ('たんぱく質', 'g'),
  'f': ('脂質', 'g'),
  'c': ('炭水化物', 'g'),
  'ca': ('カルシウム', 'mg'),
  'vc': ('ビタミンC', 'mg'),
  'fe': ('鉄', 'mg'),
  'fib': ('食物繊維', 'g'),
  'vd': ('ビタミンD', 'µg'),
  'mg': ('マグネシウム', 'mg'),
  'zn': ('亜鉛', 'mg'),
  'va': ('ビタミンA', 'µg'),
  'vb1': ('ビタミンB1', 'mg'),
  'vb2': ('ビタミンB2', 'mg'),
  'vb6': ('ビタミンB6', 'mg'),
  'vb12': ('ビタミンB12', 'µg'),
  'fol': ('葉酸', 'µg'),
  've': ('ビタミンE', 'mg'),
  'vk': ('ビタミンK', 'µg'),
  'k': ('カリウム', 'mg'),
};

// 1日の栄養目標(エネルギー・PFCは基本情報から計算、微量栄養素は固定値)。
class NutritionTargets {
  const NutritionTargets({
    required this.kcal,
    required this.tdee,
    required this.p,
    required this.f,
    required this.c,
    required this.micro,
  });

  final double kcal;

  // 1日の消費カロリーの予測値(メンテナンスカロリー)。ホーム画面の「消費」に使う。
  final double tdee;
  final double p;
  final double f;
  final double c;
  final Map<String, double> micro;

  // 栄養素コードから目標値を引く。
  double of(String key) {
    switch (key) {
      case 'kcal':
        return kcal;
      case 'p':
        return p;
      case 'f':
        return f;
      case 'c':
        return c;
      default:
        return micro[key] ?? 0;
    }
  }
}

// 基本情報(Profiles)から目標摂取量を計算して返す。
//
// 体重・体脂肪率が基本情報で未入力の場合は、からだタブの最新記録で補う
// (ProfileScreenの初期値と同じ考え方)。どちらも無ければ calcNutrition 側の
// デフォルト体格で計算される。
Future<NutritionTargets> loadTargets(AppDatabase db) async {
  final profile = await db.loadOrCreateProfile();

  double? weight = profile.weightKg;
  double? bodyFat = profile.bodyFatPct;
  if (weight == null || bodyFat == null) {
    final latest = await BodyMeasurementRepository(db).loadLatest();
    weight ??= latest?.weightKg;
    bodyFat ??= latest?.bodyFatPct;
  }

  final result = calcNutrition(
    NutritionCalcInput(
      weightKg: weight,
      heightCm: profile.heightCm,
      age: profile.age,
      sex: profile.sex,
      bodyFatPct: bodyFat,
      activityLevel: profile.activityLevel,
      goal: profile.goal,
      maintenanceManual: profile.maintenanceManual,
      maintenanceKcalManual: profile.maintenanceKcalManual,
    ),
  );

  return NutritionTargets(
    kcal: result.kcal.toDouble(),
    tdee: result.tdee,
    p: result.proteinG.toDouble(),
    f: result.fatG.toDouble(),
    c: result.carbG.toDouble(),
    micro: microTargets,
  );
}
