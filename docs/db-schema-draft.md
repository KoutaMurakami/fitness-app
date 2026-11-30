# DB設計(叩き台)

`docs/requirements-fitness-app.md` の内容を元にした、テーブル構造の初期設計案。
`docs/tech-stack-and-conventions.md` で決めた通り、ローカル(Drift/SQLite)・クラウド(Supabase/PostgreSQL)ともに同じテーブル構造を基本とする想定。

- 作成日: 2026年8月
- ステータス: レビュー待ちの叩き台(未確定)
- 更新: 2026年10月、UI設計(`docs/design/`配下のhandoff README)に合わせて以下を反映
  - セット種別に `super_set` を追加(0.1)
  - 補助レップ(フォーストレップ)記録用に `workout_set_assists` を新設(1.)
  - 分割法エディタ用に `training_splits` / `split_days` を新設(1.)
  - 基本情報(設定)画面の計算用に `profiles` を拡張(0.)
  - 食事マイリスト(定番セット)用に `meal_lists` / `meal_list_items` を新設(2.)

## 0. 認証・ユーザー

Supabaseには標準で `auth.users`(メールアドレス・パスワード管理などを担う認証専用テーブル)が用意されているので、それをそのまま利用する。アプリ独自のユーザー情報は別テーブルに分離する。

- **なぜ分けるか**: 認証情報(パスワード等)とアプリ固有情報(身長・目標など)を同じテーブルに混ぜると、責務が曖昧になりセキュリティ的にも良くない。「認証は認証、プロフィールはプロフィール」と分離するのはDB設計の基本パターン。

```
profiles
- user_id (PK, auth.usersのidと1:1)
- display_name
- sex (male/female)                 -- 基礎代謝計算(Mifflin-St Jeor)に使用
- age                                -- 誕生日ではなく年齢を直接持つ(下記の通り)
- height_cm
- weight_kg                         -- 基礎代謝計算用の「現在体重」(下記の通りbody_measurementsとは別管理)
- target_weight_kg                  -- 「からだ」画面の目標体重表示に使用
- body_fat_pct (nullable)           -- Katch-McArdle式を使うかどうかの分岐に使用
- activity_level (low/light/mid/high/vhigh)  -- 活動係数 ×1.2〜×1.9
- goal (減量/体型維持/筋肥大/筋力アップ)
- experience_level (初心者/中級/上級) -- AIメニュー提案の種目数・強度決定に使用
- weekly_freq (1〜6)
- active_split_id (FK -> training_splits.id, nullable)
- maintenance_manual (bool)         -- メンテナンスカロリーを実測値で上書きするか
- maintenance_kcal_manual (nullable)
- created_at
```

- **体重・体脂肪率を`body_measurements`と別に`profiles`にも持たせる理由(方針変更)**: 当初は「二重管理を避けて`body_measurements`の最新値を使う」設計にしていたが、UI設計(`docs/design/Fitness App.dc.html`の`calc()`)の実装に合わせたところ、プロトタイプ自体が体重・体脂肪率を基本情報(プロフィール)側の単純な入力値として扱っていることが分かった。`body_measurements`はあくまで「からだ」タブでの時系列記録(履歴)、`profiles.weight_kg`/`body_fat_pct`は「基礎代謝計算に使う今の値」という役割分担にする(基本情報画面を開いた時点では、からだタブの最新記録をデフォルト値として表示し、そこから上書きできるようにする想定)。
- **年齢を`birth_date`ではなく`age`で持つ理由**: 同様にUI設計側が年齢を直接の数値入力として扱っていたため、誤差が出にくい誕生日管理より、プロトタイプの実装に合わせたシンプルな方を採用した。

## 1. 筋トレ記録

一番作り込みが必要な部分。特に「ドロップセット/ピラミッドセット/ジャイアントセット」への対応が設計のポイントになる。

```
exercises(種目マスタ)
- id
- name
- body_part (胸/背中/脚/肩/腕/体幹 など)
- is_custom (ユーザーが手入力で追加した独自種目かどうか)
- created_by (is_customがtrueの場合のみ、追加したuser_id)
- met_value (METs計算用の参考値、将来のカロリー自動算出で使用)

workout_sessions(1回のトレーニング)
- id
- user_id
- split_day_id (FK -> split_days.id, nullable) -- 分割法のどのDayとして行ったか
- started_at
- ended_at (nullable、中断中はNULL)
- status (completed / aborted) -- セット記録画面の「中断して保存」→ ended_atセット済みだがstatus=abortedで「途中終了」として履歴表示

workout_set_groups(セットのまとまり)
- id
- session_id
- group_type (normal / drop_set / pyramid_set / giant_set / super_set)
- order_in_session

workout_sets(実際の1セット)
- id
- group_id
- exercise_id
- order_in_group
- weight_kg
- reps
- rest_seconds

workout_set_assists(補助レップ = フォーストレップの記録)
- id
- set_id (FK -> workout_sets.id)
- scope (part / full)       -- 最後の数回だけ補助 / セット全体を補助
- assisted_reps              -- scope=partの時の補助回数。scope=fullなら対象repsと同数
- assisted_by (partner / trainer / self) -- パートナー/トレーナー/セルフ(片手補助)
- memo (nullable)

my_training_lists(マイトレリスト)
- id
- user_id
- name

my_training_list_items(マイトレリストの中身)
- id
- list_id
- exercise_id
- target_sets
- target_reps
- order_index
- set_type (normal / drop_set / pyramid_set / giant_set / super_set) -- マイトレ編集画面でセット方式を変更できるため

training_splits(分割法)
- id
- user_id
- preset (全身法 / 上下2分割 / PPL / 4分割 / 5分割 / カスタム)

split_days(分割法の各日)
- id
- split_id (FK -> training_splits.id)
- order_index (Day 1, Day 2...)
- label (nullable、空ならparts連結で表示名を生成)

split_day_parts(各日に割り当てる部位。複数選択のため中間テーブル)
- split_day_id (FK -> split_days.id)
- body_part (胸/背中/脚/肩/二頭/三頭/腹筋/臀部)
```

