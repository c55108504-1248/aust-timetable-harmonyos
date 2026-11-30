import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import {
  BuildingItem,
  BuildingOccupancyDay,
  BusinessType,
  CampusItem,
  ClassroomOccupancy,
  CourseGradeItem,
  DateRange,
  ExamGradeSubItem,
  ExamTaskItem,
  GradeReport,
  SchoolCourse,
  SchoolFailure,
  SchoolSession,
  SchoolSessionExpired,
  Semester,
  SemesterCatalog,
  SemesterGradeGroup
} from '../models/TimetableModels';
import { parseTimeToMinutes, sortCourses, validateCourseRules } from '../models/DateTimeUtils';

export const BOOTSTRAP_SECRET: string = 'supwisdom_eams_app_secret';

function bytesToHex(bytes: Uint8Array, upperCase: boolean): string {
  const chars: string[] = [];
  for (let i = 0; i < bytes.length; i++) {
    const h: string = bytes[i].toString(16);
    chars.push(h.length === 1 ? `0${h}` : h);
  }
  const result: string = chars.join('');
  return upperCase ? result.toUpperCase() : result;
}

export function utf8Encode(text: string): Uint8Array {
  const encoder: util.TextEncoder = new util.TextEncoder();
  return encoder.encodeInto(text);
}

export function utf8Decode(bytes: Uint8Array): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  return decoder.decodeToString(bytes);
}

export function base64EncodeString(text: string): string {
  const helper: util.Base64Helper = new util.Base64Helper();
  return helper.encodeToStringSync(utf8Encode(text));
}

export function base64DecodeString(encoded: string): string {
  const helper: util.Base64Helper = new util.Base64Helper();
  const bytes: Uint8Array = helper.decodeSync(encoded);
  return utf8Decode(bytes);
}

export async function md5Upper(text: string): Promise<string> {
  const md: cryptoFramework.Md = cryptoFramework.createMd('MD5');
  const blob: cryptoFramework.DataBlob = { data: utf8Encode(text) };
  await md.update(blob);
  const digest: cryptoFramework.DataBlob = await md.digest();
  return bytesToHex(digest.data, true);
}

export async function sha256Lower(text: string): Promise<string> {
  const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
  const blob: cryptoFramework.DataBlob = { data: utf8Encode(text) };
  await md.update(blob);
  const digest: cryptoFramework.DataBlob = await md.digest();
  return bytesToHex(digest.data, false);
}

export async function buildSignedFields(
  fields: Map<string, string>,
  secret: string,
  timestamp: number,
  randomInt: number
): Promise<Map<string, string>> {
  const keys: string[] = [];
  fields.forEach((_v: string, k: string) => {
    keys.push(k);
  });
  keys.sort();

  let input: string = `${secret}|`;
  for (let i = 0; i < keys.length; i++) {
    const val: string = fields.get(keys[i]) ?? '';
    input += `${val}|`;
  }
  input += `${timestamp}|${randomInt}`;

  const sign: string = await md5Upper(input);
  const result: Map<string, string> = new Map<string, string>();
  fields.forEach((v: string, k: string) => {
    result.set(k, v);
  });
  result.set('sign', sign);
  result.set('timestamp', `${timestamp}`);
  result.set('random', `${randomInt}`);
  return result;
}

export function encodeFormBody(fields: Map<string, string>): string {
  const keys: string[] = [];
  fields.forEach((_v: string, k: string) => {
    keys.push(k);
  });
  keys.sort();
  const pairs: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const v: string = fields.get(k) ?? '';
    pairs.push(`${encodeURIComponent(k)}=${encodeURIComponent(v)}`);
  }
  return pairs.join('&');
}

function requiredString(obj: Record<string, Object>, key: string, contextLabel: string): string {
  const raw: Object | undefined = obj[key];
  if (raw === undefined || raw === null) {
    throw new SchoolFailure(`教务返回字段缺失：${key}`, `上下文：${contextLabel}`);
  }
  if (typeof raw !== 'string' && typeof raw !== 'number' && typeof raw !== 'boolean') {
    throw new SchoolFailure(`教务返回字段类型异常：${key}`, `上下文：${contextLabel}`);
  }
  const str: string = String(raw).trim();
  if (str.length === 0) {
    throw new SchoolFailure(`教务返回字段为空：${key}`, `上下文：${contextLabel}`);
  }
  return str;
}

