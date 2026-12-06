import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/**
 * ApiKeyStore — API Key 的加密存储（E2）
 *
 * 为什么不再用 Preferences
 * ----------------------
 * Preferences 是明文落盘的（一个 XML）。API Key 是用户自己花钱买的凭据，
 * 明文躺在应用私有目录里，比"没有"更糟：任何拿到设备文件的人都能直接读走。
 * 鸿蒙的 Asset Store 由系统密钥库托管（硬件级加密、可按锁屏状态控制可访问性），
 * 这是存放密钥的正确位置。
 *
 * 存了什么、没存什么
 * ----------------
 * 只存 Key 本身（alias = dongchi_api_key）。模型名、baseUrl、开关仍是普通配置，
 * 继续走 Preferences —— 它们不是秘密，混进密钥库反而增加失败面。
 *
 * 迁移策略
 * ------
 * 老版本把 Key 写在 Preferences 的 api_key 字段里。init 时如果读到非空的旧值：
 *   ① 先写入 Asset Store
 *   ② **成功之后**才删除 Preferences 里的明文
 * 顺序不能反：先删后写，一旦密钥库失败，用户的 Key 就彻底没了。
 *
 * 失败时的降级（明确写出来，不藏）
 * ------------------------------
 * 若 Asset Store 不可用（24000001）或写入失败，会回落到 Preferences 并在日志里
 * 打出错误码与"明文存储"的警告。理由是"用户配了 Key 却不能用"比"Key 存在明文里"
 * 更影响可用性；但这条降级必须被记录下来，不能静默。
 */

/** Asset Store 里的唯一别名 */
const KEY_ALIAS = 'dongchi_api_key';

/** 错误码：asset already exists（重复写入时会返回） */
const ERR_ALREADY_EXISTS = 24000003;

export class ApiKeyStore {
  /** 上一次保存是否走了明文降级（供设置页提示，不影响业务） */
  private static lastSavedPlaintext: boolean = false;

  private static aliasBytes(): Uint8Array {
    return new util.TextEncoder().encodeInto(KEY_ALIAS);
  }

  private static toBytes(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private static fromBytes(data: Uint8Array): string {
    return util.TextDecoder.create('utf-8').decodeToString(data);
  }

  /** 读取 Key；不存在或读取失败返回空串（等同于"未配置"） */
  static async get(): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, ApiKeyStore.aliasBytes());
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const found: Array<asset.AssetMap> = await asset.query(query);
      if (found.length === 0) {
        return '';
      }
      const secret: asset.Value | undefined = found[0].get(asset.Tag.SECRET);
      if (secret === undefined) {
        return '';
      }
      return ApiKeyStore.fromBytes(secret as Uint8Array);
    } catch (err) {
      const e = err as BusinessError;
      Logger.warn('ApiKeyStore: 读取密钥失败 code=' + e.code + ' msg=' + e.message);
      return '';
    }
  }

  /**
   * 写入（或更新）Key。
   * @returns true = 已写入密钥库；false = 密钥库不可用，调用方需自行决定是否降级
   */
  static async save(key: string): Promise<boolean> {
    if (key === '') {
      await ApiKeyStore.remove();
      return true;
    }
    // 只允许电源开启后可读：不要求设备已解锁，避免后台任务读不到；
    // 但同步类型设为"不可导出"，避免密钥被随备份搬到别的设备。
    const attributes: asset.AssetMap = new Map();
    attributes.set(asset.Tag.SECRET, ApiKeyStore.toBytes(key));
    attributes.set(asset.Tag.ALIAS, ApiKeyStore.aliasBytes());
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_POWERED_ON);
    attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    attributes.set(asset.Tag.IS_PERSISTENT, false);

    try {
      await asset.add(attributes);
      ApiKeyStore.lastSavedPlaintext = false;
      return true;
    } catch (err) {
      const e = err as BusinessError;
      if (e.code === ERR_ALREADY_EXISTS) {
        // 已存在 → 改为更新
        try {
          const query: asset.AssetMap = new Map();
          query.set(asset.Tag.ALIAS, ApiKeyStore.aliasBytes());
          const update: asset.AssetMap = new Map();
          update.set(asset.Tag.SECRET, ApiKeyStore.toBytes(key));
          await asset.update(query, update);
          ApiKeyStore.lastSavedPlaintext = false;
          return true;
        } catch (err2) {
          const e2 = err2 as BusinessError;
          Logger.warn('ApiKeyStore: 更新密钥失败 code=' + e2.code + ' msg=' + e2.message);
          return false;
        }
      }
      Logger.warn('ApiKeyStore: 写入密钥失败 code=' + e.code + ' msg=' + e.message);
      return false;
    }
  }

  /** 删除 Key（用户清空设置时调用） */
  static async remove(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, ApiKeyStore.aliasBytes());
    try {
      await asset.remove(query);
    } catch (err) {
      const e = err as BusinessError;
      // 24000002 = not found：本来就没有，不算错误
      if (e.code !== 24000002) {
        Logger.warn('ApiKeyStore: 删除密钥失败 code=' + e.code + ' msg=' + e.message);
      }
    }
  }

  /** 上一次保存是否降级成了明文（供设置页显示提示） */
  static isLastSavedPlaintext(): boolean {
    return ApiKeyStore.lastSavedPlaintext;
  }

  static markPlaintextFallback(): void {
    ApiKeyStore.lastSavedPlaintext = true;
  }
}
