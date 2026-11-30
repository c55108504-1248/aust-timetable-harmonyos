import { SchoolCourse, Semester } from '../models/TimetableModels';
import {
  PlacedCourse,
  computeWeekDays,
  currentMinutesOfDay,
  formatShortMonthDay,
  isoWeekday,
  layoutDayCourses,
  todayIsoDate,
  weekdayShortLabel
} from '../models/DateTimeUtils';
import { AppPalette, CourseColorToken, getAppPalette, getCourseColor } from '../models/ThemeTokens';

const START_HOUR: number = 8;
const END_HOUR: number = 22;
const TOTAL_HOURS: number = END_HOUR - START_HOUR; // 14 hours (08:00 - 22:00)
const START_MINUTE: number = START_HOUR * 60;
const END_MINUTE: number = END_HOUR * 60;
const TIME_AXIS_WIDTH: number = 36;
const GRID_TOP_PAD: number = 8;
const GRID_BOTTOM_PAD: number = 10;
const MIN_COMFORT_GRID_HEIGHT: number = 490; // 35vp/h * 14h; below this, enable vertical Scroll fallback
const SCROLL_HOUR_HEIGHT: number = 38;

@Component
export struct TimelineWeekGrid {
  @Prop semester: Semester;
  @Prop weekNumber: number = 1;
  @Prop allCourses: SchoolCourse[] = [];
  @Prop isDark: boolean = false;
  onSelectCourse: (course: SchoolCourse) => void = () => {};

  @State containerHeightVp: number = 580;

  private readonly hours: number[] = [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22];

  private palette(): AppPalette {
    return getAppPalette(this.isDark);
  }

  private needsScroll(): boolean {
    return this.containerHeightVp < MIN_COMFORT_GRID_HEIGHT;
  }

  private hourHeight(): number {
    if (this.needsScroll()) {
      return SCROLL_HOUR_HEIGHT;
    }
    const available: number = this.containerHeightVp - GRID_TOP_PAD - GRID_BOTTOM_PAD;
    const h: number = available / TOTAL_HOURS;
    return h < 34 ? 34 : h;
  }

  private scrollContentHeight(): number {
    return GRID_TOP_PAD + TOTAL_HOURS * SCROLL_HOUR_HEIGHT + GRID_BOTTOM_PAD;
  }

  private getWeekDays(): string[] {
    return computeWeekDays(this.semester, this.weekNumber);
  }

  private coursesForDate(isoDate: string): SchoolCourse[] {
    const result: SchoolCourse[] = [];
    for (let i = 0; i < this.allCourses.length; i++) {
      const c: SchoolCourse = this.allCourses[i];
      if (c.date === isoDate) {
        result.push(c);
      }
    }
    return result;
  }

  private placedCoursesForDate(isoDate: string): PlacedCourse[] {
    return layoutDayCourses(this.coursesForDate(isoDate));
  }

  private blockWidthPercent(placed: PlacedCourse): string {
    if (placed.columnCount <= 1) {
      return '94%';
    }
    const lanePct: number = 94 / placed.columnCount;
    const widthPct: number = lanePct - 1.2;
    return `${(widthPct < 10 ? 10 : widthPct).toFixed(2)}%`;
  }

  private blockXPercent(placed: PlacedCourse): string {
    if (placed.columnCount <= 1) {
      return '3%';
    }
    const lanePct: number = 94 / placed.columnCount;
    const xPct: number = 3 + placed.column * lanePct + 0.6;
    return `${xPct.toFixed(2)}%`;
  }
  private topOffset(startMinute: number): number {
    const clamped: number = startMinute < START_MINUTE ? START_MINUTE : startMinute;
    return GRID_TOP_PAD + ((clamped - START_MINUTE) / 60) * this.hourHeight();
  }

  private blockHeight(startMinute: number, endMinute: number): number {
    const s: number = startMinute < START_MINUTE ? START_MINUTE : startMinute;
    const e: number = endMinute > END_MINUTE ? END_MINUTE : endMinute;
    const h: number = ((e - s) / 60) * this.hourHeight() - 2;
    return h < 22 ? 22 : h;
  }

  private roomSummary(course: SchoolCourse): string {
    if (course.rooms.length === 0) {
      return '';
    }
    return course.rooms[0];
  }

  private nowLineOffset(): number {
    const mins: number = currentMinutesOfDay();
    if (mins < START_MINUTE || mins > END_MINUTE) {
      return -1;
    }
    return GRID_TOP_PAD + ((mins - START_MINUTE) / 60) * this.hourHeight();
  }

  build() {
    Column() {
      // Compact day-of-week header bar
      Row() {
        Column() {
          Text('时间')
            .fontSize('9vp')
            .fontColor(this.palette().textMuted)
        }
        .width(TIME_AXIS_WIDTH)
        .alignItems(HorizontalAlign.Center)

        ForEach(this.getWeekDays(), (dayIso: string) => {
          this.buildDayHeader(dayIso)
        }, (dayIso: string) => `${this.weekNumber}_${dayIso}`)
      }
      .width('100%')
      .padding({ top: 5, bottom: 5, right: 4 })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })

