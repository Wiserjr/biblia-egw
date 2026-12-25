import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dados/ajustes.dart';
import '../dados/biblioteca.dart';
import '../dados/modelos.dart';
import '../dados/realces_trecho.dart';
import '../dados/referencias.dart';
import '../dados/trechos.dart';
import 'leitor_pdf.dart';
import 'tema.dart';

/// Um trecho de Ellen G. White ou de um pioneiro ligado ao versículo.
///
/// Com o livro baixado, mostra o parágrafo (lido do PDF no aparelho); sem
/// ele, oferece baixar — um toque, alguns MB, do site do Centro White.
class CartaoTrecho extends StatefulWidget {
  const CartaoTrecho({super.key, required this.trecho});
  final Trecho trecho;

  @override
  State<CartaoTrecho> createState() => _CartaoTrechoState();
}

class _CartaoTrechoState extends State<CartaoTrecho> {
  Future<String?>? _texto;
  Future<MapaTrecho?>? _mapa;
  bool _expandido = false;

  /// O que está selecionado agora no texto do trecho (vazio se nada).
  TextSelection _selecao = const TextSelection.collapsed(offset: -1);

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  void _carregar() {
    if (Biblioteca.instancia.disponivel(widget.trecho.obra)) {
      _texto = Trechos.instancia.texto(widget.trecho);
      _mapa = Trechos.instancia.mapa(widget.trecho).catchError((Object _) {
        return null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.trecho;
    final t = Theme.of(context);
    final cor = corEgw(context);
    return ListenableBuilder(
      listenable: Biblioteca.instancia,
      builder: (context, _) {
        final bib = Biblioteca.instancia;
        if (_texto == null && bib.disponivel(tr.obra)) _carregar();
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        tr.referencia,
                        style: t.textTheme.labelMedium?.copyWith(
                          color: cor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr.obra.titulo, style: t.textTheme.titleSmall),
                          if (!tr.obra.deEllenWhite)
                            Text(tr.obra.autor, style: t.textTheme.bodySmall),
                          if (tr.capitulo != null)
                            Text(
                              tr.capitulo!,
                              style: t.textTheme.bodySmall?.copyWith(
                                color: t.hintColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _rotulo(context, tr),
                const SizedBox(height: 6),
                if (bib.disponivel(tr.obra))
                  _textoCarregado(context)
                else
                  _baixar(context, bib),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _rotulo(BuildContext context, Trecho tr) {
    final t = Theme.of(context);
    final passagem = Referencias.formatar(tr.livro, tr.ini, tr.fim);
    final texto = switch (tr.tipo) {
      TipoLigacao.capitulo => 'Capítulo baseado em $passagem',
      TipoLigacao.comentario => 'Comentário de $passagem',
      TipoLigacao.citacao => 'Cita $passagem',
    };
    return Text(
      texto,
      style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.tertiary),
    );
  }

  Widget _textoCarregado(BuildContext context) {
    final t = Theme.of(context);
    return FutureBuilder<String?>(
      future: _texto,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          );
        }
        final texto = snap.data;
        if (texto == null || snap.hasError) {
          return Row(
            children: [
              Expanded(
                child: Text(
                  'Não foi possível ler este trecho do livro.',
                  style: t.textTheme.bodySmall,
                ),
              ),
              _botaoAbrir(context),
            ],
          );
        }
        return FutureBuilder<MapaTrecho?>(
          future: _mapa,
          builder: (context, snapMapa) => ListenableBuilder(
            listenable: Ajustes.instancia,
            builder: (context, _) =>
                _textoComRealces(context, texto, snapMapa.data),
          ),
        );
      },
    );
  }

  /// O texto do trecho com os realces que ele tem no livro. Selecionando um
  /// pedaço, "Realçar" o marca no livro sem sair da Bíblia.
  Widget _textoComRealces(
    BuildContext context,
    String texto,
    MapaTrecho? mapa,
  ) {
    final t = Theme.of(context);
    final estilo = t.textTheme.bodyMedium?.copyWith(height: 1.5);
    final realces = mapa == null
        ? const <(int, int, Realce)>[]
        : mapa.noTexto(Ajustes.instancia.realces(widget.trecho.obra.id));
    final partes = <InlineSpan>[];
    var pos = 0;
    for (final (ini, fim, r) in realces) {
      if (fim <= pos) continue;
      final a = ini < pos ? pos : ini;
      if (a > pos) partes.add(TextSpan(text: texto.substring(pos, a)));
      partes.add(
        TextSpan(
          text: texto.substring(a, fim),
          style: TextStyle(
            backgroundColor: coresMarcacao[r.cor % coresMarcacao.length],
          ),
        ),
      );
      pos = fim;
    }
    if (pos < texto.length) partes.add(TextSpan(text: texto.substring(pos)));
    final span = TextSpan(style: estilo, children: partes);

    final longo = texto.length > 420;
    final recolhido = longo && !_expandido;
    final selecionado =
        mapa != null && !recolhido && _selecao.isValid && !_selecao.isCollapsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recolhido)
          // Recolhido, o texto não se seleciona (ficaria rolando dentro das
          // 7 linhas): segurar o dedo abre o trecho todo.
          GestureDetector(
            onLongPress: () => setState(() => _expandido = true),
            child: Text.rich(span, maxLines: 7, overflow: TextOverflow.fade),
          )
        else
          SelectableText.rich(
            span,
            onSelectionChanged: (sel, _) {
              final antes = !_selecao.isCollapsed && _selecao.isValid;
              final agora = !sel.isCollapsed && sel.isValid;
              _selecao = sel;
              if (antes != agora) setState(() {});
            },
            contextMenuBuilder: (context, estado) {
              final itens = [...estado.contextMenuButtonItems];
              final sel = estado.textEditingValue.selection;
              if (mapa != null && sel.isValid && !sel.isCollapsed) {
                itens.insert(
                  0,
                  ContextMenuButtonItem(
                    label: 'Realçar',
                    onPressed: () {
                      estado.hideToolbar();
                      estado.userUpdateTextEditingValue(
                        estado.textEditingValue.copyWith(
                          selection: TextSelection.collapsed(offset: sel.end),
                        ),
                        SelectionChangedCause.toolbar,
                      );
                      _realcar(mapa, sel.start, sel.end);
                    },
                  ),
                );
              }
              return AdaptiveTextSelectionToolbar.buttonItems(
                anchors: estado.contextMenuAnchors,
                buttonItems: itens,
              );
            },
          ),
        Row(
          children: [
            if (longo)
              TextButton(
                onPressed: () => setState(() => _expandido = !_expandido),
                child: Text(_expandido ? 'Menos' : 'Ler tudo'),
              ),
            const Spacer(),
            if (selecionado)
              IconButton(
                tooltip: 'Realçar a seleção (fica marcado no livro)',
                icon: const Icon(Icons.border_color_outlined, size: 20),
                onPressed: () => _realcar(mapa, _selecao.start, _selecao.end),
              ),
            IconButton(
              tooltip: 'Copiar com a referência',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(
                    text:
                        '$texto\n— ${widget.trecho.obra.autor}, '
                        '${widget.trecho.obra.titulo}, '
                        'p. ${widget.trecho.paginaOriginal ?? widget.trecho.pagina + 1}',
                  ),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Trecho copiado.')),
                );
              },
            ),
            _botaoAbrir(context),
          ],
        ),
      ],
    );
  }

  /// Escolhe a cor (ou tira o realce) e grava o trecho `[ini, fim)` do texto
  /// como realce no livro, como se tivesse sido realçado no leitor de PDF.
  Future<void> _realcar(MapaTrecho mapa, int ini, int fim) async {
    final obra = widget.trecho.obra;
    final existentes = Ajustes.instancia.realces(obra.id);
    final sobrepostos = mapa.sobrepostos(existentes, ini, fim);
    final escolha = await escolherCorRealce(
      context,
      podeTirar: sobrepostos.isNotEmpty,
    );
    if (escolha == null || !mounted) return;
    setState(() => _selecao = const TextSelection.collapsed(offset: -1));
    if (escolha < 0) {
      Ajustes.instancia.trocarRealces(remover: sobrepostos);
      return;
    }
    final r = mapa.realcar(obra.id, existentes, ini, fim, escolha);
    if (r.adicionar.isEmpty) return;
    Ajustes.instancia.trocarRealces(remover: r.remover, adicionar: r.adicionar);
    final pagina = r.adicionar.first.pagina - 1;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Realçado também no livro (${widget.trecho.referencia}). '
          'Fica em Marcações, na aba Livros.',
        ),
        action: SnackBarAction(
          label: 'Ver no livro',
          onPressed: () => abrirObra(context, obra, pagina),
        ),
      ),
    );
  }

  Widget _botaoAbrir(BuildContext context) => TextButton.icon(
    onPressed: () => abrirNoLivro(context, widget.trecho),
    icon: const Icon(Icons.open_in_new, size: 18),
    label: const Text('No livro'),
  );

  Widget _baixar(BuildContext context, Biblioteca bib) {
    final obra = widget.trecho.obra;
    final t = Theme.of(context);
    if (bib.baixando(obra) || bib.naFila(obra)) {
      final pr = bib.progresso(obra);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Baixando o livro…', style: t.textTheme.bodySmall),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: bib.naFila(obra) ? 0 : pr),
          ],
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            'Baixe o livro para ler o trecho aqui.',
            style: t.textTheme.bodySmall,
          ),
        ),
        FilledButton.tonalIcon(
          onPressed: () async {
            try {
              await bib.baixar(obra);
            } on FalhaDownload catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(e.motivo)));
              }
            } catch (_) {}
          },
          icon: const Icon(Icons.download, size: 18),
          label: Text(tamanhoLegivel(obra.bytes)),
        ),
      ],
    );
  }
}

