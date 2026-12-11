/// Text without the **, * and __ marks, for notifications and short labels.
String plain(String s) => s.replaceAll('**', '').replaceAll('__', '').replaceAllMapped(RegExp(r'(?<![\w*])\*(?!\s)([^*\n]+?)(?<!\s)\*(?![\w*])'), (m) => m[1]!);
