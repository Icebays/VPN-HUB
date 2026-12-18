import 'dart:io' show Platform;

/// The operating systems the app runs on.
enum Os { android, ios, macos, windows, linux }

/// The platform the screens are laid out for. The README screenshot test sets
/// [override] to draw another platform's screens from a Linux desktop.
abstract final class Plat {
  static Os? override;

  static Os get os =>
      override ??
      (Platform.isAndroid
          ? Os.android
          : Platform.isIOS
          ? Os.ios
          : Platform.isMacOS
          ? Os.macos
          : Platform.isWindows
          ? Os.windows
          : Os.linux);

  static bool get isAndroid => os == Os.android;
  static bool get isIOS => os == Os.ios;
  static bool get isMacOS => os == Os.macos;
  static bool get isWindows => os == Os.windows;
  static bool get isLinux => os == Os.linux;
  static bool get mobile => isAndroid || isIOS;
}
