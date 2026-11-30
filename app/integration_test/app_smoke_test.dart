// --- 実機・エミュレータでの「動作確認」シナリオ ---
//
// アプリを本物の起動処理(main)で立ち上げ、次の流れを通しで操作して、
// 各場面のスクリーンショットを撮る。
//   1. 起動(初回の食品データ取り込み)→ ホーム
//   2. 5つのタブを順に開く
//   3. 食事タブ → 「食事を記録する」→ 枝豆を検索 → 追加 → 記録する → 一覧に出る
//
// 使うのは「できたての空の端末」と、アプリに同梱の成分表データだけ。
// 個人のデータや外部サービスは一切使わない。
//
// 実行方法(.github/workflows/mobile-smoke-test.yml から呼ばれる):
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_smoke_test.dart -d <端末>
// 撮ったスクリーンショットは build/screenshots/ に保存される(test_driver/ 側の処理)。
//
// 【画面の大きさに依存しない作りにしている】
// 小さい画面(iPhone SE など)では、押したいものが画面の外にあったり、まだ作られていなかったりする。
// 「作られるまで待つ → 画面の中まで運ぶ → 押す」を、押す操作の共通の手順(tapVisible)にしている。
// 手元で、iPhone SE〜Pro Max と Pixel 6 の画面サイズ(本物のフォント・実データ)でも通ることを確かめてある。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:fitness_app/main.dart' as app;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // 目的の表示が出るまで、実時間で待つ(DBの読み込みなどは実時間で進むため)。
  // pumpAndSettle は、ぐるぐる回る表示などがあると終わらないので使わない。
  // 上限は短め(30秒)。何か間違っていた時に、長く待って無料枠を使わないため。
  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 200));
    }
    throw TestFailure('${timeout.inSeconds}秒待っても表示されませんでした: $finder');
  }

  // 目的の表示が消えるまで、実時間で待つ(画面が閉じる、空の表示が消える、など)。
  Future<void> waitForGone(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (finder.evaluate().isEmpty) return;
      await tester.pump(const Duration(milliseconds: 200));
    }
    throw TestFailure('${timeout.inSeconds}秒待っても消えませんでした: $finder');
  }

  // 画面の切り替えなどが落ち着くまで、少し時間を進める。
  Future<void> settle(WidgetTester tester, [int milliseconds = 1000]) async {
    for (var i = 0; i < milliseconds ~/ 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // 押したいものが画面の外にあっても押せるようにする。
  // ① 作られるまで、待ちながら少しずつ下へスクロールする
  //    (データの読み込みを待つ必要があり、小さい画面では、画面のずっと下にあって
  //     スクロールしないと作られないため。待つだけでは、永遠に作られない)
  // ② 画面の中まで運ぶ(①だけでは「作られた」だけで、画面の外のままのことがある)
  // ③ 押す
  Future<void> tapVisible(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (finder.evaluate().isEmpty) {
      if (!DateTime.now().isBefore(deadline)) {
        throw TestFailure(
          '${timeout.inSeconds}秒待ち、スクロールしても見つかりませんでした: $finder',
        );
      }
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.ensureVisible(finder.first);
    await settle(tester, 300);
    await tester.tap(finder.first);
  }

  // 一番上まで戻る。上のカードは、下までスクロールすると作られなくなる(画面の外のため)ので、
  // 上にあるものを確認したり、撮ったりする前に戻る。
  Future<void> scrollToTop(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 300);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await settle(tester);
    await binding.takeScreenshot(name);
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(NavigationDestination, label));
    await settle(tester);
  }

  testWidgets(
    '起動から、食事を記録して一覧に出るまで',
    (WidgetTester tester) async {
      try {
        // 本物の起動処理。初回は食品データの取り込みがあるので、少し待つ。
        app.main();
        await waitFor(
          tester,
          find.widgetWithText(NavigationDestination, '食事'),
          timeout: const Duration(seconds: 240), // 端末上のデバッグ実行は遅いので長めに
        );

        // Androidでスクリーンショットを撮るために必要な切り替え(iPhoneでは何もしない)。
        await binding.convertFlutterSurfaceToImage();
        await shot(tester, '01-home');

        // 5つのタブを順に開く。
        await openTab(tester, 'マイトレ');
        await shot(tester, '02-my-training');
        await openTab(tester, '筋トレ');
        await shot(tester, '03-workout');
        await openTab(tester, 'からだ');
        await shot(tester, '04-body');

        // 食事タブ: できたての端末なので、まだ記録は無い。
        await openTab(tester, '食事');
        await waitFor(tester, find.text('まだ記録がありません'));
        await shot(tester, '05-meal-empty');

        // 「食事を記録する」画面を開く。
        await tapVisible(tester, find.text('＋ 食事を記録する'));
        await waitFor(tester, find.text('自分の食品を登録'));
        // 記録画面の見出し。ページの上に固定されていて、スクロールしても必ず作られている。
        // 「画面が閉じたか」の目印に使うので、ここで本当にあることを確かめておく。
        await waitFor(tester, find.text('食事を記録'));
        await shot(tester, '06-meal-record');

        // 「枝豆」で検索して、結果から追加する。
        await tester.enterText(find.byType(TextField), '枝豆');
        final result = find.widgetWithText(ListTile, 'えだまめ 生');
        await waitFor(tester, result);
        await shot(tester, '07-search-result');
        await tapVisible(tester, result);
        // 小さい画面では、押すために下へスクロールしていて、上のカードが作られていない。
        await scrollToTop(tester);
        await waitFor(tester, find.text('この食事を記録した後の残り'));
        await shot(tester, '08-draft');

        // 記録する → 記録画面が閉じ、食事タブの一覧に出る。
        // 閉じる途中は、記録画面にも「えだまめ 生」があるので、
        // 「画面が閉じる → 一覧に出る → 空の表示が消える」の順に待つ。
        // 閉じたかどうかは、ページの上に固定された見出し「食事を記録」で見る
        // (下へスクロールしていると、ページ内の文字は作られず、「消えた」と誤って判断するため)。
        await tapVisible(tester, find.widgetWithText(FilledButton, '記録する'));
        await waitForGone(tester, find.text('食事を記録'));
        await waitFor(tester, find.text('えだまめ 生'));
        await waitForGone(tester, find.text('まだ記録がありません'));
        expect(find.text('えだまめ 生'), findsOneWidget);
        await shot(tester, '09-meal-recorded');

        // ホームにも、食べた分が反映される。
        await openTab(tester, 'ホーム');
        await shot(tester, '10-home-after-meal');
      } catch (_) {
        // 失敗した瞬間の画面を残す(原因を調べる手がかり)。撮れなくても、元のエラーを優先する。
        try {
          await binding.takeScreenshot('99-failure');
        } catch (_) {}
        rethrow;
      }
    },
    // 何かが応答しなくなっても、永遠に待たずに、失敗として終わらせる。
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
