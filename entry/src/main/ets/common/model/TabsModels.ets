import { SymbolGlyphModifier } from '@kit.ArkUI';
import { appState } from '../../entryability/AppState';

export interface MenuItem {
  icon: Resource;
  /** 自定义图片/SVG 图标：提供时该 tab 用图片渲染（可跟随选中色填充），否则用符号图标 */
  imageIcon?: Resource;
  /** 多色渲染（双色图标） */
  multiColor: boolean;
  label: ResourceStr;
  defaultBgColor: ResourceColor;
  hoverBgColor: ResourceColor;
  pressBgColor: ResourceColor;
}

/** 选中态强调色：跟随主题色 */
export function tabBarSymbolOf(item: MenuItem): TabBarSymbol {
  let selected: SymbolGlyphModifier;
  let normal: SymbolGlyphModifier;
  if (item.multiColor) {
    normal = new SymbolGlyphModifier(item.icon).renderingStrategy(SymbolRenderingStrategy.MULTIPLE_COLOR)
      .fontColor([$r('sys.color.icon_primary'), $r('sys.color.icon_secondary')]);
    selected = new SymbolGlyphModifier(item.icon).renderingStrategy(SymbolRenderingStrategy.MULTIPLE_COLOR)
      .fontColor([appState.accentColor, $r('sys.color.icon_primary')]);
  } else {
    normal = new SymbolGlyphModifier(item.icon).renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .fontColor([$r('sys.color.icon_primary')]);
    selected = new SymbolGlyphModifier(item.icon).renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .fontColor([appState.accentColor]);
  }
  const symbol: TabBarSymbol = {
    normal: normal,
    selected: selected
  };
  return symbol;
}

export const MENU_CONFIG: MenuItem[] = [
  {
    icon: $r('sys.symbol.house'),
    multiColor: true,
    label: $r('app.string.tab_home'),
    defaultBgColor: Color.Transparent,
    hoverBgColor: $r('sys.color.interactive_hover'),
    pressBgColor: $r('sys.color.interactive_pressed')
  },
  {
    icon: $r('sys.symbol.waveform'),
    imageIcon: $r('app.media.yinji'),
    multiColor: false,
    label: $r('app.string.tab_yinji'),
    defaultBgColor: Color.Transparent,
    hoverBgColor: $r('sys.color.interactive_hover'),
    pressBgColor: $r('sys.color.interactive_pressed')
  },
  {
    icon: $r('sys.symbol.AI_panels'),
    imageIcon: $r('app.media.cj'),
    multiColor: false,
    label: $r('app.string.tab_plugin'),
    defaultBgColor: Color.Transparent,
    hoverBgColor: $r('sys.color.interactive_hover'),
    pressBgColor: $r('sys.color.interactive_pressed')
  },
  {
    icon: $r('sys.symbol.person_fill'),
    multiColor: false,
    label: $r('app.string.tab_my_sheets'),
    defaultBgColor: Color.Transparent,
    hoverBgColor: $r('sys.color.interactive_hover'),
    pressBgColor: $r('sys.color.interactive_pressed')
  }
];
