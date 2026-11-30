import { asset } from '@kit.AssetStoreKit';
import { SavedLogin, SchoolFailure, SchoolSession } from '../models/TimetableModels';
import { utf8Decode, utf8Encode } from './SchoolProtocol';

const VAULT_ALIAS: string = 'com.aust.hm.shike.login.v1';

interface VaultPayload {
  account: string;
  password: string;
  token: string;
  secret: string;
  identity: string;
}

export class LoginVault {
  public async save(login: SavedLogin): Promise<void> {
    const payload: VaultPayload = {
      account: login.account,
      password: login.password,
      token: login.session.token,
      secret: login.session.secret,
      identity: login.session.identity
    };
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, utf8Encode(VAULT_ALIAS));
    attr.set(asset.Tag.SECRET, utf8Encode(JSON.stringify(payload)));
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attr);
    } catch (err) {
      throw new SchoolFailure('无法安全保存登录凭据。', `AssetStore 写入失败：${String(err)}`);
    }
  }

  public async load(): Promise<SavedLogin | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(VAULT_ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const result: Array<asset.AssetMap> = await asset.query(query);
      if (result.length === 0) {
        return null;
      }
      const secretVal: asset.Value | undefined = result[0].get(asset.Tag.SECRET);
      if (!(secretVal instanceof Uint8Array)) {
        return null;
      }
      const jsonStr: string = utf8Decode(secretVal);
      const parsed: VaultPayload = JSON.parse(jsonStr) as VaultPayload;
      if (!parsed.account || !parsed.password || !parsed.token || !parsed.secret) {
        return null;
      }
      const session: SchoolSession = {
        token: parsed.token,
        secret: parsed.secret,
        identity: parsed.identity || '0'
      };
      const login: SavedLogin = {
        account: parsed.account,
        password: parsed.password,
        session: session
      };
      return login;
    } catch (err) {
      const msg: string = String(err);
      if (msg.indexOf('24000002') >= 0 || msg.indexOf('not found') >= 0) {
        return null;
      }
      console.warn('LoginVault load warning: ' + msg);
      return null;
    }
  }

  public async clear(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(VAULT_ALIAS));
    try {
      await asset.remove(query);
    } catch (err) {
      const msg: string = String(err);
      if (msg.indexOf('24000002') < 0) {
        console.warn('LoginVault clear warning: ' + msg);
      }
    }
  }
}
