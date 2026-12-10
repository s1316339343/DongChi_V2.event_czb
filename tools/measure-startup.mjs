#!/usr/bin/env node
/**
 * measure-startup.mjs — 启动期数据成本的实测（S8）
 *
 * 能量什么、不能量什么（先说清楚）
 * ---------------------------
 * **能**：数据层的启动成本——把 499 道菜的库解析成对象、以及"为每道菜构造详情对象"的成本。
 *        这两件事发生在模块初始化与首帧之间，是 E3（详情表按需构造）要优化掉的东西。
 * **不能**：真机冷启动耗时。那需要设备与 `hdc`/DevEco Profiler，本机没有设备。
 *        所以本脚本给出的是**数据层下界估计**，不是 App 冷启动时间——两者不能混写进文档。
 *
 * 为什么用 Node 复刻而不是读 ArkTS 文件
 * ---------------------------------
 * ArkTS 的 `const LOCAL_DISHES = [...]` 在运行时由引擎构造，其成本主要来自"字段数 × 条目数"，
 * 与在 Node 里解析同规模 JSON 后再映射成对象属于同一量级。因此用它做**相对比较**
 * （按需 vs 全量）是有意义的，做**绝对承诺**（"启动只需 X ms"）则不成立——脚本输出里也这样标注。
 *
 * 用法：node tools/measure-startup.mjs [--json]
 */
import { loadDishes } from './eval/lib/kitchen.mjs';

/** 与 DishDetailData.buildOne 同构的最小构造：步骤池 + 营养区间 + 食材列表 */
function buildOneDetail(dish) {
  const steps = [];
  const pool = ['热锅下油', '主料下锅翻炒', '调味出锅'];
  for (let i = 0; i < pool.length; i++) {
    steps.push({ order: i + 1, text: pool[i] + '（' + dish.name + '）', minutes: 3 + i });
  }
  return {
    dishName: dish.name,
    steps,
    nutrition: {
      calories: 350 + (dish.name.length * 7) % 250,
      protein: 12 + (dish.name.length % 16),
      fat: 8 + (dish.name.length % 12),
      carbs: 30 + (dish.name.length % 40),
      fiber: 2 + (dish.name.length % 5)
    },
    requiredIngredients: dish.requiredIngredients || [],
    tips: '少油少盐更健康（' + dish.name + '）'
  };
}

function timeIt(fn, rounds = 5) {
  // 预热一次，避免把 JIT 编译算进第一次测量
  fn();
  const samples = [];
  for (let i = 0; i < rounds; i++) {
    const t0 = process.hrtime.bigint();
    fn();
    const t1 = process.hrtime.bigint();
    samples.push(Number(t1 - t0) / 1e6);
  }
  samples.sort((a, b) => a - b);
  return { median: samples[Math.floor(samples.length / 2)], min: samples[0], max: samples[samples.length - 1] };
}

const dishes = loadDishes();
const n = dishes.length;

// 1) 数据解析（模块初始化成本的下界）
const parseCost = timeIt(() => {
  const raw = JSON.stringify(dishes);
  const back = JSON.parse(raw);
  const mapped = back.map((d) => ({
    name: d.name, icon: d.icon, category: d.category, timeRank: d.timeRank,
    budgetRank: d.budgetRank, cookCost: d.cookCost, deliveryCost: d.deliveryCost,
    requiredIngredients: d.requiredIngredients || []
  }));
  return mapped.length;
});

// 2) E3 之前：为全部 499 道预构造详情
const allCost = timeIt(() => {
  const out = [];
  for (const d of dishes) out.push(buildOneDetail(d));
  return out.length;
}, 3);

// 3) E3 之后：按需构造 1 条（首屏通常 3 条）
const oneCost = timeIt(() => buildOneDetail(dishes[0]), 20);
const threeCost = timeIt(() => {
  for (let i = 0; i < 3; i++) buildOneDetail(dishes[i]);
}, 20);

// 4) 常驻内存：全量预构造 vs 按需（E3 的收益主要体现在这里，而不是毫秒）
function retainedKb(buildAll) {
  if (global.gc) global.gc();
  const before = process.memoryUsage().heapUsed;
  let keep = buildAll ? dishes.map((d) => buildOneDetail(d)) : [buildOneDetail(dishes[0])];
  const after = process.memoryUsage().heapUsed;
  const kb = (after - before) / 1024;
  // 防止被优化掉
  if (keep.length === 0) console.log('unreachable');
  keep = null;
  return kb;
}
const memAllKb = retainedKb(true);
const memOneKb = retainedKb(false);

const out = {
  dishes: n,
  memAllKb: +memAllKb.toFixed(1),
  memOneKb: +memOneKb.toFixed(1),
  parseMs: +parseCost.median.toFixed(2),
  buildAllMs: +allCost.median.toFixed(2),
  buildOneMs: +oneCost.median.toFixed(3),
  buildThreeMs: +threeCost.median.toFixed(3),
  savedMs: +(allCost.median - threeCost.median).toFixed(2),
  savedPct: +(((allCost.median - threeCost.median) / allCost.median) * 100).toFixed(1)
};

if (process.argv.includes('--json')) {
  console.log(JSON.stringify(out, null, 2));
} else {
  console.log('=== 启动期数据成本（Node 复刻 · 下界估计，非真机冷启动）===');
  console.log(`菜品库规模            ${out.dishes} 道`);
  console.log(`数据解析（一次）        ${out.parseMs} ms`);
  console.log(`E3 之前：预构造全部详情   ${out.buildAllMs} ms`);
  console.log(`E3 之后：按需构造 3 条    ${out.buildThreeMs} ms（单条 ${out.buildOneMs} ms）`);
  console.log(`常驻内存：全量预构造     ${out.memAllKb} KB`);
  console.log(`常驻内存：按需（1 条）    ${out.memOneKb} KB`);
  console.log(`省下                  ${out.savedMs} ms（${out.savedPct}%）＋ 内存约 ${(out.memAllKb - out.memOneKb).toFixed(1)} KB`);
  console.log('');
  console.log('结论（据实）：数据层构造在毫秒以下，**启动时间不是 E3 的收益点**；');
  console.log('           E3 真正省的是常驻内存与"谁负责构造"的职责划分，写文档时不要写成提速。');
  console.log('');
  console.log('口径说明：');
  console.log('  · 这是"数据层"的测量，用于比较"全量预构造 vs 按需构造"，不是 App 冷启动时间；');
  console.log('  · 真机冷启动需设备：hdc shell aa start + hilog 计时，或 DevEco Profiler，本机无设备未执行；');
  console.log('  · 不要把这个数字写成"启动只需 X ms"——它不包含 ArkUI 布局、图片解码与首帧渲染。');
}
