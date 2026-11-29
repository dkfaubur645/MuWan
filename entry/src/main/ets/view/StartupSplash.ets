/**
 * 开屏动画（参考 Sumy StartupDialog）：
 * 冷启动时全屏覆盖主界面，Logo 淡入放大，短暂停留后整体淡出并卸载
 */
@ComponentV2
export struct StartupSplash {
  @Local opacityValue: number = 0;
  @Local scaleValue: number = 0.8;
  @Local visible: boolean = true;
  private holdTimer: number = -1;
  private exitTimer: number = -1;

  aboutToAppear(): void {
    setTimeout((): void => {
      this.opacityValue = 1;
      this.scaleValue = 1;
    }, 120);
    this.holdTimer = setTimeout((): void => {
      this.dismiss();
    }, 1500);
  }

  aboutToDisappear(): void {
    if (this.holdTimer >= 0) {
      clearTimeout(this.holdTimer);
      this.holdTimer = -1;
    }
    if (this.exitTimer >= 0) {
      clearTimeout(this.exitTimer);
      this.exitTimer = -1;
    }
  }

  /** 淡出：opacityValue 归零由 .animation 修饰符补间，600ms 后卸载组件 */
  private dismiss(): void {
    this.opacityValue = 0;
    this.exitTimer = setTimeout((): void => {
      this.visible = false;
    }, 620);
  }

  build() {
    if (this.visible) {
      Stack() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('sys.color.background_primary'))

        Column() {
          Column({ space: 16 }) {
            Image($r('app.media.app_icon'))
              .width(96)
              .height(96)
              .borderRadius(24)
              .objectFit(ImageFit.Cover)
              .shadow({ radius: 20, color: '#00000040', offsetY: 8 })
            Text('MuWan')
              .fontSize(28)
              .fontColor($r('sys.color.font_primary'))
              .fontWeight(FontWeight.Medium)
              .letterSpacing(4)
            Text('听你想听 · 回归音乐本质')
              .fontSize(14)
              .fontColor($r('sys.color.font_tertiary'))
              .letterSpacing(1)
            LoadingProgress()
              .width(32)
              .height(32)
              .color($r('sys.color.icon_tertiary'))
              .margin({ top: 20 })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .layoutWeight(1)

          Text('MuWan By YuQi')
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .letterSpacing(2)
            .padding({ bottom: 48 })
        }
        .width('100%')
        .height('100%')
        .opacity(this.opacityValue)
        .scale({ x: this.scaleValue, y: this.scaleValue })
        .animation({ duration: 600, curve: Curve.EaseOut })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Block)
    }
  }
}
