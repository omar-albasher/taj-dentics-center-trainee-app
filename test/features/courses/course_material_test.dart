import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:trainee_app/features/courses/domain/course_material_model.dart';

void main() {
  group('CourseMaterial domain model tests (trainee_app)', () {
    test('parses file material correctly from map', () {
      final map = {
        'id': 'mat-101',
        'course_id': 'crs-1',
        'title': 'Endodontics Manual',
        'description': 'Full clinical procedure manual',
        'material_type': 'file',
        'file_path': 'crs-1/manual.pdf',
        'file_size_bytes': 2097152, // 2 MB
        'mime_type': 'application/pdf',
        'external_url': null,
        'is_published': true,
        'created_at': '2026-10-24T12:00:00Z',
        'created_by': 'admin-uuid',
      };

      final mat = CourseMaterial.fromMap(map);

      expect(mat.id, 'mat-101');
      expect(mat.courseId, 'crs-1');
      expect(mat.title, 'Endodontics Manual');
      expect(mat.isFile, true);
      expect(mat.isLink, false);
      expect(mat.fileSizeDisplay, '2.0 MB');
      expect(mat.icon, Icons.picture_as_pdf_outlined);
      expect(mat.isPublished, true);
    });

    test('parses link material correctly from map and detects video icon', () {
      final map = {
        'id': 'mat-102',
        'course_id': 'crs-1',
        'title': 'YouTube Lecture Recording',
        'description': 'Live session recap',
        'material_type': 'link',
        'file_path': null,
        'file_size_bytes': null,
        'mime_type': null,
        'external_url': 'https://www.youtube.com/watch?v=abcd1234',
        'is_published': true,
        'created_at': '2026-10-24T12:00:00Z',
      };

      final mat = CourseMaterial.fromMap(map);

      expect(mat.id, 'mat-102');
      expect(mat.isFile, false);
      expect(mat.isLink, true);
      expect(mat.fileSizeDisplay, '');
      expect(mat.icon, Icons.play_circle_outline);
      expect(mat.iconColor, const Color(0xFFE53935));
    });

    test('detects cloud drive link icon', () {
      final mat = CourseMaterial(
        id: 'mat-103',
        courseId: 'crs-1',
        title: 'Google Drive Assets',
        materialType: CourseMaterialType.link,
        externalUrl: 'https://drive.google.com/drive/folders/123',
        isPublished: true,
        createdAt: DateTime.now(),
      );

      expect(mat.icon, Icons.cloud_outlined);
    });

    test('classifies image files for inline preview including query strings and mime types', () {
      final jpgMat = CourseMaterial(
        id: 'mat-201',
        courseId: 'crs-1',
        title: 'Diagram',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/diagram.JPG?v=2',
        isPublished: true,
        createdAt: DateTime.now(),
      );
      final gifMimeMat = CourseMaterial(
        id: 'mat-202',
        courseId: 'crs-1',
        title: 'Animation',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/asset-without-ext',
        mimeType: 'IMAGE/GIF',
        isPublished: true,
        createdAt: DateTime.now(),
      );
      final webpMat = CourseMaterial(
        id: 'mat-203',
        courseId: 'crs-1',
        title: 'Photo',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/photo.webp',
        isPublished: true,
        createdAt: DateTime.now(),
      );

      expect(jpgMat.previewKind, MaterialPreviewKind.image);
      expect(jpgMat.supportsInlinePreview, isTrue);
      expect(jpgMat.icon, Icons.image_outlined);

      expect(gifMimeMat.previewKind, MaterialPreviewKind.image);
      expect(gifMimeMat.supportsInlinePreview, isTrue);

      expect(webpMat.previewKind, MaterialPreviewKind.image);
      expect(webpMat.supportsInlinePreview, isTrue);
    });

    test('classifies PDF files for inline preview including query strings and mime types', () {
      final pdfMat = CourseMaterial(
        id: 'mat-204',
        courseId: 'crs-1',
        title: 'Syllabus',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/syllabus.PDF?download=1',
        isPublished: true,
        createdAt: DateTime.now(),
      );
      final pdfMimeMat = CourseMaterial(
        id: 'mat-205',
        courseId: 'crs-1',
        title: 'Handout',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/raw-handout',
        mimeType: 'application/pdf',
        isPublished: true,
        createdAt: DateTime.now(),
      );

      expect(pdfMat.previewKind, MaterialPreviewKind.pdf);
      expect(pdfMat.supportsInlinePreview, isTrue);
      expect(pdfMat.icon, Icons.picture_as_pdf_outlined);

      expect(pdfMimeMat.previewKind, MaterialPreviewKind.pdf);
      expect(pdfMimeMat.supportsInlinePreview, isTrue);
    });

    test('classifies other file types and all links as external fallback', () {
      final pptxMat = CourseMaterial(
        id: 'mat-206',
        courseId: 'crs-1',
        title: 'Slides',
        materialType: CourseMaterialType.file,
        filePath: 'crs-1/slides.pptx',
        isPublished: true,
        createdAt: DateTime.now(),
      );
      final linkMat = CourseMaterial(
        id: 'mat-207',
        courseId: 'crs-1',
        title: 'External PDF Link',
        materialType: CourseMaterialType.link,
        externalUrl: 'https://example.com/guide.pdf',
        isPublished: true,
        createdAt: DateTime.now(),
      );

      expect(pptxMat.previewKind, MaterialPreviewKind.external);
      expect(pptxMat.supportsInlinePreview, isFalse);

      expect(linkMat.previewKind, MaterialPreviewKind.external);
      expect(linkMat.supportsInlinePreview, isFalse);
    });
  });
}
