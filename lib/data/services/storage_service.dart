import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../app/utils/isolate_helper.dart';

abstract class StorageService {
  Future<String> uploadData(String destination, Uint8List bytes, String contentType);
  Future<void> deleteFile(String url);

  /// The object [url] names in one of this app's own buckets, or null when it
  /// names something else (another site, a data: URI).
  StoredObject? storedObject(String url);

  /// Where to load [object] from: this deployment's storage server, which
  /// answers the browser with the CORS headers a web build needs. A stored
  /// URL keeps the host that issued it, so after a move to another server
  /// (hosted to self-hosted) the old host is no longer the place to ask.
  String publicUrl(StoredObject object);

  /// [object]'s bytes, fetched by the storage client with the signed-in
  /// user's session. For objects that are not public.
  Future<Uint8List> downloadData(StoredObject object);

  /// Uploads [bytes] to [path] in the private [bucket] and returns the path,
  /// never a URL: a private object is read back with [downloadData], under
  /// the reader's own permissions. Never replaces an object already there.
  Future<String> uploadPrivate(
    String bucket,
    String path,
    Uint8List bytes,
    String contentType,
  );
}

/// An object in one of the app's storage buckets, recognised from a URL that
/// any Supabase server issued: `…/storage/v1/object/public/<bucket>/<path>`,
/// `…/object/sign/<bucket>/<path>?token=…`, `…/object/authenticated/…` or
/// `…/object/<bucket>/<path>`.
class StoredObject {
  final String bucket;

  /// The object's path inside [bucket], still percent-encoded as it was in
  /// the URL.
  final String path;

  /// Whether the URL was a public one. A signed URL's token only holds on
  /// the server that signed it, so anything else is downloaded instead.
  final bool isPublic;

  const StoredObject({
    required this.bucket,
    required this.path,
    required this.isPublic,
  });

  static const _marker = '/storage/v1/object/';

  static StoredObject? tryParse(String url, {required Set<String> buckets}) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final at = uri.path.indexOf(_marker);
    if (at == -1) return null;
    final segments = uri.path.substring(at + _marker.length).split('/');
    var isPublic = false;
    switch (segments.first) {
      case 'public':
        isPublic = true;
        segments.removeAt(0);
      case 'sign' || 'authenticated':
        segments.removeAt(0);
    }
    if (segments.length < 2 || !buckets.contains(segments.first)) return null;
    final path = segments.skip(1).join('/');
    if (path.isEmpty) return null;
    return StoredObject(bucket: segments.first, path: path, isPublic: isPublic);
  }

  @override
  bool operator ==(Object other) =>
      other is StoredObject &&
      other.bucket == bucket &&
      other.path == path &&
      other.isPublic == isPublic;

  @override
  int get hashCode => Object.hash(bucket, path, isPublic);

  @override
  String toString() => 'StoredObject($bucket/$path, public: $isPublic)';
}

class MockStorageService implements StorageService {
  /// Private objects, by bucket and path, held in memory.
  final Map<String, Uint8List> _private = {};

  @override
  Future<String> uploadPrivate(
    String bucket,
    String path,
    Uint8List bytes,
    String contentType,
  ) async {
    final key = '$bucket/$path';
    if (_private.containsKey(key)) {
      throw StateError('A file is already stored at $path.');
    }
    _private[key] = bytes;
    return path;
  }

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

  // The mock stores images inline as data: URIs, so it owns no URLs.
  @override
  StoredObject? storedObject(String url) => null;

  @override
  String publicUrl(StoredObject object) =>
      throw UnsupportedError('MockStorageService stores no objects');

  @override
  Future<Uint8List> downloadData(StoredObject object) async =>
      _private['${object.bucket}/${object.path}'] ??
      (throw UnsupportedError('MockStorageService stores no ${object.path}'));
}
