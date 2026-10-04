import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../app/utils/isolate_helper.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/services/service_provider.dart';
import '../../data/services/storage_service.dart';
import 'package:url_launcher/url_launcher.dart';
import '../design_system/design_system.dart';

class AttachmentSection extends StatefulWidget {
  final List<String> attachments;
  final ValueChanged<List<String>>? onAttachmentsChanged;
  final bool isEditable;
  final String title;

  const AttachmentSection({
    super.key,
    required this.attachments,
    this.onAttachmentsChanged,
    this.isEditable = true,
    this.title = 'Attachments & Documents',
  });

  static bool isPdfUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('.pdf') || lower.contains('application/pdf');
  }

  static String getFileNameFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final segments = uri.pathSegments;
      if (segments.isNotEmpty) {
        final last = segments.last;
        if (last.contains('_')) {
          return last.split('_').last;
        }
        return last;
      }
    } catch (_) {}
    return 'Document.pdf';
  }

  static void showPreview(BuildContext context, String url) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (isPdfUrl(url)) {
      final fileName = getFileNameFromUrl(url);
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  LucideIcons.fileText,
                  color: Colors.redAccent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Text(
                      'PDF Clinical Attachment',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: Container(
            width: 480,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.fileText,
                  size: 64,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 12),
                const Text(
                  'PDF Document Report',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Click the URL below to copy or open this attachment file.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.black26 : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.3),
                    ),
                  ),
                  child: SelectableText(
                    url,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.blue,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child: InteractiveViewer(
                  maxScale: 4.0,
                  minScale: 0.5,
                  child: AppAttachmentImage(
                    url: url,
                    fit: BoxFit.contain,
                    explainFailure: true,
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.7),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(LucideIcons.x, size: 20),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  @override
  State<AttachmentSection> createState() => _AttachmentSectionState();
}

class _AttachmentSectionState extends State<AttachmentSection> {
  late List<String> _attachmentUrls;
  bool _isUploading = false;
  String _uploadStatus = '';

  @override
  void initState() {
    super.initState();
    _attachmentUrls = List<String>.from(widget.attachments);
  }

  @override
  void didUpdateWidget(covariant AttachmentSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachments != widget.attachments) {
      _attachmentUrls = List<String>.from(widget.attachments);
    }
  }

  StorageService get _storageService {
    try {
      return Get.find<ServiceProvider>().storage;
    } catch (_) {
      return MockStorageService();
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (photo != null) {
        await _uploadXFiles([photo]);
      }
    } catch (e) {
      AppToast.snackbar(
        'Camera Error',
        'Could not capture image: ${e.toString()}',
        backgroundColor: Colors.red.withValues(alpha: 0.8),
        colorText: Colors.white,
      );
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final ImagePicker picker = ImagePicker();
      final List<XFile> images = await picker.pickMultiImage(imageQuality: 85);
      if (images.isNotEmpty) {
        await _uploadXFiles(images);
      }
    } catch (e) {
      AppToast.snackbar(
        'Gallery Error',
        'Could not select images: ${e.toString()}',
        backgroundColor: Colors.red.withValues(alpha: 0.8),
        colorText: Colors.white,
      );
    }
  }

  Future<void> _pickPdfDocument() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        allowMultiple: true,
        withData: true,
      );

      if (result != null && result.files.isNotEmpty) {
        setState(() {
          _isUploading = true;
          _uploadStatus = 'Uploading PDF...';
        });

        final newUrls = <String>[];
        for (final file in result.files) {
          final Uint8List? bytes = file.bytes;
          final timestamp = DateTime.now().millisecondsSinceEpoch;
          final fileName = file.name.replaceAll(
            RegExp(r'[^a-zA-Z0-9._-]'),
            '_',
          );
          final destination = 'attachments/pdf_${timestamp}_$fileName';

          if (bytes != null) {
            final url = await _storageService.uploadData(
              destination,
              bytes,
              'application/pdf',
            );
            newUrls.add(url);
          }
        }

        setState(() {
          _attachmentUrls.addAll(newUrls);
          _isUploading = false;
        });

        widget.onAttachmentsChanged?.call(_attachmentUrls);
      }
    } catch (e) {
      setState(() {
        _isUploading = false;
      });
      AppToast.snackbar(
        'File Selection Error',
        'Could not select PDF file: ${e.toString()}',
        backgroundColor: Colors.red.withValues(alpha: 0.8),
        colorText: Colors.white,
      );
    }
  }

  Future<void> _uploadXFiles(List<XFile> files) async {
    setState(() {
      _isUploading = true;
      _uploadStatus = 'Uploading ${files.length} photo(s)...';
    });

    try {
      final newUrls = <String>[];
      for (final file in files) {
        final Uint8List bytes = await file.readAsBytes();
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final destination = 'attachments/img_${timestamp}_${file.name}';
        final mimeType = file.mimeType ?? 'image/jpeg';

        final url = await _storageService.uploadData(
          destination,
          bytes,
          mimeType,
        );
        newUrls.add(url);
      }

      setState(() {
        _attachmentUrls.addAll(newUrls);
        _isUploading = false;
      });

      widget.onAttachmentsChanged?.call(_attachmentUrls);
    } catch (e) {
      setState(() {
        _isUploading = false;
      });
      AppToast.snackbar(
        'Upload Failed',
        'Could not upload photo: ${e.toString()}',
        backgroundColor: Colors.red.withValues(alpha: 0.8),
        colorText: Colors.white,
      );
    }
  }

  void _removeAttachment(int index) {
    setState(() {
      _attachmentUrls.removeAt(index);
    });
    widget.onAttachmentsChanged?.call(_attachmentUrls);
  }

  void _previewAttachment(BuildContext context, String url) {
    AttachmentSection.showPreview(context, url);
  }

  Widget _buildHeaderTitle() {
    const headerColor = Color(0xFF0D9488);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: headerColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(
            LucideIcons.paperclip,
            size: 18,
            color: headerColor,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            widget.title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: headerColor,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (_attachmentUrls.isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: headerColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${_attachmentUrls.length}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: headerColor,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required Color color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: color.withValues(alpha: isDark ? 0.35 : 0.22),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? color.withValues(alpha: 0.95) : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildActionButtons(BuildContext context) {
    return [
      _buildActionButton(
        context: context,
        icon: LucideIcons.camera,
        label: 'Camera',
        onPressed: _pickFromCamera,
        color: const Color(0xFF0D9488),
      ),
      _buildActionButton(
        context: context,
        icon: LucideIcons.image,
        label: 'Gallery',
        onPressed: _pickFromGallery,
        color: const Color(0xFF3B82F6),
      ),
      _buildActionButton(
        context: context,
        icon: LucideIcons.fileText,
        label: 'PDF File',
        onPressed: _pickPdfDocument,
        color: const Color(0xFF8B5CF6),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (!widget.isEditable && _attachmentUrls.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 480;
            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderTitle(),
                  if (widget.isEditable) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _buildActionButtons(context),
                    ),
                  ],
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(child: _buildHeaderTitle()),
                if (widget.isEditable)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: _buildActionButtons(context),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),

        if (_isUploading) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF0D9488).withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0D9488)),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _uploadStatus,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF0D9488),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (_attachmentUrls.isNotEmpty)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: List.generate(_attachmentUrls.length, (index) {
              final url = _attachmentUrls[index];
              final isPdfFile = AttachmentSection.isPdfUrl(url);
              final fileName = AttachmentSection.getFileNameFromUrl(url);

              return RepaintBoundary(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                  Tooltip(
                    message: 'Click to preview attachment',
                    child: InkWell(
                      onTap: () => _previewAttachment(context, url),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: isPdfFile
                              ? Container(
                                  padding: const EdgeInsets.all(8),
                                  color: Colors.red.withValues(alpha: 0.08),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        LucideIcons.fileText,
                                        color: Colors.redAccent,
                                        size: 28,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        fileName,
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.redAccent,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 2),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.red.shade700,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: const Text(
                                          'PDF',
                                          style: TextStyle(
                                            fontSize: 8,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    AppAttachmentImage(
                                      url: url,
                                      fit: BoxFit.cover,
                                    ),
                                    Container(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            Colors.transparent,
                                            Colors.black.withValues(alpha: 0.3),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const Positioned(
                                      bottom: 6,
                                      right: 6,
                                      child: CircleAvatar(
                                        radius: 11,
                                        backgroundColor: Colors.black54,
                                        child: Icon(
                                          LucideIcons.zoomIn,
                                          size: 12,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),

                  if (widget.isEditable)
                    Positioned(
                      top: -6,
                      right: -6,
                      child: GestureDetector(
                        onTap: () => _removeAttachment(index),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: Colors.black26, blurRadius: 2),
                            ],
                          ),
                          child: const Icon(
                            LucideIcons.x,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
            }),
          ),
      ],
    );
  }
}

class AppAttachmentImage extends StatefulWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// When a web build cannot show the image, say why in a card and, for an
  /// image on another site, offer to open it in a new tab. For the full-size
  /// preview; thumbnails and avatars keep the quiet placeholder.
  final bool explainFailure;

  const AppAttachmentImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.explainFailure = false,
  });

  /// Stands in for [kIsWeb] in tests, which never run as web.
  @visibleForTesting
  static bool? debugIsWebOverride;

  @override
  State<AppAttachmentImage> createState() => _AppAttachmentImageState();
}

