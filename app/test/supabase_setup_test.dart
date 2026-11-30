// Supabaseにつなぐ設定(SupabaseConfig・connectSupabase)のテスト。
//
// 本物のSupabaseにはつながない。設定が無い時に、つなごうとせずに「つながなかった」を返すこと
// (=アプリが、いままで通り端末の中だけで動くこと)を確かめる。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/cloud/supabase_setup.dart';

void main() {
  group('設定がそろっているか', () {
    test('URLと公開用の鍵の両方があれば、そろっている', () {
      const config = SupabaseConfig(
        url: 'https://example.supabase.co',
        publishableKey: 'sb_publishable_example',
      );
      expect(config.isConfigured, isTrue);
    });

    test('どちらかが空(空白だけを含む)なら、そろっていない', () {
      expect(
        const SupabaseConfig(
          url: '',
          publishableKey: 'sb_publishable_example',
        ).isConfigured,
        isFalse,
      );
      expect(
        const SupabaseConfig(
          url: 'https://example.supabase.co',
          publishableKey: '  ',
        ).isConfigured,
        isFalse,
      );
    });

    test('起動する時に何も渡さなければ(テストなど)、そろっていない', () {
      expect(SupabaseConfig.fromEnvironment.isConfigured, isFalse);
    });
  });

  test('設定がそろっていない時は、つながずに false を返す', () async {
    expect(
      await connectSupabase(const SupabaseConfig(url: '', publishableKey: '')),
      isFalse,
    );
  });
}
