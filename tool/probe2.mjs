/**
 * 探针 2：在这个 OpenAI 兼容网关上找出「图片」和「视频」到底走哪个接口。
 *   node tool/probe2.mjs
 * 会真的调用（出图约 0.1~0.2 元/张），只在最后一个成功时落盘。
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const ROOTURL = 'https://token-plan.cn-beijing.maas.aliyuncs.com';

const IMAGE_PROMPT =
  '3D 黏土橡皮泥质感的卡通海岛，柔和影棚布光，粉彩色调，治愈清新。' +
  '左下角是浅蓝海水和米色沙滩，一排圆润的白色石阶从海滩向上延伸；经过一座木质拱桥后，' +
  '岛中央是几组粉彩糖果色圆盘平台（粉色、柠檬黄、薄荷绿、天蓝、橙粉色、玫红色圆饼，边缘圆润厚实），' +
  '沿一条从右下往左上的拐弯小路排列；岛顶是白墙橙顶的灯塔和一座小城堡，' +
  '周围散布圆润的灰色礁石、几棵棕榈树、小巧的灌木与花丛，远处淡蓝天空和几朵白云。' +
  '哑光黏土表面，柔和软阴影，环境光遮蔽，浅景深。画面中不要出现任何文字、数字、符号、水印、人物。';

async function loadKey() {
  if (process.env.DASHSCOPE_API_KEY) return process.env.DASHSCOPE_API_KEY.trim();
  const txt = await readFile(path.join(ROOT, 'tool', '.env'), 'utf8').catch(() => '');
  for (const line of txt.split(/\r?\n/)) {
    const m = line.match(/^\s*DASHSCOPE_API_KEY\s*=\s*(.+?)\s*$/);
    if (m) return m[1].replace(/^["']|["']$/g, '').trim();
  }
  return '';
}

const key = await loadKey();
if (!key) { console.log('✗ 没找到 Key'); process.exit(2); }

async function tryReq(label, url, payload) {
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
    const txt = await res.text();
    let body = null;
    try { body = JSON.parse(txt); } catch { /* 非 JSON */ }
    const url1 =
      body?.data?.[0]?.url ||
      body?.data?.[0]?.b64_json && '(base64)' ||
      body?.output?.results?.[0]?.url ||
      body?.output?.task_id && ('task:' + body.output.task_id) ||
      '';
    console.log('\n' + label + '  → HTTP ' + res.status + (url1 ? '  结果: ' + String(url1).slice(0, 90) : ''));
    if (!res.ok || !url1) console.log('  ' + txt.slice(0, 300));
    return { ok: res.ok, body, url: typeof url1 === 'string' ? url1 : '', text: txt };
  } catch (e) {
    console.log('\n' + label + '  → 连接失败: ' + e.message);
    return { ok: false };
  }
}

// ── 图片：OpenAI 兼容 images/generations ──
const models = ['wan2.7-image', 'wan2.7-image-pro', 'qwen-image-3.0-pro'];
let got = null;
for (const model of models) {
  for (const size of ['1024x1024', '1024*1024']) {
    const r = await tryReq('images/generations ' + model + ' ' + size,
      ROOTURL + '/compatible-mode/v1/images/generations',
      { model, prompt: IMAGE_PROMPT, n: 1, size });
    if (r.ok && r.url.startsWith('http')) { got = { model, url: r.url }; break; }
  }
  if (got) break;
}

if (got) {
  const res = await fetch(got.url);
  const buf = Buffer.from(await res.arrayBuffer());
  await mkdir(path.join(ROOT, 'assets'), { recursive: true });
  const out = path.join(ROOT, 'assets', 'island_art.png');
  await writeFile(out, buf);
  console.log('\n✓ 出图成功（模型 ' + got.model + '）→ ' + out + '  ' + (buf.length / 1024).toFixed(0) + ' KB');
  console.log('  公网链接（可直接给图生视频用）: ' + got.url);
} else {
  console.log('\n✗ 三种图片模型都不可用');
  process.exit(1);
}

// ── 视频：先探原生异步路径，看 wan3.0-video 认哪种输入 ──
const VIDEO_PROMPT =
  '镜头完全固定，三脚架锁定机位，全程无推拉摇移、无缩放、无旋转。' +
  '只有极轻微的环境动态：海面细小波纹起伏，泡沫贴岸缓慢涨落，白云缓慢横移，棕榈叶轻轻摆动。' +
  '岛屿、平台、石阶、木桥、灯塔、糖果色圆盘的位置和形状始终不变。柔和光影，黏土质感。';

for (const variant of [
  { name: 'i2v(img_url)', input: { prompt: VIDEO_PROMPT, img_url: got.url } },
  { name: 'i2v(image_url)', input: { prompt: VIDEO_PROMPT, image_url: got.url } },
  { name: 't2v', input: { prompt: VIDEO_PROMPT } },
]) {
  const r = await tryReq('video-synthesis wan3.0-video ' + variant.name,
    ROOTURL + '/api/v1/services/aigc/video-generation/video-synthesis',
    { model: 'wan3.0-video', input: variant.input, parameters: { size: '720*1280', duration: 5 } });
  if (r.ok && r.url.startsWith('task:')) {
    console.log('  → 视频任务已入队: ' + r.url + '  （可用 await 轮询 /tasks/{id}）');
    break;
  }
}