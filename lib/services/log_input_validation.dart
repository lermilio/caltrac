// DateTime.tryParse normalizes dates such as February 30. Log dates must be
// real calendar days and match the format shown in the form.
DateTime? parseLogDate(String input) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(input)) return null;
  final date = DateTime.tryParse(input);
  if (date == null || date.year < 1) return null;
  final formatted =
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  return formatted == input ? date : null;
}
