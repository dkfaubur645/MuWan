// SHMY 数据模型定义 - V1.0.3 多源聚合
// MusicModel.ets
//
// 音源可用性（2026-06 参考 HarmonyOS 实测）
//   KW 酷我   ── 搜索 ✅  播放 ✅  歌词 ⚠️
//   KG 酷狗   ── 搜索 ✅  播放 ✅  歌词 ✅
//   TX QQ音乐 ── 搜索 ✅  播放 ✅  歌词 ✅
//   WY 网易云 ── 搜索 ✅  播放 ✅  歌词 ✅
//   MG 咪咕   ── 搜索 ✅  播放 ✅  歌词 ✅

// 音源类型
export enum SourceType {
  KW = 'kw',  // 酷我
  KG = 'kg',  // 酷狗
  TX = 'tx',  // QQ音乐
  WY = 'wy',  // 网易云
  MG = 'mg',  // 咪咕
  SPOTIFY = 'spotify',  // Spotify
  CUSTOM = 'custom',  // 自定义音源
}

// 音源信息项接口
export interface SourceInfoItem {
  name: string
  codeName: string
  color: string
  enabled: boolean
}

// 音源配置 - V1.0.3 新增
export interface SourceConfig {
  sources: Record<string, SourceInfoItem>
  enabledSources: string[]
  customSourceUrl: string
}

// 歌词颜色项接口
export interface LyricsColorItem {
  label: string
  value: string
}

// 音源信息映射（V1.0.3 更新：5大内置音源全部启用）
export class SourceInfo {
  static readonly MAP: Record<string, SourceInfoItem> = {
    [SourceType.KW]: { name: '\u9177\u6211', codeName: '\u9177\u6211\u97F3\u4E50', color: '#FF9800', enabled: true },
    [SourceType.KG]: { name: '\u9177\u72D7', codeName: '\u9177\u72D7\u97F3\u4E50', color: '#2196F3', enabled: true },
    [SourceType.TX]: { name: 'QQ', codeName: 'QQ\u97F3\u4E50', color: '#4CAF50', enabled: true },
    [SourceType.WY]: { name: '\u7F51\u6613\u4E91', codeName: '\u7F51\u6613\u4E91\u97F3\u4E50', color: '#E53935', enabled: true },
    [SourceType.MG]: { name: '\u54AA\u5495', codeName: '\u54AA\u5495\u97F3\u4E50', color: '#9C27B0', enabled: true },
    [SourceType.SPOTIFY]: { name: 'Spotify', codeName: 'Spotify', color: '#1DB954', enabled: true },
    [SourceType.CUSTOM]: { name: '\u81EA\u5B9A\u4E49', codeName: '\u81EA\u5B9A\u4E49\u97F3\u6E90', color: '#607D8B', enabled: false },
    'local': { name: '\u672C\u5730', codeName: '\u672C\u5730\u97F3\u4E50', color: '#607D8B', enabled: true },
    // 自建 API 源
    'netease': { name: '\u7F51\u6613\u4E91', codeName: '\u7F51\u6613\u4E91\u97F3\u4E50', color: '#E53935', enabled: true },
    'qq': { name: 'QQ', codeName: 'QQ\u97F3\u4E50', color: '#4CAF50', enabled: true },
    'kugou': { name: '\u9177\u72D7', codeName: '\u9177\u72D7\u97F3\u4E50', color: '#2196F3', enabled: true },
    'kuwo': { name: '\u9177\u6211', codeName: '\u9177\u6211\u97F3\u4E50', color: '#FF9800', enabled: true },
    'migu': { name: '\u54AA\u5495', codeName: '\u54AA\u5495\u97F3\u4E50', color: '#9C27B0', enabled: true },
  }

  // 默认启用的音源列表（用于"全部"聚合搜索）
  static readonly DEFAULT_ENABLED: string[] = [
    SourceType.KW, SourceType.KG, SourceType.TX, SourceType.WY, SourceType.MG, SourceType.SPOTIFY,
  ]

  static getName(source: string): string {
    // 自定义源（custom_前缀）：直接显示源名称（如 custom_小我 → 小我）
    if (source.startsWith(SourceInfo.CUSTOM_PREFIX)) {
      return source.substring(SourceInfo.CUSTOM_PREFIX.length)
    }
    return SourceInfo.MAP[source]?.name ?? source
  }

  static getColor(source: string): string {
    // 自定义源：按名称哈希分配稳定彩色，不同源不同颜色
    if (source.startsWith(SourceInfo.CUSTOM_PREFIX)) {
      const name: string = source.substring(SourceInfo.CUSTOM_PREFIX.length)
      return SourceInfo.hashColor(name)
    }
    return SourceInfo.MAP[source]?.color ?? '#999999'
  }

