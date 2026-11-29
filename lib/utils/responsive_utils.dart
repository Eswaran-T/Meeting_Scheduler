import 'package:flutter/material.dart';

/// Utility class for responsive design calculations
class ResponsiveUtils {
  /// Screen breakpoints
  static const double extraSmallWidth = 320; // Very small phones
  static const double smallWidth = 360; // Small phones
  static const double mediumWidth = 400; // Regular phones
  static const double largeWidth = 600; // Large phones / Small tablets
  static const double tabletWidth = 768; // Tablets
  static const double desktopWidth = 1024; // Desktop

  /// Get screen type based on width
  static ScreenType getScreenType(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width < extraSmallWidth) return ScreenType.extraSmall;
    if (width < smallWidth) return ScreenType.small;
    if (width < mediumWidth) return ScreenType.medium;
    if (width < largeWidth) return ScreenType.large;
    if (width < tabletWidth) return ScreenType.tablet;
    return ScreenType.desktop;
  }

  /// Check if screen is extra small (< 320px)
  static bool isExtraSmall(BuildContext context) =>
      MediaQuery.of(context).size.width < extraSmallWidth;

  /// Check if screen is small (< 360px)
  static bool isSmall(BuildContext context) =>
      MediaQuery.of(context).size.width < smallWidth;

  /// Check if screen is medium (< 400px)
  static bool isMedium(BuildContext context) =>
      MediaQuery.of(context).size.width < mediumWidth;

  /// Check if screen is mobile (< 600px)
  static bool isMobile(BuildContext context) =>
      MediaQuery.of(context).size.width < largeWidth;

  /// Check if screen is tablet (600px - 1024px)
  static bool isTablet(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return width >= largeWidth && width < desktopWidth;
  }

  /// Check if screen is desktop (>= 1024px)
  static bool isDesktop(BuildContext context) =>
      MediaQuery.of(context).size.width >= desktopWidth;

  /// Get responsive padding based on screen size
  static double getPadding(BuildContext context) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
        return 8;
      case ScreenType.small:
        return 12;
      case ScreenType.medium:
        return 14;
      case ScreenType.large:
        return 16;
      case ScreenType.tablet:
        return 20;
      case ScreenType.desktop:
        return 24;
    }
  }

  /// Get responsive font size multiplier
  static double getFontSizeMultiplier(BuildContext context) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
        return 0.8;
      case ScreenType.small:
        return 0.9;
      case ScreenType.medium:
        return 0.95;
      case ScreenType.large:
      case ScreenType.tablet:
      case ScreenType.desktop:
        return 1.0;
    }
  }

  /// Get responsive icon size
  static double getIconSize(BuildContext context, {double baseSize = 24}) {
    final multiplier = getFontSizeMultiplier(context);
    return baseSize * multiplier;
  }

  /// Get responsive spacing
  static double getSpacing(BuildContext context, {double baseSpacing = 16}) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
        return baseSpacing * 0.6;
      case ScreenType.small:
        return baseSpacing * 0.75;
      case ScreenType.medium:
        return baseSpacing * 0.85;
      case ScreenType.large:
      case ScreenType.tablet:
      case ScreenType.desktop:
        return baseSpacing;
    }
  }

  /// Get grid cross axis count for stat cards
  static int getStatCardCrossAxisCount(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= desktopWidth) return 4;
    if (width >= tabletWidth) return 4;
    if (width >= largeWidth) return 2;
    return 2;
  }

  /// Get stat card aspect ratio based on screen size
  static double getStatCardAspectRatio(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= desktopWidth) return 2.5;
    if (width >= tabletWidth) return 2.0;
    if (width >= largeWidth) return 1.8;
    if (width >= mediumWidth) return 1.6;
    if (width >= smallWidth) return 1.4;
    if (width >= extraSmallWidth) return 1.3;
    return 1.2;
  }

  /// Get card border radius
  static double getBorderRadius(BuildContext context) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
        return 12;
      case ScreenType.small:
        return 14;
      case ScreenType.medium:
      case ScreenType.large:
        return 16;
      case ScreenType.tablet:
      case ScreenType.desktop:
        return 20;
    }
  }

  /// Get responsive horizontal padding for content
  static EdgeInsets getContentPadding(BuildContext context) {
    final padding = getPadding(context);
    return EdgeInsets.symmetric(horizontal: padding, vertical: padding);
  }

  /// Get responsive screen padding with safe area
  static EdgeInsets getScreenPadding(BuildContext context) {
    final padding = getPadding(context);
    final mediaQuery = MediaQuery.of(context);
    return EdgeInsets.fromLTRB(
      padding,
      padding + mediaQuery.padding.top,
      padding,
      padding + mediaQuery.padding.bottom,
    );
  }

  /// Calculate max width for constrained content
  static double getMaxContentWidth(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= desktopWidth) return 1200;
    if (width >= tabletWidth) return 900;
    if (width >= largeWidth) return 700;
    return double.infinity;
  }

  /// Get number of columns for grid layouts
  static int getGridColumnCount(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= desktopWidth) return 3;
    if (width >= tabletWidth) return 2;
    if (width >= largeWidth) return 2;
    return 1;
  }

  /// Get responsive button height
  static double getButtonHeight(BuildContext context) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
        return 44;
      case ScreenType.small:
        return 48;
      case ScreenType.medium:
      case ScreenType.large:
        return 52;
      case ScreenType.tablet:
      case ScreenType.desktop:
        return 56;
    }
  }

  /// Get navigation bar height based on screen size
  static double getNavBarHeight(BuildContext context) {
    final screenType = getScreenType(context);
    switch (screenType) {
      case ScreenType.extraSmall:
      case ScreenType.small:
        return 60;
      case ScreenType.medium:
      case ScreenType.large:
        return 65;
      case ScreenType.tablet:
      case ScreenType.desktop:
        return 80;
    }
  }
}

