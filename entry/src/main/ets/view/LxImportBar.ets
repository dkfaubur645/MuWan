import { LxmcImport, lxImportState } from '../core/LxmcImport';
import { appState } from '../entryability/AppState';

/**
 * 洛雪歌单导入 / 音源匹配的悬浮进度条
 *
 * 设计要点：
 * 1. **不挡操作**：只占底部一张小卡片，外层容器 `HitTestMode.Transparent`，
 *    空白区域的点击 / 滑动直接穿透到下面的歌单列表，用户可以一边匹配一边正常使用；
 * 2. **不拖累页面**：进度全部读 lxImportState（@ObservedV2），只有这个组件自己重绘，
 *    宿主页面不会因为进度变化而整体重建；
 * 3. 可「收起」（本次导入不再显示，匹配继续在后台跑）或「停止」（结束匹配，已导入歌单保留）。
 */
@ComponentV2
export struct LxImportBar {
  build() {
    if (lxImportState.visible && !lxImportState.minimized) {
      Column() {
        Column({ space: 9 }) {
          Row({ space: 8 }) {
            Text(lxImportState.title)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (lxImportState.total > 0) {
              Text(lxImportState.done.toString() + '/' + lxImportState.total.toString())
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
            }
          }
          .width('100%')

          Progress({
            value: lxImportState.done,
            total: lxImportState.total > 0 ? lxImportState.total : 1,
            type: ProgressType.Linear
          })
            .width('100%')
            .height(5)
            .color(appState.accentColor)
            .backgroundColor($r('sys.color.comp_background_tertiary'))

          Row({ space: 10 }) {
            Text(lxImportState.text)
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (lxImportState.running) {
              Text('收起')
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(12)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .onClick(() => {
                  lxImportState.minimized = true;
                })
              Text('停止')
                .fontSize(12)
                .fontColor($r('sys.color.font_emphasize'))
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(12)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .onClick(() => {
                  LxmcImport.cancel();
                })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding({ top: 13, bottom: 13, left: 15, right: 15 })
        .borderRadius(18)
        .backgroundColor($r('sys.color.comp_background_primary'))
        .shadow({ radius: 18, color: '#26000000', offsetX: 0, offsetY: 4 })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 14, right: 14, bottom: appState.bottomRect + 84 })
      // 空白区域不拦截事件：用户可以继续点列表、滑动页面
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
