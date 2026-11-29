import { CommonNav, titleBarOf } from '../view/CommonNav';
import { MusicRow } from '../view/MusicRow';
import { ListLoadingRow, EmptyStateBlock } from '../view/CommonCom';
import {
  SongActionPopupContent, SongActionSheets, SongActionOps, songActionPopupOptions, SongActionContext
} from '../view/SongActionPopup';
import { HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { MusicItem } from '../common/model/MediaTypes';
import { MusicDataSource } from '../common/model/MusicDataSource';
import { CloudSheetNavParams } from '../common/model/NavModels';
import { WebDav } from '../core/WebDav';
import { trackPlayer } from '../core/TrackPlayer';
import { appState } from '../entryability/AppState';
import { DialogManager } from '../utils/DialogUtils';
import { MediaUtils } from '../utils/MediaUtils';
import { showUiToast } from '../utils/UiUtils';

/**
 * 云端歌单详情页：我的页云端歌单区块点击进入
 * 目录曲目由 WebDav.listCloudSongs 拉取（单层，不做分页），播放走云端插件直链
 */
@ComponentV2
export struct CloudSheetPage {
  /** 页面标题（目录名/根目录名） */
  @Local title: string = '云端歌单';
  /** 加载中 */
  @Local loading: boolean = true;
  /** 加载失败 */
  @Local failed: boolean = false;
  /** 失败原因 */
  @Local errorMsg: string = '';
  /** 已加载曲目数 */
  @Local musicCount: number = 0;
  /** 单项操作悬浮弹窗（由被长按/点三点的歌曲行作为宿主弹出） */
  @Local showActionPopup: boolean = false;
  @Local actionItem: MusicItem = new MusicItem();
  /** 「了解歌曲相关」歌曲操作面板（单项） */
  @Local showActionInfo: boolean = false;
  @Local actionInfoItem: MusicItem = new MusicItem();
  /** 相对云端根目录的路径（'' 为根目录） */
  private dirPath: string = '';
  private dataSource: MusicDataSource = new MusicDataSource();
  private scroller: Scroller = new Scroller();
  /** 请求序号（仅应用最新一次请求的结果） */
  private reqSeq: number = 0;

  aboutToAppear(): void {
    this.dirPath = CloudSheetNavParams.dirPath;
    this.title = CloudSheetNavParams.title.length > 0 ? CloudSheetNavParams.title : WebDav.cloudRootName();
    this.load();
  }

  /** 加载云端曲目 */
  private load(): void {
    this.loading = true;
    this.failed = false;
    this.reqSeq++;
    const seq = this.reqSeq;
    WebDav.listCloudSongs(this.dirPath, this.title).then((items: Array<MusicItem>): void => {
      if (seq !== this.reqSeq) {
        return;
      }
      this.loading = false;
      this.dataSource.clear();
      this.dataSource.appendData(items);
      this.musicCount = this.dataSource.totalCount();
    }).catch((e: Object): void => {
      if (seq !== this.reqSeq) {
        return;
      }
      this.loading = false;
      this.failed = true;
      this.errorMsg = e instanceof Error ? e.message : '加载失败';
    });
  }

  /** 播放（以已加载列表为播放队列） */
  private playItem(item: MusicItem): void {
    const list = this.dataSource.getItems();
    if (list.length === 0) {
      return;
    }
    trackPlayer.playWithReplacePlayList(item, list).catch((_e: Object): void => {
      this.showToast('播放失败');
    });
  }

  /** 全部播放 */
  private playAll(): void {
    const list = this.dataSource.getItems();
    if (list.length === 0) {
      this.showToast(this.loading ? '加载中，请稍候' : '暂无歌曲');
      return;
    }
    trackPlayer.playWithReplacePlayList(list[0], list).catch((_e: Object): void => {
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
      case 'f':
        SongActionOps.share(item, toast);
        break;
      case 'g':
        this.actionInfoItem = item.clone();
        setTimeout((): void => {
          this.showActionInfo = true;
        }, 160);
        break;
      default:
        break;
    }
  }

  /** 调整歌曲位置（云端目录无服务端顺序，仅本次会话内生效） */
  private reorderItem(item: MusicItem): void {
    const list = this.dataSource.getItems();
    let cur = -1;
    for (let i = 0; i < list.length; ++i) {
      if (MediaUtils.isSameMediaItem(list[i], item)) {
        cur = i;
        break;
      }
    }
    if (cur === -1) {
      return;
    }
    const total = list.length;
    DialogManager.sortJumpTitle = '调整歌曲位置';
    DialogManager.sortJumpValue = '';
    DialogManager.sortJumpMax = total;
    DialogManager.sortJumpCurrent = cur + 1;
    DialogManager.sortJumpTotal = total;
    DialogManager.sortJumpConfirm = (target: number): void => {
      if (target === cur) {
        return;
      }
      const next = this.dataSource.getItems().slice();
      const moved = next.splice(cur, 1)[0];
      next.splice(target, 0, moved);
      this.dataSource.clear();
      this.dataSource.appendData(next);
    };
    DialogManager.OpenDialog('跳转排序');
  }

  /** 标题栏菜单：刷新 */
  private titleMenus(): Array<HdsNavigationMenuItemOptions> {
    return [{
      content: {
        icon: $r('sys.symbol.arrow_clockwise'),
        label: '刷新',
        action: (): void => {
          this.load();
        }
      }
    }];
  }

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf(this.title,
        this.musicCount > 0 ? this.musicCount.toString() + ' 首' : undefined, this.titleMenus()),
      scroller: this.scroller,
      doubleTapToTop: true,
      isShowPlayBar: true
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller }) {
          ListItem() {
            this.HeaderBuilder()
          }

          if (this.loading && this.musicCount === 0) {
            ListItem() {
              ListLoadingRow()
            }
          } else if (this.failed && this.musicCount === 0) {
            ListItem() {
              EmptyStateBlock({ icon: $r('sys.symbol.exclamationmark_circle'), message: this.errorMsg })
            }
          } else if (this.musicCount === 0) {
            ListItem() {
              EmptyStateBlock({ message: '该目录下暂无音频' })
            }
          } else {
            LazyForEach(this.dataSource, (item: MusicItem, index: number) => {
              ListItem() {
                this.MusicRowBuilder(item, index)
              }
            }, (item: MusicItem, _index: number) => item.platform + '_' + item.id)
          }
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .contentStartOffset(appState.topRect + 66)
        .contentEndOffset(appState.bottomRect + 60)

        // 单项操作的二级弹窗（常驻挂载：「了解歌曲相关」面板 + 「复制到歌单」选择器）
        SongActionSheets({
          item: this.actionItem,
          context: SongActionContext.CLOUD,
          showInfo: this.showActionInfo,
          infoItem: this.actionInfoItem,
          onInfoClose: (): void => {
            this.showActionInfo = false;
          },
          onToast: (msg: string): void => {
            this.showToast(msg);
          }
        })
      }
      .width('100%')
      .height('100%')
    }
  }

  /** 头部：全部播放（歌单名在标题栏展示，内容区不再重复） */
  @Builder
  HeaderBuilder() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.play_circle_fill'))
          .fontSize(32)
          .fontColor([$r('sys.color.font')])
        Text('全部播放' + (this.musicCount > 0 ? ' · ' + this.musicCount.toString() : ''))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font'))
      }
      .height(40)
      .onClick(() => {
        this.playAll();
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 悬浮卡片菜单内容：宿主为被长按/点三点的歌曲行，弹窗出现在该行正下方 */
  @Builder
  SongActionMenu() {
    SongActionPopupContent({
      item: this.actionItem,
      context: SongActionContext.CLOUD,
      onAction: (key: string): void => {
        this.handleSongAction(key);
      }
    })
  }

  /** 曲目行：复用 MusicRow，双击播放、长按/三点弹出操作弹窗 */
  @Builder
  MusicRowBuilder(item: MusicItem, index: number) {
    Column() {
      MusicRow({
        item: item,
        showDuration: true,
        showPlatform: true,
        showMore: true,
        usePaddingHeight: true,
        showDivider: index < this.musicCount - 1,
        wideDivider: true,
        onTap: (): void => {
          this.playItem(item);
        },
        onMore: (): void => {
          this.openActionPopup(item);
        },
        onLongPress: (): void => {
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
}
