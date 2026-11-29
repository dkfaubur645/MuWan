import { DialogManager } from '../../utils/DialogUtils';

/** 「跳转排序」弹窗内容：目标序号输入框（歌曲调序场景额外展示当前位置） */
@ComponentV2
export struct SortJumpDialogContent {
  build() {
    Column({ space: 10 }) {
      if (DialogManager.sortJumpTotal > 0) {
        Text('当前位置：' + DialogManager.sortJumpCurrent.toString() + '/' +
          DialogManager.sortJumpTotal.toString())
          .fontSize(14)
          .fontColor($r('sys.color.font_secondary'))
          .width('100%')
      }
      TextInput({ text: DialogManager.sortJumpValue, placeholder: '目标序号（1-' + DialogManager.sortJumpMax.toString() + '）' })
        .type(InputType.Number)
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
        .placeholderColor($r('sys.color.font_tertiary'))
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .borderRadius(10)
        .onChange((v: string): void => {
          DialogManager.sortJumpValue = v;
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
