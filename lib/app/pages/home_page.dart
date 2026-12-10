import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../catalog.dart';
import '../config.dart';
import '../editor/pod_editor.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../pod/pod_session.dart';
import '../ui/ui.dart';
import 'semi_custom_page.dart';

class _Demo {
  const _Demo(
      {required this.productId,
      required this.mode,
      required this.title,
      required this.text,
      required this.image,
      required this.tags});
  final String productId, mode, title, text, image;
  final List<String> tags;
}

const _demos = [
  _Demo(
    productId: DemoProducts.fullCustom,
    mode: 'Full Custom',
    title: 'Design every print area',
    text: 'Start from a blank product in the complete designer.',
    image: 'assets/images/full-custom.jpg',
    tags: ['Text', 'Photos', 'Clipart', 'Live mockup'],
  ),
  _Demo(
    productId: DemoProducts.semiCustom,
    mode: 'Semi-custom',
    title: 'Personalize a ready design',
    text: 'Change only what the designer unlocked, in a native form.',
    image: 'assets/images/semi-custom.jpg',
    tags: ['Photo', 'Text', 'Font', 'Color'],
  ),
];

/// Two demo entries, one per editor mode, then how it works and links.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _products = <String, Future<ProductSummary>>{};
  String? _opening;
  final _scroll = ScrollController();

  /// True once the page scrolls under the top bar, which then turns frosted.
  bool _scrolled = false;

  /// Loads a demo product once; a failed load is retried on the next tap.
  Future<ProductSummary> _product(String id) =>
      _products[id] ??= loadProduct(Get.find<ApiClient>(), id)
          .catchError((Object error, StackTrace stack) {
        _products.remove(id);
        Error.throwWithStackTrace(error, stack);
      });

  @override
  void initState() {
    super.initState();
    // Start loading both demo products right away, so the cards open fast.
    for (final demo in _demos) {
      _product(demo.productId).ignore();
    }
    _scroll.addListener(_updateScrolled);
    // The page can open already scrolled (a restored offset) without a
    // scroll event, so check once after the first frame too.
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrolled());
  }

  void _updateScrolled() {
    if (!mounted || !_scroll.hasClients) return;
    final scrolled = _scroll.offset > 2;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open(_Demo demo) async {
    if (_opening != null) return;
    setState(() => _opening = demo.productId);
    try {
      final product = await _product(demo.productId);
      final variantId = product.variants.first.id;
      if (product.mode == ProductMode.fullCustom) {
        // The editor closes with the saved design, or null when the shopper
        // leaves without saving. Either way they are back on this page.
        final design = await Get.to<PodDesign>(
            () => PodEditorPage(product: product, variantId: variantId));
        if (design != null) AppNotice.success('Design saved.');
      } else {
        await Get.to(() => SemiCustomPage(product: product));
      }
    } catch (error) {
      AppNotice.error(
          error is ApiException && error.kind == ApiFailureKind.network
              ? 'Could not connect to the store. Check your connection.'
              : 'Could not open the demo. Please try again.');
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _launch(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          body: Stack(children: [
            const _Glow(),
            CustomScrollView(controller: _scroll, slivers: [
              _topBar(),
              const SliverToBoxAdapter(child: _Hero()),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                sliver: SliverList.list(children: [
                  for (final (i, demo) in _demos.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: _DemoCard(
                        index: i + 1,
                        demo: demo,
                        busy: _opening == demo.productId,
                        onTap: _opening == null ? () => _open(demo) : null,
                      ),
                    ),
                ]),
              ),
              const SliverToBoxAdapter(child: _SectionTitle('How it works')),
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
                  child: _Steps(steps: [
                    (
                      'Opens the editor',
                      'The pod-editor web SDK, built into the app.'
                    ),
                    (
                      'Loads everything locally',
                      'Pages, fonts and images come from the device.'
                    ),
                    (
                      'Saves to your store',
                      'Photos and finished designs go to your server.'
                    ),
                  ]),
                ),
              ),
              const SliverToBoxAdapter(child: _SectionTitle('Resources')),
              SliverToBoxAdapter(
                child: GroupedSection(
                  children: [
                    for (final (icon, title, subtitle, url) in const [
                      (
                        Icons.inventory_2_outlined,
                        'Package on npm',
                        '@printine/pod-editor',
                        'https://www.npmjs.com/package/@printine/pod-editor'
                      ),
                      (
                        Icons.menu_book_outlined,
                        'Developer docs',
                        'developers.printine.dev',
                        'https://developers.printine.dev/'
                      ),
                    ])
                      GroupedRow(
                        icon: icon,
                        title: title,
                        subtitle: subtitle,
                        trailing: const Icon(Icons.north_east_rounded,
                            size: 18, color: AppColors.faint),
                        onTap: () => _launch(url),
                      ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                  child:
                      SizedBox(height: MediaQuery.paddingOf(context).bottom)),
            ]),
          ]),
        ));
  }

  /// The bar pinned to the top, with the logo. Clear at the top of the page,
  /// frosted with a hairline once content scrolls under it.
  Widget _topBar() => SliverAppBar(
        pinned: true,
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        title: SvgPicture.asset('assets/logo.svg', height: 22),
        flexibleSpace: AnimatedOpacity(
          opacity: _scrolled ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: AppColors.paper.withOpacity(.86),
                    border: const Border(
                        bottom: BorderSide(color: AppColors.line, width: .5))),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
}

/// A soft brand glow in the top right corner, fixed behind the page.
class _Glow extends StatelessWidget {
  const _Glow();

  @override
  Widget build(BuildContext context) => Positioned(
        top: -120,
        right: -100,
        child: IgnorePointer(
          child: Container(
            width: 340,
            height: 340,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                AppColors.brand2.withOpacity(.20),
                AppColors.brand2.withOpacity(0),
              ]),
            ),
          ),
        ),
      );
}

