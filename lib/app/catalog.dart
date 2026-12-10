import 'config.dart';
import 'network/api_client.dart';
import 'network/api_exception.dart';

/// How a store product is personalized.
enum ProductMode {
  /// Shoppers design every print area in the full editor.
  fullCustom,

  /// Shoppers change what an approved design allows.
  easyCustomize,

  /// Anything else (ready to buy, standard): not shown in this app.
  other;

  static ProductMode fromApi(Object? value) => switch (value) {
        'full_custom' => ProductMode.fullCustom,
        'easy_customize' => ProductMode.easyCustomize,
        _ => ProductMode.other,
      };
}

class ProductVariant {
  const ProductVariant({required this.id, required this.title});
  final String id;
  final String title;
}

/// The product fields the editor needs: the product ID and a variant ID.
class ProductSummary {
  const ProductSummary(
      {required this.id,
      required this.title,
      required this.imageUrl,
      required this.mode,
      required this.variants});

  final String id;
  final String title;
  final String? imageUrl;
  final ProductMode mode;
  final List<ProductVariant> variants;

  static ProductSummary? tryParse(Object? value, Uri origin) {
    if (value is! Map) return null;
    final id = value['id'], title = value['title'], image = value['imageUrl'];
    if (id is! String || id.isEmpty || title is! String) return null;
    final variants = [
      for (final row in value['variants'] as List? ?? const [])
        if (row is Map &&
            row['id'] is String &&
            (row['id'] as String).isNotEmpty)
          ProductVariant(
              id: row['id'] as String,
              title: row['title'] is String ? row['title'] as String : ''),
    ];
    final imageUri = image is String ? Uri.tryParse(image) : null;
    return ProductSummary(
        id: id,
        title: title,
        imageUrl:
            imageUri == null ? null : origin.resolveUri(imageUri).toString(),
        mode: ProductMode.fromApi(value['customizationMode']),
        variants: variants);
  }
}

/// Loads one product. The editor needs its ID, mode and a variant ID.
Future<ProductSummary> loadProduct(ApiClient api, String id) async {
  final result = await api.getJson(ApiEndpoints.product(id));
  final product = ProductSummary.tryParse(result['product'], api.apiOrigin);
  if (product == null ||
      product.mode == ProductMode.other ||
      product.variants.isEmpty) {
    throw const ApiException(ApiFailureKind.invalidResponse);
  }
  return product;
}
