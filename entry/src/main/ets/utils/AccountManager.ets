import { authentication } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { appConfig } from '../core/AppConfig';

export interface AccountUserInfo {
  displayName: string;
  avatarUri: string;
  unionId: string;
  loginTime: number;
}

export interface AccountLoginResult {
  success: boolean;
  userInfo?: AccountUserInfo;
  error?: string;
}

const ERROR_CODE_HUAWEI_ID_NOT_LOGGED_IN = 1001502002;
const ERROR_CODE_NETWORK_ERROR = 1001502005;
const ERROR_CODE_USER_CANCEL = 1001502010;
const ERROR_CODE_SYSTEM_SERVICE = 1001502001;
const ERROR_CODE_REQUEST_REFUSE = 1001502014;
const ERROR_CODE_FINGERPRINT_MISMATCH = 1001500001;
const ERROR_CODE_INVALID_CLIENT_ID = 1001502003;

/** 华为账号登录管理（纯客户端 authentication 授权，获取头像与昵称） */
export class AccountManager {
  /** 拉起华为账号授权，成功后写入头像昵称等用户信息 */
  static async login(context: common.Context): Promise<AccountLoginResult> {
    try {
      const provider = new authentication.HuaweiIDProvider();
      const authRequest = provider.createAuthorizationWithHuaweiIDRequest();
      // 获取头像昵称需要 openid + profile scope
      authRequest.scopes = ['openid', 'profile'];
      // 用户未登录或未授权时拉起登录/授权页
      authRequest.forceAuthorization = true;
      // 防跨站攻击
      authRequest.state = util.generateRandomUUID();

      const controller = new authentication.AuthenticationController(context);
      const data = await controller.executeRequest(authRequest) as authentication.AuthorizationWithHuaweiIDResponse;

      if (authRequest.state && data.state && authRequest.state !== data.state) {
        return { success: false, error: '安全校验失败，请重试' };
      }

      const credential = data.data;
      if (!credential) {
        return { success: false, error: '未获取到用户信息' };
      }

      const userInfo: AccountUserInfo = {
        displayName: credential.nickName || '华为用户',
        avatarUri: credential.avatarUri || '',
        // 纯客户端无法获取 unionId，暂存 authorizationCode 作为本地标识
        unionId: credential.authorizationCode || '',
        loginTime: Date.now()
      };
      AccountManager.saveUserInfo(userInfo);
      return { success: true, userInfo };
    } catch (e) {
      const err = e as BusinessError;
      return { success: false, error: AccountManager.parseError(err) };
    }
  }

  private static parseError(err: BusinessError): string {
    if (err.code === ERROR_CODE_HUAWEI_ID_NOT_LOGGED_IN) {
      return '华为账号未登录，请先在系统设置中登录华为账号';
    } else if (err.code === ERROR_CODE_NETWORK_ERROR) {
      return '网络错误，请检查网络状态';
    } else if (err.code === ERROR_CODE_USER_CANCEL) {
      return '用户取消了授权';
    } else if (err.code === ERROR_CODE_SYSTEM_SERVICE) {
      return '系统服务异常，请稍后重试';
    } else if (err.code === ERROR_CODE_REQUEST_REFUSE) {
      return '请求过于频繁，请稍后重试';
    } else if (err.code === ERROR_CODE_FINGERPRINT_MISMATCH) {
      return '应用指纹证书验证失败，请在 AGC 配置签名指纹';
    } else if (err.code === ERROR_CODE_INVALID_CLIENT_ID) {
      return 'Client ID 无效，请检查 module.json5 配置';
    }
    return `登录失败: ${err.code} ${err.message}`;
  }

  /** 保存用户信息到配置 */
  static saveUserInfo(info: AccountUserInfo): void {
    appConfig.setAccountDisplayName(info.displayName);
    appConfig.setAccountAvatarUri(info.avatarUri);
    appConfig.setAccountUnionId(info.unionId);
    appConfig.setAccountLoginTime(info.loginTime);
  }

  /** 读取已保存的用户信息（未登录返回 null） */
  static loadSavedUserInfo(): AccountUserInfo | null {
    const displayName = appConfig.getAccountDisplayName();
    if (displayName.length === 0) {
      return null;
    }
    return {
      displayName: displayName,
      avatarUri: appConfig.getAccountAvatarUri(),
      unionId: appConfig.getAccountUnionId(),
      loginTime: appConfig.getAccountLoginTime()
    };
  }

  /** 是否已登录 */
  static isLoggedIn(): boolean {
    return appConfig.getAccountDisplayName().length > 0;
  }

  /** 退出登录：清除本地保存的用户信息 */
  static logout(): void {
    appConfig.setAccountDisplayName('');
    appConfig.setAccountAvatarUri('');
    appConfig.setAccountUnionId('');
    appConfig.setAccountLoginTime(0);
  }
}
