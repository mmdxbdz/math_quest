/**
 * 通用出片：给定一段提示词，出 5 秒竖版视频并下载。
 *
 *   node tool/gen_style.mjs --name ghibli
 *   node tool/gen_style.mjs --prompt "自定义提示词" --out build\preview\raw.mp4
 *   node tool/gen_style.mjs --name ghibli --show     # 只打印请求体，不花钱
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const BASE = 'https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1';
const MODEL = 'wan3.0-video';

/** 各风格的提示词。共同要求：镜头锁定、只让环境元素动、不出现文字 */
const STYLES = {
  ghibli: [
    '吉卜力动画电影风格的手绘背景，宫崎骏风格，水彩与厚涂结合，清新治愈。',
    '竖版竖构图，一座海中小岛：画面下方是碧蓝的海水和浅金色的沙滩，海浪带白色泡沫；',
    '一条浅灰色石板小路从海滩蜿蜒向上，路上依次分布十来个大小不一的圆形或半圆形小平台与石阶空地，',
    '层层叠叠一路升到山顶；平台之间是茂密翠绿的草地、灌木丛、野花和几棵枝叶繁茂的大树，',
    '岩石上长着青苔。山顶立着一座白色石造灯塔和小木屋，红色屋顶。',
    '天空湛蓝，飘着巨大的白色积云，阳光温暖，投下柔和的光影。',
    '画面中不要出现任何文字、数字、符号、水印、人物、动物。',
    '镜头完全固定，三脚架锁定机位，无推拉摇移、无缩放、无旋转；',
    '画面中只有极轻微的自然动态：海浪轻轻起伏、白云缓慢飘动、树叶与草随风轻摆。',
  ].join(''),
  flat: [
    '明亮扁平风卡通插画，儿童绘本风格，色块干净、线条圆润、无实物质感。',
    '竖版构图，海中小岛：下方碧蓝海水与浅色沙滩，一条浅色小路从海边蜿蜒向上，',
    '路上依次分布十个大小不一的圆形小平台，层层升到山顶，山顶有白色灯塔和小屋，',
    '周围绿色草地与圆润小树，天空纯净蓝色带几朵白云。',
    '画面中不要出现任何文字、数字、符号、水印、人物。',
    '镜头完全固定，无推拉摇移；只有海浪起伏、云缓慢飘动、树叶轻摆。',
  ].join(''),
  watercolor: [
    '清新水彩手绘插画，纸张纹理，柔和晕染，安静治愈。',
    '竖版构图，海中小岛：下方淡蓝海水与米色沙滩，浅色石板小路从海滩蜿蜒向上，',
    '路上依次分布十个圆形小平台与石阶，层层升到山顶，山顶一座白色灯塔与小屋，',
    '四周绿色草地、灌木与大树，天空淡蓝带柔和白云。',
    '画面中不要出现任何文字、数字、符号、水印、人物。',
    '镜头完全固定；只有海浪轻晃、云缓慢漂移、树叶微摆。',
  ].join(''),
  lowpoly: [
    '低多边形 3D 风格，平滑渐变配色，几何面清晰，现代简洁，无纹理贴图。',
    '竖版构图，海中小岛：下方碧蓝海水与浅色沙滩，一条浅色小路从海边蜿蜒向上，',
    '路上依次分布十个多边形圆形平台，层层升到山顶，山顶有白色灯塔与小屋，',
    '周围是几何化的绿树与岩石，天空渐变蓝带几朵低多边形白云。',
    '画面中不要出现任何文字、数字、符号、水印、人物。',
    '镜头完全固定；只有海浪起伏、云缓慢移动、树叶轻摆。',
  ].join(''),
};

async function loadKey() {
  if (process.env.DASHSCOPE_API_KEY) return process.env.DASHSCOPE_API_KEY.trim();
  const txt = await readFile(path.join(ROOT, 'tool', '.env'), 'utf8').catch(() => '');
  for (const line of txt.split(/\r?\n/)) {
    const m = line.match(/^\s*DASHSCOPE_API_KEY\s*=\s*(.+?)\s*$/);
    if (m) return m[1].replace(/^["']|["']$/g, '').trim();
  }
  return '';
}

const argv = process.argv.slice(2);
const opt = { name: '', prompt: '', out: path.join(ROOT, 'build', 'preview', 'raw.mp4'), show: false, size: '1080*1920', duration: 5 };
for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  const next = () => argv[++i];
  if (a === '--name') opt.name = next();
  else if (a === '--prompt') opt.prompt = next();
  else if (a === '--out') opt.out = next();
  else if (a === '--size') opt.size = next();
  else if (a === '--duration') opt.duration = Number(next());
  else if (a === '--show') opt.show = true;
}

const prompt = opt.prompt || STYLES[opt.name];
if (!prompt) { console.log('✗ 没给提示词。可用风格: ' + Object.keys(STYLES).join(', ')); process.exit(2); }

const payload = { model: MODEL, input: { prompt }, parameters: { size: opt.size, duration: opt.duration } };
if (opt.show) {
  console.log(JSON.stringify(payload, null, 2));
  process.exit(0);
}

const key = await loadKey();
if (!key) { console.log('✗ 没有 API Key'); process.exit(2); }

const t0 = Date.now();
const el = () => ((Date.now() - t0) / 1000).toFixed(0) + 's';

const res = await fetch(BASE + '/services/aigc/video-generation/video-synthesis', {
  method: 'POST',
  headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', 'X-DashScope-Async': 'enable' },
  body: JSON.stringify(payload),
});
const body = await res.json().catch(() => null);
const taskId = body?.output?.task_id;
if (!taskId) { console.log('✗ 提交失败 HTTP ' + res.status + ' ' + JSON.stringify(body).slice(0, 400)); process.exit(1); }
console.log('✓ 已入队 ' + taskId + '  (' + el() + ')');

for (let i = 0; i < 120; i++) {
  await new Promise((r) => setTimeout(r, 8000));
  const r2 = await fetch(BASE + '/tasks/' + taskId, { headers: { Authorization: 'Bearer ' + key } });
  const b2 = await r2.json().catch(() => null);
  const out = b2?.output || {};
  const st = out.task_status || '?';
  console.log('  [' + el() + '] ' + st);
  if (st === 'SUCCEEDED') {
    const url = out.video_url || out.results?.[0]?.url;
    console.log('  ratio=' + (b2?.usage?.ratio || '?') + '  链接: ' + String(url).slice(0, 80));
    const vr = await fetch(url);
    const buf = Buffer.from(await vr.arrayBuffer());
    await mkdir(path.dirname(opt.out), { recursive: true });
    await writeFile(opt.out, buf);
    console.log('✓ 已保存 ' + opt.out + '  ' + (buf.length / 1024 / 1024).toFixed(2) + ' MB');
    break;
  }
  if (st === 'FAILED' || st === 'CANCELED') {
    console.log('✗ 失败: ' + (out.code || '?') + ' ' + (out.message || '?'));
    process.exit(1);
  }
}