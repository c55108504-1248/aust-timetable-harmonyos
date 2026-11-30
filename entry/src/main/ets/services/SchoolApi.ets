import { http } from '@kit.NetworkKit';
import {
  BuildingOccupancyDay,
  BusinessType,
  CampusItem,
  DateRange,
  ExamTaskItem,
  GradeReport,
  SavedLogin,
  SchoolCourse,
  SchoolFailure,
  SchoolSession,
  SchoolSessionExpired,
  Semester,
  SemesterCatalog,
  buildOccurrenceKey
} from '../models/TimetableModels';
import { computeWeekCount, computeWeekRange, sortCourses } from '../models/DateTimeUtils';
import {
  BOOTSTRAP_SECRET,
  base64EncodeString,
  buildSignedFields,
  decodeEnvelope,
  encodeFormBody,
  parseBuildingOccupancy,
  parseBusinessTypes,
  parseCampusBuildings,
  parseExamTasks,
  parseGradeReport,
  parseSemesterCatalog,
  parseSession,
  parseVerifyCodeEnabled,
  parseWeekCourses
} from './SchoolProtocol';

const BASE_URL: string = 'https://jwglyd.aust.edu.cn/app-ws/ws/app-service';
export const SCHOOL_PORTAL_URL: string = 'https://jwglyd.aust.edu.cn/app-web/#/tabs/course-table';
export const SCHOOL_PORTAL_HOST: string = 'jwglyd.aust.edu.cn';

export interface SemesterDownloadResult {
  business: BusinessType;
  semester: Semester;
  weekCount: number;
  courses: SchoolCourse[];
}

export type SyncProgressCallback = (completedWeeks: number, totalWeeks: number) => void;

