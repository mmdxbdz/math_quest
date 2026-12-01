/**
 * 探针：看这个网关到底开了哪些模型。
 *   node tool/probe.mjs
 * 只读取 /models（免费，不消耗额度）。
 */
import { readFile } from 'node:fs/promises';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const BASES = [
  'https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1',
  'https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1',
];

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

for (const base of BASES) {
  for (const suffix of ['/models', '/models?verbose=true']) {
    const url = base + suffix;
    try {
      const res = await fetch(url, { headers: { Authorization: 'Bearer ' + key } });
      const txt = await res.text();
      let body = null;
      try { body = JSON.parse(txt); } catch { /* 非 JSON */ }
      const ids = body?.data?.map((m) => m.id || m.model) || body?.models?.map((m) => m.id || m.name) || null;
      console.log('\n' + url + '  → HTTP ' + res.status);
      if (ids) {
        console.log('  共 ' + ids.length + ' 个模型：');
        for (const id of ids) console.log('   - ' + id);
      } else {
        console.log('  ' + txt.slice(0, 400));
      }
      if (res.ok && ids) process.exit(0);
    } catch (e) {
      console.log('\n' + url + '  → 连接失败: ' + e.message);
    }
  }
}