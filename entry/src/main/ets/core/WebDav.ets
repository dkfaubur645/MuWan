import util from '@ohos.util';
import deviceInfo from '@ohos.deviceInfo';
import { HttpClient } from '../infra/HttpClient';
import { appConfig } from './AppConfig';
import { Backup } from './Backup';
import { MusicItem } from '../common/model/MediaTypes';
import { CLOUD_AUDIO_EXTENSIONS, CLOUD_PLUGIN_PLATFORM } from '../common/Consts';

/** WebDAV 恢复结果 */
export class WebDavRestoreResult {
  /** 请求成功且拿到备份内容 */
  ok: boolean = false;
  /** 远端不存在备份文件 */
  notFound: boolean = false;
  /** 备份 JSON 文本 */
  data: string = '';
}

/** WebDAV 远端备份条目 */
export class WebDavBackupEntry {
  /** 备份文件名 */
  fileName: string = '';
  /** 文件大小（字节，未知为 -1） */
  size: number = -1;
}

/** 云端曲库歌单条目（WebDAV 配置目录下的子文件夹，或根目录自身音频） */
export class CloudPlaylistInfo {
  /** 歌单名称 */
  name: string = '';
  /** 相对云端根目录的路径（'' 为根目录；子目录形如 'Pop/'，保留 URL 编码） */
  dirPath: string = '';
  /** 音频数量（-1 表示未知） */
  songCount: number = -1;
}

/** PROPFIND 单条目 */
class CloudPropfindEntry {
  href: string = '';
  isDir: boolean = false;
}

/**
 * WebDAV 备份与恢复
 * 服务器地址（如 https://dav.example.com/dav/）+ 备份路径（可选），备份文件固定写在备份路径根目录下：
 * muwan_backup.json（与 Sumy 一致，每次备份覆盖同名文件）；
 * 认证方式为 Basic Auth（用户名/密码可留空）
 * 恢复走 Backup.resume：MuWan 备份与旧版 Sumy / 原版 MusicFree 备份均可（原版自动转换）
 */
export class WebDav {
  /** 备份文件名（与 Sumy 一致：固定名称，每次备份覆盖） */
  static readonly BACKUP_FILENAME: string = 'muwan_backup.json';
  /** 旧版（Sumy 时期）备份文件名：恢复时回退兼容 */
  static readonly LEGACY_SUMY_FILENAME: string = 'sumy_backup.json';
  /** 旧版（MusicFree 时期）备份前缀与固定名：历史多文件备份的列表/清理仍兼容 */
  static readonly BACKUP_PREFIX: string = 'musicfree-backup_';
  static readonly LEGACY_BACKUP_FILENAME: string = 'musicfree-backup.json';
  static readonly BACKUP_DIRNAME: string = 'musicfreeOH';
  /** 退出备份进行中标记（防重复触发） */
  private static exitBackupRunning: boolean = false;
  /** 最近一次 listBackups 失败原因（追加到提示中便于定位：网络失败 / HTTP 状态码） */
  static lastListError: string = '';

  /** 是否已配置服务器地址 */
  static isConfigured(): boolean {
    return appConfig.getWebdavUrl().trim().length > 0;
  }

