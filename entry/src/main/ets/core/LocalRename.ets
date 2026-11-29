import { MusicItem } from '../common/model/MediaTypes';
import { MediaUtils } from '../utils/MediaUtils';
import { FileUtils } from '../utils/FileUtils';
import { trackPlayer } from './TrackPlayer';
import { localMusicSheet } from './LocalMusicSheet';

/**
 * 本地音频文件重命名（原下载器内的文件命名工具，下载功能移除后独立保留）
 */

/** 简洁命名（歌曲名-歌手） */
export function simpleFilename(musicItem: MusicItem): string {
  const title = FileUtils.escapeCharacter(musicItem.title);
  const artist = FileUtils.escapeCharacter(musicItem.artist);
  if (title.length === 0 && artist.length === 0) {
    return '未知歌曲';
  }
  if (artist.length === 0) {
    return title.slice(0, 200);
  }
  return `${title}-${artist}`.slice(0, 200);
}

/** 单首歌曲转换为简洁命名：将本地文件重命名为「歌曲名-歌手.ext」，同名冲突追加序号，
 *  成功后同步本地音乐记录的本地路径；
 *  返回 1 成功 / 0 跳过（正在播放或已是简洁命名）/ -1 失败（无本地文件或重命名失败） */
export function renameToSimpleFilename(item: MusicItem): number {
  const lp = MediaUtils.getLocalPath(item);
  if (lp === null || lp.length === 0 || lp.startsWith('content://')) {
    return -1;
  }
  // 正在播放的歌曲重命名文件会中断播放，跳过
  if (trackPlayer.isCurrentMusic(item)) {
    return 0;
  }
  const src = FileUtils.normalizePath(lp);
  const dir = FileUtils.getDirectory(src);
  const slashIdx = src.lastIndexOf('/');
  const dotIdx = src.lastIndexOf('.');
  const ext = dotIdx > slashIdx && dotIdx !== -1 ? src.substring(dotIdx) : '';
  const simpleBase = simpleFilename(item);
  // 已是简洁命名（无冲突后缀）则跳过
  if (FileUtils.getFileName(src, true) === simpleBase) {
    return 0;
  }
  let dest = dir + '/' + simpleBase + ext;
  if (FileUtils.exists(dest)) {
    // 同名冲突：追加 (2) (3) …
    let dupIndex = 2;
    while (FileUtils.exists(dest) && dupIndex <= 999) {
      dest = dir + '/' + simpleBase + ' (' + dupIndex.toString() + ')' + ext;
      dupIndex++;
    }
  }
  if (FileUtils.exists(dest) || !FileUtils.renameFile(src, dest)) {
    return -1;
  }
  localMusicSheet.patchLocalPath(item, FileUtils.addFileScheme(dest));
  return 1;
}
