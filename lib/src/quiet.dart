// A screen out of sight does not need to follow every change in the app at
// once: on a simple phone, rebuilding four screens for each change is what
// makes the app feel heavy. A screen out of sight remembers that something
// changed and catches up the moment it is about to be shown.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'model.dart';

/// Tells the screen below whether it is out of sight.
class OutOfSight extends InheritedWidget {
  const OutOfSight({super.key, required this.hidden, required super.child});
  final ValueListenable<bool> hidden;

  static ValueListenable<bool>? of(BuildContext context) => context.getInheritedWidgetOfExactType<OutOfSight>()?.hidden;

  @override
  bool updateShouldNotify(OutOfSight old) => old.hidden != hidden;
}

/// Builds with the app's state, like a ListenableBuilder on the model, but
/// while its screen is out of sight it waits and builds once when shown.
class ModelBuilder extends StatefulWidget {
  const ModelBuilder({super.key, this.also, required this.builder});

  /// More to listen to besides the model.
  final Listenable? also;
  final WidgetBuilder builder;

  @override
  State<ModelBuilder> createState() => _ModelBuilderState();
}

class _ModelBuilderState extends State<ModelBuilder> {
  late Listenable _source;
  ValueListenable<bool>? _hidden;
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _source = widget.also == null ? model : Listenable.merge([model, widget.also]);
    _source.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final h = OutOfSight.of(context);
    if (!identical(h, _hidden)) {
      _hidden?.removeListener(_shown);
      _hidden = h;
      _hidden?.addListener(_shown);
    }
  }

  @override
  void didUpdateWidget(ModelBuilder old) {
    super.didUpdateWidget(old);
    if (old.also != widget.also) {
      _source.removeListener(_changed);
      _source = widget.also == null ? model : Listenable.merge([model, widget.also]);
      _source.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    _hidden?.removeListener(_shown);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_hidden?.value ?? false) {
      _pending = true;
    } else {
      setState(() {});
    }
  }

  void _shown() {
    if (!mounted || (_hidden?.value ?? false) || !_pending) return;
    _pending = false;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