  /** 备份文件名中的设备名：外部产品系列名（marketName），空时回退产品型号；剔除文件名非法字符 */
  private static deviceName(): string {
    let name = deviceInfo.marketName.trim();
    if (name.length === 0) {
      name = deviceInfo.productModel.trim();
    }
    return name.replace(/[\\/:*?"<>|\s]+/g, '_');
  }

  /** 生成备份文件名：musicfree-backup_yyyyMMdd_HHmmss_设备名.json */
  static backupFileName(): string {
    const d = new Date();
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    const stamp = d.getFullYear().toString() + p(d.getMonth() + 1) + p(d.getDate()) + '_' +
      p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
    return WebDav.BACKUP_PREFIX + stamp + '_' + WebDav.deviceName() + '.json';
  }

  /** 备份文件条目显示文本：时间戳+设备名文件转为「yyyy-MM-dd HH:mm:ss · 设备名」，其余（旧版固定名等）原样展示 */
  static displayTitle(fileName: string): string {
    if (!fileName.startsWith(WebDav.BACKUP_PREFIX) || !fileName.endsWith('.json')) {
      return fileName;
    }
    const stem = fileName.substring(WebDav.BACKUP_PREFIX.length, fileName.length - '.json'.length);
    // stem 结构：yyyyMMdd_HHmmss_设备名
    if (stem.length <= 16 || stem.charAt(8) !== '_' || stem.charAt(15) !== '_') {
      return fileName;
    }
    const dateStr = stem.substring(0, 8);
    const timeStr = stem.substring(9, 15);
    if (!/^\d{8}$/.test(dateStr) || !/^\d{6}$/.test(timeStr)) {
      return fileName;
    }
    return dateStr.substring(0, 4) + '-' + dateStr.substring(4, 6) + '-' + dateStr.substring(6, 8) + ' ' +
      timeStr.substring(0, 2) + ':' + timeStr.substring(2, 4) + ':' + timeStr.substring(4, 6) +
      ' · ' + stem.substring(16);
  }

  /** 字节数格式化（备份列表展示用；未知大小返回空串） */
  static formatSize(bytes: number): string {
    if (bytes <= 0) {
      return '';
    }
    const k = 1024;
    const sizes: Array<string> = ['B', 'KB', 'MB', 'GB'];
    const i = Math.min(Math.floor(Math.log(bytes) / Math.log(k)), sizes.length - 1);
    return (bytes / Math.pow(k, i)).toFixed(1) + sizes[i];
  }

  /** 生成备份 JSON 并 PUT 到 WebDAV（固定文件名 muwan_backup.json，同名覆盖，与 Sumy 一致） */
  static async backup(): Promise<boolean> {
    const headers = WebDav.authHeaders();
    headers['Content-Type'] = 'application/json';
    // 逐级创建远端目录（已存在时返回 405，忽略即可）
    await WebDav.ensureRemoteFolders();
    const text = Backup.backup();
    const resp = await HttpClient.requestWithBody(
      WebDav.folderUrl() + encodeURIComponent(WebDav.BACKUP_FILENAME), 'PUT', headers, text, 30000);
    return resp !== null && resp.statusCode >= 200 && resp.statusCode < 300;
  }

  /**
   * 备份完成后清理超限旧备份：带时间戳的备份仅保留最新 maxBackupCount 个（默认 10），
   * 其余按从旧到新删除；旧版固定名 musicfree-backup.json 不参与清理；失败静默
   */
  private static async pruneBackups(): Promise<void> {
    const limit = appConfig.getWebdavMaxBackupCount();
    const entries = await WebDav.listBackups();
    if (entries === null) {
      return;
    }
    // 列表按文件名倒序（新→旧），仅收集带时间戳前缀的备份
    const timestamped: Array<string> = [];
    for (const e of entries) {
      if (e.fileName.startsWith(WebDav.BACKUP_PREFIX)) {
        timestamped.push(e.fileName);
      }
    }
    for (let i = limit; i < timestamped.length; ++i) {
      await HttpClient.request(
        WebDav.folderUrl() + encodeURIComponent(timestamped[i]), 'DELETE', WebDav.authHeaders(), 15000);
    }
  }

  /**
   * 列出远端备份条目（PROPFIND Depth:1，含文件大小）
   * 按文件名倒序（时间戳前缀字典序即时间序，新备份在前，旧版固定名排在最后）；
   * 备份目录不存在（尚未备份过）返回空数组；网络/服务器错误返回 null
   */
  static async listBackups(): Promise<Array<WebDavBackupEntry> | null> {
    WebDav.lastListError = '';
    // 目录可能尚未创建（首次使用只配置未备份）：先逐级 MKCOL 兜底，避免 PROPFIND 落到不存在的集合上失败
    await WebDav.ensureRemoteFolders().catch((_e: Object): void => {
    });
    const headers = WebDav.authHeaders();
    headers['Depth'] = '1';
    headers['Content-Type'] = 'application/xml';
    const body = '<?xml version="1.0" encoding="utf-8"?>' +
      '<D:propfind xmlns:D="DAV:"><D:prop><D:displayname/><D:getcontentlength/></D:prop></D:propfind>';
    const resp = await HttpClient.requestWithBody(WebDav.folderUrl(), 'PROPFIND', headers, body, 15000);
    if (resp === null) {
      WebDav.lastListError = '网络请求失败';
      return null;
    }
    // 目录不存在（部分服务器 MKCOL 未生效或权限受限）：视为无备份而非错误
    if (resp.statusCode === 404) {
      return [];
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      WebDav.lastListError = 'HTTP ' + resp.statusCode.toString();
      return null;
    }
    const entries: Array<WebDavBackupEntry> = [];
    // 按 response 块解析（href 与文件大小配对；命名空间前缀因服务器而异，按通配处理）
    const blocks = resp.body.split(/<(?:[A-Za-z0-9_.-]+:)?response>/);
    for (const block of blocks) {
      const hrefMatch = block.match(/<(?:[A-Za-z0-9_.-]+:)?href>([^<]+)<\/(?:[A-Za-z0-9_.-]+:)?href>/);
      if (hrefMatch === null) {
        continue;
      }
      const href = hrefMatch[1];
      const raw = href.substring(href.lastIndexOf('/') + 1);
      if (raw.length === 0 || !raw.endsWith('.json')) {
        continue;
      }
      let name = raw;
      try {
        name = decodeURIComponent(raw);
      } catch (e) {
        name = raw;
      }
      const isBackup = name.startsWith(WebDav.BACKUP_PREFIX) || name === WebDav.LEGACY_BACKUP_FILENAME ||
        name === WebDav.BACKUP_FILENAME || name === WebDav.LEGACY_SUMY_FILENAME;
      if (!isBackup || entries.some((e: WebDavBackupEntry): boolean => e.fileName === name)) {
        continue;
      }
      const entry = new WebDavBackupEntry();
      entry.fileName = name;
      const sizeMatch = block.match(/<(?:[A-Za-z0-9_.-]+:)?getcontentlength>(\d+)<\/(?:[A-Za-z0-9_.-]+:)?getcontentlength>/);
      if (sizeMatch !== null) {
        entry.size = parseInt(sizeMatch[1], 10);
      }
      entries.push(entry);
    }
    entries.sort((a: WebDavBackupEntry, b: WebDavBackupEntry): number => b.fileName.localeCompare(a.fileName));
    return entries;
  }

  /** 从 WebDAV 拉取备份：优先固定名 muwan_backup.json，依次回退旧版 sumy_backup.json / musicfree-backup.json */
  static async restore(): Promise<WebDavRestoreResult> {
    const result = new WebDavRestoreResult();
    const candidates: Array<string> = [
      WebDav.BACKUP_FILENAME, WebDav.LEGACY_SUMY_FILENAME, WebDav.LEGACY_BACKUP_FILENAME
    ];
    for (const fileName of candidates) {
      const resp = await HttpClient.request(
        WebDav.folderUrl() + encodeURIComponent(fileName), 'GET', WebDav.authHeaders(), 30000);
      if (resp === null) {
        return result;
      }
      if (resp.statusCode === 404) {
        // 该文件名不存在：回退尝试下一个旧版文件名
        continue;
      }
      if (resp.statusCode >= 200 && resp.statusCode < 300 && resp.body.length > 0) {
        result.ok = true;
        result.data = resp.body;
      }
      return result;
    }
    result.notFound = true;
    return result;
  }

  /** 服务器地址（补齐结尾斜杠，不含备份路径） */
  static serverUrl(): string {
    const base = appConfig.getWebdavUrl().trim();
    return base.endsWith('/') ? base : base + '/';
  }

  /** 备份路径段（去首尾斜杠，空配置为空数组） */
  private static pathSegments(): Array<string> {
    const path = appConfig.getWebdavPath().trim();
    if (path.length === 0) {
      return [];
    }
    const parts: Array<string> = [];
    for (const seg of path.split('/')) {
      if (seg.length > 0) {
        parts.push(seg);
      }
    }
    return parts;
  }

  /** 备份目录完整地址：服务器地址 + 备份路径（各路径段单独做 URL 编码，兼容含空格/中文的文件夹名，
   *  如 坚果云 /Sumy Music；备份文件直接放在该目录下） */
  static folderUrl(): string {
    let url = WebDav.serverUrl();
    for (const seg of WebDav.pathSegments()) {
      url = url + encodeURIComponent(seg) + '/';
    }
    return url;
  }

  /** 云端曲库根目录名：配置路径最后一段，未配置时为「云端音乐」 */
  static cloudRootName(): string {
    const segs = WebDav.pathSegments();
    return segs.length > 0 ? segs[segs.length - 1] : '云端音乐';
  }

  /** 从完整 URL 提取路径部分（保留编码）；非完整 URL 时按相对路径处理 */
  private static urlPath(url: string): string {
    const schemeIdx = url.indexOf('://');
    if (schemeIdx < 0) {
      return url.startsWith('/') ? url : '/' + url;
    }
    const after = url.substring(schemeIdx + 3);
    const slashIdx = after.indexOf('/');
    return slashIdx < 0 ? '/' : after.substring(slashIdx);
  }

  /** href 相对 rootUrl 的路径（以 rootUrl 结尾斜杠为基准，保留原始编码） */
  private static relativePath(href: string, rootUrl: string): string {
    const h = WebDav.urlPath(href);
    const r = WebDav.urlPath(rootUrl);
    if (h.startsWith(r)) {
      return h.substring(r.length);
    }
    // 部分服务器未回显请求路径：退化为取根目录名之后的片段
    const segs = WebDav.pathSegments();
    for (let i = segs.length - 1; i >= 0; --i) {
      const markers: Array<string> = ['/' + encodeURIComponent(segs[i]) + '/', '/' + segs[i] + '/'];
      for (const marker of markers) {
        const idx = h.lastIndexOf(marker);
        if (idx >= 0) {
          return h.substring(idx + marker.length);
        }
      }
    }
    return h.startsWith('/') ? h.substring(1) : h;
  }

  /** href 最后一段（URL 解码后；解码失败返回原文） */
  private static lastSegment(href: string): string {
    const trimmed = href.endsWith('/') ? href.substring(0, href.length - 1) : href;
    const raw = trimmed.substring(trimmed.lastIndexOf('/') + 1);
    try {
      return decodeURIComponent(raw);
    } catch (e) {
      return raw;
    }
  }

  /** 名称是否为支持的云端音频 */
  static isAudioName(name: string): boolean {
    const lower = name.toLowerCase();
    for (const ext of CLOUD_AUDIO_EXTENSIONS) {
      if (lower.endsWith(ext)) {
        return true;
      }
    }
    return false;
  }

  /** PROPFIND Depth:1 列目录；失败抛错（携带可读原因） */
  private static async propfind(url: string): Promise<Array<CloudPropfindEntry>> {
    const headers = WebDav.authHeaders();
    headers['Depth'] = '1';
    headers['Content-Type'] = 'application/xml; charset=utf-8';
    const body = '<?xml version="1.0" encoding="utf-8"?>' +
      '<D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/><D:getcontentlength/></D:prop></D:propfind>';
    const resp = await HttpClient.requestWithBody(url, 'PROPFIND', headers, body, 20000);
    if (resp === null) {
      throw new Error('网络请求失败');
    }
    if (resp.statusCode === 401 || resp.statusCode === 403) {
      throw new Error('认证失败，请检查用户名/密码');
    }
    if (resp.statusCode === 404) {
      throw new Error('目录不存在，请检查路径配置');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new Error('HTTP ' + resp.statusCode.toString());
    }
    const entries: Array<CloudPropfindEntry> = [];
    const blocks = resp.body.split(/<(?:[A-Za-z0-9_.-]+:)?response>/);
    for (const block of blocks) {
      const hrefMatch = block.match(/<(?:[A-Za-z0-9_.-]+:)?href>([^<]+)<\/(?:[A-Za-z0-9_.-]+:)?href>/);
      if (hrefMatch === null) {
        continue;
      }
      const entry = new CloudPropfindEntry();
      entry.href = hrefMatch[1];
      entry.isDir = /<(?:[A-Za-z0-9_.-]+:)?collection\s*\/>/.test(block) || hrefMatch[1].endsWith('/');
      entries.push(entry);
    }
    return entries;
  }

  /** 统计某目录下的音频数量（失败返回 -1） */
  private static async countAudioInDir(dirUrl: string): Promise<number> {
    try {
      const entries = await WebDav.propfind(dirUrl);
      let count = 0;
      for (const e of entries) {
        if (!e.isDir && WebDav.isAudioName(WebDav.lastSegment(e.href))) {
          count++;
        }
      }
      return count;
    } catch (e) {
      return -1;
    }
  }

  /**
   * 列出云端歌单：配置目录下的子文件夹各为一个歌单，根目录下的音频合成一个歌单（置顶）
   * 网络/认证/路径错误抛错，由调用方转换为用户提示
   */
  static async listCloudPlaylists(): Promise<Array<CloudPlaylistInfo>> {
    const rootUrl = WebDav.folderUrl();
    const entries = await WebDav.propfind(rootUrl);
    const subDirs: Array<CloudPlaylistInfo> = [];
    let rootAudioCount = 0;
    for (const e of entries) {
      const rel = WebDav.relativePath(e.href, rootUrl);
      if (rel.length === 0) {
        continue;
      }
      if (e.isDir) {
        const info = new CloudPlaylistInfo();
        info.name = WebDav.lastSegment(rel);
        info.dirPath = rel;
        subDirs.push(info);
      } else if (WebDav.isAudioName(WebDav.lastSegment(rel))) {
        rootAudioCount++;
      }
    }
    const result: Array<CloudPlaylistInfo> = [];
    if (rootAudioCount > 0) {
      const root = new CloudPlaylistInfo();
      root.name = WebDav.cloudRootName();
      root.dirPath = '';
      root.songCount = rootAudioCount;
      result.push(root);
    }
    for (const p of subDirs) {
      p.songCount = await WebDav.countAudioInDir(rootUrl + p.dirPath);
      // 数量为 0 的空目录不展示（-1 表示统计失败，保留展示）
      if (p.songCount === 0) {
        continue;
      }
      result.push(p);
    }
    return result;
  }

  /**
   * 列出云端某目录下的音频曲目（Depth:1）
   * dirPath 为相对云端根目录的路径（'' 为根目录，子目录以 '/' 结尾）；playlistName 作为专辑名
   */
  static async listCloudSongs(dirPath: string, playlistName: string): Promise<Array<MusicItem>> {
    const entries = await WebDav.propfind(WebDav.folderUrl() + dirPath);
    const items: Array<MusicItem> = [];
    for (const e of entries) {
      if (e.isDir) {
        continue;
      }
      const fileName = WebDav.lastSegment(e.href);
      if (!WebDav.isAudioName(fileName)) {
        continue;
      }
      items.push(WebDav.buildCloudItem(e.href, fileName, playlistName));
    }
    items.sort((a: MusicItem, b: MusicItem): number => a.title.localeCompare(b.title));
    return items;
  }

  /** 由远端 href 构造可播放的绝对 URL（href 可能为绝对路径或相对路径） */
  private static absoluteUrl(href: string): string {
    if (href.startsWith('http://') || href.startsWith('https://')) {
      return href;
    }
    const originMatch = WebDav.serverUrl().match(/^https?:\/\/[^/]+/);
    const origin = originMatch !== null ? originMatch[0] : WebDav.serverUrl();
    return href.startsWith('/') ? origin + href : WebDav.folderUrl() + href;
  }

  /** 由文件名构造云端曲目（默认按「歌名 - 歌手」拆分，与 Sumy 默认一致） */
  private static buildCloudItem(href: string, fileName: string, playlistName: string): MusicItem {
    let stem = fileName;
    const dot = stem.lastIndexOf('.');
    if (dot > 0) {
      stem = stem.substring(0, dot);
    }
    let title = stem;
    let artist = '';
    const parts = stem.split('-');
    if (parts.length >= 2) {
      const first = parts[0].trim();
      const second = parts.slice(1).join('-').trim();
      if (first.length > 0 && second.length > 0) {
        title = first;
        artist = second;
      }
    }
    const item = new MusicItem();
    item.id = href;
    item.platform = CLOUD_PLUGIN_PLATFORM;
    item.title = title;
    item.artist = artist.length > 0 ? artist : '未知歌手';
    item.album = playlistName;
    item.url = WebDav.absoluteUrl(href);
    return item;
  }

  /** 逐级 MKCOL 创建备份路径目录（已存在时返回 405，忽略即可；“/” 根目录不创建） */
  private static async ensureRemoteFolders(): Promise<void> {
    let cur = WebDav.serverUrl();
    for (const seg of WebDav.pathSegments()) {
      cur = cur + encodeURIComponent(seg) + '/';
      await HttpClient.request(cur, 'MKCOL', WebDav.authHeaders(), 15000);
    }
  }

  /** 测试连接（设置页显式调用）：拿到 HTTP 响应且认证通过视为可达 */
  static async testConnection(): Promise<boolean> {
    if (!WebDav.isConfigured()) {
      return false;
    }
    return await WebDav.isReachable();
  }

  /** 服务器连通性探测（OPTIONS）：拿到 HTTP 响应且认证通过（非 401/403）视为可达 */
  private static async isReachable(): Promise<boolean> {
    const resp = await HttpClient.request(WebDav.serverUrl(), 'OPTIONS', WebDav.authHeaders(), 8000);
    if (resp === null) {
      return false;
    }
    return resp.statusCode !== 401 && resp.statusCode !== 403;
  }

  /** 彻底退出应用前自动备份（Ability onDestroy 触发）：开关开启 + 已配置服务器 + 服务器可达时执行，全程静默失败 */
  static async backupOnExit(): Promise<void> {
    if (WebDav.exitBackupRunning) {
      return;
    }
    if (!appConfig.getWebdavAutoBackupOnExit() || !WebDav.isConfigured()) {
      return;
    }
    WebDav.exitBackupRunning = true;
    try {
      if (await WebDav.isReachable()) {
        await WebDav.backup();
      }
    } catch (e) {
      // 退出路径不弹提示，静默失败
    } finally {
      WebDav.exitBackupRunning = false;
    }
  }

  /** Basic Auth 请求头 */
  private static authHeaders(): Record<string, string> {
    const headers: Record<string, string> = {};
    const user = appConfig.getWebdavUsername();
    const pass = appConfig.getWebdavPassword();
    if (user.length > 0 || pass.length > 0) {
      const encoder = new util.TextEncoder();
      const u8 = encoder.encodeInto(user + ':' + pass);
      const helper = new util.Base64Helper();
      headers['Authorization'] = 'Basic ' + helper.encodeToStringSync(u8);
    }
    return headers;
  }
}
