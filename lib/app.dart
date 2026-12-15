import 'package:material_ui/material_ui.dart';

import 'features/artifact_camera/presentation/artifact_camera_screen.dart';

/// Root of the museum inscription camera app.
class MuseumCameraApp extends StatelessWidget {
  const MuseumCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Museum Inscription Camera',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8C6A45),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: Colors.black,
      ),
      home: const ArtifactCameraScreen(),
    );
  }
}
