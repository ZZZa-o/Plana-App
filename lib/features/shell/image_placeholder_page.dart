import 'package:flutter/material.dart';

/// 暂代原 AI 页签的图片入口，待后续图片模块接入。
class ImagePlaceholderPage extends StatelessWidget {
  const ImagePlaceholderPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 56,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    ),
  );
}
