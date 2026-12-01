import 'dart:math';
import 'package:flutter/material.dart';
import '../content/curriculum.dart';
import '../models.dart';
import '../store.dart';
import 'island_video_background.dart';

const List<String> kStageNames = ['基础', '提高', '挑战'];

/// 底图（竖版 1080x1920）
const String kIslandArt = 'assets/island_art.jpg';
const Size kIslandArtSize = Size(1080, 1920);

/// 会动的底图（10 秒无缝循环：正放 + 倒放）
const String kIslandVideo = 'assets/island_loop.mp4';

/// 10 级台阶在底图上的位置（归一化坐标，从山脚到山顶）
const List<Offset> kLevelSpots = [
  Offset(0.660, 0.930), // 沙滩上的石板路
  Offset(0.598, 0.862), // 石路转弯
  Offset(0.545, 0.800), // 石路中段
  Offset(0.515, 0.730), // 第一段石阶口
  Offset(0.505, 0.663), // 石阶上平台
  Offset(0.560, 0.625), // 右侧石台
  Offset(0.380, 0.573), // 左侧石台（绕过去）
  Offset(0.648, 0.484), // 右中石台
  Offset(0.470, 0.430), // 左侧上层石阶
  Offset(0.510, 0.372), // 灯塔前的平台
];

/// 一关 = 一个课时的一个阶段（基础 / 提高 / 挑战）
class MapLevel {
  final Lesson lesson;
  final int stage;
  final String key;
  final int index;
  final int stars;
  final bool unlocked;
  final bool current;

  /// 屏幕上的位置与直径（像素）
  final double x;
  final double y;
  final double px;

  const MapLevel({
    required this.lesson,
    required this.stage,
    required this.key,
    required this.index,
    required this.stars,
    required this.unlocked,
    required this.current,
    this.x = 0,
    this.y = 0,
    this.px = 1,
  });

  MapLevel asCurrent() => MapLevel(
        lesson: lesson,
        stage: stage,
        key: key,
        index: index,
        stars: stars,
        unlocked: unlocked,
        current: true,
        x: x,
        y: y,
        px: px,
      );
}

/// 底图用 BoxFit.cover 铺满时，图片实际占的矩形
Rect coverRect(Size box, Size image) {
  final scale = max(box.width / image.width, box.height / image.height);
  return Rect.fromCenter(
    center: Offset(box.width / 2, box.height / 2),
    width: image.width * scale,
    height: image.height * scale,
  );
}

/// 首页地图：会转的黏土岛 + 一级一级往上爬的关卡圆盘
///
/// 交互：
///  - 左右拖：整个岛做透视旋转（±25°）
///  - 上下拖：一次爬一级台阶，圆盘顺着台阶往上挪，没有翻页
///  - 点圆盘：进关
class IslandMap extends StatefulWidget {
  final ProgressStore store;
  final void Function(MapLevel) onStartLevel;
  final VoidCallback onPetHouseTap;
  final double bottomInset;

  const IslandMap({
    super.key,
    required this.store,
    required this.onStartLevel,
    required this.onPetHouseTap,
    this.bottomInset = 16,
  });

  @override
  State<IslandMap> createState() => _IslandMapState();
}

