import { webview } from '@kit.ArkWeb';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';

export const SECOND_CLASS_URL: string = 'https://win.9xueqi.com/#/home';

class HarmonyScanProxy {
  private readonly trigger: () => void;

  constructor(trigger: () => void) {
    this.trigger = trigger;
  }

  public startScan(): void {
    this.trigger();
  }
}

const WX_SCAN_SHIM_JS: string = `
(function() {
  if (!window.__hmScanInit) {
    window.__hmScanInit = true;
    window.__hmScanCallback = null;
    window.__hmOnScanResult = function(text, err) {
      var cb = window.__hmScanCallback;
      window.__hmScanCallback = null;
      if (err) {
        if (cb && err === 'cancel' && typeof cb.cancel === 'function') {
          cb.cancel({ errMsg: 'scanQRCode:cancel' });
        } else if (cb && typeof cb.fail === 'function') {
          cb.fail({ errMsg: 'scanQRCode:fail ' + err });
        }
        return;
      }
      if (cb && typeof cb.success === 'function') {
        cb.success({ errMsg: 'scanQRCode:ok', resultStr: text });
        return;
      }
      var retInput = document.getElementById('returnValue');
      if (retInput) {
        retInput.value = text;
        retInput.click();
        return;
      }
      if (typeof text === 'string' && (text.indexOf('http://') === 0 || text.indexOf('https://') === 0)) {
        window.location.href = text;
      }
    };
  }

  function patchWx(target) {
    if (!target) return;
    target.config = function() {};
    target.ready = function(fn) {
      if (typeof fn === 'function') {
        setTimeout(function() { fn(); }, 10);
      }
    };
    target.error = function() {};
    target.hideOptionMenu = function() {};
    target.scanQRCode = function(opts) {
      window.__hmScanCallback = opts || {};
      if (window.HarmonyScanBridge && typeof window.HarmonyScanBridge.startScan === 'function') {
        window.HarmonyScanBridge.startScan();
      }
    };
  }

  if (!window.wx) {
    window.wx = {};
  }
  patchWx(window.wx);
  if (window.jWeixin) {
    patchWx(window.jWeixin);
  }
})();
`;

@Component
export struct SecondClassTabView {
  @Prop isDark: boolean = false;
  @Prop topSafeVp: number = 40;
  @StorageLink('windowWidthVp') windowWidthVp: number = 400;

  private readonly webController: webview.WebviewController = new webview.WebviewController();
  private readonly scanProxy: HarmonyScanProxy = new HarmonyScanProxy(() => {
    this.launchNativeScanner();
  });

  @State progress: number = 0;
  @State loading: boolean = true;
  @State problem: string = '';
  @State scanning: boolean = false;

  private palette(): AppPalette {
    return getAppPalette(this.isDark);
  }

  private getAbilityContext(): common.UIAbilityContext {
    const ctx: common.UIAbilityContext | undefined = AppStorage.get<common.UIAbilityContext>('appContext');
    if (ctx !== undefined) {
      return ctx;
    }
    return getContext(this) as common.UIAbilityContext;
  }

  private injectWxScanShim(): void {
    try {
      this.webController.runJavaScript(WX_SCAN_SHIM_JS);
    } catch (e) {
      console.warn('SecondClass shim inject warning: ' + String(e));
    }
  }

  private triggerPageScanOrNative(): void {
    // First ensure shim is patched, then click the page's own scan icon if present
    // so win.9xueqi.com's e.sCan() sets up its exact QR decryption & sign-in callback.
    const triggerJs: string = `
      (function() {
        var icon = document.querySelector('.home-icon');
        if (icon) {
          icon.click();
          return 'clicked_home_icon';
        }
        return 'no_home_icon';
      })();
    `;
    try {
      this.webController.runJavaScript(WX_SCAN_SHIM_JS);
      this.webController.runJavaScript(triggerJs).then((res: string) => {
        if (res.indexOf('clicked_home_icon') < 0) {
          this.launchNativeScanner();
        } else {
          setTimeout(() => {
            if (!this.scanning) {
              this.launchNativeScanner();
            }
          }, 300);
        }
      }).catch(() => {
        this.launchNativeScanner();
      });
    } catch (_e) {
      this.launchNativeScanner();
    }
  }

