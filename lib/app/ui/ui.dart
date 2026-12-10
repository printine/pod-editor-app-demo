import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Brand colors shared with the Printine website, on a grouped app background.
abstract final class AppColors {
  static const Color ink = Color(0xFF15161F);
  static const Color soft = Color(0xFF5D6072);
  static const Color faint = Color(0xFF9A9CAB);
  static const Color line = Color(0xFFE6E7EE);
  static const Color brand = Color(0xFF3540A5);
  static const Color brand2 = Color(0xFF5B67E0);
  static const Color brandSoft = Color(0xFFEEF0FB);
  static const Color paper = Color(0xFFFFFFFF);

  /// Page background: cards and grouped lists sit on it in white.
  static const Color background = Color(0xFFF4F5F8);

  /// Behind product images and previews.
  static const Color stage = Color(0xFFF6F7FA);
  static const Color error = Color(0xFFB42318);
  static const Color success = Color(0xFF1F7A42);
  static const Color successSoft = Color(0xFFE7F6EC);
}

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.brand,
        primary: AppColors.brand,
        surface: AppColors.background,
        onSurface: AppColors.ink),
    scaffoldBackgroundColor: AppColors.background,
  );
  return base.copyWith(
    textTheme: base.textTheme
        .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: true,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
          color: AppColors.ink, fontSize: 17, fontWeight: FontWeight.w600),
    ),
    dividerColor: AppColors.line,
    chipTheme: base.chipTheme.copyWith(
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
  );
}

/// Short messages at the bottom of the screen. A new message replaces the old one.
abstract final class AppNotice {
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  static void success(String message) => _show(message);
  static void info(String message) => _show(message);
  static void error(String message) => _show(message, error: true);

  static void _show(String message, {bool error = false}) {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: error ? AppColors.error : AppColors.ink,
          duration: Duration(seconds: error ? 4 : 2)));
  }
}

/// A full-width button. [primary] is filled with the brand color.
class AppButton extends StatelessWidget {
  const AppButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.primary = true,
      this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary, busy;

  @override
  Widget build(BuildContext context) {
    final style = (primary
            ? FilledButton.styleFrom(
                backgroundColor: AppColors.brand,
                disabledBackgroundColor: AppColors.brand.withOpacity(.35),
                disabledForegroundColor: Colors.white)
            : FilledButton.styleFrom(
                backgroundColor: AppColors.paper,
                foregroundColor: AppColors.ink,
                side: const BorderSide(color: AppColors.line)))
        .copyWith(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    );
    return FilledButton(
      style: style,
      onPressed: busy ? () {} : onPressed,
      child: busy
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: primary ? Colors.white : AppColors.brand))
          : Text(label),
    );
  }
}

/// The demo store's small button for actions in the personalization form
/// and on the move canvas: 8 px corners, 12 px text. [dark] is filled with
/// ink (Replace, Done); otherwise white with a hairline (Move).
class StoreButton extends StatelessWidget {
  const StoreButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.dark = false,
      this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8)});
  final String label;
  final VoidCallback? onPressed;
  final bool dark;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null ? .5 : 1,
        child: Material(
          color: dark ? AppColors.ink : AppColors.paper,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: dark
                  ? BorderSide.none
                  : const BorderSide(color: AppColors.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: padding,
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.25,
                      color: dark ? Colors.white : AppColors.ink)),
            ),
          ),
        ),
      );
}

/// The bar pinned to the bottom of a page, holding its main action.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
            color: AppColors.paper,
            border: Border(top: BorderSide(color: AppColors.line))),
        child: SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: child),
        ),
      );
}

/// A titled group of rows on a white rounded card, like iOS grouped lists.
class GroupedSection extends StatelessWidget {
  const GroupedSection(
      {super.key,
      this.title,
      required this.children,
      this.footer,
      this.dividerIndent = 60});
  final String? title;
  final String? footer;
  final List<Widget> children;

  /// Where row dividers start: after the icon for [GroupedRow]s.
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title!.toUpperCase(),
                style: const TextStyle(
                    fontSize: 12.5,
                    letterSpacing: .4,
                    fontWeight: FontWeight.w600,
                    color: AppColors.faint)),
          ),
        Container(
          decoration: BoxDecoration(
              color: AppColors.paper, borderRadius: BorderRadius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(height: 1, thickness: 1, indent: dividerIndent),
              children[i],
            ],
          ]),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(footer!,
                style: const TextStyle(
                    fontSize: 13, height: 1.4, color: AppColors.soft)),
          ),
      ]),
    );
  }
}

/// A row in a [GroupedSection]: a tinted icon, a title and an optional subtitle.
class GroupedRow extends StatelessWidget {
  const GroupedRow(
      {super.key,
      required this.icon,
      required this.title,
      this.subtitle,
      this.trailing,
      this.onTap,
      this.tint = AppColors.brandSoft,
      this.iconColor = AppColors.brand});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color tint, iconColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
                color: tint, borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w500)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: const TextStyle(
                        fontSize: 13, height: 1.35, color: AppColors.soft)),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      ),
    );
  }
}

const monoStyle = TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: ['Courier', 'monospace'],
    fontSize: 13);
