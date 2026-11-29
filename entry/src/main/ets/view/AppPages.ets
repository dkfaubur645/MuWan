import { MENU_CONFIG, MenuItem, tabBarSymbolOf } from '../common/model/TabsModels';
import { appState } from '../entryability/AppState';
import {
  ROUTE_SEARCH, ROUTE_LOCAL_MUSIC, ROUTE_RECOMMEND_SHEETS, ROUTE_SHEET_DETAIL,
  ROUTE_ALBUM_DETAIL, ROUTE_ARTIST_DETAIL, ROUTE_SETTINGS, ROUTE_ABOUT, ROUTE_CACHE, ROUTE_PLAY_SETTING,
  ROUTE_PLUGIN_SETTING, ROUTE_APPEARANCE_SETTING, ROUTE_CLOUD_SHEET, ROUTE_SCHEDULE_CLOSE
} from '../common/model/NavModels';
import { HomePage } from '../pages/HomePage';
import { YinjiPage } from '../pages/YinjiPage';
import { MySheetsPage } from '../pages/MySheetsPage';
import { PluginPage } from '../pages/PluginPage';
import { SettingsPage } from '../pages/SettingsPage';
import { SearchPage } from '../pages/SearchPage';
import { LocalMusicPage } from '../pages/LocalMusicPage';
import { RecommendSheetsPage } from '../pages/RecommendSheetsPage';
import { SheetDetailPage } from '../pages/SheetDetailPage';
import { MediaDetailPage } from '../pages/MediaDetailPage';
import { CloudSheetPage } from '../pages/CloudSheetPage';
import { AboutPage } from '../pages/settingSecPage/AboutPage';
import { CachePage } from '../pages/settingSecPage/CachePage';
import { PlaySettingPage } from '../pages/settingSecPage/PlaySettingPage';
import { PluginSettingPage } from '../pages/settingSecPage/PluginSettingPage';
import { AppearanceSettingPage } from '../pages/settingSecPage/AppearanceSettingPage';
import { ScheduleClosePage } from '../pages/settingSecPage/ScheduleClosePage';

/**
 * 公共页面装配（手机 HdsTabs 布局与 PC 侧边栏布局共用）：
 * - MainTabPagesBuilder：五个主页面 TabContent（保持页面状态不丢失）
 * - PageMapBuilder：二级路由页（搜索/详情/设置子页等）
 */

/** 底部 tab 样式：文本选中色直接适配主题色；自定义图片图标走图片渲染分支并按选中态着色 */
function tabBarOf(item: MenuItem): BottomTabBarStyle {
  let style: BottomTabBarStyle;
  if (item.imageIcon !== undefined) {
    style = new BottomTabBarStyle(item.imageIcon, item.label)
      .iconStyle({
        selectedColor: appState.accentColor,
        unselectedColor: $r('sys.color.icon_primary')
      });
  } else {
    style = new BottomTabBarStyle(tabBarSymbolOf(item), item.label);
  }
  style.labelStyle({ selectedColor: appState.accentColor });
  return style;
}

/** 主页面 TabContent 装配（手机底部 tab 与 PC 侧边栏内容区共用） */
@Builder
export function MainTabPagesBuilder() {
  ForEach(MENU_CONFIG, (item: MenuItem, i: number) => {
    TabContent() {
      if (i === 0) {
        HomePage({ bootReady: appState.bootReady })
      } else if (i === 1) {
        YinjiPage({ hostTabIndex: appState.currTabsIndex })
      } else if (i === 2) {
        PluginPage({ hostTabIndex: appState.currTabsIndex })
      } else {
        MySheetsPage({ hostTabIndex: appState.currTabsIndex })
      }
    }
    .tabBar(tabBarOf(item))
  }, (item: MenuItem, i: number) => 'tab_' + i.toString())
}

/** 二级路由页装配（由 HdsNavigation.navDestination 调用） */
@Builder
export function PageMapBuilder(name: string) {
  if (name === ROUTE_SEARCH) {
    SearchPage({ bootReady: appState.bootReady })
  } else if (name === ROUTE_LOCAL_MUSIC) {
    LocalMusicPage()
  } else if (name === ROUTE_RECOMMEND_SHEETS) {
    RecommendSheetsPage()
  } else if (name === ROUTE_SHEET_DETAIL) {
    SheetDetailPage()
  } else if (name === ROUTE_ALBUM_DETAIL || name === ROUTE_ARTIST_DETAIL) {
    MediaDetailPage()
  } else if (name === ROUTE_CLOUD_SHEET) {
    CloudSheetPage()
  } else if (name === ROUTE_SETTINGS) {
    SettingsPage()
  } else if (name === ROUTE_ABOUT) {
    AboutPage()
  } else if (name === ROUTE_CACHE) {
    CachePage()
  } else if (name === ROUTE_SCHEDULE_CLOSE) {
    ScheduleClosePage()
  } else if (name === ROUTE_PLAY_SETTING) {
    PlaySettingPage()
  } else if (name === ROUTE_PLUGIN_SETTING) {
    PluginSettingPage()
  } else if (name === ROUTE_APPEARANCE_SETTING) {
    AppearanceSettingPage()
  }
}
