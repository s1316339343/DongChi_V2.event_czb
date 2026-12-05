/**
 * ExternalLinkService — 把"App 自己做不了的事"交给能做的应用
 *
 * 为什么单独抽出来
 * ----------------
 * "点外卖"这类动作本质上是一次**外部交接**：懂吃不替用户下单，也不应该假装能下单。
 * 但旧实现弹的是"联网功能暂未开发，敬请期待"—— 用户已经做完决策、正想行动，
 * 却在最后一米被一道提示拦住，这是产品闭环上最刺眼的一个断点。
 *
 * 现在做的是三件真实、可失败、可兜底的事：
 *   ① 把要搜的词写进系统剪贴板（任何平台都能粘贴）；
 *   ② 尝试用系统浏览器打开该词的搜索结果（打不开也不影响第 ① 步）；
 *   ③ 把结果翻译成一句"现在该干什么"的提示。
 *
 * 设计上的取舍（写下来，别让后来者以为是偷懒）
 * --------------------------------------------
 * · **不硬编平台深链**：美团/饿了么没有公开可申请的搜索 API，写死的 scheme 在
 *   未安装或版本变更时会静默失败，评委与用户都只会看到"点了没反应"。
 * · **不伪造"已下单"**：交接完成即止，绝不伪造业务状态。
 * · **浏览器搜索而不是平台首页**：搜索结果页在任何设备上都能渲染；平台 H5 首页
 *   在移动端常弹"打开 App/下载"，反而比不做更差。
 * · 三个返回值全部对外暴露（copied / opened），调用方据此决定文案，
 *   提示文案不写死在本文件，避免同一动作在不同页面说法不一致。
 */
import { common, Want } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { UIContext } from '@kit.ArkUI';
import { Logger } from './Logger';
import { UiAction } from './UiAction';

/** 一次外部交接的结果，用于生成准确的提示文案 */
export interface HandoffResult {
  /** 关键词是否已写入剪贴板 */
  copied: boolean;
  /** 是否成功拉起浏览器搜索 */
  opened: boolean;
  /** 本次交接的关键词（提示文案要用） */
  keyword: string;
}

export class ExternalLinkService {
  /**
   * 复制文本到系统剪贴板。
   * 失败只记日志并返回 false —— 复制失败不该打断用户正在做的事。
   */
  static async copyText(text: string): Promise<boolean> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch (error) {
      Logger.error('ExternalLinkService: 写入剪贴板失败 ' + JSON.stringify(error));
      return false;
    }
  }

  /**
   * 用系统浏览器打开一个 http(s) 地址。
   * 通过 `viewData` + `browsable` 交给系统选择器，不指定具体浏览器。
   */
  static async openBrowser(context: common.UIAbilityContext, url: string): Promise<boolean> {
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      };
      await context.startAbility(want);
      return true;
    } catch (error) {
      Logger.error('ExternalLinkService: 拉起浏览器失败 ' + JSON.stringify(error));
      return false;
    }
  }

  /**
   * 交接：先复制关键词，再尝试打开该词的搜索结果。
   *
   * @param ui UIContext（用于取 UIAbilityContext）
   * @param keyword 交出去的关键词，例如"红烧肉 外卖"
   */
  static async handoff(ui: UIContext, keyword: string): Promise<HandoffResult> {
    const copied = await ExternalLinkService.copyText(keyword);
    let opened = false;
    try {
      const context = ui.getHostContext() as common.UIAbilityContext;
      const url = 'https://www.baidu.com/s?wd=' + encodeURIComponent(keyword);
      opened = await ExternalLinkService.openBrowser(context, url);
    } catch (error) {
      Logger.error('ExternalLinkService: 获取上下文失败 ' + JSON.stringify(error));
    }
    return { copied: copied, opened: opened, keyword: keyword } as HandoffResult;
  }

  /**
   * 统一把交接结果讲清楚：成功说成功、只复制了就说"去 App 粘"、全失败就说手动记。
   * 绝不出现"敬请期待"这类把断点藏起来的文案。
   */
  static toastHandoff(ui: UIContext, result: HandoffResult): void {
    const kw = '「' + result.keyword + '」';
    if (result.copied && result.opened) {
      UiAction.toast(ui, { message: '已复制' + kw + '，并在浏览器打开搜索结果' });
    } else if (result.copied) {
      UiAction.toast(ui, { message: '已复制' + kw + '，到外卖 / 菜谱 App 粘贴即可' });
    } else {
      UiAction.toast(ui, { message: '复制失败，请手动记下' + kw });
    }
  }
}
