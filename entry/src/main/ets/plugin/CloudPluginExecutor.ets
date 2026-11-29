import util from '@ohos.util';
import { JsonUtil } from '../utils/JsonUtil';
import { MusicItem, MediaSource } from '../common/model/MediaTypes';
import { appConfig } from '../core/AppConfig';
import { CLOUD_PLUGIN_PLATFORM } from '../common/Consts';
import { IPluginExecutor, PluginInstanceInfo } from './PluginTypes';

/**
 * 云端（WebDAV）插件执行器
 * 曲目由 WebDav.listCloudSongs 构造（platform = 「云端」，url 为直链），
 * getMediaSource 仅回填 Basic 鉴权头；cacheControl = no-store（不写媒体缓存，保证直链时效）
 */
export class CloudPluginExecutor implements IPluginExecutor {
  private static inst: CloudPluginExecutor | null = null;

  static get instance(): CloudPluginExecutor {
    if (CloudPluginExecutor.inst === null) {
      CloudPluginExecutor.inst = new CloudPluginExecutor();
    }
    return CloudPluginExecutor.inst;
  }

  mount(_pluginKey: string, _funcCode: string, _appVersion: string): Promise<PluginInstanceInfo> {
    const info = new PluginInstanceInfo();
    info.platform = CLOUD_PLUGIN_PLATFORM;
    info.version = '0.0.0';
    info.cacheControl = 'no-store';
    info.supportedMethods = ['getMediaSource'];
    return Promise.resolve(info);
  }

  async callMethod(_pluginKey: string, method: string, argsJson: string,
    _timeoutMs?: number): Promise<string> {
    if (method === 'getMediaSource') {
      const args = CloudPluginExecutor.parseArgs(argsJson);
      const item = CloudPluginExecutor.argMusicItem(args, 0);
      const src = CloudPluginExecutor.getMediaSource(item);
      return src === null ? 'null' : JsonUtil.safeStringify(src.toRecord());
    }
    throw new Error('method not found: ' + method);
  }

  /** 直链 + Basic 鉴权头（用户名/密码取自 WebDAV 配置） */
  private static getMediaSource(item: MusicItem): MediaSource | null {
    if (item.url.length === 0) {
      return null;
    }
    const src = new MediaSource();
    src.url = item.url;
    src.quality = 'standard';
    const auth = CloudPluginExecutor.basicAuth();
    if (auth.length > 0) {
      src.headers = { 'Authorization': auth };
    }
    return src;
  }

  /** Basic 鉴权头值（无配置返回空串）；内联计算，避免经 WebDav → Backup → PluginManager 形成循环依赖 */
  private static basicAuth(): string {
    const user = appConfig.getWebdavUsername();
    const pass = appConfig.getWebdavPassword();
    if (user.length === 0 && pass.length === 0) {
      return '';
    }
    const encoder = new util.TextEncoder();
    const u8 = encoder.encodeInto(user + ':' + pass);
    const helper = new util.Base64Helper();
    return 'Basic ' + helper.encodeToStringSync(u8);
  }

  private static argMusicItem(args: Array<Object | null>, idx: number): MusicItem {
    if (idx < args.length) {
      const rec = JsonUtil.objToRecord(args[idx]);
      if (rec !== null) {
        return MusicItem.fromRecord(rec);
      }
    }
    return new MusicItem();
  }

  private static parseArgs(argsJson: string): Array<Object | null> {
    const result: Array<Object | null> = [];
    const parsed = JsonUtil.parseAny(argsJson);
    if (typeof parsed === 'object' && parsed !== null && Array.isArray(parsed)) {
      const arr = parsed as Array<Object>;
      for (const it of arr) {
        result.push(it);
      }
    }
    return result;
  }
}
