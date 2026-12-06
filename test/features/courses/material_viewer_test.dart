import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:trainee_app/features/courses/data/course_materials_repository.dart';
import 'package:trainee_app/features/courses/domain/course_material_model.dart';
import 'package:trainee_app/features/courses/presentation/course_materials_screen.dart';
import 'package:trainee_app/features/courses/presentation/material_viewer_screen.dart';

class _FakeCourseMaterialsRepository implements CourseMaterialsRepository {
  final List<CourseMaterial> materials;

  _FakeCourseMaterialsRepository(this.materials);

  @override
  Future<List<CourseMaterial>> getMaterials({required String courseId}) async =>
      materials;

  @override
  Future<String> getSignedUrl(String filePath, {int expiresIn = 3600}) async =>
      'https://signed.example.com/$filePath';
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ar');
  });

  final now = DateTime(2026, 12, 6);

  final imageMaterial = CourseMaterial(
    id: 'mat-img',
    courseId: 'crs-1',
    title: 'خطة العلاج البصرية',
    materialType: CourseMaterialType.file,
    filePath: 'crs-1/plan.png',
    isPublished: true,
    createdAt: now,
  );

  final pdfMaterial = CourseMaterial(
    id: 'mat-pdf',
    courseId: 'crs-1',
    title: 'كتيب الدورة',
    materialType: CourseMaterialType.file,
    filePath: 'crs-1/handbook.pdf',
    isPublished: true,
    createdAt: now,
  );

  final pptxMaterial = CourseMaterial(
    id: 'mat-pptx',
    courseId: 'crs-1',
    title: 'شرائح المحاضرة',
    materialType: CourseMaterialType.file,
    filePath: 'crs-1/slides.pptx',
    isPublished: true,
    createdAt: now,
  );

  final linkMaterial = CourseMaterial(
    id: 'mat-link',
    courseId: 'crs-1',
    title: 'مرجع خارجي',
    materialType: CourseMaterialType.link,
    externalUrl: 'https://example.com/resource.pdf',
    isPublished: true,
    createdAt: now,
  );

  group('CourseMaterialsScreen routing', () {
    testWidgets(
      'opens images and PDFs inline while routing other files and links externally',
      (tester) async {
        final previewedIds = <String>[];
        final launchedUris = <String>[];
        final repo = _FakeCourseMaterialsRepository([
          imageMaterial,
          pdfMaterial,
          pptxMaterial,
          linkMaterial,
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              courseMaterialsRepositoryProvider.overrideWithValue(repo),
              courseMaterialsProvider('crs-1')
                  .overrideWith((ref) async => repo.materials),
            ],
            child: MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: CourseMaterialsScreen(
                  courseId: 'crs-1',
                  courseName: 'دورة زراعة الأسنان',
                  onPreviewMaterial: (m) => previewedIds.add(m.id),
                  launchExternal: (uri) async {
                    launchedUris.add(uri.toString());
                    return true;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(2));
        expect(find.byIcon(Icons.download_outlined), findsOneWidget);
        expect(find.byIcon(Icons.open_in_new), findsOneWidget);

        await tester.tap(find.text('خطة العلاج البصرية'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('كتيب الدورة'));
        await tester.pumpAndSettle();

        expect(previewedIds, ['mat-img', 'mat-pdf']);
        expect(launchedUris, isEmpty);

        await tester.tap(find.text('شرائح المحاضرة'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مرجع خارجي'));
        await tester.pumpAndSettle();

        expect(launchedUris, [
          'https://signed.example.com/crs-1/slides.pptx',
          'https://example.com/resource.pdf',
        ]);
      },
    );
  });

  group('MaterialViewerScreen', () {
    testWidgets('renders image from signed URL and supports external fallback',
        (tester) async {
      String? renderedUrl;
      String? launchedExternalUrl;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MaterialViewerScreen(
              material: imageMaterial,
              getSignedUrl: (path) async => 'https://signed.example.com/$path',
              imageBuilder: (_, url) {
                renderedUrl = url;
                return Text('IMAGE:$url');
              },
              launchExternal: (uri) async {
                launchedExternalUrl = uri.toString();
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(renderedUrl, 'https://signed.example.com/crs-1/plan.png');
      expect(find.text('IMAGE:https://signed.example.com/crs-1/plan.png'),
          findsOneWidget);

      await tester.tap(find.text('فتح خارجي'));
      await tester.pumpAndSettle();
      expect(
          launchedExternalUrl, 'https://signed.example.com/crs-1/plan.png');
    });

    testWidgets('renders PDF bytes and recovers via retry after failure',
        (tester) async {
      var attempts = 0;
      Uint8List? renderedBytes;
      String? launchedExternalUrl;
      final expectedBytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MaterialViewerScreen(
              material: pdfMaterial,
              getSignedUrl: (path) async =>
                  'https://signed.example.com/$path?attempt=${attempts + 1}',
              fetchBytes: (_) async {
                attempts += 1;
                if (attempts == 1) {
                  throw Exception('network glitch');
                }
                return expectedBytes;
              },
              pdfViewerBuilder: (_, bytes) {
                renderedBytes = bytes;
                return Text('PDF_BYTES:${bytes.length}');
              },
              launchExternal: (uri) async {
                launchedExternalUrl = uri.toString();
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('فتح خارجي'), findsNWidgets(2));

      // Fallback button in body opens signed URL externally.
      await tester.tap(find.text('فتح خارجي').last);
      await tester.pumpAndSettle();
      expect(launchedExternalUrl,
          'https://signed.example.com/crs-1/handbook.pdf?attempt=1');

      // Retry reloads and renders the PDF.
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(renderedBytes, expectedBytes);
      expect(find.text('PDF_BYTES:4'), findsOneWidget);
    });
  });
}
