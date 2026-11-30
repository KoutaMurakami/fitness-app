import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

// --- Supabase(クラウド)につなぐための設定 ---
//
// ログインとバックアップ(docs/cloud-backup-design.md)で使う。
//
// プロジェクトのURLと公開用の鍵(publishable key)は、コードに書かず、起動する時に
// 設定ファイルから渡す:
//   flutter run --dart-define-from-file=supabase.env.json
// 設定ファイル(app/supabase.env.json)は Git に入れない(見本は supabase.env.example.json)。
// リポジトリを見た人に、自分のプロジェクトを使われないようにするため。
//
// 渡されなかった時(自動テスト・クラウドでの動作確認など)は、Supabaseにつながず、
// いままで通り端末の中だけで動く(オフラインでも使えることが必須なため)。
class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.publishableKey});

  // 起動する時に渡された値。渡されなければ空文字になる。
  static const SupabaseConfig fromEnvironment = SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  final String url;
  final String publishableKey;

  // URLと鍵の両方がそろっている時だけ、つなぐ。
  bool get isConfigured =>
      url.trim().isNotEmpty && publishableKey.trim().isNotEmpty;
}

// Supabaseにつなぐ準備をする。つなげたら true。
//
// 設定が無い時や、準備に失敗した時は false を返す。その時もアプリは止めず、
// 端末の中だけで動き続ける(ログインとバックアップが使えないだけ)。
// ログイン状態は、supabase_flutter が端末に保存しているので、ここで読み戻される。
Future<bool> connectSupabase(SupabaseConfig config) async {
  if (!config.isConfigured) return false;
  try {
    await Supabase.initialize(
      url: config.url.trim(),
      publishableKey: config.publishableKey.trim(),
    );
    return true;
  } catch (e) {
    debugPrint('Supabaseにつなげませんでした(端末の中だけで動きます): $e');
    return false;
  }
}
