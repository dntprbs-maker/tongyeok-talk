import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MovableChatSwitcher extends StatefulWidget {
  const MovableChatSwitcher({super.key, required this.child});

  final Widget child;

  @override
  State<MovableChatSwitcher> createState() => _MovableChatSwitcherState();
}

class _MovableChatSwitcherState extends State<MovableChatSwitcher> {
  static const _storageKey = 'tongyeok.qa.switcherPosition';
  final _rowKey = GlobalKey();
  FractionalOffset _position = const FractionalOffset(1, .78);
  bool _dragged = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final values = prefs.getStringList(_storageKey);
    if (!mounted || _dragged || values == null || values.length != 2) return;
    final x = double.tryParse(values[0]);
    final y = double.tryParse(values[1]);
    if (x == null || y == null || !x.isFinite || !y.isFinite) return;
    setState(() => _position = FractionalOffset(x.clamp(0, 1), y.clamp(0, 1)));
  }

  void _move(Offset delta, Size area) {
    final size = _rowKey.currentContext?.size;
    if (size == null) return;
    double adjusted(double position, double shift, double available) =>
        available > 0 ? (position + shift / available).clamp(0, 1) : position;
    setState(
      () =>
          _position = FractionalOffset(
            adjusted(_position.dx, delta.dx, area.width - size.width),
            adjusted(_position.dy, delta.dy, area.height - size.height),
          ),
    );
  }

  Future<void> _save(FractionalOffset position) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_storageKey, [
      position.dx.toString(),
      position.dy.toString(),
    ]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, bounds) => Align(
          alignment: _position,
          child: Row(
            key: _rowKey,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => _dragged = true,
                onPanUpdate: (event) => _move(event.delta, bounds.biggest),
                onPanEnd: (_) => unawaited(_save(_position)),
                child: Material(
                  elevation: 2,
                  color: Theme.of(context).colorScheme.surface,
                  shape: const StadiumBorder(),
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Icons.drag_indicator, size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(child: widget.child),
            ],
          ),
        ),
  );
}
