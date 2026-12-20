import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// NFC on Android (android/…/NfcChannel.kt). The iPhone app does NFC in
/// Swift (Core NFC); other platforms have none.
///
/// - send: the admin's phone acts as an NFC tag holding a vpnhub:// link
///   (host card emulation) until [stopShare];
/// - read: the next tag held to the phone, another phone that is sending
///   or a sticker;
/// - write: a sticker.
class Nfc {
  static const _ch = MethodChannel('vpnhub/nfc');

  /// A phone finished reading what this one sends.
  static final shared = StreamController<void>.broadcast();

  /// A tag was there but could not be used (moved away, not VPN-HUB's).
  static final tagErrors = StreamController<String>.broadcast();

  static bool _wired = false;
  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'shared':
          shared.add(null);
        case 'tagError':
          tagErrors.add('${call.arguments ?? ''}');
      }
      return null;
    });
  }

  static Future<NfcStatus> status() async {
    if (!Platform.isAndroid) return const NfcStatus();
    try {
      final m = (await _ch.invokeMapMethod<String, Object?>('status')) ?? const {};
      return NfcStatus(available: m['nfc'] == true, enabled: m['enabled'] == true, canSend: m['hce'] == true);
    } on MissingPluginException {
      return const NfcStatus();
    }
  }

  static Future<void> share(String link) {
    _wire();
    return _ch.invokeMethod('share', {'link': link});
  }

  static Future<void> stopShare() => _ch.invokeMethod('stopShare');

  /// Waits for a tag; returns its link. Throws [PlatformException] with
  /// code `cancelled` after [stop].
  static Future<String> read() async {
    _wire();
    return (await _ch.invokeMethod<String>('read'))!;
  }

  /// Waits for a sticker and writes [link] to it.
  static Future<void> write(String link) {
    _wire();
    return _ch.invokeMethod('write', {'link': link});
  }

  static Future<void> stop() => _ch.invokeMethod('stop');
}

class NfcStatus {
  const NfcStatus({this.available = false, this.enabled = false, this.canSend = false});

  /// The phone has NFC.
  final bool available;

  /// NFC is switched on in the system settings.
  final bool enabled;

  /// The phone can act as a tag (send to another phone).
  final bool canSend;
}

/// What goes on a sticker: the https share link, which any phone opens
/// (the app, or its download) without the app open; but a self-signed
/// panel's page would warn about its certificate, so then the app link,
/// which carries the certificate's fingerprint.
String stickerLink({required String appLink, String? openUrl}) {
  if (openUrl == null || openUrl.isEmpty) return appLink;
  final q = Uri.tryParse(appLink)?.queryParameters ?? const {};
  return q['fp'] != null ? appLink : openUrl;
}
