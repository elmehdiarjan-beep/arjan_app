// lib/firebase_options.dart
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCjxg59yk4E_xnZT0HAIwL0izc2Wt7AQnA',
    appId: '1:371333839027:web:2fb2c3fb0a75bbe96f98c6',
    messagingSenderId: '371333839027',
    projectId: 'arjanho',
    authDomain: 'arjanho.firebaseapp.com',
    storageBucket: 'arjanho.firebasestorage.app',
    measurementId: 'G-NYBP8GE6NZ',
  );

  // 🟢 تم تحديث appId الخاص بتطبيق com.arjan.teacher_app هنا

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCEzbLkXKe5fpFElqPERz1ZcwzFLPxeO9Y',
    appId: '1:371333839027:android:3fc8c39cb24040ef6f98c6',
    messagingSenderId: '371333839027',
    projectId: 'arjanho',
    storageBucket: 'arjanho.firebasestorage.app',
  );
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAsVk9sLsupNK05qfzNVTmf1bmf7pRynm8',
    appId: '1:371333839027:ios:64fcc210c149e7f76f98c6',
    messagingSenderId: '371333839027',
    projectId: 'arjanho',
    storageBucket: 'arjanho.firebasestorage.app',
    iosBundleId: 'com.arjan.teacher-app',
  );
  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyAsVk9sLsupNK05qfzNVTmf1bmf7pRynm8',
    appId: '1:371333839027:ios:61c95e8dfa6812326f98c6',
    messagingSenderId: '371333839027',
    projectId: 'arjanho',
    storageBucket: 'arjanho.firebasestorage.app',
    iosBundleId: 'com.example.arjanApp',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyCjxg59yk4E_xnZT0HAIwL0izc2Wt7AQnA',
    appId: '1:371333839027:web:30a11e4dc23683f86f98c6',
    messagingSenderId: '371333839027',
    projectId: 'arjanho',
    authDomain: 'arjanho.firebaseapp.com',
    storageBucket: 'arjanho.firebasestorage.app',
    measurementId: 'G-R6HQFDJK5Y',
  );
}
