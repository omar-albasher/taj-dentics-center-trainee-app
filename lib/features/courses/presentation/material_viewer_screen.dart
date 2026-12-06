import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/responsive.dart';
import '../data/course_materials_repository.dart';
import '../domain/course_material_model.dart';

/// Displays course material images and PDFs inline with pinch/zoom support
/// and an external browser fallback action.
class MaterialViewerScreen extends ConsumerStatefulWidget {
  final CourseMaterial material;
  final Future<String> Function(String filePath)? getSignedUrl;
  final Future<Uint8List> Function(Uri url)? fetchBytes;
  final Future<bool> Function(Uri url)? launchExternal;
  final Widget Function(BuildContext context, Uint8List bytes)? pdfViewerBuilder;
  final Widget Function(BuildContext context, String signedUrl)? imageBuilder;

  const MaterialViewerScreen({
    super.key,
    required this.material,
    this.getSignedUrl,
    this.fetchBytes,
    this.launchExternal,
    this.pdfViewerBuilder,
    this.imageBuilder,
  });

  @override
  ConsumerState<MaterialViewerScreen> createState() =>
      _MaterialViewerScreenState();
}

class _MaterialViewerScreenState extends ConsumerState<MaterialViewerScreen> {
  bool _loading = true;
  bool _openingExternal = false;
  String? _errorMessage;
  Uri? _resolvedUri;
  Uint8List? _pdfBytes;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMaterial());
  }

  Future<String> _resolveSignedUrl(String filePath) {
    final override = widget.getSignedUrl;
    if (override != null) return override(filePath);
    return ref.read(courseMaterialsRepositoryProvider).getSignedUrl(filePath);
  }

  Future<Uint8List> _downloadBytes(Uri uri) async {
    final override = widget.fetchBytes;
    if (override != null) return override(uri);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 30));
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذر تنزيل الملف (رمز الاستجابة ${response.statusCode})',
          uri: uri,
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        throw const FormatException('الملف المستلم فارغ');
      }
      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _loadMaterial() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final filePath = widget.material.filePath?.trim();
      if (filePath == null || filePath.isEmpty) {
        throw Exception('مسار الملف غير متوفر');
      }

      final signedUrl = await _resolveSignedUrl(filePath);
      final uri = Uri.parse(signedUrl);
      if (!mounted) return;

      _resolvedUri = uri;

      if (widget.material.previewKind == MaterialPreviewKind.pdf) {
        final bytes = await _downloadBytes(uri);
        if (!mounted) return;
        setState(() {
          _pdfBytes = bytes;
          _loading = false;
        });
        return;
      }

      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'تعذر عرض الملف داخل التطبيق. يمكنك إعادة المحاولة أو الفتح في المتصفح الخارجي.';
      });
    }
  }

  Future<void> _openExternally() async {
    if (_openingExternal) return;
    setState(() => _openingExternal = true);

    try {
      var uri = _resolvedUri;
      if (uri == null) {
        final filePath = widget.material.filePath?.trim();
        if (filePath == null || filePath.isEmpty) {
          throw Exception('مسار الملف غير متوفر');
        }
        uri = Uri.parse(await _resolveSignedUrl(filePath));
        _resolvedUri = uri;
      }

      final launcher = widget.launchExternal ??
          (target) => launchUrl(target, mode: LaunchMode.externalApplication);
      final launched = await launcher(uri);

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر فتح المتصفح الخارجي على هذا الجهاز',
              style: TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر فتح الملف خارجياً',
              style: TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingExternal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: AppColors.gold),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          widget.material.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: Responsive.fontSize(context, 15),
            fontWeight: FontWeight.bold,
            color: AppColors.gold,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: _openingExternal ? null : _openExternally,
            icon: _openingExternal
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.gold,
                    ),
                  )
                : const Icon(
                    Icons.open_in_new,
                    color: AppColors.gold,
                    size: 18,
                  ),
            label: Text(
              'فتح خارجي',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: Responsive.fontSize(context, 12),
                color: AppColors.gold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.gold),
            SizedBox(height: 14),
            Text(
              'جارٍ تجهيز الملف...',
              style: TextStyle(
                fontFamily: 'Cairo',
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null || _resolvedUri == null) {
      return _ViewerFallbackError(
        message: _errorMessage ?? 'تعذر فتح الملف داخل التطبيق',
        onRetry: _loadMaterial,
        onOpenExternal: _openingExternal ? null : _openExternally,
      );
    }

    if (widget.material.previewKind == MaterialPreviewKind.pdf) {
      final bytes = _pdfBytes;
      if (bytes == null) {
        return _ViewerFallbackError(
          message: 'تعذر تحميل ملف الـ PDF',
          onRetry: _loadMaterial,
          onOpenExternal: _openingExternal ? null : _openExternally,
        );
      }
      final customPdfBuilder = widget.pdfViewerBuilder;
      if (customPdfBuilder != null) {
        return customPdfBuilder(context, bytes);
      }
      return _PdfBytesViewer(
        bytes: bytes,
        onRetry: _loadMaterial,
        onOpenExternal: _openExternally,
      );
    }

    final signedUrl = _resolvedUri!.toString();
    final customImageBuilder = widget.imageBuilder;
    if (customImageBuilder != null) {
      return customImageBuilder(context, signedUrl);
    }
    return _InlineImageViewer(
      imageUrl: signedUrl,
      onRetry: _loadMaterial,
      onOpenExternal: _openExternally,
    );
  }
}

