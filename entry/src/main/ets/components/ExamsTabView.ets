import { ExamTaskItem } from '../models/TimetableModels';
import { daysBetween, todayIsoDate } from '../models/DateTimeUtils';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';

@Component
export struct ExamsTabView {
  @Prop tasks: ExamTaskItem[] = [];
  @Prop loaded: boolean = false;
  @Prop loading: boolean = false;
  @Prop semesterLabel: string = '';
  @Prop isDark: boolean = false;
  @Prop topSafeVp: number = 40;
  onRefresh: () => void = () => {};

  private palette(): AppPalette {
    return getAppPalette(this.isDark);
  }

  private countdownText(task: ExamTaskItem): string {
    if (task.finished) {
      return '已结束';
    }
    if (task.date.length !== 10) {
      return '待考';
    }
    const diff: number = daysBetween(todayIsoDate(), task.date);
    if (diff < 0) {
      return '已结束';
    }
    if (diff === 0) {
      return '今天考试';
    }
    return `还有 ${diff} 天`;
  }

  private isEnded(task: ExamTaskItem): boolean {
    if (task.finished) {
      return true;
    }
    if (task.date.length === 10) {
      return daysBetween(todayIsoDate(), task.date) < 0;
    }
    return false;
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text('考试安排')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Text(this.semesterLabel || '当前学期考场与时间安排')
            .fontSize(11)
            .fontColor(this.palette().textMuted)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.loading ? '刷新中…' : '刷新')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(9)
          .backgroundColor(this.palette().accentSoft)
          .onClick(() => {
            if (!this.loading) {
              this.onRefresh();
            }
          })
      }
      .width('100%')
      .padding({
        top: this.topSafeVp + 6,
        bottom: 12,
        left: 16,
        right: 16
      })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })

      if (this.loading && !this.loaded) {
        Column() {
          LoadingProgress()
            .width(34)
            .height(34)
            .color(this.palette().accent)
          Text('正在查询考试安排…')
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 10 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.tasks.length === 0) {
        Column() {
          Text(this.loaded ? '本学期暂未公布考试安排' : '尚未加载考试安排')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text('学校公布考场信息后点击刷新即可查看')
            .fontSize(12)
            .fontColor(this.palette().textMuted)
            .margin({ top: 6 })
          Button('刷新考试安排')
            .height(40)
            .margin({ top: 14 })
            .padding({ left: 20, right: 20 })
            .borderRadius(10)
            .backgroundColor(this.palette().accent)
            .fontColor('#FFFFFF')
            .fontSize(14)
            .onClick(() => {
              this.onRefresh();
            })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll() {
          Column() {
            ForEach(this.tasks, (task: ExamTaskItem, idx: number) => {
              this.buildExamCard(task)
            }, (task: ExamTaskItem, idx: number) => `${task.courseName}_${task.date}_${idx}`)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 26 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bgPage)
  }

  @Builder
  private buildExamCard(task: ExamTaskItem) {
    Column() {
      Row() {
        Text(task.courseName)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.countdownText(task))
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isEnded(task) ? this.palette().textMuted : this.palette().accent)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(8)
          .backgroundColor(this.isEnded(task) ? this.palette().bgElevated : this.palette().accentSoft)
      }
      .width('100%')

      Row() {
        Text(`时间：${task.date || '待定'} ${task.timeStart}${task.timeEnd ? '—' + task.timeEnd : ''}`)
          .fontSize(13)
          .fontColor(this.palette().textSecondary)
      }
      .width('100%')
      .margin({ top: 8 })

      Row() {
        Text(`考场：${task.placeName}`)
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text(task.examTypeName)
          .fontSize(11)
          .fontColor(this.palette().textMuted)
      }
      .width('100%')
      .margin({ top: 5 })
    }
    .width('100%')
    .padding(14)
    .margin({ bottom: 10 })
    .borderRadius(14)
    .backgroundColor(this.palette().bgSurface)
    .border({ width: 0.5, color: this.palette().borderSubtle })
    .opacity(this.isEnded(task) ? 0.68 : 1.0)
  }
}
