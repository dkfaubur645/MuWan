import { KVStore } from '../infra/KVStore';
import { JsonUtil, JsonRecord } from '../utils/JsonUtil';
import { HttpClient } from '../infra/HttpClient';
import { appConfig } from '../core/AppConfig';
import { pluginManager } from './PluginManager';
import { Plugin } from './Plugin';
import { InstallPluginResult } from './PluginTypes';
import { FileUtils } from '../utils/FileUtils';
import { PathConst } from '../common/PathConst';

/** 订阅源存储（storage KV，随备份清单自动备份） */
const SOURCE_STORE = 'storage';
const SOURCE_KEY = 'subscriptionSources';
/** 订阅源自定义名称存储（url -> 名称） */
const SOURCE_NAME_KEY = 'subscriptionSourceNames';
/** 已停用订阅源列表存储（url 数组；未列出的源默认启用） */
const SOURCE_DISABLED_KEY = 'subscriptionSourceDisabled';
/** 订阅源包含的插件名（url -> 插件名数组；同步安装时记录，供总开关级联） */
const SOURCE_PLUGINS_KEY = 'subscriptionSourcePlugins';
/** 被「总音源」开关关掉的插件名（url -> 插件名数组；开启时只恢复这些） */
const SOURCE_CLOSED_PLUGINS_KEY = 'subscriptionSourceClosedPlugins';

/** 订阅安装计数 */
export class InstallCount {
  success: number = 0;
  failed: number = 0;
}

/**
 * 订阅源管理（订阅源 = 聚合插件地址：.json 为插件列表，.js 为单个插件）
 * 供订阅源页面与插件页「同步订阅源」共用
 */
export class Subscriptions {
  /** 获取全部订阅源 */
  static getSources(): Array<string> {
    const raw = KVStore.getOrCreate(SOURCE_STORE).get(SOURCE_KEY);
    const parsed = JsonUtil.parseStringArray(raw);
    return parsed !== null ? parsed : [];
  }

  /** 订阅源是否启用（默认启用） */
  static isSourceEnabled(url: string): boolean {
    const disabled = JsonUtil.parseStringArray(KVStore.getOrCreate(SOURCE_STORE).get(SOURCE_DISABLED_KEY));
    return disabled === null || disabled.indexOf(url) === -1;
  }

  /** 设置订阅源启用/停用（停用的源不参与同步） */
  static setSourceEnabled(url: string, enabled: boolean): void {
    const store = KVStore.getOrCreate(SOURCE_STORE);
    const disabled = JsonUtil.parseStringArray(store.get(SOURCE_DISABLED_KEY));
    const list: Array<string> = disabled !== null ? disabled.slice() : [];
    const idx = list.indexOf(url);
    if (enabled) {
      if (idx !== -1) {
        list.splice(idx, 1);
      }
    } else if (idx === -1) {
      list.push(url);
    }
    store.set(SOURCE_DISABLED_KEY, JSON.stringify(list));
  }

  // ===== 总音源 ↔ 子音源 级联 =====

  /** 读取 url -> 名称数组 的映射（缺失返回空数组） */
  private static readNameMap(key: string, url: string): Array<string> {
    const rec = JsonUtil.parseRecord(KVStore.getOrCreate(SOURCE_STORE).get(key));
    if (rec === null) {
      return [];
    }
    const arr = JsonUtil.recArray(rec, url);
    if (arr === null) {
      return [];
    }
    const result: Array<string> = [];
    for (const it of arr) {
      if (typeof it === 'string' && result.indexOf(it) === -1) {
        result.push(it);
      }
    }
    return result;
  }

  /** 写入 url -> 名称数组（空数组表示清除该条） */
  private static writeNameMap(key: string, url: string, names: Array<string>): void {
    const store = KVStore.getOrCreate(SOURCE_STORE);
    const parsed = JsonUtil.parseRecord(store.get(key));
    const next: JsonRecord = {};
    if (parsed !== null) {
      for (const k of Object.keys(parsed)) {
        if (k !== url) {
          next[k] = parsed[k];
        }
      }
    }
    if (names.length > 0) {
      next[url] = names;
    }
    store.set(key, JsonUtil.safeStringify(next));
  }

  /** 某订阅源包含的插件名（同步安装时记录的映射） */
  static getSourcePluginNames(url: string): Array<string> {
    return Subscriptions.readNameMap(SOURCE_PLUGINS_KEY, url);
  }

