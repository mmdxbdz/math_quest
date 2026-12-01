/**
 * 数学闯关岛 · 首页底图/循环动画生成器
 *
 * 两步走（都走阿里云 DashScope 原生异步协议）：
 *   1) 文生图  wanx2.1-t2i-turbo  → 一张无水印黏土岛（顺带得到公网 URL）
 *   2) 图生视频 wanx2.1-i2v-turbo → 5 秒"只有水波/云/树叶动、镜头不动"的循环素材
 *
 * 用法：
 *   # 只打印请求体，不花钱
 *   node tool/gen_island.mjs --show
 *   # 只出图（约 0.1~0.2 元）
 *   node tool/gen_island.mjs --go --only image
 *   # 出图 + 出视频（视频约 0.5~2 元/条）
 *   node tool/gen_island.mjs --go
 *
 * Key 的来源（按顺序）：
 *   1) 环境变量 DASHSCOPE_API_KEY
 *   2) tool/.env 里的 DASHSCOPE_API_KEY=sk-...
 * 可选：DASHSCOPE_BASE_URL 改服务地址（默认百炼通用地址）
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');

const T2I_PATH = '/services/aigc/text2image/image-synthesis';
const I2V_PATH = '/services/aigc/video-generation/video-synthesis';

/** 底图提示词：构图必须和游戏里的 10 个关卡位对得上 */
const IMAGE_PROMPT = [
  '3D 黏土橡皮泥质感的卡通海岛，柔和影棚布光，粉彩色调，治愈清新。',
  '画面左下角是浅蓝海水和米色沙滩，一排圆润的白色石阶从海滩向上延伸；',
  '经过一座木质拱桥后，岛中央是几组粉彩糖果色圆盘平台（粉色、柠檬黄、薄荷绿、天蓝、橙粉色、玫红色圆饼，边缘圆润厚实），',
  '沿一条从右下往左上的拐弯小路排列，台阶与小径用浅黄色石头铺成；',
  '岛顶是白墙橙顶的灯塔和一座小城堡，周围散布圆润的灰色礁石、几棵棕榈树、小巧的灌木与花丛，',
  '远处是淡蓝天空和几朵白云。哑光黏土表面，柔和软阴影，环境光遮蔽，浅景深。',
  '画面中不要出现任何文字、数字、符号、水印、人物。',
].join('');

/** 视频提示词：镜头绝对不动，只允许极轻微的环境动态 */
const VIDEO_PROMPT = [
  '镜头完全固定，三脚架锁定机位，全程无推拉摇移、无缩放、无旋转。',
  '只有极轻微的环境动态：海面泛起细小波纹轻轻起伏，白色泡沫贴着沙滩缓慢涨落，',
  '天空中的白云缓慢横向飘动，棕榈树叶被微风轻轻吹动摆动，灯塔上的小旗缓慢飘动。',
  '岛屿、平台、石阶、木桥、灯塔、糖果色圆盘的位置和形状始终保持不变。',
  '柔和光影，黏土质感，清新治愈。',
].join('');

const NEGATIVE = '镜头运动, 运镜, 推镜, 拉镜, 摇镜, 旋转, 缩放, 变焦, 转场, 画面闪烁, 变形, 人物, 文字, 数字, 字幕, 水印, logo, 剧烈抖动';

function parseArgs(argv) {
  const o = {
    base: process.env.DASHSCOPE_BASE_URL || 'https://dashscope.aliyuncs.com/api/v1',
    imageModel: 'wan2.7-image',
    videoModel: 'wan3.0-video',
    size: '1024*1024',
    duration: 5,
    only: 'all',
    show: false,
    go: false,
    timeoutMin: 15,
    outImage: path.join(ROOT, 'assets', 'island_art.png'),
    outVideo: path.join(ROOT, 'assets', 'island_loop.mp4'),
    firstFrame: '',
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const next = () => argv[++i];
    if (a === '--base') o.base = next();
    else if (a === '--image-model') o.imageModel = next();
    else if (a === '--video-model') o.videoModel = next();
    else if (a === '--size') o.size = next();
    else if (a === '--duration') o.duration = Number(next());
    else if (a === '--only') o.only = next();
    else if (a === '--timeout') o.timeoutMin = Number(next());
    else if (a === '--out-image') o.outImage = next();
    else if (a === '--out-video') o.outVideo = next();
    else if (a === '--first-frame') o.firstFrame = next();
    else if (a === '--show') o.show = true;
    else if (a === '--go') o.go = true;
  }
  o.base = o.base.trim().replace(/\/+$/, '').replace(/\/compatible-mode\/v1$/, '');
  if (!/\/api\/v1$/.test(o.base)) o.base = o.base.replace(/\/+$/, '') + '/api/v1';
  return o;
}

