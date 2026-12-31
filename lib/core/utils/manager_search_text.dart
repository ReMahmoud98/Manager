class ManagerSearchText {
  ManagerSearchText._();

  static const String _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const String _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

  static final RegExp _digitPattern = RegExp(r'[٠-٩۰-۹]');
  static final RegExp _diacriticsPattern =
      RegExp(r'[\u064B-\u065F\u0670\u0640]');
  static final RegExp _alifPattern = RegExp(r'[أإآٱ]');
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static final RegExp _phoneFormattingPattern =
      RegExp(r'[\s()+.\-]');

  static String normalizePhone(String value) =>
      normalize(value).replaceAll(_phoneFormattingPattern, '');

  static String normalize(String value) {
    return value
        .toLowerCase()
        .replaceAllMapped(_digitPattern, (match) {
          final digit = match.group(0)!;
          final arabicIndex = _arabicDigits.indexOf(digit);
          final index = arabicIndex >= 0
              ? arabicIndex
              : _persianDigits.indexOf(digit);
          return index.toString();
        })
        .replaceAll(_diacriticsPattern, '')
        .replaceAll(_alifPattern, 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }
}
