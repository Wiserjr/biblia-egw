import 'dart:math' as math;

import 'ajustes.dart';

/// Liga o texto de um trecho de Ellen G. White, como o painel de estudo o
/// mostra, ao texto das páginas do livro, como o leitor de PDF o usa para
/// os realces.
///
/// O painel mostra o parágrafo já arrumado ([normalizar] junta linhas,
/// desfaz a separação de sílabas e tira as marcas "[423]"), e o leitor grava
/// os realces em posições do texto estruturado de cada página
/// (`loadStructuredText`), que tem quebras de linha, hifens e, entre duas
/// páginas, o cabeçalho e o rodapé. Os dois só concordam nas letras e nos
/// números, na mesma ordem: o alinhamento é feito por eles.
class MapaTrecho {
  MapaTrecho._(
    this.texto,
    this.textos,
    this._noTexto,
    this._pagina,
    this._indice,
  );

  /// O texto como o painel o mostra.
  final String texto;

  /// O texto estruturado de cada página usada, pelo número da página (1 em
  /// diante, como `PdfPage.pageNumber` e [Realce.pagina]).
  final Map<int, String> textos;

  /// Para cada letra ou número do texto mostrado (na ordem): a posição no
  /// texto mostrado, a página e a posição no texto dessa página.
  final List<int> _noTexto;
  final List<int> _pagina;
  final List<int> _indice;

  /// O trecho `[ini, fim)` do texto mostrado, nas páginas do livro: uma faixa
  /// `(página, início, fim)` por página, na ordem do livro.
  List<(int, int, int)> noLivro(int ini, int fim) {
    final faixas = <(int, int, int)>[];
    int? primeira, ultima;
    for (var k = 0; k < _noTexto.length; k++) {
      final p = _noTexto[k];
      if (p < ini) continue;
      if (p >= fim) break;
      primeira ??= k;
      ultima = k;
      final pag = _pagina[k], idx = _indice[k];
      if (faixas.isNotEmpty && faixas.last.$1 == pag) {
        final f = faixas.removeLast();
        faixas.add((pag, f.$2, idx + 1));
      } else {
        faixas.add((pag, idx, idx + 1));
      }
    }
    if (primeira == null || ultima == null) return faixas;
    // Pontuação selecionada antes da primeira letra ("“") e depois da última
    // (".”") também entra, se for a mesma na página.
    final antes = _pontuacao(texto.substring(ini, _noTexto[primeira]));
    final depois = _pontuacao(texto.substring(_noTexto[ultima] + 1, fim));
    final p0 = faixas.first, p1 = faixas.last;
    final t0 = textos[p0.$1]!, t1 = textos[p1.$1]!;
    var i = p0.$2;
    for (var j = antes.length - 1; j >= 0; j--) {
      var x = i - 1;
      while (x >= 0 && t0[x].trim().isEmpty) {
        x--;
      }
      if (x < 0 || t0[x] != antes[j]) break;
      i = x;
    }
    var f = p1.$3;
    for (var j = 0; j < depois.length; j++) {
      var x = f;
      while (x < t1.length && t1[x].trim().isEmpty) {
        x++;
      }
      if (x >= t1.length || t1[x] != depois[j]) break;
      f = x + 1;
    }
    faixas[0] = (p0.$1, i, faixas.length == 1 ? f : p0.$3);
    if (faixas.length > 1) faixas[faixas.length - 1] = (p1.$1, p1.$2, f);
    return faixas;
  }

  /// Os sinais de [s], sem os espaços.
  static String _pontuacao(String s) => s.replaceAll(RegExp(r'\s'), '');

  /// Onde cada realce que cai neste trecho aparece no texto mostrado:
  /// `(início, fim, realce)`, na ordem do texto.
  List<(int, int, Realce)> noTexto(Iterable<Realce> realces) {
    final r = <(int, int, Realce)>[];
    for (final x in realces) {
      final texto0 = textos[x.pagina];
      // Realce de outra edição do PDF: passa do fim da página.
      if (texto0 == null || x.fim > texto0.length) continue;
      int? a, b, idxA, idxB;
      for (var k = 0; k < _noTexto.length; k++) {
        if (_pagina[k] != x.pagina) continue;
        final idx = _indice[k];
        if (idx < x.inicio || idx >= x.fim) continue;
        a ??= _noTexto[k];
        idxA ??= idx;
        b = _noTexto[k] + 1;
        idxB = idx + 1;
      }
      if (a == null || b == null || idxA == null) continue;
      // A pontuação que o realce cobre antes da primeira letra e depois da
      // última aparece realçada também.
      final antes = _pontuacao(texto0.substring(x.inicio, idxA));
      final depois = _pontuacao(texto0.substring(idxB!, x.fim));
      for (var j = antes.length - 1; j >= 0; j--) {
        var y = a! - 1;
        while (y >= 0 && texto[y].trim().isEmpty) {
          y--;
        }
        if (y < 0 || texto[y] != antes[j]) break;
        a = y;
      }
      for (var j = 0; j < depois.length; j++) {
        var y = b!;
        while (y < texto.length && texto[y].trim().isEmpty) {
          y++;
        }
        if (y >= texto.length || texto[y] != depois[j]) break;
        b = y + 1;
      }
      r.add((a!, b!, x));
    }
    r.sort((x, y) => x.$1.compareTo(y.$1));
    return r;
  }

