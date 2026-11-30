import 'package:flutter_test/flutter_test.dart';

import 'package:plana_app/core/util/prompt_diff.dart';

void main() {
  group('提示词差异', () {
    List<String> units(String s) => [for (final u in promptUnits(s)) u.text];

    test('纯 tag 串照旧按逗号切', () {
      expect(units('1girl, solo, long hair, 1.2::silver hair::'), [
        '1girl',
        'solo',
        'long hair',
        '1.2::silver hair::',
      ]);
    });

    test('一整句是一个单元,句子里的逗号不切', () {
      expect(
        units(
          'A girl sits on the windowsill, her knees drawn up. '
          'Rain streaks the glass, and grey light outlines her profile.',
        ),
        [
          'A girl sits on the windowsill, her knees drawn up.',
          'Rain streaks the glass, and grey light outlines her profile.',
        ],
      );
    });

    test('句子前头挂着的 tag 仍各自保留', () {
      expect(
        units('artist:foo, 1girl, A girl sits by the window, rain on the glass.'),
        [
          'artist:foo',
          '1girl',
          'A girl sits by the window, rain on the glass.',
        ],
      );
    });

    test('句号只是分隔的不算句子,tag 上的句号去掉', () {
      expect(
        units('2girls, manga, monochrome. Read right to left, then top to bottom.'),
        [
          '2girls',
          'manga',
          'monochrome',
          'Read right to left, then top to bottom.',
        ],
      );
    });

    test('一个句号都没有的混排,短句照旧是逗号分隔的成分', () {
      expect(
        units(
          '1girl, she sits on the windowsill, looking out at the rain, very aesthetic',
        ),
        [
          '1girl',
          'she sits on the windowsill',
          'looking out at the rain',
          'very aesthetic',
        ],
      );
    });

    test('小写开头的句子只合句末连着的长截,不把前面的 tag 吞进去', () {
      expect(
        units(
          '1girl, very aesthetic, soft light filters through the curtains, '
          'casting long shadows.',
        ),
        [
          '1girl',
          'very aesthetic',
          'soft light filters through the curtains, casting long shadows.',
        ],
      );
    });

    test('数里的点、夹在 tag 中间的问号叹号不是句末', () {
      expect(units('1.2::smile::, !?, ?, 1girl'), [
        '1.2::smile::',
        '!?',
        '?',
        '1girl',
      ]);
      expect(units('1girl, ?'), ['1girl', '?']);
    });

    test('单元的区间指回原文', () {
      const s = '1girl,  A girl sits by the window.\nRain streaks the glass.';
      for (final u in promptUnits(s)) {
        expect(s.substring(u.start, u.end), u.text);
      }
    });

    test('句子里改一个词只报告一组增删', () {
      final d = diffPrompt(
        'A girl with long silver hair sits by the window, looking outside. '
        'Rain streaks the glass.',
        'A girl with long golden hair sits by the window, looking outside. '
        'Rain streaks the glass.',
      );
      expect(d.added.map((u) => u.text), [
        'A girl with long golden hair sits by the window, looking outside.',
      ]);
      expect(d.removed.map((u) => u.text), [
        'A girl with long silver hair sits by the window, looking outside.',
      ]);
    });

    test('只动句首大小写、空白、句末标点,不算改', () {
      expect(
        diffPrompt(
          '1girl. She smiles at the viewer.',
          '1girl, she  smiles at the viewer',
        ).isEmpty,
        isTrue,
      );
    });

    test('不相似的句子分别算新增和移除', () {
      final d = diffPrompt(
        'A girl sits by the window.',
        'Neon signs flicker over a wet street at night.',
      );
      expect(d.added.single.text, 'Neon signs flicker over a wet street at night.');
      expect(d.removed.single.text, 'A girl sits by the window.');
    });
  });
}