async function loadKey() {
  if (process.env.DASHSCOPE_API_KEY) return process.env.DASHSCOPE_API_KEY.trim();
  try {
    const txt = await readFile(path.join(ROOT, 'tool', '.env'), 'utf8');
    for (const line of txt.split(/\r?\n/)) {
      const m = line.match(/^\s*DASHSCOPE_API_KEY\s*=\s*(.+?)\s*$/);
      if (m) return m[1].replace(/^["']|["']$/g, '').trim();
    }
  } catch { /* 没有 .env */ }
  return '';
}

const t0 = Date.now();
const el = () => ((Date.now() - t0) / 1000).toFixed(0) + 's';

function log(s) { console.log(s); }

async function submit(key, apiPath, payload) {
  const res = await fetch(key.base + apiPath, {
    method: 'POST',
    headers: {
      Authorization: 'Bearer ' + key.key,
      'Content-Type': 'application/json',
      'X-DashScope-Async': 'enable',
    },
    body: JSON.stringify(payload),
  });
  const text = await res.text();
  let body = null;
  try { body = JSON.parse(text); } catch { /* 非 JSON */ }
  if (!res.ok || !body?.output?.task_id) {
    log('    ✗ 提交失败 HTTP ' + res.status);
    log('      ' + (body ? JSON.stringify(body).slice(0, 600) : text.slice(0, 600)));
    return null;
  }
  log('    ✓ 已入队 task_id: ' + body.output.task_id);
  return body.output.task_id;
}

/**
 * 提交任务：模型名/参数不被网关接受时，自动换下一个候选模型，
 * 并逐级削减可选参数（不同模型的 parameters 支持度不一样）。
 */
async function submitWithFallback(key, apiPath, basePayload, models, paramVariants) {
  for (const model of models) {
    for (let vi = 0; vi < paramVariants.length; vi++) {
      const payload = {
        ...basePayload,
        model,
        input: { ...basePayload.input },
        parameters: paramVariants[vi],
      };
      if (paramVariants[vi] === null) delete payload.parameters;
      const res = await fetch(key.base + apiPath, {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + key.key,
          'Content-Type': 'application/json',
          'X-DashScope-Async': 'enable',
        },
        body: JSON.stringify(payload),
      });
      const text = await res.text();
      let body = null;
      try { body = JSON.parse(text); } catch { /* 非 JSON */ }
      if (res.ok && body?.output?.task_id) {
        log('    ✓ ' + model + ' 已入队 task_id: ' + body.output.task_id);
        return body.output.task_id;
      }
      const code = body?.code || '?';
      const msg = (body?.message || text).slice(0, 160);
      const retryable = /Model not exist|InvalidParameter|Unsupported|not support|missing|required/i.test(code + ' ' + msg);
      log('    · ' + model + ' 参数#' + vi + ' → HTTP ' + res.status + ' ' + code + ' ' + msg);
      if (!retryable) return null;
    }
  }
  log('    ✗ 所有候选模型都不可用');
  return null;
}

async function poll(key, taskId, pick) {
  const deadline = Date.now() + key.timeoutMin * 60 * 1000;
  let last = '';
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 8000));
    const res = await fetch(key.base + '/tasks/' + taskId, {
      headers: { Authorization: 'Bearer ' + key.key },
    });
    const body = await res.json().catch(() => null);
    const out = body?.output || {};
    const status = out.task_status || '?';
    if (status !== last) { log('    [' + el() + '] 状态: ' + status); last = status; }
    if (status === 'SUCCEEDED') {
      const url = pick(out);
      if (!url) { log('    ✗ 成功但没拿到链接: ' + JSON.stringify(body).slice(0, 600)); return null; }
      return url;
    }
    if (status === 'FAILED' || status === 'CANCELED') {
      log('    ✗ 任务失败: ' + (out.code || '?') + ' ' + (out.message || '?'));
      return null;
    }
  }
  log('    ✗ 超时，稍后可手动查 task_id: ' + taskId);
  return null;
}

