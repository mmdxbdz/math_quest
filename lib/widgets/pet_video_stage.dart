import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// 测试里关掉（widget test 没有解码器），关掉就退回静态海报
bool kPetVideoEnabled = true;

/// 宠物动作片段：同一段连续镜头切出来的，房间和宠物完全一致
enum PetClip { idle, eat, drink, happy, sleep }

const String _kPoster = 'assets/pets/pet_room.jpg';

String _assetOf(PetClip c) {
  switch (c) {
    case PetClip.eat:
      return 'assets/pets/pet_eat.mp4';
    case PetClip.drink:
      return 'assets/pets/pet_drink.mp4';
    case PetClip.happy:
      return 'assets/pets/pet_happy.mp4';
    case PetClip.sleep:
      return 'assets/pets/pet_sleep.mp4';
    case PetClip.idle:
      return 'assets/pets/pet_idle.mp4';
  }
}

/// 每个动作看得房间的哪一块（吃饭时往左看碗）
Alignment alignmentOf(PetClip c) {
  switch (c) {
    case PetClip.eat:
    case PetClip.drink:
      return const Alignment(-0.55, 0.0);
    case PetClip.sleep:
      return const Alignment(0.10, 0.0);
    case PetClip.happy:
    case PetClip.idle:
      return const Alignment(-0.10, 0.0);
  }
}

/// 房间 + 宠物的视频舞台：整屏铺满，切动作就换片段
class PetVideoStage extends StatefulWidget {
  final PetClip clip;
  final BoxFit fit;

  const PetVideoStage({super.key, required this.clip, this.fit = BoxFit.cover});

  @override
  State<PetVideoStage> createState() => _PetVideoStageState();
}

class _PetVideoStageState extends State<PetVideoStage> {
  VideoPlayerController? _ctrl;
  PetClip? _cur;
  Alignment _align = Alignment.center;

  @override
  void initState() {
    super.initState();
    _align = alignmentOf(widget.clip);
    _swap(widget.clip);
  }

  @override
  void didUpdateWidget(PetVideoStage old) {
    super.didUpdateWidget(old);
    if (old.clip != widget.clip) _swap(widget.clip);
  }

  Future<void> _swap(PetClip clip) async {
    if (!kPetVideoEnabled) return;
    if (_cur == clip) return;
    _cur = clip;
    setState(() => _align = alignmentOf(clip));
    final old = _ctrl;
    _ctrl = null;
    await old?.dispose();
    final c = VideoPlayerController.asset(_assetOf(clip));
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0);
      await c.play();
      if (!mounted || _cur != clip) {
        await c.dispose();
        return;
      }
      setState(() => _ctrl = c);
    } catch (_) {
      await c.dispose();
      // 解码失败就留在海报图上，不黑屏
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    final ready = c != null && c.value.isInitialized;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            _kPoster,
            fit: BoxFit.cover,
            alignment: _align,
            errorBuilder: (_, __, ___) => const ColoredBox(
              color: Color(0xFFE8D9C5),
              child: Center(child: Text('🏠', style: TextStyle(fontSize: 40))),
            ),
          ),
          if (ready)
            TweenAnimationBuilder<Alignment>(
              tween: AlignmentTween(end: _align),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, a, child) =>
                  FittedBox(fit: BoxFit.cover, alignment: a, child: child),
              child: SizedBox(
                width: c.value.size.width,
                height: c.value.size.height,
                child: VideoPlayer(c),
              ),
            ),
        ],
      ),
    );
  }
}