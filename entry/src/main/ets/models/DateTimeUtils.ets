import { DateRange, SchoolCourse, SchoolFailure, Semester } from './TimetableModels';

const MS_PER_DAY: number = 86400000;

export function pad2(num: number): string {
  return num < 10 ? `0${num}` : `${num}`;
}

export function parseDateToUtcMs(isoDate: string): number {
  const parts: string[] = isoDate.split('-');
  if (parts.length !== 3) {
    throw new SchoolFailure(`日期格式无法识别：${isoDate}`);
  }
  const year: number = parseInt(parts[0], 10);
  const month: number = parseInt(parts[1], 10);
  const day: number = parseInt(parts[2], 10);
  if (isNaN(year) || isNaN(month) || isNaN(day) || month < 1 || month > 12 || day < 1 || day > 31) {
    throw new SchoolFailure(`日期数值无效：${isoDate}`);
  }
  return Date.UTC(year, month - 1, day);
}

export function formatUtcMsToDate(utcMs: number): string {
  const d: Date = new Date(utcMs);
  return `${d.getUTCFullYear()}-${pad2(d.getUTCMonth() + 1)}-${pad2(d.getUTCDate())}`;
}

export function todayIsoDate(): string {
  const now: Date = new Date();
  return `${now.getFullYear()}-${pad2(now.getMonth() + 1)}-${pad2(now.getDate())}`;
}

export function currentMinutesOfDay(): number {
  const now: Date = new Date();
  return now.getHours() * 60 + now.getMinutes();
}

export function addDays(isoDate: string, days: number): string {
  const ms: number = parseDateToUtcMs(isoDate);
  return formatUtcMsToDate(ms + days * MS_PER_DAY);
}

export function daysBetween(startIso: string, endIso: string): number {
  const startMs: number = parseDateToUtcMs(startIso);
  const endMs: number = parseDateToUtcMs(endIso);
  return Math.round((endMs - startMs) / MS_PER_DAY);
}

/**
 * Returns ISO weekday: 1 = Monday, ..., 7 = Sunday
 */
export function isoWeekday(isoDate: string): number {
  const d: Date = new Date(parseDateToUtcMs(isoDate));
  const raw: number = d.getUTCDay(); // 0 = Sun, 1 = Mon ... 6 = Sat
  return raw === 0 ? 7 : raw;
}

export function weekdayShortLabel(isoDay: number): string {
  switch (isoDay) {
    case 1:
      return '周一';
    case 2:
      return '周二';
    case 3:
      return '周三';
    case 4:
      return '周四';
    case 5:
      return '周五';
    case 6:
      return '周六';
    case 7:
      return '周日';
    default:
      return '';
  }
}

export function firstWeekStartDate(semester: Semester): string {
  const startDayOfWeek: number = isoWeekday(semester.startDate);
  const target: number = semester.weekStart === 7 ? 7 : 1;
  const diff: number = (startDayOfWeek - target + 7) % 7;
  return addDays(semester.startDate, -diff);
}

export function computeWeekCount(semester: Semester): number {
  const first: string = firstWeekStartDate(semester);
  const diffDays: number = daysBetween(first, semester.endDate);
  if (diffDays < 0) {
    return 1;
  }
  return Math.floor(diffDays / 7) + 1;
}

export function computeWeekRange(semester: Semester, weekNumber: number): DateRange {
  const first: string = firstWeekStartDate(semester);
  const rawStart: string = addDays(first, (weekNumber - 1) * 7);
  const rawEnd: string = addDays(rawStart, 6);
  const clampedStart: string = rawStart < semester.startDate ? semester.startDate : rawStart;
  const clampedEnd: string = rawEnd > semester.endDate ? semester.endDate : rawEnd;
  const range: DateRange = { start: clampedStart, end: clampedEnd };
  return range;
}

export function computeWeekDays(semester: Semester, weekNumber: number): string[] {
  const first: string = firstWeekStartDate(semester);
  const weekOrigin: string = addDays(first, (weekNumber - 1) * 7);
  const result: string[] = [];
  for (let i = 0; i < 7; i++) {
    result.push(addDays(weekOrigin, i));
  }
  return result;
}

export function computeInitialWeek(semester: Semester, today: string): number {
  const count: number = computeWeekCount(semester);
  if (today < semester.startDate) {
    return 1;
  }
  if (today > semester.endDate) {
    return count;
  }
  const first: string = firstWeekStartDate(semester);
  const w: number = Math.floor(daysBetween(first, today) / 7) + 1;
  if (w < 1) {
    return 1;
  }
  if (w > count) {
    return count;
  }
  return w;
}

export function parseTimeToMinutes(hhmm: string): number {
  const trimmed: string = hhmm.trim();
  const reg: RegExp = /^([0-9]{2}):([0-9]{2})$/;
  if (!reg.test(trimmed)) {
    throw new SchoolFailure(`时间格式应为 HH:mm，当前为「${hhmm}」`);
  }
  const parts: string[] = trimmed.split(':');
  const h: number = parseInt(parts[0], 10);
  const m: number = parseInt(parts[1], 10);
  if (h < 0 || h > 23 || m < 0 || m > 59) {
    throw new SchoolFailure(`时间超出范围：${hhmm}`);
  }
  return h * 60 + m;
}

