import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// 视频是否启用（widget 测试里必须设成 false，测试环境没有视频解码器）
bool kIslandVideoEnabled = true;

/// 循环播放的黏土岛动画底图。
///
/// 和学习机的分层结构一样：这一层只负责"会动的画面"，
/// 不吃触摸（外面套 IgnorePointer），关卡圆盘和点击热区叠在它上面。
///
/// 视频初始化失败 / 还没起来时，先显示同一帧的静态图，不会黑屏。
class IslandVideoBackground extends StatefulWidget {
  final String videoAsset;
  final String posterAsset;

  /// 视频压暗一点，让上面的圆盘更清楚
  final double dim;

  const IslandVideoBackground({
    super.key,
    required this.videoAsset,
    required this.posterAsset,
    this.dim = 0.10,
  });

  @override
  State<IslandVideoBackground> createState() => _IslandVideoBackgroundState();
}

class _IslandVideoBackgroundState extends State<IslandVideoBackground> {
  VideoPlayerController? _ctrl;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    if (!kIslandVideoEnabled) return;
    _boot();
  }

  Future<void> _boot() async {
    try {
      final c = VideoPlayerController.asset(
        widget.videoAsset,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0);
      await c.play();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _ctrl = c;
        _ready = true;
      });
    } catch (e) {
      // 没有解码器 / 资源缺失：静静退回静态图
      debugPrint('island video fallback: $e');
      if (mounted) setState(() => _ready = false);
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          widget.posterAsset,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => const _FallbackGradient(),
        ),
        if (_ready && _ctrl != null)
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: _ctrl!.value.size.width,
                height: _ctrl!.value.size.height,
                child: VideoPlayer(_ctrl!),
              ),
            ),
          ),
        if (widget.dim > 0)
          IgnorePointer(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: widget.dim),
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }
}

class _FallbackGradient extends StatelessWidget {
  const _FallbackGradient();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9AD8F2), Color(0xFFCDEEFB), Color(0xFF9FE3D2)],
        ),
      ),
      child: SizedBox.expand(),
    );
  }
}