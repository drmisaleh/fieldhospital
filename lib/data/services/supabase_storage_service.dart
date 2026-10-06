import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'storage_service.dart';

/// Phase 3: Supabase Storage implementation of [StorageService].
///
/// Every call site passes a `destination` shaped like `'attachments/...'` or
/// `'profiles/...'` (verified against lib/ui/features/auth/views/user_profile_view.dart
/// and lib/ui/widgets/attachment_section.dart) — the same two path prefixes
/// storage.rules gated. Firebase kept both under one bucket; Phase 1 created
/// two separate Supabase buckets (`attachments`, `profiles`) with matching
/// size/mimetype limits enforced at the bucket-config level (see
/// supabase/migrations/20260822193600_storage.sql), so the leading path
/// segment here selects the bucket instead of being part of the object path.
///
/// Both buckets are public (see
/// supabase/migrations/20260822193900_storage_public_buckets.sql) rather than
/// private-with-signed-URLs. This is a deliberate tradeoff, not an oversight:
/// every call site stores the returned String permanently (profiles.photo_url,
/// actions.details attachment arrays) and never refreshes it, so a
/// private-bucket signed URL would silently expire and break images with no
/// mechanism anywhere in the app to notice or regenerate it — a worse
/// failure mode for a hospital record than a stable, unguessable-path public
/// URL (matching Firebase Storage's own de-facto-permanent download URLs,
/// which are themselves bearer tokens with no real per-request auth check).
/// Revisit if the app grows a "regenerate URL on view" pattern at the UI
/// layer — at that point path-based storage + signed-URL-on-read is strictly
/// better and this class would change accordingly.
class SupabaseStorageService implements StorageService {
  SupabaseClient get _db => Supabase.instance.client;

  static (String bucket, String path) _splitDestination(String destination) {
    final idx = destination.indexOf('/');
    if (idx == -1) {
      throw ArgumentError(
        'destination must be "<bucket>/<path>" (e.g. "attachments/foo.jpg"), got: $destination',
      );
    }
    final bucket = destination.substring(0, idx);
    final path = destination.substring(idx + 1);
    if (bucket != 'attachments' && bucket != 'profiles') {
      throw ArgumentError(
        'Unknown storage bucket "$bucket" — only "attachments" and "profiles" exist (destination: $destination)',
      );
    }
    return (bucket, path);
  }

  @override
  Future<String> uploadData(
    String destination,
    Uint8List bytes,
    String contentType,
  ) async {
    final (bucket, path) = _splitDestination(destination);
    // upsert:true because Firebase's putData() always succeeds whether or
    // not something already exists at that path — Supabase's default
    // (upsert:false) throws a 409 on collision instead. Every call site
    // already includes a millisecond timestamp in the path, so real
    // collisions are effectively impossible either way; this just preserves
    // the original "always overwrite" semantics rather than introducing a
    // new failure mode.
    await _db.storage.from(bucket).uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: true),
    );
    return _db.storage.from(bucket).getPublicUrl(path);
  }

  @override
  Future<void> deleteFile(String url) async {
    const marker = '/object/public/';
    final idx = url.indexOf(marker);
    if (idx == -1) {
      throw ArgumentError('Not a recognized Supabase Storage public URL: $url');
    }
    final rest = url.substring(idx + marker.length);
    final (bucket, path) = _splitDestination(rest);
    await _db.storage.from(bucket).remove([path]);
  }

  static const _buckets = {'attachments', 'profiles'};

  @override
  StoredObject? storedObject(String url) =>
      StoredObject.tryParse(url, buckets: _buckets);

  @override
  String publicUrl(StoredObject object) =>
      '${_db.storage.url}/object/public/${object.bucket}/${object.path}';

  @override
  Future<Uint8List> downloadData(StoredObject object) =>
      _db.storage.from(object.bucket).download(object.path);

  /// The private buckets: read back by path with the reader's session,
  /// never through a public URL (20261116100000).
  static const _privateBuckets = {'consents'};

  @override
  Future<String> uploadPrivate(
    String bucket,
    String path,
    Uint8List bytes,
    String contentType,
  ) async {
    if (!_privateBuckets.contains(bucket)) {
      throw ArgumentError('"$bucket" is not a private bucket.');
    }
    // upsert:false, unlike uploadData: the bucket has no update policy, and
    // a consent's evidence is never replaced.
    await _db.storage.from(bucket).uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: false),
    );
    return path;
  }
}