function optionalString(obj: Record<string, Object>, key: string): string {
  const raw: Object | undefined = obj[key];
  if (raw === undefined || raw === null) {
    return '';
  }
  if (typeof raw === 'string' || typeof raw === 'number' || typeof raw === 'boolean') {
    return String(raw).trim();
  }
  return '';
}

export function decodeEnvelope(body: string, endpoint: string): Object {
  if (body.trim().length === 0) {
    throw new SchoolFailure('未收到教务系统数据，请稍后重试。', `接口：${endpoint}\n响应体为空`);
  }
  let parsed: Object;
  try {
    parsed = JSON.parse(body) as Object;
  } catch (e) {
    throw new SchoolFailure(
      '教务系统返回了无法解析的响应格式。',
      `接口：${endpoint}\n原始响应片段：${body.slice(0, 260)}\n解析错误：${String(e)}`
    );
  }
  const envelope: Record<string, Object> = parsed as Record<string, Object>;
  const errCode: string = requiredString(envelope, 'err_code', endpoint);
  const errMsg: string = optionalString(envelope, 'err_msg');

  if (errCode !== '00000') {
    const detail: string = `接口：${endpoint}\nerr_code=${errCode}\nerr_msg=${errMsg || '(空)'}`;
    if (errCode === '20') {
      throw new SchoolSessionExpired(detail);
    }
    const friendly: string = errMsg.length > 0 ? errMsg : `学校教务系统拒绝本次操作（代码 ${errCode}）`;
    throw new SchoolFailure(friendly, detail);
  }

  const encoded: string = requiredString(envelope, 'business_data', endpoint);
  let decodedJson: string;
  try {
    decodedJson = base64DecodeString(encoded);
  } catch (e) {
    throw new SchoolFailure('教务响应数据解码失败。', `接口：${endpoint}\nBase64错误：${String(e)}`);
  }

  try {
    const inner: Object = JSON.parse(decodedJson) as Object;
    if (inner === null || inner === undefined) {
      throw new SchoolFailure('教务返回内容为空，原有课表已保留。', `接口：${endpoint}`);
    }
    return inner;
  } catch (e) {
    if (e instanceof SchoolFailure) {
      throw e;
    }
    throw new SchoolFailure(
      '教务业务数据 JSON 解析失败。',
      `接口：${endpoint}\n解码片段：${decodedJson.slice(0, 260)}`
    );
  }
}

export function parseVerifyCodeEnabled(data: Object): boolean {
  const obj: Record<string, Object> = data as Record<string, Object>;
  const raw: Object | undefined = obj['enable'];
  if (typeof raw !== 'boolean') {
    throw new SchoolFailure('无法识别教务验证码配置状态。', `返回内容：${JSON.stringify(data)}`);
  }
  return raw;
}

export function parseSession(data: Object): SchoolSession {
  const obj: Record<string, Object> = data as Record<string, Object>;
  const token: string = requiredString(obj, 'token', '/login');
  const secret: string = requiredString(obj, 'secret', '/login');
  const identity: string = requiredString(obj, 'cur_identity', '/login');
  if (identity !== '0') {
    throw new SchoolFailure('请使用学生账号登录。', `cur_identity=${identity}`);
  }
  const session: SchoolSession = { token, secret, identity };
  return session;
}

export function parseBusinessTypes(data: Object): BusinessType[] {
  if (!Array.isArray(data)) {
    throw new SchoolFailure('课表业务类型数据格式异常。', '/common/get-biz-types');
  }
  const arr: Object[] = data as Object[];
  const list: BusinessType[] = [];
  for (let i = 0; i < arr.length; i++) {
    const item: Record<string, Object> = arr[i] as Record<string, Object>;
    const bt: BusinessType = {
      id: requiredString(item, 'id', '/common/get-biz-types'),
      name: requiredString(item, 'name', '/common/get-biz-types')
    };
    list.push(bt);
  }
  if (list.length === 0) {
    throw new SchoolFailure('学校尚未为该账号提供课表类型，请确认教务账号状态。');
  }
  return list;
}

