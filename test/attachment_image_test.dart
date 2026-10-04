import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/storage_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/widgets/attachment_section.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Attachment images on web come from our own storage server or not at all:
/// no URL is handed to a third-party proxy. An image on another site that the
/// browser will not show gets a card saying so, with the link.
void main() {
  group('StoredObject.tryParse', () {
    const buckets = {'attachments', 'profiles'};
    StoredObject? parse(String url) =>
        StoredObject.tryParse(url, buckets: buckets);

    test('a public URL from any Supabase host', () {
      expect(
        parse(
          'https://abc.supabase.co/storage/v1/object/public/attachments/img_1_x.jpg',
        ),
        const StoredObject(
          bucket: 'attachments',
          path: 'img_1_x.jpg',
          isPublic: true,
        ),
      );
      expect(
        parse('http://10.0.0.5:8000/storage/v1/object/public/profiles/a/b.png'),
        const StoredObject(bucket: 'profiles', path: 'a/b.png', isPublic: true),
      );
    });

    test('signed and authenticated URLs are not public', () {
      expect(
        parse(
          'https://abc.supabase.co/storage/v1/object/sign/attachments/pdf_1.pdf?token=t',
        ),
        const StoredObject(
          bucket: 'attachments',
          path: 'pdf_1.pdf',
          isPublic: false,
        ),
      );
      expect(
        parse(
          'https://abc.supabase.co/storage/v1/object/authenticated/profiles/p.jpg',
        ),
        const StoredObject(bucket: 'profiles', path: 'p.jpg', isPublic: false),
      );
    });

    test('keeps the path percent-encoded', () {
      expect(
        parse(
          'https://abc.supabase.co/storage/v1/object/public/attachments/img_1_my%20photo.jpg',
        )?.path,
        'img_1_my%20photo.jpg',
      );
    });

    test('anything else is not ours', () {
      for (final url in [
        'https://example.org/storage/v1/object/public/other-bucket/x.jpg',
        'https://abc.supabase.co/storage/v1/object/public/attachments/',
        'https://example.org/photo.jpg',
        'https://corsproxy.io/?https%3A%2F%2Fexample.org%2Fx.jpg',
        'data:image/png;base64,AAAA',
        'not a url',
      ]) {
        expect(parse(url), isNull, reason: url);
      }
    });
  });

  group('AppAttachmentImage', () {
    tearDown(() => AppAttachmentImage.debugIsWebOverride = null);

    Widget host(Widget child, {double scale = 1}) => MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: routes!,
      ),
      home: Scaffold(body: Center(child: child)),
    );

    // The test binding answers every HTTP request with a 400, so a network
    // image fails as one blocked by CORS would.
    Future<void> settleFailedLoad(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }

    const external = 'https://example.org/wound.jpg';

    testWidgets('on web, an image another site will not serve offers its link', (
      tester,
    ) async {
      AppAttachmentImage.debugIsWebOverride = true;
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(
          const AppAttachmentImage(url: external, explainFailure: true),
          scale: 2,
        ),
      );
      await settleFailedLoad(tester);

      expect(find.text("Can't preview this image here"), findsOneWidget);
      expect(find.textContaining('example.org'), findsOneWidget);
      expect(find.text('Open link'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a thumbnail on web keeps the quiet placeholder', (
      tester,
    ) async {
      AppAttachmentImage.debugIsWebOverride = true;
      await tester.pumpWidget(
        host(
          const SizedBox(
            width: 96,
            height: 96,
            child: AppAttachmentImage(url: external),
          ),
        ),
      );
      await settleFailedLoad(tester);

      expect(find.text('Open link'), findsNothing);
      expect(find.byIcon(LucideIcons.image), findsOneWidget);
    });

    testWidgets('off the web a failed load is the placeholder, as before', (
      tester,
    ) async {
      AppAttachmentImage.debugIsWebOverride = false;
      await tester.pumpWidget(
        host(const AppAttachmentImage(url: external, explainFailure: true)),
      );
      await settleFailedLoad(tester);

      expect(find.text('Open link'), findsNothing);
      expect(find.byIcon(LucideIcons.image), findsOneWidget);
    });

    testWidgets('never asks a proxy for the image', (tester) async {
      AppAttachmentImage.debugIsWebOverride = true;
      await tester.pumpWidget(host(const AppAttachmentImage(url: external)));
      await settleFailedLoad(tester);
      await tester.pump();

      final urls = tester
          .widgetList<Image>(find.byType(Image))
          .map((i) => i.image)
          .whereType<NetworkImage>()
          .map((i) => i.url);
      expect(urls, everyElement(external));
    });
  });
}
