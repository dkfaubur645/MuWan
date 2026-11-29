import { SegmentButtonV2Items, CapsuleSegmentButtonV2, LengthMetrics, ColorMetrics,
  TabSegmentButtonV2,
  SegmentButtonV2ItemOptions} from '@kit.ArkUI';
import { ArtworkCache } from '../utils/ArtworkCache';
import { ShareUtils } from '../utils/ShareUtils';
import { HarmonyShareSend } from '../sharereceive/HarmonyShareSend';
import { AVCastPicker, AVCastPickerState } from '@kit.AVSessionKit';
import { MusicItem, QualityKey, QUALITY_KEYS, LyricSource } from '../common/model/MediaTypes';
import { CommentItem, CommentsResult, SheetItem } from '../common/model/SheetTypes';
import { CommentDataSource } from '../common/model/CommentDataSource';
import { PlayState, playerEngine } from '../core/PlayerEngine';
import { MusicRepeatMode, LOCAL_PLUGIN_PLATFORM } from '../common/Consts';
import { musicSheet } from '../core/MusicSheet';
import { musicHistory } from '../core/MusicHistory';
import { trackPlayer } from '../core/TrackPlayer';
import { lyricManager, LyricState } from '../core/LyricManager';
import { floatLyricManager } from '../core/FloatLyricManager';
import { mediaSession } from '../core/MediaSession';
import { ParsedLrcItem, LyricWord } from '../utils/LyricParser';
  import { MediaUtils } from '../utils/MediaUtils';
import { CoverSearch } from '../utils/CoverSearch';
import { MediaExtra } from '../core/MediaExtra';
import { appState, cardBgColor } from '../entryability/AppState';
import { playerAnim, PlayerExpandAnimController } from '../utils/PlayerExpandAnim';
import { QueueSheet } from '../view/QueueSheet';
import { SongActionContext, SongActionOps } from '../view/SongActionPopup';
import { BatchSheetPicker } from '../view/BatchSheetPicker';
import { pluginManager } from '../plugin/PluginManager';
import { appConfig, ConfigKeys } from '../core/AppConfig';
import { localMusicSheet } from '../core/LocalMusicSheet';
import { moodMode } from '../core/MoodMode';
  import { DialogManager } from '../utils/DialogUtils';
  import { LyricSearch } from '../utils/LyricSearch';
import { LyricView } from '../view/LyricView';
import { AudioEnhanceManager, AudioEnhanceState } from '../audioenhance/AudioEnhanceManager';
import { contentMaxWidthVp, isLandscapeLayout as isLandscapeBreakpoint, sheetPreferType, useSidebarLayout } from '../utils/BreakpointUtils';
import { CommonBlur, CommonLoading } from '../view/CommonCom';
import { showUiToast, formatDuration, sliderImmersiveModifier } from '../utils/UiUtils';
import { BlurStrategy, hdsEffect, HdsNavDestination, HdsNavigation, ScrollEffectType } from '@kit.UIDesignKit';
import { titleBarOf } from '../view/CommonNav';
import { themeUtils } from '../utils/ThemeUtils';

/** 歌词字号档位标签与缩放（下标即档位：0 极小 → 4 极大；「更多」中按倒序展示） */
const LYRIC_FONT_LABELS: Array<string> = ['极小', '小', '标准', '大', '极大'];
const LYRIC_FONT_SCALES: Array<number> = [0.78, 0.88, 1, 1.15, 1.32];

/** 歌词进度偏差档位：慢一句 / 标准 / 快一句，对应偏移秒数（正数=歌词延后出现） */
const LYRIC_SHIFT_LABELS: Array<string> = ['慢一句', '标准', '快一句'];
const LYRIC_SHIFT_SECONDS: Array<number> = [1, 0, -1];

/** 歌词排列档位：左对齐 / 居中 / 右对齐（下标与 appConfig lyric.align 一致） */
const LYRIC_ALIGN_LABELS: Array<string> = ['左对齐', '居中', '右对齐'];

/** 「字体大小」按由大到小展示的标签与档位（档位索引仍为 0 极小 → 4 极大） */
const LYRIC_FONT_OPTIONS: Array<string> = ['极大', '大', '小', '极小'];
const LYRIC_FONT_VALUES: Array<number> = [4, 3, 1, 0];
/** 偏差/排列的可选档位（按展示顺序） */
const LYRIC_SHIFT_VALUES: Array<number> = [0, 1, 2];
/** 字号默认档位（「标准」，不占选项位） */
const LYRIC_FONT_DEFAULT: number = 2;
const LYRIC_ALIGN_VALUES: Array<number> = [0, 1, 2];

/** 封面样式档位（实验功能）：默认圆角方形 / 圆形 / 黑胶唱片 */
const COVER_STYLE_LABELS: Array<string> = ['默认', '圆形', '黑胶'];
const COVER_STYLE_KEYS: Array<string> = ['default', 'circle', 'vinyl'];
const COVER_STYLE_VALUES: Array<number> = [0, 1, 2];

/** 「更多」侧边栏歌曲操作条目（4 列图标网格，ForEach 数据源） */
class MoreActionSpec {
  key: string;
  icon: Resource;
  label: string;
  enabled: boolean;
  /** 高亮（收藏已选中） */
  highlight: boolean;
  onTap: () => void;

  constructor(key: string, icon: Resource, label: string, enabled: boolean, highlight: boolean,
    onTap: () => void) {
    this.key = key;
    this.icon = icon;
    this.label = label;
    this.enabled = enabled;
    this.highlight = highlight;
    this.onTap = onTap;
  }
}

/**
 * 全屏播放页（结构参考官方多设备音乐最佳实践）：
 * 顶部栏（收起/分享）+ 封面区（左滑/点击进歌词）+ 当前行歌词 + 进度条
 * + 播放控制（循环/上一首/播放/下一首/队列）+ 底部功能（收藏/评论/音质/音效/更多）
 * 背景为当前封面高斯模糊 + 主题色蒙层
 */
@ComponentV2
export struct PlayerPage {
  /** 当前激活的半模态 sheet 类型 */
  static readonly SHEET_NONE: number = 0;
  static readonly SHEET_QUEUE: number = 1;
  /** 底部箭头上滑展开的「推荐相似歌曲」半屏 */
  static readonly SHEET_SIMILAR: number = 3;
  /** 歌词编辑半屏（桌面歌词可编辑开启后可用） */
  static readonly SHEET_LYRIC_EDIT: number = 4;
  @Local isForegroundBlur: boolean = false;
  @Local currentMusic: MusicItem | null = null;
  @Local isPlaying: boolean = false;
  /** 切歌拉源中（播放键转圈） */
  @Local sourceLoading: boolean = false;
  @Local currentPosition: number = 0;
  @Local duration: number = 0;
  @Local repeatMode: MusicRepeatMode = MusicRepeatMode.QUEUE;
  @Local isFavorited: boolean = false;
  @Local lyricLoading: boolean = true;
  @Local currentLyric: ParsedLrcItem | null = null;
  /** 完整歌词列表（歌词模式下滚动展示） */
  @Local lyrics: Array<ParsedLrcItem> = [];
  /** 是否含翻译 */
  @Local hasTranslation: boolean = false;
  /** 翻译显示开关（含翻译时生效，持久化） */
  @Local showTranslation: boolean = appConfig.getLyricShowTranslation();
  /** 歌词字号档位（0 极小 / 1 小 / 2 标准 / 3 大 / 4 极大，持久化） */
  @Local lyricFontIndex: number = appConfig.getLyricFontLevel();
  /** 歌词进度偏差（0 慢一句 / 1 标准 / 2 快一句，持久化） */
  @Local lyricShift: number = appConfig.getLyricShift();
  /** 歌词排列（0 左对齐 / 1 居中 / 2 右对齐，持久化） */
  @Local lyricAlign: number = appConfig.getLyricAlign();
  /** 竖排歌词（实验功能，持久化） */
  @Local lyricVertical: boolean = appConfig.getLyricVertical();
  /** 封面样式（实验功能：default 圆角方形 / circle 圆形 / vinyl 黑胶唱片，持久化） */
  @Local coverStyle: string = appConfig.getCoverStyle();
  /** 封面样式档位（0 默认 / 1 圆形 / 2 黑胶），供选项行使用 */
  @Local coverStyleIndex: number = 0;
  /** 歌词自动补全（与「设置-播放设置-歌词」同一开关，持久化） */
  @Local lyricAutoSearch: boolean = appConfig.getLyricAutoSearchLyric();
  /** 桌面歌词可编辑（与「设置-播放设置-歌词」同一开关，持久化） */
  @Local floatLyricEditable: boolean = appConfig.getFloatLyricEditable();
  /** 歌词编辑草稿（LRC 原文） */
  @Local lyricDraft: string = '';
  /** 歌词模式（点击封面或左滑进入，歌词区右滑返回封面） */
  @Local showLyric: boolean = false;
  /** 当前激活的半模态（0=无） */
  @Local activeSheet: number = PlayerPage.SHEET_NONE;
  /** sheet 是否可见（关闭动画期间保持 true，内容不闪空） */
  @Local isSheetVisible: boolean = false;
  /** 更多侧边栏（右侧全屏展开） */
  @Local showMorePanel: boolean = false;
  /** 「更多操作」页路由栈（Navigation + NavDestination 构造，与全应用页面体系一致） */
  private moreStack: NavPathStack = new NavPathStack();
  /** 「更多操作」页滚动控制器（标题栏滚动沉浸模糊联动） */
  private moreScroller: Scroller = new Scroller();
  /** 「添至歌单」选择器 */
  @Local showSheetPicker: boolean = false;
  /** 桌面歌词开启状态副本（侧边栏开关响应式展示） */
  @Local floatLyricOn: boolean = floatLyricManager.enabled;
  /** 评论区上滑提示箭头的跳动位移（定时器 + 单次动画往返驱动） */
  @Local commentArrowY: number = 0;
  /** 箭头跳动定时器 id（-1 表示未启动） */
  private arrowTimerId: number = -1;
  /** 「删除歌曲」可用性（侧边栏打开时计算一次，避免每帧遍历歌单） */
  @Local deleteEnabled: boolean = false;

  /**
   * 启动评论箭头跳动：定时器每隔 900ms 把目标值在 0 / -5 间翻转，
   * 每次翻转配单次 animateTo（比 iterations:-1 的循环动画在各版本上更稳）。
   */
  private startCommentArrowAnim(): void {
    if (this.arrowTimerId >= 0) {
      return;
    }
    this.arrowTimerId = setInterval((): void => {
      this.getUIContext().animateTo({ duration: 700, curve: Curve.EaseInOut }, (): void => {
        this.commentArrowY = this.commentArrowY === 0 ? -5 : 0;
      });
    }, 900);
  }

