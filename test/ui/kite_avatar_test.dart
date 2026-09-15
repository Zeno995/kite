import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/kite_avatar.dart';
import 'package:kite/ui/foundation/widgets/kite_context.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: kiteDarkTheme,
  home: Scaffold(body: Center(child: Builder(builder: (context) => child))),
);

void main() {
  testWidgets('senza url mostra l\'iniziale del nome, mai un cerchio vuoto', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (BuildContext context) =>
              KiteAvatar(colors: context.kiteColors, avatarUrl: null, name: 'Sofia Marino'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('S'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('con url monta una Image.network dimensionata per il cerchio', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (BuildContext context) => KiteAvatar(
            colors: context.kiteColors,
            avatarUrl: 'https://storage.test/avatars/u1/avatar.jpg?v=1',
            name: 'Sofia Marino',
            size: 40,
          ),
        ),
      ),
    );
    await tester.pump();

    final Image image = tester.widget<Image>(find.byType(Image));
    final ResizeImage provider = image.image as ResizeImage;
    // N270: il JPEG 512px non viene decodificato a 512×512 per un cerchio da 40.
    expect(provider.width, lessThanOrEqualTo(160));

    // In flutter_test ogni richiesta di rete risponde 400: cade nell'errorBuilder
    // e mostra comunque l'iniziale invece di un cerchio vuoto.
    await tester.pumpAndSettle();
    expect(find.text('S'), findsOneWidget);
  });
}
