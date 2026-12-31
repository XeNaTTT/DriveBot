import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../features/ar_racing/presentation/world_menu.dart';
import '../features/ar_racing/application/motion_steering_service.dart';
import '../features/ar_racing/presentation/ar_racing_screen.dart';
import '../shared/theme/app_theme.dart';

class DriveAssistantApp extends StatelessWidget {
  const DriveAssistantApp({super.key});

  @override
  Widget build(BuildContext context) {
    final useRealSensors =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Room Rally AR',
      theme: buildAppTheme(),
      home: ArRacingScreen(
        motionService: useRealSensors
            ? PhoneMotionSteeringService()
            : const MockMotionSteeringService(),
        menuBuilder: (vehicle) => WorldMenu(vehicle: vehicle),
      ),
    );
  }
}
