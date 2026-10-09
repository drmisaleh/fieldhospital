import '../../app/utils/app_datetime_utils.dart';

/// A printed batch of pre-made MCI tags and what is left of it
/// (mci_tag_batch_summary, 20261228300000). Each tag carries an MRN
/// reserved when it was printed; scanning it at intake makes it the
/// casualty's.
class MciTagBatch {
  final String id;
  final String label;
  final int tagCount;
  final String? createdByName;
  final DateTime createdAt;
  final int available;
  final int assigned;
  final int cancelled;

  const MciTagBatch({
    required this.id,
    required this.label,
    required this.tagCount,
    this.createdByName,
    required this.createdAt,
    this.available = 0,
    this.assigned = 0,
    this.cancelled = 0,
  });

  factory MciTagBatch.fromMap(Map<String, dynamic> m) => MciTagBatch(
        id: m['id'] as String,
        label: m['label'] as String,
        tagCount: (m['tag_count'] as num).toInt(),
        createdByName: m['created_by_name'] as String?,
        createdAt: AppDateTimeUtils.parseToLocalRequired(m['created_at']),
        available: (m['available'] as num?)?.toInt() ?? 0,
        assigned: (m['assigned'] as num?)?.toInt() ?? 0,
        cancelled: (m['cancelled'] as num?)?.toInt() ?? 0,
      );
}
