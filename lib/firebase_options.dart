// File generated manually based on Firebase project configurations.
// ignore_for_file: lines_longer_than_80_chars, avoid_classes_with_only_static_members
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Example:
/// ```dart
/// import 'firebase_options.dart';
/// // ...
/// await Firebase.initializeApp(
///   options: DefaultFirebaseOptions.currentPlatform,
/// );
/// ```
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
        return ios;
      default:
        return macos;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyD2_iPh33a3X9z5lCAhVCQaCigJSIRQn6A',
    appId: '1:37241997724:web:111c229fa6d3ca0d366059',
    messagingSenderId: '37241997724',
    projectId: 'icrcfh',
    authDomain: 'icrcfh.firebaseapp.com',
    databaseURL: 'https://icrcfh-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'icrcfh.appspot.com',
    measurementId: 'G-DCGCSR428T',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBDbOZMHeo8EV8RuzgJ9WjRz6PT2wQsTys',
    appId: '1:37241997724:android:939dd32fe8d26890366059',
    messagingSenderId: '37241997724',
    projectId: 'icrcfh',
    databaseURL: 'https://icrcfh-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'icrcfh.appspot.com',
  );
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDk2yeCGSqaW8SIMHp_lullypM2TV8OOKg',
    appId: '1:37241997724:ios:5017f90e778fc23c366059',
    messagingSenderId: '37241997724',
    projectId: 'icrcfh',
    databaseURL: 'https://icrcfh-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'icrcfh.appspot.com',
    iosBundleId: 'com.mohammedissa.icrcotlist',
  );
  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyDk2yeCGSqaW8SIMHp_lullypM2TV8OOKg',
    appId: '1:37241997724:ios:99754eeb01b3522f366059',
    messagingSenderId: '37241997724',
    projectId: 'icrcfh',
    databaseURL: 'https://icrcfh-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'icrcfh.appspot.com',
    iosBundleId: 'com.medkeep.icrcFieldhospital',
  );
}
