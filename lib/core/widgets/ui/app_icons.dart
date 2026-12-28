import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Thin outline icons with round ends, from Lucide (lucide.dev; licence in
/// assets/fonts/Lucide-LICENSE.txt). To add one, look its code up by name
/// in Lucide's codepoints.json. Release builds keep only the ones used.
abstract final class AppIcons {
  static const _font = 'Lucide';

  static const home = IconData(0xe0f5, fontFamily: _font);
  static const products = IconData(0xe129, fontFamily: _font);
  static const sales = IconData(0xe5ac, fontFamily: _font);
  static const manage = IconData(0xe0ff, fontFamily: _font);
  static const scan = IconData(0xe258, fontFamily: _font);
  static const barcode = IconData(0xe535, fontFamily: _font);
  static const labels = IconData(0xe533, fontFamily: _font);
  static const addProduct = IconData(0xe268, fontFamily: _font);
  static const wallet = IconData(0xe204, fontFamily: _font);
  static const dayDone = IconData(0xe2b8, fontFamily: _font);
  static const customers = IconData(0xe46e, fontFamily: _font);
  static const search = IconData(0xe151, fontFamily: _font);
  static const close = IconData(0xe1b2, fontFamily: _font);
  static const add = IconData(0xe13d, fontFamily: _font);
  static const back = IconData(0xe06e, fontFamily: _font);
  static const forward = IconData(0xe06f, fontFamily: _font);
  static const down = IconData(0xe06d, fontFamily: _font);
  static const list = IconData(0xe106, fontFamily: _font);
  static const share = IconData(0xe155, fontFamily: _font);
  static const send = IconData(0xe152, fontFamily: _font);
  static const upload = IconData(0xe19e, fontFamily: _font);
  static const printer = IconData(0xe141, fontFamily: _font);
  static const edit = IconData(0xe1f9, fontFamily: _font);
  static const delete = IconData(0xe18e, fontFamily: _font);
  static const cart = IconData(0xe15c, fontFamily: _font);
  static const warning = IconData(0xe193, fontFamily: _font);
  static const none = IconData(0xe051, fontFamily: _font);
  static const notFound = IconData(0xe4ad, fontFamily: _font);
  static const bank = IconData(0xe23a, fontFamily: _font);
  static const trend = IconData(0xe191, fontFamily: _font);
  static const chart = IconData(0xe2a3, fontFamily: _font);
  static const invoice = IconData(0xe0cc, fontFamily: _font);
  static const gift = IconData(0xe0e1, fontFamily: _font);
  static const stock = IconData(0xe2d0, fontFamily: _font);
  static const catalogue = IconData(0xe549, fontFamily: _font);
  static const shop = IconData(0xe3e4, fontFamily: _font);
  static const businesses = IconData(0xe290, fontFamily: _font);
  static const staff = IconData(0xe1a4, fontFamily: _font);
  static const attendance = IconData(0xe2b7, fontFamily: _font);
  static const history = IconData(0xe1f5, fontFamily: _font);
  static const safe = IconData(0xe1ff, fontFamily: _font);
  static const unsafe = IconData(0xe1fe, fontFamily: _font);
  static const sheet = IconData(0xe326, fontFamily: _font);
  static const sync = IconData(0xe145, fontFamily: _font);
  static const bell = IconData(0xe059, fontFamily: _font);
  static const sun = IconData(0xe178, fontFamily: _font);
  static const moon = IconData(0xe11e, fontFamily: _font);
  static const language = IconData(0xe0fe, fontFamily: _font);
  static const help = IconData(0xe082, fontFamily: _font);
  static const info = IconData(0xe0f9, fontFamily: _font);
  static const lock = IconData(0xe10b, fontFamily: _font);
  static const plan = IconData(0xe1d6, fontFamily: _font);
  static const receive = IconData(0xe318, fontFamily: _font);
  static const count = IconData(0xe219, fontFamily: _font);
  static const order = IconData(0xe194, fontFamily: _font);
  static const places = IconData(0xe3e6, fontFamily: _font);
  static const importFile = IconData(0xe32a, fontFamily: _font);
  static const expiry = IconData(0xe304, fontFamily: _font);
  static const moved = IconData(0xe24a, fontFamily: _font);
  static const kinds = IconData(0xe4b3, fontFamily: _font);
  static const clock = IconData(0xe087, fontFamily: _font);
  static const cash = IconData(0xe052, fontFamily: _font);
  static const phone = IconData(0xe163, fontFamily: _font);
  static const card = IconData(0xe0aa, fontFamily: _font);
  static const pause = IconData(0xe07f, fontFamily: _font);
  static const qr = IconData(0xe1df, fontFamily: _font);
  static const percent = IconData(0xe132, fontFamily: _font);
  static const estimate = IconData(0xe320, fontFamily: _font);
  static const addCustomer = IconData(0xe1a2, fontFamily: _font);
  static const minus = IconData(0xe11c, fontFamily: _font);
  static const up = IconData(0xe070, fontFamily: _font);
  static const check = IconData(0xe06c, fontFamily: _font);
  static const done = IconData(0xe226, fontFamily: _font);
  static const problem = IconData(0xe077, fontFamily: _font);
  static const star = IconData(0xe176, fontFamily: _font);
  static const addPhoto = IconData(0xe1f7, fontFamily: _font);
  static const photo = IconData(0xe0f6, fontFamily: _font);
  static const photos = IconData(0xe5c4, fontFamily: _font);
  static const camera = IconData(0xe064, fontFamily: _font);
  static const sparkles = IconData(0xe412, fontFamily: _font);
  // Trezora AI.
  static const bot = IconData(0xe1bb, fontFamily: _font);
  static const arrowUpRight = IconData(0xe04d, fontFamily: _font);
  static const arrowUp = IconData(0xe04a, fontFamily: _font);
  static const arrowRight = IconData(0xe049, fontFamily: _font);
  static const moreVertical = IconData(0xe0b7, fontFamily: _font);
  static const userCheck = IconData(0xe1a0, fontFamily: _font);
  static const boxes = IconData(0xe2d0, fontFamily: _font);
  static const price = IconData(0xe17f, fontFamily: _font);
  static const note = IconData(0xe303, fontFamily: _font);
  static const number = IconData(0xe0ef, fontFamily: _font);
  static const weight = IconData(0xe530, fontFamily: _font);
  static const liquid = IconData(0xe0b4, fontFamily: _font);
  static const length = IconData(0xe14b, fontFamily: _font);
  static const bag = IconData(0xe15b, fontFamily: _font);
  static const copy = IconData(0xe09e, fontFamily: _font);
  static const calendar = IconData(0xe063, fontFamily: _font);
  static const layers = IconData(0xe529, fontFamily: _font);
  static const tracked = IconData(0xe266, fontFamily: _font);
  static const food = IconData(0xe3a9, fontFamily: _font);
  static const veg = IconData(0xe2de, fontFamily: _font);
  static const meat = IconData(0xe25b, fontFamily: _font);

  // The computer's menu and top bar.
  static const dashboard = IconData(0xe1c1, fontFamily: _font);
  static const settings = IconData(0xe154, fontFamily: _font);
  static const monitor = IconData(0xe11d, fontFamily: _font);
  static const switchBusiness = IconData(0xe211, fontFamily: _font);
  static const purchases = IconData(0xe194, fontFamily: _font);
  static const crown = IconData(0xe1d6, fontFamily: _font);
  static const calculator = IconData(0xe1bc, fontFamily: _font);
  static const receipt = IconData(0xe3d3, fontFamily: _font);
  static const team = IconData(0xe1a4, fontFamily: _font);
  static const grid = IconData(0xe0ff, fontFamily: _font);
  static const keyboard = IconData(0xe284, fontFamily: _font);
  static const person = IconData(0xe19f, fontFamily: _font);
  static const scanCode = IconData(0xe535, fontFamily: _font);
  static const adjust = IconData(0xe29a, fontFamily: _font);
  static const template = IconData(0xe207, fontFamily: _font);
  static const building = IconData(0xe290, fontFamily: _font);

  static bool _listed = false;

  /// Puts Lucide on the app's licences page.
  static void listLicence() {
    if (_listed) return;
    _listed = true;
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(
          const ['Lucide'],
          await rootBundle.loadString('assets/fonts/Lucide-LICENSE.txt',
              cache: false));
    });
  }
}