/// Abre o PDF na página do trecho (baixando antes, se preciso).
Future<void> abrirNoLivro(BuildContext context, Trecho tr) =>
    abrirObra(context, tr.obra, tr.pagina, destaque: tr.ancora);

/// Abre um livro numa página, oferecendo baixá-lo se ainda não estiver no
/// aparelho.
Future<void> abrirObra(
  BuildContext context,
  Obra obra,
  int pagina, {
  String? destaque,
}) async {
  final bib = Biblioteca.instancia;
  if (!bib.disponivel(obra)) {
    final baixar = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(obra.titulo),
        content: Text(
          'Este livro ainda não está no aparelho. Baixar agora do site do '
          'Centro White (${tamanhoLegivel(obra.bytes)})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Agora não'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Baixar'),
          ),
        ],
      ),
    );
    if (baixar != true || !context.mounted) return;
    try {
      await bib.baixar(obra);
    } on FalhaDownload catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.motivo)));
      }
      return;
    } catch (_) {
      return;
    }
    if (!context.mounted) return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TelaPdf(obra: obra, pagina: pagina, destaque: destaque),
    ),
  );
}

/// Abre o trecho numa página própria (usado pelos atalhos de narrativa no
/// topo do capítulo).
Future<void> abrirTrechoCompleto(BuildContext context, Trecho tr) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: Text(tr.obra.titulo)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CartaoTrecho(trecho: tr),
              const SizedBox(height: 8),
              Text(
                'O capítulo inteiro está no livro; toque em "No livro" para '
                'continuar a leitura.',
                style: Theme.of(c).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
