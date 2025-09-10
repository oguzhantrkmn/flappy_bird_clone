import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const FlappyApp());
}

class FlappyApp extends StatelessWidget {
  const FlappyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flappy Bird',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: const GamePage(),
    );
  }
}

enum GameState { ready, running, gameOver }

class GamePage extends StatefulWidget {
  const GamePage({super.key});

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  GameState _state = GameState.ready;

  // World & entity properties
  double _screenWidth = 0;
  double _screenHeight = 0;
  final double _groundHeight = 100;

  // Bird
  final double _birdWidth = 40;
  final double _birdHeight = 40;
  late double _birdX;
  late double _birdY;
  double _birdVelocityY = 0;
  final double _gravity = 1600; // px/s^2
  final double _jumpVelocity = -520; // px/s

  // Pipes
  final List<_PipePair> _pipes = <_PipePair>[];
  final double _pipeWidth = 70;
  final double _pipeSpeed = 200; // px/s
  final double _pipeGapBase = 220; // başlangıçta daha geniş boşluk
  final double _pipeGapMin = 120; // minimum boşluk
  final double _pipeGapDecreasePerScore = 4; // her skor için daralma miktarı
  final double _spawnIntervalSeconds = 1.8;
  double _timeSinceLastSpawn = 0;

  // Random
  final Random _random = Random();

  // Score
  int _score = 0;
  int _bestScore = 0;

  // Particles
  final List<_Particle> _particles = <_Particle>[];

  // Parallax background
  final List<_Cloud> _clouds = <_Cloud>[];
  final List<_Hill> _hills = <_Hill>[];
  double _dayTime = 0; // seconds
  final double _dayPeriod = 30; // seconds per full day-night cycle

  // Screen shake & freeze
  double _shakeTimeRemaining = 0;
  final double _shakeDuration = 0.35;
  final double _shakeIntensity = 14; // px
  Offset _cameraShakeOffset = Offset.zero;
  double _freezeRemaining = 0; // seconds

