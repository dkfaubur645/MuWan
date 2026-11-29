import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../../view/CommonNav';
import { appState, cardBgColor } from '../../entryability/AppState';
import { appConfig, ConfigKeys } from '../../core/AppConfig';
import { BarScrollHelper, IsApiVersion_24 } from '../../utils/BarScrollHelper';
import { SmartReach } from '../../utils/SmartReach';
import { ContextHolder } from '../../common/ContextHolder';
import { bundleManager, ConfigurationConstant } from '@kit.AbilityKit';
import { hdsMaterial } from '@kit.UIDesignKit';
import { showUiToast } from '../../utils/UiUtils';

/**
 * 个性化设置页面
 * 深色模式 / 沉浸光感材质（点击条目就地展开选项，箭头随展开态翻转）/ 适人握持 / APP 图标
 * 所有条目不加前置图标；适人握持左手时文本右对齐
 */
@ComponentV2
export struct AppearanceSettingPage {
  scroller: Scroller = new Scroller();
  @Local smartReachEnabled: boolean = false;
  @Local colorModeText: string = '';
  @Local materialText: string = '';
  /** 选项就地展开态（点击条目切换，箭头随态翻转） */
  @Local colorModeExpanded: boolean = false;
  @Local materialExpanded: boolean = false;
  /** APP 图标：default 默认 / alternative 备选 */
  @Local appIcon: string = 'default';
  /** 主题色（渐变主题）开关 */
  @Local gradientOn: boolean = true;
  /** 渐变主题预设下标：0 经典 / 1 晨曦 / 2 静海 */
  @Local gradientIndex: number = 0;
  /** 全局卡片透明（关闭时卡片为系统列表卡底色） */
  @Local cardTransparent: boolean = false;

  aboutToAppear(): void {
    this.smartReachEnabled = appConfig.getSmartReachEnabled();
    this.refreshColorModeText();
    this.refreshMaterialText();
    this.appIcon = appConfig.getAppearanceAppIcon();
    this.gradientOn = appConfig.getGradientThemeEnabled();
    this.gradientIndex = appConfig.getGradientThemeIndex();
    this.cardTransparent = appConfig.getCardTransparent();
  }

  /** 渐变主题开关：持久化并即时刷新全局背景 */
  private applyGradientOn(on: boolean): void {
    this.gradientOn = on;
    appConfig.setConfig(ConfigKeys.APPEARANCE_GRADIENT_ENABLED, on);
    appState.gradientThemeEnabled = on;
  }

  /** 选择渐变主题预设 */
  private applyGradientIndex(index: number): void {
    if (this.gradientIndex === index) {
      return;
    }
    this.gradientIndex = index;
    appConfig.setConfig(ConfigKeys.APPEARANCE_GRADIENT_INDEX, index);
    appState.gradientThemeIndex = index;
  }

  /** 全局卡片透明开关：持久化并即时刷新所有卡片底色 */
  private applyCardTransparent(on: boolean): void {
    this.cardTransparent = on;
    appConfig.setConfig(ConfigKeys.APPEARANCE_CARD_TRANSPARENT, on);
    appState.cardTransparent = on;
  }

  /** 选择 APP 图标：持久化后热切换桌面图标 */
  private applyAppIcon(value: string): void {
    if (this.appIcon === value) {
      return;
    }
    this.appIcon = value;
    appConfig.setConfig(ConfigKeys.APPEARANCE_APP_ICON, value);
    this.switchAppIcon(value);
  }

  /** 传空字符串取消备选图标恢复默认；备选项 name 须与 app.json5 alternateIcons.name 一致 */
  private async switchAppIcon(value: string): Promise<void> {
    if (typeof bundleManager.setAlternateIcon !== 'function') {
      showUiToast(this.getUIContext(), '当前系统版本过低，不支持切换应用图标');
      return;
    }
    try {
      await bundleManager.setAlternateIcon(value === 'alternative' ? 'alternative' : '');
      showUiToast(this.getUIContext(), value === 'alternative' ? '应用图标已切换' : '已恢复默认图标');
    } catch (e) {
      showUiToast(this.getUIContext(), '切换应用图标失败');
    }
  }

