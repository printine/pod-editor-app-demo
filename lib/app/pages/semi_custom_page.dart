import 'package:flutter/material.dart';

import '../catalog.dart';
import '../editor/pod_editor.dart';
import '../ui/ui.dart';

/// Semi-custom: the live preview (WebView) on top and the native
/// personalization form under it, all on white.
class SemiCustomPage extends StatelessWidget {
  const SemiCustomPage({super.key, required this.product});
  final ProductSummary product;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar:
          AppBar(title: Text(product.title), backgroundColor: AppColors.paper),
      body: ListView(
        padding:
            EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          PodEditorSurface(
              product: product, variantId: product.variants.first.id),
        ],
      ),
    );
  }
}
