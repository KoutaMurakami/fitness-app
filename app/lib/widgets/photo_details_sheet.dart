import 'dart:io';

import 'package:flutter/material.dart';

import '../data/progress_photo_repository.dart';
import 'photo_date_labels.dart';
import 'photo_image.dart';

// 追加の時に入れた内容(日付・向き・メモ)。
class PhotoDetails {
  const PhotoDetails({
    required this.takenAt,
    required this.pose,
    required this.note,
  });

  final DateTime takenAt;
  final String pose;
  final String? note;
}

// 写真を選んだあとに出す、日付・向き・メモの入力(下から出るシート)。
// 「保存する」を押すと PhotoDetails を返し、「キャンセル」では何も返さない。
class PhotoDetailsSheet extends StatefulWidget {
  const PhotoDetailsSheet({super.key, required this.file});

  final File file;

  @override
  State<PhotoDetailsSheet> createState() => _PhotoDetailsSheetState();
}

class _PhotoDetailsSheetState extends State<PhotoDetailsSheet> {
  late DateTime _date = _today();
  String _pose = photoPoseFront;
  final _noteController = TextEditingController();

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _today(),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    // キーボードが出た時に、入力欄が隠れないように、その分だけ下に余白を足す。
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + keyboard),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 72,
                  height: 96,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: PhotoImage(
                      file: widget.file,
                      fit: BoxFit.cover,
                      cacheWidth: 240,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'この写真を、進捗写真に追加します',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('撮影日'),
              trailing: Text(photoFullDate(_date)),
              onTap: _pickDate,
            ),
            const SizedBox(height: 4),
            const Text('向き', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                for (final pose in photoPoses)
                  ButtonSegment(value: pose, label: Text(photoPoseLabel(pose))),
              ],
              selected: {_pose},
              onSelectionChanged: (selection) =>
                  setState(() => _pose = selection.first),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _noteController,
              maxLength: 200,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'メモ(任意)'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('キャンセル'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      PhotoDetails(
                        takenAt: _date,
                        pose: _pose,
                        note: _noteController.text,
                      ),
                    ),
                    child: const Text('保存する'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
