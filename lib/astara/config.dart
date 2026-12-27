import 'package:flutter/foundation.dart';

/// Astara Studios' server for accounts and licenses (the Atlantis project).
final atlantisUrl = Uri.parse(
  const String.fromEnvironment(
    'ATLANTIS_SERVER',
    defaultValue: 'https://atlantis.zontreck.com',
  ),
);

/// The `x` of the key in /license/.well-known/jwks.json, which signs what the
/// app may do while offline. Without it, the app keeps the first one it sees.
const atlantisLicenseKey = String.fromEnvironment('ATLANTIS_LICENSE_KEY');

/// The desktop app in Atlantis. Sync belongs to this one on every device.
const desktopProduct = 'nbt-editor';
const mobileProduct = 'nbt-editor-mobile';

const monthlySubscription = 'com.zontreck.nbtedit.monthly';
const annualSubscription = 'com.zontreck.nbtedit.annual';
const subscriptions = {monthlySubscription, annualSubscription};

bool get isMobile =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

bool get isApple =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Whether an app store hands out this copy. Stores want everything that
/// unlocks the app to be bought through them: such a copy sells the
/// subscription, and neither takes license keys nor links to places where
/// people can give money.
bool get isStoreEdition =>
    isMobile || const bool.fromEnvironment('MAC_APP_STORE');

String get product => isMobile ? mobileProduct : desktopProduct;

/// What the server counts the demo by.
String get platformName => switch (defaultTargetPlatform) {
  TargetPlatform.iOS => 'ios',
  TargetPlatform.android => 'android',
  TargetPlatform.macOS => 'macos',
  TargetPlatform.windows => 'windows',
  _ => 'linux',
};

/// Where to support Astara Studios. Only for copies that no store hands out.
List<(String, Uri)> get supportLinks => isStoreEdition
    ? const []
    : [
        ('Patreon', Uri.parse('https://www.patreon.com/c/astarastudios')),
        ('Ko-fi', Uri.parse('https://ko-fi.com/zontreck')),
      ];

/// Whether an announcement may link there. Stores don't want links to places
/// where people can give money, whoever sends them.
bool mayLinkTo(Uri link) =>
    !isStoreEdition ||
    !const [
      'patreon.com',
      'ko-fi.com',
    ].any((host) => link.host == host || link.host.endsWith('.$host'));

/// Where the computer version of everything is, as people would type it.
String get atlantisAddress => atlantisUrl.host;

/// Where people change their password, turn on two-factor codes, or delete
/// their account, in a browser.
final accountPage = atlantisUrl.resolve('/account');

final appleTerms = Uri.parse(
  'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
);