export class SchoolApi {
  private async post(path: string, fields: Map<string, string>, secret: string): Promise<Object> {
    const url: string = `${BASE_URL}${path}`;
    const timestamp: number = Date.now();
    const randomInt: number = Math.floor(Math.random() * 100000);
    const signed: Map<string, string> = await buildSignedFields(fields, secret, timestamp, randomInt);
    const bodyStr: string = encodeFormBody(signed);
    const tokenHeader: string = fields.get('token') ?? '';

    const headers: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      'Accept': 'application/json',
      'Origin': 'https://jwglyd.aust.edu.cn',
      'Referer': 'https://jwglyd.aust.edu.cn/app-web/',
      'token': tokenHeader
    };

    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: bodyStr,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    };

    const client: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await client.request(url, options);
      const status: number = response.responseCode;
      const rawText: string = typeof response.result === 'string'
        ? response.result
        : JSON.stringify(response.result ?? '');

      if (status !== 200) {
        let hint: string = `教务系统返回 HTTP ${status}`;
        if (status === 429) {
          hint = '操作太频繁，请稍等一会儿再试（HTTP 429）。';
        } else if (status === 401 || status === 403) {
          hint = `学校网关拒绝访问（HTTP ${status}）。`;
        } else if (status >= 500 && status <= 599) {
          hint = `教务系统服务异常（HTTP ${status}），请稍后重试。`;
        }
        throw new SchoolFailure(
          hint,
          `接口：${url}\nHTTP 状态码：${status}\n响应片段：${rawText.slice(0, 300)}`
        );
      }

      return decodeEnvelope(rawText, path);
    } catch (err) {
      if (err instanceof SchoolFailure) {
        throw err;
      }
      throw new SchoolFailure(
        '无法连接安徽理工大学教务系统，请检查网络后重试。',
        `接口：${url}\n底层异常：${String(err)}`
      );
    } finally {
      client.destroy();
    }
  }

  public async login(account: string, password: string): Promise<SavedLogin> {
    const trimmedAccount: string = account.trim();
    if (trimmedAccount.length === 0 || password.length === 0) {
      throw new SchoolFailure('请填写学号和教务密码。');
    }

    const verifyResp: Object = await this.post('/verify-code', new Map<string, string>(), BOOTSTRAP_SECRET);
    const verifyEnabled: boolean = parseVerifyCodeEnabled(verifyResp);
    if (verifyEnabled) {
      throw new SchoolFailure(
        '学校当前已开启图形验证码登录，暂无法通过纯接口直接登录，请点击下方「教务网页版」查看。',
        '接口：/verify-code\n返回：{"enable": true}'
      );
    }

    const loginFields: Map<string, string> = new Map<string, string>();
    loginFields.set('user_code', trimmedAccount);
    loginFields.set('passwd', base64EncodeString(password));
    const loginResp: Object = await this.post('/login', loginFields, BOOTSTRAP_SECRET);
    const session: SchoolSession = parseSession(loginResp);
    const saved: SavedLogin = {
      account: trimmedAccount,
      password: password,
      session: session
    };
    return saved;
  }

  public async getBusinessTypes(session: SchoolSession): Promise<BusinessType[]> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('identity', session.identity);
    const resp: Object = await this.post('/common/get-biz-types', fields, session.secret);
    return parseBusinessTypes(resp);
  }

  public async getSemesterCatalog(session: SchoolSession, business: BusinessType): Promise<SemesterCatalog> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('biz_type_id', business.id);
    const resp: Object = await this.post('/common/get-semester', fields, session.secret);
    return parseSemesterCatalog(resp);
  }

  public async getWeekCourses(
    session: SchoolSession,
    business: BusinessType,
    semester: Semester,
    weekNumber: number
  ): Promise<SchoolCourse[]> {
    const range: DateRange = computeWeekRange(semester, weekNumber);
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('semester_id', semester.id);
    fields.set('biz_type_id', business.id);
    fields.set('start_date', range.start);
    fields.set('end_date', range.end);
    const resp: Object = await this.post('/student/course/schedule/get-course-tables', fields, session.secret);
    return parseWeekCourses(resp, range);
  }

  public async downloadFullSemester(
    session: SchoolSession,
    business: BusinessType,
    semester: Semester,
    onProgress?: SyncProgressCallback
  ): Promise<SemesterDownloadResult> {
    const totalWeeks: number = computeWeekCount(semester);
    const dedupMap: Map<string, SchoolCourse> = new Map<string, SchoolCourse>();
    let completed: number = 0;
    const batchSize: number = 4;

    for (let startWeek = 1; startWeek <= totalWeeks; startWeek += batchSize) {
      const promises: Promise<SchoolCourse[]>[] = [];
      const endWeek: number = Math.min(totalWeeks, startWeek + batchSize - 1);
      for (let w = startWeek; w <= endWeek; w++) {
        promises.push(this.getWeekCourses(session, business, semester, w));
      }
      const batchResults: SchoolCourse[][] = await Promise.all(promises);
      for (let b = 0; b < batchResults.length; b++) {
        const weekList: SchoolCourse[] = batchResults[b];
        for (let i = 0; i < weekList.length; i++) {
          const c: SchoolCourse = weekList[i];
          const key: string = buildOccurrenceKey(c.lessonId, c.date, c.startMinute, c.endMinute);
          dedupMap.set(key, c);
        }
        completed++;
        if (onProgress !== undefined) {
          onProgress(completed, totalWeeks);
        }
      }
    }

    const allCourses: SchoolCourse[] = [];
    dedupMap.forEach((c: SchoolCourse) => {
      allCourses.push(c);
    });

    const result: SemesterDownloadResult = {
      business,
      semester,
      weekCount: totalWeeks,
      courses: sortCourses(allCourses)
    };
    return result;
  }

  public async withAutoRenew<T>(
    currentLogin: SavedLogin,
    onRenewed: (fresh: SavedLogin) => Promise<void>,
    task: (active: SavedLogin) => Promise<T>
  ): Promise<T> {
    try {
      return await task(currentLogin);
    } catch (err) {
      if (err instanceof SchoolSessionExpired) {
        const fresh: SavedLogin = await this.login(currentLogin.account, currentLogin.password);
        await onRenewed(fresh);
        return await task(fresh);
      }
      if (err instanceof SchoolFailure) {
        throw err;
      }
      throw new SchoolFailure('教务操作失败，请稍后重试。', String(err));
    }
  }

  public async getExamGrades(
    session: SchoolSession,
    businessId: string,
    semesterLabelMap: Map<string, string>
  ): Promise<GradeReport> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('biz_type_id', businessId);
    fields.set('kind', 'all');
    const resp: Object = await this.post('/student/exam/grade/get-grades', fields, session.secret);
    return parseGradeReport(resp, semesterLabelMap);
  }

  public async getCampusBuildings(session: SchoolSession): Promise<CampusItem[]> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('authorized', 'false');
    const resp: Object = await this.post('/room/borrow/campus/building/search', fields, session.secret);
    return parseCampusBuildings(resp);
  }

  public async getBuildingOccupancy(
    session: SchoolSession,
    date: string,
    buildingId: string
  ): Promise<BuildingOccupancyDay> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('start_date', date);
    fields.set('end_date', date);
    fields.set('building_id', buildingId);
    const resp: Object = await this.post('/room/borrow/occupancy/search', fields, session.secret);
    return parseBuildingOccupancy(resp);
  }

  public async getExamTasks(
    session: SchoolSession,
    businessId: string,
    semesterId: string
  ): Promise<ExamTaskItem[]> {
    const fields: Map<string, string> = new Map<string, string>();
    fields.set('token', session.token);
    fields.set('biz_type_id', businessId);
    fields.set('semester_id', semesterId);
    const resp: Object = await this.post('/student/exam/schedule/lesson/get-exam-tasks', fields, session.secret);
    return parseExamTasks(resp);
  }
}
