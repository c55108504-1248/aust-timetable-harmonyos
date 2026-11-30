import { webview } from '@kit.ArkWeb';
import router from '@ohos.router';
import { SCHOOL_PORTAL_HOST, SCHOOL_PORTAL_URL } from '../services/SchoolApi';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';

@Entry
@Component
struct SchoolPortalPage {
  private controller: webview.WebviewController = new webview.WebviewController();
  @StorageLink('statusBarHeightPx') statusBarHeightPx: number = 0;
  @StorageLink('navBarHeightPx') navBarHeightPx: number = 0;
  @StorageLink('systemIsDark') systemIsDark: boolean = false;

  @State progress: number = 0;
  @State loading: boolean = true;
  @State problem: string = '';

  private getTopSafeVp(): number {
    const vp: number = this.statusBarHeightPx > 0 ? px2vp(this.statusBarHeightPx) : 40;
    return vp < 32 ? 40 : vp;
  }

  private getBottomSafeVp(): number {
    const vp: number = this.navBarHeightPx > 0 ? px2vp(this.navBarHeightPx) : 16;
    return vp < 12 ? 16 : vp;
  }

  private allowsUrl(url: string): boolean {
    const lower: string = url.toLowerCase();
    return lower.startsWith(`https://${SCHOOL_PORTAL_HOST}/`) || lower === `https://${SCHOOL_PORTAL_HOST}`;
  }

  build() {
    Column() {
      this.buildHeader()

      if (this.loading && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(this.palette().accent)
      }

      if (this.problem.length > 0) {
        Row() {
          Text(this.problem)
            .fontSize(13)
            .fontColor(this.palette().danger)
            .layoutWeight(1)
          Text('重试')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accent)
            .margin({ left: 12 })
            .onClick(() => {
              this.problem = '';
              this.loading = true;
              this.controller.loadUrl(SCHOOL_PORTAL_URL);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor(this.palette().dangerSoft)
      }

      Web({ src: SCHOOL_PORTAL_URL, controller: this.controller })
        .layoutWeight(1)
        .width('100%')
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .fileAccess(false)
        .mixedMode(MixedMode.None)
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
        })
        .onLoadIntercept((event) => {
          const url: string = event.data.getRequestUrl();
          if (!this.allowsUrl(url)) {
            if (event.data.isMainFrame()) {
              this.problem = `已拦截跳出安理教务域名的访问：${url}`;
              this.loading = false;
            }
            return true;
          }
          return false;
        })
        .onErrorReceive((event) => {
          if (event && event.request.isMainFrame()) {
            this.problem = `教务网页加载失败：${event.error.getErrorInfo()} (${event.error.getErrorCode()})`;
            this.loading = false;
          }
        })
        .onHttpErrorReceive((event) => {
          if (event && event.request.isMainFrame()) {
            this.problem = `教务网页返回 HTTP ${event.response.getResponseCode()}`;
            this.loading = false;
          }
        })
        .onSslErrorEventReceive((event) => {
          if (event) {
            event.handler.handleCancel();
            this.problem = '无法验证学校站点安全证书，已中止加载。';
            this.loading = false;
          }
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bgPage)
    .padding({ bottom: this.getBottomSafeVp() })
  }

  private palette(): AppPalette {
    return getAppPalette(this.systemIsDark);
  }

  @Builder
  private buildHeader() {
    Row() {
      Text('返回')
        .fontSize(15)
        .fontColor(this.palette().accent)
        .padding({ top: 6, bottom: 6, right: 12 })
        .onClick(() => {
          router.back();
        })

      Column() {
        Text('安理教务网页版')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Text(SCHOOL_PORTAL_HOST)
          .fontSize(11)
          .fontColor(this.palette().textMuted)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)

      Text('刷新')
        .fontSize(15)
        .fontColor(this.palette().accent)
        .padding({ top: 6, bottom: 6, left: 12 })
        .onClick(() => {
          this.problem = '';
          this.loading = true;
          this.controller.refresh();
        })
    }
    .width('100%')
    .padding({
      top: this.getTopSafeVp() + 6,
      bottom: 10,
      left: 16,
      right: 16
    })
    .backgroundColor(this.palette().bgSurface)
    .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })
  }
}
