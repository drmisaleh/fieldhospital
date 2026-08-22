import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_storage/firebase_storage.dart' as fbs;
import '../../app/utils/isolate_helper.dart';

abstract class StorageService {
  Future<String> uploadData(String destination, Uint8List bytes, String contentType);
  Future<void> deleteFile(String url);
}

class FirebaseStorageService implements StorageService {
  final fbs.FirebaseStorage _storage = fbs.FirebaseStorage.instance;

  @override
  Future<String> uploadData(String destination, Uint8List bytes, String contentType) async {
    final ref = _storage.ref().child(destination);
    final metadata = fbs.SettableMetadata(contentType: contentType);
    final uploadTask = ref.putData(bytes, metadata);
    final snapshot = await uploadTask;
    return await snapshot.ref.getDownloadURL();
  }

  @override
  Future<void> deleteFile(String url) async {
    final ref = _storage.refFromURL(url);
    await ref.delete();
  }
}

class MockStorageService implements StorageService {
  @override
  Future<String> uploadData(String destination, Uint8List bytes, String contentType) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    if (contentType.contains('pdf')) {
      return 'https://www.w3.org/W3C/DesignIssues/diagrams/overview.pdf?sig=$timestamp';
    }
    // Offload base64 encoding to background isolate or main thread if web
    final base64Str = await runOffThread(() => base64Encode(bytes));
    return 'data:$contentType;base64,$base64Str';
  }

  @override
  Future<void> deleteFile(String url) async {
    await Future.delayed(const Duration(milliseconds: 100));
  }
}