export function parseSemesterCatalog(data: Object): SemesterCatalog {
  const obj: Record<string, Object> = data as Record<string, Object>;
  const curId: string = requiredString(obj, 'cur_semester_id', '/common/get-semester');
  const rawList: Object | undefined = obj['semesters'];
  if (!Array.isArray(rawList)) {
    throw new SchoolFailure('学期列表格式异常。', '/common/get-semester');
  }
  const arr: Object[] = rawList as Object[];
  const semesters: Semester[] = [];
  let matchedCurrent: number = 0;

  for (let i = 0; i < arr.length; i++) {
    const item: Record<string, Object> = arr[i] as Record<string, Object>;
    const id: string = requiredString(item, 'id', 'semester');
    const year: string = requiredString(item, 'year', 'semester');
    const name: string = requiredString(item, 'name', 'semester');
    const startDate: string = requiredString(item, 'start_date', 'semester');
    const endDate: string = requiredString(item, 'end_date', 'semester');
    const weekStartRaw: string = requiredString(item, 'week_start_day', 'semester');
    let weekStart: number = 1;
    if (weekStartRaw === '1') {
      weekStart = 1;
    } else if (weekStartRaw === '0') {
      weekStart = 7;
    } else {
      throw new SchoolFailure(`无法识别周起始日：${weekStartRaw}`);
    }
    if (id === curId) {
      matchedCurrent++;
    }
    const sem: Semester = {
      id,
      label: `${year} 学年 · 第 ${name} 学期`,
      startDate,
      endDate,
      weekStart
    };
    semesters.push(sem);
  }

  if (matchedCurrent !== 1) {
    throw new SchoolFailure('无法唯一确认当前学期，请稍后重试。', `cur_semester_id=${curId}`);
  }
  semesters.sort((a: Semester, b: Semester) => (a.startDate > b.startDate ? -1 : a.startDate < b.startDate ? 1 : 0));
  const catalog: SemesterCatalog = { currentId: curId, semesters };
  return catalog;
}

export function parseWeekCourses(data: Object, range: DateRange): SchoolCourse[] {
  if (!Array.isArray(data)) {
    throw new SchoolFailure('周课表数据格式异常。', '/student/course/schedule/get-course-tables');
  }
  const arr: Object[] = data as Object[];
  const courses: SchoolCourse[] = [];

  for (let i = 0; i < arr.length; i++) {
    const item: Record<string, Object> = arr[i] as Record<string, Object>;
    const lessonId: string = requiredString(item, 'lesson_id', 'course');
    const name: string = requiredString(item, 'course_name', 'course');
    const date: string = requiredString(item, 'date', 'course');
    const startMinute: number = parseTimeToMinutes(requiredString(item, 'start_time', 'course'));
    const endMinute: number = parseTimeToMinutes(requiredString(item, 'end_time', 'course'));

    const teachers: string[] = [];
    const rawTeachers: Object | undefined = item['teachers'];
    if (Array.isArray(rawTeachers)) {
      const tArr: Object[] = rawTeachers as Object[];
      for (let t = 0; t < tArr.length; t++) {
        const tObj: Record<string, Object> = tArr[t] as Record<string, Object>;
        const tName: string = optionalString(tObj, 'name');
        if (tName.length > 0) {
          teachers.push(tName);
        }
      }
    }
    if (teachers.length === 0) {
      teachers.push('待定教师');
    }

    const rooms: string[] = [];
    const rawRooms: Object | undefined = item['rooms'];
    if (Array.isArray(rawRooms)) {
      const rArr: Object[] = rawRooms as Object[];
      for (let r = 0; r < rArr.length; r++) {
        const rObj: Record<string, Object> = rArr[r] as Record<string, Object>;
        const rName: string = optionalString(rObj, 'name');
        if (rName.length > 0) {
          rooms.push(rName);
        }
      }
    }

    const course: SchoolCourse = {
      lessonId,
      name,
      date,
      startMinute,
      endMinute,
      teachers,
      rooms,
      localId: '',
      originalKey: '',
      notes: '',
      manual: false,
      modified: false
    };
    courses.push(course);
  }

  const ordered: SchoolCourse[] = sortCourses(courses);
  // Keep school data resilient even if a rare course falls slightly outside strict rules,
  // only assert non-empty names and valid date range.
  for (let i = 0; i < ordered.length; i++) {
    const c: SchoolCourse = ordered[i];
    if (c.date < range.start || c.date > range.end) {
      throw new SchoolFailure(`教务返回的课程日期 ${c.date} 超出所请求周次范围 (${range.start}~${range.end})。`);
    }
  }
  return ordered;
}

