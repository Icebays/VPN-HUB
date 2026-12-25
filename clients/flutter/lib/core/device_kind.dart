/// What a LAN device is, guessed from its name and its address: the same
/// guess as the router's web pages (vhos/kit.js).
library;

/// Name patterns, in the order they are tried.
final _names = [
  ('tablet', RegExp(r'平板|ipad|galaxy-?tab|\btab[-_ ]|matepad|mipad|xiaomi-?pad|kindle|fire-?hd', caseSensitive: false)),
  ('nas', RegExp(r'\bnas\b|synology|diskstation|qnap|truenas|unraid|openmediavault', caseSensitive: false)),
  ('console', RegExp(r'遊戲機|playstation|\bps[345]\b|ps[345]-|xbox|nintendo|switch-?lite|(?:^|\s)switch|steam-?deck', caseSensitive: false)),
  (
    'tv',
    RegExp(
      r'電視|機頂盒|\btv\b|-tv|tv-|smarttv|chromecast|roku|apple-?tv|fire-?tv|firestick|shield|bravia|webos|tizen|mibox|mi-?box|xiaomi-?tv|hisense|tcl',
      caseSensitive: false,
    ),
  ),
  (
    'phone',
    RegExp(
      r'手機|iphone|android|galaxy|\bsm-[a-z]\d|pixel|redmi|xiaomi|\bmi-?\d|poco|huawei|honor|oppo|vivo|oneplus|realme|nokia|motorola|moto-|nothing-?phone|meizu',
      caseSensitive: false,
    ),
  ),
  (
    'computer',
    RegExp(
      r'電腦|筆電|macbook|imac|mac-?mini|mac-?studio|mac-?pro|desktop-|laptop-|thinkpad|surface|windows|ubuntu|debian|fedora|\barch\b|manjaro|\bmint\b|raspberrypi|\bpi\b|-pc\b|^pc-|workstation',
      caseSensitive: false,
    ),
  ),
  ('printer', RegExp(r'打印機|印表機|printer|epson|canon|brother|\bhp[0-9a-f]{6}|deskjet|laserjet|officejet', caseSensitive: false)),
  (
    'iot',
    RegExp(
      r'插座|燈泡|攝影機|鏡頭|掃地|^esp[_-]|esp32|esp8266|tasmota|shelly|tuya|sonoff|yeelight|\bhue\b|\bnest\b|\becho\b|alexa|homepod|camera|\bcam\b|ipcam|ring-|roborock|roomba|vacuum|\bplug\b|\bbulb\b|zigbee|aqara|xiaomi-?(?:gateway|sensor)',
      caseSensitive: false,
    ),
  ),
  ('net', RegExp(r'路由|openwrt|router|\bap\b|-ap\b|unifi|tp-?link|mesh|repeater|extender|asus-?rt|\brt-', caseSensitive: false)),
];

/// The makers whose devices are nearly all of one kind.
const _makers = {
  'computer': {'B8:27:EB', 'DC:A6:32', 'E4:5F:01', 'D8:3A:DD', '2C:CF:67', '00:50:56', '00:0C:29', '52:54:00', '08:00:27', '00:15:5D'},
  'iot': {'24:0A:C4', '30:AE:A4', '84:F3:EB', 'A4:CF:12', 'EC:FA:BC', '24:6F:28', '7C:9E:BD', '3C:71:BF', 'BC:DD:C2', 'C8:2B:96', '08:3A:F2'},
};

/// phone, tablet, computer, nas, tv, console, iot, printer, net or other.
String deviceKind(String name, String mac) {
  if (name.isNotEmpty) {
    for (final (kind, re) in _names) {
      if (re.hasMatch(name)) return kind;
    }
  }
  final m = mac.toUpperCase();
  if (m.length < 8) return 'other';
  for (final e in _makers.entries) {
    if (e.value.contains(m.substring(0, 8))) return e.key;
  }
  // The private, random address phones use on Wi-Fi.
  return (int.tryParse(m[1], radix: 16) ?? 0) & 2 != 0 ? 'phone' : 'other';
}
