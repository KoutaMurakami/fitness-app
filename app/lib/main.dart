import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'cloud/supabase_setup.dart';
import 'database/app_database.dart';
import 'screens/home_screen.dart';
import 'screens/meal_screen.dart';
import 'screens/my_training_list_screen.dart';
import 'screens/weight_screen.dart';
import 'screens/workout_home_screen.dart';
import 'theme/app_theme.dart';

void main() {
  // プラグイン(path_providerなど)を使う前に必要な初期化。
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AppBootstrap());
}

// --- 起動時の準備 ---
//
// 初回起動では、食品データ(約2,500品目)をDBに登録するのに数秒かかる。
// 登録が終わるまで画面が真っ白のままにならないよう、先に準備中の画面を出し、
// 準備ができたら本体(FitnessApp)に切り替える。
// 2回目以降は「登録済みか」を確認するだけなので、一瞬で終わる。
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  late final Future<AppDatabase> _ready = _prepare();

  Future<AppDatabase> _prepare() async {
    final database = AppDatabase();
    // 種目マスタが空(=初回起動)なら、初期データを流し込んでおく。
    await database.seedExercisesIfEmpty();
    // 食品マスタ(日本食品標準成分表)が未登録(初回起動や、旧データからの移行直後)なら取り込む。
    await database.importFoodsIfNeeded(
      await rootBundle.loadString(foodsAssetPath),
    );
    // Supabase(ログイン・バックアップ用)につなぐ準備。設定が無い時や失敗した時は、
    // つながずに、端末の中だけで動く(lib/cloud/supabase_setup.dart)。
    await connectSupabase(SupabaseConfig.fromEnvironment);
    return database;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppDatabase>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return FitnessApp(database: snapshot.data!);
        }
        return MaterialApp(
          title: 'フィットネス管理アプリ',
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(
              child: snapshot.hasError
                  ? Text('起動に失敗しました: ${snapshot.error}')
                  : const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('データを準備しています(初回のみ数秒かかります)'),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

// --- アプリのルート ---
//
// AppDatabase のインスタンスをここで1つだけ作り、下の画面に渡す。
// 「アプリ全体で同じDB接続を使い回す」ことが重要なので、
// 画面ごとに new AppDatabase() すると接続がバラバラになってしまい、
// 保存した内容が別画面に反映されない、といった不具合の原因になる。
// (将来、画面が増えてきたら Provider などの状態管理パッケージ経由で
//  渡す形に整理する想定。今はシンプルにコンストラクタで渡している)
class FitnessApp extends StatelessWidget {
  const FitnessApp({super.key, required this.database});

  final AppDatabase database;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'フィットネス管理アプリ',
      theme: buildAppTheme(),
      home: HomeShell(database: database),
    );
  }
}

// --- ボトムナビゲーションの土台 ---
//
// docs/design/README.md の「共通レイアウト」にある5タブ構成
// (ホーム / マイトレ / 筋トレ / 食事 / からだ)をそのまま採用している。
// 起動時はホームを表示し、ホームの体重カードから「からだ」タブへ移動できる。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.database});

  final AppDatabase database;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0; // 初期タブは「ホーム」

  @override
  Widget build(BuildContext context) {
    final tabs = [
      HomeScreen(
        database: widget.database,
        onOpenBody: () => setState(() => _index = 4),
      ),
      MyTrainingListScreen(database: widget.database),
      WorkoutHomeScreen(database: widget.database),
      MealScreen(database: widget.database),
      WeightScreen(database: widget.database),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'ホーム'),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            label: 'マイトレ',
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            label: '筋トレ',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            label: '食事',
          ),
          NavigationDestination(
            icon: Icon(Icons.monitor_weight_outlined),
            label: 'からだ',
          ),
        ],
      ),
    );
  }
}
