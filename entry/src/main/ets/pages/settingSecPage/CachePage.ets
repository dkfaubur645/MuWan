import { CommonNav, ScrollToTopYOffset, titleBarOf } from '../../view/CommonNav';
import { appState, cardBgColor } from '../../entryability/AppState';
import { appConfig, ConfigKeys } from '../../core/AppConfig';
import { ContextHolder } from '../../common/ContextHolder';
import { PathConst } from '../../common/PathConst';
import { FileUtils } from '../../utils/FileUtils';
import { BarScrollHelper, IsApiVersion_24 } from '../../utils/BarScrollHelper';
import { DialogManager } from '../../utils/DialogUtils';
import { ArtworkCache } from '../../utils/ArtworkCache';
import { DataReset } from '../../core/DataReset';
import { Delay } from '../../utils/Delay';
import { showUiToast, thickImmersiveMaterial } from '../../utils/UiUtils';
import { MenuOptionEntry, OptionsMenuBuilder } from '../../view/OptionsMenu';
import { WebDav } from '../../core/WebDav';
import { Backup } from '../../core/Backup';
import { ResumeMode } from '../../common/Consts';

/**
 * 缓存与数据页面：三区自上而下 —— WebDAV 备份（配置 + 四个操作块合并） / 缓存管理 / 应用数据
 * 从设置页「缓存与数据」条目进入；条目行 UI 同关于页
 */
@ComponentV2
export struct CachePage {
  scroller: Scroller = new Scroller();
  @Local musicCacheSize: number = 0;
  @Local imageSize: number = 0;
  @Local lyricSize: number = 0;
  /** 音乐缓存上限展示文本（值 + 单位，设置成功后刷新） */
  @Local maxCacheLimitText: string = '';
  /** 缓存上限菜单手动弹出开关 */
  @Local showCacheLimitMenu: boolean = false;
  /** WebDAV 服务器地址 */
  @Local webdavUrl: string = appConfig.getWebdavUrl();
  /** WebDAV 用户名 */
  @Local webdavUsername: string = appConfig.getWebdavUsername();
  /** WebDAV 密码 */
  @Local webdavPassword: string = appConfig.getWebdavPassword();
  /** WebDAV 文件夹路径 */
  @Local webdavPath: string = appConfig.getWebdavPath();
  /** 退出应用前自动备份开关 */
  @Local webdavAutoBackupOnExit: boolean = appConfig.getWebdavAutoBackupOnExit();
  /** WebDAV 操作进行中标记（测试/备份/恢复互斥） */
  @Local webdavWorking: boolean = false;
  /** 缓存上限候选值（对齐 RN 版 MusicFree 预设选项） */
  private static readonly CACHE_LIMIT_VALUES: Array<number> = [
    256 * 1024 * 1024,
    512 * 1024 * 1024,
    1024 * 1024 * 1024,
    2 * 1024 * 1024 * 1024,
    4 * 1024 * 1024 * 1024,
    8 * 1024 * 1024 * 1024
  ];

  aboutToAppear(): void {
    this.refreshSizes();
    this.maxCacheLimitText = CachePage.formatLimit(appConfig.getMaxCacheSize());
  }

  private showToast(message: string): void {
    showUiToast(this.getUIContext(), message);
  }

  /** 重新统计各缓存目录大小 */
  private refreshSizes(): void {
    this.musicCacheSize = FileUtils.getFolderSize(PathConst.musicCachePath);
    this.imageSize = FileUtils.getFolderSize(PathConst.artworkCachePath);
    this.lyricSize = FileUtils.getFolderSize(PathConst.lrcCachePath);
  }

  /** 字节数格式化（对齐 RN sizeFormatter） */
  private static formatSize(bytes: number): string {
    if (bytes <= 0) {
      return '0B';
    }
    const k = 1024;
    const sizes: Array<string> = ['B', 'KB', 'MB', 'GB', 'TB'];
    const i = Math.min(Math.floor(Math.log(bytes) / Math.log(k)), sizes.length - 1);
    return (bytes / Math.pow(k, i)).toFixed(1) + sizes[i];
  }

