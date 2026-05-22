// lib/viewmodel/game_2048_vm.dart

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Production-ready ViewModel for 2048 game.
/// - Keeps all game logic (no logic in view)
/// - Provides undo (bounded), persistence, scoring, game-over detection
/// - Methods/fields expected by the view:
///   - List<List<int>> board
///   - int score
///   - int bestScore
///   - bool isGameOver
///   - bool canUndo
///   - int moveCount
///   - int finalScore          // final score when game over
///   - bool hasWon             // whether 2048 tile exists
///   - void swipe(dynamic direction)
///   - void restart()
///   - void undo()
///   - Future<void> resetEverything()
class Game2048ViewModel extends ChangeNotifier {
  // Public state
  List<List<int>> board;
  int score;
  int bestScore;
  bool isGameOver;
  int moveCount;

  /// Final score when game ended; 0 otherwise.
  int finalScore;

  // Undo stack (bounded)
  final int _maxUndo;
  final List<_GameSnapshot> _undoStack = [];

  // Config
  final int boardSize;
  final Random _rnd;

  // Persistence keys
  static const String _kBoard = '2048_board';
  static const String _kScore = '2048_score';
  static const String _kBest = '2048_best';
  static const String _kMoveCount = '2048_moveCount';
  static const String _kUndo = '2048_undo';
  static const String _kConfig = '2048_config';

  // Internal flag while loading
  bool _isLoading = false;

  Game2048ViewModel({
    this.boardSize = 4,
    int seed = 0,
    int maxUndo = 3,
    bool loadPersistedState = true,
  })  : _maxUndo = maxUndo,
        _rnd = seed == 0 ? Random() : Random(seed),
        board = List.generate(4, (_) => List.filled(4, 0)),
        score = 0,
        bestScore = 0,
        isGameOver = false,
        moveCount = 0,
        finalScore = 0 {
    // initialize board with requested size
    board = List.generate(boardSize, (_) => List.filled(boardSize, 0));
    if (loadPersistedState) {
      _loadState();
    } else {
      restart(notify: false);
      notifyListeners();
    }
  }

  bool get canUndo => _undoStack.isNotEmpty;

  /// Whether the player reached the 2048 tile
  bool get hasWon => board.any((r) => r.contains(2048));

  /// Public API: swipe accepts a dynamic direction object (enum from view or string)
  void swipe(dynamic direction) {
    if (isGameOver || _isLoading) return;

    final dir = _parseDirection(direction);
    if (dir == null) return;

    // Save snapshot before move (for undo)
    _pushSnapshot();

    final moved = _applyMove(dir);

    if (moved) {
      _spawnRandom();
      moveCount += 1;

      // Update bestScore if needed
      if (score > bestScore) {
        bestScore = score;
      }

      // check game over after spawn
      isGameOver = !_canMove();

      if (isGameOver) {
        // record final score for UI overlay
        finalScore = score;
      } else {
        finalScore = 0;
      }

      // persist and notify
      _saveState();
      notifyListeners();
    } else {
      // If nothing changed, pop the snapshot we just pushed.
      if (_undoStack.isNotEmpty) {
        _undoStack.removeLast();
      }
    }
  }

  /// Restart the game. If notify==false, don't call notifyListeners() (used in init).
  void restart({bool notify = true}) {
    board = List.generate(boardSize, (_) => List.filled(boardSize, 0));
    score = 0;
    moveCount = 0;
    isGameOver = false;
    finalScore = 0;
    _undoStack.clear();
    // spawn two tiles to start
    _spawnRandom();
    _spawnRandom();

    // keep bestScore intact (history)
    _saveState();
    if (notify) notifyListeners();
  }

  /// Undo last move (bounded by _maxUndo)
  void undo() {
    if (!canUndo) return;
    final snapshot = _undoStack.removeLast();
    board = snapshot.board.map((r) => List<int>.from(r)).toList();
    score = snapshot.score;
    moveCount = snapshot.moveCount;
    isGameOver = false;
    finalScore = 0;
    _saveState();
    notifyListeners();
  }

