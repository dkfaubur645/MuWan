import { BackupExtensionAbility } from '@kit.CoreFileKit';
import fs from '@ohos.file.fs';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 备份恢复扩展能力（与应用数据备份/恢复相关，与后台播放无关）
 * 在 module.json5 extensionAbilities 中以 type: "backup" 声明，
 * 并通过 ohos.extension.backup 元数据指向 backup_config.json
 *
 * 「伪备份恢复」：应用数据（音源脚本、歌单、听歌统计）体量大，不适合交给系统云备份，
 * 真正的数据放在 WebDAV 上。系统备份恢复（同账号换机 / 重装后回推数据）只用来
 * 触发一次 WebDAV 恢复——onRestore 落一个标记文件，下次启动由 Bootstrap 读到标记后
 * 自动拉取 WebDAV 备份并恢复，恢复完成即删除标记。
 */
/** 待从 WebDAV 恢复的标记文件名（位于沙箱 files/data 目录） */
const PENDING_RESTORE_FLAG: string = 'pending_webdav_restore.flag';

export default class EntryBackupAbility extends BackupExtensionAbility {
  onBackup(): void {
    // 系统备份有意留空：数据以 WebDAV 为准，不向云端重复上传
  }

  onRestore(): void {
    EntryBackupAbility.markPendingRestore(this.context.filesDir);
  }

  /** 落标记（失败静默：仅影响自动恢复，用户仍可在设置中手动恢复） */
  private static markPendingRestore(filesDir: string): void {
    try {
      const dir = filesDir + '/data';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const path = dir + '/' + PENDING_RESTORE_FLAG;
      const file = fs.openSync(path,
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.closeSync(file);
      hilog.info(0x0000, 'EntryBackupAbility', '系统恢复回调：已标记下次启动自动从 WebDAV 恢复');
    } catch (e) {
      hilog.error(0x0000, 'EntryBackupAbility', '写入自动恢复标记失败: %{public}s',
        e instanceof Error ? e.message : String(e));
    }
  }
}