class _IslandMapState extends State<IslandMap> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  /// 当前关往上跳一格时弹一下
  late final AnimationController _popCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  /// 爬一级台阶的动画
  late final AnimationController _climbCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );

  /// 最下面那级台阶上放第几关（-1 = 还没定位）
  int _start = -1;
  int _prevStart = -1;

  /// 岛的转向（左右拖）
  double _rotY = 0;

  /// 上次看到的当前关（用来判断要不要重新对准台阶）
  int _lastCur = -1;

  /// 竖直拖动累计，每过一格就爬一级
  double _dragAccum = 0;

  static const double _stepPx = 62;

  @override
  void dispose() {
    _pulse.dispose();
    _climbCtrl.dispose();
    super.dispose();
  }

  /// 所有关卡按顺序（与题库顺序一致）
  List<MapLevel> _orderedLevels() {
    final out = <MapLevel>[];
    var idx = 0;
    int? curIdx;
    for (final u in units) {
      for (final l in u.lessons) {
        for (var st = 0; st < 3; st++) {
          final stars = widget.store.stageStars(l.id, st);
          final unlocked = widget.store.levelUnlocked(orderedLevelKeys, idx);
          if (curIdx == null && unlocked && stars == 0) curIdx = idx;
          out.add(MapLevel(
            lesson: l,
            stage: st,
            key: l.id + ':s' + st.toString(),
            index: idx,
            stars: stars,
            unlocked: unlocked,
            current: false,
          ));
          idx++;
        }
      }
    }
    if (curIdx != null) out[curIdx] = out[curIdx].asCurrent();
    return out;
  }

  /// 第 i 级台阶的归一化位置（越界时按台阶方向外推，方便动画滑进滑出）
  Offset _spotAt(int i) {
    final n = kLevelSpots.length;
    if (i >= 0 && i < n) return kLevelSpots[i];
    if (i < 0) {
      final d = kLevelSpots[1] - kLevelSpots[0];
      return kLevelSpots[0] + d * i.toDouble();
    }
    final d = kLevelSpots[n - 1] - kLevelSpots[n - 2];
    return kLevelSpots[n - 1] + d * (i - n + 1).toDouble();
  }

  /// 让当前关留在台阶上（关卡推进后自动爬上去）
  void _ensureVisible(int curIdx, int count) {
    final n = kLevelSpots.length;
    final want = (curIdx - (n - 4)).clamp(0, max(0, count - n)).toInt();
    if (_start < 0) {
      _start = want;
      _prevStart = want;
      _lastCur = curIdx;
      return;
    }
    // 只有"当前关"变了才动，免得手动爬台阶被拽回去
    if (_lastCur == curIdx) return;
    _lastCur = curIdx;

    final slot = curIdx - _start;
    if (slot >= 0 && slot <= n - 1) {
      // 还在台阶上：橙色光点往上跳一格
      _popCtrl.forward(from: 0);
    }
    if (slot < 0 || slot > n - 1) {
      // 爬出视野了：整片台阶往下滑一级，让当前关落在最上面那一级
      final next = (curIdx - (n - 1)).clamp(0, max(0, count - n)).toInt();
      if (next != _start) {
        _prevStart = _start;
        _start = next;
        _climbCtrl.forward(from: 0);
      }
    }
  }

  void _goStep(int delta, int count) {
    final n = kLevelSpots.length;
    if (_start < 0) return;
    final next = (_start + delta).clamp(0, max(0, count - n)).toInt();
    if (next == _start) return;
    setState(() {
      _prevStart = _start;
      _start = next;
    });
    _climbCtrl.forward(from: 0);
  }

  /// 每一帧上圆盘的实际位置（绘制和点击共用）
  List<_Spot> _layout(List<MapLevel> all, Size size, Rect art, double radius) {
    final n = kLevelSpots.length;
    final t = Curves.easeOutCubic.transform(_climbCtrl.value);
    final prev = _prevStart < 0 ? _start : _prevStart;
    final lo = min(prev, _start);
    final hi = max(prev, _start) + n - 1;

    // 岛转起来时，台阶上的圆盘跟着往里收一点，避免和底图脱节
    final cx = size.width / 2;
    final pull = (1 - cos(_rotY)) * 0.95;

    final out = <_Spot>[];
    for (var l = lo; l <= hi; l++) {
      if (l < 0 || l >= all.length) continue;
      final a = l - prev;
      final b = l - _start;
      final inA = a >= 0 && a <= n - 1;
      final inB = b >= 0 && b <= n - 1;
      if (!inA && !inB) continue;

      final p = Offset.lerp(_spotAt(a), _spotAt(b), t)!;
      final vis = (inA ? 1.0 : 0.0) * (1 - t) + (inB ? 1.0 : 0.0) * t;

      var at = Offset(art.left + p.dx * art.width, art.top + p.dy * art.height);
      if (pull > 0.001) {
        at = Offset(at.dx - (at.dx - cx) * pull, at.dy);
      }
      out.add(_Spot(
        level: all[l],
        at: at,
        r: radius,
        opacity: vis,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final art = coverRect(size, kIslandArtSize);

      final all = _orderedLevels();
      final count = all.length;
      var curIdx = all.indexWhere((l) => l.current);
      if (curIdx < 0) curIdx = 0;
      _ensureVisible(curIdx, count);

      final radius = max(14.0, art.width * 0.035);
      final curLevel = all[curIdx];
      final unit = unitOfLesson(curLevel.lesson.id);
      final unitLevels = all
          .where((l) => unit?.lessons.any((x) => x.id == l.lesson.id) ?? false);
      final unitDone = unitLevels.where((l) => l.stars > 0).length;

      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // 底图：左后拖会做透视旋转
          Positioned.fill(
            child: IgnorePointer(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(_rotY)
                  ..scaleByDouble(1.35, 1.35, 1.0, 1.0),
                child: const IslandVideoBackground(
                  videoAsset: kIslandVideo,
                  posterAsset: kIslandArt,
                ),
              ),
            ),
          ),
          // 圆盘
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_pulse, _climbCtrl, _popCtrl]),
                builder: (context, _) {
                  final spots = _layout(all, size, art, radius);
                  return CustomPaint(
                    painter: _SpotPainter(spots, _pulse.value, _popCtrl.value),
                  );
                },
              ),
            ),
          ),
          // 手势：左右转岛 / 上下爬台阶 / 点圆盘
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (d) {
                setState(() {
                  _rotY = (_rotY + d.delta.dx * 0.006).clamp(-0.44, 0.44);
                });
              },
              onVerticalDragUpdate: (d) {
                _dragAccum += d.delta.dy;
                while (_dragAccum <= -_stepPx) {
                  _dragAccum += _stepPx;
                  _goStep(1, count);
                }
                while (_dragAccum >= _stepPx) {
                  _dragAccum -= _stepPx;
                  _goStep(-1, count);
                }
              },
              onTapUp: (d) {
                final spots = _layout(all, size, art, radius);
                _Spot? best;
                var bestD = 1e9;
                for (final s in spots) {
                  if (s.opacity < 0.4) continue;
                  final dd = (s.at - d.localPosition).distance;
                  if (dd < s.r * 1.9 && dd < bestD) {
                    bestD = dd;
                    best = s;
                  }
                }
                if (best != null) widget.onStartLevel(_levelOf(best));
              },
            ),
          ),
          // 每个圆盘的独立热区（跟着爬台阶动画一起挪，给测试和辅助功能用）
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _climbCtrl,
                builder: (context, _) {
                  final spots = _layout(all, size, art, radius);
                  return Stack(
                    children: [
                      for (final s in spots)
                        if (s.opacity > 0.5)
                          Positioned(
                            key: ValueKey('lvl-' + s.level.index.toString()),
                            left: s.at.dx - s.r,
                            top: s.at.dy - s.r,
                            width: s.r * 2,
                            height: s.r * 2,
                            child: const SizedBox.expand(),
                          ),
                    ],
                  );
                },
              ),
            ),
          ),
          // 左上：当前单元
          Positioned(
            left: 12,
            top: 10,
            child: _pill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(unit?.emoji ?? '🏝', style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 5),
                  Text(
                    unit?.title ?? '闯关岛',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF3F3A34),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$unitDone/${unitLevels.length}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF8A8078),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 右上：当前关 + 一级一级往上/下
          Positioned(
            right: 12,
            top: 10,
            child: _pill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '第 ${curIdx + 1} / $count 关',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF3F3A34),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _stepButton(
                    key: const ValueKey('step-up'),
                    text: '▲',
                    onTap: () => _goStep(1, count),
                  ),
                  _stepButton(
                    key: const ValueKey('step-down'),
                    text: '▼',
                    onTap: () => _goStep(-1, count),
                  ),
                ],
              ),
            ),
          ),
          // 右下：把岛转回正面
          Positioned(
            right: 12,
            bottom: widget.bottomInset + 70,
            child: GestureDetector(
              key: const ValueKey('rot-reset'),
              onTap: () => setState(() => _rotY = 0),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.86),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Center(
                  child: Text(
                    '↺',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF6B6259),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 底部提示
          Positioned(
            left: 0,
            right: 0,
            bottom: widget.bottomInset,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: Colors.black.withValues(alpha: 0.28),
                  ),
                  child: const Text(
                    '左右滑转岛 · 上下滑爬台阶',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  MapLevel _levelOf(_Spot s) => MapLevel(
        lesson: s.level.lesson,
        stage: s.level.stage,
        key: s.level.key,
        index: s.level.index,
        stars: s.level.stars,
        unlocked: s.level.unlocked,
        current: s.level.current,
        x: s.at.dx,
        y: s.at.dy,
        px: s.r * 2,
      );

  Widget _pill({required Widget child}) => Container(
        padding: const EdgeInsets.fromLTRB(11, 6, 9, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: Colors.white.withValues(alpha: 0.92),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: child,
      );

  Widget _stepButton({
    required Key key,
    required String text,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        margin: const EdgeInsets.only(left: 3),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFFFFB347),
        ),
        child: Center(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _Spot {
  final MapLevel level;
  final Offset at;
  final double r;
  final double opacity;
  const _Spot({
    required this.level,
    required this.at,
    required this.r,
    this.opacity = 1,
  });
}

/// 画圆盘：锁=灰、已过=绿、当前=橙 + 呼吸光
class _SpotPainter extends CustomPainter {
  final List<_Spot> spots;
  final double pulse;
  final double pop;
  const _SpotPainter(this.spots, this.pulse, this.pop);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in spots) {
      if (s.opacity < 0.02) continue;
      final l = s.level;
      final done = l.stars > 0;
      final locked = !l.unlocked;

      final base = locked
          ? const Color(0xFFB9BEC6)
          : (done ? const Color(0xFF74CE5F) : const Color(0xFFFFB13D));

      final opacity = s.opacity.clamp(0.0, 1.0);
      final r = s.r;

      // 当前关往上跳一格时弹一下
      final bump = 1 + 0.30 * sin(pi * pop);

      if (l.current) {
        final k = (0.88 + 0.12 * pulse) * bump;
        canvas.drawCircle(
          s.at,
          r * 2.15 * k,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFFFD08A).withValues(alpha: 0.60 * opacity),
                const Color(0xFFFFD08A).withValues(alpha: 0.0),
              ],
            ).createShader(Rect.fromCircle(center: s.at, radius: r * 2.15 * k)),
        );
      }

      // 投影
      canvas.drawCircle(
        s.at.translate(0, r * 0.12),
        r * 1.05,
        Paint()..color = Colors.black.withValues(alpha: 0.14 * opacity),
      );

      // 圆盘本体：柔和径向渐变 + 白边
      final rr = l.current ? r * bump : r;
      canvas.drawCircle(
        s.at,
        rr,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.28, -0.42),
            colors: [
              Color.lerp(base, Colors.white, 0.38)!.withValues(alpha: opacity),
              base.withValues(alpha: opacity),
              Color.lerp(base, Colors.black, 0.16)!.withValues(alpha: opacity),
            ],
            stops: const [0.0, 0.60, 1.0],
          ).createShader(Rect.fromCircle(center: s.at, radius: rr)),
      );
      canvas.drawCircle(
        s.at,
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rr * 0.11
          ..color = Colors.white.withValues(alpha: 0.9 * opacity),
      );

      // 关号
      final tp = TextPainter(
        text: TextSpan(
          text: (l.index + 1).toString(),
          style: TextStyle(
            fontSize: r * 1.02,
            height: 1.0,
            fontWeight: FontWeight.w900,
            color: Colors.white.withValues(alpha: opacity),
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.30 * opacity),
                blurRadius: r * 0.16,
                offset: Offset(0, r * 0.08),
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, s.at - Offset(tp.width / 2, tp.height / 2));

      // 锁
      if (locked) {
        final lc = s.at.translate(0, r * 0.78);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: lc, width: r * 0.52, height: r * 0.42),
            Radius.circular(r * 0.10),
          ),
          Paint()..color = const Color(0xFF6E767F).withValues(alpha: opacity),
        );
        canvas.drawArc(
          Rect.fromCenter(
              center: lc.translate(0, -r * 0.20),
              width: r * 0.34,
              height: r * 0.40),
          pi,
          pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.09
            ..color = const Color(0xFF6E767F).withValues(alpha: opacity),
        );
      }

      // 星星
      for (var i = 0; i < l.stars; i++) {
        final sx = s.at.dx + (i - (l.stars - 1) / 2) * r * 0.55;
        _star(canvas, Offset(sx, s.at.dy + r * 1.32), r * 0.22, opacity);
      }
    }
  }

  void _star(Canvas canvas, Offset c, double r, double opacity) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -pi / 2 + i * pi / 5;
      final rr = i.isEven ? r : r * 0.46;
      final pt = Offset(c.dx + cos(a) * rr, c.dy + sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    canvas.drawPath(
        p, Paint()..color = const Color(0xFFFFC83D).withValues(alpha: opacity));
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.24
        ..color = const Color(0xFFE8A21C).withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(_SpotPainter old) => true;
}