/// Page title, what the SDK is for, and how to install it.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Editor SDK',
            style: TextStyle(
                fontSize: 38,
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2)),
        const SizedBox(height: 10),
        const Text(
            'Two ways to let shoppers personalize print-on-demand products.',
            style:
                TextStyle(fontSize: 16, height: 1.45, color: AppColors.soft)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: AppColors.brandSoft,
              borderRadius: BorderRadius.circular(8)),
          child: Text('npm i @printine/pod-editor',
              style:
                  monoStyle.copyWith(fontSize: 12.5, color: AppColors.brand)),
        ),
      ]),
    );
  }
}

/// A sentence-case section heading, aligned with the cards below it.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
        child: Text(text,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.3)),
      );
}

/// Numbered steps joined by a line, on one white card.
class _Steps extends StatelessWidget {
  const _Steps({required this.steps});
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 4),
      decoration: BoxDecoration(
          color: AppColors.paper, borderRadius: BorderRadius.circular(20)),
      child: Column(children: [
        for (final (i, (title, text)) in steps.indexed)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      color: AppColors.brandSoft, shape: BoxShape.circle),
                  child: Text('${i + 1}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brand)),
                ),
                if (i < steps.length - 1)
                  Expanded(
                    child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                            color: AppColors.line,
                            borderRadius: BorderRadius.circular(1))),
                  ),
              ]),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3, bottom: 18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(text,
                            style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.4,
                                color: AppColors.soft)),
                      ]),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// A large tappable card: product image, mode, title and what shoppers can do.
class _DemoCard extends StatelessWidget {
  const _DemoCard(
      {required this.index,
      required this.demo,
      required this.busy,
      this.onTap});
  final int index;
  final _Demo demo;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0F15162E), blurRadius: 4, offset: Offset(0, 1)),
          BoxShadow(
              color: Color(0x1415162E), blurRadius: 30, offset: Offset(0, 12)),
        ],
      ),
      child: Material(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Stack(fit: StackFit.expand, children: [
                    // The photos are square on near-white: show them whole,
                    // with their left and right edges faded into the card.
                    ColoredBox(
                      color: AppColors.paper,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                                colors: [
                                  Colors.transparent,
                                  Colors.white,
                                  Colors.white,
                                  Colors.transparent
                                ],
                                stops: [
                                  0,
                                  .12,
                                  .88,
                                  1
                                ]).createShader(rect),
                            child: Image.asset(demo.image, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 12,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(5, 5, 11, 5),
                        decoration: BoxDecoration(
                            color: AppColors.paper.withOpacity(.92),
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: const [
                              BoxShadow(
                                  color: Color(0x1415162E),
                                  blurRadius: 10,
                                  offset: Offset(0, 2)),
                            ]),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                                color: AppColors.ink, shape: BoxShape.circle),
                            child: Text('$index',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 7),
                          Text(demo.mode,
                              style: const TextStyle(
                                  color: AppColors.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(demo.title,
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -.3)),
                              const SizedBox(height: 4),
                              Text(demo.text,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      color: AppColors.soft)),
                            ]),
                      ),
                      const SizedBox(width: 12),
                      _GoButton(busy: busy),
                    ]),
                    const SizedBox(height: 14),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final tag in demo.tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppColors.line)),
                          child: Text(tag,
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.soft,
                                  fontWeight: FontWeight.w500)),
                        ),
                    ]),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The round brand button on a demo card; a spinner while the demo opens.
class _GoButton extends StatelessWidget {
  const _GoButton({required this.busy});
  final bool busy;

  @override
  Widget build(BuildContext context) => Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.brand2, AppColors.brand]),
          boxShadow: [
            BoxShadow(
                color: AppColors.brand.withOpacity(.30),
                blurRadius: 14,
                offset: const Offset(0, 6)),
          ],
        ),
        child: busy
            ? const Padding(
                padding: EdgeInsets.all(13),
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.arrow_forward_rounded,
                color: Colors.white, size: 20),
      );
}
