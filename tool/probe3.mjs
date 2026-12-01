/**
 * 探针 3：只测视频接口在这台网关上的可用形态（wan3.0-video）。
 *   node tool/probe3.mjs            # 只打印请求结果
 * 提交成功会返回 task_id；加 --wait 会等到出片并把 mp4 存到 assets/island_loop.mp4。
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const BASE = 'https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1';

const PROMPT =
  '3D 黏土橡皮泥质感的卡通海岛，柔和影棚布光，粉彩色调。' +
  '左下角浅蓝海水与米色沙滩，白色石阶向上延伸，经过木质拱桥，' +
  '岛中央是几组粉彩糖果色圆盘平台（粉色、柠檬黄、薄荷绿、天蓝、橙粉色），' +
  '岛顶是白墙橙顶的灯塔和小城堡，周围灰色礁石与棕榈树。' +
  '镜头完全固定，三脚架锁定机位，无推拉摇移、无缩放、无旋转。' +
  '只有极轻微的环境动态：海面细小波纹起伏、白云缓慢横移、棕榈叶轻摆。' +
  '画面中不要出现文字、数字、水印、人物。';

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

async function submit(label, payload) {
  try {
    const res = await fetch(BASE + '/services/aigc/video-generation/video-synthesis', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + key,
        'Content-Type': 'application/json',
        'X-DashScope-Async': 'enable',
      },
      body: JSON.stringify(payload),
    });
    const txt = await res.text();
    let body = null;
    try { body = JSON.parse(txt); } catch { /* 非 JSON */ }
    const id = body?.output?.task_id;
    console.log('\n' + label + ' → HTTP ' + res.status + (id ? '  task_id=' + id : ''));
    if (!id) console.log('  ' + txt.slice(0, 300));
    return id || null;
  } catch (e) {
    console.log('\n' + label + ' → 连接失败: ' + e.message);
    return null;
  }
}

const variants = [
  ['wan3.0-video t2v +parameters', { model: 'wan3.0-video', input: { prompt: PROMPT }, parameters: { size: '720*1280', duration: 5 } }],
  ['wan3.0-video t2v 无parameters', { model: 'wan3.0-video', input: { prompt: PROMPT } }],
  ['wan3.0-video t2v resolution', { model: 'wan3.0-video', input: { prompt: PROMPT }, parameters: { resolution: '720P', duration: 5 } }],
  ['wan2.7-video t2v', { model: 'wan2.7-video', input: { prompt: PROMPT }, parameters: { size: '720*1280', duration: 5 } }],
];

let taskId = null;
for (const [label, payload] of variants) {
  taskId = await submit(label, payload);
  if (taskId) { console.log('  ✓ 可用形态: ' + label); break; }
}

if (!taskId) { console.log('\n✗ 视频接口没有可用形态'); process.exit(1); }

// 轮询
for (let i = 0; i < 90; i++) {
  await new Promise((r) => setTimeout(r, 8000));
  const res = await fetch(BASE + '/tasks/' + taskId, { headers: { Authorization: 'Bearer ' + key } });
  const body = await res.json().catch(() => null);
  const out = body?.output || {};
  console.log('  [' + i * 8 + 's] ' + (out.task_status || '?'));
  if (out.task_status === 'SUCCEEDED') {
    const url = out.video_url || out.results?.[0]?.url;
    console.log('  视频链接: ' + url);
    console.log('  其他字段: ' + JSON.stringify(Object.keys(out)));
    const vres = await fetch(url);
    const buf = Buffer.from(await vres.arrayBuffer());
    await mkdir(path.join(ROOT, 'assets'), { recursive: true });
    const outFile = path.join(ROOT, 'assets', 'island_loop.mp4');
    await writeFile(outFile, buf);
    console.log('  ✓ 已保存 ' + outFile + '  ' + (buf.length / 1024 / 1024).toFixed(2) + ' MB');
    break;
  }
  if (out.task_status === 'FAILED' || out.task_status === 'CANCELED') {
    console.log('  ✗ 失败: ' + (out.code || '?') + ' ' + (out.message || '?'));
    break;
  }
}