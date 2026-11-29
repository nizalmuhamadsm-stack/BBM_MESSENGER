import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: "AIzaSyBk4cV0KRRarZD5J2hZiG-pC_XG-qIb2JU",
    appId: '1:775073810884:web:004c367d57d20e88b98561',
    messagingSenderId: '775073810884',
    projectId: 'bbm-messenger-app',
    authDomain: 'bbm-messenger-app.firebaseapp.com',
    storageBucket: 'bbm-messenger-app.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyB85wIp2NsXhOQm3rbH1nC0HMs9Mn-7g0',
    appId: '1:775073810884:android:573b6d43250ff4acb90501',
    messagingSenderId: '775073810884',
    projectId: 'bbm-messenger-app',
    storageBucket: 'bbm-messenger-app.firebasestorage.app',
  );
    static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDv8h-BKnkLrM65eKG7403VL6YjSKtShyg',
    appId: '1:775073816884:ios:fb01b779781a907db00561',
    messagingSenderId: '775073816884',
    projectId: 'bbm-messenger-app',
    storageBucket: 'bbm-messenger-app.firebasestorage.app',
    iosBundleId: 'com.nizaru.bbmMessenger',
  );
}
