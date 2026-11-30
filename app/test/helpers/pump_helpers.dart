import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ウィジェットテストで、「実時間で進む非同期処理」(ファイルの読み書き・DBの読み込み)が
// 終わるのを待つための補助関数。
//
// pumpAndSettle は、画面の時間(テスト用の偽の時計)しか進めないので、実際のファイルの読み書きや
// DBの結果が届く前に「落ち着いた」と判定されることがある。条件が満たされるまで、
// 少しずつ実時間を進めて待つ。

// 条件(done)が満たされるまで待つ。最大で約3秒。
Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 60; i++) {
    if (done()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

// 目的のウィジェットが現れるまで待つ。
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) =>
    pumpUntil(tester, () => finder.evaluate().isNotEmpty);

// 目的のウィジェットが消えるまで待つ。
Future<void> pumpUntilGone(WidgetTester tester, Finder finder) =>
    pumpUntil(tester, () => finder.evaluate().isEmpty);

// テスト用の一時フォルダを消す。
// Windowsでは、画像を読み込んでいる最中のファイルが入ったフォルダは消せない。画面を閉じても、
// 読み込み自体は少し続くことがあるので、終わるのを待ちながら、何度かやり直す。
Future<void> deleteTempDir(Directory dir) async {
  for (var i = 0; i < 40; i++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