**相談ポイント①：セット種別の表現方法**
「通常セット」も含めて全部 `workout_set_groups` というまとまり単位で管理する設計にした。理由は、ドロップセット(同じ種目で重量を落としながら連続実施)やジャイアントセット(複数種目を連続実施)を、後から「グループ化」という共通の仕組みで表現できるようにするため。これなら将来新しいセット形式が増えても、group_typeを増やすだけで対応できる。この方針でOKか一度確認したい。

→ UI設計で `super_set`(次の種目と交互に休まず行う形式)が追加されたことで、この「グループ化方式にしておいて正解だった」ことが実証された形。enumを1つ増やすだけで対応できている。

**補足：補助レップを`workout_sets`に直接持たせず別テーブルにした理由**
補助ありのセットは全体の一部(多くは最後の数セットのみ)なので、全セットに毎回NULLの補助系カラムを持たせるより、「補助があったセットだけ`workout_set_assists`に1行追加する」方が無駄がない。UI側でも「セット番号をタップした時だけ詳細パネルが開く」という設計になっており、データ構造とUIの考え方が一致している。

## 2. 食事管理

「カロリーだけでなくPFC・ビタミン・ミネラルまで」という要件があるので、栄養素は正規化(別テーブルに分離)する設計にした。

```
nutrients(栄養素マスタ)
- id
- key (プログラムから参照する固定コード: kcal/p/f/c/fib/ca/fe/vc/vd/mg/zn/va/vb1/vb2/vb6/vb12/fol/ve/vk/k)
- name (タンパク質、脂質、炭水化物、ビタミンC など)
- unit (g, mg, μg など)

foods(食品マスタ)
- id
- name
- serving_label / serving_g (画面に出す「1食分」の目安表示とそのグラム数)
- source (mext2023 = 日本食品標準成分表 / legacy = 旧動作確認用データ / custom = ユーザーが手入力で登録した食品 / retired = 削除したが記録・マイリストで使っているため残している食品)
- source_code (成分表の5桁の食品番号)
- category (食品群: 穀類、肉類、野菜類 など)
- aliases (成分表の「別名」)
- search_key (検索用キー: 正規化した名前・同義語の表記・別名)

food_nutrients(食品ごとの栄養素量、100gあたり)
- food_id
- nutrient_id
- amount_per_100g

meal_logs(食事記録、1回の食事イベント)
- id
- user_id
- eaten_at (固定の朝昼晩枠ではなく、実際に食べた日時を自由入力)
- note

meal_log_items(食事記録の中身、食べたもの1品ごと)
- id
- meal_log_id
- food_id
- quantity_g

meal_lists(食事マイリスト。「朝の定番」「トレ後」のような定番セット)
- id
- user_id
- name

meal_list_items(食事マイリストの中身)
- id
- list_id
- food_id
- quantity_g
- order_index
```

`my_training_lists`と同じ「よく使う組み合わせを登録しておき、ワンタップで一括記録する」という考え方を食事側にも適用したもの。食事記録画面で「この内容をマイリストに保存」した際に、`meal_log_items`の内容をコピーして`meal_lists`/`meal_list_items`を作る想定。

**なぜ栄養素を別テーブルに分離したか**: 「カロリー・タンパク質・脂質・炭水化物・ビタミン・ミネラル…」を全部 `foods` テーブルの列として持たせると、栄養素が増えるたびにテーブル構造を変更する必要が出てくる。栄養素をマスタ化して「食品×栄養素×量」の組み合わせで持たせる(正規化)ことで、柔軟に栄養素を追加・管理できる。これはDB設計の基本テクニックの一つ(実務でも頻出)。

**相談ポイント②：食品データの取得元**
`foods`/`food_nutrients` の初期データをどこから持ってくるかを決めたい。候補はこんな感じ。

- 文部科学省の「日本食品標準成分表」(無料・公的データ、あすけん等国内アプリも参考にしている定番ソース)
- 有料の栄養データベースAPI(海外の食品も強いが、コストが発生)

日本語ユーザー向けで、かつ「コストをかけずに始めたい」という今回の方針(広告なし・買い切りなし、というコスト意識)を考えると、まずは文部科学省のデータを使うのが妥当だと思うけど、この認識で合ってる？

