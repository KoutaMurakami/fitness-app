# フィットネス管理アプリ(個人開発)

> このリポジトリは、非公開で開発しているリポジトリの、2026年11月30日時点のコピーです。開発の記録(コミット・PR)と、Claudeの自動レビューの仕組みは含みません。

筋トレの記録・食事管理・体重管理を1つにまとめた、スマートフォン向けアプリです。
「今日あと何を食べれば足りるか」「体重はどう推移しているか」を1画面で把握できることを目指しています。

- 開発状況: **開発中(ベータ版に向けて機能を順次実装)**
- 技術: Flutter / Dart、Drift(SQLite)、Supabase(ログイン・バックアップを作成中)
- 設計・実装の意図は [コードの読み方ガイド](docs/code-guide.md) にまとめています

> このリポジトリは「完成品」ではなく、**要件定義 → 設計 → 実装 → テスト**を一通り自分で回しながら作っている過程そのものを見ていただくためのものです。
> 設計判断の理由や、割り切った点・未完成の点も隠さずドキュメントに書いています。

## 作った理由

- **自分が使いたいアプリを形にしたかった**: 筋トレを2年半ほど続けていて、「こんなアプリがあったら使いたい」と思ったものを、自分の手で実現したかったからです。
- **筋トレの記録と食事の管理を、1つのアプリでしたかった**: 既存のアプリにもあったのかもしれませんが、当時の自分は、筋トレの記録と食事の管理を一括でできるアプリの存在を知りませんでした。
- **開発を一通り経験したかった**: 作る過程で、開発とはどういうものか(コードの意味、データベース、要件定義、設計など)を、実際に経験したかったからです。

## このリポジトリで見てほしい点