class _AppAttachmentImageState extends State<AppAttachmentImage> {
  bool _failedAll = false;
  Uint8List? _decodedBytes;
  bool _isDecoding = false;

  /// On web, an image in our own storage. The browser loads it from this
  /// deployment's storage server, which sends the CORS headers that a
  /// CanvasKit/Wasm build needs to read the pixels.
  StoredObject? _storedObject;

  static bool get _isWeb => AppAttachmentImage.debugIsWebOverride ?? kIsWeb;

  StorageService get _storage {
    try {
      return Get.find<ServiceProvider>().storage;
    } catch (_) {
      return MockStorageService();
    }
  }

  @override
  void initState() {
    super.initState();
    _processUrl();
  }

  @override
  void didUpdateWidget(AppAttachmentImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _failedAll = false;
      _decodedBytes = null;
      _storedObject = null;
      _processUrl();
    }
  }

  Future<void> _processUrl() async {
    final cleanUrl = widget.url.trim();
    if (cleanUrl.isEmpty) return;

    if (cleanUrl.startsWith('data:') || cleanUrl.contains(';base64,') || (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://') && !cleanUrl.startsWith('/') && !cleanUrl.startsWith('file://'))) {
      if (mounted) setState(() => _isDecoding = true);
      try {
        final base64Part = cleanUrl.contains(',') ? cleanUrl.split(',').last : cleanUrl;
        final bytes = await runOffThread(() {
          final cleanBase64 = base64Part.replaceAll(RegExp(r'\s+'), '');
          return base64Decode(cleanBase64);
        });
        if (mounted) {
          setState(() {
            _decodedBytes = bytes;
            _isDecoding = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _failedAll = true;
            _isDecoding = false;
          });
        }
      }
      return;
    }

    if (!_isWeb) return;
    final storage = _storage;
    final object = storage.storedObject(cleanUrl);
    if (object == null) return;
    _storedObject = object;
    if (object.isPublic) return;

    // Not public: fetch the bytes with the user's session, through the
    // storage client, rather than handing the browser a URL it cannot use.
    if (mounted) setState(() => _isDecoding = true);
    try {
      final bytes = await storage.downloadData(object);
      if (!mounted || widget.url.trim() != cleanUrl) return;
      setState(() {
        _decodedBytes = bytes;
        _isDecoding = false;
      });
    } catch (_) {
      if (!mounted || widget.url.trim() != cleanUrl) return;
      setState(() {
        _failedAll = true;
        _isDecoding = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanUrl = widget.url.trim();

    if (_failedAll || cleanUrl.isEmpty) {
      return _buildFailure(cleanUrl);
    }

    if (_isDecoding) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: context.colors.fill,
        child: const Center(
          child: SizedBox(
            width: AppDimensions.iconXs,
            height: AppDimensions.iconXs,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
        ),
      );
    }

    if (_decodedBytes != null) {
      return Image.memory(
        _decodedBytes!,
        fit: widget.fit,
        width: widget.width,
        height: widget.height,
        errorBuilder: (context, error, stackTrace) => _buildFailure(cleanUrl),
      );
    }

    // Case 2: Local File Paths (file:// or absolute filesystem path /...)
    if (!kIsWeb && (cleanUrl.startsWith('file://') || (cleanUrl.startsWith('/') && !cleanUrl.startsWith('//')))) {
      return _buildPlaceholder();
    }

    // Case 3: Network URLs (http:// or https://). On web an image from
    // another site only shows if that site allows it (CORS); when it does
    // not, the preview says so and offers the link instead. The URL is never
    // handed to a third party to fetch on our behalf.
    if (cleanUrl.startsWith('http://') || cleanUrl.startsWith('https://')) {
      final object = _storedObject;
      final targetUrl =
          object != null ? _storage.publicUrl(object) : cleanUrl;

      return RepaintBoundary(
        child: Image.network(
          targetUrl,
          fit: widget.fit,
          width: widget.width,
          height: widget.height,
          errorBuilder: (context, error, stackTrace) =>
              _isWeb ? _buildFailure(cleanUrl) : _buildPlaceholder(),
        ),
      );
    }

    return _buildPlaceholder();
  }

  /// What a web build shows when it cannot display the image: the
  /// placeholder, or with [AppAttachmentImage.explainFailure] a card saying
  /// why, with the link for an image on another site.
  Widget _buildFailure(String url) {
    if (!_isWeb || !widget.explainFailure) return _buildPlaceholder();
    final external =
        _storedObject == null &&
        (url.startsWith('http://') || url.startsWith('https://'));
    final host = external ? Uri.tryParse(url)?.host ?? '' : '';
    return AppEmptyState.card(
      icon: LucideIcons.imageOff,
      title: external
          ? "Can't preview this image here"
          : "Couldn't load this image",
      message: external
          ? '${host.isEmpty ? 'The site it is on' : host} does not allow '
                'the app to show it. Open the link to view it in a new tab.'
          : 'It may have been removed, or the hospital server could not '
                'be reached. Check the connection and try again.',
      action: external
          ? FilledButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(url),
                webOnlyWindowName: '_blank',
              ),
              icon: const Icon(LucideIcons.externalLink),
              label: const Text('Open link'),
            )
          : null,
    );
  }

  Widget _buildPlaceholder() {
    final colors = context.colors;
    return Container(
      width: widget.width,
      height: widget.height,
      color: colors.fill,
      child: Center(
        child: Icon(
          LucideIcons.image,
          size: AppDimensions.iconXl,
          color: colors.iconFaint,
        ),
      ),
    );
  }
}