async function download(url, outFile) {
  await mkdir(path.dirname(outFile), { recursive: true });
  const res = await fetch(url);
  if (!res.ok) { log('    ✗ 下载失败 HTTP ' + res.status); return false; }
  const buf = Buffer.from(await res.arrayBuffer());
  await writeFile(outFile, buf);
  log('    ✓ 已保存 ' + outFile + '  (' + (buf.length / 1024 / 1024).toFixed(2) + ' MB, 总耗时 ' + el() + ')');
  return true;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const rawKey = await loadKey();
  if (!rawKey && !args.show) {
    log('✗ 没有 API Key。');
    log('  二选一：');
    log('   1) 建 tool\\.env 写一行  DASHSCOPE_API_KEY=sk-你的key');
    log('   2) 或者先跑 --show 看请求体（不花钱）');
    process.exit(2);
  }
  const key = { ...args, key: rawKey };

  const imagePayload = {
    model: args.imageModel,
    input: { prompt: IMAGE_PROMPT, negative_prompt: NEGATIVE },
    parameters: { size: args.size, n: 1, prompt_extend: false },
  };
  const videoPayload = {
    model: args.videoModel,
    input: { prompt: VIDEO_PROMPT, negative_prompt: NEGATIVE, img_url: args.firstFrame || '<上一步出图链接>' },
    parameters: { size: '720*1280', duration: args.duration, prompt_extend: false },
  };

  log('服务地址 : ' + args.base);
  log('出图     : ' + args.imageModel + '  ' + args.size);
  log('出视频   : ' + args.videoModel + '  720*1280  ' + args.duration + 's');

  if (args.show) {
    log('\n--- 文生图请求体 ---');
    log(JSON.stringify(imagePayload, null, 2));
    log('\n--- 图生视频请求体 ---');
    log(JSON.stringify(videoPayload, null, 2));
    log('\n（--show 模式不提交，不花钱）');
    return;
  }
  if (!args.go) {
    log('\n这次会真的花钱（图片约 0.1~0.2 元，视频约 0.5~2 元/条）。确认无误请加 --go');
    return;
  }

  const imageModels = [args.imageModel, 'wan2.7-image-pro', 'qwen-image-3.0-pro', 'wanx2.1-t2i-turbo'];
  const videoModels = [args.videoModel, 'wan2.7-video', 'wanx2.1-i2v-turbo', 'wan2.2-i2v-flash'];
  const imageParamVariants = [
    { size: args.size, n: 1, prompt_extend: false },
    { size: args.size, n: 1 },
    { n: 1 },
    null,
  ];
  const videoParamVariants = [
    { size: '720*1280', duration: args.duration, prompt_extend: false },
    { size: '720*1280', duration: args.duration },
    { size: '720*1280' },
    null,
  ];

  // ── 1) 文生图 ──
  let imageUrl = args.firstFrame;
  if (args.only !== 'video') {
    log('\n[1/2] 生成底图 ...');
    const id = await submitWithFallback(key, T2I_PATH, imagePayload, imageModels, imageParamVariants);
    if (!id) process.exit(1);
    imageUrl = await poll(key, id, (out) => out.results?.[0]?.url || out.image_url || out.output?.results?.[0]?.url);
    if (!imageUrl) process.exit(1);
    log('    图片链接: ' + imageUrl.slice(0, 100));
    await download(imageUrl, args.outImage);
  }
  if (args.only === 'image') { log('\n只出图，结束。'); return; }
  if (!imageUrl) { log('✗ 没有首帧图，无法图生视频（先跑一次 --only image）'); process.exit(1); }

  // ── 2) 图生视频 ──
  log('\n[2/2] 生成循环动画 ...');
  videoPayload.input.img_url = imageUrl;
  const vid = await submitWithFallback(key, I2V_PATH, videoPayload, videoModels, videoParamVariants);
  if (!vid) process.exit(1);
  const videoUrl = await poll(key, vid, (out) => out.video_url || out.results?.[0]?.url || out.output_video_url);
  if (!videoUrl) process.exit(1);
  await download(videoUrl, args.outVideo);
  log('\n全部完成。');
}

main().catch((e) => { log('✗ 出错: ' + (e && e.message ? e.message : e)); process.exit(1); });