1. **食品検索の工夫**: 成分表の表記(「にわとり 若どり むね…」)と、日常の呼び方(「鶏むね」)のズレを、対応表と一致のルールで埋めています。「いか」で「すいか」が出るような誤ヒットも外し、よく入力される食品名 約420語で、見つかるかをデータで確かめています([コードの読み方ガイド](docs/code-guide.md#食品の検索は成分表の表記と日常の呼び方のズレを埋める))
2. **オフライン優先の設計と、画面とデータの切り分け**: 記録は端末内のDBに保存し、電波が無くても使えます。データの出し入れはデータの種類ごとの担当クラスにまとめ、画面から直接DBを操作する所はありません([設計判断とその理由](docs/code-guide.md#2-設計判断とその理由))
3. **テストと動作確認**: 自動テスト300件以上に加え、AndroidとiPhoneは、クラウド上のエミュレータ・シミュレータで実際に起動して確かめています([テストの方針](docs/code-guide.md#5-テストの方針)・[動作確認(クラウド)](#動作確認クラウド))。AI(Claude Code)を使っていますが、要件・設計の判断は自分で行っています

## 実装状況

| 機能 | 状態 | 概要 |
|------|------|------|
| ホーム | ✅ | 体重の推移グラフ、今日の摂取・消費・残りカロリー、PFC、不足している栄養素 |
| からだ(体重記録) | ✅ | 体重・体脂肪率・筋肉量の記録と一覧、削除 |
| 筋トレ記録 | ✅ | 種目選択、セット記録(前回比較・レストタイマー・セット形式・補助レップ)、中断/再開、履歴と消費kcal |
| マイトレ | ✅ | よく使う種目の組み合わせを保存し、ワンタップで開始 |
| 食事記録 | ✅ | 食品検索(成分表の約2,500品目)、マイリスト、昨日の食事のコピー、自分の食品の登録、不足を補うおすすめ |
| 基本情報 | ✅ | 身体情報・活動量・目的から基礎代謝/目標カロリー/目標PFCを自動計算、分割法の設定 |
| 進捗写真 | ✅ | 写真の追加・一覧・削除、2枚の比較(その日の体重つき)、容量対策 |
| ログイン / クラウド同期 | 作成中 | Supabaseにつなぐ準備まで。方式はバックアップと復元([設計メモ](docs/cloud-backup-design.md))。いまの記録は端末内にだけ保存 |
| AI機能 | 未実装 | 食事アドバイス・メニュー提案・写真からの食事認識(後フェーズでまとめて実装予定) |

### 主な機能の詳しい中身

- **食事記録**
  - 食品検索: 「鶏むね」「ごはん」「枝豆」「ゆで卵」「とうふ」など、漢字・ひらがな・日常の呼び方のどれでも探せる。「いか」で「すいか」が出るような誤ヒットは外す。入力中に予測候補も出る
  - マイ食事リストに入れた食品を、リストに書いた量で検索の先頭に表示(別の量も選べる)
  - 昨日の食事を量ごとコピー(直してから記録できる)
  - マイリストの作成・編集・削除、自分の食品の登録(手入力)、記録後の残りのプレビュー、時刻順のタイムライン
- **進捗写真**
  - 追加: カメラで撮る/端末の写真から選ぶ(日付・向き・メモつき)。写真は、アプリ専用の保存場所にだけ保存し、端末のギャラリーには保存しない
  - 比較: 最新と同じ向きの写真で「最初 ↔ 最新」「前回 ↔ 最新」を切り替えるか、自分で選んだ2枚を、写真の日付の時点の体重と、増減・日数つきで見比べる
  - 容量対策: 保存する写真は長い辺1280px・画質80%に軽くする(1枚が約0.15〜0.35MB)。枚数と合計の大きさを表示し、合計が200MB以上になると、閉じられるお知らせを出す(自動では消さない)。空き容量が足りない時は案内を出し、保存後は撮影・選択の時にできた一時コピーを消す
- **ホーム**: 体重の推移グラフは、1週/1ヶ月/3ヶ月を切り替えられる
- **筋トレ記録**: 種目選択は、検索・部位の絞り込み・手入力に対応

## 画面イメージ

実装済みの画面です(サンプルデータを入れた状態)。

> これらは**実機・エミュレータのスクリーンショットではありません**。アプリの画面部品(Flutterのウィジェット)をテスト環境でそのまま描画して書き出した画像です(理由は [動作確認(クラウド)](#動作確認クラウド))。配色・角丸は[デザイン見本](docs/design/)のトークンを適用済みで、フォントはアプリに同梱した丸ゴシック(M PLUS Rounded 1c)で描画しています。アイコン・ロゴはまだ適用していません。
> 実際に起動した画面は、この下の「クラウド上のエミュレータ・シミュレータの画面」に載せています。

<table>
  <tr>
    <td align="center" valign="top" width="20%"><img src="docs/screenshots/01_home.png" alt="ホーム画面" width="170"><br><sub><b>ホーム</b><br>体重の推移と今日の栄養</sub></td>
    <td align="center" valign="top" width="20%"><img src="docs/screenshots/02_meal.png" alt="食事タブ" width="170"><br><sub><b>食事</b><br>時刻順のタイムライン</sub></td>
    <td align="center" valign="top" width="20%"><img src="docs/screenshots/03_meal_record.png" alt="食事を記録する画面" width="170"><br><sub><b>食事を記録</b><br>不足を補うおすすめ・残りのプレビュー</sub></td>
    <td align="center" valign="top" width="20%"><img src="docs/screenshots/04_workout_home.png" alt="筋トレ画面" width="170"><br><sub><b>筋トレ</b><br>中断中のトレーニングと履歴</sub></td>
    <td align="center" valign="top" width="20%"><img src="docs/screenshots/05_workout_logging.png" alt="セット記録画面" width="170"><br><sub><b>セット記録</b><br>前回比較・補助レップ・レスト</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/10_exercise_select.png" alt="種目選択画面" width="170"><br><sub><b>種目選択</b><br>検索・部位の絞り込み</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/06_my_training.png" alt="マイトレ画面" width="170"><br><sub><b>マイトレ</b><br>よく使うメニューを保存</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/07_body.png" alt="からだ画面" width="170"><br><sub><b>からだ</b><br>体重・体脂肪率・筋肉量</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/08_profile.png" alt="基本情報画面" width="170"><br><sub><b>基本情報</b><br>基礎代謝・目標PFCを自動計算</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/09_split_editor.png" alt="分割法の編集画面" width="170"><br><sub><b>分割法</b><br>プリセットと部位の編集</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/03c_meal_search.png" alt="食品検索" width="170"><br><sub><b>食品検索</b><br>呼び方が違っても探せる</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/03b_meal_draft.png" alt="追加済みの食品" width="170"><br><sub><b>食事を記録</b><br>追加済みの食品</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/11_home_all_nutrients.png" alt="16種類の栄養素" width="170"><br><sub><b>栄養素16種</b><br>すべて表示した状態</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/13_meal_list_manage.png" alt="マイリストの管理" width="170"><br><sub><b>マイリスト管理</b><br>作成・削除</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/14_meal_list_edit.png" alt="マイリストの編集" width="170"><br><sub><b>マイリスト編集</b><br>名前・食品・量</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/15_custom_food_search.png" alt="自分の食品が先頭に出る検索タブ" width="170"><br><sub><b>自分の食品</b><br>登録した食品が先頭に</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/16_custom_food_form.png" alt="自分の食品の登録フォーム" width="170"><br><sub><b>食品の登録</b><br>栄養成分表示を入力</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/17_custom_food_manage.png" alt="自分の食品の管理" width="170"><br><sub><b>食品の管理</b><br>編集・削除</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/18_meal_list_foods.png" alt="マイ食事リストの食品が先頭に出る検索タブ" width="170"><br><sub><b>マイ食事リストの食品</b><br>毎回探さなくてよい</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/19_search_suggestions.png" alt="入力中に出る予測候補" width="170"><br><sub><b>予測候補</b><br>入力中に検索語を提案</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/20_copy_previous_day.png" alt="昨日の食事をコピーする画面" width="170"><br><sub><b>昨日の食事をコピー</b><br>コピーする食事を選ぶ</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/21_copied_to_draft.png" alt="コピー後の下書き" width="170"><br><sub><b>コピー後の下書き</b><br>量ごと入り、直せる</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/22_meal_list_amounts.png" alt="マイ食事リストの量つきの食品" width="170"><br><sub><b>リストの量で追加</b><br>書いた量がそのまま入る</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/23_choose_amount.png" alt="量を選ぶメニュー" width="170"><br><sub><b>量を選ぶ</b><br>別のリストの量・標準の1食分</sub></td>
  </tr>
</table>

### クラウド上のエミュレータ・シミュレータの画面

GitHub Actions のクラウド上で、**実際にアプリを起動して**撮った画面です(デバッグ版。できたての空の状態から、食事タブで「枝豆」を検索して記録した場面。2026-11-13)。上の画面イメージ(テスト環境での描画)とは違い、実際の起動処理で動いたものです。リポジトリを軽くするため、半分の大きさに縮小し、代表的な8枚だけを載せています。詳しくは [動作確認(クラウド)](#動作確認クラウド) を参照してください。

<table>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/android_01_record_screen.png" alt="Android: 食事を記録する画面" width="170"><br><sub><b>Android</b><br>食事を記録する</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/android_02_search_result.png" alt="Android: 枝豆の検索結果" width="170"><br><sub><b>Android</b><br>「枝豆」を検索</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/android_03_meal_recorded.png" alt="Android: 記録後の食事の一覧" width="170"><br><sub><b>Android</b><br>記録後の一覧</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/android_04_home_after_meal.png" alt="Android: 記録後のホーム" width="170"><br><sub><b>Android</b><br>ホームに反映</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/ios_01_meal_empty.png" alt="iPhone: 食事(記録なし)" width="170"><br><sub><b>iPhone</b><br>食事(記録なし)</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/ios_02_record_screen.png" alt="iPhone: 食事を記録する画面" width="170"><br><sub><b>iPhone</b><br>食事を記録する</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/ios_03_meal_recorded.png" alt="iPhone: 記録後の食事の一覧" width="170"><br><sub><b>iPhone</b><br>記録後の一覧</sub></td>
    <td align="center" valign="top"><img src="docs/screenshots/cloud/ios_04_home_after_meal.png" alt="iPhone: 記録後のホーム" width="170"><br><sub><b>iPhone</b><br>ホームに反映</sub></td>
  </tr>
</table>

### 現時点の制約(正直に)

- **食品データは、文部科学省「日本食品標準成分表(八訂)増補2023年」(2,538品目・20種類の栄養素)を加工して使っています**(出典と加工内容は [`app/assets/data/NOTICE.md`](app/assets/data/NOTICE.md))。成分表に無い食品(プロテイン・サプリメントなど)は、栄養成分表示を見ながら**自分の食品として手入力で登録**できます(写真からの読み取りは未対応)。未測定の栄養素(ビタミンKなど)は0として扱われます。「1食分」の目安量は、よく食べる食品だけに用意していて、それ以外は100gです。
- 見た目は、[デザイン見本](docs/design/)の配色・角丸を適用済み(`app/lib/theme/app_theme.dart`)です。フォントは、デザイン見本の角ゴシックの代わりに、やわらかい印象の丸ゴシック(M PLUS Rounded 1c、SIL Open Font License)をアプリに同梱しています(約10MB)。アイコン・ロゴは未適用です。
- **AndroidとiPhoneは、クラウド上のエミュレータ・シミュレータで動作確認済み**です(起動 → 5つのタブ → 食事の検索・記録 → ホームへの反映、の10場面。デバッグ版)。**実機での手触り(操作感・性能・カメラ)の確認は未実施**です。自動テスト(300件以上)と静的解析(`flutter analyze`)も併用しています。
- 既知の課題と今後の改善点は [コードの読み方ガイド](docs/code-guide.md#6-割り切った点既知の課題) に書いています。

## 技術スタックと選定理由

| 層 | 技術 | 選んだ理由 |
|----|------|-----------|
| アプリ | Flutter (Dart) | 1つのコードでiOS/Androidに対応でき、実務でも広く使われているため |
| ローカルDB | Drift (SQLite) | オフライン対応が必須要件のため。型安全にSQLを扱える |
| クラウド(作成中) | Supabase (PostgreSQL) | ローカルと同じ「SQL」で統一でき、認証・同期も任せられるため |

詳しくは [技術選定・開発方針](docs/tech-stack-and-conventions.md) を参照してください。

## ドキュメント

設計のドキュメントを先に書き、それに沿って実装する進め方をしています。

| ドキュメント | 内容 |
|--------------|------|
| [要件定義](docs/requirements-fitness-app.md) | 作るものと作らないもの、実装の優先度 |
| [技術選定・開発方針](docs/tech-stack-and-conventions.md) | 技術を選んだ理由、コーディング方針 |
| [DB設計](docs/db-schema-draft.md) | テーブル構造と、設計判断・方針変更の履歴 |
| [UI設計ブリーフ](docs/ui-design-brief.md) | UI設計ツールに渡した画面・UXの要件 |
| [UI設計(ハンドオフ)](docs/design/) | 動くプロトタイプと、画面ごとの仕様・配色・計算式 |
| [コードの読み方ガイド](docs/code-guide.md) | 全体構成、設計判断、データの流れ、既知の課題、ハマった点 |
| [ログインとクラウドバックアップの設計メモ](docs/cloud-backup-design.md) | 同期の方式を比べて決めた理由、ログイン・二段階認証・安全の守り方(未実装) |

## 開発の進め方

1. 要件定義 → 技術選定 → DB設計 → UI設計 の順にドキュメント化
2. 機能ごとに `feature/xxx` ブランチを切って実装し、Pull Requestで `main` に取り込む
3. 実装時は「なぜその書き方か」をコメントに残す
4. 画面・ロジックともにテストを書き、`flutter analyze` の警告をゼロに保つ

開発では、AIコーディングアシスタント(Claude Code)を使っています。要件・設計の判断は自分で行い、出てきたコードは意図を確認しながら取り込んでいます。コミットにはその旨のCo-Authored-Byを残しています。

> このコピーには、ブランチ・PR・コミットの記録は含みません。非公開の開発用リポジトリでは、上の進め方で、2026年11月30日までに64本のPRに分けて進めました。

## 動かし方

前提: Flutter SDK(3.x)がインストール済みであること。

```bash
cd app
flutter pub get
dart run build_runner build   # Driftのコード生成(データベース関連のコードを生成)
flutter run                   # 端末またはエミュレータで起動
```

ログイン・バックアップ(作成中)を試す時だけ、Supabaseの設定ファイルを渡して起動します(手順は [app/README.md](app/README.md))。設定ファイルが無くても、端末の中だけで、いままで通り動きます。

```bash
cd app
flutter analyze   # 静的解析
flutter test      # テスト(300件以上)
```

> **注意(Windows)**: リポジトリを置くフォルダのパスに日本語などの非ASCII文字が含まれると、`build_runner` や `flutter analyze` がクラッシュすることがあります。英数字のみのパスに置いてください(詳細は [コードの読み方ガイド](docs/code-guide.md#7-開発中にハマったこと学び))。

## 動作確認(クラウド)

開発PCのメモリが少なく、エミュレータを動かせません。iPhone用の組み立てもWindowsではできません。そこで、**GitHub Actions のクラウド上でAndroidエミュレータ・iPhoneシミュレータを立ち上げ、アプリを動かして画面を撮る**仕組みを作りました(手動実行のみ)。

- **実行方法**: GitHub の Actions → 「Mobile smoke test (manual)」→ Run workflow → `target` を選ぶ(`android` / `ios` / `both`)。コマンドなら `gh workflow run mobile-smoke-test.yml -f target=android`
- **確認していること**: 本物の起動処理(初回の食品データ取り込みを含む)→ 5つのタブを開く → 食事タブで「枝豆」を検索 → 追加 → 記録 → 一覧とホームに反映、の10場面。各場面のスクリーンショットが成果物として保存されます(3日で自動削除)
- **結果**: Androidは、6回目の実行で通りました(2026-11-13)。iPhone(iPhone 16 Pro、iOS 18.6)は、**事前に手元で画面サイズ6種類(iPhone SE〜Pro Max、Pixel 6)を試して、こけそうな箇所を直しておいた**ので、1回目の実行で通りました。Androidの1〜5回目の失敗の原因と直し方は、[コードの読み方ガイド](docs/code-guide.md#クラウドのエミュレータが動くまでに6回かかった)に記録しています
- **構成**: Flutter同梱の `integration_test`。シナリオは `app/integration_test/app_smoke_test.dart`、ワークフローは `.github/workflows/mobile-smoke-test.yml`。設計の意図は [コードの読み方ガイド](docs/code-guide.md#クラウドでの動作確認androidiphone) にあります
- **安全面**: 手動実行のみ / リポジトリの読み取り権限だけ / シークレットは参照しない / 第三者のActionは使わない(GitHub公式の2つを、コミットIDで固定)/ 使うデータは空の端末とアプリ同梱の成分表だけ / エミュレータの利用統計は送信しない
- **費用**: GitHubの無料枠の範囲で動かしています。1回あたり、Androidは約11〜15分、iPhone(macOS)は約8〜13分です。iPhoneは無料枠の消費がAndroidの約10倍なので、普段はAndroidだけを動かし、大きな変更の時だけ両方で確かめます
- **限界**: デバッグ版・エミュレータ/シミュレータ上の確認で、実機の手触り(操作感・性能・カメラ)の確認ではありません。確認するのは「正常に使える流れ」の1本で、自動テスト(300件以上)の代わりではなく、補うものです。検索中に出るキーボードの領域は、撮る範囲に含まれないため、その場面の画像では下が空白になります

## ロードマップ

アプリ全体(次に進める候補)
1. アイコン・ロゴの作成と適用(配色・フォントは適用済み)
2. 進捗写真(一覧・追加・削除・比較・容量対策は実装済み。実機でのカメラ・端末の写真の動作確認が残り)
3. データ層の統一(完了。食事・進捗写真・体重・筋トレ・基本情報・分割法のすべてで、画面からDBを直接操作する所を無くした。大きい画面ファイルの分割も、4つの画面で完了)
4. ログイン・クラウド同期(Supabase)(方式はバックアップと復元、ログインは任意、二段階認証も任意。[設計メモ](docs/cloud-backup-design.md))

AI機能と同じ時期に検討するもの
5. AI機能(食事アドバイス・メニュー提案・写真からの食事認識)
6. 栄養成分表の写真を撮って、自分の食品として登録する機能(いまは手入力のみ)(端末内の文字認識で読み取り、保存前に確認・修正できる画面を用意する。カメラの実機確認が前提)

## ディレクトリ構成

```
.
├── app/                 # Flutterアプリ本体
│   ├── lib/
│   │   ├── calc/        # 基礎代謝・目標PFCなどの計算ロジック
│   │   ├── data/        # データ層(食事・筋トレ・進捗写真・体重・基本情報・分割法の保存と集計、食品検索、栄養目標)
│   │   ├── database/    # Driftのテーブル定義・種目の初期データ
│   │   ├── screens/     # 画面
│   │   ├── theme/       # 配色・角丸・フォント
│   │   └── widgets/     # 共通部品
│   ├── assets/          # 同梱フォント・食品データ(日本食品標準成分表を加工したJSON)
│   ├── test/            # ユニットテスト・ウィジェットテスト
│   ├── integration_test/ # 端末・エミュレータで通しで動かす確認(クラウドの動作確認で使用)
│   └── test_driver/     # その実行の受け口(撮った画像の保存)
├── .github/workflows/   # クラウド上での動作確認(手動実行)
├── tools/mext_import/   # 食品データを成分表のExcelから作るスクリプトと手順
└── docs/                # 要件定義・設計・UI設計・コードガイド
```

## ライセンス

このリポジトリは、閲覧していただくために公開しています。ライセンスは設定していないため、コードの複製・再利用は許可していません。
同梱している食品データ(日本食品標準成分表を加工したもの)とフォント(M PLUS Rounded 1c)は、それぞれの出典・ライセンスに従います([`app/assets/data/NOTICE.md`](app/assets/data/NOTICE.md)・[`app/assets/fonts/LICENSE.md`](app/assets/fonts/LICENSE.md))。
