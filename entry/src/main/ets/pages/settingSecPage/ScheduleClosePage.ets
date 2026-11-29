import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../../view/CommonNav';
import { appState, cardBgColor } from '../../entryability/AppState';
import { BarScrollHelper, IsApiVersion_24 } from '../../utils/BarScrollHelper';
import { ScheduleClose } from '../../utils/ScheduleClose';
import { showUiToast } from '../../utils/UiUtils';

/** 两位补零 */
function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 目标时间 → 「今天 / 明天 / 09月12日 23:30」 */
function targetLabel(target: Date): string {
  const now = new Date();
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const day = new Date(target.getFullYear(), target.getMonth(), target.getDate()).getTime();
  const clock = pad2(target.getHours()) + ':' + pad2(target.getMinutes());
  if (day === today) {
    return '今天 ' + clock;
  }
  if (day === today + 86400000) {
    return '明天 ' + clock;
  }
  return pad2(target.getMonth() + 1) + '月' + pad2(target.getDate()) + '日 ' + clock;
}

/**
 * 定时关闭设置页
 * 由用户自己选择关闭的日期与时间（日期选择器 + 时间选择器），
 * 应用只负责倒计时，到点由 ScheduleClose 退出播放并彻底关闭应用。
 */
@ComponentV2
export struct ScheduleClosePage {
  scroller: Scroller = new Scroller();
  /** 剩余时间文案（未开启为空串） */
  @Local remainText: string = '';
  @Local active: boolean = false;
  /** 是否展开日期时间选择器 */
  @Local picking: boolean = false;
  /** 已选日期（只取年月日） */
  @Local pickDate: Date = new Date();
  /** 已选时间（只取时分） */
  @Local pickTime: Date = new Date();
  /** 选择器可选起点：今天零点 */
  private rangeStart: Date = new Date();
  /** 选择器可选终点：30 天后 */
  private rangeEnd: Date = new Date();
  /** 剩余时间刷新定时器 */
  private tickId: number = -1;

