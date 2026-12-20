import 'package:material_ui/material_ui.dart';

/// Bangumi (`bgm.tv` / `bangumi.tv`) 官网风格视觉色板与全局 Material 3 主题配置。
abstract final class BangumiTheme {
  /// Bangumi 官网标志性顶栏与吉祥物樱花粉（`#F09199`）。
  static const Color brandPink = Color(0xFFF09199);

  /// 交互主色（按钮、进度条、激活态图标）：在保留樱花粉调性的同时满足白字清晰对比度。
  static const Color primaryPink = Color(0xFFD96472);

  /// 浅樱花胶囊底色（左侧导航选中项、活跃选集、弹幕条数徽标）。
  static const Color sakuraSoft = Color(0xFFFCE8EB);

  /// 浅粉悬停 / 次级强调容器色。
  static const Color sakuraContainer = Color(0xFFFAD8DD);

  /// 浅粉容器上的深玫红文字色。
  static const Color onSakuraDark = Color(0xFF5A1B24);

  /// 柔和樱花粉描边色。
  static const Color sakuraBorder = Color(0xFFF1CFD4);

  /// 主页面暖雪白画布底色（对齐 bgm.tv 清爽明亮的内容底色）。
  static const Color canvasBg = Color(0xFFFCFAFA);

  /// 左侧常驻导航栏与播放页右侧工作台暖珍珠灰粉底色。
  static const Color railBg = Color(0xFFF6F0F1);

  /// 卡片与列表项纯白表面色。
  static const Color cardBg = Color(0xFFFFFFFF);

  /// 未启用条目柔和灰粉底色。
  static const Color mutedCardBg = Color(0xFFF2EBEC);

  /// 分割线与卡片细边框色。
  static const Color divider = Color(0xFFEBDCE0);

  /// 封面占位底色与图标色。
  static const Color posterFallbackBg = Color(0xFFF8E6E9);
  static const Color posterFallbackIcon = Color(0xFFC4838D);

  /// 播放器暗场舞台与浮层配色（深暖炭黑衬托樱花粉点缀）。
  static const Color stageBg = Color(0xFF131012);
  static const Color stageShadow = Color(0x2238151B);
  static const Color stageOverlayScrim = Color(0x99100C0E);
  static const Color stageOverlayCard = Color(0xEB1E171A);
  static const Color stageAccentPink = Color(0xFFF09199);
  static const Color stageSoftPink = Color(0xFFFFBCC3);

  /// 状态成功提示色（温润青绿，避免刺眼荧光绿）。
  static const Color successText = Color(0xFF2B7A5B);

  /// Bangumi 五类收藏状态视觉样式映射：(胶囊底色, 图标, 中文文案)。
  /// `1` = 想看, `2` = 看过, `3` = 在看, `4` = 搁置, `5` = 抛弃。
  static (Color background, IconData icon, String label)? collectionBadgeOf(
    int? collectionType,
  ) {
    return switch (collectionType) {
      1 => (const Color(0xE6C66A38), Icons.bookmark_rounded, '想看'),
      2 => (const Color(0xE6287356), Icons.check_circle_rounded, '看过'),
      3 => (primaryPink, Icons.favorite_rounded, '在看'),
      4 => (const Color(0xE6685B78), Icons.pause_circle_filled_rounded, '搁置'),
      5 => (const Color(0xE6595053), Icons.remove_circle_outline_rounded, '抛弃'),
      _ => null,
    };
  }

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: brandPink,
      brightness: Brightness.light,
    );
    final scheme = baseScheme.copyWith(
      primary: primaryPink,
      onPrimary: Colors.white,
      primaryContainer: sakuraContainer,
      onPrimaryContainer: onSakuraDark,
      secondary: const Color(0xFFB45B67),
      secondaryContainer: sakuraSoft,
      onSecondaryContainer: onSakuraDark,
      surface: canvasBg,
      surfaceContainerLowest: cardBg,
      surfaceContainerLow: const Color(0xFFFAF5F6),
      surfaceContainer: railBg,
      surfaceContainerHigh: const Color(0xFFF2E9EB),
      surfaceContainerHighest: const Color(0xFFEBE0E2),
      onSurface: const Color(0xFF241B1D),
      onSurfaceVariant: const Color(0xFF6E5B5F),
      outline: const Color(0xFFC6B0B4),
      outlineVariant: divider,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvasBg,
      dividerColor: divider,
      // 注意：hoverColor / highlightColor 会由 InkWell 作为前景叠加层绘制在海报卡片与按钮上方，
      // 必须使用低透明度樱花粉（切勿使用 0xFF 不透明色，否则悬停海报卡片时会遮盖封面导致“白屏”）。
      hoverColor: const Color(0x12F09199),
      highlightColor: const Color(0x1AF09199),
      splashColor: const Color(0x22F09199),
      canvasColor: const Color(0xFFFFFCFD),
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xFFFFFCFD),
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shadowColor: const Color(0x2AE0707D),
        position: PopupMenuPosition.under,
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: sakuraBorder, width: 1.15),
        ),
        iconColor: primaryPink,
        iconSize: 17,
        textStyle: const TextStyle(
          color: Color(0xFF2E2225),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              color: onSakuraDark,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            );
          }
          return const TextStyle(
            color: Color(0xFF2E2225),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          );
        }),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(Color(0xFFFFFCFD)),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Color(0x2AE0707D)),
          elevation: const WidgetStatePropertyAll(10),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: sakuraBorder, width: 1.15),
            ),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(Color(0xFFFFFCFD)),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Color(0x2AE0707D)),
          elevation: const WidgetStatePropertyAll(10),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: sakuraBorder, width: 1.15),
            ),
          ),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xFF241B1D),
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
        iconTheme: IconThemeData(color: Color(0xFF4A383C)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: railBg,
        indicatorColor: sakuraContainer,
        selectedIconTheme: const IconThemeData(color: primaryPink, size: 23),
        unselectedIconTheme: const IconThemeData(
          color: Color(0xFF756165),
          size: 22,
        ),
        selectedLabelTextStyle: const TextStyle(
          color: onSakuraDark,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: const TextStyle(
          color: Color(0xFF756165),
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: railBg,
        indicatorColor: sakuraContainer,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: divider),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: primaryPink,
        unselectedLabelColor: Color(0xFF756165),
        indicatorColor: brandPink,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: sakuraBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          side: const WidgetStatePropertyAll(BorderSide(color: sakuraBorder)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return sakuraContainer;
            }
            return cardBg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return onSakuraDark;
            }
            return const Color(0xFF5D4A4E);
          }),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBg,
        selectedColor: sakuraContainer,
        side: const BorderSide(color: divider),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFFDFAFA),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandPink, width: 1.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF2B2023),
        contentTextStyle: const TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
