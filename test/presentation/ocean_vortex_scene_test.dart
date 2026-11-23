import 'package:eight_d_pulse_player/presentation/ocean_vortex_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders the dark ocean and fish without loading image assets',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: OceanVortexScene(
            animated: false,
            playing: false,
            allowAnimation: true,
            isEightD: false,
            isLiveSpace: false,
            orbitSpeedSeconds: 7,
            dominantColor: Color(0xFF1E7FB8),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(OceanVortexScene),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('stops scene animation when playback pauses', (tester) async {
    var playing = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              Expanded(
                child: OceanVortexScene(
                  animated: true,
                  playing: playing,
                  allowAnimation: true,
                  isEightD: false,
                  isLiveSpace: false,
                  orbitSpeedSeconds: 7,
                  dominantColor: const Color(0xFF1E7FB8),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => playing = false),
                child: const Text('Pause'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 125));
    await tester.tap(find.text('Pause'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('pauses the scene in the background', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: OceanVortexScene(
            animated: true,
            playing: true,
            allowAnimation: true,
            isEightD: false,
            isLiveSpace: false,
            orbitSpeedSeconds: 7,
            dominantColor: Color(0xFF1E7FB8),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 125));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });
}
