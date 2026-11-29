import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../view/CommonNav';
import { HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { appState, cardBgColor } from '../entryability/AppState';
import { IsApiVersion_24 } from '../utils/BarScrollHelper';
import { ArtworkCache } from '../utils/ArtworkCache';
import { MusicItem } from '../common/model/MediaTypes';
import { musicHistory } from '../core/MusicHistory';
import { trackPlayer } from '../core/TrackPlayer';
import { getLevelColor, LevelInfo, LEVEL_TEXT_COLOR, listeningLevel } from '../utils/ListeningLevel';
import { DialogManager } from '../utils/DialogUtils';
import { showUiToast } from '../utils/UiUtils';

/** 榜单默认展示条数（超出后可展开全部） */
const RANK_PREVIEW: number = 10;
/** 榜单最多参与计算的条数（播放历史上限 50，留一点余量） */
const RANK_MAX: number = 50;
/** 记录行高（时间轴竖线按整行高绘制，保证跨行连续） */
const RECORD_ROW_HEIGHT: number = 56;

/** 榜单时间范围：日榜 / 周榜 / 月榜 / 累计榜 */
const RANGE_DAY: number = 0;
const RANGE_WEEK: number = 1;
const RANGE_MONTH: number = 2;
const RANGE_ALL: number = 3;
/** 分段短标签（胶囊内展示） */
const RANGE_LABELS: Array<string> = ['日', '周', '月', '总'];
/** 分段说明前缀（副标题展示） */
const RANGE_TITLES: Array<string> = ['今日', '本周', '本月', '累计'];
/** 各范围无数据时的空态提示 */
const RANGE_EMPTY_HINTS: Array<string> = ['今天还没有播放过歌曲', '本周还没有播放过歌曲',
  '本月还没有播放过歌曲', '还没有播放过歌曲'];

/** 榜单 / 记录共用的单曲条目（count：播放次数；lastAt：最近播放时间戳） */
interface TraceRow {
  item: MusicItem;
  count: number;
  lastAt: number;
}

/** 记录视图的按天分组 */
interface TraceDayGroup {
  key: string;
  label: string;
  rows: Array<TraceRow>;
}

/** 喜爱歌手条目（喜爱歌手区，按播放次数排序） */
interface ArtistRow {
  name: string;
  count: number;
}

/** 喜爱歌手最多展示人数 */
const ARTIST_MAX: number = 10;

/** 三个并列子签：喜爱歌手 / 常听榜单 / 听歌记录 */
const VIEW_ARTIST: number = 0;
const VIEW_RANK: number = 1;
const VIEW_RECORD: number = 2;

/** 两位补零 */
function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 时间戳 → HH:mm（无时间戳显示占位） */
function clockOf(timestamp: number): string {
  if (timestamp <= 0) {
    return '--:--';
  }
  const date = new Date(timestamp);
  return pad2(date.getHours()) + ':' + pad2(date.getMinutes());
}

/** 时间戳 → 今天 / 昨天 / 09月12日 / 2025年09月12日 */
function dayLabelOf(timestamp: number): string {
  if (timestamp <= 0) {
    return '更早';
  }
  const now = new Date();
  const date = new Date(timestamp);
  const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const startOfDay = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
  const diffDays = Math.round((startOfToday - startOfDay) / 86400000);
  if (diffDays <= 0) {
    return '今天';
  }
  if (diffDays === 1) {
    return '昨天';
  }
  const monthDay = (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日';
  return date.getFullYear() === now.getFullYear() ? monthDay :
    date.getFullYear().toString() + '年' + monthDay;
}

/** 时间戳 → 分组键（按自然日） */
function dayKeyOf(timestamp: number): string {
  if (timestamp <= 0) {
    return 'unknown';
  }
  const date = new Date(timestamp);
  return date.getFullYear().toString() + '-' + pad2(date.getMonth() + 1) + '-' + pad2(date.getDate());
}

/** 累计秒数 → 小时 / 分钟（用于大数字与单位分段排版） */
class DurationParts {
  hours: number = 0;
  minutes: number = 0;
}

function splitDuration(totalSeconds: number): DurationParts {
  const parts = new DurationParts();
  const totalMinutes = Math.floor(Math.max(0, totalSeconds) / 60);
  parts.hours = Math.floor(totalMinutes / 60);
  parts.minutes = totalMinutes % 60;
  return parts;
}

/**
 * 音迹页：把「听歌记录」与「常听榜单」放进同一条时间脉络里。
 *
 * 版式（自上而下，均为圆角 16 的块状卡片，与「我的歌单」页同一套卡片语言）：
 * 1. 轨迹总览卡：主题色渐变底 + 波形水印；累计时长大数字 / 等级徽章与升级进度 /
 *    三项计数（累计曲目、播放次数、单曲最高）/ 最常听歌手
 * 2. 子签切换：喜爱歌手 / 常听榜单 / 听歌记录（胶囊，选中填充主题色，三个视图互斥）
 * 3. 时间范围行：日 / 周 / 月 / 总（喜爱歌手与常听榜单共用，听歌记录不显示）
 * 4. 喜爱歌手卡：前三名三角形排布（预留圆形歌手图像位），其余按次数排序，最多 10 位
 * 5. 榜单卡：名次（前三名主题色）+ 封面 + 歌名/歌手 + 热度条 + 播放次数；超过 10 首可展开
 * 6. 记录卡：按「今天 / 昨天 / 日期」分组，左侧时间轴（圆点 + 竖线）串起每条记录
 * 7. 空态：无任何记录时的引导卡
 *
 * 数据来源：musicHistory.history（按最近播放去重排序）+ musicHistory.getStat（次数/时间）
 *          + listeningLevel（累计时长与等级）
 */
@ComponentV2
export struct YinjiPage {
  @Param hostTabIndex: number = 1;
  private scroller: Scroller = new Scroller();
  /** 听歌等级（累计时长换算） */
  @Local levelInfo: LevelInfo = { level: 1, current: 0, need: 1000, totalSeconds: 0, percent: 0 };
  /** 计算用时长分段 */
  @Local duration: DurationParts = splitDuration(0);
  /** 榜单（按播放次数降序） */
  @Local rankRows: Array<TraceRow> = [];
  /** 记录（按最近播放降序，即播放历史原序） */
  @Local recordRows: Array<TraceRow> = [];
  /** 记录按天分组 */
  @Local dayGroups: Array<TraceDayGroup> = [];
  /** 累计曲目数 */
  @Local trackCount: number = 0;
  /** 累计播放次数 */
  @Local playCount: number = 0;
  /** 单曲最高播放次数（累计，用于总览卡与总榜热度基准） */
  @Local maxCount: number = 1;
  /** 当前榜单的热度基准（随日/周/月/总切换） */
  @Local rankMax: number = 1;
  /** 当前榜单时间范围内的播放总次数 */
  @Local rankPlays: number = 0;
  /** 榜单时间范围（RANGE_DAY / WEEK / MONTH / ALL） */
  @Local rankRange: number = RANGE_DAY;
  /** 全部曲目的累计统计（榜单各时间范围共用的数据源） */
  private allRows: Array<TraceRow> = [];
  /** 喜爱歌手（随榜单时间范围同步，最多 10 位） */
  @Local artistRows: Array<ArtistRow> = [];
  /** 最常听歌手（累计口径，与时间范围无关） */
  @Local topArtist: string = '';
  @Local topArtistCount: number = 0;
  /** 当前视图：0 喜爱歌手 / 1 常听榜单 / 2 听歌记录（三个并列子签） */
  @Local viewIndex: number = VIEW_ARTIST;
  /** 榜单是否展开全部 */
  @Local rankExpanded: boolean = false;
  /** 正在播放的歌曲键（用于高亮记录/榜单中当前曲目） */
  @Local currentKey: string = '';

  aboutToAppear(): void {
    this.rebuild();
    // 播放历史变化（切歌、清空、恢复备份）后即时刷新
    musicHistory.onHistoryUpdated((): void => {
      this.rebuild();
    });
    const music = trackPlayer.currentMusic;
    this.currentKey = music !== null ? music.platform + '@' + music.id : '';
    trackPlayer.onCurrentMusicChanged((music2: MusicItem | null): void => {
      this.currentKey = music2 !== null ? music2.platform + '@' + music2.id : '';
    });
  }

  /** 切回本页时刷新（听歌时长在播放中持续累加，切 tab 回来要看到最新值） */
  @Monitor('hostTabIndex')
  onHostTabChanged(): void {
    if (this.hostTabIndex === 1) {
      this.rebuild();
    }
  }

  /** 从存储重建统计、榜单与记录分组 */
  private rebuild(): void {
    this.levelInfo = listeningLevel.getLevelInfo();
    this.duration = splitDuration(this.levelInfo.totalSeconds);

    const history: Array<MusicItem> = musicHistory.history;
    const rows: Array<TraceRow> = [];
    let plays = 0;
    let peak = 1;
    // 最常听歌手：按歌手累计播放次数聚合（与时间范围无关）
    const artistPlays: Map<string, number> = new Map<string, number>();
    for (const item of history) {
      const stat = musicHistory.getStat(item);
      // 旧版本记录可能没有统计条目：按 1 次计，避免榜单出现 0 次
      const count = stat !== null && stat.count > 0 ? stat.count : 1;
      const lastAt = stat !== null ? stat.lastAt : 0;
      const row: TraceRow = { item: item, count: count, lastAt: lastAt };
      rows.push(row);
      plays += count;
      peak = Math.max(peak, count);
      const artist = item.artist.length > 0 ? item.artist : '未知歌手';
      const prev = artistPlays.get(artist);
      artistPlays.set(artist, (prev === undefined ? 0 : prev) + count);
    }

    // 最常听歌手
    let artist = '';
    let artistCount = 0;
    for (const name of artistPlays.keys()) {
      const value = artistPlays.get(name);
      if (value !== undefined && value > artistCount) {
        artist = name;
        artistCount = value;
      }
    }

    // 榜单：次数降序，同次数按最近播放
    const ranked = rows.slice();
    ranked.sort((a: TraceRow, b: TraceRow): number => {
      if (b.count !== a.count) {
        return b.count - a.count;
      }
      return b.lastAt - a.lastAt;
    });

    // 记录按自然日分组（保持历史原序）
    const groups: Array<TraceDayGroup> = [];
    let currentKey = '';
    for (const row of rows) {
      const key = dayKeyOf(row.lastAt);
      if (key !== currentKey || groups.length === 0) {
        currentKey = key;
        const groupRows: Array<TraceRow> = [];
        const group: TraceDayGroup = {
          key: key + '_' + groups.length.toString(),
          label: dayLabelOf(row.lastAt),
          rows: groupRows
        };
        groups.push(group);
      }
      groups[groups.length - 1].rows.push(row);
    }

    this.allRows = rows;
    this.recordRows = rows;
    this.dayGroups = groups;
    this.trackCount = rows.length;
    this.playCount = plays;
    this.maxCount = peak;
    this.topArtist = artist;
    this.topArtistCount = artistCount;
    // 榜单按当前时间范围重新聚合
    this.refreshRank();
  }

  /** 当前榜单时间范围的起点时间戳（日=今天 0 点；周=本周一 0 点；月=本月 1 日 0 点；总=0） */
  private rangeStart(range: number): number {
    const now = new Date();
    if (range === RANGE_DAY) {
      return new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    }
    if (range === RANGE_WEEK) {
      // 自然周从周一开始：getDay() 周日为 0，换算成「距本周一的天数」
      const offset = (now.getDay() + 6) % 7;
      return new Date(now.getFullYear(), now.getMonth(), now.getDate() - offset).getTime();
    }
    if (range === RANGE_MONTH) {
      return new Date(now.getFullYear(), now.getMonth(), 1).getTime();
    }
    return 0;
  }

  /**
   * 按当前时间范围重建榜单。
   * 日/周/月：按播放流水（musicHistory.playLogs）在时间窗内聚合次数；
   * 总：直接用累计统计（与旧版行为一致）。
   */
  private refreshRank(): void {
    const range = this.rankRange;
    if (range === RANGE_ALL) {
      const ranked = this.allRows.slice();
      ranked.sort((a: TraceRow, b: TraceRow): number => {
        if (b.count !== a.count) {
          return b.count - a.count;
        }
        return b.lastAt - a.lastAt;
      });
      this.rankRows = ranked.slice(0, RANK_MAX);
      this.rankMax = Math.max(1, this.maxCount);
      this.rankPlays = this.playCount;
      this.buildArtists(null);
      return;
    }

    const since = this.rangeStart(range);
    const counts: Map<string, number> = new Map<string, number>();
    const lastAts: Map<string, number> = new Map<string, number>();
    let plays = 0;
    for (const log of musicHistory.playLogs) {
      if (log.at < since) {
        continue;
      }
      const prev = counts.get(log.key);
      counts.set(log.key, (prev === undefined ? 0 : prev) + 1);
      const prevAt = lastAts.get(log.key);
      if (prevAt === undefined || log.at > prevAt) {
        lastAts.set(log.key, log.at);
      }
      plays += 1;
    }

    const rows: Array<TraceRow> = [];
    let peak = 0;
    for (const row of this.allRows) {
      const key = row.item.platform + '@' + row.item.id;
      const count = counts.get(key);
      if (count === undefined) {
        continue;
      }
      const at = lastAts.get(key);
      rows.push({ item: row.item, count: count, lastAt: at === undefined ? 0 : at });
      peak = Math.max(peak, count);
    }
    rows.sort((a: TraceRow, b: TraceRow): number => {
      if (b.count !== a.count) {
        return b.count - a.count;
      }
      return b.lastAt - a.lastAt;
    });

    this.rankRows = rows.slice(0, RANK_MAX);
    this.rankMax = Math.max(1, peak);
    this.rankPlays = plays;
    this.buildArtists(counts);
  }

  /**
   * 喜爱歌手聚合：counts 为 null 时按累计统计聚合（总），
   * 否则按时间窗内的播放流水次数聚合（日/周/月）；
   * 结果按播放次数降序，最多 ARTIST_MAX 位
   */
  private buildArtists(counts: Map<string, number> | null): void {
    const agg: Map<string, number> = new Map<string, number>();
    const bump = (name: string, value: number): void => {
      const prev = agg.get(name);
      agg.set(name, (prev === undefined ? 0 : prev) + value);
    };
    for (const row of this.allRows) {
      const name = row.item.artist.length > 0 ? row.item.artist : '未知歌手';
      if (counts === null) {
        bump(name, row.count);
      } else {
        const value = counts.get(row.item.platform + '@' + row.item.id);
        if (value !== undefined) {
          bump(name, value);
        }
      }
    }
    const list: Array<ArtistRow> = [];
    for (const name of agg.keys()) {
      const value = agg.get(name);
      list.push({ name: name, count: value === undefined ? 0 : value });
    }
    list.sort((a: ArtistRow, b: ArtistRow): number => b.count - a.count);
    this.artistRows = list.slice(0, ARTIST_MAX);
  }

  /** 切换榜单时间范围 */
  private switchRange(range: number): void {
    if (this.rankRange === range) {
      return;
    }
    this.rankRange = range;
    this.rankExpanded = false;
    this.refreshRank();
  }

  /** 榜单副标题：今日播放 N 次 / 累计播放 N 次 */
  private rangeSummary(): string {
    const title = RANGE_TITLES[this.rankRange];
    if (this.rankPlays === 0) {
      return title + '暂无播放';
    }
    return title + '播放 ' + this.rankPlays.toString() + ' 次';
  }

  /** 榜单实际展示行（默认 10 行，展开后全部） */
  private visibleRankRows(): Array<TraceRow> {
    return this.rankExpanded ? this.rankRows : this.rankRows.slice(0, RANK_PREVIEW);
  }

  /** 热度条宽度（按当前榜单内最高播放次数占比，最少 6% 保证可见） */
  private heatWidth(count: number): string {
    const percent = this.rankMax > 0 ? Math.round(count / this.rankMax * 100) : 100;
    return Math.max(6, Math.min(100, percent)).toString() + '%';
  }

  /** 曲目是否正在播放 */
  private isCurrent(item: MusicItem): boolean {
    return this.currentKey.length > 0 && this.currentKey === item.platform + '@' + item.id;
  }

  /** 平台标签：LX 自定义源常以一长串哈希作平台名，折叠为「自定义源」避免记录里出现乱码感文本 */
  private platformLabel(platform: string): string {
    if (platform.length === 0) {
      return '';
    }
    return platform.length > 8 ? '自定义源' : platform;
  }

  /** 以当前视图的完整列表为播放队列播放该曲目 */
  private playRow(row: TraceRow): void {
    const source = this.viewIndex === VIEW_RECORD ? this.recordRows : this.rankRows;
    const queue: Array<MusicItem> = [];
    for (const r of source) {
      queue.push(r.item);
    }
    if (queue.length === 0) {
      return;
    }
    trackPlayer.playWithReplacePlayList(row.item, queue).catch((_e: Object): void => {
    });
  }

  /** 清空全部听歌记录（二次确认） */
  private confirmClear(): void {
    if (this.recordRows.length === 0) {
      showUiToast(this.getUIContext(), '暂无听歌记录');
      return;
    }
    DialogManager.ConfirmDelete('确定清空全部听歌记录与播放统计吗？此操作不可恢复。', (): void => {
      musicHistory.clearMusic().then((): void => {
        this.rebuild();
        showUiToast(this.getUIContext(), '已清空听歌记录');
      });
    });
  }

  /** 标题栏菜单：清空记录（无记录时不展示） */
  private titleMenus(): Array<HdsNavigationMenuItemOptions> {
    if (this.recordRows.length === 0) {
      return [];
    }
    const clear: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('sys.symbol.trash'),
        label: '清空',
        action: (): void => {
          this.confirmClear();
        }
      }
    };
    return [clear];
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf($r('app.string.tab_yinji'), undefined, this.titleMenus()),
      isHideBackButton: true,
      embedded: true,
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      List({ scroller: this.scroller, space: 12 }) {
        // 轨迹总览
        ListItem() {
          this.HeroCard()
        }

        // 子签切换：喜爱歌手 / 常听榜单 / 听歌记录
        ListItem() {
          this.SwitchBar()
        }

        // 时间范围（喜爱歌手与常听榜单共用；听歌记录不分范围）
        if (this.recordRows.length > 0 && this.viewIndex !== VIEW_RECORD) {
          ListItem() {
            this.RangeBar()
          }
        }

        if (this.recordRows.length === 0) {
          ListItem() {
            this.EmptyCard()
          }
        } else if (this.viewIndex === VIEW_ARTIST) {
          ListItem() {
            this.ArtistCard()
          }
        } else if (this.viewIndex === VIEW_RANK) {
          ListItem() {
            this.RankCard()
          }
        } else {
          ListItem() {
            this.RecordCard()
          }
        }
      }
      .ListStyle()
    }
  }

  // ==================== ① 轨迹总览 ====================

  @Builder
  HeroCard() {
    Stack({ alignContent: Alignment.TopEnd }) {
      // 主题色渐变底（贴合强调色）：固定高度只铺卡片上半部，垂直方向淡出，不留硬边
      Column()
        .width('100%')
        .height(220)
        .linearGradient({
          angle: 180,
          colors: [[appState.accentColor, 0], ['#00000000', 1]]
        })
        .opacity(0.16)
      // 波形水印
      SymbolGlyph($r('sys.symbol.waveform'))
        .fontSize(112)
        .fontColor([appState.accentColor])
        .opacity(0.08)
        .offset({ x: 34, y: 16 })

      Column({ space: 14 }) {
        // 标题 + 等级徽章
        Row() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(14)
              .fontColor([appState.accentColor])
            Text('听歌轨迹')
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
          }
          .alignItems(VerticalAlign.Center)

          Blank()

          Row({ space: 3 }) {
            Text('LV')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(LEVEL_TEXT_COLOR)
            Text(this.levelInfo.level.toString())
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(LEVEL_TEXT_COLOR)
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(9)
          .backgroundColor(getLevelColor(this.levelInfo.level))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 累计时长
        Column({ space: 2 }) {
          Row() {
            if (this.duration.hours > 0) {
              Text(this.duration.hours.toString())
                .fontSize(34)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('sys.color.font_primary'))
              Text('小时')
                .fontSize(14)
                .fontColor($r('sys.color.font_secondary'))
                .margin({ left: 4, right: 10, bottom: 4 })
              if (this.duration.minutes > 0) {
                Text(this.duration.minutes.toString())
                  .fontSize(34)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('sys.color.font_primary'))
                Text('分钟')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                  .margin({ left: 4, bottom: 4 })
              }
            } else {
              Text(this.duration.minutes.toString())
                .fontSize(34)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('sys.color.font_primary'))
              Text('分钟')
                .fontSize(14)
                .fontColor($r('sys.color.font_secondary'))
                .margin({ left: 4, bottom: 4 })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)

          Text('累计听歌时长')
            .fontSize(11)
            .fontColor($r('sys.color.font_tertiary'))
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 等级进度
        Column({ space: 6 }) {
          Stack({ alignContent: Alignment.Start }) {
            Column()
              .width('100%')
              .height(4)
              .borderRadius(2)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
            Column()
              .width(this.levelInfo.percent.toString() + '%')
              .height(4)
              .borderRadius(2)
              .backgroundColor(appState.accentColor)
          }
          .width('100%')
          .height(4)

          Row() {
            Text(this.levelInfo.level >= 8 ? '已达最高等级' :
              '距 LV' + (this.levelInfo.level + 1).toString() + ' 还需 ' +
                Math.max(0, this.levelInfo.need - this.levelInfo.current).toString() + ' 分钟')
              .fontSize(11)
              .fontColor($r('sys.color.font_tertiary'))
            Blank()
            Text(this.levelInfo.percent.toString() + '%')
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
        }
        .width('100%')

        Divider()
          .color($r('sys.color.comp_divider'))
          .opacity(0.7)

        // 三项计数
        Row() {
          this.MetricCell(this.trackCount.toString(), '累计曲目')
          this.MetricDivider()
          this.MetricCell(this.playCount.toString(), '播放次数')
          this.MetricDivider()
          this.MetricCell(this.maxCount.toString(), '单曲最高')
        }
        .width('100%')

        // 最常听歌手（累计口径）
        if (this.topArtist.length > 0) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1'))
              .fontSize(12)
              .fontColor([$r('sys.color.icon_tertiary')])
            Text('最常听')
              .fontSize(11)
              .fontColor($r('sys.color.font_tertiary'))
            Text(this.topArtist)
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(this.topArtistCount.toString() + ' 次')
              .fontSize(11)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 16 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .backgroundColor(cardBgColor())
    .borderRadius(16)
    .clip(true)
  }

  /** 计数单元：大数字 + 标签 */
  @Builder
  MetricCell(value: string, label: string) {
    Column({ space: 3 }) {
      Text(value)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .maxLines(1)
      Text(label)
        .fontSize(11)
        .fontColor($r('sys.color.font_tertiary'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  /** 计数之间的竖分隔线 */
  @Builder
  MetricDivider() {
    Divider()
      .vertical(true)
      .height(28)
      .color($r('sys.color.comp_divider'))
  }

  // ==================== ② 子签切换 ====================

  @Builder
  SwitchBar() {
    Row({ space: 8 }) {
      this.SwitchChip('喜爱歌手', $r('sys.symbol.person_crop_circle_fill_1'), VIEW_ARTIST)
      this.SwitchChip('常听榜单', $r('sys.symbol.star_trophy'), VIEW_RANK)
      this.SwitchChip('听歌记录', $r('sys.symbol.list_bullet'), VIEW_RECORD)
      Blank()
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  /** 胶囊切换项：选中填充主题色 + 白字 */
  @Builder
  SwitchChip(label: string, icon: Resource, index: number) {
    Row({ space: 5 }) {
      SymbolGlyph(icon)
        .fontSize(12)
        .fontColor([this.viewIndex === index ? Color.White : $r('sys.color.icon_secondary')])
      Text(label)
        .fontSize(13)
        .fontWeight(this.viewIndex === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.viewIndex === index ? Color.White : $r('sys.color.font_secondary'))
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(18)
    .backgroundColor(this.viewIndex === index ? appState.accentColor : $r('sys.color.comp_background_tertiary'))
    .animation({ duration: 200, curve: Curve.EaseInOut })
    .onClick(() => {
      if (this.viewIndex === index) {
        return;
      }
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, (): void => {
        this.viewIndex = index;
        this.rankExpanded = false;
      });
      this.scroller.scrollTo({ xOffset: 0, yOffset: ScrollToTopYOffset(), animation: { duration: 220, curve: Curve.EaseOut } });
    })
  }

  /** 时间范围选择行：喜爱歌手与常听榜单共用 */
  @Builder
  RangeBar() {
    Row({ space: 8 }) {
      Text(this.viewIndex === VIEW_ARTIST ? '歌手统计范围' : '榜单统计范围')
        .fontSize(12)
        .fontColor($r('sys.color.font_tertiary'))
      Blank()
      this.RangeChips()
    }
    .width('100%')
    .padding({ left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
  }

  // ==================== ③ 常听榜单 ====================

  @Builder
  RankCard() {
    Column() {
      // 题头：标题（时间范围在页签下方的独立行切换）
      Row({ space: 8 }) {
        Text('常听榜单')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
        Blank()
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 2 })

      // 副标题：范围说明 + 条数
      Row({ space: 8 }) {
        Text(this.rangeSummary())
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
        Blank()
        Text(this.rankRows.length.toString() + ' 首')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 2, bottom: 6 })

      if (this.rankRows.length === 0) {
        this.RankEmpty()
      } else {
        ForEach(this.visibleRankRows(), (row: TraceRow, index: number) => {
          this.RankRow(row, index + 1)
        }, (row: TraceRow, index: number) => 'rank_' + this.rankRange.toString() + '_' +
          row.item.platform + '_' + row.item.id + '_' + row.count.toString() + '_' +
          (this.isCurrent(row.item) ? 'cur' : '') + '_' + index.toString())

        // 展开 / 收起
        if (this.rankRows.length > RANK_PREVIEW) {
          Row({ space: 4 }) {
            Text(this.rankExpanded ? '收起' : '展开全部 ' + this.rankRows.length.toString() + ' 首')
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
            SymbolGlyph(this.rankExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
              .fontSize(12)
              .fontColor([$r('sys.color.icon_tertiary')])
          }
          .width('100%')
          .height(40)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, (): void => {
              this.rankExpanded = !this.rankExpanded;
            });
          })
        }
      }
    }
    .width('100%')
    .padding({ bottom: 6 })
    .backgroundColor(cardBgColor())
    .borderRadius(16)
  }

  // ==================== ③ 喜爱歌手（常听榜单之前） ====================

  /** 喜爱歌手卡：前三名三角形排布（预留圆形歌手图像位），其余按次数排序，最多 10 位 */
  @Builder
  ArtistCard() {
    Column() {
      // 题头：标题（时间范围在页签下方的独立行切换）
      Row({ space: 8 }) {
        Text('喜爱歌手')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
        Blank()
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 2 })

      Row({ space: 8 }) {
        Text(this.artistSummary())
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
        Blank()
        Text(this.artistRows.length > 0 ? this.artistRows.length.toString() + ' 位' : '')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 2, bottom: 8 })

      if (this.artistRows.length === 0) {
        Text(RANGE_TITLES[this.rankRange] + '还没有听歌记录，暂无喜爱歌手')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 18, bottom: 26 })
      } else {
        // 前三名：三角形（第 1 名居中在上，第 2、3 名分列下方）
        Column({ space: 14 }) {
          this.TopArtist(this.artistAt(0), 1, 78)
          Row() {
            this.TopArtist(this.artistAt(1), 2, 64)
            this.TopArtist(this.artistAt(2), 3, 64)
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceEvenly)
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .padding({ top: 4, bottom: 12 })

        // 第 4-10 名：横向行排列
        if (this.artistRows.length > 3) {
          Divider()
            .color($r('sys.color.comp_divider'))
            .margin({ left: 12, right: 12 })
          Column() {
            ForEach(this.restArtists(), (row: ArtistRow, index: number) => {
              Row({ space: 10 }) {
                Text((index + 4).toString())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_tertiary'))
                  .width(18)
                  .textAlign(TextAlign.Center)
                // 圆形歌手图像占位（有图像后替换为 Image 圆形裁切）
                Column() {
                  SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1'))
                    .fontSize(18)
                    .fontColor([appState.accentColor])
                    .opacity(0.65)
                }
                .width(32)
                .height(32)
                .borderRadius(16)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Text(row.name)
                  .fontSize(13)
                  .fontColor($r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(row.count.toString() + ' 次')
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .height(46)
              .padding({ left: 12, right: 12 })
              .alignItems(VerticalAlign.Center)
            }, (row: ArtistRow, index: number) => 'artist_' + this.rankRange.toString() + '_' +
              row.name + '_' + row.count.toString() + '_' + index.toString())
          }
          .width('100%')
        }
      }
    }
    .width('100%')
    .padding({ bottom: 6 })
    .backgroundColor(cardBgColor())
    .borderRadius(16)
  }

  /** 喜爱歌手副标题 */
  private artistSummary(): string {
    return RANGE_TITLES[this.rankRange] + '播放最多的歌手';
  }

  /** 安全取歌手（越界返回空行，避免数组越界） */
  private artistAt(index: number): ArtistRow {
    if (index >= 0 && index < this.artistRows.length) {
      return this.artistRows[index];
    }
    return { name: '', count: 0 };
  }

  /** 第 4 名之后的歌手 */
  private restArtists(): Array<ArtistRow> {
    return this.artistRows.length > 3 ? this.artistRows.slice(3) : [];
  }

  /** 前三名歌手单元：圆形图像占位 + 名次角标 + 姓名 + 次数 */
  @Builder
  TopArtist(row: ArtistRow, rank: number, size: number) {
    if (row.name.length > 0) {
      Column({ space: 5 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          // 圆形歌手图像占位：后续接入真实歌手图时替换为 Image 圆形裁切
          Column() {
            SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1'))
              .fontSize(Math.round(size * 0.46))
              .fontColor([appState.accentColor])
              .opacity(0.7)
          }
          .width(size)
          .height(size)
          .borderRadius(size / 2)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Text(rank.toString())
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(rank === 1 ? Color.White : $r('sys.color.font_primary'))
            .textAlign(TextAlign.Center)
            .width(20)
            .height(20)
            .borderRadius(10)
            .backgroundColor(rank === 1 ? appState.accentColor : $r('sys.color.comp_background_secondary'))
        }
        .width(size)
        .height(size)

        Text(row.name)
          .fontSize(12)
          .fontWeight(rank === 1 ? FontWeight.Medium : FontWeight.Normal)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 96 })
          .textAlign(TextAlign.Center)
        Text(row.count.toString() + ' 次')
          .fontSize(10)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .alignItems(HorizontalAlign.Center)
    }
  }

  /** 时间范围分段：日 / 周 / 月 / 总（选中填充主题色） */
  @Builder
  RangeChips() {
    Row({ space: 2 }) {
      ForEach(RANGE_LABELS, (label: string, index: number) => {
        Text(label)
          .fontSize(12)
          .fontWeight(this.rankRange === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.rankRange === index ? Color.White : $r('sys.color.font_secondary'))
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 30 })
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(11)
          .backgroundColor(this.rankRange === index ? appState.accentColor : Color.Transparent)
          .animation({ duration: 180, curve: Curve.EaseInOut })
          .onClick(() => {
            this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseInOut }, (): void => {
              this.switchRange(index);
            });
          })
      }, (label: string, index: number) => 'range_' + index.toString() + '_' + label)
    }
    .padding(2)
    .borderRadius(13)
    .backgroundColor($r('sys.color.comp_background_tertiary'))
  }

  /** 该范围无播放时的提示（日/周/月榜在首次使用本版本时必然为空） */
  @Builder
  RankEmpty() {
    Column({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.star_trophy'))
        .fontSize(26)
        .fontColor([$r('sys.color.icon_tertiary')])
      Text(RANGE_EMPTY_HINTS[this.rankRange])
        .fontSize(12)
        .fontColor($r('sys.color.font_tertiary'))
      if (this.rankRange !== RANGE_ALL) {
        Text('日 / 周 / 月榜自本版本开始记录，可切到「总」查看累计榜单')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
          .textAlign(TextAlign.Center)
          .lineHeight(16)
        if (this.recordRows.length > 0) {
          Text('查看累计榜')
            .fontSize(12)
            .fontColor(Color.White)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(appState.accentColor)
            .margin({ top: 4 })
            .onClick(() => {
              this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseInOut }, (): void => {
                this.switchRange(RANGE_ALL);
              });
            })
        }
      }
    }
    .width('100%')
    .padding({ top: 26, bottom: 30, left: 20, right: 20 })
    .alignItems(HorizontalAlign.Center)
  }

  /** 榜单行：名次 + 封面 + 歌名/歌手 + 热度条 + 次数 */
  @Builder
  RankRow(row: TraceRow, rank: number) {
    Row({ space: 12 }) {
      Text(rank.toString())
        .fontSize(rank <= 3 ? 18 : 15)
        .fontWeight(rank <= 3 ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(rank <= 3 ? appState.accentColor : $r('sys.color.font_tertiary'))
        .width(22)
        .textAlign(TextAlign.Center)

      this.Cover(row.item.artwork, 44, 12)

      Column({ space: 5 }) {
        Row() {
          Text(row.item.title)
            .fontSize(15)
            .fontWeight(this.isCurrent(row.item) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.isCurrent(row.item) ? appState.accentColor : $r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(row.count.toString() + ' 次')
            .fontSize(11)
            .fontColor($r('sys.color.font_tertiary'))
            .margin({ left: 8 })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 5 }) {
          if (this.platformLabel(row.item.platform).length > 0) {
            Text(this.platformLabel(row.item.platform))
              .fontSize(9)
              .fontColor($r('sys.color.font_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 56 })
              .padding({ top: 2, bottom: 2, left: 4, right: 4 })
              .borderRadius(3)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
          }
          Text(row.item.artist.length > 0 ? row.item.artist : '未知歌手')
            .fontSize(11)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 热度条：相对最高播放次数的占比
        Stack({ alignContent: Alignment.Start }) {
          Column()
            .width('100%')
            .height(3)
            .borderRadius(1.5)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
          Column()
            .width(this.heatWidth(row.count))
            .height(3)
            .borderRadius(1.5)
            .backgroundColor(appState.accentColor)
            .opacity(Math.max(0.32, 1 - (rank - 1) * 0.12))
        }
        .width('100%')
        .height(3)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.playRow(row);
    })
  }

  // ==================== ④ 听歌记录 ====================

  @Builder
  RecordCard() {
    Column() {
      Row({ space: 8 }) {
        Text('听歌记录')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
        Text('时间轴')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
        Blank()
        Text(this.recordRows.length.toString() + ' 条')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 4 })

      ForEach(this.dayGroups, (group: TraceDayGroup) => {
        // 分组标题
        Row({ space: 8 }) {
          Column()
            .width(3)
            .height(11)
            .borderRadius(2)
            .backgroundColor(appState.accentColor)
          Text(group.label)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
          Text(group.rows.length.toString() + ' 首')
            .fontSize(11)
            .fontColor($r('sys.color.font_tertiary'))
          Blank()
        }
        .width('100%')
        .height(34)
        .padding({ left: 12, right: 12 })
        .alignItems(VerticalAlign.Center)

        ForEach(group.rows, (row: TraceRow, index: number) => {
          this.RecordRow(row, index === group.rows.length - 1)
        }, (row: TraceRow, index: number) => 'rec_' + group.key + '_' + row.item.platform + '_' + row.item.id +
          '_' + (this.isCurrent(row.item) ? 'cur' : ''))
      }, (group: TraceDayGroup) => group.key + '_' + group.rows.length.toString())
    }
    .width('100%')
    .padding({ bottom: 8 })
    .backgroundColor(cardBgColor())
    .borderRadius(16)
  }

  /** 记录行：时间 + 时间轴（圆点/竖线）+ 封面 + 歌名/歌手 + 次数 */
  @Builder
  RecordRow(row: TraceRow, isLast: boolean) {
    Row() {
      Text(clockOf(row.lastAt))
        .fontSize(11)
        .fontColor($r('sys.color.font_tertiary'))
        .width(40)
        .textAlign(TextAlign.End)

      // 时间轴：整行高的竖线 + 居中的圆点（跨行连续）
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(1)
          .height('100%')
          .backgroundColor($r('sys.color.comp_divider'))
          .opacity(isLast ? 0 : 1)
        Column()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.isCurrent(row.item) ? appState.accentColor : $r('sys.color.icon_tertiary'))
      }
      .width(20)
      .height('100%')

      Row({ space: 10 }) {
        this.Cover(row.item.artwork, 40, 10)
        Column({ space: 3 }) {
          Text(row.item.title)
            .fontSize(14)
            .fontColor(this.isCurrent(row.item) ? appState.accentColor : $r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 5 }) {
            if (this.platformLabel(row.item.platform).length > 0) {
              Text(this.platformLabel(row.item.platform))
                .fontSize(9)
                .fontColor($r('sys.color.font_tertiary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 56 })
                .padding({ top: 2, bottom: 2, left: 4, right: 4 })
                .borderRadius(3)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
            }
            Text(row.item.artist.length > 0 ? row.item.artist : '未知歌手')
              .fontSize(11)
              .fontColor($r('sys.color.font_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(row.count.toString() + ' 次')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .layoutWeight(1)
      .padding({ left: 6, right: 12 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(RECORD_ROW_HEIGHT)
    .padding({ left: 12 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.playRow(row);
    })
  }

  // ==================== ⑤ 空态 ====================

  @Builder
  EmptyCard() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(64)
          .height(64)
          .borderRadius(32)
          .backgroundColor(appState.accentColor)
          .opacity(0.1)
        SymbolGlyph($r('sys.symbol.waveform'))
          .fontSize(30)
          .fontColor([appState.accentColor])
      }
      .width(64)
      .height(64)

      Text('还没有留下音迹')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))

      Text('随便播放一首歌，这里就会记下你的听歌时间\n并自动生成常听榜单')
        .fontSize(12)
        .fontColor($r('sys.color.font_tertiary'))
        .textAlign(TextAlign.Center)
        .lineHeight(18)
    }
    .width('100%')
    .padding({ top: 40, bottom: 44, left: 24, right: 24 })
    .backgroundColor(cardBgColor())
    .borderRadius(16)
    .alignItems(HorizontalAlign.Center)
  }

  // ==================== 公共小件 ====================

  /** 封面（无封面回落音符占位） */
  @Builder
  Cover(artwork: string, size: number, radius: number) {
    if (artwork.length > 0) {
      Image(ArtworkCache.resolve(artwork))
        .width(size)
        .height(size)
        .borderRadius(radius)
        .objectFit(ImageFit.Cover)
        .alt($r('app.media.altImage'))
        .draggable(false)
    } else {
      Column() {
        SymbolGlyph($r('sys.symbol.music'))
          .fontSize(size / 2)
          .fontColor([$r('sys.color.icon_secondary')])
      }
      .width(size)
      .height(size)
      .borderRadius(radius)
      .backgroundColor($r('sys.color.comp_background_tertiary'))
      .justifyContent(FlexAlign.Center)
    }
  }
}

/** 列表统一样式：与首页/我的歌单一致的滚动避让与内边距 */
@Extend(List)
function ListStyle() {
  .width('100%')
  .height('100%')
  .scrollBar(BarState.Off)
  .edgeEffect(EdgeEffect.Spring)
  .contentStartOffset(appState.topRect + 76)
  // 上下两排时底栏更高，末尾内容需多留滚动空间
  .contentEndOffset(appState.bottomRect + (IsApiVersion_24() && appState.hdsBarLayoutMode === 1 ? 130 : 60))
  .padding({ left: 16, right: 16 })
}
