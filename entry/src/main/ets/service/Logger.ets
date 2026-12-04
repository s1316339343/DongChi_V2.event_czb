/**
 * Logger — 统一日志出口
 *
 * 为什么不再直接用 console.*：
 * 1. release 构建启用了 `-remove-log` 混淆规则（见 entry/obfuscation-rules.txt），
 *    该规则会把所有 `console.*` 语句直接删掉 —— 一旦用它打日志，正式包里就再也
 *    查不到任何上下文。hilog 不受该规则影响。
 * 2. `console.*` 在 OpenHarmony 上只是 hilog 的薄封装，但输出不受 domain/tag 约束，
 *    无法按模块过滤，抓日志时会和系统日志混在一起。
 * 3. 全项目统一走这里后，想接远端上报或改日志级别只需改一个文件。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';

/** 业务日志域（0x0001 为应用自定义域，避免与系统域冲突） */
const DOMAIN: number = 0x0001;
/** 统一 tag，便于 `hdc shell hilog -T DongChi` 过滤 */
const TAG: string = 'DongChi';

export class Logger {
  static debug(message: string): void {
    hilog.debug(DOMAIN, TAG, '%{public}s', message);
  }

  static info(message: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', message);
  }

  static warn(message: string): void {
    hilog.warn(DOMAIN, TAG, '%{public}s', message);
  }

  static error(message: string): void {
    hilog.error(DOMAIN, TAG, '%{public}s', message);
  }
}