  private static colorModeLabel(mode: string): string {
    if (mode === 'light') {
      return '浅色';
    }
    if (mode === 'dark') {
      return '深色';
    }
    return '跟随系统';
  }

  private static materialLabel(type: string, level: string): string {
    if (type === 'adaptive') {
      return '跟随系统';
    }
    if (type === 'none') {
      return '关闭';
    }
    if (level === 'exquisite') {
      return '沉浸光感·精致';
    }
    if (level === 'gentle') {
      return '沉浸光感·轻柔';
    }
    if (level === 'smooth') {
      return '沉浸光感·顺滑';
    }
    return '沉浸光感';
  }

  private refreshColorModeText(): void {
    this.colorModeText = AppearanceSettingPage.colorModeLabel(appConfig.getAppearanceColorMode());
  }

  private refreshMaterialText(): void {
    this.materialText = AppearanceSettingPage.materialLabel(
      appConfig.getAppearanceMaterialType(), appConfig.getAppearanceMaterialLevel());
  }

  private applyColorMode(value: string): void {
    appConfig.setConfig(ConfigKeys.APPEARANCE_COLOR_MODE, value);
    try {
      let colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      if (value === 'light') {
        colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      } else if (value === 'dark') {
        colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      }
      ContextHolder.get().getApplicationContext().setColorMode(colorMode);
    } catch (e) {
      // 静默失败
    }
    this.refreshColorModeText();
  }

  private applyMaterial(value: string): void {
    if (value === 'adaptive') {
      appConfig.setConfig(ConfigKeys.APPEARANCE_MATERIAL_TYPE, 'adaptive');
      appState.materialType = hdsMaterial.MaterialType.ADAPTIVE;
    } else {
      // 沉浸光感材质等级：exquisite 精致 / gentle 轻柔 / smooth 顺滑
      appConfig.setConfig(ConfigKeys.APPEARANCE_MATERIAL_TYPE, 'immersive');
      appConfig.setConfig(ConfigKeys.APPEARANCE_MATERIAL_LEVEL, value);
      appState.materialType = hdsMaterial.MaterialType.IMMERSIVE;
      if (value === 'exquisite') {
        appState.materialLevel = hdsMaterial.MaterialLevel.EXQUISITE;
      } else if (value === 'gentle') {
        appState.materialLevel = hdsMaterial.MaterialLevel.GENTLE;
      } else {
        appState.materialLevel = hdsMaterial.MaterialLevel.SMOOTH;
      }
    }
    this.refreshMaterialText();
  }

