// Token audit for issue #5 (apps/mobile/AGENTS.md, Token and theme
// fidelity): no screen, shared, routing, or app-root file under
// lib/ may inline a raw colour, spacing, size, radius, or font
// value. Raw values live only in lib/theme/. Generated contract
// models under lib/data/ (issue #6) are excluded, as are the
// theme files that are the sole source of the values.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Forbidden inline-value patterns, each with the shape it catches.
final _forbidden = <String, RegExp>{
  'raw colour literal': RegExp(r'Color\(0x[0-9A-Fa-f]+\)'),
  'stock colour': RegExp(r'\bColors\.[a-zA-Z]+'),
  'inline font size': RegExp(r'fontSize:\s*[0-9]'),
  'inline box height': RegExp(r'\bheight:\s*[0-9]'),
  'inline box width': RegExp(r'\bwidth:\s*[0-9]'),
  'inline icon size': RegExp(r'\bsize:\s*[0-9]'),
  'inline radius': RegExp(r'\.circular\(\s*[0-9]'),
  'inline symmetric padding': RegExp(r'(horizontal|vertical):\s*[0-9]'),
  'inline directional padding': RegExp(r'\b(left|right|top|bottom):\s*[0-9]'),
  'inline EdgeInsets.all padding': RegExp(r'EdgeInsets\.all\(\s*[0-9]'),
};

void main() {
  test('no lib file outside theme/ (and generated data/) inlines a value', () {
    final lib = Directory('lib');
    expect(lib.existsSync(), isTrue, reason: 'run from apps/mobile');

    final offenders = <String>[];
    for (final entity in lib.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || path.startsWith('lib/data/')) {
        continue;
      }
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final entry in _forbidden.entries) {
          if (entry.value.hasMatch(lines[i])) {
            offenders.add('$path:${i + 1} [${entry.key}] ${lines[i].trim()}');
          }
        }
        if (lines[i].contains('TODO') || lines[i].contains('FIXME')) {
          offenders.add(
            '$path:${i + 1} [unfinished marker] '
            '${lines[i].trim()}',
          );
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('Stitch substitute fonts are not used anywhere in lib/', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final content = entity.readAsStringSync();
      for (final font in ['Alata', 'Instrument Sans', 'InstrumentSans']) {
        if (content.contains(font)) {
          offenders.add('${entity.path} mentions $font');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