  // 自定义源标识前缀（对应 SourceManager 中 'custom_' + config.name）
  static readonly CUSTOM_PREFIX: string = 'custom_'

  // 自定义源稳定取色：同一名称哈希到固定色板
  private static hashColor(name: string): string {
    const palette: string[] = [
      '#E53935', '#2196F3', '#4CAF50', '#FF9800', '#9C27B0',
      '#00ACC1', '#F4511E', '#8D6E63', '#5C6BC0', '#43A047',
      '#FB8C00', '#00897B', '#C0CA33', '#7E57C2', '#EC407A',
    ]
    let hash: number = 0
    for (let i = 0; i < name.length; i++) {
      hash = (hash * 31 + name.charCodeAt(i)) % 100000
    }
    return palette[hash % palette.length]
  }

  static getCodeName(source: string): string {
    if (source.startsWith(SourceInfo.CUSTOM_PREFIX)) {
      return source.substring(SourceInfo.CUSTOM_PREFIX.length)
    }
    return SourceInfo.MAP[source]?.codeName ?? source
  }

  /** 音源徽章缩写：kw→KW / kg→KG / tx→QQ / wy→WY / mg→MG（悬浮球筛选与徽章统一） */
  static getAbbr(source: string): string {
    if (source.startsWith(SourceInfo.CUSTOM_PREFIX)) {
      return source.substring(SourceInfo.CUSTOM_PREFIX.length)
    }
    const abbrMap: Record<string, string> = {
      'kw': 'KW', 'kuwo': 'KW', '酷我': 'KW',
      'kg': 'KG', 'kugou': 'KG', '酷狗': 'KG',
      'tx': 'QQ', 'qq': 'QQ', 'QQ': 'QQ',
      'wy': 'WY', 'netease': 'WY', '网易': 'WY', '163': 'WY',
      'mg': 'MG', 'migu': 'MG', '咪咕': 'MG',
    }
    const hit: string | undefined = abbrMap[source]
    if (hit !== undefined) {
      return hit
    }
    return source.toUpperCase()
  }

  static isEnabled(source: string): boolean {
    return SourceInfo.MAP[source]?.enabled ?? false
  }
}

// 源可用性状态（V1.1.0 新增）
// 播放失败（无法获取播放链接/播放报错）的源会被标记为不可用，
// 歌曲卡片上的音源标签据此显示灰度；播放成功后自动恢复彩色。
// V2.1.9：标记带时间戳，暂时性故障（网络超时/接口波动）1 小时后自动恢复，
// 避免一次网络波动导致音源被永久标灰（用户感知"音源缺失"）。兼容旧版 string[] 存储格式。
export class SourceStatus {
  static readonly STORAGE_KEY: string = 'unplayable_sources'
  static readonly UNPLAYABLE_TTL_MS: number = 60 * 60 * 1000

  // 标记某音源不可用（记录时间戳）
  static markUnplayable(source: string): void {
    if (!source) return
    const map: Map<string, number> = SourceStatus.getUnplayableMap()
    map.set(source, Date.now())
    SourceStatus.saveMap(map)
  }

  // 标记某音源可用（播放成功时调用，恢复彩色标签）
  static markPlayable(source: string): void {
    if (!source) return
    const map: Map<string, number> = SourceStatus.getUnplayableMap()
    if (map.delete(source)) {
      SourceStatus.saveMap(map)
    }
  }

  // 查询音源是否不可用（超过 TTL 自动恢复并清除记录）
  static isUnplayable(source: string): boolean {
    if (!source) return false
    const map: Map<string, number> = SourceStatus.getUnplayableMap()
    const t: number | undefined = map.get(source)
    if (t === undefined) {
      return false
    }
    if (Date.now() - t >= SourceStatus.UNPLAYABLE_TTL_MS) {
      map.delete(source)
      SourceStatus.saveMap(map)
      return false
    }
    return true
  }

