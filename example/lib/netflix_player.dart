import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vcore/vcore.dart';

class NetflixPlayer extends StatefulWidget {
  final String videoUrl;
  final String title;

  const NetflixPlayer({
    super.key,
    required this.videoUrl,
    required this.title,
  });

  @override
  State<NetflixPlayer> createState() => _NetflixPlayerState();
}

class _NetflixPlayerState extends State<NetflixPlayer> {
  final _vcore = Vcore();
  bool _isLoading = true;
  bool _isPlaying = false;
  bool _showControls = true;
  String _error = "";

  double _position = 0;
  double _duration = 1; // avoid division by zero
  
  Timer? _controlsTimer;
  Timer? _progressTimer;

  @override
  void initState() {
    super.initState();
    // Force Landscape for Netflix experience
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeRight,
      DeviceOrientation.landscapeLeft,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _initEngine();
  }

  Future<void> _initEngine() async {
    try {
      final success = await _vcore.initialize();
      if (success) {
        _vcore.play(widget.videoUrl);
        _startProgressTimer();
        _startHideControlsTimer();
        setState(() {
          _isLoading = false;
          _isPlaying = true;
        });
      } else {
        setState(() {
          _isLoading = false;
          _error = "Engine Initialization Failed";
        });
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _error = "Playback Error: $e";
      });
    }
  }

  void _startProgressTimer() {
    _progressTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (!mounted) return;
      if (_vcore.isInitialized && _isPlaying) {
        setState(() {
          _position = _vcore.position;
          var dur = _vcore.duration;
          if (dur > 0) _duration = dur;
        });
      }
    });
  }

  void _startHideControlsTimer() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startHideControlsTimer();
    }
  }

  void _togglePlayPause() {
    if (!_vcore.isInitialized) return;
    _vcore.togglePause();
    setState(() {
      _isPlaying = !_vcore.paused;
      _showControls = true; // Show controls when user interacts
    });
    _startHideControlsTimer();
  }

  void _seek(double percentage) {
    if (!_vcore.isInitialized) return;
    final seekPos = percentage * _duration;
    _vcore.seekTo(seekPos);
    setState(() {
      _position = seekPos;
    });
    _startHideControlsTimer();
  }

  @override
  void dispose() {
    _controlsTimer?.cancel();
    _progressTimer?.cancel();
    _vcore.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  String _formatDuration(double seconds) {
    int duration = seconds.toInt();
    int h = duration ~/ 3600;
    int m = (duration % 3600) ~/ 60;
    int s = duration % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _toggleControls,
        child: Stack(
          children: [
            // ============================================
            // 1. VIDEO LAYER (THE C++ ENGINE SURFACE)
            // ============================================
            Center(
              child: _vcore.isInitialized && _vcore.textureId != null
                  ? AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Texture(textureId: _vcore.textureId!),
                    )
                  : const SizedBox.shrink(),
            ),

            // ============================================
            // 2. LOADING OR ERROR LAYER
            // ============================================
            if (_isLoading)
              const Center(
                child: CircularProgressIndicator(
                  color: Colors.redAccent,
                  strokeWidth: 4,
                ),
              ),
            if (_error.isNotEmpty)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline,
                        color: Colors.white70, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      _error,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
              ),

            // ============================================
            // 3. NETFLIX UI CONTROLS LAYER
            // ============================================
            AnimatedOpacity(
              opacity: _showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 300),
              child: IgnorePointer(
                ignoring: !_showControls,
                child: Container(
                  color: Colors.black.withOpacity(0.5), // dim background
                  child: Column(
                    children: [
                      // TOP BAR: Back button and Title
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 24),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(0.8),
                              Colors.transparent,
                            ],
                          ),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back,
                                  color: Colors.white, size: 32),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                widget.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.subtitles_outlined,
                                  color: Colors.white, size: 32),
                              onPressed: _startHideControlsTimer,
                            ),
                            const SizedBox(width: 16),
                            IconButton(
                              icon: const Icon(Icons.settings,
                                  color: Colors.white, size: 32),
                              onPressed: _startHideControlsTimer,
                            ),
                          ],
                        ),
                      ),

                      const Spacer(),

                      // CENTER: Huge Play/Pause
                      GestureDetector(
                        onTap: _togglePlayPause,
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.4),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isPlaying ? Icons.pause : Icons.play_arrow,
                            color: Colors.white,
                            size: 64,
                          ),
                        ),
                      ),

                      const Spacer(),

                      // BOTTOM BAR: Seekbar, Time, and 10s skip
                      Container(
                        padding: const EdgeInsets.only(
                            left: 24, right: 24, bottom: 32, top: 16),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Colors.black.withOpacity(0.9),
                              Colors.transparent,
                            ],
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.replay_10,
                                      color: Colors.white, size: 36),
                                  onPressed: () {
                                    final newPos = (_position - 10)
                                        .clamp(0.0, _duration)
                                        .toDouble();
                                    _seek(newPos / _duration);
                                  },
                                ),
                                const SizedBox(width: 32),
                                IconButton(
                                  icon: const Icon(Icons.forward_10,
                                      color: Colors.white, size: 36),
                                  onPressed: () {
                                    final newPos = (_position + 10)
                                        .clamp(0.0, _duration)
                                        .toDouble();
                                    _seek(newPos / _duration);
                                  },
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Text(
                                  _formatDuration(_position),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderThemeData(
                                      trackHeight: 4.0,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 8.0),
                                      overlayShape: const RoundSliderOverlayShape(
                                          overlayRadius: 16.0),
                                      activeTrackColor: Colors.redAccent,
                                      inactiveTrackColor: Colors.grey[700],
                                      thumbColor: Colors.redAccent,
                                    ),
                                    child: Slider(
                                      value: (_position / _duration).clamp(0.0, 1.0),
                                      onChanged: (val) {
                                        _startHideControlsTimer();
                                        _seek(val);
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  _formatDuration(_duration),
                                  style: const TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
