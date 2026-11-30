// integration_test/ のシナリオを `flutter drive` で動かすための受け口。
// シナリオ側で撮ったスクリーンショットを、PC(CIのマシン)の build/screenshots/ に
// PNGファイルとして保存する。外部への送信は何もしない。

import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  await integrationDriver(
    onScreenshot:
        (String name, List<int> image, [Map<String, Object?>? args]) async {
          final file = File('build/screenshots/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(image);
          return true;
        },
  );
}
