import 'package:flutter_test/flutter_test.dart';
import 'package:plana_app/features/shell/shell_state.dart';

const tabs = [kTabCreate, kTabGallery, kTabImage, kTabInspiration, kTabProfile];

void main() {
  group('底栏固定五格映射', () {
    test('图片占位格位于原 AI 页签索引', () {
      expect(tabs, [0, 1, 2, 3, 4]);
      expect(kTabImage, 2);
    });

    test('所有跨页目标都对应固定格子', () {
      expect(tabs[kTabCreate], kTabCreate);
      expect(tabs[kTabGallery], kTabGallery);
      expect(tabs[kTabImage], kTabImage);
      expect(tabs[kTabInspiration], kTabInspiration);
      expect(tabs[kTabProfile], kTabProfile);
    });
  });
}
