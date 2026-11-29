import { appConfig } from '../core/AppConfig';

/**
 * 听歌等级（参考 Sumy ListeningLevelManager / LevelConfig）：
 * LV1-LV8 八区段阈值表按累计听歌分钟数定位；累计时长来自播放中的实际时长累加。
 */

export const MAX_LEVEL: number = 8;
export const TOTAL_MAX_MINUTES: number = 160000;

/** 八区段颜色（LV1-LV8，由浅到深） */
export const LEVEL_COLORS: Array<string> = [
  '#7BCDEF',
  '#8BD29B',
  '#CCCCFF',
  '#FFFF99',
  '#FEBB8B',
  '#FFCC33',
  '#EE672A',
  '#FF0000'
];

/** 八区段色均为浅/中亮度，徽章文字统一用黑色保证对比度 */
export const LEVEL_TEXT_COLOR: string = '#000000';

/** 各级升级所需分钟数：边界 0/1000/3000/8000/20000/45000/80000/120000/160000 */
export const LEVEL_NEED_MINUTES: Array<number> = [1000, 2000, 5000, 12000, 25000, 35000, 40000, 40000];

/** 等级明示表的单行数据 */
export interface LevelRangeInfo {
  level: number;
  color: string;
  needMinutes: number;
  rangeStart: number;
  rangeEnd: number;
}

/** 当前等级与进度 */
export interface LevelInfo {
  level: number;
  current: number;
  need: number;
  totalSeconds: number;
  percent: number;
}

export function getLevelColor(level: number): string {
  const clamped = Math.max(1, Math.min(MAX_LEVEL, Math.floor(level)));
  return LEVEL_COLORS[clamped - 1];
}

export function getNeedForLevel(level: number): number {
  const clamped = Math.max(1, Math.min(MAX_LEVEL, Math.floor(level)));
  return LEVEL_NEED_MINUTES[clamped - 1];
}

/** 生成全部 8 级数据：rangeStart-rangeEnd 为累计听歌时长区间（分钟） */
export function buildLevelTable(): Array<LevelRangeInfo> {
  const rows: Array<LevelRangeInfo> = [];
  let cumulative: number = 0;
  for (let i: number = 1; i <= MAX_LEVEL; i++) {
    const need = getNeedForLevel(i);
    rows.push({
      level: i,
      color: getLevelColor(i),
      needMinutes: need,
      rangeStart: cumulative,
      rangeEnd: Math.min(cumulative + need, TOTAL_MAX_MINUTES)
    });
    cumulative += need;
  }
  return rows;
}

/** 播放中每 30s 落盘一次累计时长（避免频繁写 preferences） */
const SESSION_SAVE_INTERVAL_MS: number = 30000;

/**
 * 听歌时长统计：播放态开始计时，暂停/停止时结算；累计秒数持久化到 appConfig
 */
export class ListeningLevelManager {
  private static instance: ListeningLevelManager | null = null;
  private totalSeconds: number = 0;
  private signature: string = '';
  private sessionStart: number = 0;
  private saveTimer: number = -1;
  private initialized: boolean = false;

  static getInstance(): ListeningLevelManager {
    if (ListeningLevelManager.instance === null) {
      ListeningLevelManager.instance = new ListeningLevelManager();
    }
    return ListeningLevelManager.instance;
  }

  /** 读取持久化数据（幂等） */
  init(): void {
    if (this.initialized) {
      return;
    }
    this.totalSeconds = appConfig.getListenTotalSeconds();
    this.signature = appConfig.getUserSignature();
    this.initialized = true;
  }

  getTotalSeconds(): number {
    this.init();
    return this.totalSeconds;
  }

  /** 恢复备份后重新读取持久化数据（内存缓存失效时使用） */
  reload(): void {
    this.stopSaveTimer();
    this.sessionStart = 0;
    this.initialized = false;
    this.init();
  }

  getSignature(): string {
    this.init();
    return this.signature;
  }

  setSignature(value: string): void {
    this.init();
    this.signature = value;
    appConfig.setUserSignature(value);
  }

  /** 开始计时（播放态） */
  startSession(): void {
    this.init();
    if (this.sessionStart > 0) {
      return;
    }
    this.sessionStart = Date.now();
    this.startSaveTimer();
  }

  /** 结束计时并结算本次时长（非播放态） */
  endSession(): void {
    this.init();
    this.stopSaveTimer();
    if (this.sessionStart <= 0) {
      return;
    }
    const elapsed = Math.floor((Date.now() - this.sessionStart) / 1000);
    this.sessionStart = 0;
    this.addSeconds(elapsed);
  }

  private startSaveTimer(): void {
    this.stopSaveTimer();
    this.saveTimer = setInterval((): void => {
      if (this.sessionStart <= 0) {
        this.stopSaveTimer();
        return;
      }
      const elapsed = Math.floor((Date.now() - this.sessionStart) / 1000);
      this.sessionStart = Date.now();
      this.addSeconds(elapsed);
    }, SESSION_SAVE_INTERVAL_MS);
  }

  private stopSaveTimer(): void {
    if (this.saveTimer >= 0) {
      clearInterval(this.saveTimer);
      this.saveTimer = -1;
    }
  }

  private addSeconds(seconds: number): void {
    if (seconds <= 0) {
      return;
    }
    this.totalSeconds += seconds;
    appConfig.setListenTotalSeconds(this.totalSeconds);
  }

  /** 累计分钟数对应的等级与进度 */
  getLevelInfo(): LevelInfo {
    this.init();
    const totalMinutes: number = Math.floor(this.totalSeconds / 60);
    let currentLevel: number = MAX_LEVEL;
    let accumulated: number = 0;
    for (let i: number = 1; i < MAX_LEVEL; i++) {
      const levelNeed = getNeedForLevel(i);
      if (totalMinutes < accumulated + levelNeed) {
        currentLevel = i;
        break;
      }
      accumulated += levelNeed;
    }
    const need: number = getNeedForLevel(currentLevel);
    const current: number = Math.min(totalMinutes - accumulated, need);
    const percent = need > 0 ? Math.min(100, Math.floor((current / need) * 100)) : 100;
    const result: LevelInfo = {
      level: currentLevel,
      current: current,
      need: need,
      totalSeconds: this.totalSeconds,
      percent: percent
    };
    return result;
  }
}

export const listeningLevel: ListeningLevelManager = ListeningLevelManager.getInstance();