  /** 记录订阅源包含的插件（同步安装成功后调用，用于总开关级联） */
  static recordSourcePlugins(url: string, pluginNames: Array<string>): void {
    if (url.length === 0 || pluginNames.length === 0) {
      return;
    }
    const merged = Subscriptions.readNameMap(SOURCE_PLUGINS_KEY, url).slice();
    for (const name of pluginNames) {
      if (merged.indexOf(name) === -1) {
        merged.push(name);
      }
    }
    Subscriptions.writeNameMap(SOURCE_PLUGINS_KEY, url, merged);
  }

  /**
   * 解析订阅源当前对应的插件：
   * 优先用同步时记录的「源 → 插件名」映射；映射缺失（旧数据 / 未同步）时，
   * 解析源的子插件 URL，再按插件的 srcUrl 反查。
   */
  static async resolveSourcePlugins(url: string): Promise<Array<Plugin>> {
    const result: Array<Plugin> = [];
    for (const name of Subscriptions.readNameMap(SOURCE_PLUGINS_KEY, url)) {
      const p = pluginManager.getByName(name);
      if (p !== null && result.indexOf(p) === -1) {
        result.push(p);
      }
    }
    if (result.length > 0) {
      return result;
    }
    const subUrls = await Subscriptions.resolveUrls(url);
    const pool: Array<string> = subUrls !== null ? subUrls.slice() : [];
    if (pool.length === 0 && url.endsWith('.js')) {
      pool.push(url);
    }
    if (pool.length === 0) {
      return result;
    }
    for (const p of pluginManager.getPlugins()) {
      const info = p.instanceInfo;
      const src = info !== null ? info.srcUrl : '';
      if (src.length > 0 && pool.indexOf(src) !== -1) {
        result.push(p);
      }
    }
    return result;
  }

  /**
   * 「总音源」开关的级联动作：
   * - 关闭：禁用该源下的全部子音源，并记下名单（不覆盖用户之前手动关掉的子音源状态）；
   * - 开启：只恢复名单内的子音源，清空名单。
   * 返回实际发生变化的子音源数量。
   */
  static async applySourceEnabled(url: string, enabled: boolean): Promise<number> {
    if (enabled) {
      const names = Subscriptions.readNameMap(SOURCE_CLOSED_PLUGINS_KEY, url);
      let count = 0;
      for (const name of names) {
        const p = pluginManager.getByName(name);
        if (p !== null && !pluginManager.isPluginEnabled(p)) {
          pluginManager.setPluginEnabled(p, true);
          count += 1;
        }
      }
      Subscriptions.writeNameMap(SOURCE_CLOSED_PLUGINS_KEY, url, []);
      return count;
    }
    const plugins = await Subscriptions.resolveSourcePlugins(url);
    const closed: Array<string> = [];
    for (const p of plugins) {
      if (pluginManager.isPluginEnabled(p)) {
        pluginManager.setPluginEnabled(p, false);
        closed.push(p.name);
      }
    }
    Subscriptions.writeNameMap(SOURCE_CLOSED_PLUGINS_KEY, url, closed);
    return closed.length;
  }

  /** 已启用的订阅源列表（同步只处理这些源） */
  static getEnabledSources(): Array<string> {
    const result: Array<string> = [];
    for (const url of Subscriptions.getSources()) {
      if (Subscriptions.isSourceEnabled(url)) {
        result.push(url);
      }
    }
    return result;
  }

  /** 校验订阅源地址：必须以 .js 或 .json 结尾 */
  static isValidSourceUrl(url: string): boolean {
    return url.endsWith('.js') || url.endsWith('.json');
  }

  /** 添加订阅源（新源置顶、去重），返回是否新增 */
  static addSource(url: string): boolean {
    const sources = Subscriptions.getSources();
    for (const s of sources) {
      if (s === url) {
        return false;
      }
    }
    const next = [url].concat(sources);
    KVStore.getOrCreate(SOURCE_STORE).set(SOURCE_KEY, JSON.stringify(next));
    return true;
  }

  /** 获取订阅源自定义名称（未设置返回空串） */
  static getSourceName(url: string): string {
    const rec = JsonUtil.parseRecord(KVStore.getOrCreate(SOURCE_STORE).get(SOURCE_NAME_KEY));
    return rec !== null ? JsonUtil.recStr(rec, url) : '';
  }

  /** 设置/清除订阅源自定义名称（空串清除） */
  static setSourceName(url: string, name: string): void {
    const store = KVStore.getOrCreate(SOURCE_STORE);
    const parsed = JsonUtil.parseRecord(store.get(SOURCE_NAME_KEY));
    const next: JsonRecord = {};
    if (parsed !== null) {
      for (const k of Object.keys(parsed)) {
        if (k !== url) {
          next[k] = parsed[k];
        }
      }
    }
    const trimmed = name.trim();
    if (trimmed.length > 0) {
      next[url] = trimmed;
    }
    store.set(SOURCE_NAME_KEY, JSON.stringify(next));
  }

