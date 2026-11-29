import { LocalMusicExclusion } from '../core/LocalMusicExclusion';
import { localMusicSheet } from '../core/LocalMusicSheet';
import { musicSheet } from '../core/MusicSheet';
import { trackPlayer } from '../core/TrackPlayer';
import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../view/CommonNav';
import { CommonBlur, MenuItemParams } from '../view/CommonCom';
import { MusicRow } from '../view/MusicRow';
import { BatchSheetPicker } from '../view/BatchSheetPicker';
import {
  SongActionPopupContent, SongActionSheets, SongActionOps, songActionPopupOptions,
  SongActionContext, BatchSongActionSheet
} from '../view/SongActionPopup';
import { appState } from '../entryability/AppState';
import { sheetPreferType } from '../utils/BreakpointUtils';
import { MusicItem } from '../common/model/MediaTypes';
import { SheetItem } from '../common/model/SheetTypes';
import { MusicDataSource } from '../common/model/MusicDataSource';
import { StringDataSource } from '../common/model/StringDataSource';
import { MediaUtils } from '../utils/MediaUtils';
import { PathConst } from '../common/PathConst';
import { FileUtils } from '../utils/FileUtils';
import { ContextHolder } from '../common/ContextHolder';
import { DialogManager } from '../utils/DialogUtils';
import { MusicSortUtil } from '../view/MusicSortMenu';
import { showUiToast, thickImmersiveMaterial } from '../utils/UiUtils';
import { MenuUtils } from '../utils/MenuUtils';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { SUPPORT_LOCAL_MEDIA_TYPE } from '../common/Consts';

/** 排序菜单锚点 id（标题栏排序图标，HdsNavigation icon componentId） */
const SORT_ANCHOR_ID = 'local_music_sort_anchor';

/**
 * 本地音乐页：扫描用户下载目录得到的本地曲目。
 * 右上角菜单提供 导入本地音频 / 刷新 / 排序；
 * 分组标签 = 全部 + 文件所在子文件夹（长按标签可 扫描文件夹/编辑/删除）；
 * 条目 双击播放 / 长按与三点弹出歌曲操作悬浮弹窗（本地上下文），
 * 多选模式由弹窗顶部「多选/全选」进入，长按已选条目弹出批量操作弹窗。
 */
@ComponentV2
export struct LocalMusicPage {
  scroller: Scroller = new Scroller();
  /** 本地歌曲数 */
  @Local localCount: number = 0;
  /** 批量模式下已勾选的歌曲键（platform_id） */
  @Local batchSelected: Array<string> = [];
  /** 正在导入/扫描 */
  @Local scanning: boolean = false;
  /** 导入/扫描进行中的加载提示文案 */
  @Local scanningText: string = '正在扫描...';
  /** 单项操作弹窗（由被长按/点三点的条目作为宿主弹出） */
  @Local showActionPopup: boolean = false;
  @Local actionItem: MusicItem = new MusicItem();
  /** 「了解歌曲相关」歌曲操作面板（单项） */
  @Local showActionInfo: boolean = false;
  @Local actionInfoItem: MusicItem = new MusicItem();
  /** 单项「复制到歌单」选择器 */
  @Local showActionPicker: boolean = false;
  /** 多选模式下长按已选条目弹出的批量操作弹窗 */
  @Local showBatchSheet: boolean = false;
  /** 批量「复制到歌单」选择器 */
  @Local showBatchSheetPicker: boolean = false;
  /** 已选条目批量删除进行中 */
  @Local batchDeleting: boolean = false;
  /** 分组标签（全部 + 所在文件夹） */
  @Local folderTags: Array<string> = ['全部'];
  @Local selectedTag: string = '全部';
  /** 列表排序方式（仅影响显示顺序，不改动存储） */
  @Local sortKey: string = MusicSortUtil.KEY_DEFAULT;
  /** 记忆排序方式（页面退出重进保留；应用重启后恢复默认） */
  private static lastSortKey: string = MusicSortUtil.KEY_DEFAULT;

  /** 列表懒加载数据源 */
  private dataSource: MusicDataSource = new MusicDataSource();
  /** 分组标签懒加载数据源 */
  private tagSource: StringDataSource = new StringDataSource();

  aboutToAppear(): void {
    this.sortKey = LocalMusicPage.lastSortKey;
    localMusicSheet.onLocalSheetUpdated((): void => {
      this.refreshList();
    });
    this.refreshList();
  }

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  // ---------- 列表数据 ----------