  /** 打开「更多操作」页（压栈到播放页内的 HdsNavigation） */
  private openMorePage(): void {
    if (this.currentMusic === null || this.showMorePanel) {
      return;
    }
    // 先刷新依赖当前歌曲的状态，再压栈（NavDestination 挂载时直接取新值）
    this.deleteEnabled = this.canDeleteCurrent();
    this.floatLyricOn = floatLyricManager.enabled;
    this.refreshSharedSettings();
    this.showMorePanel = true;
    this.moreStack.pushPath({ name: 'MorePage' });
  }

  /** 与「设置-播放设置」共用的开关：每次打开「更多」重新取一次，保证两处状态同步 */
  private refreshSharedSettings(): void {
    this.floatLyricOn = floatLyricManager.enabled;
    this.lyricAutoSearch = appConfig.getLyricAutoSearchLyric();
    this.floatLyricEditable = appConfig.getFloatLyricEditable();
    this.coverStyle = appConfig.getCoverStyle();
    this.coverStyleIndex = Math.max(0, COVER_STYLE_KEYS.indexOf(this.coverStyle));
  }

  /** 切换封面样式（实验功能）：持久化并即时反映到播放页封面 */
  private applyCoverStyle(index: number): void {
    if (index < 0 || index >= COVER_STYLE_KEYS.length) {
      return;
    }
    this.coverStyleIndex = index;
    this.coverStyle = COVER_STYLE_KEYS[index];
    appConfig.setCoverStyle(this.coverStyle);
  }

  /** 封面圆角：default 24（圆角方形）/ 圆形与黑胶取极大值由系统钳到半宽 */
  private coverRadius(): number {
    return this.coverStyle === 'default' ? 24 : 999;
  }

  /** 关闭「更多操作」页（出栈；系统返回手势同样走这里） */
  private closeMorePage(): void {
    this.showMorePanel = false;
    if (this.moreStack.size() > 0) {
      this.moreStack.pop();
    }
  }

  /** 侧边栏打开时刷新「删除歌曲」可用性 */
  @Monitor('showMorePanel')
  onMorePanelChange(): void {
    if (this.showMorePanel) {
      this.deleteEnabled = this.canDeleteCurrent();
      this.refreshSharedSettings();
    }
  }
  @Local comments: Array<CommentItem> = [];
  @Local commentsLoading: boolean = false;
  @Local commentsEnded: boolean = false;
  /** 底部箭头上滑展开的「推荐相似歌曲」列表 */
  @Local similarSongs: Array<MusicItem> = [];
  /** 评论懒加载数据源（与 comments 同步） */
  private commentSource: CommentDataSource = new CommentDataSource();
  /** 音效开关 */
  @Local audioEffectOn: boolean = true;
  /** 空间音频生效中（标题旁标签展示用） */
  @Local spatialAudioOn: boolean = false;
  /** 用户拖动进度条期间不回写进度事件 */
  @Local isSeeking: boolean = false;
  @Local currIndex: number = 0
  private commentsPage: number = 1;
  /** 评论请求序号：仅采纳最新一次请求的结果 */
  private commentsReqId: number = 0;
  /** 当前歌词原文（复制/编辑歌词用） */
  /** 歌词「更多」半模态（复制/编辑歌词、悬浮歌词设置） */
  /** 编辑歌词文本 */
  private offCurrent: () => void = (): void => {
  };
  private offState: () => void = (): void => {
  };
  private offLoading: () => void = (): void => {
  };
  private offProgress: () => void = (): void => {
  };
  private offRepeatMode: () => void = (): void => {
  };
  private offLyricState: () => void = (): void => {
  };
  private offCurrentLyric: () => void = (): void => {
  };
  private offFavorite: () => void = (): void => {
  };
  private offSpatialAudio: () => void = (): void => {
  };
  aboutToAppear(): void {
    // 碰一碰分享当前歌曲（仅播放页可见期间生效；隔空手势交还系统）
    HarmonyShareSend.start((): MusicItem | null => trackPlayer.currentMusic);
    let itemOptions: SegmentButtonV2ItemOptions[] = [
      { text: '封面' },
      { text: '歌词' }
    ];
    this.currentMusic = trackPlayer.currentMusic;
    this.isPlaying = trackPlayer.playState === PlayState.Playing;
    this.sourceLoading = trackPlayer.sourceLoading;
    const progress = trackPlayer.getProgress();
    this.currentPosition = progress.position;
    this.duration = progress.duration;
    this.repeatMode = trackPlayer.repeatMode;
    this.audioEffectOn = playerEngine.audioEffectEnabled;
    this.coverStyleIndex = Math.max(0, COVER_STYLE_KEYS.indexOf(this.coverStyle));
    this.refreshFavorite();
    this.syncLyricState(lyricManager.lyricState);
    this.currentLyric = lyricManager.currentLyricItem;

    this.offCurrent = trackPlayer.onCurrentMusicChanged((music: MusicItem | null) => {
      this.currentMusic = music;
      this.currentPosition = 0;
      // 新曲目先按自带时长占位，等引擎解析出真实时长后由进度回调覆盖
      if (music !== null && music.duration > 0) {
        this.duration = music.duration;
      }
      this.refreshFavorite();
      // 停留在评论页时切歌：重新拉新歌的评论
      if (this.currIndex === 2) {
        this.openComments();
      }
    });
    this.offState = trackPlayer.onPlayStateChanged((state: PlayState) => {
      this.isPlaying = state === PlayState.Playing;
    });
    this.offLoading = trackPlayer.onSourceLoadingChanged((loading: boolean) => {
      this.sourceLoading = loading;
    });
    // 播放队列 sheet 等其他入口切换播放方式时同步本页按钮
    this.offRepeatMode = trackPlayer.onRepeatModeChanged((mode: MusicRepeatMode) => {
      this.repeatMode = mode;
    });
    // 空间音频开关或输出设备变化时同步标题旁标签
    this.syncSpatialAudioState();
    this.offSpatialAudio = AudioEnhanceManager.getInstance()
      .onChanged((state: AudioEnhanceState): void => {
        this.applySpatialAudioState(state);
      });
    this.offProgress = trackPlayer.onProgressChanged((position: number, duration: number) => {
      if (duration > 0) {
        this.duration = duration;
      }
      if (!this.isSeeking) {
        this.currentPosition = position;
      }
    });
    this.offLyricState = lyricManager.onLyricStateChanged((state: LyricState) => {
      this.syncLyricState(state);
    });
    this.offCurrentLyric = lyricManager.onCurrentLyricChanged((item: ParsedLrcItem | null) => {
      this.currentLyric = item;
    });
    // 通知栏收藏状态变化时同步本页收藏按钮
    this.offFavorite = mediaSession.onFavoriteChanged(() => {
      this.refreshFavorite();
    });
    // 收起完成时重置歌词态，保证下次展开时封面占位可测量
    playerAnim.onCollapsed = (): void => {
      this.showLyric = false;
      this.currIndex = 0
    };
  }

  aboutToDisappear(): void {
    if (this.arrowTimerId >= 0) {
      clearInterval(this.arrowTimerId);
      this.arrowTimerId = -1;
    }
    HarmonyShareSend.stop();
    playerAnim.onCollapsed = null;
    this.offCurrent();
    this.offState();
    this.offLoading();
    this.offProgress();
    this.offRepeatMode();
    this.offLyricState();
    this.offCurrentLyric();
    this.offFavorite();
    this.offSpatialAudio();
  }

  /** 从播放地址解析音频格式扩展名（去查询串/锚点后取最后一段的扩展名；无法识别返回空） */
  private syncSpatialAudioState(): void {
    this.applySpatialAudioState(AudioEnhanceManager.getInstance().refreshState());
  }

  /** 空间音频标签显示条件：系统开关开启且当前输出设备支持（低延时无三方检测接口，不参与判定） */
  private applySpatialAudioState(state: AudioEnhanceState): void {
    this.spatialAudioOn = state.spatializationEnabled && state.spatializationSupported;
  }

  private syncLyricState(state: LyricState): void {
    this.lyricLoading = state.loading;
    this.lyrics = state.lyrics;
    this.hasTranslation = state.hasTranslation;
  }

  /** 进入歌词模式：定位到当前行 */
  private enterLyricMode(): void {
    this.setLyricMode(true);
  }

  /** 分段按钮选中回调：0=封面，1=歌词 */
  private onSegmentSelected(index: number): void {
    if (index === 0) {
      this.setLyricMode(false);
    } else {
      this.enterLyricMode();
    }
  }

