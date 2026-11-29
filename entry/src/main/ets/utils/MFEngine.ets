// MFEngine.ets - MusicFree 插件引擎（融合版：委托薄壳）
//
// 【融合版重构说明】
// 原为独立实现（自带 mf_host.html 沙箱 + 原生 HTTP 桥，570 行）。
// 融合版中，MusicFree 沙箱统一由 MFOH 既有 WebPluginExecutor + plugin_host.html 承担
//（协议同源，且 MFOH 版更完善：支持用户变量、库加载诊断、blob 降级）。
// 本文件退化为「保持 Sumy 调用面不变」的委托薄壳：
//   - 对外接口与原 MFEngine 完全一致（SourceManager 的 16 处调用零改动）
//   - 内部全部委托 WebPluginExecutor，并负责 MusicItem ↔ SongInfo 的形状翻译
//
// 调用面：getInstance / attachController / isMounted / mountPlugin / forget / rename
//         search / getPlayUrl / getLyric / lastError（静态）

import { webview } from '@kit.ArkWeb'
import { WebPluginExecutor } from '../plugin/WebPluginExecutor'
import { PluginInstanceInfo } from '../plugin/PluginTypes'
import { AppMeta } from '../core/AppMeta'
import type { SongInfo } from '../model/MusicModel'
import { playLog } from './PlayLog'

/** MusicFree 插件实例信息（与原 MFPluginInfo 字段保持一致） */
export interface MFPluginInfo {
  platform: string
  version: string
  srcUrl: string
  author: string
  methods: string[]
}

/**
 * 委托薄壳：MusicFree 插件调用面，内部委托 MFOH 的 WebPluginExecutor。
 *
 * 注意：WebPluginExecutor 的 pluginKey 是不透明键，且不支持 rename，
 * 因此本类维护「显示名 → 沙箱 key」映射，rename 只改宿主侧记录。
 */
export class MFEngine {
  private static inst: MFEngine | null = null

  static getInstance(): MFEngine {
    if (MFEngine.inst === null) {
      MFEngine.inst = new MFEngine()
    }
    return MFEngine.inst
  }

  /** 显示名 → 沙箱 key（rename 时保持沙箱 key 不变，只改显示名） */
  private nameToKey: Map<string, string> = new Map<string, string>()
  /** 显示名 → 实例信息 */
  private infoMap: Map<string, MFPluginInfo> = new Map<string, MFPluginInfo>()
  /** 最近一次错误（供自检/诊断展示） */
  static lastError: string = ''

  private constructor() {}

  /**
   * 绑定 controller（兼容原接口）。
   * 融合版中沙箱 controller 由 MFOH 的 Index.ets 直接绑定给 WebPluginExecutor，
   * 此处转发调用以兼容旧调用方（如仍有页面按旧范式绑定）。
   */
  attachController(controller: webview.WebviewController): void {
    WebPluginExecutor.getInstance().attachController(controller)
  }

  /** 是否已挂载 */
  isMounted(name: string): boolean {
    return this.nameToKey.has(name)
  }

  /** 卸载记录（沙箱实例仍保留，重挂载时覆盖同名 key） */
  forget(name: string): void {
    this.nameToKey.delete(name)
    this.infoMap.delete(name)
  }

  /**
   * 实例重命名：挂载时用临时名，挂载成功后改用插件声明的 platform 名。
   * WebPluginExecutor 不支持 rename，故只同步宿主侧映射（沙箱 key 不变）。
   */
  rename(oldName: string, newName: string): void {
    if (oldName === newName) {
      return
    }
    const key: string | undefined = this.nameToKey.get(oldName)
    if (key !== undefined) {
      this.nameToKey.delete(oldName)
      this.nameToKey.set(newName, key)
    }
    const info: MFPluginInfo | undefined = this.infoMap.get(oldName)
    if (info !== undefined) {
      this.infoMap.delete(oldName)
      this.infoMap.set(newName, info)
    }
  }

  /** 获取已挂载插件的方法列表 */
  getMethods(name: string): string[] {
    const info: MFPluginInfo | undefined = this.infoMap.get(name)
    return info !== undefined ? info.methods : []
  }