  /** 刷新列表：合并磁盘上实际存在的子目录（含空文件夹）与曲目所在文件夹作为分组标签 */
  private refreshList(): void {
    const items = localMusicSheet.getMusicList();
    this.localCount = items.length;
    const base = PathConst.downloadPath.endsWith('/') ? PathConst.downloadPath : PathConst.downloadPath + '/';
    const folders: Array<string> = [];
    for (const item of items) {
      const localPath = MediaUtils.getLocalPath(item);
      const folder = localPath === null ? '' : LocalMusicPage.itemLocalFolder(localPath);
      if (folder.length > 0 && folders.indexOf(folder) === -1 &&
        PathConst.RESERVED_DOWNLOAD_FOLDERS.indexOf(folder) === -1) {
        folders.push(folder);
      }
    }
    for (const name of FileUtils.listDir(base)) {
      if (FileUtils.isDirectory(base + name) && folders.indexOf(name) === -1 &&
        PathConst.RESERVED_DOWNLOAD_FOLDERS.indexOf(name) === -1) {
        folders.push(name);
      }
    }
    this.folderTags = ['全部'].concat(folders);
    this.tagSource.reload(this.folderTags);
    if (this.selectedTag !== '全部' && folders.indexOf(this.selectedTag) === -1) {
      this.selectedTag = '全部';
    }
    const filtered: Array<MusicItem> = [];
    for (const item of items) {
      if (this.itemMatchesTag(item)) {
        filtered.push(item);
      }
    }
    const sorted = MusicSortUtil.sortItems(LocalMusicPage.dedupeByPath(filtered), this.sortKey);
    this.dataSource.clear();
    this.dataSource.appendData(sorted);
  }

  /** 按物理路径去重（兜底：存储层同文件双记录只在列表显示一条） */
  private static dedupeByPath(items: Array<MusicItem>): Array<MusicItem> {
    const seen: Record<string, boolean> = {};
    const result: Array<MusicItem> = [];
    for (const it of items) {
      const lp = MediaUtils.getLocalPath(it);
      if (lp === null || lp.length === 0) {
        result.push(it);
        continue;
      }
      const key = FileUtils.normalizePath(lp);
      if (seen[key] === true) {
        continue;
      }
      seen[key] = true;
      result.push(it);
    }
    return result;
  }

  /** 条目是否匹配当前选中的分组标签（按文件所在文件夹分组） */
  private itemMatchesTag(item: MusicItem): boolean {
    if (this.selectedTag === '全部') {
      return true;
    }
    const localPath = MediaUtils.getLocalPath(item);
    return localPath !== null && LocalMusicPage.itemLocalFolder(localPath) === this.selectedTag;
  }

  /** 本地文件在下载目录下的相对文件夹名（根目录返回空串） */
  private static itemLocalFolder(localPath: string): string {
    const p = FileUtils.normalizePath(localPath);
    const bases: Array<string> = [PathConst.downloadPath, PathConst.basePath + '/download/'];
    for (const base of bases) {
      const b = base.endsWith('/') ? base : base + '/';
      if (p.startsWith(b)) {
        const rel = p.substring(b.length);
        const idx = rel.lastIndexOf('/');
        return idx === -1 ? '' : rel.substring(0, idx);
      }
    }
    return '';
  }

  /** 切换分组标签：退出批量模式并按标签过滤列表 */
  private selectTag(tag: string): void {
    if (this.selectedTag === tag) {
      return;
    }
    this.selectedTag = tag;
    if (appState.isBatchMode) {
      this.exitBatchMode();
    }
    this.refreshList();
  }

  // ---------- 播放与单项操作 ----------

  /** 播放该曲目（以当前列表为播放队列） */
  private playItem(item: MusicItem): void {
    const playList = this.dataSource.getItems();
    if (playList.length === 0) {
      return;
    }
    trackPlayer.playWithReplacePlayList(item, playList).catch((_e: Object): void => {
      this.showToast('播放失败');
    });
  }

  private openActionPopup(item: MusicItem): void {
    this.actionItem = item.clone();
    this.showActionPopup = true;
  }

  /** 悬浮卡片菜单条目点击：先收起卡片，再执行动作或弹出二级弹窗 */
  private handleSongAction(key: string): void {
    const item = this.actionItem;
    this.showActionPopup = false;
    const toast = (msg: string): void => {
      this.showToast(msg);
    };
    switch (key) {
      case 'a':
        this.playItem(item);
        break;
      case 'b':
        SongActionOps.addNext(item, toast);
        break;
      case 'c':
        this.reorderItem(item);
        break;
      case 'd':
      case 'e':
        this.actionItem = item;
        setTimeout((): void => {
          this.showActionPicker = true;
        }, 160);
        break;
      case 'f':
        SongActionOps.share(item, toast);
        break;
      case 'g':
        this.actionInfoItem = item.clone();
        setTimeout((): void => {
          this.showActionInfo = true;
        }, 160);
        break;
      case 'h':
        SongActionOps.remove(SongActionContext.LOCAL, '', item, toast);
        break;
      case 'multi':
        this.enterBatchMode();
        this.toggleBatchSelect(item);
        break;
      case 'selectAll':
        this.enterBatchMode();
        this.toggleSelectAll();
        break;
      default:
        break;
    }
  }

