import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/presentation/screens/startup_error_page.dart';

void main() {
  testWidgets('muestra el error, la ruta del registro y los botones', (tester) async {
    var opened = 0;
    var closed = 0;
    await tester.pumpWidget(
      StartupErrorApp(
        error: StateError('duplicate column name: jira_parent_key'),
        logPath: r'C:\datos\my-jira-work-time.log',
        onOpenLogFolder: () => opened++,
        onClose: () => closed++,
      ),
    );

    expect(find.byKey(const Key('startupErrorTitle')), findsOneWidget);
    expect(find.textContaining('duplicate column name'), findsOneWidget);
    expect(find.textContaining('my-jira-work-time.log'), findsOneWidget);

    await tester.tap(find.byKey(const Key('startupErrorFolder')));
    await tester.tap(find.byKey(const Key('startupErrorClose')));
    expect([opened, closed], [1, 1]);
  });

  testWidgets('cabe en la ventana mínima (360×242) sin desbordar', (tester) async {
    tester.view.physicalSize = const Size(360, 242);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      StartupErrorApp(
        error: 'x' * 2000,
        stack: StackTrace.current,
        logPath: r'C:\Users\alguien\AppData\Roaming\com.jarm\gestion_time_proyect\my-jira-work-time.log',
        onOpenLogFolder: () {},
        onClose: () {},
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin ruta de registro no muestra esa línea', (tester) async {
    await tester.pumpWidget(StartupErrorApp(error: 'boom'));
    expect(find.byKey(const Key('startupErrorLog')), findsNothing);
    expect(find.byKey(const Key('startupErrorFolder')), findsNothing);
  });
}
