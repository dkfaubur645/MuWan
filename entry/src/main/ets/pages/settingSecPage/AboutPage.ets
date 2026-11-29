import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../../view/CommonNav';
import { promptAction } from '@kit.ArkUI';
import { appState, cardBgColor } from '../../entryability/AppState';
import { AppMeta } from '../../core/AppMeta';
import { BarScrollHelper, IsApiVersion_24 } from '../../utils/BarScrollHelper';
import { WebUtils } from '../../utils/WebUtils';
import { ChangelogSheet } from '../../view/ChangelogSheet';
import { showUiToast } from '../../utils/UiUtils';

/** 项目地址常量（PRIVACY_URL 暂沿用深圳开发者主体的应用市场协议链接，待 MuWan 自有协议页申请后替换） */
const REPO_URL: string = 'https://github.com/qitinyu/MuWan/';
const RELEASE_URL: string = REPO_URL + 'releases/';
const ISSUE_URL: string = REPO_URL + 'issues';
const PRIVACY_URL: string =
  'https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2008081676026026304';

/** 外链选项 */
interface LinkOption {
  label: string;
  url: string;
}

/** 软件信息条目：卡片点击行为类型 */
interface AboutItem {
  label: string;
  type: 'text' | 'link' | 'feedback' | 'links' | 'changelog';
  content?: string;
  url?: string;
  urls?: Array<LinkOption>;
}

/** 软件信息条目数据（前 4 项为 2×2 方形卡片，其余为纵向列表） */
const ABOUT_ITEMS: Array<AboutItem> = [
  {
    label: '软件说明',
    type: 'text',
    content: '1. MuWan 是一款简洁优雅的音乐播放器应用\n\n' +
      '2. 本应用支持本地音乐播放/在线音乐搜索/WebDAV网盘曲库播放 \n\n' +
      '3. 无广告/无弹窗/无会员 \n\n' +
      '4. 致力于为用户带来纯粹的音乐体验',
  },
  {
    label: '隐私政策',
    type: 'link',
    url: 'https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2063160403990469312',
  },
  {
    label: '软件协议',
    type: 'text',
    content: '本软件参考，采用 MIT 开源协议：\n\n' +
      '1. GNU Affero General Public MIT\n' +
      '2. Copyright (c) 2026 MuWan\n' +
      '3. 源码地址：https://github.com/qitinyu/MuYan' + REPO_URL,
  },
  {
    label: '版本日志',
    type: 'changelog',
  },
  {
    label: '用户反馈',
    type: 'feedback',
  },
  {
    label: '开源链接',
    type: 'link',
    url: REPO_URL,
  },
  {
    label: '软件更新',
    type: 'links',
    urls: [
      { label: 'GitHub Release', url: RELEASE_URL },
    ],
  },
  {
    label: '帮助鸣谢',
    type: 'link',
    url: REPO_URL,
  },
];

/**
 * 软件信息页面（原「关于」）：应用图标 / 名称 / 版本 + 软件说明 / 隐私政策 / 软件协议 / 版本日志 /
 * 用户反馈 / 开源链接 / 软件更新 / 帮助鸣谢
 * 从设置页「软件信息」条目进入
 */
@ComponentV2
export struct AboutPage {
  scroller: Scroller = new Scroller();
  /** 条目文本详情弹窗 */
  @Local showItemDialog: boolean = false;
  @Local itemDialogTitle: string = '';
  @Local itemDialogContent: string = '';
  /** 版本日志半模态 */
  @Local showChangelog: boolean = false;

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  /** 拉起系统浏览器打开网址 */
  private openWeb(url: string): void {
    if (url.length === 0) {
      return;
    }
    WebUtils.open(url, (message: string): void => {
      this.showToast(message);
    });
  }

  /** 用户反馈：底部弹菜单选择反馈渠道 */
  private showFeedback(): void {
    this.getUIContext().getPromptAction().showActionMenu({
      title: '选择反馈方式',
      buttons: [
        { text: 'GitHub Issues', color: $r('sys.color.brand') }
      ],
    }).then((res: promptAction.ActionMenuSuccessResponse): void => {
      if (res.index === 0) {
        this.openWeb(ISSUE_URL);
      }
    });
  }

  /** 软件更新：单渠道直接打开；多渠道底部弹菜单选择 */
  private showLinks(links: Array<LinkOption>): void {
    if (links.length === 0) {
      return;
    }
    if (links.length === 1) {
      this.openWeb(links[0].url);
      return;
    }
    this.getUIContext().getPromptAction().showActionMenu({
      title: '选择下载渠道',
      buttons: [
        { text: links[0].label, color: $r('sys.color.brand') },
        { text: links[1].label, color: $r('sys.color.brand') }
      ]
    }).then((res: promptAction.ActionMenuSuccessResponse): void => {
      if (res.index !== undefined && res.index < links.length) {
        this.openWeb(links[res.index].url);
      }
    });
  }