  /** 更换订阅源地址（保留原位置并迁移自定义名称），新地址已存在时返回 false */
  static changeSourceUrl(oldUrl: string, newUrl: string): boolean {
    if (oldUrl === newUrl) {
      return true;
    }
    const sources = Subscriptions.getSources();
    for (const s of sources) {
      if (s === newUrl) {
        return false;
      }
    }
    const next: Array<string> = [];
    for (const s of sources) {
      next.push(s === oldUrl ? newUrl : s);
    }
    KVStore.getOrCreate(SOURCE_STORE).set(SOURCE_KEY, JSON.stringify(next));
    // 迁移自定义名称
    const name = Subscriptions.getSourceName(oldUrl);
    if (name.length > 0) {
      Subscriptions.setSourceName(oldUrl, '');
      Subscriptions.setSourceName(newUrl, name);
    }
    // 迁移启用状态
    if (!Subscriptions.isSourceEnabled(oldUrl)) {
      Subscriptions.setSourceEnabled(oldUrl, true);
      Subscriptions.setSourceEnabled(newUrl, false);
    }
    return true;
  }

  /** 删除订阅源（同时清理自定义名称、启用状态与级联记录） */
  static removeSource(url: string): void {
    const sources = Subscriptions.getSources();
    const next: Array<string> = [];
    for (const s of sources) {
      if (s !== url) {
        next.push(s);
      }
    }
    KVStore.getOrCreate(SOURCE_STORE).set(SOURCE_KEY, JSON.stringify(next));
    if (Subscriptions.getSourceName(url).length > 0) {
      Subscriptions.setSourceName(url, '');
    }
    if (!Subscriptions.isSourceEnabled(url)) {
      Subscriptions.setSourceEnabled(url, true);
    }
    Subscriptions.writeNameMap(SOURCE_PLUGINS_KEY, url, []);
    Subscriptions.writeNameMap(SOURCE_CLOSED_PLUGINS_KEY, url, []);
  }

  /** 备份导出：订阅源列表 + 自定义名称 + 本地导入源的沙箱文件内容 */
  static exportData(): JsonRecord {
    const rec: JsonRecord = {};
    const sources = Subscriptions.getSources();
    rec['sources'] = sources;
    const names = JsonUtil.parseRecord(KVStore.getOrCreate(SOURCE_STORE).get(SOURCE_NAME_KEY));
    if (names !== null) {
      rec['names'] = names;
    }
    // 本地导入的订阅源（file:// 沙箱路径）：嵌入文件内容，换设备恢复时重建
    const localFiles: Record<string, string> = {};
    for (const url of sources) {
      if (!url.startsWith('file://')) {
        continue;
      }
      const path = url.substring('file://'.length);
      const text = FileUtils.readFileText(path);
      if (text !== null && text.length > 0) {
        localFiles[FileUtils.getFileName(path)] = text;
      }
    }
    if (Object.keys(localFiles).length > 0) {
      rec['localFiles'] = localFiles;
    }
    const disabled = JsonUtil.parseStringArray(KVStore.getOrCreate(SOURCE_STORE).get(SOURCE_DISABLED_KEY));
    if (disabled !== null && disabled.length > 0) {
      rec['disabled'] = disabled;
    }
    return rec;
  }

  /** 从备份恢复：订阅源合并去重（保留本地顺序，新源追加），自定义名称覆盖写入，
   * 本地导入源的沙箱文件缺失时按备份内容重建 */
  static importData(rec: JsonRecord): void {
    const sources = JsonUtil.parseStringArray(JsonUtil.safeStringify(rec['sources']));
    if (sources !== null && sources.length > 0) {
      const existing = Subscriptions.getSources();
      const seen: Set<string> = new Set<string>(existing);
      const next: Array<string> = existing.slice();
      for (const url of sources) {
        if (!seen.has(url)) {
          seen.add(url);
          next.push(url);
        }
      }
      if (next.length !== existing.length) {
        KVStore.getOrCreate(SOURCE_STORE).set(SOURCE_KEY, JSON.stringify(next));
      }
    }
    const names = JsonUtil.objToRecord(rec['names']);
    if (names !== null) {
      for (const k of Object.keys(names)) {
        const n = JsonUtil.recStr(names, k);
        if (n.length > 0) {
          Subscriptions.setSourceName(k, n);
        }
      }
    }
    const localFiles = JsonUtil.objToRecord(rec['localFiles']);
    if (localFiles !== null) {
      FileUtils.checkAndCreateDir(PathConst.dataPath + 'subscriptions');
      for (const name of Object.keys(localFiles)) {
        const destPath = PathConst.dataPath + 'subscriptions/' + name;
        if (!FileUtils.exists(destPath)) {
          FileUtils.writeFileText(destPath, JsonUtil.recStr(localFiles, name));
        }
      }
    }
    const disabled = JsonUtil.parseStringArray(JsonUtil.safeStringify(rec['disabled']));
    if (disabled !== null) {
      for (const url of disabled) {
        Subscriptions.setSourceEnabled(url, false);
      }
    }
  }

