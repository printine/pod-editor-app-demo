/// The store server the app talks to. Override it with
/// `--dart-define=PRINTINE_API_BASE_URL=https://shop.example.com`.
/// It must be an HTTPS origin with no path.
class AppConfig {
  AppConfig(this.apiOrigin)
      : assert(apiOrigin.scheme == 'https', 'The API origin must use HTTPS');

  static const String defaultApiOrigin = String.fromEnvironment(
    'PRINTINE_API_BASE_URL',
    defaultValue: 'https://demo.printine.dev',
  );

  final Uri apiOrigin;

  factory AppConfig.fromEnvironment() =>
      AppConfig(parseHttpsOrigin(defaultApiOrigin));

  static Uri parseHttpsOrigin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(
          value, 'value', 'Expected an HTTPS origin without a path or query');
    }
    return Uri(
        scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null);
  }
}

/// The demo products, one per editor mode. Replace them with products from
/// your own store.
abstract final class DemoProducts {
  /// A Full Custom product: running shoes.
  static const String fullCustom = 'prd_17c3a7e6-1828-4562-b576-7fa5670ec049';

  /// A semi-custom (easy customize) product: a flat brim hat.
  static const String semiCustom = 'prd_c37444f6-1e6d-4fed-be5a-e77cb792757b';
}

/// Store server endpoints used by this app.
abstract final class ApiEndpoints {
  /// One product, with its customization mode and variants.
  static String product(String id) =>
      '/api/store/products/${Uri.encodeComponent(id)}';

  /// basePlate and design data for one product variant.
  static const String customizationContext = '/api/store/customization-context';

  /// Full Custom drafts: create, then save each version.
  static const String customizations = '/api/store/customizations';
  static String customization(String id) =>
      '$customizations/${Uri.encodeComponent(id)}';
  static String customizationPreview(String id) =>
      '${customization(id)}/preview';

  /// Semi-custom (easy customize) results.
  static const String easyCustomizations = '/api/store/easy-customizations';
  static String easyCustomizationPreview(String id) =>
      '$easyCustomizations/${Uri.encodeComponent(id)}/preview';

  /// Photo uploads and "My images".
  static const String customizationImages = '/api/store/customization-images';
}
