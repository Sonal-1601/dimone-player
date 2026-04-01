import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vcore/vcore.dart';

class TvPlayerExample extends StatefulWidget {
  const TvPlayerExample({super.key});

  @override
  State<TvPlayerExample> createState() => _TvPlayerExampleState();
}

class _TvPlayerExampleState extends State<TvPlayerExample> {
  static const String _tvStreamUrl =
      'https://vz-49879572-351.b-cdn.net/d9df4166-ef8f-4bf1-997d-f1cb527cc2dc/playlist.m3u8';

  final Vcore _vcore = Vcore();
  final FocusNode _focusNode = FocusNode(debugLabel: 'tv-player-focus');

  Timer? _progressTimer;
  Timer? _overlayTimer;

  static const List<({String label, String bitrate})> _qualityPresets = [
    (label: 'Auto', bitrate: 'no'),
    (label: '1080p', bitrate: '8000000'),
    (label: '720p', bitrate: '5000000'),
    (label: '480p', bitrate: '2500000'),
  ];

  bool _isLoading = true;
  bool _showOverlay = true;
  bool _isPaused = false;
  int _qualityIndex = 0;
  String _status = 'Initializing TV player...';
  double _position = 0;
  double _duration = 1;

  @override
  void initState() {
    super.initState();
    _enterTvMode();
    _initializePlayer();
  }

  void _enterTvMode() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _initializePlayer() async {
    try {
      final ready = await _vcore.initialize();
      if (!ready) {
        setState(() {
          _isLoading = false;
          _status = 'Failed to initialize vcore.';
        });
        return;
      }

      _vcore.play(_tvStreamUrl);
      _startProgressTimer();
      _showOverlayForAWhile();

      setState(() {
        _isLoading = false;
        _status = 'Playing Bunny CDN stream';
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.requestFocus();
        }
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _status = 'Playback error: $e';
      });
    }
  }

  void _startProgressTimer() {
    _progressTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted || !_vcore.isInitialized) return;
      final current = _vcore.position;
      final total = _vcore.duration;
      if (total > 0) {
        setState(() {
          _position = current;
          _duration = total;
          _isPaused = _vcore.paused;
        });
      }
    });
  }

  void _showOverlayForAWhile() {
    _overlayTimer?.cancel();
    setState(() => _showOverlay = true);
    _overlayTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_isPaused) {
        setState(() => _showOverlay = false);
      }
    });
  }

  void _togglePause() {
    if (!_vcore.isInitialized) return;
    _vcore.togglePause();
    setState(() {
      _isPaused = _vcore.paused;
      _status = _isPaused ? 'Paused' : 'Playing';
    });
    _showOverlayForAWhile();
  }

  void _seekRelative(double seconds) {
    if (!_vcore.isInitialized) return;
    final target = (_position + seconds).clamp(0.0, _duration).toDouble();
    _vcore.seekTo(target);
    setState(() {
      _position = target;
      _status = 'Seek: ${_formatTime(_position)}';
    });
    _showOverlayForAWhile();
  }

  Future<void> _applyQualityByIndex(int newIndex) async {
    if (!_vcore.isInitialized) return;
    if (newIndex < 0 || newIndex >= _qualityPresets.length) return;
    if (newIndex == _qualityIndex) return;

    final previousPosition = _position;
    final preset = _qualityPresets[newIndex];

    // mpv reads hls-bitrate while loading; reload stream after option update.
    _vcore.setPlayerOption('hls-bitrate', preset.bitrate);
    _vcore.play(_tvStreamUrl);

    // Small delayed seek to recover playback position after reload.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _vcore.isInitialized) {
        _vcore.seekTo(previousPosition);
      }
    });

    setState(() {
      _qualityIndex = newIndex;
      _status = 'Quality: ${preset.label}';
    });
    _showOverlayForAWhile();
  }

  void _cycleQuality(int direction) {
    var next = _qualityIndex + direction;
    if (next < 0) next = _qualityPresets.length - 1;
    if (next >= _qualityPresets.length) next = 0;
    _applyQualityByIndex(next);
  }

  KeyEventResult _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.select ||
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.space) {
      _togglePause();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _seekRelative(10);
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _cycleQuality(-1);
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _cycleQuality(1);
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.goBack ||
        event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _overlayTimer?.cancel();
    _focusNode.dispose();
    _vcore.dispose();

    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  String _formatTime(double seconds) {
    final total = seconds.toInt();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final progress = _duration <= 0 ? 0.0 : (_position / _duration).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        focusNode: _focusNode,
        onKeyEvent: (_, event) => _onKeyEvent(event),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePause,
          onDoubleTap: () => _seekRelative(10),
          child: Stack(
            children: [
              Center(
                child: _vcore.isInitialized && _vcore.textureId != null
                    ? AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Texture(textureId: _vcore.textureId!),
                      )
                    : const SizedBox.shrink(),
              ),
              if (_isLoading)
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              if (_showOverlay)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.38),
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'VCore TV Player',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _status,
                          style: const TextStyle(color: Colors.white70, fontSize: 16),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: List<Widget>.generate(_qualityPresets.length, (index) {
                            final selected = index == _qualityIndex;
                            return ChoiceChip(
                              selected: selected,
                              label: Text(_qualityPresets[index].label),
                              onSelected: (_) => _applyQualityByIndex(index),
                              selectedColor: Colors.redAccent,
                              backgroundColor: Colors.white12,
                              labelStyle: TextStyle(
                                color: selected ? Colors.white : Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            );
                          }),
                        ),
                        const Spacer(),
                        LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          color: Colors.redAccent,
                          backgroundColor: Colors.white24,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              _formatTime(_position),
                              style: const TextStyle(color: Colors.white),
                            ),
                            const Spacer(),
                            Text(
                              _formatTime(_duration),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Remote: OK/Enter Play-Pause   Left/Right Seek 10s   Up/Down Change Quality   Back Exit',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