  private static getUnplayableMap(): Map<string, number> {
    const json: Object | undefined = AppStorage.get(SourceStatus.STORAGE_KEY)
    const map: Map<string, number> = new Map<string, number>()
    if (typeof json !== 'string' || (json as string).length === 0) {
      return map
    }
    try {
      const arr: Object[] = JSON.parse(json as string) as Object[]
      if (arr instanceof Array) {
        for (let i = 0; i < arr.length; i++) {
          const item: Object = arr[i]
          if (typeof item === 'string') {
            // 兼容旧版 string[] 格式：旧标记视为已过期，下次查询自动清除并重新评估
            map.set(item as string, 0)
          } else if (item !== undefined && item !== null) {
            const rec: Record<string, Object> = item as Record<string, Object>
            const s: string = rec['source'] !== undefined && rec['source'] !== null ? String(rec['source']) : ''
            const t: number = Number(rec['time'] ?? 0)
            if (s.length > 0) {
              map.set(s, t)
            }
          }
        }
      }
    } catch (_e) {
    }
    return map
  }

  private static saveMap(map: Map<string, number>): void {
    const arr: Object[] = []
    map.forEach((t: number, source: string) => {
      const rec: UnplayableRecord = { source: source, time: t }
      arr.push(rec)
    })
    AppStorage.setOrCreate(SourceStatus.STORAGE_KEY, JSON.stringify(arr))
  }
}

// 音源不可用标记记录（带时间戳，支持 TTL 自动恢复）
interface UnplayableRecord {
  source: string
  time: number
}

// 歌曲信息（V1.0.3：新增 albumId/artistId 用于多平台播放）
export interface SongInfo {
  songId: string
  songName: string
  artist: string
  album: string
  coverUrl: string
  source: string
  playUrl: string
  quality?: string
  lyricUrl?: string
  // 本地音乐内嵌歌词文本（非 URL），为空时走 lyricUrl 在线获取
  lyric?: string
  // V1.0.3 新增：用于播放URL获取的额外参数
  albumId?: string
  artistId?: string
  hash?: string
  mid?: string
  // V1.2.0 新增：JS 插件源搜索返回的原始条目（供插件 getMusicUrl/getLyric 使用）
  rawData?: string
  // V2.1.0 新增：加入歌单的时间戳（毫秒），用于歌单排序（新在前/旧在前）
  addedAt?: number
}

// 搜索结果（同 SongInfo）
export type SearchResult = SongInfo

// 歌词行
export interface LyricLine {
  time: number   // 秒
  text: string
}

// 歌单
export interface Playlist {
  id: string
  name: string
  songCount: number
  createdAt: number
  updatedAt: number
  coverUrl: string
  sortOrder: number
}

// 应用设置
export interface AppSettings {
  theme: string
  customBackground: boolean
  customBackgroundPath: string
  useSystemFont: boolean
  fontSize: string
  autoPlay: boolean
  autoJumpDetail: boolean
  lyricsPosition: string
  rememberProgress: boolean
  autoStopOnOtherAudio: boolean
  desktopLyrics: boolean
  lockDesktopLyrics: boolean
  notificationCard: boolean
  multiLineLyrics: boolean
  lyricsSize: string
  lyricsColor: string
  lyricsBgOpacity: number
  // V1.0.3 新增
  enabledSources: string[]
  customSourceUrl: string
  // 自建 API 模式
  useSelfHostedApi: boolean
  selfHostedApiUrl: string
}

// 默认设置
export const DEFAULT_SETTINGS: AppSettings = {
  theme: 'light',
  customBackground: false,
  customBackgroundPath: '',
  useSystemFont: false,
  fontSize: 'standard',
  autoPlay: false,
  autoJumpDetail: false,
  lyricsPosition: 'center',
  rememberProgress: true,
  autoStopOnOtherAudio: false,
  desktopLyrics: false,
  lockDesktopLyrics: false,
  notificationCard: false,
  multiLineLyrics: false,
  lyricsSize: 'standard',
  lyricsColor: '#FFFFFF',
  lyricsBgOpacity: 50,
  enabledSources: SourceInfo.DEFAULT_ENABLED.slice(),
  customSourceUrl: '',
  useSelfHostedApi: false,
  selfHostedApiUrl: '',
}

// 桌面歌词颜色预设
export const LYRICS_COLORS: LyricsColorItem[] = [
  { label: '\u767D\u8272', value: '#FFFFFF' },
  { label: '\u5929\u84DD', value: '#64B5F6' },
  { label: '\u6D45\u7EFF', value: '#81C784' },
  { label: '\u6696\u6A59', value: '#FFB74D' },
  { label: '\u6DE1\u7C89', value: '#F48FB1' },
]

// 启动弹窗信息
export interface StartupInfo {
  version: string
  updateUrl: string
  updateContent: string[]
}

// 创建空 SongInfo 的辅助函数
export function createEmptySongInfo(): SongInfo {
  return {
    songId: '',
    songName: '',
    artist: '',
    album: '',
    coverUrl: '',
    source: '',
    playUrl: '',
  }
}