  /** 挂载插件源码并返回实例信息；失败抛错 */
  async mountPlugin(name: string, funcCode: string): Promise<MFPluginInfo> {
    const started: number = Date.now()
    try {
      const info: PluginInstanceInfo = await WebPluginExecutor.getInstance().mount(
        name, funcCode, AppMeta.appVersion)
      const mfInfo: MFPluginInfo = {
        platform: info.platform,
        version: info.version,
        srcUrl: info.srcUrl,
        author: info.author,
        methods: info.supportedMethods.slice(),
      }
      this.nameToKey.set(name, name)
      this.infoMap.set(name, mfInfo)
      playLog('MF引擎', `插件挂载成功: ${mfInfo.platform} v${mfInfo.version} 方法=${mfInfo.methods.length}个 耗时=${Date.now() - started}ms`)
      return mfInfo
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e)
      MFEngine.lastError = message
      throw new Error(message)
    }
  }

  /** 确保插件已挂载（未挂载时用配置源码挂载） */
  private async ensureMounted(name: string, funcCode: string): Promise<void> {
    if (this.nameToKey.has(name)) {
      return
    }
    await this.mountPlugin(name, funcCode)
  }

  /** 按「显示名 → 沙箱 key」调用插件方法，返回结果 JSON 字符串 */
  private async callMethod(name: string, method: string, args: Object[]): Promise<string> {
    const key: string | undefined = this.nameToKey.get(name)
    if (key === undefined) {
      throw new Error('插件未挂载: ' + name)
    }
    return await WebPluginExecutor.getInstance().callMethod(key, method, JSON.stringify(args))
  }

  /**
   * 搜索：调用插件 search(keyword, page, type)
   * MusicFree 结果字段：{id, title, artist, album, artwork, duration(ms), ...}
   */
  async search(name: string, funcCode: string, keyword: string): Promise<SongInfo[]> {
    await this.ensureMounted(name, funcCode)
    const methods: string[] = this.getMethods(name)
    if (methods.indexOf('search') < 0) {
      MFEngine.lastError = '插件未实现 search'
      return []
    }
    try {
      const raw: string = await this.callMethod(name, 'search', [keyword, 1, 'music'])
      const songs: SongInfo[] = []
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>
      const dataVal: Object | undefined = rec['data']
      if (dataVal instanceof Array) {
        const arr: Object[] = dataVal as Object[]
        for (let i = 0; i < arr.length; i++) {
          const item: Record<string, Object> = arr[i] as Record<string, Object>
          const song: SongInfo | null = MFEngine.mfItemToSong(item, name)
          if (song !== null) {
            songs.push(song)
          }
        }
      }
      return songs
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e)
      MFEngine.lastError = message
      playLog('MF引擎', `搜索失败 插件=${name}: ${message}`)
      return []
    }
  }

  /** MusicFree 搜索条目 → SongInfo */
  private static mfItemToSong(item: Record<string, Object>, pluginName: string): SongInfo | null {
    const strOf = (v: Object | undefined): string => {
      if (v === undefined || v === null) return ''
      return String(v)
    }
    const id: string = strOf(item['id'])
    const title: string = strOf(item['title']) || strOf(item['name'])
    if (id.length === 0 || title.length === 0) {
      return null
    }
    // artist 可能为字符串或数组
    let artist: string = ''
    const artistVal: Object | undefined = item['artist']
    if (artistVal instanceof Array) {
      const parts: string[] = []
      const arr: Object[] = artistVal as Object[]
      for (let i = 0; i < arr.length; i++) {
        const it: Object = arr[i]
        if (typeof it === 'string') {
          parts.push(it as string)
        } else {
          const rec: Record<string, Object> = it as Record<string, Object>
          const n: string = strOf(rec['name'])
          if (n.length > 0) parts.push(n)
        }
      }
      artist = parts.join('、')
    } else {
      artist = strOf(artistVal)
    }
    // album 可能为字符串或 {title}
    let album: string = ''
    const albumVal: Object | undefined = item['album']
    if (albumVal instanceof Array || typeof albumVal === 'string' || typeof albumVal === 'number') {
      album = strOf(albumVal)
    } else if (albumVal !== undefined && albumVal !== null) {
      const rec: Record<string, Object> = albumVal as Record<string, Object>
      album = strOf(rec['title'])
    }
    let cover: string = strOf(item['artwork']) || strOf(item['pic']) || strOf(item['img'])
    if (cover.startsWith('//')) cover = 'https:' + cover
    // duration 单位毫秒 → mm:ss
    let durNum: number = 0
    const durVal: Object | undefined = item['duration']
    if (typeof durVal === 'number') {
      durNum = durVal as number
    } else if (durVal !== undefined && durVal !== null) {
      durNum = Number.parseInt(String(durVal)) || 0
    }
    if (durNum > 3600) durNum = Math.floor(durNum / 1000)
    const durText: string = `${Math.floor(durNum / 60)}:${(durNum % 60).toString().padStart(2, '0')}`
    const song: SongInfo = {
      songId: id,
      songName: title,
      artist: artist,
      album: album,
      coverUrl: cover,
      source: 'custom_' + pluginName,
      playUrl: '',
      quality: '128kbps/' + durText,
      rawData: JSON.stringify(item),
    }
    return song
  }

  /** SongInfo → MusicFree musicItem（优先回传搜索时的原始条目） */
  private static songToMfItem(song: SongInfo, pluginName: string): Record<string, Object> {
    let item: Record<string, Object> = {}
    if (song.rawData && song.rawData.length > 0) {
      try {
        const parsed: Record<string, Object> = JSON.parse(song.rawData) as Record<string, Object>
        item = parsed
      } catch (_e) {
        item = {}
      }
    }
    item['id'] = song.songId
    item['platform'] = pluginName
    if (item['title'] === undefined || item['title'] === null || String(item['title']).length === 0) {
      item['title'] = song.songName
    }
    if (item['artist'] === undefined || item['artist'] === null || String(item['artist']).length === 0) {
      item['artist'] = song.artist
    }
    return item
  }

  /**
   * 取播放链接：调用插件 getMediaSource(musicItem, quality)
   * 返回 {url, headers?}；仅返回 url（headers 需求记入日志）
   */
  async getPlayUrl(name: string, funcCode: string, song: SongInfo): Promise<string> {
    await this.ensureMounted(name, funcCode)
    const methods: string[] = this.getMethods(name)
    if (methods.indexOf('getMediaSource') < 0) {
      MFEngine.lastError = '插件未实现 getMediaSource'
      return ''
    }
    const started: number = Date.now()
    try {
      const item: Record<string, Object> = MFEngine.songToMfItem(song, name)
      const raw: string = await this.callMethod(name, 'getMediaSource', [item, 'standard'])
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>
      const url: string = rec['url'] !== undefined && rec['url'] !== null ? String(rec['url']) : ''
      if (url.length === 0) {
        MFEngine.lastError = '取链返回空'
        playLog('MF引擎', `[取链] 返回空 url 插件=${name} 歌曲=${song.songName}-${song.artist} 耗时=${Date.now() - started}ms`)
        return ''
      }
      const headersVal: Object | undefined = rec['headers']
      if (headersVal !== undefined && headersVal !== null) {
        playLog('MF引擎', `[取链] 成功 url=${url.substring(0, 80)}（含播放 headers，当前播放器未设置，如无法播放请反馈）`)
      } else {
        playLog('MF引擎', `[取链] 成功 url=${url.substring(0, 80)} 耗时=${Date.now() - started}ms`)
      }
      return url
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e)
      MFEngine.lastError = message
      playLog('MF引擎', `[取链] 失败 插件=${name}: ${message}`)
      return ''
    }
  }

  /** 取歌词：调用插件 getLyric(musicItem)，返回 {rawLrc, translation?} */
  async getLyric(name: string, funcCode: string, song: SongInfo): Promise<string> {
    await this.ensureMounted(name, funcCode)
    const methods: string[] = this.getMethods(name)
    if (methods.indexOf('getLyric') < 0) {
      return ''
    }
    try {
      const item: Record<string, Object> = MFEngine.songToMfItem(song, name)
      const raw: string = await this.callMethod(name, 'getLyric', [item])
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>
      const rawLrcVal: Object | undefined = rec['rawLrc']
      if (rawLrcVal !== undefined && rawLrcVal !== null && String(rawLrcVal).length > 0) {
        return String(rawLrcVal)
      }
      const lrcVal: Object | undefined = rec['lrc']
      if (lrcVal !== undefined && lrcVal !== null && String(lrcVal).length > 0) {
        return String(lrcVal)
      }
      const lyricVal: Object | undefined = rec['lyric']
      if (lyricVal !== undefined && lyricVal !== null && String(lyricVal).length > 0) {
        return String(lyricVal)
      }
      return ''
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e)
      playLog('MF引擎', `[歌词] 失败 插件=${name}: ${message}`)
      return ''
    }
  }
}
