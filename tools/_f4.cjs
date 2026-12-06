const fs = require('node:fs');
let n = 0;

// ---------- F4-1：在添加成功后触发脉冲 ----------
{
  const file = 'entry/src/main/ets/pages/StepThree.ets';
  let t = fs.readFileSync(file, 'utf8');
  const anchor = `        this.selectedIngredients = [...this.selectedIngredients, trimmed];
        // 用户手动添加食材时，自动取消"无食材"状态
        if (this.hasNoIngredients) {
          this.hasNoIngredients = false;
        }`;
  if (!t.includes(anchor)) {
    console.error('❌ 未命中 addCustomIngredient 主体');
    process.exit(1);
  }
  t = t.replace(anchor, `        this.selectedIngredients = [...this.selectedIngredients, trimmed];
        // 用户手动添加食材时，自动取消"无食材"状态
        if (this.hasNoIngredients) {
          this.hasNoIngredients = false;
        }
        // F4：添加成功 → 一次可见的缩放脉冲
        this.pulseAdded(trimmed);`);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  StepThree.ets : 添加后触发脉冲');
}

// ---------- F4-1 续：给已选食材标签加 scale ----------
{
  const file = 'entry/src/main/ets/pages/StepThree.ets';
  let t = fs.readFileSync(file, 'utf8');
  // 已选食材标签：找 ForEach(this.selectedIngredients
  const re = /(ForEach\(this\.selectedIngredients,[\s\S]{0,600}?\.onClick\(\(\) => \{\n\s*this\.removeIngredient\(item\);\n\s*\}\)\n\s*\})/;
  if (!re.test(t)) {
    console.error('❌ 未命中已选食材标签块');
    process.exit(1);
  }
  // 给该标签整体加 scale：仅当 item === lastAdded 时放大
  t = t.replace(re, (m) => m.replace(/\n(\s*)(\.backgroundColor|\.borderRadius|\.padding)/,
    '\n$1.scale({ x: this.lastAdded === item ? this.addedPulse : 1, y: this.lastAdded === item ? this.addedPulse : 1 })$1$2'));
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  StepThree.ets : 标签缩放绑定');
}

// ---------- F4-2：Recommend「换一批」列表位移动效 ----------
{
  const file = 'entry/src/main/ets/pages/Recommend.ets';
  let t = fs.readFileSync(file, 'utf8');
  // 状态
  const st = `  @State animTrigger: boolean = false;`;
  if (!t.includes(st)) {
    console.error('❌ 未命中 animTrigger 状态');
    process.exit(1);
  }
  t = t.replace(st, `  @State animTrigger: boolean = false;
  /** F4：「换一批」时的列表位移动画（0 → 8 → 0） */
  @State listShift: number = 0;`);
  // 结果落地后触发位移
  const re = /(\n\s*this\.dishes = result\.dishes\.map\(ai => Dish\.fromAiDish\(ai\)\);\n)/;
  if (!re.test(t)) {
    console.error('❌ 未命中 dishes 赋值处');
    process.exit(1);
  }
  t = t.replace(re, `$1        this.playListShift();
`);
  // 方法
  const me = `  private refreshConflictHint(): void {`;
  if (!t.includes(me)) {
    console.error('❌ 未命中 refreshConflictHint');
    process.exit(1);
  }
  t = t.replace(me, `  /**
   * F4：换一批的位移动画 —— 新结果从下方 8vp 淡入并归位。
   * 为什么不用淡入淡出就够了：换一批后内容几乎全变，纯淡入会让用户以为"没换"；
   * 一点垂直位移能明确表达"内容被替换了"。
   */
  private playListShift(): void {
    this.getUIContext().animateTo({ duration: 120, curve: Curve.EaseOut }, () => {
      this.listShift = 8;
    });
    this.getUIContext().animateTo({ duration: 260, delay: 60, curve: Curve.EaseOut }, () => {
      this.listShift = 0;
    });
  }

  private refreshConflictHint(): void {`);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  Recommend.ets : 换一批位移动画');
}

// ---------- F4-2 续：把 listShift 绑到列表容器 ----------
{
  const file = 'entry/src/main/ets/pages/Recommend.ets';
  let t = fs.readFileSync(file, 'utf8');
  const anchor = `        // 菜品推荐列表
        Scroll() {`;
  if (!t.includes(anchor)) {
    console.error('❌ 未命中列表容器');
    process.exit(1);
  }
  t = t.replace(anchor, `        // 菜品推荐列表（F4：换一批时整体下移 8vp 再归位）
        Scroll() {
          .translate({ y: this.listShift })`);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  Recommend.ets : 列表位移绑定');
}

console.log('共 ' + n + ' 处');