  /** 条目点击分发 */
  private onItemClick(item: AboutItem): void {
    if (item.type === 'text') {
      this.itemDialogTitle = item.label;
      this.itemDialogContent = item.content ?? '';
      this.showItemDialog = true;
    } else if (item.type === 'changelog') {
      this.showChangelog = true;
    } else if (item.type === 'link') {
      this.openWeb(item.url ?? '');
    } else if (item.type === 'links') {
      this.showLinks(item.urls ?? []);
    } else if (item.type === 'feedback') {
      this.showFeedback();
    }
  }

  /** 2×2 方形卡片（软件说明/隐私政策/软件协议/版本日志） */
  @Builder
  private SquareCard(item: AboutItem) {
    Row() {
      Text(item.label)
        .fontSize(16)
        .fontColor($r('sys.color.font_primary'))
        .fontWeight(FontWeight.Medium)
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([$r('sys.color.icon_tertiary')])
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .borderRadius(12)
    .backgroundColor(cardBgColor())
    .onClick(() => {
      this.onItemClick(item);
    })
  }

  /** 纵向列表条目（用户反馈/开源链接/软件更新/帮助鸣谢） */
  @Builder
  private ListCard(item: AboutItem) {
    Row() {
      Text(item.label)
        .fontSize(16)
        .fontColor($r('sys.color.font_primary'))
        .flexShrink(0)
      Blank()
      Text('请注意：此为外链打开')
        .fontSize(11)
        .fontColor($r('sys.color.font_tertiary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Blank()
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('sys.color.icon_tertiary')])
        .flexShrink(0)
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .borderRadius(12)
    .backgroundColor(cardBgColor())
    .onClick(() => {
      this.onItemClick(item);
    })
  }

  /** 条目文本详情弹窗 */
  @Builder
  private ItemDialog() {
    Column() {
      Column() {
        Text(this.itemDialogTitle)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .margin({ bottom: 16 })

        Scroll() {
          Text(this.itemDialogContent)
            .fontSize(14)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')
        }
        .constraintSize({ maxHeight: 360 })
        .align(Alignment.Top)

        Button('关闭')
          .width('100%')
          .margin({ top: 16 })
          .backgroundColor(appState.accentColor)
          .fontColor(Color.White)
          .onClick(() => {
            this.showItemDialog = false;
          })
      }
      .width('80%')
      .padding(24)
      .borderRadius(16)
      .backgroundColor(cardBgColor())
    }
    .width('100%')
    .height('100%')
    .backgroundColor('rgba(0,0,0,0.4)')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.showItemDialog = false;
    })
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('软件信息'),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 8 }) {
          // Logo + 名称 + 版本
          ListItem() {
            Column({ space: 8 }) {
              Stack() {
                Image($r('app.media.background'))
                  .width(76)
                  .height(76)
                  .draggable(false)
                Image($r('app.media.foreground'))
                  .width(76)
                  .height(76)
                  .draggable(false)
              }
              .width(76)
              .height(76)
              .borderRadius(18)
              .clip(true)

              Text('MuWan')
                .fontSize(22)
                .fontColor($r('sys.color.font_primary'))
                .fontWeight(FontWeight.Bold)
              Text('当前版本 ' + AppMeta.appVersion)
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
            }
            .width('100%')
            .padding({ top: 36, bottom: 16 })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }

          // 2×2 方形卡片（前 4 项）
          ListItem() {
            GridRow({ columns: 2, gutter: { x: 8, y: 8 } }) {
              ForEach(ABOUT_ITEMS.slice(0, 4), (item: AboutItem) => {
                GridCol() {
                  this.SquareCard(item)
                }
              }, (item: AboutItem) => item.label)
            }
            .width('100%')
          }

          // 纵向列表（其余项）
          ForEach(ABOUT_ITEMS.slice(4), (item: AboutItem) => {
            ListItem() {
              this.ListCard(item)
            }
          }, (item: AboutItem) => item.label)

          ListItem() {
            Column().height(140)
          }
        }
        .ListStyle()
        .onScrollFrameBegin((offset: number) => {
          BarScrollHelper.notifyScrollDelta(this.getUIContext(), offset)
          return { offsetRemain: offset }
        })

        if (this.showItemDialog) {
          this.ItemDialog()
        }

        // 版本日志：页内自绘覆盖层
        // （此前用 bindSheet 挂在本页组件上，在 NavDestination 内不会真正弹出，改为覆盖层）
        if (this.showChangelog) {
          Column() {
            Stack({ alignContent: Alignment.TopEnd }) {
              Column() {
                ChangelogSheet({ focusVersion: '' })
              }
              .width('100%')
              .height('100%')
              .borderRadius(24)
              .clip(true)
              .onClick(() => {
              })

              Row() {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_primary')])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .justifyContent(FlexAlign.Center)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .margin({ top: 10, right: 12 })
              .onClick(() => {
                this.showChangelog = false;
              })
            }
            .width('92%')
            .height('100%')
            .shadow({ radius: 30, color: '#33000000', offsetY: 10 })
          }
          .width('100%')
          .height('100%')
          .padding({ top: appState.topRect + 60, bottom: 28 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor('#66000000')
          .onClick(() => {
            this.showChangelog = false;
          })
        }
      }
    }
  }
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
