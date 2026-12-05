import 'package:campusconnect/core/input_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('maximum length errors show inline without a counter', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    var submitted = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: formKey,
            child: Column(
              children: [
                TextFormField(
                  key: const ValueKey('bounded-field'),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: const InputDecoration(hintText: 'Event title'),
                  validator: (value) =>
                      validateInputText(value, 'Event title', maxLength: 4),
                ),
                FilledButton(
                  onPressed: () {
                    submitted = formKey.currentState!.validate();
                  },
                  child: const Text('Submit'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('4/4'), findsNothing);
    expect(find.text('Event title'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('bounded-field')),
      '12345',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Event title cannot exceed 4 characters.'),
      findsOneWidget,
    );
    expect(find.text('4/4'), findsNothing);
    await tester.tap(find.text('Submit'));
    expect(submitted, isFalse);

    await tester.enterText(find.byKey(const ValueKey('bounded-field')), '1234');
    await tester.pumpAndSettle();
    expect(find.text('Event title cannot exceed 4 characters.'), findsNothing);
    expect(find.text('4/4'), findsNothing);
    await tester.tap(find.text('Submit'));
    expect(submitted, isTrue);
  });
}
