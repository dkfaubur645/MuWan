import { JsonUtil, JsonRecord, JsonArray } from '../utils/JsonUtil';
import { LOCAL_PLUGIN_PLATFORM, FAVORITE_SHEET_ID, FAVORITE_SHEET_TITLE } from '../common/Consts';

/**
 * Sumy（数据库版）备份识别与转换
 * Sumy WebDAV 备份结构与 MuWan 不同，落盘为数据库表的直出：
 *   { version, exportTime, tables: { favorite, playlist, playlist_song, local_music, play_history, app_setting } }
 * 转换目标为 MuWan 备份结构：
 *   { musicSheets: [{ sheet:{}, musicList: [] }] }
 * - favorite 行  -> 「我的收藏」歌单（按标题合并进本地默认歌单）
 * - playlist 行  -> 自建歌单（按标题合并/新建）
 * - playlist_song 行按 playlistId 归入对应歌单
 * 曲目字段映射：songId->id、source->platform、songName->title、coverUrl->artwork、playUrl->url；
 * rawData（原始条目 JSON）平铺保留插件字段，并整包写入 sumy_raw，保证 LX 音源取链无损。
 */
export class SumyBackup {
  /** MusicItem.extras 中携带原始 SongInfo 的键（与 SumyPluginExecutor 一致） */
  private static readonly RAW_KEY: string = 'sumy_raw';

  /** 是否为 Sumy 导出 Record（含 tables 且无 musicSheets） */
  static isSumyRecord(obj: JsonRecord | null): boolean {
    if (obj === null) {
      return false;
    }
    if (JsonUtil.recRecord(obj, 'tables') === null) {
      return false;
    }
    return JsonUtil.recArray(obj, 'musicSheets') === null;
  }

  /** 转换为 MuWan 备份 Record；非 Sumy 备份返回 null */
  static convert(raw: string): JsonRecord | null {
    const obj = JsonUtil.parseRecord(raw);
    if (obj === null || !SumyBackup.isSumyRecord(obj)) {
      return null;
    }
    const tables = JsonUtil.recRecord(obj, 'tables');
    if (tables === null) {
      return null;
    }
    const out: JsonRecord = {};
    out['musicSheets'] = SumyBackup.convertSheets(tables);
    return out;
  }

  private static convertSheets(tables: JsonRecord): JsonArray {
    const result: JsonArray = [];
    const songs = JsonUtil.recArray(tables, 'playlist_song');

    // 我的收藏（favorite 表）
    const favRows = JsonUtil.recArray(tables, 'favorite');
    if (favRows !== null && favRows.length > 0) {
      const sheetRec: JsonRecord = {
        'id': FAVORITE_SHEET_ID,
        'platform': LOCAL_PLUGIN_PLATFORM,
        'title': FAVORITE_SHEET_TITLE,
      };
      const entry: JsonRecord = {
        'sheet': sheetRec,
        'musicList': SumyBackup.convertRows(favRows),
      };
      result.push(entry);
    }

    // 自建歌单（playlist + playlist_song）
    const playlists = JsonUtil.recArray(tables, 'playlist');
    if (playlists !== null) {
      for (const o of playlists) {
        const p = JsonUtil.objToRecord(o);
        if (p === null) {
          continue;
        }
        const title = JsonUtil.recStr(p, 'name');
        if (title.length === 0) {
          continue;
        }
        const pid = JsonUtil.recStr(p, 'id');
        const sheetRec: JsonRecord = {
          'id': pid.length > 0 ? pid : title,
          'platform': LOCAL_PLUGIN_PLATFORM,
          'title': title,
        };
        const cover = JsonUtil.recStr(p, 'coverUrl');
        if (cover.length > 0) {
          sheetRec['coverImg'] = cover;
        }
        const createdAt = JsonUtil.recNum(p, 'createdAt');
        if (createdAt > 0) {
          sheetRec['createAt'] = createdAt;
        }
        const musicList: JsonArray = [];
        if (songs !== null) {
          for (const so of songs) {
            const sRec = JsonUtil.objToRecord(so);
            if (sRec === null) {
              continue;
            }
            if (JsonUtil.recStr(sRec, 'playlistId') !== pid) {
              continue;
            }
            musicList.push(SumyBackup.convertSong(sRec));
          }
        }
        const entry: JsonRecord = {
          'sheet': sheetRec,
          'musicList': musicList,
        };
        result.push(entry);
      }
    }
    return result;
  }

  private static convertRows(rows: Array<Object>): JsonArray {
    const list: JsonArray = [];
    for (const o of rows) {
      const rec = JsonUtil.objToRecord(o);
      if (rec === null) {
        continue;
      }
      list.push(SumyBackup.convertSong(rec));
    }
    return list;
  }

  /** Sumy 曲目行 -> MuWan 曲目 Record */
  private static convertSong(rec: JsonRecord): JsonRecord {
    const id = JsonUtil.recStr(rec, 'songId');
    const title = JsonUtil.recStr(rec, 'songName');
    const artist = JsonUtil.recStr(rec, 'artist');
    const album = JsonUtil.recStr(rec, 'album');
    const coverUrl = JsonUtil.recStr(rec, 'coverUrl');
    const playUrl = JsonUtil.recStr(rec, 'playUrl');
    const rawData = JsonUtil.recStr(rec, 'rawData');
    const platform = SumyBackup.normalizePlatform(JsonUtil.recStr(rec, 'source'));

    const out: JsonRecord = {};
    // 原始条目平铺保留（songmid/hash/albumId 等插件字段，回传插件时随 extras 一并带上）
    if (rawData.length > 0) {
      const parsed = JsonUtil.parseRecord(rawData);
      if (parsed !== null) {
        for (const k of Object.keys(parsed)) {
          out[k] = parsed[k];
        }
      }
    }
    out['id'] = id;
    out['platform'] = platform;
    out['title'] = title;
    out['artist'] = artist;
    out['album'] = album;
    out['artwork'] = coverUrl;
    if (playUrl.length > 0) {
      out['url'] = playUrl;
    }
    // LX 音源取链依赖完整 SongInfo：整包写入 sumy_raw（rawData 无损往返）
    const songRec: JsonRecord = {
      'songId': id,
      'songName': title,
      'artist': artist,
      'album': album,
      'coverUrl': coverUrl,
      'source': platform,
      'playUrl': playUrl,
      'rawData': rawData,
    };
    out[SumyBackup.RAW_KEY] = JsonUtil.safeStringify(songRec);
    return out;
  }

  /** Sumy 音源名归一化为 MuWan platform：去掉 custom_ 前缀，本地/网盘归入本地音乐 */
  private static normalizePlatform(source: string): string {
    if (source === 'local' || source === 'webdav') {
      return LOCAL_PLUGIN_PLATFORM;
    }
    if (source.startsWith('custom_')) {
      return source.substring('custom_'.length);
    }
    return source;
  }
}
