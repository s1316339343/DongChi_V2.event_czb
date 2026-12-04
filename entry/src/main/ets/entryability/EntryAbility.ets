import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { resourceManager } from '@kit.LocalizationKit';

const DOMAIN = 0x0000;

/**
 * 把颜色资源解析成 '#AARRGGBB' 字符串。
 *
 * 为什么不能直接传 $r('app.color.x')：window.setWindowSystemBarProperties 的
 * 颜色字段类型是 string，不接受 Resource。而写死 '#FFF5F0' 又会让系统栏在深色
 * 模式下仍是浅色（与 app_bg 脱节）。折中做法是从 resourceManager 取出当前
 * 主题下的真实色值 —— 浅色/深色各自正确。
 */
function resolveColor(rm: resourceManager.ResourceManager, res: Resource): string {
  try {
    const argb: number = rm.getColorSync(res.id);
    return '#' + (argb >>> 0).toString(16).padStart(8, '0').toUpperCase();
  } catch (err) {
    hilog.error(DOMAIN, 'testTag', 'Failed to resolve color. Cause: %{public}s', JSON.stringify(err));
    return '#FFF5F0';
  }
}

/**
 * 配置系统导航栏和状态栏为沉浸式效果
 * @param win 主窗口实例
 * @param rm 资源管理器（用于按当前主题解析色值）
 */
function configureSystemBars(win: window.Window, rm: resourceManager.ResourceManager): void {
  try {
    // 设置应用为全屏布局，允许绘制到系统栏区域下方
    win.setWindowLayoutFullScreen(true);

    // 设置系统导航栏和状态栏颜色与应用背景融合
    win.setWindowSystemBarProperties({
      navigationBarColor: resolveColor(rm, $r('app.color.app_bg')),
      navigationBarContentColor: resolveColor(rm, $r('app.color.text_primary')),
      statusBarColor: resolveColor(rm, $r('app.color.app_bg')),
      statusBarContentColor: resolveColor(rm, $r('app.color.text_primary')),
    });
  } catch (err) {
    hilog.error(DOMAIN, 'testTag', 'Failed to configure system bars. Cause: %{public}s', JSON.stringify(err));
  }
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    // ==== 底部导航条沉浸适配：配置全屏布局 + 导航条颜色 ====
    try {
      const mainWindow = windowStage.getMainWindowSync();
      configureSystemBars(mainWindow, this.context.resourceManager);

      // 说明：此前这里注册了 avoidAreaChange 监听，但回调只打印日志、
      // 且从未 off() 注销（回调闭包持有 mainWindow 局部变量），属于纯泄漏。
      // 各页面统一使用 expandSafeArea + 固定底部间距适配，无需该监听。
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to setup window. Cause: %{public}s', JSON.stringify(err));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}