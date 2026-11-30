import 'dart:io';

import 'package:image_picker/image_picker.dart';

// --- 写真を取ってくる部分 ---
//
// 「カメラで撮る」「端末の写真から選ぶ」は、実際の端末(とその許可)が無いと動かない。
// そこで、画面が image_picker に直接つながらず、この PhotoSource を通して写真を受け取る作りにしている。
// こうしておくと、自動テストでは、ダミーの画像を返す PhotoSource に差し替えられる。

// 写真の取り方。
enum PhotoOrigin {
  camera, // カメラで撮る
  gallery, // 端末の写真から選ぶ
}

abstract class PhotoSource {
  // 写真を1枚取ってくる。選ぶのをやめた(キャンセルした)時は null。
  Future<File?> pick(PhotoOrigin origin);
}

// 実際の端末で使う PhotoSource(image_picker を使う)。
class ImagePickerPhotoSource implements PhotoSource {
  ImagePickerPhotoSource({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  // 保存する写真の大きさと画質。写真は、削除しない限り端末にたまり続けるので、容量を使いすぎないよう、
  // 長い辺を1280px以内、画質80%にそろえる。1枚が約0.15〜0.35MBで、体の変化を見比べるには十分な大きさ
  // (以前の1600px・画質85%に比べて、約半分)。
  static const double maxSidePx = 1280;
  static const int quality = 80;

  @override
  Future<File?> pick(PhotoOrigin origin) async {
    final picked = await _picker.pickImage(
      source: origin == PhotoOrigin.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: maxSidePx,
      maxHeight: maxSidePx,
      imageQuality: quality,
    );
    return picked == null ? null : File(picked.path);
  }
}
