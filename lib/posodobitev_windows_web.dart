/// V brskalniku posodobitev Windows ni mogoča.
Future<void> namestiWindows(String url, void Function(int odstotek) napredek, {bool Function()? preklicano}) async =>
    throw UnsupportedError('Posodobitev Windows ni na voljo v brskalniku');

/// V brskalniku ni namestitve.
Future<bool> dokoncajNamestitev(List<String> argumenti) async => false;

/// V brskalniku ni datoteke nastavitev.
Future<bool> popraviNastavitve() async => false;
