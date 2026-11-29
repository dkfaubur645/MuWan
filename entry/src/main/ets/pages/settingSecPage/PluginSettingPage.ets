import { HdsListItem, HdsSwipeActionOptions, HdsNavigationMenuItemOptions, ImageOptions } from '@kit.UIDesignKit';
import { ImageModifier } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { ShareUtils } from '../../utils/ShareUtils';
import { CommonNav, titleBarOf } from '../../view/CommonNav';
import { MenuItemParams, EmptyStateBlock } from '../../view/CommonCom';
import { MenuUtils } from '../../utils/MenuUtils';
import { appState, cardBgColor } from '../../entryability/AppState';
import { appConfig, ConfigKeys } from '../../core/AppConfig';
import { sheetPreferType, sheetTopAvoidVp } from '../../utils/BreakpointUtils';
import { JsonUtil } from '../../utils/JsonUtil';
import { ContextHolder } from '../../common/ContextHolder';
import { PathConst } from '../../common/PathConst';
import { FileUtils } from '../../utils/FileUtils';
import { HttpClient } from '../../infra/HttpClient';
import { Subscriptions } from '../../plugin/Subscriptions';
import { PluginImport } from '../../plugin/PluginImport';
import { DialogManager } from '../../utils/DialogUtils';
import { BarScrollHelper, IsApiVersion_24 } from '../../utils/BarScrollHelper';
import { showUiToast, thickImmersiveMaterial } from '../../utils/UiUtils';

/** 导入菜单锚点（标题栏下方右上角） */
const IMPORT_ANCHOR_ID = 'plugin_setting_import_anchor';
/** 更多菜单锚点（导入菜单锚点右侧） */
const MORE_ANCHOR_ID = 'plugin_setting_more_anchor';

/** 订阅源详情弹窗行项配置 */
interface SubDetailRow {
  icon: Resource
  title: string
  onClick: () => void
  /** 尾部 URL/文件名文本（分享源行） */
  trailingUrl?: string
}

/**
 * 插件设置页面：管理聚合插件地址（订阅源，.json 为插件列表，.js 为单个插件）
 * 添加方式：右上角「添加」菜单（网络导入 / 本地导入），更新即安装/更新其中的插件
 * 右上角「设置」打开半模态：启动软件自动更新音源 / 允许音源更新并覆盖
 */
@ComponentV2
export struct PluginSettingPage {
  scroller: Scroller = new Scroller();
  @Local sources: Array<string> = [];
  /** 批量模式选中项（订阅源地址） */
  @Local batchSelected: Array<string> = [];
  /** 多选操作底部面板（长按已勾选订阅源弹出） */
  @Local showBatchSheet: boolean = false;
  @Local importUrl: string = '';
  @Local importName: string = '';
  @Local showImportSheet: boolean = false;
  @Local showDetailSheet: boolean = false;
  @Local detailUrl: string = '';
  @Local updating: boolean = false;
  @Local statusText: string = '';
  /** 编辑订阅源半模态（本地文件仅可改名称） */
  @Local showEditSheet: boolean = false;
  /** 编辑中的订阅源原始地址 */
  @Local editSourceUrl: string = '';
  @Local editName: string = '';
  @Local editUrlInput: string = '';
  /** 插件设置半模态 */
  @Local showSettingsSheet: boolean = false;
  @Local autoUpdateSource: boolean = appConfig.getAutoUpdatePlugin();
  @Local allowSourceOverwrite: boolean = appConfig.getNotCheckPluginVersion();
  /** 「已开启插件总在最前面」（插件页与插件设置页列表共用） */
  @Local enabledFirst: boolean = appConfig.getPluginEnabledFirst();
  /** 状态行自动隐藏定时器 */
  private statusTimer: number = -1;

  aboutToAppear(): void {
    this.sources = Subscriptions.getSources();
  }

  /**
   * 列表展示顺序：开启「已开启插件总在最前面」时，已启用的订阅源按原有顺序排在前面，
   * 未启用的顺延到后面（组内相对顺序不变）。开关关闭时保持原有顺序。
   */
  private displaySources(): Array<string> {
    if (!appState.pluginEnabledFirst) {
      return this.sources;
    }
    const on: Array<string> = [];
    const off: Array<string> = [];
    for (const url of this.sources) {
      if (Subscriptions.isSourceEnabled(url)) {
        on.push(url);
      } else {
        off.push(url);
      }
    }
    return on.concat(off);
  }

  aboutToDisappear(): void {
    if (this.statusTimer !== -1) {
      clearTimeout(this.statusTimer);
      this.statusTimer = -1;
    }
  }

  /** 设置状态行文本；autoClear 为 true 时 30 秒后自动清除 */
  private setStatusText(text: string, autoClear: boolean): void {
    this.statusText = text;
    if (this.statusTimer !== -1) {
      clearTimeout(this.statusTimer);
      this.statusTimer = -1;
    }
    if (autoClear) {
      this.statusTimer = setTimeout(() => {
        this.statusText = '';
        this.statusTimer = -1;
      }, 30000);
    }
  }

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  /** 订阅源标题：自定义名称优先，否则取 URL 最后一段文件名（去掉查询参数） */
  private static sourceTitle(url: string): string {
    const custom = Subscriptions.getSourceName(url);
    if (custom.length > 0) {
      return custom;
    }
    const clean = url.split('?')[0];
    const idx = clean.lastIndexOf('/');
    const name = idx === -1 ? clean : clean.substring(idx + 1);
    return name.length > 0 ? name : url;
  }

