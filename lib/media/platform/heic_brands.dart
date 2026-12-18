import 'dart:typed_data';

/// ISO-BMFF brands that mean a HEIF still image (HEIC is HEIF with HEVC).
const _heifBrands = {
  'heic', 'heix', 'heim', 'heis', 'hevc', 'hevx', 'hevm', 'hevs',
  'mif1', 'msf1', 'mif2',
};

/// Whether [bytes] starts like a HEIC/HEIF file: an `ftyp` box whose major
/// brand, or one of its first compatible brands, is a HEIF brand. AVIF also
/// uses `mif1`, so a file whose major brand is `avif`/`avis` is left alone.
bool isHeif(Uint8List bytes) {
  if (bytes.length < 16) return false;
  if (String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') return false;
  final major = String.fromCharCodes(bytes.sublist(8, 12));
  if (major == 'avif' || major == 'avis') return false;
  if (_heifBrands.contains(major)) return true;
  final boxSize =
      (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  final end = boxSize.clamp(16, bytes.length > 64 ? 64 : bytes.length);
  for (var i = 16; i + 4 <= end; i += 4) {
    final brand = String.fromCharCodes(bytes.sublist(i, i + 4));
    if (brand == 'avif' || brand == 'avis') return false;
    if (_heifBrands.contains(brand)) return true;
  }
  return false;
}