export function formatMinutesToTime(minutes: number): string {
  const h: number = Math.floor(minutes / 60);
  const m: number = minutes % 60;
  return `${pad2(h)}:${pad2(m)}`;
}

export function formatShortMonthDay(isoDate: string): string {
  const parts: string[] = isoDate.split('-');
  if (parts.length !== 3) {
    return isoDate;
  }
  return `${parseInt(parts[1], 10)}/${parseInt(parts[2], 10)}`;
}

export function formatTimestamp(ts: number): string {
  if (ts <= 0) {
    return '尚未同步';
  }
  const d: Date = new Date(ts);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

export function sortCourses(courses: SchoolCourse[]): SchoolCourse[] {
  const copy: SchoolCourse[] = courses.slice();
  copy.sort((a: SchoolCourse, b: SchoolCourse) => {
    if (a.date !== b.date) {
      return a.date < b.date ? -1 : 1;
    }
    if (a.startMinute !== b.startMinute) {
      return a.startMinute - b.startMinute;
    }
    return a.endMinute - b.endMinute;
  });
  return copy;
}

export interface PlacedCourse {
  course: SchoolCourse;
  column: number;
  columnCount: number;
}

export function layoutDayCourses(dayCourses: SchoolCourse[]): PlacedCourse[] {
  if (dayCourses.length === 0) {
    return [];
  }
  if (dayCourses.length === 1) {
    const single: PlacedCourse = { course: dayCourses[0], column: 0, columnCount: 1 };
    return [single];
  }

  const sorted: SchoolCourse[] = dayCourses.slice();
  sorted.sort((a: SchoolCourse, b: SchoolCourse) => {
    if (a.startMinute !== b.startMinute) {
      return a.startMinute - b.startMinute;
    }
    if (a.endMinute !== b.endMinute) {
      return b.endMinute - a.endMinute;
    }
    if (a.lessonId !== b.lessonId) {
      return a.lessonId < b.lessonId ? -1 : 1;
    }
    return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0);
  });

  const result: PlacedCourse[] = [];
  let cluster: SchoolCourse[] = [];
  let clusterEnd: number = -1;

  const flushCluster = (): void => {
    if (cluster.length === 0) {
      return;
    }
    if (cluster.length === 1) {
      const placed: PlacedCourse = { course: cluster[0], column: 0, columnCount: 1 };
      result.push(placed);
    } else {
      const laneEnds: number[] = [];
      const assignedCols: number[] = [];
      for (let i = 0; i < cluster.length; i++) {
        const item: SchoolCourse = cluster[i];
        let lane: number = -1;
        for (let l = 0; l < laneEnds.length; l++) {
          if (laneEnds[l] <= item.startMinute) {
            lane = l;
            break;
          }
        }
        if (lane >= 0) {
          laneEnds[lane] = item.endMinute;
          assignedCols.push(lane);
        } else {
          assignedCols.push(laneEnds.length);
          laneEnds.push(item.endMinute);
        }
      }
      const totalCols: number = laneEnds.length;
      for (let i = 0; i < cluster.length; i++) {
        const placed: PlacedCourse = {
          course: cluster[i],
          column: assignedCols[i],
          columnCount: totalCols
        };
        result.push(placed);
      }
    }
    cluster = [];
    clusterEnd = -1;
  };

  for (let i = 0; i < sorted.length; i++) {
    const c: SchoolCourse = sorted[i];
    if (clusterEnd >= 0 && c.startMinute >= clusterEnd) {
      flushCluster();
    }
    cluster.push(c);
    if (clusterEnd < 0 || c.endMinute > clusterEnd) {
      clusterEnd = c.endMinute;
    }
  }
  flushCluster();
  return result;
}

export function validateCourseRules(courses: SchoolCourse[], range: DateRange | null): void {
  const minMinute: number = 8 * 60;  // 08:00
  const maxMinute: number = 22 * 60; // 22:00
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < courses.length; i++) {
    const c: SchoolCourse = courses[i];
    if (range !== null && (c.date < range.start || c.date > range.end)) {
      throw new SchoolFailure(`「${c.name}」的日期 ${c.date} 超出所选学期范围。`);
    }
    if (c.name.trim().length === 0) {
      throw new SchoolFailure('请填写课程名称。');
    }
    if (c.teachers.length === 0) {
      throw new SchoolFailure(`请为「${c.name}」填写至少一位教师。`);
    }
    if (c.endMinute <= c.startMinute) {
      throw new SchoolFailure(`「${c.name}」的结束时间必须晚于开始时间。`);
    }
    if (c.startMinute < minMinute || c.endMinute > maxMinute) {
      throw new SchoolFailure(`${c.date}「${c.name}」超出 08:00—22:00 范围，请调整上课时间。`);
    }
    if (c.endMinute - c.startMinute < 60) {
      throw new SchoolFailure(`${c.date}「${c.name}」时长不足 1 小时，请调整上课时间。`);
    }
    // Allow different courses (or custom courses) to overlap in time; only guard composite PK uniqueness.
    const uniqueKey: string = `${c.lessonId}|${c.date}|${c.startMinute}|${c.endMinute}`;
    if (seenKeys.has(uniqueKey)) {
      throw new SchoolFailure(
        `${c.date}「${c.name}」(${formatMinutesToTime(c.startMinute)}—${formatMinutesToTime(c.endMinute)}) 存在重复安排，请核对上课时间。`
      );
    }
    seenKeys.add(uniqueKey);
  }
}
