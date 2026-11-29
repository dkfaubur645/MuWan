import { MusicItem } from '../common/model/MediaTypes';
import { ArtworkCache } from '../utils/ArtworkCache';
import { appState } from '../entryability/AppState';
import { trackPlayer } from '../core/TrackPlayer';
import { MediaUtils } from '../utils/MediaUtils';
import { LX_IMPORT_PLATFORM } from '../common/Consts';

/**
 * 音乐条目行（首页本地音乐 / 歌单详情 / 媒体详情页共用）
 * 有封面用封面，无封面用音符图标（40x40 一致）；条目间分割线由 showDivider 控制
 * 智感握姿：左手握持时 更多按钮 镜像到行首，文本右对齐，封面镜像到最右
 * 可选特性（默认关闭以保持首页行为）：批量勾选、时长、来源标签、长按手势、宽分割线
 */
@ComponentV2
export struct MusicRow {
  @Require @Param item: MusicItem;
  @Param showDivider: boolean = false;
  @Param showCheckbox: boolean = false;
  @Param selected: boolean = false;
  @Param showDuration: boolean = false;
  @Param showPlatform: boolean = false;
  @Param showMore: boolean = true;
  @Param usePaddingHeight: boolean = false;
  @Param wideDivider: boolean = false;
  /** 行首序号（0 起；-1 不显示）。歌单详情等需要位次的列表传入 */
  @Param indexNum: number = -1;
  /** 该行是否为当前播放歌曲（自动订阅播放器状态，无需调用方维护） */
  @Local playingTrack: boolean = false;
  /** 播放器当前歌曲变化订阅 */
  private offCurrentMusic: () => void = (): void => {};
  /** 播放所需的连击次数（默认 2 = 双击播放，避免单击误触；多选模式下传 1 = 单击勾选） */
  @Param tapCount: number = 2;
  @Event onTap: () => void = (): void => {};
  @Event onMore: () => void = (): void => {};
  @Event onLongPress: () => void = (): void => {};

  aboutToAppear(): void {
    this.syncPlayingTrack();
    this.offCurrentMusic = trackPlayer.onCurrentMusicChanged((_music: MusicItem | null): void => {
      this.syncPlayingTrack();
    });
  }

  aboutToDisappear(): void {
    this.offCurrentMusic();
  }

  /** 与播放器当前曲目比对（列表行与队列条目为不同实例，按 platform+id 判定） */
  private syncPlayingTrack(): void {
    const current = trackPlayer.currentMusic;
    this.playingTrack = current !== null && MediaUtils.isSameMediaItem(current, this.item);
  }

  /** 洛雪导入且未匹配到可用音源的条目 */
  private isUnplayable(): boolean {
    return this.item.platform === LX_IMPORT_PLATFORM;
  }