  /** 解析订阅源为插件 URL 列表：.json 为插件列表，.js 为单插件；失败返回 null
   * file:// 前缀为本地导入的订阅源文件（沙箱路径），直接读文件内容 */
  static async resolveUrls(url: string): Promise<Array<string> | null> {
    let body: string | null = null;
    if (url.startsWith('file://')) {
      if (!url.endsWith('.json')) {
        return [url];
      }
      body = FileUtils.readFileText(url.substring('file://'.length));
      if (body === null) {
        return null;
      }
    } else if (url.endsWith('.json')) {
      const resp = await HttpClient.get(url, {
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
        'Expires': '0',
      });
      if (resp === null) {
        return null;
      }
      body = resp.body;
    } else {
      return [url];
    }
    const rec = JsonUtil.parseRecord(body);
    const plugins = rec !== null ? JsonUtil.recArray(rec, 'plugins') : null;
    if (plugins === null) {
      return null;
    }
    const urls: Array<string> = [];
    for (const item of plugins) {
      const itemRec = JsonUtil.objToRecord(item);
      const u = itemRec !== null ? JsonUtil.recStr(itemRec, 'url') : '';
      if (u.length > 0) {
        urls.push(u);
      }
    }
    return urls.length > 0 ? urls : null;
  }

  /** 安装一组插件 URL，返回成功/失败计数；sourceUrl 非空时记录「源 → 插件」映射（供总开关级联） */
  static async installUrls(urls: Array<string>, sourceUrl?: string): Promise<InstallCount> {
    const count = new InstallCount();
    const installedNames: Array<string> = [];
    for (const u of urls) {
      try {
        const r: InstallPluginResult =
          await pluginManager.installPluginFromUrl(u, appConfig.getNotCheckPluginVersion());
        if (r.success) {
          count.success++;
          if (r.pluginName.length > 0) {
            installedNames.push(r.pluginName);
          }
        } else {
          count.failed++;
        }
      } catch (e) {
        count.failed++;
      }
    }
    if (sourceUrl !== undefined && sourceUrl.length > 0 && installedNames.length > 0) {
      Subscriptions.recordSourcePlugins(sourceUrl, installedNames);
    }
    return count;
  }

  /** 同步单个订阅源（安装/更新其中的插件），返回状态文本 */
  static async syncSource(url: string): Promise<string> {
    const urls = await Subscriptions.resolveUrls(url);
    if (urls === null) {
      return '订阅源获取失败或格式不正确';
    }
    const count = await Subscriptions.installUrls(urls, url);
    return '更新完成：' + count.success.toString() + ' 个插件成功' +
      (count.failed > 0 ? '，' + count.failed.toString() + ' 个失败' : '');
  }

  /** 同步全部启用的订阅源，返回状态文本；onProgress 回调当前进度（done 从 0 开始） */
  static async syncAll(onProgress?: (done: number, total: number) => void): Promise<string> {
    const sources = Subscriptions.getEnabledSources();
    if (sources.length === 0) {
      return '暂无启用的订阅源';
    }
    const total = new InstallCount();
    for (let i = 0; i < sources.length; ++i) {
      if (onProgress !== undefined) {
        onProgress(i, sources.length);
      }
      const urls = await Subscriptions.resolveUrls(sources[i]);
      if (urls !== null) {
        const count = await Subscriptions.installUrls(urls, sources[i]);
        total.success += count.success;
        total.failed += count.failed;
      } else {
        total.failed++;
      }
    }
    if (onProgress !== undefined) {
      onProgress(sources.length, sources.length);
    }
    return '订阅同步完成：' + total.success.toString() + ' 个插件成功' +
      (total.failed > 0 ? '，' + total.failed.toString() + ' 个失败' : '');
  }
}
