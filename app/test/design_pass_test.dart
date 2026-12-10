import 'package:flutter_test/flutter_test.dart';
import 'package:lk_interra/services/block_data.dart';
import 'package:lk_interra/utils/billing_math.dart';

void main() {
  group('prettyAddress', () {
    test('капс приводит к словам с заглавной', () {
      expect(prettyAddress('СТРОИТЕЛЕЙ 22-29'), 'Строителей 22-29');
      expect(prettyAddress('ХВОЙНАЯ (МОЛОДЕЖНЫЙ) 5-'), 'Хвойная (Молодежный) 5');
    });
    test('смешанный регистр не трогает', () {
      expect(prettyAddress('ул. Ленина 1-1'), 'ул. Ленина 1-1');
    });
  });

  group('lackBeforeCharge', () {
    final now = DateTime(2026, 12, 10);
    final next = DateTime(2026, 12, 23);
    test('не хватает - разница', () => expect(lackBeforeCharge(0, 350, next, now), 350));
    test('хватает - null', () => expect(lackBeforeCharge(400, 350, next, now), isNull));
    test('списание прошло - null', () => expect(lackBeforeCharge(0, 350, DateTime(2026, 12, 1), now), isNull));
    test('списание неизвестно - null', () => expect(lackBeforeCharge(0, null, next, now), isNull));
  });

  test('кнопки приостановки по смыслу', () {
    expect(blockActionKind('Включить интернет'), BlockKind.resume);
    expect(blockActionKind('Отключить интернет'), BlockKind.suspend);
    expect(blockActionKind('заблокировать учётную запись'), BlockKind.suspend);
    expect(blockActionKind('разблокировать учётную запись'), BlockKind.resume);
    expect(blockActionKind('Да'), BlockKind.suspend);
    expect(blockActionKind('Нет'), BlockKind.cancel);
    expect(blockActionKind('получить код родительского контроля'), BlockKind.other);
  });

  test('короткое описание только для знакомых разделов', () {
    expect(blockSummary('Долгосрочная блокировка'), isNotNull);
    expect(blockSummary('Краткосрочная блокировка'), isNotNull);
    expect(blockSummary('Что-то новое'), isNull);
  });
}