  /** 清空目录内容并重建（目录不存在时仅重建） */
  private clearCacheDir(dir: string): void {
    FileUtils.removeDir(dir);
    FileUtils.checkAndCreateDir(dir);
  }

  /** 缓存上限格式化：整数 + 单位（如 512MB / 2GB） */
  private static formatLimit(bytes: number): string {
    const MB = 1024 * 1024;
    const GB = MB * 1024;
    if (bytes >= GB && bytes % GB === 0) {
      return (bytes / GB).toString() + 'GB';
    }
    return Math.round(bytes / MB).toString() + 'MB';
  }

  /** 菜单弹出位置：智感握姿开启且左手握持 → 左下（拇指可达），否则条目右下 */
  private menuPlacement(): Placement {
    return appConfig.getSmartReachEnabled() && appState.holdingHand === 'left'
      ? Placement.BottomLeft : Placement.BottomRight;
  }

  /** 缓存上限菜单选项 */
  private cacheLimitEntries(): Array<MenuOptionEntry> {
    const cur = appConfig.getMaxCacheSize();
    const entries: Array<MenuOptionEntry> = [];
    for (const bytes of CachePage.CACHE_LIMIT_VALUES) {
      entries.push(new MenuOptionEntry(bytes.toString(), CachePage.formatLimit(bytes), bytes === cur));
    }
    return entries;
  }

  /** 选中缓存上限 */
  private applyCacheLimit(value: string): void {
    const bytes = parseInt(value, 10);
    if (Number.isFinite(bytes) && bytes > 0) {
      appConfig.setConfig(ConfigKeys.MAX_CACHE_SIZE, bytes);
      this.maxCacheLimitText = CachePage.formatLimit(bytes);
    }
  }

  /** 缓存上限菜单 */
  @Builder
  private cacheLimitMenu(): void {
    OptionsMenuBuilder(this.cacheLimitEntries(), (value: string): void => {
      this.applyCacheLimit(value);
    }, (): void => {
      this.showCacheLimitMenu = true;
    })
  }

  /** 清除确认弹窗（对齐 RN 的 SimpleDialog 确认流程） */
  private confirmClear(message: string, onConfirm: () => void): void {
    DialogManager.ClearCache(message, onConfirm);
  }

  /** 清空所有数据：弹窗确认后清空全部应用数据并重启应用（内存态已不可信，重启拉起全新状态） */
  private doClearAll(): void {
    DialogManager.ConfirmClearData(
      '将清空歌单、插件、设置、订阅源、播放历史与全部缓存，此操作不可恢复；已下载的音乐文件不会被删除。确定继续吗？',
      (): void => {
        DataReset.clearAll();
        this.showToast('已清空所有数据，应用即将重启');
        Delay.wait(2000).then((): void => {
          this.restartApp();
        });
      }
    );
  }

  /**
   * 重启应用；restartApp 失败（如未获焦）时退化为退出应用
   * restartApp 不触发 onDestroy：清空后若走退出自动备份会把空数据覆盖云端 WebDAV 备份，此路径天然规避
   */
  private restartApp(): void {
    const context = ContextHolder.get();
    try {
      context.getApplicationContext().restartApp({
        bundleName: context.abilityInfo.bundleName,
        abilityName: context.abilityInfo.name
      });
    } catch (_e) {
      context.terminateSelf().catch((_e2: Object): void => {
      });
    }
  }

  // ======================== WebDAV ========================

  /** 保存 WebDAV 配置（服务器地址 / 用户名 / 密码 / 文件夹路径） */
  private saveWebdavConfig(): void {
    appConfig.setConfig(ConfigKeys.WEBDAV_URL, this.webdavUrl.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_USERNAME, this.webdavUsername.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_PASSWORD, this.webdavPassword.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_PATH, this.webdavPath.trim());
    this.showToast('配置已保存');
  }