  /** 是否本地导入的订阅源（file:// 沙箱路径，不对外展示路径） */
  private static isLocalSource(url: string): boolean {
    return url.startsWith('file://');
  }

  /** titleBar 菜单：添加 + 更多 + 设置 */
  private titleMenus(): Array<HdsNavigationMenuItemOptions> {
    const add: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('sys.symbol.plus'),
        label: '添加',
        action: (): void => {
          this.openImportMenu();
        }
      }
    };
    const more: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('app.media.morea'),
        label: '更多',
        action: (): void => {
          this.openMoreMenu();
        }
      }
    };
    const settings: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('sys.symbol.gearshape'),
        label: '设置',
        action: (): void => {
          this.showSettingsSheet = true;
        }
      }
    };
    return [add, more, settings];
  }

  /** 更多菜单：一键全启 / 一键关闭 / 一键更新 / 插件多选 / 插件全选 */
  private openMoreMenu(): void {
    const enableAllItem = new MenuItemParams();
    enableAllItem.icon = $r('sys.symbol.checkmark_circle_fill');
    enableAllItem.label = '一键全启';
    enableAllItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.setAllSourcesEnabled(true);
    };
    const disableAllItem = new MenuItemParams();
    disableAllItem.icon = $r('sys.symbol.circle');
    disableAllItem.label = '一键关闭';
    disableAllItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.setAllSourcesEnabled(false);
    };
    const updateItem = new MenuItemParams();
    updateItem.icon = $r('sys.symbol.arrow_clockwise');
    updateItem.label = '一键更新';
    updateItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.updateAllSources();
    };
    const multiItem = new MenuItemParams();
    multiItem.icon = $r('sys.symbol.checkmark_square');
    multiItem.label = '插件多选';
    multiItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.enterBatchMode();
    };
    const selectAllItem = new MenuItemParams();
    selectAllItem.icon = $r('sys.symbol.checkmark_square_on_square');
    selectAllItem.label = '插件全选';
    selectAllItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.enterBatchMode();
      this.toggleSelectAll();
    };
    MenuUtils.Open(this.getUIContext(), MORE_ANCHOR_ID,
      [enableAllItem, disableAllItem, updateItem, multiItem, selectAllItem], {
      placement: Placement.BottomRight,
      systemMaterial: thickImmersiveMaterial()
    });
  }

  /** 一键启用/停用全部订阅源（停用的源不参与同步，并级联其下的子音源） */
  private setAllSourcesEnabled(on: boolean): void {
    if (this.sources.length === 0) {
      this.showToast('暂无订阅源');
      return;
    }
    const targets: Array<string> = [];
    for (const url of this.sources) {
      if (Subscriptions.isSourceEnabled(url) !== on) {
        Subscriptions.setSourceEnabled(url, on);
        targets.push(url);
      }
    }
    this.sources = Subscriptions.getSources();
    this.showToast((on ? '已启用 ' : '已停用 ') + targets.length.toString() + ' 个订阅源');
    this.applySourcesCascade(targets, on);
  }

  /** 切换单个订阅源启用状态（停用的源不参与同步，并级联其下的子音源） */
  private toggleSourceEnabled(url: string, on: boolean): void {
    Subscriptions.setSourceEnabled(url, on);
    this.sources = Subscriptions.getSources();
    this.applySourcesCascade([url], on);
  }

  /**
   * 总音源开关的级联：关闭时把该源下的子音源一并停用，开启时恢复。
   * 开启后一个子音源都没找到（旧数据无映射 / 尚未同步）时，自动同步该源把插件装回来。
   */
  private applySourcesCascade(urls: Array<string>, on: boolean): void {
    if (urls.length === 0) {
      return;
    }
    let rest = urls.length;
    let changed = 0;
    const missing: Array<string> = [];
    const onOneDone = (url: string, count: number): void => {
      changed += count;
      if (on && count === 0) {
        missing.push(url);
      }
      rest -= 1;
      if (rest > 0) {
        return;
      }
      if (!on) {
        if (changed > 0) {
          this.showToast('已同步停用 ' + changed.toString() + ' 个子音源');
        } else {
          this.showToast('未找到该源下的子音源，可先同步该订阅源');
        }
        return;
      }
      if (changed > 0) {
        this.showToast('已同步启用 ' + changed.toString() + ' 个子音源');
      }
      if (missing.length > 0) {
        this.syncSourceForCascade(missing[0]);
      }
    };
    for (const u of urls) {
      Subscriptions.applySourceEnabled(u, on).then((count: number): void => {
        onOneDone(u, count);
      }).catch((_e: Object): void => {
        onOneDone(u, 0);
      });
    }
  }

  /** 开启总音源后子音源缺失时的兜底：同步一次该源（安装/更新其插件） */
  private syncSourceForCascade(url: string): void {
    this.showToast('正在同步该订阅源的插件...');
    Subscriptions.syncSource(url).then((message: string): void => {
      this.showToast(message);
      // 同步完成后按来源映射再恢复一次（新装插件默认启用，这里兜住被关名单）
      Subscriptions.applySourceEnabled(url, true).catch((_e: Object): void => {
      });
    }).catch((_e: Object): void => {
      this.showToast('订阅源同步失败');
    });
  }

  // ===== 批量操作 =====

  /** 进入批量模式（全局状态：隐藏 tab 栏与迷你栏、返回键退出；显式动画包裹避免突兀） */
  private enterBatchMode(): void {
    if (this.sources.length === 0) {
      this.showToast('暂无订阅源');
      return;
    }
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
      appState.isBatchMode = true;
    });
    this.batchSelected = [];
  }

  /** 退出批量模式 */
  private exitBatchMode(): void {
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
      appState.isBatchMode = false;
    });
    this.batchSelected = [];
  }

  /** 行是否被勾选 */
  private isSelected(url: string): boolean {
    return this.batchSelected.indexOf(url) !== -1;
  }

  /** 批量模式下点击行：切换勾选状态 */
  private toggleBatchSelect(url: string): void {
    const next = this.batchSelected.slice();
    const idx = next.indexOf(url);
    if (idx === -1) {
      next.push(url);
    } else {
      next.splice(idx, 1);
    }
    this.batchSelected = next;
  }

  /** 全选/取消全选 */
  private toggleSelectAll(): void {
    this.batchSelected = this.batchSelected.length === this.sources.length ? [] : this.sources.slice();
  }

  /** 批量导出选中订阅源文件到 下载目录/订阅源 文件夹 */
  private async batchExport(): Promise<void> {
    if (this.batchSelected.length === 0) {
      this.showToast('请先勾选订阅源');
      return;
    }
    if (this.updating) {
      this.showToast('正在处理中，请稍候');
      return;
    }
    this.updating = true;
    this.showToast('正在导出订阅源...');
    let ok = 0;
    let fail = 0;
    for (const url of this.batchSelected) {
      const destPath = await this.exportSourceFile(url);
      if (destPath !== null) {
        ok++;
      } else {
        fail++;
      }
    }
    this.updating = false;
    if (fail === 0) {
      this.showToast('已导出 ' + ok.toString() + ' 个订阅源文件');
    } else {
      this.showToast('导出完成：' + ok.toString() + ' 成功，' + fail.toString() + ' 失败');
    }
  }

  /** 批量分享选中订阅源：每个源生成一个 .mfsub 文件，BATCH 模式一次性分享（单个选中即单分享） */
  private batchShare(): void {
    if (this.batchSelected.length === 0) {
      this.showToast('请先勾选订阅源');
      return;
    }
    const paths: Array<string> = [];
    for (const url of this.batchSelected) {
      const content = PluginSettingPage.sourceShareContent(url);
      if (content === null) {
        continue;
      }
      const path = ShareUtils.buildSubscriptionShare(PluginSettingPage.sourceTitle(url), content);
      if (path.length > 0) {
        paths.push(path);
      }
    }
    if (paths.length === 0) {
      this.showToast('生成分享文件失败');
      return;
    }
    ShareUtils.shareFiles('订阅源', paths, (message: string): void => {
      this.showToast(message);
    });
  }

  /** 批量删除选中订阅源（弹窗确认，取消不删除） */
  private batchDelete(): void {
    if (this.batchSelected.length === 0) {
      this.showToast('请先勾选订阅源');
      return;
    }
    const targets = this.batchSelected.slice();
    DialogManager.ConfirmDelete('确定删除选中的 ' + targets.length.toString() + ' 个订阅源吗？', (): void => {
      let ok = 0;
      for (const url of targets) {
        Subscriptions.removeSource(url);
        ok++;
      }
      this.exitBatchMode();
      this.sources = Subscriptions.getSources();
      this.showToast('已删除 ' + ok.toString() + ' 个订阅源');
    });
  }

  /** 添加菜单：网络导入 / 本地导入 */
  private openImportMenu(): void {
    const netItem = new MenuItemParams();
    netItem.icon = $r('sys.symbol.dot_radiowaves_left_and_right');
    netItem.label = '网络导入';
    netItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.importUrl = '';
      this.importName = '';
      this.showImportSheet = true;
    };
    const localItem = new MenuItemParams();
    localItem.icon = $r('sys.symbol.folder');
    localItem.label = '本地导入';
    localItem.onAction = (): void => {
      MenuUtils.Dismiss();
      this.pickLocalFiles();
    };
    MenuUtils.Open(this.getUIContext(), IMPORT_ANCHOR_ID, [netItem, localItem], {
      placement: Placement.BottomRight,
      systemMaterial: thickImmersiveMaterial()
    });
  }

  /** 网络导入：添加订阅源（可填自定义名称）并立即同步 */
  private confirmImportUrl(): void {
    const url = this.importUrl.trim();
    if (url.length === 0) {
      this.showToast('请输入订阅源 URL');
      return;
    }
    if (!Subscriptions.isValidSourceUrl(url)) {
      this.showToast('订阅地址必须以 .js 或 .json 结尾');
      return;
    }
    if (!Subscriptions.addSource(url)) {
      this.showToast('该订阅源已存在');
    } else {
      const name = this.importName.trim();
      if (name.length > 0) {
        Subscriptions.setSourceName(url, name);
      }
    }
    this.sources = Subscriptions.getSources();
    this.showImportSheet = false;
    this.importUrl = '';
    this.importName = '';
    this.updateSource(url);
  }

  /** 本地导入：.json 解析为订阅源，.js 直接安装插件 */
  private pickLocalFiles(): void {
    try {
      const ctx = ContextHolder.get();
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 20;
      options.fileSuffixFilters = ['.js', '.json'];
      documentPicker.select(options).then((uris: Array<string>) => {
        if (uris.length === 0) {
          return;
        }
        this.importLocalFiles(uris);
      }).catch((_e: Object): void => {
        this.showToast('选择文件失败');
      });
    } catch (error) {
      this.showToast('无法打开文件选择器');
    }
  }

  /** 批量处理本地文件：.json 整体导入为 1 个本地订阅源（内容复制进沙箱），.js 直接安装插件 */
  private async importLocalFiles(uris: Array<string>): Promise<void> {
    if (this.updating) {
      this.showToast('正在处理中，请稍候');
      return;
    }
    this.updating = true;
    let addedSources = 0;
    let dupSources = 0;
    const jsUris: Array<string> = [];
    for (const uri of uris) {
      if (uri.split('?')[0].endsWith('.json')) {
        // 整体导入：校验内容为插件列表 json，复制进沙箱后以 file:// 路径作为单个订阅源
        const text = PluginImport.readUriText(uri, 'json');
        const rec = text !== null ? JsonUtil.parseRecord(text) : null;
        const plugins = rec !== null ? JsonUtil.recArray(rec, 'plugins') : null;
        if (text === null || plugins === null) {
          dupSources++;
          continue;
        }
        FileUtils.checkAndCreateDir(PathConst.dataPath + 'subscriptions');
        const destPath = PathConst.dataPath + 'subscriptions/' +
          FileUtils.escapeCharacter(PluginSettingPage.localFileName(uri));
        if (!FileUtils.writeFileText(destPath, text)) {
          dupSources++;
          continue;
        }
        if (Subscriptions.addSource('file://' + destPath)) {
          addedSources++;
        } else {
          dupSources++;
        }
      } else {
        jsUris.push(uri);
      }
    }
    let summary = '新增 ' + addedSources.toString() + ' 个订阅源' +
      (dupSources > 0 ? '，' + dupSources.toString() + ' 个已存在或导入失败' : '');
    if (jsUris.length > 0) {
      const r = await PluginImport.installLocalJsFiles(jsUris);
      summary += '；安装 ' + r.success.toString() + ' 个插件' +
        (r.failed > 0 ? '，' + r.failed.toString() + ' 个失败' : '');
    }
    this.sources = Subscriptions.getSources();
    this.updating = false;
    this.showToast(summary);
    // 有新增订阅源时自动同步（安装其中的插件）
    if (addedSources > 0) {
      this.updateAllSources();
    }
  }

  /** 取文件 URI 的最后一段文件名（去掉查询参数；空则回退默认名） */
  private static localFileName(uri: string): string {
    const clean = uri.split('?')[0];
    const idx = clean.lastIndexOf('/');
    const name = idx === -1 ? clean : clean.substring(idx + 1);
    return name.length > 0 ? name : '订阅源.json';
  }

  /** 更新单个订阅源 */
  private async updateSource(url: string): Promise<void> {
    if (this.updating) {
      this.showToast('正在更新中，请稍候');
      return;
    }
    this.updating = true;
    this.setStatusText('正在更新订阅源...', false);
    const message = await Subscriptions.syncSource(url);
    this.setStatusText(message, true);
    this.updating = false;
  }

  /** 更新全部订阅源 */
  private async updateAllSources(): Promise<void> {
    if (this.updating) {
      this.showToast('正在更新中，请稍候');
      return;
    }
    this.updating = true;
    const message = await Subscriptions.syncAll((done: number, total: number): void => {
      this.setStatusText('正在更新 ' + done.toString() + '/' + total.toString() + ' ...', false);
    });
    this.setStatusText(message, true);
    this.updating = false;
  }

  /** 删除订阅源（弹窗确认，取消不删除；左滑与详情面板共用） */
  private removeSource(url: string): void {
    DialogManager.ConfirmDelete('确定删除订阅源「' + PluginSettingPage.sourceTitle(url) + '」吗？', (): void => {
      Subscriptions.removeSource(url);
      this.sources = Subscriptions.getSources();
      this.showToast('已删除订阅源');
    });
  }

  // ===== 左滑编辑/删除 =====

  /** 横滑操作（左滑呼出 分享/删除）；多选模式下不提供 */
  private swipeOptions(url: string): HdsSwipeActionOptions | undefined {
    if (appState.isBatchMode) {
      return undefined;
    }
    const shareIcon: ImageOptions = {
      image: $r('app.media.share'),
      modifier: new ImageModifier().fillColor(Color.White)
    };
    const options: HdsSwipeActionOptions = {
      icons: [
        {
          icon: shareIcon,
          backgroundColor: appState.accentColor,
          onAction: (): void => {
            this.shareSource(url);
          }
        }
      ],
      deleteIconOptions: {
        onAction: (): void => {
          this.removeSource(url);
        }
      }
    };
    return options;
  }

  /** 打开编辑订阅源半模态（预填当前名称/地址） */
  private openEditSource(url: string): void {
    this.editSourceUrl = url;
    this.editName = PluginSettingPage.sourceTitle(url);
    this.editUrlInput = url;
    this.showEditSheet = true;
  }

  /** 确认保存订阅源编辑（本地文件仅改名称；地址变更后自动同步） */
  private confirmEditSource(): void {
    const name = this.editName.trim();
    if (name.length === 0) {
      this.showToast('请输入订阅源名称');
      return;
    }
    const oldUrl = this.editSourceUrl;
    const isLocal = PluginSettingPage.isLocalSource(oldUrl);
    const newUrl = this.editUrlInput.trim();
    if (!isLocal && newUrl !== oldUrl) {
      if (!Subscriptions.isValidSourceUrl(newUrl)) {
        this.showToast('订阅地址必须以 .js 或 .json 结尾');
        return;
      }
      if (!Subscriptions.changeSourceUrl(oldUrl, newUrl)) {
        this.showToast('该订阅源已存在');
        return;
      }
      Subscriptions.setSourceName(newUrl, name);
      this.sources = Subscriptions.getSources();
      this.showEditSheet = false;
      this.showToast('已保存，正在同步新地址...');
      this.updateSource(newUrl);
      return;
    }
    Subscriptions.setSourceName(oldUrl, name);
    this.sources = Subscriptions.getSources();
    this.showEditSheet = false;
    this.showToast('已保存');
  }

  /** 打开订阅源详情半模态 */
  private openDetailSheet(url: string): void {
    this.detailUrl = url;
    this.showDetailSheet = true;
  }

  /** 详情内更新订阅源（先关闭半模态以便查看页面状态行） */
  private updateFromSheet(): void {
    const url = this.detailUrl;
    this.showDetailSheet = false;
    this.updateSource(url);
  }

  /** 订阅源分享内容：网络源为源 URL；本地源为源 json 文本（读取失败返回 null） */
  private static sourceShareContent(url: string): string | null {
    if (!PluginSettingPage.isLocalSource(url)) {
      return url;
    }
    const text = FileUtils.readFileText(url.substring('file://'.length));
    if (text === null || text.trim().length === 0) {
      return null;
    }
    return text;
  }

  /** 分享单个订阅源（左滑与详情面板共用）：统一 .mfsub 直达导入文件 */
  private shareSource(url: string): void {
    const content = PluginSettingPage.sourceShareContent(url);
    if (content === null) {
      this.showToast('读取订阅源失败');
      return;
    }
    ShareUtils.shareSubscription(PluginSettingPage.sourceTitle(url), content, (message: string): void => {
      this.showToast(message);
    });
  }

  /** 分享订阅源（统一 .mfsub 直达导入文件：网络源内容为源 URL；本地源内容为源 json 文本） */
  private shareDetailUrl(): void {
    this.shareSource(this.detailUrl);
  }

  /** 拉取订阅源内容并写入 下载目录/订阅源，成功返回目标路径，失败返回 null */
  private async exportSourceFile(url: string): Promise<string | null> {
    // file:// 为本地导入的订阅源，直接读沙箱文件
    const text = url.startsWith('file://')
      ? FileUtils.readFileText(url.substring('file://'.length))
      : await HttpClient.downloadText(url);
    if (text === null) {
      return null;
    }
    // downloadPath 可能无结尾斜杠（公共目录），先补齐再拼接，避免目录名黏连
    const base = PathConst.downloadPath.endsWith('/') ? PathConst.downloadPath : PathConst.downloadPath + '/';
    // 文件名必须带 .js/.json 扩展名，否则本地导入的文件选择器按后缀过滤时不可见
    let name = FileUtils.escapeCharacter(PluginSettingPage.sourceTitle(url));
    if (!name.endsWith('.js') && !name.endsWith('.json')) {
      name += url.split('?')[0].endsWith('.js') ? '.js' : '.json';
    }
    const destPath = base + '订阅源/' + name;
    return FileUtils.writeFileText(destPath, text) ? destPath : null;
  }

  /** 导出订阅源文件到 下载目录/订阅源 文件夹（拉取源内容后保存） */
  private async exportDetailFile(): Promise<void> {
    if (this.updating) {
      this.showToast('正在处理中，请稍候');
      return;
    }
    this.updating = true;
    this.showToast('正在获取订阅源...');
    const destPath = await this.exportSourceFile(this.detailUrl);
    this.updating = false;
    if (destPath !== null) {
      this.showToast('已导出到 ' + destPath);
    } else {
      this.showToast('导出失败');
    }
  }

  /** 详情内删除订阅源 */
  private removeDetailSource(): void {
    const url = this.detailUrl;
    this.showDetailSheet = false;
    this.removeSource(url);
  }

  /** 详情内重命名（弹窗：公共「重命名」弹窗，确认后保存并刷新） */
  private startRename(): void {
    DialogManager.renameValue = PluginSettingPage.sourceTitle(this.detailUrl);
    DialogManager.renameConfirm = (name: string): void => {
      Subscriptions.setSourceName(this.detailUrl, name);
      this.sources = Subscriptions.getSources();
      this.showToast('已重命名');
    };
    DialogManager.OpenDialog('重命名');
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('插件设置', undefined, this.titleMenus()),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: 0
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 8 }) {
          // 状态行（更新进度/结果）
          if (this.statusText.length > 0) {
            ListItem() {
              Row({ space: 8 }) {
                if (this.updating) {
                  LoadingProgress()
                    .width(16)
                    .height(16)
                    .color(appState.accentColor)
                }
                Text(this.statusText)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                  .layoutWeight(1)
                  .maxLines(2)
              }
              .width('100%')
              .margin({ top: 4 })
            }
          }
          // 订阅源列表
          if (this.sources.length > 0) {
            ForEach(this.displaySources(), (url: string, index: number) => {
              HdsListItem({
                customItemBuilder: (): void => {
                  this.SourceRowBuilder(url, index);
                },
                swipeActionOptions: this.swipeOptions(url)
              })
            }, (url: string, index: number) =>
              url + '_' + index.toString() + '_' + Subscriptions.getSourceName(url) +
              '_' + (Subscriptions.isSourceEnabled(url) ? 'on' : 'off') +
              (appState.isBatchMode && this.isSelected(url) ? '_sel' : '') +
              '_' + appState.swipeResetTick.toString())
          } else {
            // 空态（UI 同本地音乐页空态：图标 + 标题 + 说明）
            ListItem() {
              EmptyStateBlock({ icon: $r('sys.symbol.dot_radiowaves_left_and_right'), message: '暂无订阅源',
                hint: '订阅源是聚合插件地址：.json 为插件列表，.js 为单个插件。点击右上角「添加」导入。',
                topMargin: 48 })
            }
          }
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .contentStartOffset(appState.topRect + 66)
        // 上下两排时底栏更高，末尾内容需多留滚动空间
        .contentEndOffset(appState.bottomRect +
          (IsApiVersion_24() && appState.hdsBarLayoutMode === 1 ? 130 : 60))
        .onScrollFrameBegin((offset: number) => {
          BarScrollHelper.notifyScrollDelta(this.getUIContext(), offset)
          return { offsetRemain: offset }
        })
        .padding({ left: 16, right: 16 })
        // 编辑订阅源半模态挂载点（独立锚点，避免与详情 bindSheet 冲突）
        .bindSheet(!!this.showEditSheet, this.EditSheetBuilder(), {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
          dragBar: true, preferType: sheetPreferType(),
          onWillDisappear: () => {
            this.showEditSheet = false;
            appState.isForegroundBlur = false
          },
          onWillAppear: () => {
            appState.isForegroundBlur = true
          }
        })

        // 多选操作底部面板挂载点（独立节点，避免与其他 bindSheet 冲突）
        Column()
          .width('100%')
          .height(0)
          .bindSheet(!!this.showBatchSheet, this.BatchActionSheetBuilder(), {
            scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [280],
            dragBar: true, preferType: sheetPreferType(),
            onWillDisappear: () => {
              this.showBatchSheet = false;
              appState.isForegroundBlur = false
            },
            onWillAppear: () => {
              appState.isForegroundBlur = true
            }
          })

        // openMenu 锚点（位于标题栏下方右上角，菜单在锚点处弹出）
        Row({ space: 12 }) {
          Column()
            .id(IMPORT_ANCHOR_ID)
            .width(24)
            .height(24)
          Column()
            .id(MORE_ANCHOR_ID)
            .width(24)
            .height(24)
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ right: 16 })
        .margin({ top: appState.topRect + 20 })
        .bindSheet(!!this.showImportSheet, this.ImportSheetBuilder(), {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
          dragBar: true, preferType: sheetPreferType(),
          onWillDisappear: () => {
            this.showImportSheet = false;
            appState.isForegroundBlur = false
          },
          onWillAppear: () => {
            appState.isForegroundBlur = true
          }
        })

        // 插件设置半模态锚点（独立节点挂载，避免与详情 bindSheet 冲突：同一节点只支持一个 bindSheet）
        Column()
          .width('100%')
          .height(0)
          .bindSheet(!!this.showSettingsSheet, this.SettingsSheetBuilder(), {
            // 内容自适应高度：避免固定 220vp 时第三行被裁；底部另留白
            scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.FIT_CONTENT],
            dragBar: true, preferType: sheetPreferType(),
            // 去掉系统自带的右上角关闭按钮（点击遮罩或下拉关闭）
            showClose: false,
            onWillDisappear: () => {
              this.showSettingsSheet = false;
              appState.isForegroundBlur = false
            },
            onWillAppear: () => {
              appState.isForegroundBlur = true
            }
          })
      }
      .width('100%')
      .height('100%')
      .bindSheet(!!this.showDetailSheet, this.DetailSheetBuilder(), {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: true, preferType: sheetPreferType(),
        onWillDisappear: () => {
          this.showDetailSheet = false;
          appState.isForegroundBlur = false
        },
        onWillAppear: () => {
          appState.isForegroundBlur = true
        }
      })
    }
  }

  /** 订阅源条目行（卡片样式；多选模式下点击勾选、长按进入多选模式/弹出操作面板，否则点击进详情） */
  @Builder
  SourceRowBuilder(url: string, index: number) {
    Column() {
      Row({ space: 12 }) {
        // 多选模式：勾选圈
        if (appState.isBatchMode) {
          SymbolGlyph(this.isSelected(url) ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
            .fontSize(24)
            .fontColor([this.isSelected(url) ? appState.accentColor : $r('sys.color.icon_tertiary')])
            .transition(TransitionEffect.OPACITY)
        }
        // 序号（删除条目后自动重排补齐）
        Text((index + 1).toString())
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .width(24)
          .textAlign(TextAlign.Center)
          .flexShrink(0)

        Column({ space: 2 }) {
          Text(PluginSettingPage.sourceTitle(url))
            .fontSize(15)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(PluginSettingPage.isLocalSource(url) ? '本地文件' : url)
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (!appState.isBatchMode) {
          Toggle({ type: ToggleType.Switch, isOn: Subscriptions.isSourceEnabled(url) })
            .selectedColor(appState.accentColor)
            .onChange((isOn: boolean) => {
              this.toggleSourceEnabled(url, isOn);
            })
        }
      }
      .width('100%')
      .height(56)
      .gesture(
        LongPressGesture({ repeat: false, duration: 500 })
          .onAction((_event: GestureEvent) => {
            // 多选模式下长按已勾选条目：弹出底部操作面板
            if (appState.isBatchMode) {
              if (this.isSelected(url)) {
                this.showBatchSheet = true;
              }
              return;
            }
            this.enterBatchMode();
            this.toggleBatchSelect(url);
          })
      )
      .onClick(() => {
        if (appState.isBatchMode) {
          this.toggleBatchSelect(url);
        } else {
          this.openDetailSheet(url);
        }
      })
    }
    .width('100%')
    .borderRadius(16)
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(cardBgColor())
  }

  /** 多选操作底部面板：对已勾选订阅源执行 删除/导出/分享（点击面板外区域关闭） */
  @Builder
  BatchActionSheetBuilder() {
    Column() {
      Text('已选择 ' + this.batchSelected.length.toString() + ' 个订阅源')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .margin({ top: 4, bottom: 12 })
      Column() {
        this.BatchSheetRow('删除订阅源', (): void => {
          this.batchDelete();
        })
        Divider()
          .color($r('sys.color.comp_divider'))
          .margin({ left: 52, right: 12 })
        this.BatchSheetRow('导出订阅源', (): void => {
          this.batchExport();
        })
        Divider()
          .color($r('sys.color.comp_divider'))
          .margin({ left: 52, right: 12 })
        this.BatchSheetRow('分享订阅源', (): void => {
          this.batchShare();
        })
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(cardBgColor())
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12 + sheetTopAvoidVp(), bottom: 32 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 多选操作行（点击后关闭面板再执行） */
  @Builder
  BatchSheetRow(label: string, onTap: () => void) {
    Row({ space: 12 }) {
      Text(label)
        .fontSize(15)
        .fontColor($r('sys.color.font_primary'))
        .layoutWeight(1)
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .onClick(() => {
      this.showBatchSheet = false;
      onTap();
    })
  }

  /** 插件设置半模态：启动软件自动更新音源 / 允许音源更新并覆盖 */
  @Builder
  SettingsSheetBuilder() {
    Column() {
      Text('插件设置')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .margin({ top: 4, bottom: 12 })
      Column() {
        Row({ space: 12 }) {
          Text('启动软件自动更新音源')
            .fontSize(15)
            .fontColor($r('sys.color.font_primary'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.autoUpdateSource })
            .selectedColor(appState.accentColor)
            .onChange((isOn: boolean) => {
              this.autoUpdateSource = isOn;
              appConfig.setConfig(ConfigKeys.AUTO_UPDATE_PLUGIN, isOn);
            })
        }
        .width('100%')
        .height(52)

        Divider()
          .color($r('sys.color.comp_divider'))

        Row({ space: 12 }) {
          Text('允许音源更新并覆盖')
            .fontSize(15)
            .fontColor($r('sys.color.font_primary'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.allowSourceOverwrite })
            .selectedColor(appState.accentColor)
            .onChange((isOn: boolean) => {
              this.allowSourceOverwrite = isOn;
              appConfig.setConfig(ConfigKeys.NOT_CHECK_PLUGIN_VERSION, isOn);
            })
        }
        .width('100%')
        .height(52)

        Divider()
          .color($r('sys.color.comp_divider'))

        Row({ space: 12 }) {
          Text('已开启插件总在最前面')
            .fontSize(15)
            .fontColor($r('sys.color.font_primary'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.enabledFirst })
            .selectedColor(appState.accentColor)
            .onChange((isOn: boolean) => {
              this.enabledFirst = isOn;
              appConfig.setPluginEnabledFirst(isOn);
              // 全局状态驱动「插件」页与「插件设置」页两个列表同时重排
              appState.pluginEnabledFirst = isOn;
            })
        }
        .width('100%')
        .height(52)
      }
      .width('100%')
      .borderRadius(16)
      .padding({ left: 12, right: 12 })
      .backgroundColor(cardBgColor())
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12 + sheetTopAvoidVp(), bottom: 48 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 编辑订阅源半模态（本地文件仅可修改名称） */
  @Builder
  EditSheetBuilder() {
    Column() {
      Text('编辑订阅源')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .margin({ top: 4, bottom: 16 })
      TextInput({ text: this.editName, placeholder: '订阅源名称' })
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
        .placeholderColor($r('sys.color.font_tertiary'))
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .borderRadius(12)
        .onChange((v: string) => {
          this.editName = v;
        })
      if (!PluginSettingPage.isLocalSource(this.editSourceUrl)) {
        TextInput({ text: this.editUrlInput, placeholder: '订阅源 URL（.js 或 .json）' })
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontColor($r('sys.color.font_primary'))
          .placeholderColor($r('sys.color.font_tertiary'))
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .borderRadius(12)
          .margin({ top: 12 })
          .onChange((v: string) => {
            this.editUrlInput = v;
          })
      } else {
        Text('本地文件导入的订阅源仅支持修改名称')
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
          .width('100%')
          .margin({ top: 10 })
      }
      Button('保存')
        .width('100%')
        .height(42)
        .fontSize(15)
        .margin({ top: 20 })
        .backgroundColor(appState.accentColor)
        .onClick(() => {
          this.confirmEditSource();
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12 + sheetTopAvoidVp(), bottom: 32 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 详情-操作分组行（数据驱动） */
  private detailActionRows(): SubDetailRow[] {
    return [
      { icon: $r('sys.symbol.arrow_clockwise'), title: '更新订阅源',
        onClick: (): void => { this.updateFromSheet(); } },
      { icon: $r('sys.symbol.square_and_pencil'), title: '重命名',
        onClick: (): void => { this.startRename(); } },
      { icon: $r('sys.symbol.share'),
        title: PluginSettingPage.isLocalSource(this.detailUrl) ? '分享源文件' : '分享源地址',
        trailingUrl: PluginSettingPage.isLocalSource(this.detailUrl) ?
          PluginSettingPage.sourceTitle(this.detailUrl) : this.detailUrl,
        onClick: (): void => { this.shareDetailUrl(); } },
      { icon: $r('sys.symbol.square_and_arrow_down'), title: '导出订阅源',
        onClick: (): void => { this.exportDetailFile(); } },
      { icon: $r('sys.symbol.trash'), title: '删除订阅源',
        onClick: (): void => { this.removeDetailSource(); } }
    ];
  }

  @Builder
  DetailActionRowItem(row: SubDetailRow) {
    Row({ space: 12 }) {
      Text(row.title)
        .fontSize(15)
        .fontColor($r('sys.color.font_primary'))
        .layoutWeight(1)
      if (row.trailingUrl !== undefined && row.trailingUrl.length > 0) {
        Text(row.trailingUrl)
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '45%' })
      }
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .onClick(() => {
      row.onClick();
    })
  }

  /** 订阅源详情半模态（UI 参考插件详情） */
  @Builder
  DetailSheetBuilder() {
    Column() {
      // 头部：源文件名 + 完整 URL
      Text(PluginSettingPage.sourceTitle(this.detailUrl))
        .fontSize(19)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .margin({ top: 4 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(PluginSettingPage.isLocalSource(this.detailUrl) ? '本地文件' : this.detailUrl)
        .fontSize(12)
        .fontColor($r('sys.color.font_tertiary'))
        .width('100%')
        .margin({ top: 4, bottom: 12 })
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      // 操作分组：更新 / 重命名 / 分享 / 导出 / 删除（卡片内以分割线隔开）
      Text('操作')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_secondary'))
        .width('100%')
        .margin({ top: 8, bottom: 6 })
      Column() {
        ForEach(this.detailActionRows(), (row: SubDetailRow, index: number) => {
          if (index > 0) {
            Divider()
              .DividerStyle()
          }
          this.DetailActionRowItem(row)
        }, (row: SubDetailRow, index: number) => row.title + '_' + index.toString())
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(cardBgColor())
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12 + sheetTopAvoidVp(), bottom: 32 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 网络导入：订阅源 URL 输入 */
  @Builder
  ImportSheetBuilder() {
    Column() {
      Text('网络导入订阅源')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .margin({ top: 4, bottom: 16 })
      TextInput({ text: this.importUrl, placeholder: '订阅源 URL（.js 或 .json）' })
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
        .placeholderColor($r('sys.color.font_tertiary'))
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .borderRadius(12)
        .onChange((v: string) => {
          this.importUrl = v;
        })
      TextInput({ text: this.importName, placeholder: '名称（可选，默认取文件名）' })
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontColor($r('sys.color.font_primary'))
        .placeholderColor($r('sys.color.font_tertiary'))
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        .borderRadius(12)
        .margin({ top: 12 })
        .onChange((v: string) => {
          this.importName = v;
        })
        .onSubmit((_enterKey: EnterKeyType) => {
          this.confirmImportUrl();
        })
      Button('添加')
        .width('100%')
        .height(42)
        .fontSize(15)
        .margin({ top: 20 })
        .backgroundColor(appState.accentColor)
        .onClick(() => {
          this.confirmImportUrl();
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12 + sheetTopAvoidVp(), bottom: 32 })
    .alignItems(HorizontalAlign.Start)
  }
}

@Extend(Divider)
function DividerStyle(){
  .color($r('sys.color.comp_divider'))
  .margin({ left: 48, right: 12 })
}
