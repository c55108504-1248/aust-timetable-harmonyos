import UIAbility from '@ohos.app.ability.UIAbility';
import window from '@ohos.window';
import display from '@ohos.display';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import Want from '@ohos.app.ability.Want';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { Configuration } from '@ohos.app.ability.Configuration';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  private getDensityPixels(): number {
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      if (d.densityPixels > 0) {
        return d.densityPixels;
      }
    } catch (_e) {
      // Fallback density
    }
    return 3;
  }

  private syncAvoidAreas(win: window.Window): void {
    try {
      const topAvoid: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navAvoid: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      AppStorage.setOrCreate('statusBarHeightPx', topAvoid.topRect.height);
      AppStorage.setOrCreate('navBarHeightPx', navAvoid.bottomRect.height);
    } catch (e) {
      console.warn('Shike avoid area sync warning: ' + String(e));
    }
  }

  private syncWindowWidthVp(widthPx: number): void {
    if (widthPx <= 0) {
      return;
    }
    const density: number = this.getDensityPixels();
    const widthVp: number = Math.round(widthPx / density);
    if (widthVp > 0) {
      AppStorage.setOrCreate('windowWidthVp', widthVp);
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate('appContext', this.context);
    const colorMode: number = this.context.config.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    AppStorage.setOrCreate('systemIsDark', colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    console.info('Shike EntryAbility onCreate');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const colorMode: number = newConfig.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    AppStorage.setOrCreate('systemIsDark', colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('avoidAreaChange');
        this.mainWindow.off('windowSizeChange');
      } catch (_e) {
        // Ignore listener cleanup errors
      }
      this.mainWindow = null;
    }
  }

  onDestroy(): void {
    console.info('Shike EntryAbility onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow((err, win) => {
      if (!err.code) {
        this.mainWindow = win;
        win.setWindowLayoutFullScreen(true);
        try {
          this.syncAvoidAreas(win);
          const props: window.WindowProperties = win.getWindowProperties();
          this.syncWindowWidthVp(props.windowRect.width);

          win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
            if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
              AppStorage.setOrCreate('statusBarHeightPx', data.area.topRect.height);
            } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
              AppStorage.setOrCreate('navBarHeightPx', data.area.bottomRect.height);
            }
          });

          win.on('windowSizeChange', (size: window.Size) => {
            this.syncWindowWidthVp(size.width);
            this.syncAvoidAreas(win);
          });

          const isDark: boolean = AppStorage.get<boolean>('systemIsDark') ?? false;
          win.setWindowSystemBarProperties({
            statusBarContentColor: isDark ? '#F1F5F9' : '#0F172A',
            navigationBarContentColor: isDark ? '#F1F5F9' : '#0F172A'
          });
        } catch (e) {
          console.warn('Shike window setup warning: ' + String(e));
        }
      }
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        console.error('Failed to load pages/Index: ' + JSON.stringify(err));
      }
    });
  }
}
