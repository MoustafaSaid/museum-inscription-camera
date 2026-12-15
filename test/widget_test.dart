import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/app.dart';

/// The camera plugin talks over this channel; in a widget test no plugin is
/// registered, so unmocked calls never resolve. Mocking it keeps the test
/// deterministic and exercises the screen's real error paths.
const MethodChannel _cameraChannel = MethodChannel('plugins.flutter.io/camera');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void mockCamera(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_cameraChannel, handler);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_cameraChannel, null);
  });

  testWidgets('shows the loading state on the first frame', (tester) async {
    mockCamera((call) async => <Object?>[]);

    await tester.pumpWidget(const MuseumCameraApp());

    expect(find.text('Starting camera…'), findsOneWidget);
  });

  testWidgets('reports an unavailable camera when none is found', (tester) async {
    mockCamera((call) async => <Object?>[]);

    await tester.pumpWidget(const MuseumCameraApp());
    await tester.pumpAndSettle();

    expect(find.text('Camera unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('error state fits a 360x640 screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    mockCamera((call) async => <Object?>[]);

    await tester.pumpWidget(const MuseumCameraApp());
    await tester.pumpAndSettle();

    expect(find.text('Camera unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explains a denied permission', (tester) async {
    mockCamera((call) async {
      throw PlatformException(code: 'CameraAccessDenied');
    });

    await tester.pumpWidget(const MuseumCameraApp());
    await tester.pumpAndSettle();

    expect(find.text('Camera unavailable'), findsOneWidget);
    expect(
      find.textContaining('Camera access is needed'),
      findsOneWidget,
    );
  });
}