  /** 调整歌曲位置：弹「跳转排序」对话框（展示当前位置），确认后移动到目标序号并持久化 */
  private reorderItem(item: MusicItem): void {
    const list = localMusicSheet.getMusicList();
    let cur = -1;
    for (let i = 0; i < list.length; ++i) {
      if (MediaUtils.isSameMediaItem(list[i], item)) {
        cur = i;
        break;
      }
    }
    if (cur === -1) {
      this.showToast('未找到该歌曲');
      return;
    }
    const total = list.length;
    DialogManager.sortJumpTitle = '调整歌曲位置';
    DialogManager.sortJumpValue = '';
    DialogManager.sortJumpMax = total;
    DialogManager.sortJumpCurrent = cur + 1;
    DialogManager.sortJumpTotal = total;
    DialogManager.sortJumpConfirm = (target: number): void => {
      this.applyReorder(cur, target);
    };
    DialogManager.OpenDialog('跳转排序');
  }

  private applyReorder(from: number, to: number): void {
    if (from === to) {
      return;
    }
    const list = localMusicSheet.getMusicList().slice();
    const moved = list.splice(from, 1)[0];
    list.splice(to, 0, moved);
    this.sortKey = MusicSortUtil.KEY_DEFAULT;
    LocalMusicPage.lastSortKey = MusicSortUtil.KEY_DEFAULT;
    localMusicSheet.updateMusicList(list).then((): void => {
      this.refreshList();
    }).catch((_e: Object): void => {
      this.showToast('调整位置失败');
    });
  }

  // ---------- 导入 / 扫描 ----------

  /** 选择本地音频文件（批量，最多 20 个） */
  private pickLocalAudio(): void {
    if (this.scanning) {
      this.showToast('正在处理中，请稍候');
      return;
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(ContextHolder.get());
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 20;
      options.fileSuffixFilters = SUPPORT_LOCAL_MEDIA_TYPE.slice();
      documentPicker.select(options).then((uris: Array<string>) => {
        if (uris.length === 0) {
          return;
        }
        this.copyUrisToDownloadDir(uris);
      }).catch((_e: Object): void => {
        this.showToast('选择文件失败');
      });
    } catch (error) {
      this.showToast('无法打开文件选择器');
    }
  }

