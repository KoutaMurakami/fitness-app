# fitness_app(Flutterアプリ本体)

フィットネス管理アプリ(体重・筋トレ・食事・進捗写真の記録)の本体です。

アプリの概要・実装状況・設計の理由は、次を見てください。

- [リポジトリ直下のREADME](../README.md): 概要・実装状況・画面イメージ・ロードマップ
- [コードの読み方ガイド](../docs/code-guide.md): 設計の意図・データの流れ・割り切った点・開発中にハマったこと

## 動かし方

```bash
flutter pub get
dart run build_runner build   # Driftのコード生成(データベース関連のコードを生成)
flutter run                   # 端末またはエミュレータで起動
```

### ログイン・バックアップ(作成中)を試す時

Supabase(クラウド)のURLと公開用の鍵は、Gitに入れない設定ファイルから渡します。設定ファイルが無くても、アプリは端末の中だけで、いままで通り動きます。

1. `supabase.env.example.json` をコピーして、`supabase.env.json` を作る(このファイルはGitに入りません)
2. Supabaseの管理画面で確かめた、プロジェクトのURLと公開用の鍵(publishable key)を書く
3. 設定ファイルを渡して起動する

```bash
flutter run --dart-define-from-file=supabase.env.json
```

管理用の秘密の鍵(secret key)は、設定ファイルにも書かないでください。設計は [ログインとクラウドバックアップの設計メモ](../docs/cloud-backup-design.md) にあります。

## 確認

```bash
flutter analyze   # 静的解析
flutter test      # テスト
```

> **注意(Windows)**: このフォルダを置くパスに日本語などの非ASCII文字が含まれると、`build_runner` や `flutter analyze` がクラッシュすることがあります。詳しくは [リポジトリ直下のREADME](../README.md) を見てください。
