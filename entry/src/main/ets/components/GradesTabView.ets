import { CourseGradeItem, ExamGradeSubItem, GradeReport, SemesterGradeGroup } from '../models/TimetableModels';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';

@Component
export struct GradesTabView {
  @Prop report: GradeReport | null = null;
  @Prop loading: boolean = false;
  @Prop isDark: boolean = false;
  @Prop topSafeVp: number = 40;
  onRefresh: () => void = () => {};

  @State selectedSemesterId: string = 'ALL';
  @State expandedLessonId: string = '';

  private palette(): AppPalette {
    return getAppPalette(this.isDark);
  }

  private getDisplayedGroups(): SemesterGradeGroup[] {
    if (this.report === null) {
      return [];
    }
    if (this.selectedSemesterId === 'ALL') {
      return this.report.semesters;
    }
    const filtered: SemesterGradeGroup[] = [];
    for (let i = 0; i < this.report.semesters.length; i++) {
      if (this.report.semesters[i].semesterId === this.selectedSemesterId) {
        filtered.push(this.report.semesters[i]);
      }
    }
    return filtered;
  }

  private getHeroGp(): string {
    if (this.report === null) {
      return '--';
    }
    if (this.selectedSemesterId === 'ALL') {
      return this.report.totalGp;
    }
    const groups: SemesterGradeGroup[] = this.getDisplayedGroups();
    return groups.length > 0 ? groups[0].semesterGp : '--';
  }

  private getHeroCredits(): string {
    if (this.report === null) {
      return '--';
    }
    if (this.selectedSemesterId === 'ALL') {
      return this.report.totalCredits;
    }
    const groups: SemesterGradeGroup[] = this.getDisplayedGroups();
    return groups.length > 0 ? groups[0].semesterCredits : '--';
  }

  private getDisplayedCourseCount(): number {
    const groups: SemesterGradeGroup[] = this.getDisplayedGroups();
    let total: number = 0;
    for (let i = 0; i < groups.length; i++) {
      total += groups[i].lessons.length;
    }
    return total;
  }

  build() {
    Column() {
      // Top header
      Row() {
        Column() {
          Text('成绩查询')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Text('直连安理教务系统 · 点击课程可展开分项成绩')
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

      if (this.loading && this.report === null) {
        Column() {
          LoadingProgress()
            .width(36)
            .height(36)
            .color(this.palette().accent)
          Text('正在从教务系统拉取成绩单…')
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 10 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.report === null) {
        Column() {
          Text('尚未加载成绩数据')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text('点击下方按钮向教务系统请求成绩记录')
            .fontSize(12)
            .fontColor(this.palette().textMuted)
            .margin({ top: 6 })
          Button('立即查询成绩')
            .height(40)
            .margin({ top: 16 })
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
            // GPA + Credits Hero Card
            Row() {
              Column() {
                Text(this.selectedSemesterId === 'ALL' ? '总平均绩点 (GPA)' : '本学期绩点 (GPA)')
                  .fontSize(11)
                  .fontColor('#DBEAFE')
                Text(this.getHeroGp())
                  .fontSize(28)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .margin({ top: 4 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column() {
                Text('已修学分')
                  .fontSize(11)
                  .fontColor('#DBEAFE')
                Text(this.getHeroCredits())
                  .fontSize(22)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .margin({ top: 4 })
              }
              .width(88)
              .alignItems(HorizontalAlign.Center)

              Column() {
                Text('课程门数')
                  .fontSize(11)
                  .fontColor('#DBEAFE')
                Text(`${this.getDisplayedCourseCount()}`)
                  .fontSize(22)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .margin({ top: 4 })
              }
              .width(72)
              .alignItems(HorizontalAlign.Center)
            }
            .width('100%')
            .padding(18)
            .borderRadius(16)
            .backgroundColor(this.palette().accent)

            // Semester filter horizontal pills
            Scroll() {
              Row() {
                this.buildSemesterPill('全部学期', 'ALL')
                ForEach(this.report.semesters, (g: SemesterGradeGroup) => {
                  this.buildSemesterPill(g.semesterLabel, g.semesterId)
                }, (g: SemesterGradeGroup) => `sem_pill_${g.semesterId}`)
              }
              .padding({ top: 12, bottom: 4 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            if (this.getDisplayedCourseCount() === 0) {
              Text('该学期暂无已发布成绩')
                .fontSize(14)
                .fontColor(this.palette().textMuted)
                .margin({ top: 40 })
            } else {
              ForEach(this.getDisplayedGroups(), (group: SemesterGradeGroup) => {
                this.buildSemesterSection(group)
              }, (group: SemesterGradeGroup) => `grp_${group.semesterId}`)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 28 })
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
  private buildSemesterPill(label: string, id: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.selectedSemesterId === id ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.selectedSemesterId === id ? '#FFFFFF' : this.palette().textSecondary)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .margin({ right: 8 })
      .borderRadius(14)
      .backgroundColor(this.selectedSemesterId === id ? this.palette().accent : this.palette().bgSurface)
      .border({ width: 0.5, color: this.selectedSemesterId === id ? this.palette().accent : this.palette().borderSubtle })
      .onClick(() => {
        this.selectedSemesterId = id;
      })
  }

  @Builder
  private buildSemesterSection(group: SemesterGradeGroup) {
    Column() {
      Row() {
        Text(group.semesterLabel)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text(`绩点 ${group.semesterGp} · ${group.semesterCredits} 学分`)
          .fontSize(11)
          .fontColor(this.palette().textMuted)
      }
      .width('100%')
      .margin({ top: 14, bottom: 8 })

      ForEach(group.lessons, (item: CourseGradeItem) => {
        this.buildCourseGradeCard(group.semesterId, item)
      }, (item: CourseGradeItem) => `${group.semesterId}_${item.lessonId}_${item.courseName}`)
    }
    .width('100%')
  }

  @Builder
  private buildCourseGradeCard(semId: string, item: CourseGradeItem) {
    Column() {
      Row() {
        Column() {
          Text(item.courseName)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`学分 ${item.courseCredit}  ·  绩点 ${item.courseGp}${item.subGrades.length > 0 ? '  ·  点击看分项' : ''}`)
            .fontSize(11)
            .fontColor(this.palette().textMuted)
            .margin({ top: 4 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(item.scoreText)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(item.passed ? (this.isDark ? '#34D399' : '#059669') : this.palette().danger)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(8)
          .backgroundColor(item.passed ? (this.isDark ? '#0F2E23' : '#ECFDF5') : this.palette().dangerSoft)
      }
      .width('100%')

      if (this.expandedLessonId === `${semId}_${item.lessonId}` && item.subGrades.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(item.subGrades, (sub: ExamGradeSubItem) => {
            Row() {
              Text(`${sub.type}: `)
                .fontSize(11)
                .fontColor(this.palette().textMuted)
              Text(sub.scoreText)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(sub.passed ? this.palette().textPrimary : this.palette().danger)
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .margin({ right: 8, top: 8 })
            .borderRadius(6)
            .backgroundColor(this.palette().bgElevated)
          }, (sub: ExamGradeSubItem, idx: number) => `${sub.type}_${idx}`)
        }
        .width('100%')
        .margin({ top: 4 })
      }
    }
    .width('100%')
    .padding(14)
    .margin({ bottom: 8 })
    .borderRadius(12)
    .backgroundColor(this.palette().bgSurface)
    .border({ width: 0.5, color: this.palette().borderSubtle })
    .onClick(() => {
      const key: string = `${semId}_${item.lessonId}`;
      this.expandedLessonId = this.expandedLessonId === key ? '' : key;
    })
  }
}