  @override
  void initState() {
    super.initState();
    _ticker = Ticker(_onTick);
    _initParallax();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _resetGame(Size size) {
    _screenWidth = size.width;
    _screenHeight = size.height;
    _birdX = _screenWidth * 0.25 - _birdWidth / 2;
    _birdY = _screenHeight * 0.5 - _birdHeight / 2;
    _birdVelocityY = 0;
    _lastTick = Duration.zero;
    _pipes.clear();
    _timeSinceLastSpawn = 0;
    _score = 0;
  }

  void _startGame() {
    if (_state == GameState.running) return;
    _state = GameState.running;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  void _gameOver() {
    _state = GameState.gameOver;
    _ticker.stop();
    _bestScore = max(_bestScore, _score);
    setState(() {});
  }

  void _jump() {
    if (_state == GameState.ready) {
      _startGame();
    }
    if (_state != GameState.running) return;
    _birdVelocityY = _jumpVelocity;
    _spawnJumpBurst(Offset(_birdX + _birdWidth / 2, _birdY + _birdHeight / 2));
    HapticFeedback.lightImpact();
  }

  void _onTick(Duration elapsed) {
    // Compute delta time seconds
    final double dt;
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    } else {
      dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
    }

    // Freeze effect during impact
    if (_freezeRemaining > 0) {
      _freezeRemaining -= dt;
      setState(() {});
      return;
    }

    // Physics update - bird
    _birdVelocityY += _gravity * dt;
    _birdY += _birdVelocityY * dt;

    // Bounds and ground collision
    final double ceilingY = 0;
    final double floorY = _screenHeight - _groundHeight - _birdHeight;
    if (_birdY < ceilingY) {
      _birdY = ceilingY;
      _birdVelocityY = 0;
    }
    if (_birdY > floorY) {
      _birdY = floorY;
      _gameOver();
    }

    // Pipes update
    if (_state == GameState.running) {
      _timeSinceLastSpawn += dt;
      if (_timeSinceLastSpawn >= _spawnIntervalSeconds) {
        _timeSinceLastSpawn = 0;
        _spawnPipePair();
      }

      for (final _PipePair pipe in _pipes) {
        pipe.x -= _pipeSpeed * dt;
        if (!pipe.scored && pipe.x + _pipeWidth < _birdX) {
          pipe.scored = true;
          _score += 1;
          _spawnScoreBurst(
            Offset(_birdX + _birdWidth / 2, _birdY + _birdHeight / 2),
          );
          HapticFeedback.selectionClick();
        }
      }

      _pipes.removeWhere((p) => p.x + _pipeWidth < 0);

      // Dairesel kuş çarpışması
      final double birdRadius = _birdWidth / 2;
      final Offset birdCenter = Offset(
        _birdX + birdRadius,
        _birdY + birdRadius,
      );
      for (final _PipePair pipe in _pipes) {
        final double topPipeHeight = pipe.gapCenterY - pipe.gapHeight / 2;
        final double bottomPipeTop = pipe.gapCenterY + pipe.gapHeight / 2;

        // İnsan görseli karesel olmadığından efektif genişliği biraz daraltıyoruz
        final double effectivePipeWidth = _pipeWidth * 0.72;
        final double pipeCollisionX =
            pipe.x + (_pipeWidth - effectivePipeWidth) / 2;

        final Rect topRect = Rect.fromLTWH(
          pipeCollisionX,
          0,
          effectivePipeWidth,
          topPipeHeight,
        );
        final Rect bottomRect = Rect.fromLTWH(
          pipeCollisionX,
          bottomPipeTop,
          effectivePipeWidth,
          _screenHeight - _groundHeight - bottomPipeTop,
        );
        if (_circleIntersectsRect(birdCenter, birdRadius, topRect) ||
            _circleIntersectsRect(birdCenter, birdRadius, bottomRect)) {
          _spawnCrashBurst(birdCenter);
          _shakeTimeRemaining = _shakeDuration;
          _freezeRemaining = 0.1; // kısa duraklatma
          HapticFeedback.mediumImpact();
          _gameOver();
          break;
        }
      }
    }

    // Update particles
    for (final _Particle p in _particles) {
      p.life -= dt;
      p.position += p.velocity * dt;
      p.velocity += p.acceleration * dt;
    }
    _particles.removeWhere((p) => p.life <= 0);

    // Update parallax
    _dayTime = (_dayTime + dt) % _dayPeriod;
    _updateParallax(dt);

    // Update shake
    if (_shakeTimeRemaining > 0) {
      _shakeTimeRemaining -= dt;
      final double t = _shakeTimeRemaining / _shakeDuration;
      final double intensity = _shakeIntensity * t;
      _cameraShakeOffset = Offset(
        (Random().nextDouble() * 2 - 1) * intensity,
        (Random().nextDouble() * 2 - 1) * intensity,
      );
    } else {
      _cameraShakeOffset = Offset.zero;
    }

    setState(() {});
  }

  void _initParallax() {
    _clouds.clear();
    _hills.clear();
    for (int i = 0; i < 6; i++) {
      _clouds.add(
        _Cloud(
          x: _random.nextDouble() * (_screenWidth > 0 ? _screenWidth : 400),
          y: 40 + _random.nextDouble() * 160,
          speed: 12 + _random.nextDouble() * 18,
          size: 60 + _random.nextDouble() * 50,
        ),
      );
    }
    for (int i = 0; i < 4; i++) {
      _hills.add(
        _Hill(
          x: i * 220.0,
          width: 200 + _random.nextDouble() * 80,
          height: 60 + _random.nextDouble() * 40,
          speed: 24 + _random.nextDouble() * 16,
        ),
      );
    }
  }

  void _updateParallax(double dt) {
    for (final _Cloud c in _clouds) {
      c.x -= c.speed * dt;
      if (c.x + c.size < -20) {
        c.x = _screenWidth + 20;
        c.y = 40 + _random.nextDouble() * 160;
        c.size = 60 + _random.nextDouble() * 50;
        c.speed = 12 + _random.nextDouble() * 18;
      }
    }
    for (final _Hill h in _hills) {
      h.x -= h.speed * dt;
      if (h.x + h.width < -40) {
        h.x = _screenWidth + 40;
        h.width = 200 + _random.nextDouble() * 80;
        h.height = 60 + _random.nextDouble() * 40;
        h.speed = 24 + _random.nextDouble() * 16;
      }
    }
  }

  void _spawnJumpBurst(Offset origin) {
    for (int i = 0; i < 10; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 120 + _random.nextDouble() * 80;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 260),
          size: 4 + _random.nextDouble() * 3,
          life: 0.35 + _random.nextDouble() * 0.2,
          color: Colors.white,
        ),
      );
    }
  }

  void _spawnScoreBurst(Offset origin) {
    for (int i = 0; i < 8; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 80 + _random.nextDouble() * 60;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 200),
          size: 3 + _random.nextDouble() * 2,
          life: 0.4 + _random.nextDouble() * 0.2,
          color: Colors.yellowAccent,
        ),
      );
    }
  }

  void _spawnCrashBurst(Offset origin) {
    for (int i = 0; i < 18; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 180 + _random.nextDouble() * 140;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 380),
          size: 3 + _random.nextDouble() * 4,
          life: 0.6 + _random.nextDouble() * 0.3,
          color: Colors.orangeAccent,
        ),
      );
    }
  }

  Color _skyColor() {
    final double dayPhase = (_dayTime / _dayPeriod);
    const Color dayColor = Color(0xFF70C5CE);
    const Color nightColor = Color(0xFF0D3B66);
    return Color.lerp(
          dayColor,
          nightColor,
          ((sin(dayPhase * 2 * pi - pi / 2) + 1) / 2) * 0.6,
        ) ??
        dayColor;
  }

  double _currentGapHeight() {
    final double decreased = _pipeGapBase - _score * _pipeGapDecreasePerScore;
    return decreased < _pipeGapMin ? _pipeGapMin : decreased;
  }

  void _spawnPipePair() {
    final double minTopMargin = 60;
    final double minBottomMargin = 60;
    final double playableHeight = _screenHeight - _groundHeight;
    final double gap = _currentGapHeight();
    final double minCenter = minTopMargin + gap / 2;
    final double maxCenter = playableHeight - minBottomMargin - gap / 2;
    final double center =
        (_random.nextDouble() * (maxCenter - minCenter)) + minCenter;
    _pipes.add(_PipePair(x: _screenWidth, gapCenterY: center, gapHeight: gap));
  }

  bool _circleIntersectsRect(Offset center, double radius, Rect rect) {
    final double nearestX = center.dx.clamp(rect.left, rect.right);
    final double nearestY = center.dy.clamp(rect.top, rect.bottom);
    final double dx = center.dx - nearestX;
    final double dy = center.dy - nearestY;
    return (dx * dx + dy * dy) <= radius * radius;
  }






  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_screenWidth == 0 || _screenHeight == 0) {
          // First build: initialize world
          _resetGame(Size(constraints.maxWidth, constraints.maxHeight));
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_state == GameState.gameOver) {
              _state = GameState.ready;
              _resetGame(Size(_screenWidth, _screenHeight));
              setState(() {});
              return;
            }
            _jump();
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF70C5CE),
            body: Stack(
              children: [
                // Parallax sky & background
                Positioned.fill(child: Container(color: _skyColor())),

                // Far hills
                for (final _Hill hill in _hills)
                  Positioned(
                    left: hill.x + _cameraShakeOffset.dx * 0.2,
                    bottom: _groundHeight - 20 + _cameraShakeOffset.dy * 0.2,
                    width: hill.width,
                    height: hill.height,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.green.shade700.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(hill.height),
                      ),
                    ),
                  ),

                // Clouds
                for (final _Cloud cloud in _clouds)
                  Positioned(
                    left: cloud.x + _cameraShakeOffset.dx * 0.1,
                    top: cloud.y + _cameraShakeOffset.dy * 0.1,
                    width: cloud.size,
                    height: cloud.size * 0.6,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.9),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),

                // Bird
                Positioned(
                  left: _birdX + _cameraShakeOffset.dx,
                  top: _birdY + _cameraShakeOffset.dy,
                  width: _birdWidth,
                  height: _birdHeight,
                  child: Image.asset(
                    'assets/images/bird.png',
                    fit: BoxFit.cover,
                    errorBuilder:
                        (context, error, stack) => Container(
                          decoration: BoxDecoration(
                            color: Colors.yellow.shade600,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                  ),
                ),

                // Pipes
                for (final _PipePair pipe in _pipes) ...[
                  // Top pipe (rotated 180°)
                  Positioned(
                    left: pipe.x + _cameraShakeOffset.dx,
                    top: 0 + _cameraShakeOffset.dy,
                    width: _pipeWidth,
                    height: pipe.gapCenterY - pipe.gapHeight / 2,
                    child: Transform.rotate(
                      angle: pi,
                      child: Image.asset(
                        'assets/images/pipe.png',
                        fit: BoxFit.fill,
                        errorBuilder:
                            (context, error, stack) =>
                                Container(color: const Color(0xFF6DBD45)),
                      ),
                    ),
                  ),
                  // Bottom pipe (normal)
                  Positioned(
                    left: pipe.x + _cameraShakeOffset.dx,
                    top:
                        pipe.gapCenterY +
                        pipe.gapHeight / 2 +
                        _cameraShakeOffset.dy,
                    width: _pipeWidth,
                    height:
                        _screenHeight -
                        _groundHeight -
                        (pipe.gapCenterY + pipe.gapHeight / 2),
                    child: Image.asset(
                      'assets/images/pipe.png',
                      fit: BoxFit.fill,
                      errorBuilder:
                          (context, error, stack) =>
                              Container(color: const Color(0xFF6DBD45)),
                    ),
                  ),
                ],

                // Ground
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: _groundHeight,
                  child: Container(color: const Color(0xFF8B5A2B)),
                ),

                // Grass overlay on ground
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: _groundHeight - 18,
                  height: 18,
                  child: Container(color: const Color(0xFF6DBD45)),
                ),

                // Particles
                ..._particles.map(
                  (p) => Positioned(
                    left: p.position.dx - p.size / 2 + _cameraShakeOffset.dx,
                    top: p.position.dy - p.size / 2 + _cameraShakeOffset.dy,
                    width: p.size,
                    height: p.size,
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.color.withOpacity(p.life / p.initialLife),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),

                // Overlays
                if (_state == GameState.ready)
                  Center(
                    child: _OverlayCard(
                      title: 'Flappy Bird',
                      subtitle: 'Başlamak için dokun',
                    ),
                  ),
                if (_state == GameState.gameOver)
                  Center(
                    child: _OverlayCard(
                      title: 'Oyun Bitti',
                      subtitle:
                          'Skor: $_score  •  En İyi: $_bestScore\nTekrar oynamak için dokun',
                    ),
                  ),

                // Scoreboard (top-center)
                if (_state != GameState.gameOver)
                  Positioned(
                    top: 36,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '$_score',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            shadows: [
                              Shadow(
                                offset: Offset(0, 1),
                                blurRadius: 2,
                                color: Colors.black54,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OverlayCard extends StatelessWidget {
  final String title;
  final String subtitle;
  const _OverlayCard({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.9),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 16, color: Colors.black54),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _PipePair {
  double x;
  double gapCenterY;
  double gapHeight;
  bool scored = false;
  _PipePair({
    required this.x,
    required this.gapCenterY,
    required this.gapHeight,
  });
}

class _Particle {
  Offset position;
  Offset velocity;
  Offset acceleration;
  double size;
  double life; // seconds remaining
  final double initialLife;
  final Color color;
  _Particle({
    required this.position,
    required this.velocity,
    required this.acceleration,
    required this.size,
    required this.life,
    required this.color,
  }) : initialLife = life;
}

class _Cloud {
  double x;
  double y;
  double speed;
  double size;
  _Cloud({
    required this.x,
    required this.y,
    required this.speed,
    required this.size,
  });
}

class _Hill {
  double x;
  double width;
  double height;
  double speed;
  _Hill({
    required this.x,
    required this.width,
    required this.height,
    required this.speed,
  });
}

extension on _GamePageState {
  void _initParallax() {
    _clouds.clear();
    _hills.clear();
    for (int i = 0; i < 6; i++) {
      _clouds.add(
        _Cloud(
          x: _random.nextDouble() * (_screenWidth > 0 ? _screenWidth : 400),
          y: 40 + _random.nextDouble() * 160,
          speed: 12 + _random.nextDouble() * 18,
          size: 60 + _random.nextDouble() * 50,
        ),
      );
    }
    for (int i = 0; i < 4; i++) {
      _hills.add(
        _Hill(
          x: i * 220.0,
          width: 200 + _random.nextDouble() * 80,
          height: 60 + _random.nextDouble() * 40,
          speed: 24 + _random.nextDouble() * 16,
        ),
      );
    }
  }

  void _updateParallax(double dt) {
    for (final _Cloud c in _clouds) {
      c.x -= c.speed * dt;
      if (c.x + c.size < -20) {
        c.x = _screenWidth + 20;
        c.y = 40 + _random.nextDouble() * 160;
        c.size = 60 + _random.nextDouble() * 50;
        c.speed = 12 + _random.nextDouble() * 18;
      }
    }
    for (final _Hill h in _hills) {
      h.x -= h.speed * dt;
      if (h.x + h.width < -40) {
        h.x = _screenWidth + 40;
        h.width = 200 + _random.nextDouble() * 80;
        h.height = 60 + _random.nextDouble() * 40;
        h.speed = 24 + _random.nextDouble() * 16;
      }
    }
  }

  void _spawnJumpBurst(Offset origin) {
    for (int i = 0; i < 10; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 120 + _random.nextDouble() * 80;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 260),
          size: 4 + _random.nextDouble() * 3,
          life: 0.35 + _random.nextDouble() * 0.2,
          color: Colors.white,
        ),
      );
    }
  }

  void _spawnScoreBurst(Offset origin) {
    for (int i = 0; i < 8; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 80 + _random.nextDouble() * 60;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 200),
          size: 3 + _random.nextDouble() * 2,
          life: 0.4 + _random.nextDouble() * 0.2,
          color: Colors.yellowAccent,
        ),
      );
    }
  }

  void _spawnCrashBurst(Offset origin) {
    for (int i = 0; i < 18; i++) {
      final double angle = _random.nextDouble() * 2 * pi;
      final double speed = 180 + _random.nextDouble() * 140;
      _particles.add(
        _Particle(
          position: origin,
          velocity: Offset(cos(angle), sin(angle)) * speed,
          acceleration: const Offset(0, 380),
          size: 3 + _random.nextDouble() * 4,
          life: 0.6 + _random.nextDouble() * 0.3,
          color: Colors.orangeAccent,
        ),
      );
    }
  }
}