export function validateEditedCourses(courses: SchoolCourse[], range: DateRange): void {
  validateCourseRules(courses, range);
}

function parseBoolLoose(raw: Object | undefined, defaultVal: boolean): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  if (typeof raw === 'string') {
    const lower: string = raw.trim().toLowerCase();
    if (lower === 'false' || lower === '0') {
      return false;
    }
    if (lower === 'true' || lower === '1') {
      return true;
    }
  }
  if (typeof raw === 'number') {
    return raw !== 0;
  }
  return defaultVal;
}

export function parseGradeReport(data: Object, semesterLabelMap: Map<string, string>): GradeReport {
  const obj: Record<string, Object> = data as Record<string, Object>;
  const totalGp: string = optionalString(obj, 'total_gp') || '0';
  const totalCredits: string = optionalString(obj, 'total_credits') || '0';
  const rawSemesters: Object | undefined = obj['semester_lessons'];
  const groups: SemesterGradeGroup[] = [];

  if (Array.isArray(rawSemesters)) {
    const sArr: Object[] = rawSemesters as Object[];
    for (let i = 0; i < sArr.length; i++) {
      const sObj: Record<string, Object> = sArr[i] as Record<string, Object>;
      const semId: string = optionalString(sObj, 'id');
      const semLabel: string = semesterLabelMap.get(semId) ?? `学期 ${semId}`;
      const semGp: string = optionalString(sObj, 'semester_gp') || '-';
      const semCredits: string = optionalString(sObj, 'semester_credits') || '-';
      const lessons: CourseGradeItem[] = [];

      const rawLessons: Object | undefined = sObj['lessons'];
      if (Array.isArray(rawLessons)) {
        const lArr: Object[] = rawLessons as Object[];
        for (let j = 0; j < lArr.length; j++) {
          const lObj: Record<string, Object> = lArr[j] as Record<string, Object>;
          const subGrades: ExamGradeSubItem[] = [];
          const rawSubs: Object | undefined = lObj['exam_grades'];
          if (Array.isArray(rawSubs)) {
            const subArr: Object[] = rawSubs as Object[];
            for (let k = 0; k < subArr.length; k++) {
              const subObj: Record<string, Object> = subArr[k] as Record<string, Object>;
              const subItem: ExamGradeSubItem = {
                type: optionalString(subObj, 'type') || '分项',
                scoreText: optionalString(subObj, 'score_text') || '-',
                passed: parseBoolLoose(subObj['passed'], true)
              };
              subGrades.push(subItem);
            }
          }

          const gradeItem: CourseGradeItem = {
            lessonId: optionalString(lObj, 'id') || `${semId}_${j}`,
            courseName: optionalString(lObj, 'course_name') || '未命名课程',
            courseCredit: optionalString(lObj, 'course_credit') || '-',
            courseGp: optionalString(lObj, 'course_gp') || '-',
            scoreText: optionalString(lObj, 'score_text') || '-',
            passed: parseBoolLoose(lObj['passed'], true),
            subGrades: subGrades
          };
          lessons.push(gradeItem);
        }
      }

      const group: SemesterGradeGroup = {
        semesterId: semId,
        semesterLabel: semLabel,
        semesterGp: semGp,
        semesterCredits: semCredits,
        lessons: lessons
      };
      groups.push(group);
    }
  }

  const report: GradeReport = {
    totalGp,
    totalCredits,
    semesters: groups
  };
  return report;
}

export function parseCampusBuildings(data: Object): CampusItem[] {
  if (!Array.isArray(data)) {
    throw new SchoolFailure('校区与教学楼列表格式异常。', '/room/borrow/campus/building/search');
  }
  const arr: Object[] = data as Object[];
  const campuses: CampusItem[] = [];
  for (let i = 0; i < arr.length; i++) {
    const cObj: Record<string, Object> = arr[i] as Record<string, Object>;
    const buildings: BuildingItem[] = [];
    const rawB: Object | undefined = cObj['buildings'];
    if (Array.isArray(rawB)) {
      const bArr: Object[] = rawB as Object[];
      for (let j = 0; j < bArr.length; j++) {
        const bObj: Record<string, Object> = bArr[j] as Record<string, Object>;
        const bId: string = optionalString(bObj, 'id');
        const bName: string = optionalString(bObj, 'name');
        if (bId.length > 0 && bName.length > 0) {
          const bItem: BuildingItem = { id: bId, name: bName };
          buildings.push(bItem);
        }
      }
    }
    const cItem: CampusItem = {
      id: optionalString(cObj, 'id') || `${i}`,
      name: optionalString(cObj, 'name') || '默认校区',
      buildings: buildings
    };
    campuses.push(cItem);
  }
  return campuses;
}