class _InlineImageViewer extends StatelessWidget {
  final String imageUrl;
  final VoidCallback onRetry;
  final VoidCallback onOpenExternal;

  const _InlineImageViewer({
    required this.imageUrl,
    required this.onRetry,
    required this.onOpenExternal,
  });

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 5.0,
      child: SizedBox.expand(
        child: Image.network(
          imageUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            final total = loadingProgress.expectedTotalBytes;
            final value = total != null && total > 0
                ? loadingProgress.cumulativeBytesLoaded / total
                : null;
            return Center(
              child: CircularProgressIndicator(
                value: value,
                color: AppColors.gold,
              ),
            );
          },
          errorBuilder: (_, __, ___) => _ViewerFallbackError(
            message: 'تعذر تحميل الصورة. يمكنك إعادة المحاولة أو الفتح خارجياً.',
            onRetry: onRetry,
            onOpenExternal: onOpenExternal,
          ),
        ),
      ),
    );
  }
}

class _PdfBytesViewer extends StatefulWidget {
  final Uint8List bytes;
  final VoidCallback onRetry;
  final VoidCallback onOpenExternal;

  const _PdfBytesViewer({
    required this.bytes,
    required this.onRetry,
    required this.onOpenExternal,
  });

  @override
  State<_PdfBytesViewer> createState() => _PdfBytesViewerState();
}

class _PdfBytesViewerState extends State<_PdfBytesViewer> {
  late PdfControllerPinch _controller;
  int _currentPage = 1;
  int _totalPages = 0;

  @override
  void initState() {
    super.initState();
    _controller = PdfControllerPinch(
      document: PdfDocument.openData(widget.bytes),
    );
  }

  @override
  void didUpdateWidget(covariant _PdfBytesViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _currentPage = 1;
      _totalPages = 0;
      unawaited(
        _controller.loadDocument(PdfDocument.openData(widget.bytes)),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PdfViewPinch(
          controller: _controller,
          onDocumentLoaded: (document) {
            if (!mounted) return;
            setState(() => _totalPages = document.pagesCount);
          },
          onPageChanged: (page) {
            if (!mounted) return;
            setState(() => _currentPage = page);
          },
          builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
            options: const DefaultBuilderOptions(),
            documentLoaderBuilder: (_) => const Center(
              child: CircularProgressIndicator(color: AppColors.gold),
            ),
            pageLoaderBuilder: (_) => const Center(
              child: CircularProgressIndicator(color: AppColors.gold),
            ),
            errorBuilder: (_, __) => _ViewerFallbackError(
              message: 'تعذر عرض ملف الـ PDF. يمكنك فتحه بالمتصفح الخارجي.',
              onRetry: widget.onRetry,
              onOpenExternal: widget.onOpenExternal,
            ),
          ),
        ),
        if (_totalPages > 0)
          Positioned(
            bottom: 16,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  'صفحة $_currentPage من $_totalPages',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: AppColors.gold,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ViewerFallbackError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpenExternal;

  const _ViewerFallbackError({
    required this.message,
    required this.onRetry,
    required this.onOpenExternal,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 56,
              color: AppColors.error,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: Colors.white,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, color: AppColors.gold),
                  label: const Text(
                    'إعادة المحاولة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      color: AppColors.gold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.gold),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: onOpenExternal,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text(
                    'فتح خارجي',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