## 3. 体重・活動管理

```
body_measurements(体組成記録)
- id
- user_id
- measured_at
- weight_kg
- body_fat_pct
- muscle_mass_kg

activity_logs(日々の活動量)
- id
- user_id
- date
- steps
- (スマホのヘルスケアAPIから取得する想定)

calorie_burn_estimates(METsベースの消費カロリー推定)
- id
- session_id (workout_sessionsと紐付け)
- user_id
- estimated_kcal
- computed_at

progress_photos(進捗写真)
- id
- user_id
- taken_at
- photo_url
- note
```

`calorie_burn_estimates` は `workout_sessions`(種目・セット内容)と `body_measurements`(体重)を組み合わせてMETs計算した結果を保存するテーブル。都度計算するのではなく結果を保存しておくのは、後で体重を修正・更新しても過去の消費カロリー記録が変わらないようにするため(履歴の正確性を保つ)。

## 4. 未確定・相談ポイントまとめ

1. ~~**セット種別の表現方法**(グループ化方式)、この設計でOKか~~ → UI設計(`super_set`追加)でも破綻せず機能したため解決済みとする
2. ~~**食品データの取得元**、文部科学省の食品成分DBを使う方針でOKか~~ → 「日本食品標準成分表(八訂)増補2023年」を採用して取り込み済み(5.を参照)

## 5. 実装状況メモ(2026年10月時点)

- **食品データは日本食品標準成分表(八訂)増補2023年**(2,538品目・20種類の栄養素)。変換スクリプトは `tools/mext_import/`、出典は `app/assets/data/NOTICE.md`。初回起動時にJSONから取り込む(`AppDatabase.importFoodsIfNeeded`)。相談ポイント②は、この方針で解決した。
- **栄養素は20種類**(エネルギー・たんぱく質・脂質・炭水化物・食物繊維と、デザイン見本の16種類のうち重複を除いたビタミン・ミネラル)。成分表で未測定の値は登録しない(アプリ側では0として扱う)。栄養素マスタに行を足せば、テーブル構造を変えずに増やせる(正規化したメリット)。
- **検索キーの作り直し**(schemaVersion 5→6): テーブル構造は変えず、検索キーの作り方(漢字の表記・語単位の照合・別名の印・食品群の印)を変えたため、保存済みの全食品の `search_key` を作り直す。検索キーは取り込み時に作って保存するので、作り方を変えるたびにバージョンを上げて作り直す
- **旧データからの移行**(schemaVersion 4→5): 以前の動作確認用の食品は `legacy` にし、食事記録・マイリストで使われているものだけ残す(履歴を壊さないため)。使われていないものは削除する。
- **自分の食品**(`source = custom`): 成分表に無い食品を、栄養成分表示を見て手入力で登録する。栄養素は100gあたりに換算して `food_nutrients` に保存し、成分表の食品と同じ形で扱う。削除時は、記録・マイリストで使われていれば `retired` にして履歴を守る。
- 「1食分」(serving_label / serving_g)は、よく食べる約40品目だけ一般的な量を用意し、それ以外は100g。
- 実装済みテーブル: `body_measurements` / `exercises` / `workout_*` / `my_training_*` / `profiles` / `training_splits` / `split_days` / `split_day_parts` / `nutrients` / `foods` / `food_nutrients` / `meal_logs` / `meal_log_items` / `meal_lists` / `meal_list_items` / `progress_photos`。
- **進捗写真**(schemaVersion 6→7。画面は、一覧・追加・拡大表示・削除まで実装済みで `lib/screens/progress_photos_screen.dart`。比較カード(最初 ↔ 最新 / 前回 ↔ 最新 / 自分で選んだ2枚)は `lib/widgets/photo_comparison_card.dart`、比べる写真と体重の増減の計算は `lib/data/photo_comparison.dart`、写真の日付の時点の体重は、体重の記録から探す(同じ日、なければ直前の記録。新しいテーブルは不要)): 画像ファイルはアプリ専用のフォルダ(`progress_photos/`)に保存し、DBにはファイル名だけを持つ。設計メモの `photo_url` ではなく、端末ごとに保存先のフォルダが変わりうるため `file_name`(フォルダ名を含めない)にした。写真の向き `pose`(`front` / `side` / `back`)を追加した。端末のギャラリーには保存しない(体の写真を他のアプリから見えない場所に置くため)。追加・一覧・削除は `lib/data/progress_photo_repository.dart`、写真を取ってくる部分(カメラ・端末から選ぶ)は、差し替えられるように `lib/data/photo_source.dart` に分けた。容量対策として、取ってくる時に長い辺1280px・画質80%に軽くし、写真の枚数と合計の大きさ(画像ファイルの大きさの合計。DBには持たず、表示のたびにファイルから数える)を `progress_photo_repository.dart` の `measureUsage` で出す。保存後は、一時フォルダの中の一時コピーだけを消す(元の写真のファイルは消さない)。
- 未実装: `activity_logs` / `calorie_burn_estimates`(活動量・消費カロリー推定)。