  /** 测试 WebDAV 连接（OPTIONS 探测） */
  private testWebdav(): void {
    if (this.webdavWorking) {
      return;
    }
    // 先落盘当前输入再测试，避免未保存导致测试用旧配置
    this.saveWebdavConfigSilent();
    if (!WebDav.isConfigured()) {
      this.showToast('请先填写 WebDAV 服务器地址');
      return;
    }
    this.webdavWorking = true;
    this.showToast('正在测试连接…');
    WebDav.testConnection().then((ok: boolean): void => {
      this.webdavWorking = false;
      this.showToast(ok ? '连接成功' : '连接失败，请检查地址与账号');
    });
  }

  /** 静默落盘 WebDAV 配置（测试连接前调用，不弹提示） */
  private saveWebdavConfigSilent(): void {
    appConfig.setConfig(ConfigKeys.WEBDAV_URL, this.webdavUrl.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_USERNAME, this.webdavUsername.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_PASSWORD, this.webdavPassword.trim());
    appConfig.setConfig(ConfigKeys.WEBDAV_PATH, this.webdavPath.trim());
  }

  /** 上传备份：先保存配置再备份到 WebDAV */
  private doWebdavBackup(): void {
    if (this.webdavWorking) {
      return;
    }
    this.saveWebdavConfigSilent();
    if (!WebDav.isConfigured()) {
      this.showToast('请先填写 WebDAV 服务器地址');
      return;
    }
    this.webdavWorking = true;
    this.showToast('正在备份到 WebDAV…');
    WebDav.backup().then((ok: boolean): void => {
      this.webdavWorking = false;
      this.showToast(ok ? '备份成功' : '备份失败，请检查地址与账号');
    });
  }

  /** 恢复备份：先保存配置再从 WebDAV 拉取备份文件（固定名，兼容旧版 Sumy/MusicFree 文件名）并恢复 */
  private doWebdavRestore(): void {
    if (this.webdavWorking) {
      return;
    }
    this.saveWebdavConfigSilent();
    if (!WebDav.isConfigured()) {
      this.showToast('请先填写 WebDAV 服务器地址');
      return;
    }
    this.webdavWorking = true;
    this.showToast('正在从 WebDAV 恢复…');
    WebDav.restore().then((result): void => {
      if (result.notFound) {
        this.webdavWorking = false;
        this.showToast('云端没有备份文件，请先上传备份');
        return;
      }
      if (!result.ok) {
        this.webdavWorking = false;
        this.showToast('恢复失败，请检查地址与账号');
        return;
      }
      Backup.resume(result.data, ResumeMode.Append).then((sheetCount: number): void => {
        this.webdavWorking = false;
        this.showToast(sheetCount > 0 ? '恢复成功' : '恢复完成，但备份中没有歌单数据');
      }).catch((e: Object): void => {
        this.webdavWorking = false;
        this.showToast('恢复失败：' + (e instanceof Error ? e.message : '备份文件格式无效'));
      });
    });
  }

