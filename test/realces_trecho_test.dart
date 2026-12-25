import 'dart:io';

import 'package:archive/archive.dart';
import 'package:biblia_estudo/dados/ajustes.dart';
import 'package:biblia_estudo/dados/banco.dart';
import 'package:biblia_estudo/dados/modelos.dart';
import 'package:biblia_estudo/dados/realces_trecho.dart';
import 'package:biblia_estudo/dados/biblioteca.dart';
import 'package:biblia_estudo/dados/trechos.dart';
import 'package:biblia_estudo/telas/cartao_trecho.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Só as letras e números, sem as marcas de página original ("[423]").
String _letras(String s) => s
    .replaceAll(RegExp(r'\[\d{1,4}\]'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

void main() {
  group('alinharTrecho (texto montado à mão)', () {
    // Página 10 termina o parágrafo com rodapé; a 11 começa com cabeçalho.
    const p10 =
        'Cabeçalho\r\nEli era um pai transi-\r\ngente. Em vez de contender com '
        'eles ou castigá-\r\nlos, submetia-se [423] à sua vontade\r\n10';
    const p11 =
        'Patriarcas e Profetas\r\ne os deixava seguir seu próprio caminho.';
    const mostrado =
        'Eli era um pai transigente. Em vez de contender com eles ou '
        'castigá-los, submetia-se à sua vontade e os deixava seguir seu '
        'próprio caminho.';

    test('um trecho numa página só vira um realce nela', () {
      final m = alinharTrecho(mostrado.substring(0, 27), {10: p10})!;
      final f = m.noLivro(0, 27);
      expect(f, hasLength(1));
      expect(f.single.$1, 10);
      expect(
        p10.substring(f.single.$2, f.single.$3),
        'Eli era um pai transi-\r\ngente.',
      );
    });

    test('a seleção que passa de uma página para outra vira dois realces', () {
      final m = alinharTrecho(mostrado, {10: p10, 11: p11})!;
      final ini = mostrado.indexOf('Em vez');
      final fim = mostrado.indexOf('próprio') + 'próprio'.length;
      final f = m.noLivro(ini, fim);
      expect(f.map((x) => x.$1), [10, 11]);
      expect(
        _letras(
          f.map((x) => (x.$1 == 10 ? p10 : p11).substring(x.$2, x.$3)).join(),
        ),
        _letras(
          'Em vez de contender com eles ou castigá-los, submetia-se à '
          'sua vontade e os deixava seguir seu próprio',
        ),
      );
      // A marca "[423]" fica dentro do realce, mas não conta como letra.
      expect(p10.substring(f[0].$2, f[0].$3), contains('[423]'));
    });

    test('um realce feito no livro aparece no lugar certo do painel', () {
      final m = alinharTrecho(mostrado, {10: p10, 11: p11})!;
      final i = p10.indexOf('contender');
      final r = Realce(
        obra: 1,
        pagina: 10,
        inicio: i,
        fim: i + 'contender'.length,
        cor: 2,
        texto: 'contender',
      );
      final noTexto = m.noTexto([r]);
      expect(noTexto, hasLength(1));
      expect(
        mostrado.substring(noTexto.single.$1, noTexto.single.$2),
        'contender',
      );
    });

    test('realçar junta com o realce que já estava lá, sem perder a nota', () {
      final m = alinharTrecho(mostrado, {10: p10, 11: p11})!;
      final i = p10.indexOf('vez');
      final velho = Realce(
        obra: 1,
        pagina: 10,
        inicio: i,
        fim: i + 3,
        cor: 1,
        texto: 'vez',
        nota: 'Eli não corrigiu',
      );
      final ini = mostrado.indexOf('Em vez');
      final r = m.realcar(
        1,
        [velho],
        ini,
        ini + 'Em vez de contender'.length,
        3,
      );
      expect(r.remover, [velho]);
      expect(r.adicionar.single.texto, 'Em vez de contender');
      expect(r.adicionar.single.nota, 'Eli não corrigiu');
      expect(r.adicionar.single.cor, 3);
      expect(m.sobrepostos([velho], ini, ini + 6), [velho]);
      expect(m.sobrepostos([velho], 0, 3), isEmpty);
    });

    test('texto que não está nas páginas não alinha', () {
      expect(alinharTrecho('Outro livro qualquer', {10: p10, 11: p11}), isNull);
    });
  });

  group('com o livro de verdade (precisa do PDF em cache)', () {
    final arq = File('ferramentas/cache/pdf/Patriarcas-e-Profetas.pdf');
    final pdfium = Platform.environment['PDFIUM_PATH'];
    final tem = arq.existsSync() && pdfium != null && File(pdfium).existsSync();
    late Directory tmp;

    setUpAll(() async {
      if (!tem) return;
      await pdfrxInitialize();
      sqfliteFfiInit();
      tmp = await Directory.systemTemp.createTemp('realces');
      final bytes = const GZipDecoder().decodeBytes(
        File('assets/estudo.db.gz').readAsBytesSync(),
      );
      final db = File('${tmp.path}/estudo.db')..writeAsBytesSync(bytes);
      Banco.instancia.estudo = await databaseFactoryFfi.openDatabase(
        db.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
    });

    tearDownAll(() async {
      if (!tem) return;
      await Banco.instancia.estudo.close();
      await tmp.delete(recursive: true);
    });

    Future<(String, MapaTrecho?)> alinhar(
      PdfDocument doc,
      String segmentos,
    ) async {
      final segs = Trecho.lerSegmentos(segmentos);
      final cru = <int, String>{};
      final estruturado = <int, String>{};
      for (final (p, _, _) in segs) {
        cru[p] ??= (await doc.pages[p].loadText())?.fullText ?? '';
        estruturado[p + 1] ??=
            (await doc.pages[p].loadStructuredText()).fullText;
      }
      final texto = recortar(cru, segs);
      return (texto, alinharTrecho(texto, estruturado));
    }

    test(
      'PP p. 423 (1 Samuel 2): o trecho de Eli vira realce na página do livro',
      () async {
        final doc = await PdfDocument.openFile(arq.path);
        final (texto, m) = await alinhar(doc, '533:33:1443');
        expect(m, isNotNull);
        const alvo =
            'Em vez de contender com eles ou castigá-los, submetia-se à sua '
            'vontade e os deixava seguir seu próprio caminho. Em vez de '
            'considerar a educação de seus filhos como uma das mais '
            'importantes de suas responsabilidades, tratou desta questão '
            'como se fosse de pequena relevância.';
        final ini = texto.indexOf(alvo);
        expect(ini, greaterThanOrEqualTo(0));
        final f = m!.noLivro(ini, ini + alvo.length);
        expect(f.single.$1, 534);
        expect(
          _letras(m.textos[534]!.substring(f.single.$2, f.single.$3)),
          _letras(alvo),
        );
        await doc.dispose();
      },
      skip: tem ? false : 'Sem o PDF de PP em cache ou sem PDFIUM_PATH',
    );

    testWidgets(
      'no painel da Bíblia, selecionar e realçar marca o trecho no livro',
      (tester) async {
        const obra = Obra(
          id: 1,
          arquivo: 'Patriarcas-e-Profetas',
          sigla: 'PP',
          titulo: 'Patriarcas e Profetas',
          autor: 'Ellen G. White',
          grupo: 'egw',
          prioridade: 1,
          url: 'https://cdn.centrowhite.org.br/x.pdf',
          bytes: 2526399,
          sha256: '90b50cf45fdf1e139e8c3c30621954177749daf85f7f3fae42011d0e25fceaf9',
          paginas: 708,
        );
        final trecho = Trecho(
          id: 809,
          obra: obra,
          pagina: 533,
          paginaOriginal: 423,
          segmentos: Trecho.lerSegmentos('533:33:1443'),
          ancora: null,
          capitulo: 'Capítulo 56 — Eli e seus filhos',
          tipo: TipoLigacao.capitulo,
          livro: 9,
          ini: 2012,
          fim: 2036,
        );
        SharedPreferences.setMockInitialValues({});
        await Ajustes.instancia.carregar();
        final base = await tester.runAsync(
          () => Directory.systemTemp.createTemp('painel'),
        );
        addTearDown(() => base!.deleteSync(recursive: true));
        final obras = Directory('${base!.path}/obras')..createSync();
        arq.copySync('${obras.path}/${obra.arquivo}.pdf');
        File('${obras.path}/${obra.arquivo}.pdf.sha256')
            .writeAsStringSync(obra.sha256);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (c) async => base.path,
            );
        await tester.runAsync(() => Biblioteca.instancia.carregar([obra]));

        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: CartaoTrecho(trecho: trecho)),
            ),
          ),
        );
        for (
          var i = 0;
          i < 50 && find.text('Ler tudo').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
        }
        await tester.tap(find.text('Ler tudo'));
        await tester.pump();
        for (var i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }

        final texto = (await tester.runAsync(
          () => Trechos.instancia.texto(trecho),
        ))!;
        const alvo =
            'Em vez de contender com eles ou castigá-los, submetia-se à sua '
            'vontade e os deixava seguir seu próprio caminho. Em vez de '
            'considerar a educação de seus filhos como uma das mais '
            'importantes de suas responsabilidades, tratou desta questão '
            'como se fosse de pequena relevância.';
        final ini = texto.indexOf(alvo);
        final editavel = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        editavel.userUpdateTextEditingValue(
          editavel.textEditingValue.copyWith(
            selection: TextSelection(
              baseOffset: ini,
              extentOffset: ini + alvo.length,
            ),
          ),
          SelectionChangedCause.drag,
        );
        await tester.pump();
        await tester.tap(find.byIcon(Icons.border_color_outlined));
        await tester.pumpAndSettle();
        expect(find.text('Realçar o trecho'), findsOneWidget);
        expect(find.text('Tirar realce'), findsNothing);
        // A segunda cor (verde).
        await tester.tap(
          find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(InkWell),
              )
              .at(1),
        );
        await tester.pumpAndSettle();

        final realces = Ajustes.instancia.realces(1);
        expect(realces, hasLength(1));
        expect(realces.single.pagina, 534);
        expect(realces.single.cor, 1);
        expect(_letras(realces.single.texto), _letras(alvo));
        expect(find.textContaining('Realçado também no livro'), findsOneWidget);

        // O realce aparece no próprio painel.
        final span = tester
            .widget<SelectableText>(find.byType(SelectableText))
            .textSpan!;
        final pintados = <String>[];
        span.visitChildren((s) {
          if (s is TextSpan && s.style?.backgroundColor != null) {
            pintados.add(s.text!);
          }
          return true;
        });
        expect(pintados, [alvo]);
      },
      skip: !tem,
    );

    test(
      'quase todos os trechos de PP alinham com as páginas do livro',
      () async {
        final doc = await PdfDocument.openFile(arq.path);
        final rows = await Banco.instancia.estudo.rawQuery(
          'SELECT segmentos FROM trecho WHERE obra=1 ORDER BY id',
        );
        var ok = 0, multi = 0, multiOk = 0;
        final falhas = <String>[];
        for (final r in rows) {
          final s = r['segmentos'] as String;
          final (texto, m) = await alinhar(doc, s);
          final varias = s.contains(';');
          if (varias) multi++;
          if (m != null && texto.isNotEmpty) {
            ok++;
            if (varias) multiOk++;
            // Ida e volta: o trecho inteiro, gravado no livro, aparece inteiro.
            final rs = m.realcar(1, const [], 0, texto.length, 0).adicionar;
            final volta = m.noTexto(rs);
            expect(volta.first.$1, lessThanOrEqualTo(1), reason: s);
          } else {
            falhas.add(s);
          }
        }
        // ignore: avoid_print
        print(
          'PP: $ok de ${rows.length} alinhados ($multiOk de $multi em '
          'duas páginas). Falhas: ${falhas.take(10)}',
        );
        expect(ok / rows.length, greaterThan(0.98));
        await doc.dispose();
      },
      skip: tem ? false : 'Sem o PDF de PP em cache ou sem PDFIUM_PATH',
      timeout: const Timeout(Duration(minutes: 5)),
    );
  });
}