  private async launchNativeScanner(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(this.getAbilityContext(), options);
      const value: string = result.originalValue ?? '';
      if (value.length > 0) {
        const callbackJs: string = `window.__hmOnScanResult && window.__hmOnScanResult(${JSON.stringify(value)}, null);`;
        this.webController.runJavaScript(callbackJs);
      } else {
        this.webController.runJavaScript(`window.__hmOnScanResult && window.__hmOnScanResult('', 'empty');`);
      }
    } catch (err) {
      const msg: string = String(err);
      const isCancel: boolean = msg.indexOf('1000500002') >= 0 || msg.toLowerCase().indexOf('cancel') >= 0;
      if (isCancel) {
        try {
          this.webController.runJavaScript(`window.__hmOnScanResult && window.__hmOnScanResult('', 'cancel');`);
        } catch (_e) {
          // ignore
        }
      } else {
        promptAction.showDialog({
          title: '原生扫码启动失败',
          message: `调用鸿蒙 ScanKit 摄像头扫码异常：\n${msg}`,
          buttons: [{ text: '知道了', color: '#1A63EB' }]
        });
      }
    } finally {
      this.scanning = false;
    }
  }

  build() {
    Column() {
      // Compact top toolbar
      Row() {
        Text('‹')
          .fontSize(22)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .padding({ left: 6, right: 10, top: 2, bottom: 2 })
          .onClick(() => {
            try {
              if (this.webController.accessBackward()) {
                this.webController.backward();
              }
            } catch (_e) {
              // ignore
            }
          })

        Column() {
          Text('第二课堂')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Text('win.9xueqi.com · 已桥接鸿蒙原生扫码')
            .fontSize(10)
            .fontColor(this.palette().textMuted)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.scanning ? '扫码中…' : '原生扫码')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(9)
          .backgroundColor(this.palette().accent)
          .onClick(() => {
            this.triggerPageScanOrNative();
          })

        Text('刷新')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .margin({ left: 6 })
          .borderRadius(9)
          .backgroundColor(this.palette().bgElevated)
          .onClick(() => {
            this.problem = '';
            this.loading = true;
            try {
              this.webController.refresh();
            } catch (_e) {
              // ignore
            }
          })
      }
      .width('100%')
      .padding({
        top: this.topSafeVp + 6,
        bottom: 8,
        left: 12,
        right: 12
      })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })

      if (this.loading && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(this.palette().accent)
      }

      if (this.problem.length > 0) {
        Row() {
          Text(this.problem)
            .fontSize(12)
            .fontColor(this.palette().danger)
            .layoutWeight(1)
          Text('重试')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().accent)
            .margin({ left: 10 })
            .onClick(() => {
              this.problem = '';
              this.loading = true;
              this.webController.loadUrl(SECOND_CLASS_URL);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor(this.palette().dangerSoft)
      }

      Column() {
        Web({ src: SECOND_CLASS_URL, controller: this.webController })
          .width('100%')
          .height('100%')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .fileAccess(true)
          .mixedMode(MixedMode.Compatible)
          .javaScriptProxy({
            object: this.scanProxy,
            name: 'HarmonyScanBridge',
            methodList: ['startScan'],
            controller: this.webController
          })
          .onProgressChange((event) => {
            if (event) {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            }
          })
          .onPageBegin(() => {
            this.loading = true;
            this.problem = '';
          })
          .onPageEnd(() => {
            this.loading = false;
            this.injectWxScanShim();
            try {
              webview.WebCookieManager.saveCookieAsync();
            } catch (_e) {
              // Ignore cookie flush warning
            }
          })
          .onRefreshAccessedHistory(() => {
            this.injectWxScanShim();
          })
          .onErrorReceive((event) => {
            if (event && event.request.isMainFrame()) {
              this.problem = `第二课堂页面加载失败：${event.error.getErrorInfo()} (${event.error.getErrorCode()})`;
              this.loading = false;
            }
          })
          .onHttpErrorReceive((event) => {
            if (event && event.request.isMainFrame()) {
              this.problem = `第二课堂返回 HTTP ${event.response.getResponseCode()}`;
              this.loading = false;
            }
          })
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: this.windowWidthVp > 600 ? 540 : '100%' })
      .border(this.windowWidthVp > 600
        ? { width: { left: 0.5, right: 0.5 }, color: this.palette().borderSubtle }
        : { width: 0 })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.palette().bgPage)
  }
}