  /** 切换封面/歌词模式（显式动画包裹挂载/卸载渐隐） */
  private setLyricMode(on: boolean): void {
    if (this.showLyric === on) {
      return;
    }
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
      this.showLyric = on;
    });
  }

  /** 打开弹窗并同步前景模糊 */
  private openDialogWithBlur(key: string): void {
    this.isForegroundBlur = true;
    DialogManager.onDialogClosed = (): void => {
      this.isForegroundBlur = false;
    };
    DialogManager.OpenDialog(key);
  }

  /** 歌词字体缩放系数 */
  private lyricFontScale(): number {
    const idx = this.lyricFontIndex;
    return idx >= 0 && idx < LYRIC_FONT_SCALES.length ? LYRIC_FONT_SCALES[idx] : 1;
  }

  /** 设置歌词字号档位（「更多」侧边栏内置选项，点击即生效） */
  private applyLyricFontLevel(level: number): void {
    if (level === this.lyricFontIndex) {
      return;
    }
    this.lyricFontIndex = level;
    appConfig.setLyricFontLevel(level);
  }

  /** 设置歌词进度偏差档位（慢一句 / 标准 / 快一句） */
  private applyLyricShift(shift: number): void {
    if (shift === this.lyricShift) {
      return;
    }
    this.lyricShift = shift;
    appConfig.setLyricShift(shift);
  }

  /** 设置歌词排列（左对齐 / 居中 / 右对齐） */
  private applyLyricAlign(align: number): void {
    if (align === this.lyricAlign) {
      return;
    }
    this.lyricAlign = align;
    appConfig.setLyricAlign(align);
  }

  /** 翻译显示开关（持久化） */
  private toggleTranslation(): void {
    this.showTranslation = !this.showTranslation;
    appConfig.setConfig(ConfigKeys.LYRIC_SHOW_TRANSLATION, this.showTranslation);
    this.showToast(this.showTranslation ? '已显示翻译' : '已隐藏翻译');
  }

  /** 搜索歌词：弹窗选择歌词音源插件，从该插件匹配歌词并刷新展示 */
  private searchLyricForCurrent(): void {
    const current = this.currentMusic;
    if (current === null) {
      return;
    }
    const plugins = LyricSearch.lyricSourcePlugins();
    if (plugins.length === 0) {
      this.showToast('无可用插件');
      return;
    }
    const names: Array<string> = [LyricSearch.AUTO_SOURCE];
    for (const p of plugins) {
      names.push(p.name);
    }
    DialogManager.SelectLyricSource(current, names, (pluginName: string): void => {
      this.showToast('正在搜索歌词…');
      LyricSearch.searchLyric(current, pluginName).then((lyric: LyricSource | null): void => {
        if (lyric !== null && !lyric.isEmpty()) {
          lyricManager.reloadLyric();
          this.showToast('歌词已更新');
        } else {
          this.showToast('未找到歌词');
        }
      }).catch((_e: Object): void => {
        this.showToast('歌词获取失败');
      });
    });
  }

  private refreshFavorite(): void {
    const current = this.currentMusic;
    if (current === null) {
      this.isFavorited = false;
      return;
    }
    const favList = musicSheet.getMusicList(musicSheet.defaultSheet.id);
    for (const it of favList) {
      if (MediaUtils.isSameMediaItem(it, current)) {
        this.isFavorited = true;
        return;
      }
    }
    this.isFavorited = false;
  }

  private toggleFavorite(): void {
    const current = this.currentMusic;
    if (current === null) {
      return;
    }
    if (this.isFavorited) {
      musicSheet.removeMusic(musicSheet.defaultSheet.id, [current]).then((): void => {
        this.isFavorited = false;
        this.showToast('已取消收藏');
      });
    } else {
      musicSheet.addMusic(musicSheet.defaultSheet.id, current).then((): void => {
        this.isFavorited = true;
        this.showToast('已收藏到「我的收藏」');
      });
    }
  }

  /** 顶部三点指示器选中态：0 封面 / 1 歌词 / 2 评论（评论即第三页，就地展示不再弹窗） */
  private dotActive(i: number): boolean {
    return this.currIndex === i;
  }

  /** 当前歌曲的插件是否支持获取评论 */
  private canComment(): boolean {
    const current = this.currentMusic;
    if (current === null) {
      return false;
    }
    const plugin = pluginManager.getByMedia(current);
    return plugin !== null && plugin.hasMethod('getMusicComments');
  }

  /** 进入评论页（第三页）：就地展示评论列表，不再弹出底部半屏 */
  private openComments(): void {
    if (!this.canComment()) {
      this.showToast('当前歌曲不支持评论');
      return;
    }
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, (): void => {
      this.showLyric = false;
      this.currIndex = 2;
    });
    // 每次进入都重新拉第一页，避免换歌后残留上一首的评论
    this.comments = [];
    this.commentSource.reload(this.comments);
    this.commentsEnded = false;
    this.commentsLoading = true;
    this.commentsPage = 1;
    this.loadComments(1);
  }

  /** 评论页右滑回到歌词页 */
  private backToLyricPage(): void {
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, (): void => {
      this.showLyric = true;
      this.currIndex = 1;
    });
  }

  private loadComments(page: number): void {
    const current = this.currentMusic;
    const plugin = current === null ? null : pluginManager.getByMedia(current);
    if (current === null || plugin === null) {
      this.commentsLoading = false;
      return;
    }
    this.commentsReqId += 1;
    const reqId = this.commentsReqId;
    plugin.methods.getMusicComments(current, page).then((result: CommentsResult): void => {
      if (reqId !== this.commentsReqId) {
        return;
      }
      if (page === 1) {
        this.comments = result.data;
      } else {
        this.comments = this.comments.concat(result.data);
      }
      this.commentSource.reload(this.comments);
      this.commentsEnded = result.isEnd;
      this.commentsPage = page;
      this.commentsLoading = false;
    }).catch((_e: Object): void => {
      if (reqId !== this.commentsReqId) {
        return;
      }
      this.commentsLoading = false;
      if (page === 1) {
        this.showToast('评论获取失败');
      }
    });
  }

  private loadMoreComments(): void {
    if (this.commentsLoading || this.commentsEnded) {
      return;
    }
    this.commentsLoading = true;
    this.loadComments(this.commentsPage + 1);
  }

  /**
   * 推荐相似歌曲：以当前歌曲为种子，按「同歌手 → 同专辑 → 同音源」优先级
   * 从播放队列与听歌历史中聚合，去重并排除当前歌曲（音质徽章移除后此入口改为相似推荐）
   */
  private buildSimilarSongs(): Array<MusicItem> {
    const seed = this.currentMusic;
    if (seed === null) {
      return [];
    }
    const sameArtist: Array<MusicItem> = [];
    const sameAlbum: Array<MusicItem> = [];
    const samePlatform: Array<MusicItem> = [];
    const seen: Set<string> = new Set<string>();
    const seedKey = seed.platform + '|' + seed.id;
    const push = (target: Array<MusicItem>, item: MusicItem): boolean => {
      const key = item.platform + '|' + item.id;
      if (key === seedKey || seen.has(key)) {
        return false;
      }
      seen.add(key);
      target.push(item);
      return true;
    };
    const scan = (list: Array<MusicItem>): void => {
      for (const item of list) {
        if (item.artist.length > 0 && item.artist === seed.artist) {
          push(sameArtist, item);
        } else if (item.album.length > 0 && item.album === seed.album) {
          push(sameAlbum, item);
        } else if (item.platform === seed.platform) {
          push(samePlatform, item);
        }
      }
    };
    scan(trackPlayer.playList);
    scan(musicHistory.history);
    // 同歌手优先，其次同专辑，最后同音源兜底
    return sameArtist.concat(sameAlbum, samePlatform).slice(0, 30);
  }

  /** 底部箭头上滑：展开半屏「推荐相似歌曲」 */
  private openSimilarSongs(): void {
    if (this.currentMusic === null) {
      return;
    }
    this.similarSongs = this.buildSimilarSongs();
    this.activeSheet = PlayerPage.SHEET_SIMILAR;
    this.isSheetVisible = true;
  }

  /** 相似歌曲列表点击：从该歌起播（队列替换为相似列表，避免打乱原队列） */
  private playSimilar(item: MusicItem): void {
    this.isSheetVisible = false;
    this.activeSheet = PlayerPage.SHEET_NONE;
    const queue: Array<MusicItem> = this.similarSongs.slice(0);
    trackPlayer.playWithReplacePlayList(item, queue).catch((): void => {
    });
  }

  /**
   * 打开歌词编辑（桌面歌词可编辑）：
   * 系统桌面歌词由 AVSession 渲染、应用无法嵌入输入框，
   * 因此编辑入口放在播放页，改完的 LRC 会立即回灌给桌面歌词与歌词页
   */
  private openLyricEditor(): void {
    const current = this.currentMusic;
    if (current === null) {
      return;
    }
    this.lyricDraft = current.rawLrc.length > 0 ? current.rawLrc : current.lrc;
    this.activeSheet = PlayerPage.SHEET_LYRIC_EDIT;
    this.isSheetVisible = true;
  }

  /** 保存歌词编辑结果（写入本地歌词文件并刷新歌词页/桌面歌词） */
  private saveLyricDraft(): void {
    const current = this.currentMusic;
    if (current === null) {
      return;
    }
    const text = this.lyricDraft.trim();
    if (text.length === 0) {
      this.showToast('歌词内容不能为空');
      return;
    }
    lyricManager.uploadLocalLyric(current, this.lyricDraft).then((): void => {
      this.showToast('歌词已更新');
      this.isSheetVisible = false;
      this.activeSheet = PlayerPage.SHEET_NONE;
    }).catch((_e: Object): void => {
      this.showToast('歌词保存失败');
    });
  }

  /** 切换系统音效开关 */
  private toggleAudioEffect(): void {
    const next = !this.audioEffectOn;
    playerEngine.setAudioEffectEnabled(next);
    this.audioEffectOn = next;
    this.showToast(next ? '音效已开启' : '音效已关闭');
  }

  /** 切换循环模式 */
  private toggleRepeatMode(): void {
    trackPlayer.toggleRepeatMode();
    this.repeatMode = trackPlayer.repeatMode;
    this.showToast(this.repeatMode === MusicRepeatMode.SHUFFLE ? '随机播放' :
      (this.repeatMode === MusicRepeatMode.SINGLE ? '单曲循环' : '列表循环'));
  }

  private togglePlay(): void {
    if (this.isPlaying) {
      trackPlayer.pause().catch((): void => {
      });
    } else {
      trackPlayer.play().catch((): void => {
      });
    }
  }

  private skipToPrevious(): void {
    trackPlayer.skipToPrevious().catch((): void => {
    });
  }

  private skipToNext(): void {
    trackPlayer.skipToNext().catch((): void => {
    });
  }

  /** 分享：本地文件直接发文件；网络歌曲发带标记文本（接收端 MusicFreeOH 可导入/播放） */
  private shareCurrent(): void {
    const current = this.currentMusic;
    if (current === null) {
      return;
    }
    ShareUtils.shareMusic(current, (message: string): void => {
      this.showToast(message);
    });
  }

  /** 循环模式图标：随机 / 单曲循环 / 列表循环 */
  private repeatIcon(): Resource {
    if (this.repeatMode === MusicRepeatMode.SHUFFLE) {
      return $r('sys.symbol.shuffle');
    }
    if (this.repeatMode === MusicRepeatMode.SINGLE) {
      return $r('sys.symbol.repeat_1');
    }
    return $r('sys.symbol.repeat');
  }

  /** 进度条最大值（时长未知时保持 1 避免除零） */
  private sliderMax(): number {
    return this.duration > 0 ? this.duration : 1;
  }

  /** 评论时间（兼容秒/毫秒两种时间戳；无效时返回空） */
  private static formatCommentTime(createAt: number): string {
    if (createAt <= 0) {
      return '';
    }
    const ms = createAt > 1000000000000 ? createAt : createAt * 1000;
    const d = new Date(ms);
    const y = d.getFullYear();
    const mo = d.getMonth() + 1;
    const day = d.getDate();
    return y.toString() + '-' + (mo < 10 ? '0' + mo.toString() : mo.toString()) + '-' +
      (day < 10 ? '0' + day.toString() : day.toString());
  }

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  /** 当前歌曲是否本地音乐（决定封面右下角是否显示「选择封面」入口） */
  private isLocalLibraryMusic(): boolean {
    const music = this.currentMusic;
    return music !== null && localMusicSheet.isLocalMusic(music) !== null;
  }

  /** 封面右下角「选择封面」（仅本地音乐）：弹窗候选封面点选后写回并刷新播放页 */
  private pickCoverForCurrentMusic(): void {
    const target = this.currentMusic;
    if (target === null) {
      return;
    }
    DialogManager.PickCover(target, (artwork: string): void => {
      if (artwork.length === 0) {
        return;
      }
      CoverSearch.applyArtwork(target, artwork);
      this.showToast('封面已更新');
    });
  }

  // ==================== 「更多」侧边栏 ====================

  /** 当前歌曲是否在任意自建歌单中 */
  private currentInOwnSheet(): boolean {
    const cur = this.currentMusic;
    if (cur === null) {
      return false;
    }
    for (const sheet of musicSheet.sheets) {
      if (sheet.id === musicSheet.defaultSheet.id) {
        continue;
      }
      const list = musicSheet.getMusicList(sheet.id);
      for (const it of list) {
        if (MediaUtils.isSameMediaItem(it, cur)) {
          return true;
        }
      }
    }
    return false;
  }

  /** 「删除歌曲」是否可用：本地音乐，或已存在于某个自建歌单（搜索结果里没有归属则置灰） */
  private canDeleteCurrent(): boolean {
    const cur = this.currentMusic;
    if (cur === null) {
      return false;
    }
    return localMusicSheet.isLocalMusicExisting(cur) !== null ||
      cur.platform === LOCAL_PLUGIN_PLATFORM || this.currentInOwnSheet();
  }

  /** 删除当前歌曲：本地音乐仅移出列表（不删文件），自建歌单从该歌单移除 */
  private deleteCurrentMusic(): void {
    const cur = this.currentMusic;
    if (cur === null || !this.canDeleteCurrent()) {
      return;
    }
    const isLocal = localMusicSheet.isLocalMusicExisting(cur) !== null ||
      cur.platform === LOCAL_PLUGIN_PLATFORM;
    let sheetId = '';
    if (!isLocal) {
      for (const sheet of musicSheet.sheets) {
        if (sheet.id === musicSheet.defaultSheet.id) {
          continue;
        }
        const list = musicSheet.getMusicList(sheet.id);
        for (const it of list) {
          if (MediaUtils.isSameMediaItem(it, cur)) {
            sheetId = sheet.id;
            break;
          }
        }
        if (sheetId.length > 0) {
          break;
        }
      }
    }
    SongActionOps.remove(isLocal ? SongActionContext.LOCAL : SongActionContext.OWN, sheetId, cur,
      (msg: string): void => {
        this.showToast(msg);
      });
  }

  /** 添至歌单：选中歌单后加入（去重） */
  private addCurrentToSheet(sheet: SheetItem): void {
    const cur = this.currentMusic;
    this.showSheetPicker = false;
    if (cur === null) {
      return;
    }
    const existing = musicSheet.getMusicList(sheet.id);
    for (const it of existing) {
      if (MediaUtils.isSameMediaItem(it, cur)) {
        this.showToast('歌曲已在「' + sheet.title + '」中');
        return;
      }
    }
    musicSheet.addMusic(sheet.id, [cur]).then((): void => {
      this.showToast('已添加到「' + sheet.title + '」');
    }).catch((_e: Object): void => {
      this.showToast('添加失败');
    });
  }

  /** 可选歌单（排除默认歌单） */
  private pickerSheets(): Array<SheetItem> {
    const result: Array<SheetItem> = [];
    for (const sheet of musicSheet.sheets) {
      if (sheet.id === musicSheet.defaultSheet.id) {
        continue;
      }
      result.push(sheet);
    }
    return result;
  }

  /** 歌词进度偏差（秒，正数=歌词延后出现）：慢一句 +1s / 标准 0 / 快一句 -1s */
  private lyricShiftSeconds(): number {
    const idx = this.lyricShift;
    return idx >= 0 && idx < LYRIC_SHIFT_SECONDS.length ? LYRIC_SHIFT_SECONDS[idx] : 0;
  }

  /** 当前歌词字号档位文案（越界回落「标准」） */
  private lyricFontLabel(): string {
    const idx = this.lyricFontIndex;
    return idx >= 0 && idx < LYRIC_FONT_LABELS.length ? LYRIC_FONT_LABELS[idx] : '标准';
  }

  /** 「更多」侧边栏的歌曲操作（4 列 × 2 行） */
  private moreActionSpecs(): Array<MoreActionSpec> {
    const cur = this.currentMusic;
    const items: Array<MoreActionSpec> = [];
    items.push(new MoreActionSpec('next', $r('sys.symbol.forward_end_fill'), '下首播放',
      true, false, (): void => {
        if (cur !== null) {
          trackPlayer.addNext(cur);
          this.showToast('将在下一首播放');
        }
      }));
    items.push(new MoreActionSpec('sheet', $r('sys.symbol.plus_square_on_square'), '添至歌单',
      true, false, (): void => {
        this.closeMorePage();
        setTimeout((): void => {
          this.showSheetPicker = true;
        }, 380);
      }));
    items.push(new MoreActionSpec('favorite',
      this.isFavorited ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'),
      this.isFavorited ? '取消收藏' : '添加收藏', true, this.isFavorited, (): void => {
        this.toggleFavorite();
      }));
    // 投播：系统 AVCastPicker 负责点击，onTap 为空（tile 内直接渲染该组件）
    items.push(new MoreActionSpec('cast', $r('sys.symbol.airplayaudio'), '设备投播',
      true, false, (): void => {
      }));
    items.push(new MoreActionSpec('source', $r('sys.symbol.link'), '歌曲换源',
      true, false, (): void => {
        if (cur !== null) {
          this.closeMorePage();
          setTimeout((): void => {
            SongActionOps.changeSource(SongActionContext.SUBSCRIBED, cur, (msg: string): void => {
              this.showToast(msg);
            });
          }, 200);
        }
      }));
    items.push(new MoreActionSpec('cover', $r('sys.symbol.ohos_photo'), '手动封面',
      true, false, (): void => {
        if (cur !== null) {
          this.closeMorePage();
          setTimeout((): void => {
            this.pickCoverForCurrentMusic();
          }, 200);
        }
      }));
    items.push(new MoreActionSpec('lyricMatch', $r('sys.symbol.doc_plaintext'), '匹配歌词',
      true, false, (): void => {
        this.closeMorePage();
        setTimeout((): void => {
          this.searchLyricForCurrent();
        }, 200);
      }));
    // 删除：本地音乐或自建歌单内的歌曲可删，其余（如纯搜索结果）置灰
    items.push(new MoreActionSpec('delete', $r('sys.symbol.trash'), '删除歌曲',
      this.deleteEnabled, false, (): void => {
        this.closeMorePage();
        setTimeout((): void => {
          this.deleteCurrentMusic();
        }, 200);
      }));
    return items;
  }

  // ==================== 断点适配 ====================

  /** 分栏布局（PC/窗口侧边栏模式、横屏/矮窗口，或宽度 lg 的宽屏）：左侧封面+控制组件纵向堆叠，右侧歌词常驻，无需封面/歌词切换 */
  private useSplitLayout(): boolean {
    return useSidebarLayout(appState.WidthBp, appState.screenWidth, appState.displayWidth) ||
      isLandscapeBreakpoint(appState.WidthBp, appState.HeightBp) || appState.WidthBp >= 2;
  }

  /** 分栏控件尺寸缩放：随窗口可用高度连续缩放（约 420vp 最紧凑 0.72，约 680vp 以上完整 1），
   *  避免按断点离散切换导致窗口尺寸变化时组件尺寸瞬间跳变 */
  private uiScale(): number {
    const h = (appState.screenHeight > 0 ? appState.screenHeight : playerAnim.screenHeight) -
      appState.topRect - appState.bottomRect;
    if (h <= 0) {
      return 1;
    }
    return Math.max(0.72, Math.min(1, (h - 420) / 260));
  }

  /** 大屏（lg）限宽居中，避免内容被拉满全屏；其余断点不限 */
  private bodyMaxWidth(): number {
    return contentMaxWidthVp(appState.WidthBp);
  }

  /** 分栏布局时压缩纵向间距，保证各组件完整展示不叠加 */
  private compactGap(vp: number): number {
    return this.useSplitLayout() ? Math.round(vp / 2) : vp;
  }

  build() {
    // 播放页本体作为 Navigation 的 navBar（隐藏标题栏），
    // 「更多操作」以标准 NavDestination 压栈——与全应用页面体系（HdsNavigation）一致，
    // 具备系统转场、标题栏「返回 + 更多操作」、滚动沉浸模糊
    HdsNavigation(this.moreStack) {
      Stack() {
      // 背景：封面 + 主题色蒙层（去掉实时 blur(80)，用高 opacity 蒙层替代）
      if (this.currentMusic !== null && this.currentMusic.artwork.length > 0) {
        Image(ArtworkCache.resolve(this.currentMusic.artwork))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(80)
          .draggable(false)
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('sys.color.background_secondary'))
          .opacity(0.8)
        }

        if (this.currentMusic === null) {
          // 空态
          Column({ space: 12 }) {
            SymbolGlyph($r('sys.symbol.music_note_list'))
              .fontSize(48)
              .fontColor([$r('sys.color.icon_tertiary')])
            Text('还没有正在播放的歌曲')
              .fontSize(14)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.useSplitLayout()) {
          this.SplitBody()
        } else {
          this.PortraitBody()
        }



        // 「添至歌单」选择器（更多侧边栏内触发）
        Column()
          .width('100%')
          .height(0)
          .bindSheet(!!this.showSheetPicker, this.AddSheetPickerBuilder(), {
            scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
            dragBar: true, preferType: sheetPreferType(),
            onWillDisappear: () => {
              this.showSheetPicker = false;
              this.isForegroundBlur = false;
            },
            onWillAppear: () => {
              this.isForegroundBlur = true;
            }
          })


      }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .foregroundBlurStyle(this.isForegroundBlur ? BlurStyle.Thin : BlurStyle.NONE,
      { colorMode: ThemeColorMode.SYSTEM, adaptiveColor: AdaptiveColor.DEFAULT, scale: 0.3 })
    // 展开态下拉收起：跟手 → 松手半屏判定回弹/<unused>（distance 20 防误触）
    // 侧边栏展开期间屏蔽，避免在侧边栏内滚动时误收起播放页
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 20 })
        .onActionUpdate((event: GestureEvent): void => {
          if (!this.showMorePanel) {
            PlayerExpandAnimController.updateDrag(event.offsetY);
          }
        })
        .onActionEnd((): void => {
          if (!this.showMorePanel) {
            PlayerExpandAnimController.endDrag();
          }
        })
    )
      .bindSheet(this.isSheetVisible, this.ActiveSheetBuilder(), {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: true, preferType: sheetPreferType(),
        backgroundColor: $r('sys.color.background_secondary'),
        onWillDisappear: () => {
          this.isSheetVisible = false;
          this.activeSheet = PlayerPage.SHEET_NONE;
          this.isForegroundBlur = false;
        },
        onWillAppear: () => {
          this.isForegroundBlur = true;
        }
      })
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.MoreDestination)
    .backgroundColor(Color.Transparent)
    .width('100%')
    .height('100%')
  }

  /**
   * 竖屏布局：顶部栏 + 三页内容（封面 / 歌词 / 评论）+ 信息 + 进度 + 控制
   * 第三页为评论，直接就地展示，不再弹出底部半屏
   */
  @Builder
  PortraitBody() {
    Column() {
      this.PlayerTopBar(true)
      if (this.currIndex === 2) {
        this.CommentsArea()
      } else if (!this.showLyric) {
        this.CoverArea()
        // 歌曲名/歌手居中显示
        this.SongInfoCentered()
        this.CurrentLyricPreview()
      } else {
        // 歌词页：歌曲信息移到顶部左侧（小封面 + 歌名 + 歌手）
        this.LyricHeader()
        this.LyricArea()
      }
      this.ProgressArea(1)
      this.ControlsRow(1)
      // 评论入口：播放键正下方的上滑箭头（封面页与歌词页共用，评论页不需要）
      if (this.currIndex !== 2) {
        this.CommentArrow()
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: this.bodyMaxWidth() })
    .padding({
      left: 24,
      right: 24,
      top: appState.topRect + 8,
      bottom: appState.bottomRect + 20
    })
  }

  /** 歌词页顶部左侧信息条：小封面 + 歌曲名 + 歌手 */
  @Builder
  LyricHeader() {
    if (this.currentMusic !== null) {
      Row({ space: 12 }) {
        if (this.currentMusic.artwork.length > 0) {
          Image(ArtworkCache.resolve(this.currentMusic.artwork))
            .width(44)
            .height(44)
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
          .width(44)
          .height(44)
          .borderRadius(10)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .justifyContent(FlexAlign.Center)
        }
        Column({ space: 3 }) {
          Text(this.currentMusic.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.currentMusic.artist)
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ bottom: 10 })
      .transition(TransitionEffect.OPACITY)
    }
  }

  // ==================== 「更多」侧边栏（右侧全屏展开） ====================

  /**
   * 「更多操作」页（NavDestination）：标题栏由 HDS 提供（左返回 + 「更多操作」），
   * 内容滚动时标题栏顶部沉浸模糊。四部分——
   * ① 歌曲信息（封面 + 歌名/歌手/专辑）
   * ② 歌曲操作（4 列图标：下首播放 / 添至歌单 / 收藏 / 投播 / 换源 / 手动封面 / 匹配歌词 / 删除）
   * ③ 歌曲信息明细（歌名 / 歌手 / 专辑 / 来源）
   * ④ 歌词设置 + 实验功能
   */
  @Builder
  MoreDestination(name: string, param: Object) {
    HdsNavDestination() {
      Scroll(this.moreScroller) {
        Column({ space: 22 }) {
          this.MoreHeaderSection()
          this.MoreActionGrid()
          this.MoreMetaSection()
          this.MoreLyricSection()
          this.MoreExperimentSection()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // 顶部让出状态栏 + 标题栏高度（标题栏悬浮在内容之上，不占布局）
        .padding({ left: 20, right: 20, top: appState.topRect + 72, bottom: 48 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .titleBar({
      content: titleBarOf('更多操作'),
      style: {
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(80)
        },
        blurStrategy: BlurStrategy.ADAPTIVE,
        originalStyle: {
          backgroundStyle: { backgroundColor: '#00ffffff', maskExtraHeight: 0, blurRadius: 30 },
          contentStyle: {
            titleStyle: { mainTitleColor: themeUtils.textColor, subTitleColor: themeUtils.terTextColor },
            backIconStyle: { iconColor: themeUtils.textColor },
            menuStyle: { iconColor: themeUtils.textColor },
            subIconStyle: { iconColor: themeUtils.textColor }
          }
        },
        scrollEffectStyle: { backgroundStyle: { backgroundColor: '#00ffffff', maskExtraHeight: 0, blurRadius: 30 } },
        systemMaterialEffect: {
          materialType: appState.materialType,
          materialLevel: appState.materialLevel
        }
      },
      avoidLayoutSafeArea: true
    })
    .bindToScrollable([this.moreScroller])
    .backgroundColor($r('sys.color.background_secondary'))
    .width('100%')
    .height('100%')
    .onBackPressed(() => {
      this.closeMorePage();
      return true;
    })
    .onDisAppear(() => {
      // 系统返回/滑动返回时同步标记（不再调用 pop，避免与销毁流程重入）
      this.showMorePanel = false;
    })
  }

  /** ① 顶部歌曲信息（原有「更多」弹窗头部移植） */
  @Builder
  MoreHeaderSection() {
    if (this.currentMusic !== null) {
      Row({ space: 14 }) {
        if (this.currentMusic.artwork.length > 0) {
          Image(ArtworkCache.resolve(this.currentMusic.artwork))
            .width(64)
            .height(64)
            .borderRadius(12)
            .objectFit(ImageFit.Cover)
            .alt($r('app.media.altImage'))
            .draggable(false)
        } else {
          Column() {
            SymbolGlyph($r('sys.symbol.music_note_list'))
              .fontSize(28)
              .fontColor([$r('sys.color.icon_tertiary')])
          }
          .width(64)
          .height(64)
          .borderRadius(12)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .justifyContent(FlexAlign.Center)
        }
        Column({ space: 4 }) {
          Text(this.currentMusic.title)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.currentMusic.artist)
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.currentMusic.album.length > 0 ? this.currentMusic.album : '未知专辑')
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  /** ② 快捷操作：题头 + 背景卡包裹的 4 列 × 2 行图标 */
  @Builder
  MoreActionGrid() {
    Column({ space: 10 }) {
      Text('快捷操作')
        .fontSize(13)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
      Column({ space: 18 }) {
        Row() {
          ForEach(this.moreActionSpecs().slice(0, 4), (spec: MoreActionSpec) => {
            this.MoreActionCell(spec)
          }, (spec: MoreActionSpec) => spec.key + (spec.enabled ? '_on' : '_off') +
            (spec.highlight ? '_hl' : ''))
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Row() {
          ForEach(this.moreActionSpecs().slice(4, 8), (spec: MoreActionSpec) => {
            this.MoreActionCell(spec)
          }, (spec: MoreActionSpec) => spec.key + (spec.enabled ? '_on' : '_off') +
            (spec.highlight ? '_hl' : ''))
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .padding({ left: 6, right: 6, top: 16, bottom: 16 })
      .backgroundColor(cardBgColor())
      .borderRadius(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 单个操作格（图标 + 文案，25% 等分） */
  @Builder
  MoreActionCell(spec: MoreActionSpec) {
    Column({ space: 8 }) {
      if (spec.key === 'cast') {
        // 投播：系统 AVCastPicker（点击拉起设备选择面板）
        Column() {
          AVCastPicker({
            customPicker: (): void => {
              this.CastPickerIcon(1);
            },
            onStateChange: (state: AVCastPickerState) => {
              if (state === AVCastPickerState.STATE_APPEARING) {
                this.isForegroundBlur = true;
              } else {
                this.isForegroundBlur = false;
              }
            }
          })
            .width(22)
            .height(22)
        }
        .width(46)
        .height(46)
        .borderRadius(14)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .justifyContent(FlexAlign.Center)
      } else {
        Column() {
          SymbolGlyph(spec.icon)
            .fontSize(22)
            .fontColor([spec.highlight ? '#E84026' : $r('sys.color.icon_primary')])
        }
        .width(46)
        .height(46)
        .borderRadius(14)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .justifyContent(FlexAlign.Center)
      }

      Text(spec.label)
        .fontSize(11)
        .fontColor(spec.enabled ? $r('sys.color.font_secondary') : $r('sys.color.font_tertiary'))
        .maxLines(1)
    }
    .width('25%')
    .alignItems(HorizontalAlign.Center)
    .opacity(spec.enabled ? 1 : 0.35)
    .onClick(() => {
      if (spec.enabled) {
        spec.onTap();
      }
    })
  }

  /** ③ 歌曲信息明细 */
  @Builder
  MoreMetaSection() {
    Column({ space: 10 }) {
      Text('歌曲信息')
        .fontSize(13)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
      Column() {
        this.MetaRow('歌名', this.currentMusic !== null ? this.currentMusic.title : '', (): void => {
        })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.MetaRow('歌手', this.currentMusic !== null ? this.currentMusic.artist : '', (): void => {
        })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.MetaRow('专辑', this.currentMusic !== null ? this.currentMusic.album : '', (): void => {
        })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.MetaRow('来源', this.currentMusic !== null ? this.currentMusic.platform : '', (): void => {
          const cur = this.currentMusic;
          if (cur !== null) {
            this.closeMorePage();
            setTimeout((): void => {
              SongActionOps.changeSource(SongActionContext.SUBSCRIBED, cur, (msg: string): void => {
                this.showToast(msg);
              });
            }, 200);
          }
        })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .backgroundColor(cardBgColor())
      .borderRadius(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 明细行：左标签 + 右值 */
  @Builder
  MetaRow(label: string, value: string, onTap: () => void) {
    Row({ space: 12 }) {
      Text(label)
        .fontSize(13)
        .fontColor($r('sys.color.font_tertiary'))
        .width(48)
      Text(value.length > 0 ? value : '—')
        .fontSize(13)
        .fontColor($r('sys.color.font_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .height(44)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onTap();
    })
  }

  /** ④ 歌词设置（字号 / 偏差 / 排列改为内置选项，选中项背景填充；桌面歌词、翻译为开关） */
  @Builder
  MoreLyricSection() {
    Column({ space: 10 }) {
      Text('歌词')
        .fontSize(13)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
      Column() {
        // 歌词自动补全（与「设置-播放设置-歌词」同一开关）
        this.SwitchRow('歌词自动补全', this.lyricAutoSearch, (on: boolean): void => {
          this.lyricAutoSearch = on;
          appConfig.setConfig(ConfigKeys.LYRIC_AUTO_SEARCH_LYRIC, on);
        })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.OptionRow('字体大小', LYRIC_FONT_OPTIONS, LYRIC_FONT_VALUES, this.lyricFontIndex,
          '再次点击已选档位恢复默认大小', (v: number): void => {
            // 点已选档位 = 回到默认（标准）大小
            this.applyLyricFontLevel(v === this.lyricFontIndex ? LYRIC_FONT_DEFAULT : v);
          })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.OptionRow('歌词偏移', LYRIC_SHIFT_LABELS, LYRIC_SHIFT_VALUES, this.lyricShift, '',
          (v: number): void => {
            this.applyLyricShift(v);
          })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.OptionRow('歌词排列', LYRIC_ALIGN_LABELS, LYRIC_ALIGN_VALUES, this.lyricAlign, '',
          (v: number): void => {
            this.applyLyricAlign(v);
          })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.SwitchRow('桌面歌词', this.floatLyricOn, (on: boolean): void => {
          this.floatLyricOn = on;
          if (on) {
            floatLyricManager.open().then((ok: boolean): void => {
              if (!ok) {
                this.floatLyricOn = false;
                this.showToast('画中画不可用，请检查系统设置');
              }
            });
          } else {
            floatLyricManager.close().catch((): void => {
            });
          }
        })
        // 桌面歌词可编辑：开启后可直接在悬浮歌词窗上编辑当前行
        if (this.floatLyricOn) {
          Divider()
            .color($r('sys.color.comp_divider'))
          this.SwitchRow('桌面歌词可编辑', this.floatLyricEditable, (on: boolean): void => {
            this.floatLyricEditable = on;
            appConfig.setFloatLyricEditable(on);
          })
          if (this.floatLyricEditable && this.currentMusic !== null) {
            this.NavRow('编辑当前歌词', '', (): void => {
              this.openLyricEditor();
            })
            Divider()
              .color($r('sys.color.comp_divider'))
          }
        }
        Divider()
          .color($r('sys.color.comp_divider'))
        this.SwitchRow('歌词翻译', this.showTranslation, (on: boolean): void => {
          if (on !== this.showTranslation) {
            this.toggleTranslation();
          }
        })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .backgroundColor(cardBgColor())
      .borderRadius(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 实验功能：竖排歌词 / 封面样式 */
  @Builder
  MoreExperimentSection() {
    Column({ space: 10 }) {
      Text('实验功能')
        .fontSize(13)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
      Column({ space: 4 }) {
        this.SwitchRow('竖排歌词', this.lyricVertical, (on: boolean): void => {
          if (on === this.lyricVertical) {
            return;
          }
          this.lyricVertical = on;
          appConfig.setLyricVertical(on);
        })
        Text('竖排显示歌词，按列从左至右随播放推进，最中间一列为当前歌词')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
          .width('100%')
          .margin({ bottom: 8 })
        Divider()
          .color($r('sys.color.comp_divider'))
        this.OptionRow('封面样式', COVER_STYLE_LABELS, COVER_STYLE_VALUES, this.coverStyleIndex,
          '圆形与黑胶会裁掉封面四角，黑胶另加中心唱片孔', (v: number): void => {
            this.applyCoverStyle(v);
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .backgroundColor(cardBgColor())
      .borderRadius(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 选项行：左标签 + 内置胶囊选项（选中项背景填充），标签与选项分两行避免拥挤 */
  @Builder
  OptionRow(label: string, options: Array<string>, values: Array<number>, selected: number, hint: string,
    onPick: (v: number) => void) {
    Column({ space: 10 }) {
      // 标签 + 右侧说明文字同行（说明紧贴标签之后）
      Row({ space: 8 }) {
        Text(label)
          .fontSize(14)
          .fontColor($r('sys.color.font_primary'))
          .flexShrink(0)
        if (hint.length > 0) {
          Text(hint)
            .fontSize(11)
            .fontColor($r('sys.color.font_tertiary'))
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(options, (text: string, index: number) => {
          Text(text)
            .fontSize(13)
            .fontColor(values[index] === selected ? Color.White : $r('sys.color.font_secondary'))
            .fontWeight(values[index] === selected ? FontWeight.Medium : FontWeight.Normal)
            .textAlign(TextAlign.Center)
            .constraintSize({ minWidth: 56 })
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(values[index] === selected
              ? appState.accentColor : $r('sys.color.comp_background_tertiary'))
            .onClick(() => {
              onPick(values[index]);
            })
        }, (text: string, index: number) => label + '_' + index.toString() + '_' + text)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 设置行：左标签 + 右值 + 箭头 */
  @Builder
  NavRow(label: string, value: string, onTap: () => void) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
      Blank()
      if (value.length > 0) {
        Text(value)
          .fontSize(13)
          .fontColor($r('sys.color.font_tertiary'))
      }
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('sys.color.icon_tertiary')])
    }
    .width('100%')
    .height(48)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onTap();
    })
  }

  /** 设置行：左标签 + 右侧开关 */
  @Builder
  SwitchRow(label: string, isOn: boolean, onChanged: (on: boolean) => void) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
      Blank()
      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(appState.accentColor)
        .onChange((on: boolean) => {
          onChanged(on);
        })
    }
    .width('100%')
    .height(48)
    .alignItems(VerticalAlign.Center)
  }

  /** 「添至歌单」选择器内容 */
  @Builder
  AddSheetPickerBuilder() {
    BatchSheetPicker({
      title: '添至歌单',
      sheets: this.pickerSheets(),
      onPick: (sheet: SheetItem): void => {
        this.addCurrentToSheet(sheet);
      }
    })
  }


  /** 分栏布局：左侧从上到下依次为封面 + 名称/副文本 + 进度条和时间 + 播控按钮排 + 其他功能按钮排，右侧歌词常驻滚动 */
  @Builder
  SplitBody() {
    Column() {
      this.PlayerTopBar(false)
      Row({ space: 36 }) {
        // 左右两列各占 50%：封面（自动缩小，杜绝与下方组件叠加）+ 信息 + 进度 + 播控 + 功能键
        Column() {
          this.SplitCoverSlot()
          this.SongInfo(this.uiScale())
          this.ProgressArea(this.uiScale())
          this.ControlsRow(this.uiScale())
        }
        .layoutWeight(1)
        .height('100%')

        // 右侧：歌词常驻滚动（当前行自动居中）+ 底部歌词操作按钮排（与左侧功能按钮排底部对齐）
        Column() {
          this.LyricArea()
        }
        .layoutWeight(1)
        .height('100%')
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({
      left: 32,
      right: 32,
      top: useSidebarLayout(appState.WidthBp, appState.screenWidth, appState.displayWidth) ? 6 : appState.topRect + 4,
      bottom: useSidebarLayout(appState.WidthBp, appState.screenWidth, appState.displayWidth) ? 32 : appState.bottomRect
    })
  }

  /** 分栏封面位：占左侧剩余高度并保持正方形居中（上限 340），高度不足时自动缩小避免叠加 */
  @Builder
  SplitCoverSlot() {
    Column() {
      Stack(){
        if (this.currentMusic !== null && this.currentMusic.artwork.length > 0) {
          Image(ArtworkCache.resolve(this.currentMusic.artwork))
            .height('100%')
            .aspectRatio(1)
            .constraintSize({ maxWidth: 340 })
            .borderRadius(this.coverRadius())
            .objectFit(ImageFit.Cover)
            .shadow({
              radius: 80,
              color: $r('sys.color.slider_block_shadow_color'),
              offsetX: 0,
              offsetY: 0
            })
            .draggable(false)
            .id('player_page_cover')
            .opacity(playerAnim.bigCoverHidden ? 0 : 1)
        } else {
          Column() {
            SymbolGlyph($r('sys.symbol.music'))
              .fontSize(64)
              .fontColor([$r('sys.color.icon_secondary')])
          }
          .height('100%')
          .aspectRatio(1)
          .constraintSize({ maxHeight: 340 })
          .borderRadius(this.coverRadius())
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .id('player_page_cover')
          .opacity(playerAnim.bigCoverHidden ? 0 : 1)
          .shadow({
            radius: 80,
            color: $r('sys.color.slider_block_shadow_color'),
            offsetX: 0,
            offsetY: 0
          })
        }
        // 长按封面手动更换封面（原右下角搜索图标的入口）
      }
      .gesture(
        LongPressGesture({ repeat: false, duration: 500 })
          .onAction((_event: GestureEvent) => {
            this.pickCoverForCurrentMusic();
          })
      )
    }
    .width('100%')
    .layoutWeight(1)
    .margin({ top: 4, bottom: 4 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  /** 顶部栏：收起 + 封面/歌词点状指示（居中，宽屏分栏时常驻歌词无需切换） + 分享/更多 */
  @Builder
  PlayerTopBar(showToggle: boolean) {
    Row() {
      Row() {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(26)
          .fontColor([$r('sys.color.icon_primary')])
          .onClick(() => {
            // 一镜到底收起回迷你条
            PlayerExpandAnimController.collapse();
          })
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      // 封面 / 歌词 / 评论：三点指示器（点击圆点切换；左右滑动切页手势保留在内容区）
      if (showToggle) {
        Row({ space: 6 }) {
          ForEach([0, 1, 2], (i: number) => {
            Column()
              .width(this.dotActive(i) ? 16 : 6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.dotActive(i) ?
                $r('sys.color.font_primary') : $r('sys.color.font_tertiary'))
              .opacity(this.dotActive(i) ? 1 : 0.45)
              .animation({ duration: 200, curve: Curve.EaseOut })
              .onClick(() => {
                if (i === 2) {
                  // 第三点：评论（左滑屏幕同样打开评论区）
                  this.openComments();
                } else {
                  this.currIndex = i;
                  this.onSegmentSelected(i);
                }
              })
          }, (i: number) => 'dot_' + i.toString() + (this.dotActive(i) ? '_on' : '_off'))
        }
        .height(30)
        .alignItems(VerticalAlign.Center)
      }

      Row({ space: 18 }) {
        SymbolGlyph($r('sys.symbol.rectangle_and_arrowshape_turn_up_right'))
          .fontSize(20)
          .fontColor([$r('sys.color.icon_primary')])
          .onClick(() => {
            this.shareCurrent();
          })
        SymbolGlyph($r('sys.symbol.more'))
          .fontSize(20)
          .fontColor([$r('sys.color.icon_primary')])
          .onClick(() => {
            this.openMorePage();
          })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
      .padding({ right: useSidebarLayout(appState.WidthBp, appState.screenWidth, appState.displayWidth) ? '11.5%' : 0 })
    }
    .width('100%')
    .height(32)
    .opacity(playerAnim.topBarOpacity)
    .padding({ bottom: this.useSplitLayout() ? 4 : 16 })
  }

  private panOptionL: PanGestureOptions = new PanGestureOptions({ direction: PanDirection.Left, distance: 50 })
  private panOptionR: PanGestureOptions = new PanGestureOptions({ direction: PanDirection.Right, distance: 50 })

  /** 封面区（竖屏专用：点击/左滑进入歌词模式，长按手动换封面，撑满剩余高度） */
  @Builder
  CoverArea() {
    Stack({ alignContent: Alignment.Bottom }){
      // 封面（点击/左滑进入歌词模式）
      Column() {
        Stack(){
          if (this.currentMusic !== null && this.currentMusic.artwork.length > 0) {
            Image(ArtworkCache.resolve(this.currentMusic.artwork))
              .width(280)
              .aspectRatio(1)
              //.sourceSize({ width: 280, height: 280 })会造成封面变形
              .borderRadius(this.coverRadius())
              .objectFit(ImageFit.Cover)
              .shadow({
                radius: 80,
                color: $r('sys.color.slider_block_shadow_color'),
                offsetX: 0,
                offsetY: 0
              })
              .id('player_page_cover')
              .opacity(playerAnim.bigCoverHidden ? 0 : 1)
              .draggable(false)
          } else {
            Column() {
              SymbolGlyph($r('sys.symbol.music'))
                .fontSize(64)
                .fontColor([$r('sys.color.icon_secondary')])
            }
            .width(280)
            .height(280)
            .borderRadius(this.coverRadius())
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .id('player_page_cover')
            .opacity(playerAnim.bigCoverHidden ? 0 : 1)
            .shadow({
              radius: 80,
              color: $r('sys.color.slider_block_shadow_color'),
              offsetX: 0,
              offsetY: 0
            })
          }

          // 黑胶样式：封面中心加唱片孔（纯装饰，不拦截点击）
          if (this.coverStyle === 'vinyl') {
            Column()
              .width(52)
              .height(52)
              .borderRadius(26)
              .backgroundColor($r('sys.color.background_secondary'))
              .border({ width: 3, color: $r('sys.color.comp_background_tertiary') })
              .hitTestBehavior(HitTestMode.None)
              .opacity(playerAnim.bigCoverHidden ? 0 : 1)
          }

          // 封面右下角的搜索图标已移除：长按封面即可手动替换封面（见下方手势）
        }
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      // 封面整体上移（offset 只影响绘制与命中，不改变占位，歌曲名/歌手/进度条位置不变）
      .offset({ y: -70 })
      .onClick(() => {
        this.currIndex = 1
        this.enterLyricMode();
      })
      // 上滑任意位置展开推荐相似歌曲（优先级高于页面级下拉收起）
      .priorityGesture(
        PanGesture({ direction: PanDirection.Up, distance: 28 })
          .onActionEnd((event: GestureEvent) => {
            if (event.offsetY < -20) {
              this.openSimilarSongs();
            }
          })
      )
      .gesture(
        GestureGroup(GestureMode.Exclusive,
          // 长按封面：手动选择封面（原封面右下角搜索图标的入口）
          LongPressGesture({ repeat: false, duration: 500 })
            .onAction((_event: GestureEvent) => {
              this.pickCoverForCurrentMusic();
            }),
          PanGesture(this.panOptionL)
            .onActionStart((event: GestureEvent) => {
              if (event) {
                this.currIndex = 1
                this.enterLyricMode();
              }
            })
        )
      )

    }
    // 撑满剩余高度：封面在剩余空间中居中，歌曲名/歌手紧随其后（恢复 3.0.3.2 首版位置）
    .layoutWeight(1)
    .transition(TransitionEffect.OPACITY)
  }

  /**
   * 底部推荐入口：播放键正下方的灰色上箭头（带上下跳动动画），
   * 点击或上滑展开半屏「推荐相似歌曲」。封面页与歌词页共用同一位置。
   * （原「上滑展开评论区」入口已移到左滑：封面 → 歌词 → 评论 三页顺序）
   */
  @Builder
  CommentArrow() {
    Column() {
      SymbolGlyph($r('sys.symbol.chevron_up'))
        .fontSize(16)
        .fontColor([$r('sys.color.font_tertiary')])
        .opacity(0.55)
        .translate({ y: this.commentArrowY })
    }
    .width('100%')
    .height(20)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .margin({ top: 4 })
    // 只平移箭头本身，不挤压上方控制区（offset 不参与布局）
    .offset({ y: 24 })
    .onAppear((): void => {
      this.startCommentArrowAnim();
    })
    .priorityGesture(
      PanGesture({ direction: PanDirection.Up, distance: 18 })
        .onActionEnd((event: GestureEvent) => {
          if (event.offsetY < -12) {
            this.openSimilarSongs();
          }
        })
    )
    .onClick(() => {
      this.openSimilarSongs();
    })
  }


  /** 歌词区（横向滑动返回封面） */
  @Builder
  LyricArea() {
    // 歌词区：横向滑动返回封面
    Column() {
      if (this.lyricLoading) {
        Column({ space: 8 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color($r('sys.color.icon_tertiary'))
          Text('歌词加载中…')
            .fontSize(13)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.lyrics.length === 0) {
        Column() {
          Text('暂无歌词')
            .fontSize(14)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        LyricView({
          lyrics: this.lyrics,
          positionProvider: (): number => trackPlayer.getProgress().position,
          isPlaying: this.isPlaying,
          fontScale: this.lyricFontScale(),
          highlightColor: appState.accentColor,
          showTranslation: this.showTranslation,
          hasTranslation: this.hasTranslation,
          lyricOffset: this.lyricShiftSeconds(),
          alignMode: this.lyricAlign,
          vertical: this.lyricVertical,
          onSeek: (time: number): void => {
            trackPlayer.seekTo(time);
          },
          onLyricLineChange: (item: ParsedLrcItem | null): void => {
            this.currentLyric = item;
          }
        })
      }

    }
    .width('100%')
    .layoutWeight(1)
    // 右滑返回封面 / 左滑继续前进到评论区（与顶部三点「封面 / 歌词 / 评论」一致）
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture(this.panOptionR)
          .onActionStart((event: GestureEvent) => {
            if (event) {
              this.currIndex = 0
              this.setLyricMode(false);
            }
          }),
        PanGesture(this.panOptionL)
          .onActionEnd((event: GestureEvent) => {
            if (event.offsetX < -20) {
              this.openComments();
            }
          })
      )
    )
    .transition(TransitionEffect.OPACITY)
  }

  /** 歌曲信息（居中版，竖屏播放页专用）：歌曲名居中，歌手·专辑在下一行居中 */
  @Builder
  SongInfoCentered() {
    if (this.currentMusic !== null) {
      Column({ space: 6 }) {
        // 歌名 + 来源徽章
        Row({ space: 6 }) {
          Text(this.currentMusic.title)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .constraintSize({ maxWidth: '58%' })
          if (this.currentMusic.platform.length > 0) {
            Text(this.currentMusic.platform)
              .fontSize(10)
              .fontColor(Color.White)
              .maxLines(1)
              .padding({ left: 5, right: 5, top: 2, bottom: 2 })
              .borderRadius(4)
              .backgroundColor(appState.accentColor)
          }
          if (this.spatialAudioOn) {
            Text('空间音频')
              .fontSize(11)
              .fontColor(Color.White)
              .padding(5)
              .borderRadius(3)
              .backgroundColor('#ffffaa00')
          }
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)

        // 歌手（+专辑）：音质标签已回到进度条时间行中间
        Row() {
          Text(this.currentMusic.artist +
            (this.currentMusic.album.length > 0 ? ' · ' + this.currentMusic.album : ''))
            .fontSize(13)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '76%' })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .margin({ top: this.compactGap(20) })
    }
  }

  /** 歌曲信息（s：分栏缩放系数，竖屏传 1 保持原样式） */
  @Builder
  SongInfo(s: number) {
    // 歌曲信息
    if (this.currentMusic !== null) {
      Column({ space: Math.max(4, Math.round(6 * s)) }) {
        Row({ space: 3 }) {
          Text(this.currentMusic.title)
            .fontSize(Math.max(18, Math.round(22 * s)))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
          if (this.spatialAudioOn) {
            Text('空间音频')
              .fontSize(11)
              .fontColor(Color.White)
              .padding(5)
              .borderRadius(3)
              .backgroundColor('#ffffaa00')
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.currentMusic.artist +
          (this.currentMusic.album.length > 0 ? ' · ' + this.currentMusic.album : ''))
          .fontSize(Math.max(12, Math.round(13 * s)))
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: this.compactGap(20) })
    }
  }

  /** 当前行歌词（仅封面模式显示；横屏分栏空间紧凑不展示） */
  @Builder
  CurrentLyricPreview() {
    Column({ space: 3 }) {
      if (this.lyricLoading) {
        Text('歌词加载中…')
          .fontSize(13)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else if (this.currentLyric === null) {
        Text('暂无歌词')
          .fontSize(13)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else {
        Text(this.currentLyric.lrc)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.currentLyric.translation.length > 0) {
          Text(this.currentLyric.translation)
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
    }
    .width('100%')
    .height(42)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .margin({ top: this.compactGap(10) })
    .transition(TransitionEffect.OPACITY)
  }

  /** 进度条（s：分栏缩放系数，竖屏传 1 保持原样式） */
  @Builder
  ProgressArea(s: number) {
    // 进度条
    Column() {
      Slider({
        value: Math.min(this.currentPosition, this.sliderMax()),
        min: 0,
        max: this.sliderMax(),
        style: SliderStyle.NONE
      })
        .height(Math.max(15, Math.round(20 * s)))
        .selectedColor($r('sys.color.icon'))
        .trackColor($r('sys.color.comp_background_tertiary'))
        .blockColor($r('sys.color.icon'))
        .trackThickness(this.isSeeking ? 8 : 5)
        .width('100%')
        .attributeModifier(sliderImmersiveModifier)
        .onChange((value: number, mode: SliderChangeMode) => {
          this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, (): void => {
            // Slider 在 value/max 动画不同步时可能越界回调负数，统一钳位到 [0, sliderMax]
            const v = value > 0 ? Math.min(value, this.sliderMax()) : 0;
            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
              this.isSeeking = true;
              this.currentPosition = v;
            } else {
              // End（拖动结束）/ Click（点按）：提交进度
              this.isSeeking = false;
              this.currentPosition = v;
              trackPlayer.seekTo(v);
            }
          });
        })
      Row() {
        Text(formatDuration(this.currentPosition))
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
        Text(this.duration > 0 ? formatDuration(this.duration) : '--:--')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)
      .margin({ top: 2 })
    }
    .width('100%')
    .margin({ top: this.compactGap(3), bottom: this.compactGap(3) })
  }

  /** 播放控制：循环模式 | 上一首 | 播放/暂停 | 下一首 | 播放队列（图标采用官方模板资源，s：分栏缩放系数） */
  @Builder
  ControlsRow(s: number) {
    Row() {
      SymbolGlyph(this.repeatIcon())
        .fontSize(Math.max(20, Math.round(24 * s)))
        .fontColor([$r('sys.color.icon_secondary')])
        .padding(Math.max(2, Math.round(4 * s)))
        .onClick(() => {
          this.toggleRepeatMode();
        })

      Image($r('app.media.ic_public_forward'))
        .controlImageBuilder()
        .width(Math.max(24, Math.round(32 * s)))
        .fillColor($r('sys.color.icon_primary'))
        .onClick(() => {
          this.skipToPrevious();
        })

      if (this.sourceLoading) {
        // 切歌拉源中：播放键转圈
        CommonLoading({ sizeValue: Math.max(42, Math.round(58 * s)), loadColor: $r('sys.color.icon_primary') })
      } else {
        Image(this.isPlaying ? $r('app.media.ic_public_play') : $r('app.media.ic_public_pause'))
          .controlImageBuilder()
          .width(Math.max(52, Math.round(72 * s)))
          .fillColor($r('sys.color.icon_primary'))
          .onClick(() => {
            this.togglePlay();
          })
      }

      Image($r('app.media.ic_public_next'))
        .controlImageBuilder()
        .width(Math.max(24, Math.round(32 * s)))
        .fillColor($r('sys.color.icon_primary'))
        .onClick(() => {
          this.skipToNext();
        })

      SymbolGlyph($r('sys.symbol.music_note_list'))
        .fontSize(Math.max(20, Math.round(24 * s)))
        .fontColor([$r('sys.color.icon_secondary')])
        .padding(Math.max(2, Math.round(4 * s)))
        .onClick(() => {
          this.activeSheet = PlayerPage.SHEET_QUEUE;
          this.isSheetVisible = true;
        })
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 8, right: 8 })
    .margin({ top: this.compactGap(16) })
  }

  /** 播放队列半模态 */
  @Builder
  QueueSheetBuilder() {
    QueueSheet()
  }

  /** 当前激活的半模态面板：依据 activeSheet 枚举分发到对应 builder（评论已改为第三页，不再走半屏） */
  @Builder
  ActiveSheetBuilder() {
    if (this.activeSheet === PlayerPage.SHEET_QUEUE) {
      this.QueueSheetBuilder()
    } else if (this.activeSheet === PlayerPage.SHEET_SIMILAR) {
      this.SimilarSheetBuilder()
    } else if (this.activeSheet === PlayerPage.SHEET_LYRIC_EDIT) {
      this.LyricEditSheetBuilder()
    }
  }

  /** 歌词编辑半屏：直接在文本域里改 LRC，保存后歌词页与桌面歌词同步更新 */
  @Builder
  LyricEditSheetBuilder() {
    Column({ space: 10 }) {
      Text('编辑歌词')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
      Text('支持 LRC 时间标签（如 [00:12.34]歌词），保存后歌词页与桌面歌词都会使用新内容')
        .fontSize(11)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
      TextArea({ text: this.lyricDraft, placeholder: '在这里编辑歌词…' })
        .width('100%')
        .layoutWeight(1)
        .fontSize(13)
        .backgroundColor(cardBgColor())
        .borderRadius(12)
        .onChange((value: string): void => {
          this.lyricDraft = value;
        })
      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .height(46)
          .fontSize(15)
          .fontColor($r('sys.color.font_primary'))
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .onClick((): void => {
            this.isSheetVisible = false;
            this.activeSheet = PlayerPage.SHEET_NONE;
          })
        Button('保存')
          .layoutWeight(1)
          .height(46)
          .fontSize(15)
          .fontColor(Color.White)
          .backgroundColor(appState.accentColor)
          .onClick((): void => {
            this.saveLyricDraft();
          })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 16 })
  }

  /** 推荐相似歌曲半模态（底部箭头上滑展开，半屏）：同歌手 → 同专辑 → 同音源 顺序推荐 */
  @Builder
  SimilarSheetBuilder() {
    Column() {
      Row({ space: 8 }) {
        Text('推荐相似歌曲')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
        Blank()
        Text(this.similarSongs.length > 0 ? this.similarSongs.length.toString() + ' 首' : '')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')
      .margin({ top: 4, bottom: 2 })

      Text('依据当前歌曲的同歌手、同专辑与同音源挑选')
        .fontSize(11)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
        .margin({ bottom: 8 })

      if (this.similarSongs.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.music_note_list'))
            .fontSize(32)
            .fontColor([$r('sys.color.icon_tertiary')])
          Text('暂无相似歌曲推荐')
            .fontSize(13)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 4 }) {
          ForEach(this.similarSongs, (item: MusicItem, index: number) => {
            ListItem() {
              Row({ space: 12 }) {
                Stack() {
                  if (item.artwork.length > 0) {
                    Image(ArtworkCache.resolve(item.artwork))
                      .width(44)
                      .height(44)
                      .borderRadius(10)
                      .objectFit(ImageFit.Cover)
                      .alt($r('app.media.altImage'))
                      .draggable(false)
                  } else {
                    Column() {
                      SymbolGlyph($r('sys.symbol.music'))
                        .fontSize(20)
                        .fontColor([$r('sys.color.icon_tertiary')])
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(10)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .justifyContent(FlexAlign.Center)
                  }
                }
                .width(44)
                .height(44)

                Column({ space: 3 }) {
                  Text(item.title)
                    .fontSize(14)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(item.artist.length > 0 ? item.artist : '未知歌手')
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(18)
                  .fontColor([$r('sys.color.icon_secondary')])
              }
              .width('100%')
              .height(60)
              .padding({ left: 12, right: 12 })
              .borderRadius(12)
              .backgroundColor(cardBgColor())
            }
            .onClick((): void => {
              this.playSimilar(item);
            })
          }, (item: MusicItem, index: number) => 'sim_' + item.platform + item.id + index.toString())
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 12 })
  }

  /** 投播组件自定义图标（s：分栏缩放系数，与其他功能按钮图标保持一致） */
  @Builder
  CastPickerIcon(s: number) {
    SymbolGlyph($r('sys.symbol.airplayaudio'))
      .fontSize(Math.max(20, Math.round(24 * s)))
      .fontColor([$r('sys.color.icon_secondary')])
  }

  /** 评论页（第三页）：就地展示评论列表，分页加载，触底续拉；右滑回到歌词页 */
  @Builder
  CommentsArea() {
    Column() {
      Row({ space: 8 }) {
        Text('评论')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
        Blank()
        if (!this.commentsLoading || this.comments.length > 0) {
          Text(this.comments.length.toString() + ' 条')
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
        }
      }
      .width('100%')
      .height(36)
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center)

      if (this.commentsLoading && this.comments.length === 0) {
        Column({ space: 8 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color($r('sys.color.icon_tertiary'))
          Text('评论加载中…')
            .fontSize(13)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.comments.length === 0) {
        Column() {
          Text('暂无评论')
            .fontSize(14)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List() {
          LazyForEach(this.commentSource, (item: CommentItem) => {
            ListItem() {
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  if (item.avatar.length > 0) {
                    Image(item.avatar)
                      .width(36)
                      .height(36)
                      .borderRadius(18)
                      .objectFit(ImageFit.Cover)
                      .alt($r('app.media.altImage'))
                      .draggable(false)
                  } else {
                    Column() {
                      SymbolGlyph($r('sys.symbol.person'))
                        .fontSize(18)
                        .fontColor([$r('sys.color.icon_secondary')])
                    }
                    .width(36)
                    .height(36)
                    .borderRadius(18)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .justifyContent(FlexAlign.Center)
                    .alignItems(HorizontalAlign.Center)
                  }
                  Column({ space: 2 }) {
                    Text(item.nickName.length > 0 ? item.nickName : '匿名用户')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text((item.location.length > 0 ? item.location + ' · ' : '') +
                      PlayerPage.formatCommentTime(item.createAt))
                      .fontSize(11)
                      .fontColor($r('sys.color.font_tertiary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.heart'))
                      .fontSize(13)
                      .fontColor([$r('sys.color.icon_tertiary')])
                    if (item.likeCount > 0) {
                      Text(item.likeCount.toString())
                        .fontSize(11)
                        .fontColor($r('sys.color.font_tertiary'))
                    }
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)

                Text(item.comment)
                  .fontSize(14)
                  .fontColor($r('sys.color.font_primary'))
                  .lineHeight(20)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ top: 12, bottom: 12 })
            }
          }, (item: CommentItem, index: number) => item.id + '_' + index.toString())

          if (!this.commentsEnded) {
            ListItem() {
              Column() {
                if (this.commentsLoading) {
                  LoadingProgress()
                    .width(22)
                    .height(22)
                    .color($r('sys.color.icon_tertiary'))
                } else {
                  Text('上拉加载更多')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                }
              }
              .width('100%')
              .height(48)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
        .divider({
          strokeWidth: 0.5,
          color: $r('sys.color.comp_divider'),
          startMargin: 0,
          endMargin: 0
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          this.loadMoreComments();
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 2, right: 2 })
    // 右滑返回歌词页（顺序：封面 → 歌词 → 评论）
    .gesture(
      PanGesture(this.panOptionR)
        .onActionEnd((event: GestureEvent) => {
          if (event.offsetX > 20) {
            this.backToLyricPage();
          }
        })
    )
    .transition(TransitionEffect.OPACITY)
  }
}

@Extend(ListItem)
function ListItemStyle() {
  .width('100%')
  .borderRadius(16)
  .padding(12)
  .backgroundColor(cardBgColor())
}

/** 播控图标统一外观（与官方播放器模板一致：正方形、留一点透明度、等比铺满） */
@Extend(Image)
function controlImageBuilder() {
  .aspectRatio(1)
  .opacity(0.86)
  .objectFit(ImageFit.Contain)
}