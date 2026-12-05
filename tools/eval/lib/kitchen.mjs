/**
 * kitchen.mjs — Node 侧数据加载（纯逻辑在 lib/engine.mjs）
 *
 * 分工：
 *   lib/engine.mjs  规则/打分/提示词/闸门/网络调用 —— 不依赖 Node API，浏览器可直接用
 *   本文件          读 .ets 菜品库、读场景文件、给出仓库路径 —— 只有 Node 需要
 *
 * 纯逻辑已经全部转发出去（export *），所以既有脚本的 import 路径不用改。
 */
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export * from './engine.mjs';

export const HERE = dirname(fileURLToPath(import.meta.url));
export const EVAL_DIR = join(HERE, '..');
export const ROOT = join(EVAL_DIR, '..', '..');
const ETS_DIR = join(ROOT, 'entry', 'src', 'main', 'ets', 'service');

// ==================== 菜品库解析（读取 LocalDishes_*.ets 的对象字面量） ====================

function splitTopLevel(src, sep) {
  const parts = [];
  let cur = '';
  let inStr = false;
  let q = '';
  let depth = 0;
  for (const ch of src) {
    if (inStr) {
      cur += ch;
      if (ch === q) inStr = false;
      continue;
    }
    if (ch === "'" || ch === '"') {
      inStr = true;
      q = ch;
      cur += ch;
      continue;
    }
    if (ch === '[' || ch === '{') depth++;
    if (ch === ']' || ch === '}') depth--;
    if (ch === sep && depth === 0) {
      parts.push(cur);
      cur = '';
      continue;
    }
    cur += ch;
  }
  if (cur.trim() !== '') parts.push(cur);
  return parts;
}

function parseValue(raw) {
  const v = raw.trim();
  if (v.startsWith('[')) {
    return splitTopLevel(v.slice(1, v.lastIndexOf(']')), ',').map(parseValue);
  }
  if (v.startsWith("'") || v.startsWith('"')) return v.slice(1, -1);
  if (v === 'true') return true;
  if (v === 'false') return false;
  const n = Number(v);
  return Number.isNaN(n) ? v : n;
}

function parseShard(fileName) {
  const src = readFileSync(join(ETS_DIR, fileName), 'utf8');
  const body = src.slice(src.indexOf('['));
  const objects = [];
  let depth = 0;
  let cur = '';
  let inStr = false;
  let q = '';
  for (const ch of body) {
    if (inStr) {
      if (depth >= 1) cur += ch;
      if (ch === q) inStr = false;
      continue;
    }
    if (ch === "'" || ch === '"') {
      inStr = true;
      q = ch;
      if (depth >= 1) cur += ch;
      continue;
    }
    if (ch === '{') {
      depth++;
      if (depth === 1) cur = '';
      else cur += ch;
      continue;
    }
    if (ch === '}') {
      depth--;
      if (depth === 0) {
        objects.push(cur);
        cur = '';
      } else {
        cur += ch;
      }
      continue;
    }
    if (depth >= 1) cur += ch;
  }
  return objects.map(block => {
    const dish = {};
    for (const entry of splitTopLevel(block, ',')) {
      const idx = entry.indexOf(':');
      if (idx < 0) continue;
      dish[entry.slice(0, idx).trim()] = parseValue(entry.slice(idx + 1));
    }
    return dish;
  });
}

let cachedDishes = null;

/** 读取四个分片并合并（与 LocalDishes.ets 的 concat 等价） */
export function loadDishes() {
  if (cachedDishes !== null) return cachedDishes;
  const all = [];
  for (const shard of ['LocalDishes_0.ets', 'LocalDishes_1.ets', 'LocalDishes_2.ets', 'LocalDishes_3.ets']) {
    all.push(...parseShard(shard));
  }
  cachedDishes = all;
  return all;
}

export function loadScenarios() {
  return JSON.parse(readFileSync(join(EVAL_DIR, 'scenarios.json'), 'utf8')).scenarios;
}