  build() {
    CommonNav({
      titleBarOp: titleBarOf('缓存与数据'),
      scroller: this.scroller,
      doubleTapToTop: true,
      scrollToTopYOffset: ScrollToTopYOffset()
    }) {
      Stack({ alignContent: Alignment.Top }) {
        List({ scroller: this.scroller, space: 12 }) {

          // 小标题：WebDAV 备份
          ListItem() {
            Text('WebDAV 备份')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')
          }

          ListItem() {
            Column() {
              // 服务器地址（智感握姿左手：输入框镜像到行首，标签镜像到行尾右对齐）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  TextInput({ text: this.webdavUrl, placeholder: 'https://dav.example.com/dav/' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavUrl = value;
                    })
                }
                Text('服务器地址')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .width(80)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  TextInput({ text: this.webdavUrl, placeholder: 'https://dav.example.com/dav/' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavUrl = value;
                    })
                }
              }
              .width('100%')
              .height(52)

              Divider()
                .DividerStyleConfig()

              // 用户名（智感握姿左手：输入框镜像到行首，标签镜像到行尾右对齐）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  TextInput({ text: this.webdavUsername, placeholder: '可选' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavUsername = value;
                    })
                }
                Text('用户名')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .width(80)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  TextInput({ text: this.webdavUsername, placeholder: '可选' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavUsername = value;
                    })
                }
              }
              .width('100%')
              .height(52)

              Divider()
                .DividerStyleConfig()

              // 文件夹密码（智感握姿左手：输入框镜像到行首，标签镜像到行尾右对齐）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  TextInput({ text: this.webdavPassword, placeholder: '可选' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .type(InputType.Password)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavPassword = value;
                    })
                }
                Text('文件夹密码')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .width(80)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  TextInput({ text: this.webdavPassword, placeholder: '可选' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .type(InputType.Password)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavPassword = value;
                    })
                }
              }
              .width('100%')
              .height(52)

              Divider()
                .DividerStyleConfig()

              // 文件夹路径（智感握姿左手：输入框镜像到行首，标签镜像到行尾右对齐）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  TextInput({ text: this.webdavPath, placeholder: '可选，如 /backups' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavPath = value;
                    })
                }
                Text('文件夹路径')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .width(80)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  TextInput({ text: this.webdavPath, placeholder: '可选，如 /backups' })
                    .layoutWeight(1)
                    .fontSize(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onChange((value: string) => {
                      this.webdavPath = value;
                    })
                }
              }
              .width('100%')
              .height(52)

              Divider()
                .DividerStyle()

              // 退出时自动备份（智感握姿左手：开关镜像到行首，文本右对齐，图标镜像到行尾）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  Toggle({ type: ToggleType.Switch, isOn: this.webdavAutoBackupOnExit })
                    .selectedColor(appState.accentColor)
                    .onChange((isOn: boolean) => {
                      this.webdavAutoBackupOnExit = isOn;
                      appConfig.setConfig(ConfigKeys.WEBDAV_AUTO_BACKUP_ON_EXIT, isOn);
                    })
                }
                Text('退出时自动备份')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  Toggle({ type: ToggleType.Switch, isOn: this.webdavAutoBackupOnExit })
                    .selectedColor(appState.accentColor)
                    .onChange((isOn: boolean) => {
                      this.webdavAutoBackupOnExit = isOn;
                      appConfig.setConfig(ConfigKeys.WEBDAV_AUTO_BACKUP_ON_EXIT, isOn);
                    })
                }
              }
              .width('100%')
              .height(52)
            }
            .width('100%')
          }
          .ListItemStyle()

          // WebDAV 操作：2×2 网格，四个操作各占一张独立卡片
          ListItem() {
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                // 测试连接
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.link'))
                    .fontSize(18)
                    .fontColor([$r('sys.color.icon_secondary')])
                  Text('测试连接')
                    .fontSize(14)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(52)
                .justifyContent(FlexAlign.Center)
                .borderRadius(16)
                .backgroundColor(cardBgColor())
                .onClick(() => {
                  this.testWebdav();
                })

                // 保存配置
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(18)
                    .fontColor([$r('sys.color.icon_secondary')])
                  Text('保存配置')
                    .fontSize(14)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(52)
                .justifyContent(FlexAlign.Center)
                .borderRadius(16)
                .backgroundColor(cardBgColor())
                .onClick(() => {
                  this.saveWebdavConfig();
                })
              }
              .width('100%')

              Row({ space: 12 }) {
                // 上传备份
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_up_circle'))
                    .fontSize(18)
                    .fontColor([Color.White])
                  Text('上传备份')
                    .fontSize(14)
                    .fontColor(Color.White)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(52)
                .justifyContent(FlexAlign.Center)
                .borderRadius(16)
                .backgroundColor(appState.accentColor)
                .onClick(() => {
                  this.doWebdavBackup();
                })

                // 恢复备份
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                    .fontSize(18)
                    .fontColor([$r('sys.color.icon_secondary')])
                  Text('恢复备份')
                    .fontSize(14)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(52)
                .justifyContent(FlexAlign.Center)
                .borderRadius(16)
                .backgroundColor(cardBgColor())
                .onClick(() => {
                  this.doWebdavRestore();
                })
              }
              .width('100%')
            }
            .width('100%')
          }

          // 小标题：缓存管理
          ListItem() {
            Text('缓存管理')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')
          }

          ListItem() {
            Column() {
              // 音乐缓存上限（智感握姿左手：值+chevron 镜像到行首，文本右对齐，图标镜像到行尾）
              Row({ space: 12 }) {
                if (appState.holdingHand === 'left') {
                  Text(this.maxCacheLimitText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
                Text('音乐缓存上限')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                  .textAlign(appState.holdingHand === 'left' ? TextAlign.End : TextAlign.Start)
                if (appState.holdingHand !== 'left') {
                  Text(this.maxCacheLimitText)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('sys.color.icon_tertiary')])
                }
              }
              .width('100%')
              .height(52)
              .onClick(() => {
                this.showCacheLimitMenu = true;
              })
              .bindMenu(this.showCacheLimitMenu, this.cacheLimitMenu, {
                placement: this.menuPlacement(),
                systemMaterial: thickImmersiveMaterial(),
                onDisappear: (): void => {
                  this.showCacheLimitMenu = false;
                }
              })

              Divider()
                .DividerStyle()

              // 清除音乐缓存
              Row({ space: 12 }) {
                Text('清除音乐缓存')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Text(CachePage.formatSize(this.musicCacheSize))
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .height(52)
              .onClick(() => {
                this.confirmClear('确定清除音乐缓存吗？', (): void => {
                  this.clearCacheDir(PathConst.musicCachePath);
                  this.showToast('已清除音乐缓存');
                  this.refreshSizes();
                });
              })

              Divider()
                .DividerStyle()

              // 清除图片缓存
              Row({ space: 12 }) {
                Text('清除图片缓存')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Text(CachePage.formatSize(this.imageSize))
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .height(52)
              .onClick(() => {
                this.confirmClear('确定清除图片缓存吗？', (): void => {
                  this.clearCacheDir(PathConst.artworkCachePath);
                  ArtworkCache.reset();
                  this.showToast('已清除图片缓存');
                  this.refreshSizes();
                });
              })

              Divider()
                .DividerStyle()

              // 清除歌词缓存
              Row({ space: 12 }) {
                Text('清除歌词缓存')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Text(CachePage.formatSize(this.lyricSize))
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .height(52)
              .onClick(() => {
                this.confirmClear('确定清除歌词缓存吗？', (): void => {
                  this.clearCacheDir(PathConst.lrcCachePath);
                  this.showToast('已清除歌词缓存');
                  this.refreshSizes();
                });
              })

              Divider()
                .DividerStyle()

              // 清除全部缓存
              Row({ space: 12 }) {
                Text('清除全部缓存')
                  .fontSize(15)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Text(CachePage.formatSize(this.musicCacheSize + this.imageSize + this.lyricSize))
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .height(52)
              .onClick(() => {
                this.confirmClear('确定清除全部缓存吗？将删除音乐、图片、歌词缓存。', (): void => {
                  this.clearCacheDir(PathConst.musicCachePath);
                  this.clearCacheDir(PathConst.artworkCachePath);
                  ArtworkCache.reset();
                  this.clearCacheDir(PathConst.lrcCachePath);
                  this.showToast('已清除全部缓存');
                  this.refreshSizes();
                });
              })
            }
            .width('100%')
          }
          .ListItemStyle()

          // 小标题：应用数据
          ListItem() {
            Text('应用数据')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')
          }

          // 清空所有数据（独立卡片，红色条目）
          ListItem() {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('清空所有数据')
                  .fontSize(15)
                  .fontColor(Color.Red)
                Text('清空歌单、插件、设置、订阅源、播放历史与缓存，不可恢复；下载的音乐文件保留')
                  .fontSize(11)
                  .fontColor($r('sys.color.font_tertiary'))
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(14)
                .fontColor([$r('sys.color.icon_tertiary')])
            }
            .width('100%')
            .height(60)
            .onClick(() => {
              this.doClearAll();
            })
          }
          .ListItemStyle()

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
  .margin({ left: 0, right: 4 })
}

@Extend(Divider)
function DividerStyleConfig() {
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
