/**
 * UiAction — 轻提示与页面跳转的统一出口
 *
 * 解决的问题：
 * 1. `PromptAction.showToast` 在 ArkTS 里被标记为"可能抛异常"，散落在各页面直接调用
 *    会让每个页面都要自己写 try/catch，漏一个就是崩溃。这里集中兜底。
 * 2. 提示是 UI 框架能力，将来若换成自绘 Toast，只需改本文件。
 */
import { UIContext } from '@kit.ArkUI';
import { Logger } from './Logger';

/** 轻提示参数 */
export interface ToastOptions {
  message: string;
  duration?: number;
}

export class UiAction {
  /**
   * 弹出轻提示。
   *
   * 失败时只记日志：提示本身属于"锦上添花"，弹不出来也不该打断用户正在做的事，
   * 更不该在系统日志里留一个没有业务上下文的崩溃。
   *
   * @param ui UIContext
   * @param options 提示文案与时长（不传时长则用系统默认）
   */
  static toast(ui: UIContext, options: ToastOptions): void {
    try {
      if (options.duration === undefined) {
        ui.getPromptAction().showToast({ message: options.message });
      } else {
        ui.getPromptAction().showToast({ message: options.message, duration: options.duration });
      }
    } catch (error) {
      Logger.error('UiAction: 提示失败 ' + JSON.stringify(error));
    }
  }
}