  /// Hard reset clearing persisted state too
  Future<void> resetEverything() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kBoard);
    await prefs.remove(_kScore);
    await prefs.remove(_kBest);
    await prefs.remove(_kMoveCount);
    await prefs.remove(_kUndo);
    // leave config key in case the app wants to keep it; if not, remove it too.
    bestScore = 0;
    restart();
  }

  // -----------------------
  // Internal helpers
  // -----------------------

  /// Translate dynamic direction (enum from view or string) into internal enum.
  _Dir? _parseDirection(dynamic direction) {
    if (direction == null) return null;
    final s = direction.toString().toLowerCase();
    if (s.contains('left')) return _Dir.left;
    if (s.contains('right')) return _Dir.right;
    if (s.contains('up')) return _Dir.up;
    if (s.contains('down')) return _Dir.down;
    return null;
  }

  /// Save a snapshot for undo.
  void _pushSnapshot() {
    // Keep snapshot of board + score + moveCount
    final snap = _GameSnapshot(
      board: board.map((r) => List<int>.from(r)).toList(),
      score: score,
      moveCount: moveCount,
    );
    _undoStack.add(snap);
    if (_undoStack.length > _maxUndo) {
      _undoStack.removeAt(0);
    }
  }

  /// Apply move and return whether board changed.
  bool _applyMove(_Dir dir) {
    bool moved = false;
    int gained = 0;

    // For ease, transform board lines to lists then apply compress+merge
    if (dir == _Dir.left || dir == _Dir.right) {
      for (int r = 0; r < boardSize; r++) {
        final row = List<int>.from(board[r]);
        final transformed = dir == _Dir.left ? row : row.reversed.toList();
        final result = _compressAndMerge(transformed);
        final newRow = dir == _Dir.left ? result.line : result.line.reversed.toList();
        if (!_listEquals(board[r], newRow)) {
          moved = true;
          board[r] = List<int>.from(newRow);
        }
        gained += result.gained;
      }
    } else {
      // up/down operate on columns
      for (int c = 0; c < boardSize; c++) {
        final col = <int>[];
        for (int r = 0; r < boardSize; r++) col.add(board[r][c]);
        final transformed = dir == _Dir.up ? col : col.reversed.toList();
        final result = _compressAndMerge(transformed);
        final newCol = dir == _Dir.up ? result.line : result.line.reversed.toList();
        for (int r = 0; r < boardSize; r++) {
          if (board[r][c] != newCol[r]) {
            moved = true;
            board[r][c] = newCol[r];
          }
        }
        gained += result.gained;
      }
    }

    score += gained;
    return moved;
  }

  /// Compress then merge a single line (1D) leftwards.
  /// Returns new line (length boardSize) and gained score.
  _MergeResult _compressAndMerge(List<int> input) {
    // 1. remove zeros
    final list = input.where((v) => v != 0).toList();
    int gained = 0;

    // 2. merge once per tile
    final merged = <int>[];
    int i = 0;
    while (i < list.length) {
      if (i + 1 < list.length && list[i] == list[i + 1]) {
        final mergedVal = list[i] * 2;
        merged.add(mergedVal);
        gained += mergedVal;
        i += 2; // skip next
      } else {
        merged.add(list[i]);
        i += 1;
      }
    }

    // 3. pad with zeros to boardSize
    while (merged.length < boardSize) merged.add(0);

    return _MergeResult(line: merged, gained: gained);
  }

  /// Spawn a new tile (2 with 90% or 4 with 10%) at random empty cell.
  void _spawnRandom() {
    final empties = <_Cell>[];
    for (int r = 0; r < boardSize; r++) {
      for (int c = 0; c < boardSize; c++) {
        if (board[r][c] == 0) empties.add(_Cell(r, c));
      }
    }
    if (empties.isEmpty) return;
    final pick = empties[_rnd.nextInt(empties.length)];
    final value = _rnd.nextInt(100) < 10 ? 4 : 2;
    board[pick.r][pick.c] = value;
  }

  /// Check if there's any legal move left.
  bool _canMove() {
    // if any empty cell exists, can move
    for (final row in board) {
      if (row.contains(0)) return true;
    }
    // check horizontal merges
    for (int r = 0; r < boardSize; r++) {
      for (int c = 0; c < boardSize - 1; c++) {
        if (board[r][c] == board[r][c + 1]) return true;
      }
    }
    // check vertical merges
    for (int c = 0; c < boardSize; c++) {
      for (int r = 0; r < boardSize - 1; r++) {
        if (board[r][c] == board[r + 1][c]) return true;
      }
    }
    return false;
  }

  // -----------------------
  // Persistence (SharedPreferences)
  // -----------------------

  Future<void> _saveState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final boardJson = jsonEncode(board);
      await prefs.setString(_kBoard, boardJson);
      await prefs.setInt(_kScore, score);
      await prefs.setInt(_kBest, bestScore);
      await prefs.setInt(_kMoveCount, moveCount);
      // store undo stack as list of snapshots
      final undoJson = jsonEncode(_undoStack
          .map((s) => {'board': s.board, 'score': s.score, 'moveCount': s.moveCount})
          .toList());
      await prefs.setString(_kUndo, undoJson);

      // Optional config (boardSize etc.)
      final cfg = {'boardSize': boardSize, 'maxUndo': _maxUndo};
      await prefs.setString(_kConfig, jsonEncode(cfg));
    } catch (_) {
      // ignore persistence errors — VM still works in-memory
    }
  }

  Future<void> _loadState() async {
    _isLoading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey(_kBoard)) {
        // first start
        restart(notify: false);
        _isLoading = false;
        notifyListeners();
        return;
      }
      final boardJson = prefs.getString(_kBoard);
      if (boardJson != null) {
        final decoded = jsonDecode(boardJson) as List<dynamic>;
        final loadedBoard = decoded.map<List<int>>((r) => (r as List).map<int>((v) => v as int).toList()).toList();
        // if loaded board has different size, recreate
        if (loadedBoard.length == boardSize && loadedBoard.every((r) => r.length == boardSize)) {
          board = loadedBoard;
        } else {
          // fallback: restart with correct boardSize
          board = List.generate(boardSize, (_) => List.filled(boardSize, 0));
        }
      } else {
        board = List.generate(boardSize, (_) => List.filled(boardSize, 0));
      }
      score = prefs.getInt(_kScore) ?? 0;
      bestScore = prefs.getInt(_kBest) ?? 0;
      moveCount = prefs.getInt(_kMoveCount) ?? 0;

      // load undo stack
      final undoJson = prefs.getString(_kUndo);
      if (undoJson != null) {
        final decoded = jsonDecode(undoJson) as List<dynamic>;
        _undoStack.clear();
        for (final item in decoded) {
          final b = (item['board'] as List).map<List<int>>((r) => (r as List).map<int>((v) => v as int).toList()).toList();
          final s = item['score'] as int? ?? 0;
          final m = item['moveCount'] as int? ?? 0;
          _undoStack.add(_GameSnapshot(board: b, score: s, moveCount: m));
        }
        // keep only last _maxUndo items
        while (_undoStack.length > _maxUndo) {
          _undoStack.removeAt(0);
        }
      }

      isGameOver = !_canMove();
      finalScore = isGameOver ? score : 0;
    } catch (_) {
      // corrupted prefs — start fresh
      board = List.generate(boardSize, (_) => List.filled(boardSize, 0));
      score = 0;
      isGameOver = false;
      finalScore = 0;
      _undoStack.clear();
      _spawnRandom();
      _spawnRandom();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // utility for comparing lists
  bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) if (a[i] != b[i]) return false;
    return true;
  }
}

/// Internal enum for direction
enum _Dir { up, down, left, right }

/// Snapshot used for undo
class _GameSnapshot {
  final List<List<int>> board;
  final int score;
  final int moveCount;

  _GameSnapshot({
    required this.board,
    required this.score,
    required this.moveCount,
  });
}

/// Helper to return merged line + gained score
class _MergeResult {
  final List<int> line;
  final int gained;

  _MergeResult({required this.line, required this.gained});
}

/// Simple cell holder
class _Cell {
  final int r;
  final int c;
  _Cell(this.r, this.c);
}