/// Screen type enumeration
enum ScreenType {
  extraSmall, // < 320px
  small, // 320-360px
  medium, // 360-400px
  large, // 400-600px
  tablet, // 600-1024px
  desktop, // >= 1024px
}

/// Extension for easier access to responsive values
extension ResponsiveContext on BuildContext {
  /// Get screen type
  ScreenType get screenType => ResponsiveUtils.getScreenType(this);

  /// Check if extra small screen
  bool get isExtraSmall => ResponsiveUtils.isExtraSmall(this);

  /// Check if small screen
  bool get isSmall => ResponsiveUtils.isSmall(this);

  /// Check if medium screen
  bool get isMedium => ResponsiveUtils.isMedium(this);

  /// Check if mobile screen
  bool get isMobile => ResponsiveUtils.isMobile(this);

  /// Check if tablet screen
  bool get isTablet => ResponsiveUtils.isTablet(this);

  /// Check if desktop screen
  bool get isDesktop => ResponsiveUtils.isDesktop(this);

  /// Get responsive padding
  double get responsivePadding => ResponsiveUtils.getPadding(this);

  /// Get font size multiplier
  double get fontMultiplier => ResponsiveUtils.getFontSizeMultiplier(this);

  /// Get responsive spacing
  double responsiveSpacing([double base = 16]) =>
      ResponsiveUtils.getSpacing(this, baseSpacing: base);

  /// Get responsive icon size
  double responsiveIconSize([double base = 24]) =>
      ResponsiveUtils.getIconSize(this, baseSize: base);

  /// Get border radius
  double get borderRadius => ResponsiveUtils.getBorderRadius(this);

  /// Get content padding
  EdgeInsets get contentPadding => ResponsiveUtils.getContentPadding(this);

  /// Get button height
  double get buttonHeight => ResponsiveUtils.getButtonHeight(this);
}