      // Full-day 08:00-22:00 adaptive grid: single-screen on portrait phones (>=490vp),
      // automatic Scroll fallback on landscape tablets / split-screen (<490vp).
      Column() {
        if (this.needsScroll()) {
          Scroll() {
            this.buildGridBody(this.scrollContentHeight())
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
        } else {
          this.buildGridBody('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const measured: number = Number(newVal.height);
        if (!isNaN(measured) && measured > 120 && Math.abs(measured - this.containerHeightVp) > 1) {
          this.containerHeightVp = measured;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bgPage)
  }

  @Builder
  private buildGridBody(bodyHeight: Length) {
    Row() {
      // Left time axis labels
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.hours, (hour: number) => {
          Text(`${hour < 10 ? '0' : ''}${hour}:00`)
            .fontSize('9vp')
            .fontColor(this.palette().textMuted)
            .width(TIME_AXIS_WIDTH)
            .textAlign(TextAlign.Center)
            .position({ x: 0, y: GRID_TOP_PAD + (hour - START_HOUR) * this.hourHeight() - 5 })
        }, (hour: number) => `h_${hour}`)
      }
      .width(TIME_AXIS_WIDTH)
      .height('100%')

      // 7 day columns with proportional hour gridlines
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.hours, (hour: number) => {
          Divider()
            .width('100%')
            .strokeWidth(0.5)
            .color(this.palette().gridLine)
            .position({ x: 0, y: GRID_TOP_PAD + (hour - START_HOUR) * this.hourHeight() })
        }, (hour: number) => `line_${hour}`)

        Row() {
          ForEach(this.getWeekDays(), (dayIso: string) => {
            this.buildDayColumn(dayIso)
          }, (dayIso: string) => `col_${this.weekNumber}_${dayIso}`)
        }
        .width('100%')
        .height('100%')
      }
      .layoutWeight(1)
      .height('100%')
    }
    .width('100%')
    .height(bodyHeight)
    .padding({ right: 4 })
  }

  @Builder
  private buildDayHeader(dayIso: string) {
    Column() {
      Text(weekdayShortLabel(isoWeekday(dayIso)))
        .fontSize('10vp')
        .fontWeight(dayIso === todayIsoDate() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(dayIso === todayIsoDate() ? this.palette().accent : this.palette().textSecondary)

      Text(formatShortMonthDay(dayIso))
        .fontSize('10vp')
        .fontWeight(dayIso === todayIsoDate() ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(dayIso === todayIsoDate() ? this.palette().todayText : this.palette().textMuted)
        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
        .margin({ top: 2 })
        .borderRadius(9)
        .backgroundColor(dayIso === todayIsoDate() ? this.palette().todayBg : Color.Transparent)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private buildDayColumn(dayIso: string) {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .border({ width: { left: 0.5 }, color: this.palette().gridLine })

      ForEach(this.placedCoursesForDate(dayIso), (placed: PlacedCourse) => {
        this.buildCourseBlock(placed)
      }, (placed: PlacedCourse) => `${placed.course.date}_${placed.course.lessonId}_${placed.course.startMinute}_${placed.course.endMinute}_${placed.course.localId}_${placed.column}_${placed.columnCount}_${placed.course.name}`)

      if (dayIso === todayIsoDate() && this.nowLineOffset() >= 0) {
        Row() {
          Column()
            .width(5)
            .height(5)
            .borderRadius(3)
            .backgroundColor(this.palette().nowLine)
          Column()
            .layoutWeight(1)
            .height(1.5)
            .backgroundColor(this.palette().nowLine)
        }
        .width('100%')
        .position({ x: -2, y: this.nowLineOffset() - 2.5 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .layoutWeight(1)
    .height('100%')
  }

  @Builder
  private buildCourseBlock(placed: PlacedCourse) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        Text(placed.course.name)
          .fontSize(placed.columnCount > 1 ? '8.5vp' : '10vp')
          .fontWeight(FontWeight.Medium)
          .fontColor(this.courseColor(placed.course).title)
          .maxLines(placed.columnCount > 1 ? 4 : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .lineHeight(placed.columnCount > 1 ? '10vp' : '12vp')
          .width('100%')

        if (this.roomSummary(placed.course).length > 0) {
          Text(`@${this.roomSummary(placed.course)}`)
            .fontSize(placed.columnCount > 1 ? '7.5vp' : '8.5vp')
            .fontColor(this.courseColor(placed.course).meta)
            .maxLines(placed.columnCount > 1 ? 1 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 1.5 })
            .lineHeight(placed.columnCount > 1 ? '9vp' : '10.5vp')
            .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: placed.columnCount > 1 ? 2 : 3, right: placed.columnCount > 1 ? 2 : 3, top: 2.5, bottom: 2 })
      .alignItems(HorizontalAlign.Start)

      if (placed.course.manual || placed.course.modified) {
        Text(placed.course.manual ? '自' : '调')
          .fontSize('7.5vp')
          .fontWeight(FontWeight.Bold)
          .fontColor(this.courseColor(placed.course).title)
          .padding({ left: 2.5, right: 2.5, top: 0.5, bottom: 0.5 })
          .borderRadius(3)
          .backgroundColor(this.courseColor(placed.course).border)
          .margin({ top: 2, right: 2 })
      }
    }
    .width(this.blockWidthPercent(placed))
    .height(this.blockHeight(placed.course.startMinute, placed.course.endMinute))
    .borderRadius(placed.columnCount > 1 ? 5 : 6)
    .backgroundColor(this.courseColor(placed.course).bg)
    .border({ width: 0.7, color: this.courseColor(placed.course).border })
    .position({ x: this.blockXPercent(placed), y: this.topOffset(placed.course.startMinute) + 1 })
    .onClick(() => {
      this.onSelectCourse(placed.course);
    })
  }

  private courseColor(course: SchoolCourse): CourseColorToken {
    return getCourseColor(course.name, this.isDark);
  }
}
