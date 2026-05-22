// lib/view/game_2048_view.dart
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../viewmodel/game_2048_vm.dart';

enum Direction { up, down, left, right }

class Game2048View extends StatefulWidget {
  const Game2048View({super.key});

  @override
  State<Game2048View> createState() => _Game2048ViewState();
}

class _Game2048ViewState extends State<Game2048View> {
  Offset? _dragStart;
  static const double _swipeThreshold = 20;

  /// When player reaches 2048, we show the WIN overlay once.
  /// This flag prevents repeated automatic overlays until player acknowledges.
  bool _wonAcknowledged = false;

  @override
  Widget build(BuildContext context) {
    return Consumer<Game2048ViewModel>(
      builder: (context, vm, _) {
        final hasWon = vm.hasWon;
        // If board no longer has 2048, reset acknowledged so future wins can show again
        if (!hasWon && _wonAcknowledged) {
          // safe: setState outside frame would be noisy; schedule post-frame to update
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _wonAcknowledged = false);
          });
        }

        return Scaffold(
          backgroundColor: const Color(0xFFFAF8F2),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _TopBar(
                    vm: vm,
                    onRestart: () {
                      // Reset acknowledged when user manually restarts
                      setState(() => _wonAcknowledged = false);
                      vm.restart();
                    },
                    onUndo: vm.canUndo ? vm.undo : null,
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = min(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return Center(
                          child: GestureDetector(
                            onPanStart: (d) => _dragStart = d.localPosition,
                            onPanUpdate: (d) => _handleSwipe(d, vm),
                            onPanEnd: (_) => _dragStart = null,
                            child: Stack(
                              children: [
                                SizedBox(
                                  width: size,
                                  height: size,
                                  child: _Board(board: vm.board),
                                ),

                                // WIN overlay: show once until acknowledged
                                if (hasWon && !_wonAcknowledged)
                                  _StatusOverlay(
                                    title: 'YOU WIN',
                                    mainScore: vm.score,
                                    bestScore: vm.bestScore,
                                    primaryText: 'CONTINUE',
                                    primaryAction: () {
                                      setState(() => _wonAcknowledged = true);
                                    },
                                    secondaryText: 'RESTART',
                                    secondaryAction: () {
                                      setState(() => _wonAcknowledged = false);
                                      vm.restart();
                                    },
                                  ),

                                // GAME OVER overlay: show when game over
                                if (vm.isGameOver)
                                  _StatusOverlay(
                                    title: 'GAME OVER',
                                    mainScore: vm.finalScore > 0 ? vm.finalScore : vm.score,
                                    bestScore: vm.bestScore,
                                    primaryText: 'RESTART',
                                    primaryAction: () {
                                      // ensure WIN acknowledgement cleared on restart
                                      setState(() => _wonAcknowledged = false);
                                      vm.restart();
                                    },
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleSwipe(DragUpdateDetails d, Game2048ViewModel vm) {
    if (_dragStart == null) return;
    final delta = d.localPosition - _dragStart!;
    if (delta.distance < _swipeThreshold) return;

    if (delta.dx.abs() > delta.dy.abs()) {
      vm.swipe(delta.dx > 0 ? Direction.right : Direction.left);
    } else {
      vm.swipe(delta.dy > 0 ? Direction.down : Direction.up);
    }
    _dragStart = null;
  }
}

/* =========================
   TOP BAR
========================= */

class _TopBar extends StatelessWidget {
  final Game2048ViewModel vm;
  final VoidCallback onRestart;
  final VoidCallback? onUndo;

  const _TopBar({
    required this.vm,
    required this.onRestart,
    this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;

    Widget stat(String label, int value) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.labelSmall),
          const SizedBox(height: 2),
          Text(
            value.toString(),
            style: t.titleMedium!.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      );
    }

    return Row(
      children: [
        Text(
          '2048',
          style: t.headlineSmall!.copyWith(fontWeight: FontWeight.w900),
        ),
        const Spacer(),
        stat('SCORE', vm.score),
        const SizedBox(width: 16),
        stat('BEST', vm.bestScore),
        const SizedBox(width: 12),
        // undo button (small) if available
        if (onUndo != null)
          IconButton(
            onPressed: onUndo,
            icon: const Icon(Icons.undo, size: 20),
            tooltip: 'Undo',
          ),
        IconButton(
          onPressed: onRestart,
          icon: const Icon(Icons.refresh),
          tooltip: 'Restart',
        ),
      ],
    );
  }
}

/* =========================
   BOARD
========================= */

class _Board extends StatelessWidget {
  final List<List<int>> board;
  const _Board({required this.board});

  @override
  Widget build(BuildContext context) {
    final n = board.length;
    const gap = 8.0;

    return Container(
      color: const Color(0xFFBBADA0),
      padding: const EdgeInsets.all(gap),
      child: Column(
        children: List.generate(n, (r) {
          return Expanded(
            child: Row(
              children: List.generate(n, (c) {
                final val = board[r][c];
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: c == n - 1 ? 0 : gap,
                      bottom: r == n - 1 ? 0 : gap,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 90),
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: val == 0
                          ? const _EmptyTile(key: ValueKey('empty'))
                          : _Tile(
                              key: ValueKey('tile_$val-$r-$c'),
                              value: val,
                            ),
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }
}

/* =========================
   TILES
========================= */

class _EmptyTile extends StatelessWidget {
  const _EmptyTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(color: const Color(0xFFCDC1B4));
  }
}

class _Tile extends StatelessWidget {
  final int value;
  const _Tile({super.key, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _color(value),
      alignment: Alignment.center,
      child: Text(
        value.toString(),
        style: TextStyle(
          fontSize: value < 128 ? 24 : 20,
          fontWeight: FontWeight.w900,
          color: value <= 4 ? Colors.black87 : Colors.white,
        ),
      ),
    );
  }

  Color _color(int v) {
    switch (v) {
      case 2:
        return const Color(0xFFEEE4DA);
      case 4:
        return const Color(0xFFEDE0C8);
      case 8:
        return const Color(0xFFF2B179);
      case 16:
        return const Color(0xFFF59563);
      case 32:
        return const Color(0xFFF67C5F);
      case 64:
        return const Color(0xFFF65E3B);
      case 128:
        return const Color(0xFFEDCF72);
      case 256:
        return const Color(0xFFEDCC61);
      case 512:
        return const Color(0xFFEDC850);
      case 1024:
        return const Color(0xFFEDC53F);
      case 2048:
        return const Color(0xFFEDC22E);
      default:
        return Colors.black87;
    }
  }
}

/* =========================
   OVERLAY (status)
========================= */

class _StatusOverlay extends StatelessWidget {
  final String title;
  final int mainScore;
  final int bestScore;
  final String primaryText;
  final VoidCallback primaryAction;
  final String? secondaryText;
  final VoidCallback? secondaryAction;

  const _StatusOverlay({
    required this.title,
    required this.mainScore,
    required this.bestScore,
    required this.primaryText,
    required this.primaryAction,
    this.secondaryText,
    this.secondaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.65),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Score: $mainScore',
              style: t.titleMedium!.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Best: $bestScore',
              style: t.bodyMedium!.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  onPressed: primaryAction,
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: Colors.white24,
                  ),
                  child: Text(primaryText, style: const TextStyle(color: Colors.white)),
                ),
                if (secondaryText != null && secondaryAction != null) ...[
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: secondaryAction,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white24),
                    ),
                    child: Text(secondaryText!, style: const TextStyle(color: Colors.white)),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