  /** 将选中的音频文件复制到本地音乐目录，完成后自动导入（目录内已有的文件保留原子目录位置，不移动） */
  private copyUrisToDownloadDir(uris: Array<string>): void {
    this.scanning = true;
    this.scanningText = '正在导入音频...';
    this.showToast('正在导入 ' + uris.length.toString() + ' 个文件...');
    const base = PathConst.downloadPath.endsWith('/') ? PathConst.downloadPath : PathConst.downloadPath + '/';
    let ok = 0;
    let dup = 0;
    let inplace = 0;
    let fail = 0;
    for (const uri of uris) {
      let src: fs.File | null = null;
      try {
        // 选择器返回 file://docs/... URI，须经 fileUri 解析为真实路径，
        // 否则「已在目录内（含子目录）」判断失效，子目录文件被重复复制到根目录
        const normalized = FileUtils.resolveRealPath(uri);
        const name = FileUtils.getFileName(normalized);
        if (name.length === 0) {
          fail++;
          continue;
        }
        // 文件已在目录内（含子目录）：保留原位置不复制，仅清除排除并交给扫描入库
        if (normalized.startsWith(base) && normalized.length > base.length) {
          LocalMusicExclusion.clearExclusion(normalized);
          inplace++;
          continue;
        }
        const destName = FileUtils.escapeCharacter(name);
        const dest = base + destName;
        if (FileUtils.exists(dest)) {
          dup++;
          LocalMusicExclusion.clearExclusion(dest);
          continue;
        }
        src = fs.openSync(uri, fs.OpenMode.READ_ONLY);
        const destFile = fs.openSync(dest, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
        try {
          fs.copyFileSync(src.fd, destFile.fd);
          ok++;
          LocalMusicExclusion.clearExclusion(dest);
        } finally {
          fs.closeSync(destFile);
        }
      } catch (e) {
        fail++;
      } finally {
        if (src !== null) {
          fs.closeSync(src);
        }
      }
    }
    let summary: string;
    if (ok > 0 || inplace > 0) {
      summary = inplace > 0 ? '已导入 ' + inplace.toString() + ' 个' : '已复制 ' + ok.toString() + ' 个文件';
      if (inplace > 0 && ok > 0) {
        summary += '，复制 ' + ok.toString() + ' 个';
      }
      if (dup > 0) {
        summary += '，' + dup.toString() + ' 个已存在';
      }
      if (fail > 0) {
        summary += '，' + fail.toString() + ' 个失败';
      }
    } else {
      summary = dup > 0 ? '文件已存在，直接扫描入库' : '导入失败';
    }
    this.showToast(summary);
    if (ok > 0 || dup > 0 || inplace > 0) {
      this.performScanImport(LocalMusicPage.scanDirList(), '正在扫描本地音乐目录...');
    } else {
      this.scanning = false;
    }
  }

  /** 本地音乐目录 + 沙箱遗留目录 */
  private static scanDirList(): Array<string> {
    const dirs: Array<string> = [PathConst.downloadPath];
    const legacyDir = PathConst.basePath + '/download/';
    if (dirs.indexOf(legacyDir) === -1) {
      dirs.push(legacyDir);
    }
    return dirs;
  }

  /** 扫描入口（刷新/扫描文件夹）：单次预检统计「新文件」与「被移出跳过的文件」，
   * 弹确认窗后一次性导入 */
  private runScan(dirs: Array<string>, text: string): void {
    const excluded = LocalMusicExclusion.getExcludedFiles();
    const skippedExcluded: Array<string> = [];
    const filter = (filePath: string, _filename: string): boolean => {
      if (LocalMusicExclusion.isExcluded(excluded, filePath)) {
        skippedExcluded.push(FileUtils.normalizePath(filePath));
        return false;
      }
      return true;
    };
    const pending = localMusicSheet.collectPendingImports(dirs, filter);
    if (pending.length === 0 && skippedExcluded.length === 0) {
      this.showToast('扫描完成，没有发现新音频');
      return;
    }
    let message: string;
    if (pending.length > 0 && skippedExcluded.length > 0) {
      message = '扫描发现 ' + pending.length.toString() + ' 个新音频文件和 ' +
        skippedExcluded.length.toString() + ' 个已移出的音频文件，是否全部导入本地音乐？';
    } else if (pending.length > 0) {
      message = '扫描发现 ' + pending.length.toString() + ' 个新音频文件，是否导入本地音乐？';
    } else {
      message = '扫描发现 ' + skippedExcluded.length.toString() + ' 个已移出的音频文件，是否恢复导入本地音乐？';
    }
    DialogManager.ConfirmImport(message, (): void => {
      for (const p of skippedExcluded) {
        LocalMusicExclusion.clearExclusion(p);
      }
      this.scanning = true;
      this.performScanImport(dirs, text);
    });
  }

  /** 执行扫描导入（用户已确认，或「导入本地音频」等显式导入流程直接调用） */
  private performScanImport(dirs: Array<string>, text: string): void {
    this.scanningText = text;
    const before = localMusicSheet.getMusicList().length;
    const excluded = LocalMusicExclusion.getExcludedFiles();
    const filter = (filePath: string, _filename: string): boolean =>
      !LocalMusicExclusion.isExcluded(excluded, filePath);
    localMusicSheet.importLocal(dirs, filter).then((): void => {
      this.scanning = false;
      const added = localMusicSheet.getMusicList().length - before;
      this.showToast(added > 0 ? '导入完成，新增 ' + added.toString() + ' 首' : '导入完成');
    }).catch((_e: Object): void => {
      this.scanning = false;
      this.showToast('导入失败');
    });
  }

  /** 重新扫描本地音乐目录（含沙箱遗留目录）：预检后弹窗确认再导入 */
  private rescanLocalDir(): void {
    if (this.scanning) {
      this.showToast('正在扫描中，请稍候');
      return;
    }
    this.runScan(LocalMusicPage.scanDirList(), '正在扫描本地音乐目录...');
  }

  /** 扫描指定子文件夹：预检后弹窗确认再导入该文件夹（含嵌套子目录）内的音频 */
  private scanFolder(tag: string): void {
    if (this.scanning) {
      this.showToast('正在扫描中，请稍候');
      return;
    }
    const base = PathConst.downloadPath.endsWith('/') ? PathConst.downloadPath : PathConst.downloadPath + '/';
    const dir = base + tag;
    if (!FileUtils.isDirectory(dir)) {
      this.showToast('文件夹不存在');
      return;
    }
    this.runScan([dir], '正在扫描「' + tag + '」...');
  }

  // ---------- 标题栏菜单 ----------

  /** 标题栏菜单：导入本地音频 / 刷新 / 排序 */
  private titleMenus(): Array<HdsNavigationMenuItemOptions> {
    const menus: Array<HdsNavigationMenuItemOptions> = [];
    menus.push({
      content: {
        icon: $r('sys.symbol.plus'),
        label: '导入本地音频',
        action: (): void => {
          this.pickLocalAudio();
        }
      }
    });
    menus.push({
      content: {
        icon: $r('sys.symbol.arrow_clockwise'),
        label: '刷新',
        action: (): void => {
          this.rescanLocalDir();
        }
      }
    });
    menus.push({
      content: {
        icon: $r('sys.symbol.sort'),
        label: '排序',
        componentId: SORT_ANCHOR_ID,
        action: (): void => {
          this.openSortMenu();
        }
      }
    });
    return menus;
  }

  /** 打开排序菜单（仅影响当前列表显示顺序） */
  private openSortMenu(): void {
    const items: Array<MenuItemParams> = [];
    for (const opt of MusicSortUtil.OPTIONS) {
      const item = new MenuItemParams();
      item.label = opt.key === this.sortKey ? opt.label + ' ✓' : opt.label;
      item.onAction = (): void => {
        this.sortKey = opt.key;
        LocalMusicPage.lastSortKey = opt.key;
        this.refreshList();
      };
      items.push(item);
    }
    MenuUtils.Open(this.getUIContext(), SORT_ANCHOR_ID, items,
      { placement: Placement.BottomRight, systemMaterial: thickImmersiveMaterial() });
  }

  /** 标签长按/右键菜单：扫描文件夹 / 编辑（重命名文件夹）/ 删除（歌曲移回根目录后删空文件夹） */
  @Builder
  TagContextMenuBuilder(tag: string) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.magnifyingglass')),
        content: '扫描文件夹'
      })
        .onClick(() => {
          this.scanFolder(tag);
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')),
        content: '编辑'
      })
        .onClick(() => {
          this.editTag(tag);
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')),
        content: '删除'
      })
        .onClick(() => {
          this.confirmDeleteTag(tag);
        })
    }
    .menuItemDivider({ color: $r("sys.color.comp_divider"),
      strokeWidth: LengthMetrics.vp(0.5),
      startMargin: LengthMetrics.vp(2),
      endMargin: LengthMetrics.vp(2)})
  }

  /** 编辑标签：弹窗输入新名称（预填旧名），确认后重命名对应文件夹并同步记录 */
  private editTag(tag: string): void {
    DialogManager.downloadFolderValue = tag;
    DialogManager.downloadFolderConfirm = (newName: string): void => {
      this.doRenameTag(tag, newName);
    };
    DialogManager.OpenDialog('编辑标签');
  }

  /** 重命名标签文件夹：物理重命名 + 同步本地音乐记录的本地路径 */
  private async doRenameTag(oldName: string, newName: string): Promise<void> {
    const trimmed = newName.trim();
    if (trimmed.length === 0) {
      this.showToast('标签名不能为空');
      return;
    }
    const escaped = FileUtils.escapeCharacter(trimmed);
    if (escaped.length === 0) {
      this.showToast('标签名不能为空');
      return;
    }
    if (PathConst.RESERVED_DOWNLOAD_FOLDERS.indexOf(escaped) !== -1) {
      this.showToast('该名称为系统保留文件夹');
      return;
    }
    if (escaped === oldName) {
      DialogManager.CloseDialog();
      return;
    }
    const base = PathConst.downloadPath.endsWith('/') ?
      PathConst.downloadPath : PathConst.downloadPath + '/';
    const oldDir = base + oldName;
    const newDir = base + escaped;
    if (!FileUtils.isDirectory(oldDir)) {
      this.showToast('文件夹不存在');
      return;
    }
    if (FileUtils.exists(newDir)) {
      this.showToast('标签「' + escaped + '」已存在');
      return;
    }
    // 校验通过：显示 loading，让出主线程让 loading 渲染后再执行重命名
    appState.isDialogSaving = true;
    await new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, 300);
    });
    if (!FileUtils.renameDir(oldDir, newDir)) {
      appState.isDialogSaving = false;
      this.showToast('重命名失败');
      return;
    }
    let updated = 0;
    for (const it of localMusicSheet.getMusicList()) {
      const lp = MediaUtils.getLocalPath(it);
      if (lp !== null && LocalMusicPage.itemLocalFolder(lp) === oldName) {
        const fileName = FileUtils.getFileName(FileUtils.normalizePath(lp));
        const schemePath = FileUtils.addFileScheme(newDir + '/' + fileName);
        localMusicSheet.patchLocalPath(it, schemePath);
        updated++;
      }
    }
    appState.isDialogSaving = false;
    this.selectedTag = escaped;
    this.showToast('已重命名为「' + escaped + '」，更新 ' + updated.toString() + ' 首歌曲');
    this.refreshList();
    DialogManager.CloseDialog();
  }

  /** 删除标签（弹窗确认）：其中的本地音乐移回根目录，再删除空文件夹 */
  private confirmDeleteTag(tag: string): void {
    DialogManager.ConfirmDelete('删除标签「' + tag + '」后，其中的本地音乐将移回根目录', (): void => {
      this.doDeleteTag(tag);
    });
  }

  /** 删除标签：逐首移回根目录（不覆盖同名文件、跳过正在播放）→ 删除空文件夹 */
  private doDeleteTag(tag: string): void {
    const base = PathConst.downloadPath.endsWith('/') ?
      PathConst.downloadPath : PathConst.downloadPath + '/';
    const dir = base + tag;
    if (!FileUtils.isDirectory(dir)) {
      this.showToast('文件夹不存在');
      return;
    }
    let ok = 0;
    let fail = 0;
    let skipped = 0;
    for (const it of localMusicSheet.getMusicList()) {
      const lp = MediaUtils.getLocalPath(it);
      if (lp === null || LocalMusicPage.itemLocalFolder(lp) !== tag) {
        continue;
      }
      // 正在播放的歌曲移动文件会中断播放，跳过
      if (trackPlayer.isCurrentMusic(it)) {
        skipped++;
        continue;
      }
      const src = FileUtils.normalizePath(lp);
      const dest = base + FileUtils.getFileName(src);
      // 根目录存在同名文件：不覆盖，视为失败
      if (FileUtils.exists(dest)) {
        fail++;
        continue;
      }
      if (!FileUtils.moveFile(src, dest)) {
        fail++;
        continue;
      }
      localMusicSheet.patchLocalPath(it, FileUtils.addFileScheme(dest));
      ok++;
    }
    const removed = FileUtils.removeDirIfEmpty(dir);
    let message = '已将 ' + ok.toString() + ' 首移回根目录';
    if (fail > 0) {
      message += '，' + fail.toString() + ' 首失败（根目录存在同名文件）';
    }
    if (skipped > 0) {
      message += '，正在播放的 ' + skipped.toString() + ' 首已跳过';
    }
    if (!removed) {
      message += '；文件夹不为空，未删除';
    }
    this.showToast(message);
    this.selectedTag = '全部';
    this.refreshList();
  }

  // ---------- 多选模式 ----------

  private enterBatchMode(): void {
    if (this.localCount === 0) {
      this.showToast('暂无本地音乐');
      return;
    }
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
      appState.isBatchMode = true;
    });
    this.batchSelected = [];
  }

  private exitBatchMode(): void {
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
      appState.isBatchMode = false;
    });
    this.batchSelected = [];
  }

  private static itemKey(item: MusicItem): string {
    return item.platform + '_' + item.id;
  }

  private isSelected(item: MusicItem): boolean {
    return this.batchSelected.indexOf(LocalMusicPage.itemKey(item)) !== -1;
  }

  private toggleBatchSelect(item: MusicItem): void {
    const key = LocalMusicPage.itemKey(item);
    const next = this.batchSelected.slice();
    const idx = next.indexOf(key);
    if (idx === -1) {
      next.push(key);
    } else {
      next.splice(idx, 1);
    }
    this.batchSelected = next;
  }

  /** 全选/取消全选（按当前显示列表） */
  private toggleSelectAll(): void {
    const all: Array<string> = [];
    for (const item of this.dataSource.getItems()) {
      all.push(LocalMusicPage.itemKey(item));
    }
    this.batchSelected = all.length > 0 && this.batchSelected.length === all.length ? [] : all;
  }

  /** 勾选的歌曲实体列表（按列表顺序） */
  private selectedItems(): Array<MusicItem> {
    const result: Array<MusicItem> = [];
    for (const item of this.dataSource.getItems()) {
      if (this.isSelected(item)) {
        result.push(item);
      }
    }
    return result;
  }

  /** 用户自建歌单列表（不含默认收藏歌单） */
  private getUserSheets(): Array<SheetItem> {
    const result: Array<SheetItem> = [];
    for (const sheet of musicSheet.sheets) {
      if (sheet.id === musicSheet.defaultSheet.id) {
        continue;
      }
      result.push(sheet);
    }
    return result;
  }

  private openBatchSheetPicker(): void {
    if (this.selectedItems().length === 0) {
      this.showToast('请先勾选歌曲');
      return;
    }
    this.showBatchSheetPicker = true;
  }

  /** 批量复制到指定歌单（已存在的跳过） */
  private batchCopyToSheet(sheet: SheetItem): void {
    this.showBatchSheetPicker = false;
    const items = this.selectedItems();
    if (items.length === 0) {
      this.showToast('请先勾选歌曲');
      return;
    }
    const existing = musicSheet.getMusicList(sheet.id);
    const fresh: Array<MusicItem> = [];
    for (const it of items) {
      let found = false;
      for (const ex of existing) {
        if (MediaUtils.isSameMediaItem(ex, it)) {
          found = true;
          break;
        }
      }
      if (!found) {
        fresh.push(it);
      }
    }
    if (fresh.length === 0) {
      this.showToast('所选歌曲已在「' + sheet.title + '」中');
      return;
    }
    musicSheet.addMusic(sheet.id, fresh).then((): void => {
      this.showToast('已复制 ' + fresh.length.toString() + ' 首到「' + sheet.title + '」');
      this.exitBatchMode();
    }).catch((_e: Object): void => {
      this.showToast('操作失败');
    });
  }

  /** 批量删除：仅从本地音乐列表移除（文件保留，写入排除名单防止扫描复活） */
  private batchRemove(): void {
    const items = this.selectedItems();
    if (items.length === 0) {
      this.showToast('请先勾选歌曲');
      return;
    }
    this.showBatchSheet = false;
    DialogManager.ConfirmDelete('确定将选中的 ' + items.length.toString() +
      ' 首移出本地音乐列表吗？文件将保留在设备上，且不再被自动导入', (): void => {
      this.doBatchRemove(items);
    });
  }

  private async doBatchRemove(items: Array<MusicItem>): Promise<void> {
    this.batchDeleting = true;
    const removals: Array<Promise<void>> = [];
    for (const it of items) {
      LocalMusicExclusion.excludeItem(it);
      removals.push(localMusicSheet.removeMusic(it, false));
    }
    await Promise.all(removals);
    this.batchDeleting = false;
    this.exitBatchMode();
    this.showToast('已移出 ' + items.length.toString() + ' 首');
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('本地音乐', undefined, this.titleMenus(), undefined),
      isShowPlayBar: true,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset(),
      scroller: this.scroller,
      backPressed: (): boolean => {
        // 批量操作模式下返回键先退出批量模式
        if (appState.isBatchMode) {
          this.exitBatchMode();
          return true;
        }
        return false;
      }
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller }) {
          if (this.localCount > 0) {
            ListItem() {
              Text('本地音乐 · ' + this.localCount.toString())
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_secondary'))
                .width('100%')
                .margin({ top: 12, bottom: 4 })
            }

            // 分组标签（全部 + 所在文件夹；样式同主页推荐歌单标签条）
            if (this.folderTags.length > 1) {
              ListItem() {
                List({ space: 8 }) {
                  LazyForEach(this.tagSource, (tag: string) => {
                    ListItem() {
                      // 文件夹标签：长按/右键呼出 扫描文件夹/编辑/删除 菜单
                      if (tag !== '全部') {
                        Text(tag)
                          .TagChipStyle(this.selectedTag === tag, () => {
                            this.selectTag(tag);
                          })
                          .bindContextMenu(this.TagContextMenuBuilder(tag), ResponseType.LongPress)
                          .bindContextMenu(this.TagContextMenuBuilder(tag), ResponseType.RightClick)
                      } else {
                        Text(tag)
                          .TagChipStyle(this.selectedTag === tag, () => {
                            this.selectTag(tag);
                          })
                      }
                    }
                  }, (tag: string) => tag)
                }
                .listDirection(Axis.Horizontal)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
                .width('100%')
                .margin({ bottom: 4 })
              }
            }

            LazyForEach(this.dataSource, (item: MusicItem) => {
              ListItem() {
                Column() {
                  MusicRow({
                    item: item,
                    showDivider: true,
                    showCheckbox: appState.isBatchMode,
                    selected: this.isSelected(item),
                    showDuration: true,
                    showMore: true,
                    tapCount: appState.isBatchMode ? 1 : 2,
                    onTap: (): void => {
                      if (appState.isBatchMode) {
                        this.toggleBatchSelect(item);
                      } else {
                        this.playItem(item);
                      }
                    },
                    onMore: (): void => {
                      this.openActionPopup(item);
                    },
                    onLongPress: (): void => {
                      if (appState.isBatchMode) {
                        if (this.isSelected(item)) {
                          this.showBatchSheet = true;
                        } else {
                          this.toggleBatchSelect(item);
                        }
                        return;
                      }
                      this.openActionPopup(item);
                    }
                  })
                }
                .width('100%')
                .bindPopup(this.showActionPopup && MediaUtils.isSameMediaItem(this.actionItem, item),
                  songActionPopupOptions((): void => { this.SongActionMenu(); }, (): void => {
                    this.showActionPopup = false;
                  }))
              }
            }, (item: MusicItem, _index: number) => item.platform + '_' + item.id + '_' + item.artwork +
              item.title + '_' + item.artist + '_' + item.album +
              (appState.isBatchMode && this.isSelected(item) ? '_sel' : ''))
          } else {
            // 空态
            ListItem() {
              Column({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.folder'))
                  .fontSize(44)
                  .fontColor([$r('sys.color.icon_tertiary')])
                Text('暂无本地音乐')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                Text('通过右上角「导入本地音频」将设备上的音频加入本地音乐')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                  .textAlign(TextAlign.Center)
                  .padding({ left: 32, right: 32 })
              }
              .width('100%')
              .margin({ top: 48 })
              .alignItems(HorizontalAlign.Center)
            }
          }
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .contentStartOffset(appState.topRect + 55)
        .contentEndOffset(appState.bottomRect + (appState.isBatchMode ? 100 : 60))
        .padding({ left: 16, right: 16 })

        // 扫描/导入进行中：全屏半透明遮罩覆盖列表并阻断触摸
        if (this.scanning) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(32)
              .height(32)
              .color(appState.accentColor)
            Text(this.scanningText)
              .fontSize(14)
              .fontColor(Color.White)
              .maxLines(1)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor('#66000000')
          .hitTestBehavior(HitTestMode.Block)
          .transition(TransitionEffect.OPACITY)
        }

        // 多选模式底栏：仅展示已选数量（全选在长按弹窗顶部，取消由返回手势完成）
        if (appState.isBatchMode) {
          CommonBlur({ heightValue: appState.bottomRect + 64 }).position({ bottom: 0 })
            .transition(TransitionEffect.OPACITY)

          Row() {
            Text(this.batchDeleting ? '处理中…' :
              '已选 ' + this.batchSelected.length.toString() + ' 首歌曲')
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Blank()
          }
          .width('100%')
          .position({ bottom: 0 })
          .padding({ top: 14, left: 16, right: 16, bottom: appState.bottomRect + 12 })
          .transition(TransitionEffect.OPACITY)
        }

        // 批量「复制到歌单」选择器锚点（独立节点挂载半模态）
        Column()
          .width('100%')
          .height(0)
          .bindSheet(!!this.showBatchSheetPicker, this.BatchSheetPickerBuilder(), {
            scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
            dragBar: true, preferType: sheetPreferType(),
            onWillDisappear: () => {
              this.showBatchSheetPicker = false;
              appState.isForegroundBlur = false;
            },
            onWillAppear: () => {
              appState.isForegroundBlur = true;
            }
          })

        // 单项操作的二级弹窗（常驻挂载：「了解歌曲相关」面板 + 「复制到歌单」选择器）
        SongActionSheets({
          item: this.actionItem,
          context: SongActionContext.LOCAL,
          showInfo: this.showActionInfo,
          infoItem: this.actionInfoItem,
          showPicker: this.showActionPicker,
          onInfoClose: (): void => {
            this.showActionInfo = false;
          },
          onPickerClose: (): void => {
            this.showActionPicker = false;
          },
          onToast: (msg: string): void => {
            this.showToast(msg);
          }
        })

        // 多选模式下长按已选条目弹出的批量操作弹窗
        BatchSongActionSheet({
          show: this.showBatchSheet,
          context: SongActionContext.LOCAL,
          count: this.batchSelected.length,
          onClose: (): void => {
            this.showBatchSheet = false;
          },
          onCopy: (): void => {
            this.openBatchSheetPicker();
          },
          onMove: (): void => {},
          onChangeSource: (): void => {},
          onDelete: (): void => {
            this.batchRemove();
          }
        })
      }
      .width('100%')
      .height('100%')
    }
  }

  /** 悬浮卡片菜单内容：宿主为被长按/点三点的条目，弹窗出现在该条目正下方 */
  @Builder
  SongActionMenu() {
    SongActionPopupContent({
      item: this.actionItem,
      context: SongActionContext.LOCAL,
      onAction: (key: string): void => {
        this.handleSongAction(key);
      }
    })
  }

  /** 批量「复制到歌单」歌单选择半模态 */
  @Builder
  BatchSheetPickerBuilder() {
    BatchSheetPicker({
      sheets: this.getUserSheets(),
      onPick: (sheet: SheetItem): void => {
        this.batchCopyToSheet(sheet);
      }
    })
  }
}

/** 分组标签 chip 通用样式（选中态反色），点击切换选中标签 */
@Extend(Text)
function TagChipStyle(isSelected: boolean, onTap: () => void) {
  .fontSize(13)
  .maxLines(1)
  .fontColor(isSelected ? $r('sys.color.font_on') : $r('sys.color.font_secondary'))
  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
  .borderRadius(16)
  .backgroundColor(isSelected ? $r('sys.color.font_secondary') : $r('sys.color.comp_background_tertiary'))
  .onClick(() => {
    onTap();
  })
}