  aboutToAppear(): void {
    const now = new Date();
    this.rangeStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    this.rangeEnd = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 30);
    this.resetPickerToDefault();
    this.refreshRemain();
    this.tickId = setInterval((): void => {
      this.refreshRemain();
    }, 1000);
  }

  aboutToDisappear(): void {
    if (this.tickId >= 0) {
      clearInterval(this.tickId);
      this.tickId = -1;
    }
  }

  /** 默认选择时间：已开启时取当前截止时间，否则取「30 分钟后」（向上取整到 5 分钟） */
  private resetPickerToDefault(): void {
    const deadline = ScheduleClose.getDeadline();
    if (deadline !== null && deadline > Date.now()) {
      const d = new Date(deadline);
      this.pickDate = new Date(d.getFullYear(), d.getMonth(), d.getDate());
      this.pickTime = new Date(1970, 0, 1, d.getHours(), d.getMinutes());
      return;
    }
    const base = new Date(Date.now() + 30 * 60 * 1000);
    base.setMinutes(Math.ceil(base.getMinutes() / 5) * 5, 0, 0);
    this.pickDate = new Date(base.getFullYear(), base.getMonth(), base.getDate());
    this.pickTime = new Date(1970, 0, 1, base.getHours(), base.getMinutes());
  }

  /** 把选择器当前值拼成完整目标时间 */
  private targetTime(): Date {
    return new Date(this.pickDate.getFullYear(), this.pickDate.getMonth(), this.pickDate.getDate(),
      this.pickTime.getHours(), this.pickTime.getMinutes(), 0, 0);
  }

  private refreshRemain(): void {
    const deadline = ScheduleClose.getDeadline();
    if (deadline !== null && deadline > Date.now()) {
      this.active = true;
      this.remainText = ScheduleClosePage.formatRemain(deadline - Date.now());
      return;
    }
    this.active = false;
    this.remainText = '';
  }

  private static formatRemain(ms: number): string {
    const total = Math.max(0, Math.floor(ms / 1000));
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    return (h > 0 ? h.toString() + ':' : '') + pad2(m) + ':' + pad2(s);
  }

  /** 开始计时：写入截止时间戳，到点由 ScheduleClose 退出应用 */
  private startCounting(): void {
    const target = this.targetTime();
    if (target.getTime() <= Date.now() + 5000) {
      showUiToast(this.getUIContext(), '请选择晚于当前的时间');
      return;
    }
    ScheduleClose.setCloseAfterPlayEnd(false);
    ScheduleClose.setScheduleClose(target.getTime());
    this.picking = false;
    this.refreshRemain();
    showUiToast(this.getUIContext(), targetLabel(target) + ' 关闭应用');
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('定时关闭'),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 12 }) {
          // 当前状态卡
          ListItem() {
            Column({ space: 6 }) {
              Row({ space: 8 }) {
                Text(this.active ? '定时关闭已开启' : '定时关闭未开启')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                if (this.active) {
                  Text('取消')
                    .fontSize(13)
                    .fontColor(appState.accentColor)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(12)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onClick((): void => {
                      ScheduleClose.cancel();
                      this.refreshRemain();
                      showUiToast(this.getUIContext(), '已取消定时关闭');
                    })
                }
              }
              .width('100%')

              Text(this.active ? this.remainText : '选择时间后，到点自动退出播放并关闭应用')
                .fontSize(this.active ? 26 : 12)
                .fontWeight(this.active ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.active ? appState.accentColor : $r('sys.color.font_tertiary'))
                .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }.ListItemStyle()

          // 关闭时间条目（点击展开日期 + 时间选择器）
          ListItem() {
            Column() {
              Row({ space: 12 }) {
                Text('关闭时间')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Text(targetLabel(this.targetTime()))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                SymbolGlyph(this.picking ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                  .fontSize(14)
                  .fontColor([$r('sys.color.icon_tertiary')])
              }
              .width('100%')
              .height(52)
              .onClick((): void => {
                this.picking = !this.picking;
              })

              if (this.picking) {
                Divider()
                  .DividerStyle()

                // 日期选择
                DatePicker({
                  start: this.rangeStart,
                  end: this.rangeEnd,
                  selected: this.pickDate
                })
                  .width('100%')
                  .onDateChange((value: Date) => {
                    this.pickDate = value;
                  })

                // 时间选择（24 小时制）
                TimePicker({
                  selected: this.pickTime
                })
                  .useMilitaryTime(true)
                  .width('100%')
                  .onChange((value: TimePickerResult) => {
                    this.pickTime = new Date(1970, 0, 1, value.hour, value.minute);
                  })
                  .margin({ top: 4 })

                Button('开始计时')
                  .width('100%')
                  .height(44)
                  .fontSize(15)
                  .fontColor(Color.White)
                  .backgroundColor(appState.accentColor)
                  .margin({ top: 8, bottom: 4 })
                  .onClick((): void => {
                    this.startCounting();
                  })
              }
            }
            .width('100%')
          }.ListItemStyle()

          // 说明
          ListItem() {
            Text('计时以系统时间为准，应用被彻底关闭后计时随之失效；到点会先停止播放再退出应用')
              .fontSize(12)
              .fontColor($r('sys.color.font_tertiary'))
              .width('100%')
              .padding({ left: 4, right: 4 })
          }
        }
        .ListStyle()
        .onScrollFrameBegin((offset: number) => {
          BarScrollHelper.notifyScrollDelta(this.getUIContext(), offset)
          return { offsetRemain: offset }
        })
      }
    }
  }
}

@Extend(ListItem)
function ListItemStyle() {
  .width('100%')
  .borderRadius(16)
  .padding(12)
  .backgroundColor(cardBgColor())
}

@Extend(Divider)
function DividerStyle() {
  .color($r('sys.color.comp_divider'))
  .margin({ left: 4, right: 4 })
}

@Extend(List)
function ListStyle() {
  .width('100%')
  .height('100%')
  .scrollBar(BarState.Off)
  .edgeEffect(EdgeEffect.Spring)
  .contentStartOffset(appState.topRect + 66)
  .contentEndOffset(appState.bottomRect + (IsApiVersion_24() && appState.hdsBarLayoutMode === 1 ? 130 : 60))
  .padding({ left: 16, right: 16 })
}