  /** 展开区内的单个选项行（选中项左侧高亮 + 勾选符号） */
  @Builder
  private OptionRow(label: string, selected: boolean, onPick: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph($r('sys.symbol.checkmark'))
        .fontSize(16)
        .fontColor([appState.accentColor])
        .opacity(selected ? 1 : 0)
      Text(label)
        .fontSize(14)
        .fontColor(selected ? appState.accentColor : $r('sys.color.font_secondary'))
        .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
        .layoutWeight(1)
        .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
    }
    .width('100%')
    .height(44)
    .padding({ left: appState.holdingHand === 'left' ? 4 : 0, right: appState.holdingHand === 'left' ? 0 : 4 })
    .onClick(onPick)
  }

  /** APP 图标选项卡（2×1 横排，选中即热切换） */
  @Builder
  AppIconOption(value: string, label: string, iconRes: Resource): void {
    Column({ space: 8 }) {
      Image(iconRes)
        .width(56)
        .height(56)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
      Text(label)
        .fontSize(12)
        .fontColor(this.appIcon === value ? appState.accentColor : $r('sys.color.font_tertiary'))
        .fontWeight(this.appIcon === value ? FontWeight.Medium : FontWeight.Normal)
    }
    .layoutWeight(1)
    .padding({ top: 12, bottom: 12 })
    .borderRadius(10)
    .backgroundColor($r('sys.color.comp_background_tertiary'))
    .border({ width: this.appIcon === value ? 2 : 0, color: appState.accentColor })
    .onClick((): void => {
      this.applyAppIcon(value);
    })
  }

  /** 渐变主题预设卡（渐变条 + 名称，选中加描边） */
  @Builder
  GradientThemeTile(index: number, label: string): void {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopStart }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('sys.color.comp_background_secondary'))
        if (index === 1) {
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({ angle: 180, colors: [['#FFB07A', 0], ['#FF8FA8', 1]] })
        } else if (index === 2) {
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({ angle: 180, colors: [['#6FD8C8', 0], ['#7BA6FF', 1]] })
        } else {
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({ angle: 180, colors: [[appState.accentColor, 0], ['#00000000', 1]] })
        }
      }
      .width('100%')
      .height(44)
      .borderRadius(10)
      .clip(true)

      Text(label)
        .fontSize(12)
        .fontColor(this.gradientIndex === index ? appState.accentColor : $r('sys.color.font_tertiary'))
        .fontWeight(this.gradientIndex === index ? FontWeight.Medium : FontWeight.Normal)
    }
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6, left: 6, right: 6 })
    .borderRadius(12)
    .border({ width: this.gradientIndex === index ? 2 : 0, color: appState.accentColor })
    .onClick((): void => {
      this.applyGradientIndex(index);
    })
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('个性化'),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 12 }) {
          // 卡片零：主题色（渐变主题总开关 + 子选项：主题色预设 / 全局卡片透明）
          ListItem() {
            Column() {
              Row({ space: 12 }) {
                Text('主题色')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.gradientOn })
                  .selectedColor(appState.accentColor)
                  .onChange((isOn: boolean) => {
                    this.applyGradientOn(isOn);
                  })
              }
              .width('100%')
              .height(52)

              if (this.gradientOn) {
                Divider()
                  .DividerStyle()

                // 子选项 1：主题色（三套预制渐变）
                Column({ space: 8 }) {
                  Text('主题色')
                    .fontSize(13)
                    .fontColor($r('sys.color.font_secondary'))
                    .width('100%')
                    .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                  Row({ space: 10 }) {
                    this.GradientThemeTile(0, '经典')
                    this.GradientThemeTile(1, '晨曦')
                    this.GradientThemeTile(2, '静海')
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({ top: 4, bottom: 8 })

                Divider()
                  .DividerStyle()

                // 子选项 2：全局卡片透明（默认关闭）
                Row({ space: 12 }) {
                  if (appState.holdingHand === 'left') {
                    Toggle({ type: ToggleType.Switch, isOn: this.cardTransparent })
                      .selectedColor(appState.accentColor)
                      .onChange((isOn: boolean) => {
                        this.applyCardTransparent(isOn);
                      })
                  }
                  Column({ space: 2 }) {
                    Text('全局卡片透明')
                      .fontSize(15)
                      .fontColor($r('sys.color.font_primary'))
                      .width('100%')
                      .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                    Text('所有卡片底色透明，直接透出背景渐变')
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                      .width('100%')
                      .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                  }
                  .layoutWeight(1)
                  .alignItems(appState.holdingHand === 'left' ? HorizontalAlign.End : HorizontalAlign.Start)
                  if (appState.holdingHand !== 'left') {
                    Toggle({ type: ToggleType.Switch, isOn: this.cardTransparent })
                      .selectedColor(appState.accentColor)
                      .onChange((isOn: boolean) => {
                        this.applyCardTransparent(isOn);
                      })
                  }
                }
                .width('100%')
                .padding({ top: 12, bottom: 4 })
              }
            }
            .width('100%')
          }.ListItemStyle()

          // 卡片一：深色模式 / 沉浸光感材质（点击条目就地展开选项）
          ListItem() {
            Column() {
              // 深色模式
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  Text(this.colorModeText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph(this.colorModeExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
                Text('深色模式')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  Text(this.colorModeText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph(this.colorModeExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
              }
              .width('100%')
              .height(52)
              .onClick((): void => {
                this.colorModeExpanded = !this.colorModeExpanded;
              })

              if (this.colorModeExpanded) {
                Column() {
                  this.OptionRow('跟随系统', appConfig.getAppearanceColorMode() === 'system', (): void => {
                    this.applyColorMode('system');
                  })
                  this.OptionRow('浅色', appConfig.getAppearanceColorMode() === 'light', (): void => {
                    this.applyColorMode('light');
                  })
                  this.OptionRow('深色', appConfig.getAppearanceColorMode() === 'dark', (): void => {
                    this.applyColorMode('dark');
                  })
                }
                .width('100%')
                .padding({ bottom: 8 })
                .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
              }

              Divider()
                .DividerStyle()

              // 沉浸光感材质
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  Text(this.materialText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph(this.materialExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
                Text('沉浸光感材质')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  Text(this.materialText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph(this.materialExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
              }
              .width('100%')
              .height(52)
              .onClick((): void => {
                this.materialExpanded = !this.materialExpanded;
              })

              if (this.materialExpanded) {
                Column() {
                  this.OptionRow('跟随系统', appConfig.getAppearanceMaterialType() === 'adaptive', (): void => {
                    this.applyMaterial('adaptive');
                  })
                  this.OptionRow('精致', appConfig.getAppearanceMaterialType() === 'immersive' &&
                    appConfig.getAppearanceMaterialLevel() === 'exquisite', (): void => {
                    this.applyMaterial('exquisite');
                  })
                  this.OptionRow('轻柔', appConfig.getAppearanceMaterialType() === 'immersive' &&
                    appConfig.getAppearanceMaterialLevel() === 'gentle', (): void => {
                    this.applyMaterial('gentle');
                  })
                  this.OptionRow('顺滑', appConfig.getAppearanceMaterialType() === 'immersive' &&
                    appConfig.getAppearanceMaterialLevel() === 'smooth', (): void => {
                    this.applyMaterial('smooth');
                  })
                }
                .width('100%')
                .padding({ bottom: 8 })
                .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
              }
            }
            .width('100%')
          }.ListItemStyle()

          // 卡片二：适人握持
          ListItem() {
            Row({ space: 12 }) {
              if (appState.holdingHand === 'left') {
                Toggle({ type: ToggleType.Switch, isOn: this.smartReachEnabled })
                  .selectedColor(appState.accentColor)
                  .onChange((isOn: boolean) => {
                    this.smartReachEnabled = isOn;
                    appConfig.setConfig(ConfigKeys.APPEARANCE_SMART_REACH, isOn);
                    SmartReach.setEnabled(isOn);
                  })
              }
              Column({ space: 2 }) {
                Text('适人握持')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                  .width('100%')
                Text('识别握持手，列表封面与更多按钮随拇指可达区域切换')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(appState.holdingHand === 'left' ? HorizontalAlign.End : HorizontalAlign.Start)
              if (appState.holdingHand !== 'left') {
                Toggle({ type: ToggleType.Switch, isOn: this.smartReachEnabled })
                  .selectedColor(appState.accentColor)
                  .onChange((isOn: boolean) => {
                    this.smartReachEnabled = isOn;
                    appConfig.setConfig(ConfigKeys.APPEARANCE_SMART_REACH, isOn);
                    SmartReach.setEnabled(isOn);
                  })
              }
            }
            .width('100%')
            .padding({ top: 16, bottom: 16 })
          }.ListItemStyle()

          // 卡片三：APP 图标（2×1 横排，选中即热切换）
          ListItem() {
            Column({ space: 12 }) {
              Text('APP 图标')
                .fontSize(15)
                .fontColor($r('sys.color.font_primary'))
                .width('100%')
                .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
              Row({ space: 12 }) {
                this.AppIconOption('default', '默认', $r('app.media.app_icon'))
                this.AppIconOption('alternative', '备选', $r('app.media.backapp_icon'))
              }
              .width('100%')
            }
            .width('100%')
          }.ListItemStyle()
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
