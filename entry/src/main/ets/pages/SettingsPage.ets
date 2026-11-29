import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../view/CommonNav';
import { appState, cardBgColor } from '../entryability/AppState';
import { BarScrollHelper, IsApiVersion_24 } from '../utils/BarScrollHelper';
import { NavPathUtils } from '../utils/NavPathUtils';
import { ROUTE_ABOUT, ROUTE_CACHE, ROUTE_PLAY_SETTING, ROUTE_PLUGIN_SETTING, ROUTE_APPEARANCE_SETTING } from '../common/model/NavModels';
import { UpdateChecker } from '../utils/UpdateChecker';

/** 设置条目：提供 imageIcon 时用自定义图片图标渲染，否则用符号图标 */
interface SettingRow {
  icon: Resource;
  imageIcon?: Resource;
  title: string;
  route: string;
}

const SETTING_ROWS: Array<SettingRow> = [
  { icon: $r('sys.symbol.paintpalette'), imageIcon: $r('app.media.theme'), title: '个性化', route: ROUTE_APPEARANCE_SETTING },
  { icon: $r('sys.symbol.play_fill'), imageIcon: $r('app.media.music'), title: '播放设置', route: ROUTE_PLAY_SETTING },
  { icon: $r('sys.symbol.AI_panels'), imageIcon: $r('app.media.cj'), title: '插件设置', route: ROUTE_PLUGIN_SETTING },
  { icon: $r('sys.symbol.archivebox'), imageIcon: $r('app.media.hc'), title: '缓存与数据', route: ROUTE_CACHE },
  { icon: $r('sys.symbol.info_circle'), imageIcon: $r('app.media.set'), title: '软件信息', route: ROUTE_ABOUT }
];

/**
 * 设置页面：个性化 / 播放设置 / 插件设置 / 缓存与数据 / 软件信息
 * 单卡片紧凑条目（矮行 + 小间距），点击进入对应二级页面
 * 注：定时关闭入口已移到「我的」页标题栏，本页不再列出（页面本身保留）
 */
@ComponentV2
export struct SettingsPage {
  scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    // 进入设置页静默检查更新（会话内节流，与软件信息页共用）：
    // 发现新版本时「软件信息」条目显示红点，无新版本时清空红点
    UpdateChecker.checkLatestSilently();
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf($r('app.string.tab_settings')),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 8 }) {
          ForEach(SETTING_ROWS, (row: SettingRow) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  if (row.imageIcon !== undefined) {
                    Image(row.imageIcon)
                      .width(22)
                      .height(22)
                      .fillColor($r('sys.color.icon_secondary'))
                  } else {
                    SymbolGlyph(row.icon)
                      .fontSize(22)
                      .fontColor([$r('sys.color.icon_secondary')])
                  }
                }
                .width(36)
                .height(36)
                .borderRadius(10)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .justifyContent(FlexAlign.Center)

                Text(row.title)
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                // 「软件信息」条目红点：静默检查发现新版本时展示（颜色同订阅「有更新」标记）
                if (row.route === ROUTE_ABOUT && appState.latestVersion.length > 0) {
                  Row()
                    .width(8)
                    .height(8)
                    .borderRadius(4)
                    .backgroundColor('#e5484d')
                    .transition(TransitionEffect.OPACITY)
                }

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(14)
                  .fontColor([$r('sys.color.icon_tertiary')])
              }
              .width('100%')
              .height(52)
            }.ListItemStyle()
            .onClick(() => {
              NavPathUtils.push(row.route);
            })
          }, (row: SettingRow) => row.title)

          ListItem() {
            Column().height(IsApiVersion_24() && appState.hdsBarLayoutMode === 1 ? 120 : 40)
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
  .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  .backgroundColor(cardBgColor())
}

@Extend(List)
function ListStyle() {
  .width('100%')
  .height('100%')
  .scrollBar(BarState.Off)
  .edgeEffect(EdgeEffect.Spring)
  .contentStartOffset(appState.topRect + 66)
  .contentEndOffset(appState.bottomRect + 40)
  .padding({ left: 16, right: 16 })
}