export function parseBuildingOccupancy(data: Object): BuildingOccupancyDay {
  if (!Array.isArray(data) || (data as Object[]).length === 0) {
    const empty: BuildingOccupancyDay = { date: '', maxUnit: 12, rooms: [] };
    return empty;
  }
  const first: Record<string, Object> = (data as Object[])[0] as Record<string, Object>;
  const date: string = optionalString(first, 'date');
  const maxUnitRaw: string = optionalString(first, 'max_unit');
  const maxUnitNum: number = parseInt(maxUnitRaw, 10);
  const maxUnit: number = isNaN(maxUnitNum) || maxUnitNum <= 0 ? 12 : maxUnitNum;

  const rooms: ClassroomOccupancy[] = [];
  const rawRooms: Object | undefined = first['rooms'];
  if (Array.isArray(rawRooms)) {
    const rArr: Object[] = rawRooms as Object[];
    for (let i = 0; i < rArr.length; i++) {
      const rObj: Record<string, Object> = rArr[i] as Record<string, Object>;
      const units: boolean[] = [];
      const rawUnits: Object | undefined = rObj['occupy_units'];
      if (Array.isArray(rawUnits)) {
        const uArr: Object[] = rawUnits as Object[];
        for (let u = 0; u < uArr.length; u++) {
          const val: string = String(uArr[u] ?? '0').trim().toLowerCase();
          units.push(val === '1' || val === 'true');
        }
      } else if (typeof rawUnits === 'string') {
        const str: string = rawUnits.trim();
        if (str.length > 0) {
          if (str.indexOf(',') >= 0) {
            const parts: string[] = str.split(',');
            for (let u = 0; u < parts.length; u++) {
              const part: string = parts[u].trim().toLowerCase();
              units.push(part === '1' || part === 'true');
            }
          } else {
            for (let u = 0; u < str.length; u++) {
              const ch: string = str.charAt(u);
              if (ch !== ' ' && ch !== '\t' && ch !== '\n' && ch !== '\r') {
                units.push(ch === '1');
              }
            }
          }
        }
      }
      const room: ClassroomOccupancy = {
        roomName: optionalString(rObj, 'room_name') || '未知教室',
        campusName: optionalString(rObj, 'campus_name'),
        buildingName: optionalString(rObj, 'building_name'),
        floor: optionalString(rObj, 'floor'),
        roomCapacity: optionalString(rObj, 'room_capacity'),
        roomType: optionalString(rObj, 'room_type') || optionalString(rObj, 'type'),
        occupyUnits: units
      };
      rooms.push(room);
    }
  }

  const day: BuildingOccupancyDay = { date, maxUnit, rooms };
  return day;
}

export function parseExamTasks(data: Object): ExamTaskItem[] {
  if (!Array.isArray(data)) {
    throw new SchoolFailure('考试安排数据格式异常。', '/student/exam/schedule/lesson/get-exam-tasks');
  }
  const arr: Object[] = data as Object[];
  const list: ExamTaskItem[] = [];
  for (let i = 0; i < arr.length; i++) {
    const obj: Record<string, Object> = arr[i] as Record<string, Object>;
    const task: ExamTaskItem = {
      courseName: optionalString(obj, 'course_name') || '未命名考试',
      date: optionalString(obj, 'date'),
      timeStart: optionalString(obj, 'time_start'),
      timeEnd: optionalString(obj, 'time_end'),
      placeName: optionalString(obj, 'place_name') || '待定考场',
      examTypeName: optionalString(obj, 'exam_type_name') || '考试',
      finished: parseBoolLoose(obj['finished'], false)
    };
    list.push(task);
  }
  list.sort((a: ExamTaskItem, b: ExamTaskItem) => {
    if (a.date !== b.date) {
      return a.date < b.date ? -1 : 1;
    }
    return a.timeStart < b.timeStart ? -1 : 1;
  });
  return list;
}