  /// Os realces já gravados que encostam no trecho `[ini, fim)` do texto.
  List<Realce> sobrepostos(Iterable<Realce> realces, int ini, int fim) {
    final faixas = noLivro(ini, fim);
    return [
      for (final r in realces)
        if ((textos[r.pagina]?.length ?? -1) >= r.fim &&
            faixas.any((f) => r.sobrepoe(f.$1, f.$2, f.$3)))
          r,
    ];
  }

  /// Os realces (um por página) que gravam o trecho `[ini, fim)` do texto
  /// com a [cor]. Realces que encostam nele são juntados num só, sem perder
  /// as anotações — como faz o leitor de PDF. Devolve o que apagar e o que
  /// gravar, para [Ajustes.trocarRealces].
  ({List<Realce> remover, List<Realce> adicionar}) realcar(
    int obra,
    Iterable<Realce> existentes,
    int ini,
    int fim,
    int cor,
  ) {
    final remover = <Realce>[];
    final adicionar = <Realce>[];
    for (final (pag, i0, f0) in noLivro(ini, fim)) {
      final texto = textos[pag]!;
      final juntos = [
        for (final r in existentes)
          if (r.obra == obra &&
              r.fim <= texto.length &&
              r.sobrepoe(pag, i0, f0))
            r,
      ];
      final i = juntos.fold(i0, (m, r) => math.min(m, r.inicio));
      final f = juntos.fold(f0, (m, r) => math.max(m, r.fim));
      final notas = {
        for (final r in juntos)
          if (r.nota != null) r.nota!,
      }.join('\n\n');
      remover.addAll(juntos);
      adicionar.add(
        Realce(
          obra: obra,
          pagina: pag,
          inicio: i,
          fim: f,
          cor: cor,
          texto: texto.substring(i, f).trim(),
        ).comNota(notas),
      );
    }
    return (remover: remover, adicionar: adicionar);
  }
}

final _chave = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _marcaPagina = RegExp(r'\[\d{1,4}\]');

/// As letras e números de [s], com a posição de cada um. Com [semMarcas],
/// pula as marcas de página original ("[423]"), que o texto mostrado não tem.
(String, List<int>) _letras(String s, {bool semMarcas = false}) {
  final marcas = semMarcas
      ? _marcaPagina.allMatches(s).toList()
      : const <RegExpMatch>[];
  final b = StringBuffer();
  final pos = <int>[];
  var m = 0;
  for (final x in _chave.allMatches(s)) {
    while (m < marcas.length && marcas[m].end <= x.start) {
      m++;
    }
    if (m < marcas.length && marcas[m].start <= x.start) continue;
    b.write(x.group(0));
    pos.add(x.start);
  }
  return (b.toString(), pos);
}

/// Alinha o [texto] mostrado no painel às [paginas] (número da página → texto
/// estruturado, na ordem em que vale a pena tentar). O trecho pode estar
/// numa só página ou começar numa e terminar na seguinte. `null` se não deu
/// para achá-lo (outra edição do PDF, por exemplo).
MapaTrecho? alinharTrecho(String texto, Map<int, String> paginas) {
  final (chave, noTexto) = _letras(texto);
  if (chave.isEmpty) return null;
  final letras = {
    for (final e in paginas.entries) e.key: _letras(e.value, semMarcas: true),
  };

  MapaTrecho montar(List<(int, int, int)> partes) {
    // partes: (página, início na chave da página, quantas letras)
    final pag = <int>[], idx = <int>[];
    for (final (p, ini, n) in partes) {
      final pos = letras[p]!.$2;
      for (var i = 0; i < n; i++) {
        pag.add(p);
        idx.add(pos[ini + i]);
      }
    }
    return MapaTrecho._(texto, Map.of(paginas), noTexto, pag, idx);
  }

  // Numa página só.
  for (final e in letras.entries) {
    final i = e.value.$1.indexOf(chave);
    if (i >= 0) return montar([(e.key, i, chave.length)]);
  }

  // Começa numa página e termina na seguinte: o maior começo do trecho que
  // está na primeira, e o resto na segunda (entre elas ficam o rodapé e o
  // cabeçalho, que o texto mostrado não tem).
  for (final e in letras.entries) {
    final a = e.value.$1;
    final b = letras[e.key + 1]?.$1;
    if (b == null) continue;
    var lo = 0, hi = chave.length;
    while (lo < hi) {
      final meio = (lo + hi + 1) ~/ 2;
      if (a.contains(chave.substring(0, meio))) {
        lo = meio;
      } else {
        hi = meio - 1;
      }
    }
    // Algumas letras do rodapé podem coincidir com o começo do resto: recua
    // um pouco até o resto aparecer na página seguinte.
    for (var n = lo; n > 0 && n > lo - 40; n--) {
      final j = b.indexOf(chave.substring(n));
      if (j < 0) continue;
      final i = a.indexOf(chave.substring(0, n));
      return montar([(e.key, i, n), (e.key + 1, j, chave.length - n)]);
    }
  }
  return null;
}
