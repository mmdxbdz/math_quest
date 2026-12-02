/**
 * 一次给多只宠物出片：同一间房、同一套动作，只换动物。
 * 并行提交 + 轮询，全部下到 build/preview/pet_<id>_raw.mp4
 *
 *   node tool/gen_pets.mjs                      # 全部（cat dog rabbit bear panda）
 *   node tool/gen_pets.mjs --only cat,rabbit    # 只出两只
 *   node tool/gen_pets.mjs --show               # 只看请求体，不花钱
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(
  path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')),
  '..'
);
const BASE = 'https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1';
const MODEL = 'wan3.0-video';

/** 房间固定（和雪球那只一模一样），只换动物 */
const ROOM_HEAD =
  '3D渲染的写实玩具质感，蓬松的毛发，真实的柔和光影，皮克斯风格的可爱角色比例。' +
  '一个温馨的儿童房：木地板，中央一块米色圆形地毯，右边一张木床和拼布被子，' +
  '墙角摆着几个毛绒玩具，墙上有星星挂饰，暖色阳光从左侧窗户斜射进来；' +
  '房间左前方地板上有一个陶瓷食物碗和一个水碗。';

const ROOM_TAIL =
  '坐在房间中间的地毯上。镜头完全固定不动，无推拉摇移。' +
  '动作依次是：先坐着四处张望、眨眼、晃尾巴、嗅空气；然后慢慢走到食物碗前低头吃几口；' +
  '再挪到水碗前喝水；最后回到地毯上转两圈趴下蜷成一团打哈欠睡觉。' +
  '画面中不要出现任何文字、数字、符号、水印、人物。';

const PETS = {
  polar: '一只白色小北极熊幼崽',
  cat: '一只橘色小猫咪，毛茸茸，大眼睛',
  dog: '一只柯基小狗，短腿大耳朵，黄白色',
  rabbit: '一只小白兔，长耳朵，粉色内耳',
  bear: '一只棕色小熊幼崽，圆耳朵',
  panda: '一只大熊猫幼崽，黑白配色，圆圆的脸',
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
let only = Object.keys(PETS);
let show = false;
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === '--only') only = argv[++i].split(',').map((s) => s.trim());
  else if (argv[i] === '--show') show = true;
}

const jobs = only.map((id) => ({
  id,
  payload: {
    model: MODEL,
    input: { prompt: ROOM_HEAD + PETS[id] + ROOM_TAIL },
    parameters: { size: '1080*1920', duration: 10 },
  },
}));

if (show) {
  for (const j of jobs) console.log(j.id + ':\n' + JSON.stringify(j.payload, null, 2) + '\n');
  process.exit(0);
}

const key = await loadKey();
if (!key) {
  console.log('✗ 没有 API Key');
  process.exit(2);
}

const auth = { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' };
const t0 = Date.now();
const el = () => ((Date.now() - t0) / 1000).toFixed(0) + 's';

// 1. 并行提交
const pending = [];
for (const j of jobs) {
  const res = await fetch(BASE + '/services/aigc/video-generation/video-synthesis', {
    method: 'POST',
    headers: { ...auth, 'X-DashScope-Async': 'enable' },
    body: JSON.stringify(j.payload),
  });
  const body = await res.json().catch(() => null);
  const id = body?.output?.task_id;
  if (!id) {
    console.log('✗ ' + j.id + ' 提交失败 HTTP ' + res.status + ' ' + JSON.stringify(body).slice(0, 200));
    continue;
  }
  console.log('✓ ' + j.id + ' 入队 ' + id);
  pending.push({ ...j, taskId: id });
}

// 2. 轮询到全部完成
const done = new Set();
while (done.size < pending.length) {
  await new Promise((r) => setTimeout(r, 8000));
  for (const j of pending) {
    if (done.has(j.id)) continue;
    const r = await fetch(BASE + '/tasks/' + j.taskId, { headers: auth });
    const b = await r.json().catch(() => null);
    const out = b?.output || {};
    const st = out.task_status || '?';
    if (st === 'SUCCEEDED') {
      const url = out.video_url || out.results?.[0]?.url;
      const vr = await fetch(url);
      const buf = Buffer.from(await vr.arrayBuffer());
      const dest = path.join(ROOT, 'build', 'preview', 'pet_' + j.id + '_raw.mp4');
      await mkdir(path.dirname(dest), { recursive: true });
      await writeFile(dest, buf);
      console.log('✓ ' + j.id + ' 完成 ' + (buf.length / 1024 / 1024).toFixed(1) + ' MB  ratio=' + (b?.usage?.ratio || '?') + '  (' + el() + ')');
      done.add(j.id);
    } else if (st === 'FAILED' || st === 'CANCELED') {
      console.log('✗ ' + j.id + ' 失败: ' + (out.code || '?') + ' ' + (out.message || '?'));
      done.add(j.id);
    }
  }
  console.log('  [' + el() + '] 已完成 ' + done.size + '/' + pending.length);
}