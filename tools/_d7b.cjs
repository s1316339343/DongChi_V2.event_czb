const fs = require('node:fs');
let n = 0;

// ---------- 1) Dish 模型：带上 D5 来源字段 ----------
{
  const f = 'entry/src/main/ets/model/DishModel.ets';
  let t = fs.readFileSync(f, 'utf8');

  const a1 = `  /** 预计算的元信息文本（难度/时间/成本）— 避免每次渲染重复拼接 */
  metaText: string = '';`;
  if (!t.includes(a1)) { console.error('❌ 未命中 metaText 字段'); process.exit(1); }
  t = t.replace(a1, `  /** 预计算的元信息文本（难度/时间/成本）— 避免每次渲染重复拼接 */
  metaText: string = '';
  /** D5：成本是否来自用户回填（决定卡片上显示"来自你的记录"还是"估算值"） */
  cookCostFromUser: boolean = false;
  /** D5：用户回填次数 */
  userSamples: number = 0;`);
  n++;

  const a2 = `    /** 从推荐服务返回的 AiDish 创建展示模型 */
    static fromAiDish(ai: AiDish): Dish {
      return new Dish(
        ai.name, ai.icon, ai.time, ai.cost, ai.difficulty,
        // hasIngredients 是运行时派生值，可能未赋值 → 兜底 false
        ai.hasIngredients === undefined ? false : ai.hasIngredients,
        ai.cookTime, ai.deliveryTime,
        ai.cookCost, ai.deliveryCost, ai.reason,
        ai.requiredIngredients || []
      );
    }`;
  if (!t.includes(a2)) { console.error('❌ 未命中 fromAiDish 实现'); process.exit(1); }
  t = t.replace(a2, `    /** 从推荐服务返回的 AiDish 创建展示模型 */
    static fromAiDish(ai: AiDish): Dish {
      const dish = new Dish(
        ai.name, ai.icon, ai.time, ai.cost, ai.difficulty,
        // hasIngredients 是运行时派生值，可能未赋值 → 兜底 false
        ai.hasIngredients === undefined ? false : ai.hasIngredients,
        ai.cookTime, ai.deliveryTime,
        ai.cookCost, ai.deliveryCost, ai.reason,
        ai.requiredIngredients || []
      );
      // D5：把"这条数据从哪来"一起带过去，否则卡片上无法区分实测与估算
      dish.cookCostFromUser = ai.cookCostFromUser === undefined ? false : ai.cookCostFromUser;
      dish.userSamples = ai.userSamples === undefined ? 0 : ai.userSamples;
      return dish;
    }`);
  n++;
  fs.writeFileSync(f, t, 'utf8');
  console.log('  DishModel.ets : 2 处');
}

// ---------- 2) 推荐卡：成本下方加来源角标 ----------
{
  const f = 'entry/src/main/ets/pages/Recommend.ets';
  let t = fs.readFileSync(f, 'utf8');
  const a = `            Text(this.formatCookCost(dish.cookCost))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.state_success'))
              .margin({ top: 2 })`;
  if (!t.includes(a)) { console.error('❌ 未命中成本行'); process.exit(1); }
  t = t.replace(a, a + `

            // D7：成本来源角标（用户回填过就显示"来自你的 N 次记录"）
            Text(dish.cookCostFromUser ? ('来自你的 ' + dish.userSamples.toString() + ' 次记录') : '估算值')
              .fontSize(9)
              .fontColor(dish.cookCostFromUser ? '#2E7D32' : $r('app.color.text_light'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(dish.cookCostFromUser ? 'rgba(76,175,80,0.12)' : 'rgba(107,114,128,0.10)')
              .borderRadius(8)
              .margin({ top: 3 })`);
  n++;
  fs.writeFileSync(f, t, 'utf8');
  console.log('  Recommend.ets : 成本来源角标');
}

console.log('共 ' + n + ' 处');
