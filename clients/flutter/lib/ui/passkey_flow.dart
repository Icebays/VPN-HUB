import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controller.dart';
import '../server_admin.dart';
import '../i18n.dart';

/// Opens a panel page in the browser: Custom Tabs on Android (passkeys
/// work there and the page can return with vpnhub://), the default
/// browser elsewhere.
Future<bool> openPanelPage(String url) {
  final mode = Platform.isAndroid ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication;
  return launchUrl(Uri.parse(url), mode: mode).catchError((_) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication));
}

/// After a sign-in answered `passkey`: shows the passkey page in the
/// browser and waits until the server says it was checked. Null when the
/// admin cancels.
Future<AdminServer?> finishWithPasskey(BuildContext context, AppController c, AdminException e) async {
  final url = e.passkeyUrl, ticket = e.ticket;
  if (url == null || ticket == null) throw e;
  final wait = c.waitPasskey(ticket);
  if (!await openPanelPage(url)) {
    wait.ignore();
    throw AdminException(tr('無法打開瀏覽器'));
  }
  if (!context.mounted) return wait;
  final nav = Navigator.of(context, rootNavigator: true);
  var showing = false;
  Object? early;
  var finished = false;
  void close(Object? r) {
    if (!showing) return;
    showing = false;
    nav.pop(r);
  }

  wait.then(
    (s) {
      finished = true;
      early = s;
      close(s);
    },
    onError: (Object err) {
      finished = true;
      early = err;
      close(err);
    },
  );
  final Object? r;
  if (finished) {
    r = early;
  } else {
    showing = true;
    r = await showDialog<Object?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('用通行密鑰確認')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('瀏覽器已打開面板的確認頁。按「使用通行密鑰」，用指紋、面容或螢幕鎖確認，然後回到這裏。')),
            SizedBox(height: 18),
            Center(child: CircularProgressIndicator()),
          ],
        ),
        actions: [
          TextButton(onPressed: () => openPanelPage(url), child: Text(tr('再打開確認頁'))),
          TextButton(onPressed: () => close(null), child: Text(tr('取消'))),
        ],
      ),
    );
    showing = false;
  }
  if (r is AdminServer) return r;
  if (r is Object) throw r;
  return null;
}
