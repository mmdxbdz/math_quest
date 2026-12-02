import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// 测试里关掉（widget test 没有解码器），关掉就退回静态海报
bool kPetVideoEnabled = true;

/// 已经有视频的宠物（其他的走程序化版本）
const Set<String> kPetVideoSpecies = {
  'polar',
  'cat',
  'dog',
  'rabbit',
  'bear',
  'panda',
};

/// 宠物动作片段：同一段连续镜头切出来的，房间和宠物完全一致
enum PetClip { idle, eat, drink, happy, sleep }

String _clipName(PetClip c) {
  switch (c) {
    case PetClip.eat:
      return 'eat';
    case PetClip.drink:
      return 'drink';
    case PetClip.happy:
      return 'happy';
    case PetClip.sleep:
      return 'sleep';
    case PetClip.idle:
      return 'idle';
  }
}

String _assetOf(String species, PetClip c) =>
    'assets/pets/pet_${species}_${_clipName(c)}.mp4';

String petPosterOf(String species) => 'assets/pets/pet_${species}_room.jpg';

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

/// 房间 + 宠物的视频舞台：整块铺满，切动作就换片段
class PetVideoStage extends StatefulWidget {
  final String species;
  final PetClip clip;
  final BoxFit fit;

  const PetVideoStage({
    super.key,
    required this.species,
    required this.clip,
    this.fit = BoxFit.cover,
  });

  @override
  State<PetVideoStage> createState() => _PetVideoStageState();
}

class _PetVideoStageState extends State<PetVideoStage> {
  VideoPlayerController? _ctrl;
  String? _cur;
  Alignment _align = Alignment.center;

  String get _key => '${widget.species}/${widget.clip.name}';

  @override
  void initState() {
    super.initState();
    _align = alignmentOf(widget.clip);
    _swap();
  }

  @override
  void didUpdateWidget(PetVideoStage old) {
    super.didUpdateWidget(old);
    if (old.clip != widget.clip || old.species != widget.species) _swap();
  }

  Future<void> _swap() async {
    if (!kPetVideoEnabled) return;
    final key = _key;
    if (_cur == key) return;
    _cur = key;
    setState(() => _align = alignmentOf(widget.clip));
    final old = _ctrl;
    _ctrl = null;
    await old?.dispose();
    final c = VideoPlayerController.asset(_assetOf(widget.species, widget.clip));
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0);
      await c.play();
      if (!mounted || _cur != key) {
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
            petPosterOf(widget.species),
            fit: BoxFit.cover,
            alignment: _align,
            errorBuilder: (_, __, ___) => Image.asset(
              petPosterOf('polar'),
              fit: BoxFit.cover,
              alignment: _align,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: Color(0xFFE8D9C5),
                child: Center(child: Text('🏠', style: TextStyle(fontSize: 40))),
              ),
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