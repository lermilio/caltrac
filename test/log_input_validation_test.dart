import 'package:caltrac/services/log_input_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('real calendar dates include leap days and month boundaries', () {
    expect(parseLogDate('2024-02-29'), DateTime(2024, 2, 29));
    expect(parseLogDate('2000-02-29'), DateTime(2000, 2, 29));
    expect(parseLogDate('2026-11-30'), DateTime(2026, 11, 30));
    expect(parseLogDate('2026-12-31'), DateTime(2026, 12, 31));
  });

  test('impossible days and other date formats are rejected', () {
    for (final input in [
      '2026-02-29',
      '2026-02-30',
      '1900-02-29',
      '2026-04-31',
      '2026-00-10',
      '2026-13-01',
      '2026-11-00',
      '0000-01-01',
      '2026-1-01',
      '20261130',
      '11/30/2026',
      '2026-11-30T00:00:00Z',
      '',
      'abc',
    ]) {
      expect(parseLogDate(input), isNull, reason: input);
    }
  });
}