  /** 来源标签：未匹配音源的显示「无法播放」并置为警示色 */
  @Builder
  PlatformChip() {
    Text(this.isUnplayable() ? '无法播放' : this.item.platform)
      .fontSize(10)
      .fontColor(this.isUnplayable() ? $r('sys.color.warning') : $r('sys.color.font_tertiary'))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ maxWidth: 64 })
      .padding({ top: 3, bottom: 3, left: 5, right: 5 })
      .borderRadius(3)
      .backgroundColor($r('sys.color.comp_background_tertiary'))
  }

  @Builder
  RowContent() {
    if (this.showCheckbox) {
      SymbolGlyph(this.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
        .fontSize(24)
        .fontColor([this.selected ? appState.accentColor : $r('sys.color.icon_tertiary')])
        .transition(TransitionEffect.OPACITY)
    }
    if (this.indexNum >= 0) {
      Text((this.indexNum + 1).toString())
        .fontSize(13)
        .fontColor(this.playingTrack ? appState.accentColor : $r('sys.color.font_tertiary'))
        .width(this.indexNum >= 99 ? 30 : 22)
        .textAlign(TextAlign.Center)
        .maxLines(1)
    }
    if (appState.holdingHand === 'left') {
      if (this.showMore && !this.showCheckbox) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle'))
          .fontSize(20)
          .fontColor([$r('sys.color.icon_secondary')])
          .transition(TransitionEffect.OPACITY)
          .onClick(() => {
            this.onMore();
          })
      }
      if (this.showDuration) {
        Text(this.isUnplayable() ? '--:--' : MusicRow.formatDuration(this.item.duration))
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
    }
    if (appState.holdingHand !== 'left') {
      if (this.item.artwork.length > 0) {
        Image(ArtworkCache.resolve(this.item.artwork))
          .width(40)
          .height(40)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .alt($r('app.media.altImage'))
          .draggable(false)
      } else {
        Column() {
          SymbolGlyph($r('sys.symbol.music'))
            .fontSize(20)
            .fontColor([$r('sys.color.icon_secondary')])
        }
        .width(40)
        .height(40)
        .borderRadius(10)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .justifyContent(FlexAlign.Center)
      }
    }
    Column({ space: 2 }) {
      Text(this.item.title)
        .fontSize(15)
        .fontColor(this.isUnplayable() ? $r('sys.color.font_secondary') : $r('sys.color.font_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: 5 }) {
        if (this.showPlatform && appState.holdingHand !== 'left' && this.item.platform.length > 0) {
          this.PlatformChip()
        }
        Text(this.item.artist + (this.item.album.length > 0 ? ' · ' + this.item.album : ''))
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
        if (this.showPlatform && appState.holdingHand === 'left' && this.item.platform.length > 0) {
          this.PlatformChip()
        }
      }
      .width('100%')
    }
    .layoutWeight(1)
    .alignItems(appState.holdingHand === 'left' ? HorizontalAlign.End : HorizontalAlign.Start)
    if (appState.holdingHand !== 'left') {
      if (this.showDuration) {
        Text(this.isUnplayable() ? '--:--' : MusicRow.formatDuration(this.item.duration))
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
      if (this.showMore && !this.showCheckbox) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle'))
          .fontSize(20)
          .fontColor([$r('sys.color.icon_secondary')])
          .transition(TransitionEffect.OPACITY)
          .onClick(() => {
            this.onMore();
          })
      }
    }
    if (appState.holdingHand === 'left') {
      if (this.item.artwork.length > 0) {
        Image(ArtworkCache.resolve(this.item.artwork))
          .width(40)
          .height(40)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .alt($r('app.media.altImage'))
          .draggable(false)
      } else {
        Column() {
          SymbolGlyph($r('sys.symbol.music'))
            .fontSize(20)
            .fontColor([$r('sys.color.icon_secondary')])
        }
        .width(40)
        .height(40)
        .borderRadius(10)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .justifyContent(FlexAlign.Center)
      }
    }
  }

  build() {
    Column() {
      if (this.usePaddingHeight) {
        Row({ space: 12 }) {
          this.RowContent()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            LongPressGesture({ repeat: false, duration: 500 })
              .onAction((_event: GestureEvent) => {
                this.onLongPress();
              }),
            TapGesture({ count: this.tapCount })
              .onAction(() => {
                this.onTap();
              })
          )
        )
      } else {
        Row({ space: 12 }) {
          this.RowContent()
        }
        .width('100%')
        .height(56)
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            LongPressGesture({ repeat: false, duration: 500 })
              .onAction((_event: GestureEvent) => {
                this.onLongPress();
              }),
            TapGesture({ count: this.tapCount })
              .onAction(() => {
                this.onTap();
              })
          )
        )
      }

      if (this.showDivider) {
        Divider()
          .strokeWidth(0.5)
          .color($r('sys.color.comp_divider'))
          .margin(this.wideDivider
            ? (appState.holdingHand === 'left'
              ? { left: 20, right: 68 + (this.indexNum >= 0 ? 34 : 0) }
              : { left: 68 + (this.indexNum >= 0 ? 34 : 0), right: 20 })
            : (appState.holdingHand === 'left'
              ? { left: 4, right: 52 + (this.indexNum >= 0 ? 34 : 0) }
              : { left: 52 + (this.indexNum >= 0 ? 34 : 0), right: 4 }))
      }
    }
    .width('100%')
    // 正在播放：整行描一圈主题色细边（四边），列表内一眼可辨当前曲目
    .border({
      width: this.playingTrack ? 1 : 0,
      color: appState.accentColor,
      radius: 10
    })
  }

  private static formatDuration(sec: number): string {
    const s = Math.max(0, Math.floor(sec));
    const m = Math.floor(s / 60);
    const r = s % 60;
    const mStr = m < 10 ? '0' + m.toString() : m.toString();
    const rStr = r < 10 ? '0' + r.toString() : r.toString();
    return mStr + ':' + rStr;
  }
}
