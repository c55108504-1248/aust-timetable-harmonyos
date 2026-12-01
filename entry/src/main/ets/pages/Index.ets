import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import router from '@ohos.router';
import window from '@ohos.window';
import {
  BackupPreview,
  BuildingItem,
  BuildingOccupancyDay,
  BusinessType,
  CampusItem,
  DateRange,
  ExamTaskItem,
  GradeReport,
  LocalChangePayload,
  LocalChangeRow,
  SavedLogin,
  SchoolCourse,
  SchoolFailure,
  Semester,
  SemesterCatalog,
  SemesterOption,
  SnapshotRow,
  StoredSemester,
  ThemeMode,
  TimetableBackupData,
  buildOccurrenceKey,
  buildSemesterKey
} from '../models/TimetableModels';
import {
  addDays,
  computeInitialWeek,
  computeWeekCount,
  computeWeekRange,
  formatMinutesToTime,
  formatTimestamp,
  parseTimeToMinutes,
  todayIsoDate,
  validateCourseRules
} from '../models/DateTimeUtils';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';
import { SchoolApi, SemesterDownloadResult } from '../services/SchoolApi';
import { LoginVault } from '../services/LoginVault';
import { TimetableStore, mergeEffectiveCourses, snapshotToSemester } from '../services/TimetableStore';
import { exportBackupToFile, pickAndReadBackupFile } from '../services/TimetableBackup';
import { TimelineWeekGrid } from '../components/TimelineWeekGrid';
import { GradesTabView } from '../components/GradesTabView';
import { FreeRoomsTabView } from '../components/FreeRoomsTabView';
import { ExamsTabView } from '../components/ExamsTabView';
import { SecondClassTabView } from '../components/SecondClassTabView';

@Entry
@Component
struct Index {
  private readonly api: SchoolApi = new SchoolApi();
  private readonly vault: LoginVault = new LoginVault();
  private readonly store: TimetableStore = new TimetableStore();
  private readonly swiperController: SwiperController = new SwiperController();

  @StorageLink('statusBarHeightPx') statusBarHeightPx: number = -1;
  @StorageLink('navBarHeightPx') navBarHeightPx: number = -1;
  @StorageLink('windowWidthVp') windowWidthVp: number = 400;
  @StorageLink('systemIsDark') systemIsDark: boolean = false;

  @State initialized: boolean = false;
  @State busy: boolean = false;
  @State statusBanner: string = '';

  // Auth & local state
  @State savedLogin: SavedLogin | null = null;
  @State accountInput: string = '';
  @State passwordInput: string = '';

  // Active timetable state
  @State stored: StoredSemester | null = null;
  @State activeSemester: Semester | null = null;
  @State effectiveCourses: SchoolCourse[] = [];
  @State savedSnapshots: SnapshotRow[] = [];
  @State remoteSemesters: SemesterOption[] = [];
  @State currentKey: string = '';
  @State currentWeek: number = 1;
  @State weekNumbers: number[] = [1];
  @State themeMode: ThemeMode = 'system';

  // Active tab: 0 = 课表, 1 = 成绩, 2 = 空教室, 3 = 考试, 4 = 二课
  @State activeTab: number = 0;
  @State secondClassMounted: boolean = false;

  // Grades state
  @State gradeReport: GradeReport | null = null;
  @State gradesLoading: boolean = false;

  // Free classrooms state
  @State campuses: CampusItem[] = [];
  @State selectedCampusId: string = '';
  @State selectedBuildingId: string = '';
  @State roomQueryDate: string = todayIsoDate();
  @State roomOccupancy: BuildingOccupancyDay | null = null;
  @State roomsLoading: boolean = false;

  // Exam schedule state
  @State examTasks: ExamTaskItem[] = [];
  @State examsLoaded: boolean = false;
  @State examsLoading: boolean = false;

  // Overlays / modals
  @State selectedCourse: SchoolCourse | null = null;
  @State showSettingsSheet: boolean = false;
  @State showWeekPicker: boolean = false;
  @State showEditorSheet: boolean = false;
  @State backupPreview: BackupPreview | null = null;

  // Editor fields
  @State editorIsEdit: boolean = false;
  @State editorTarget: SchoolCourse | null = null;
  @State editName: string = '';
  @State editDate: string = '';
  @State editStartTime: string = '14:00';
  @State editEndTime: string = '15:40';
  @State editTeachers: string = '';
  @State editRooms: string = '';
  @State editNotes: string = '';
  @State editWeekStart: string = '1';
  @State editWeekEnd: string = '1';

  aboutToAppear(): void {
    this.bootstrap();
  }

  private getContextSafely(): common.UIAbilityContext {
    const ctx: common.UIAbilityContext | undefined = AppStorage.get<common.UIAbilityContext>('appContext');
    if (ctx !== undefined) {
      return ctx;
    }
    return getContext(this) as common.UIAbilityContext;
  }

  private effectiveIsDark(): boolean {
    if (this.themeMode === 'dark') {
      return true;
    }
    if (this.themeMode === 'light') {
      return false;
    }
    return this.systemIsDark;
  }

  private palette(): AppPalette {
    return getAppPalette(this.effectiveIsDark());
  }

  private getTopSafeVp(): number {
    if (this.statusBarHeightPx < 0) {
      return 40;
    }
    if (this.statusBarHeightPx === 0) {
      return 8;
    }
    const vp: number = px2vp(this.statusBarHeightPx);
    return vp < 8 ? 8 : vp;
  }

  private getBottomSafeVp(): number {
    if (this.navBarHeightPx < 0) {
      return 16;
    }
    if (this.navBarHeightPx === 0) {
      return 8;
    }
    const vp: number = px2vp(this.navBarHeightPx);
    return vp < 8 ? 8 : vp;
  }

  private syncSystemBarColor(): void {
    try {
      const dark: boolean = this.effectiveIsDark();
      window.getLastWindow(this.getContextSafely()).then((win: window.Window) => {
        win.setWindowSystemBarProperties({
          statusBarContentColor: dark ? '#F1F5F9' : '#0F172A',
          navigationBarContentColor: dark ? '#F1F5F9' : '#0F172A'
        });
      });
    } catch (_e) {
      // Ignore on previewer
    }
  }

  private async bootstrap(): Promise<void> {
    this.busy = true;
    this.statusBanner = '正在读取本地课表与安全凭据…';
    try {
      const ctx: common.UIAbilityContext = this.getContextSafely();
      await this.store.init(ctx);
      this.themeMode = await this.store.getThemeMode();
      this.syncSystemBarColor();

      this.savedLogin = await this.vault.load();
      if (this.savedLogin !== null) {
        this.accountInput = this.savedLogin.account;
      }

      await this.reloadFromDatabase(true);
    } catch (err) {
      this.showErrorDialog('初始化失败', err);
    } finally {
      this.initialized = true;
      this.busy = false;
      this.statusBanner = '';
    }
  }

  private async reloadFromDatabase(jumpToInitialWeek: boolean): Promise<void> {
    this.savedSnapshots = await this.store.listSnapshots();
    this.currentKey = await this.store.getCurrentKey();
    const active: StoredSemester | null = await this.store.loadActiveSemester();
    this.applyStoredSemester(active, jumpToInitialWeek);
  }

  private applyStoredSemester(active: StoredSemester | null, jumpToInitialWeek: boolean): void {
    this.stored = active;
    if (active === null) {
      this.activeSemester = null;
      this.effectiveCourses = [];
      this.weekNumbers = [1];
      this.currentWeek = 1;
      return;
    }
    const sem: Semester = snapshotToSemester(active.snapshot);
    this.activeSemester = sem;
    this.effectiveCourses = mergeEffectiveCourses(active);
    const totalWeeks: number = computeWeekCount(sem);
    const nums: number[] = [];
    for (let i = 1; i <= totalWeeks; i++) {
      nums.push(i);
    }
    this.weekNumbers = nums;
    if (jumpToInitialWeek || this.currentWeek < 1 || this.currentWeek > totalWeeks) {
      this.currentWeek = computeInitialWeek(sem, todayIsoDate());
    }
  }

  private showErrorDialog(title: string, err: Object): void {
    let message: string = String(err);
    if (err instanceof SchoolFailure) {
      message = err.detail.length > 0 ? `${err.message}\n\n[诊断详情]\n${err.detail}` : err.message;
    } else if (err instanceof Error) {
      message = err.message;
    }
    promptAction.showDialog({
      title: title,
      message: message,
      buttons: [{ text: '知道了', color: '#1A63EB' }]
    });
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2200 });
  }

  private async handleLoginAndSync(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusBanner = '正在校验教务接口与登录…';
    try {
      const login: SavedLogin = await this.api.login(this.accountInput, this.passwordInput);
      await this.vault.save(login);
      this.savedLogin = login;
      this.passwordInput = '';

      this.statusBanner = '正在读取学期目录…';
      const bizList: BusinessType[] = await this.api.getBusinessTypes(login.session);
      const primaryBiz: BusinessType = bizList[0];
      const catalog: SemesterCatalog = await this.api.getSemesterCatalog(login.session, primaryBiz);
      let currentSem: Semester = catalog.semesters[0];
      for (let i = 0; i < catalog.semesters.length; i++) {
        if (catalog.semesters[i].id === catalog.currentId) {
          currentSem = catalog.semesters[i];
          break;
        }
      }

      const download: SemesterDownloadResult = await this.api.downloadFullSemester(
        login.session,
        primaryBiz,
        currentSem,
        (done: number, total: number) => {
          this.statusBanner = `正在同步全学期课表（第 ${done} / ${total} 周）…`;
        }
      );

      await this.store.saveSemesterDownload(login.account, download, true);
      await this.reloadFromDatabase(true);
      this.toast(`同步完成，共 ${download.courses.length} 次课程安排`);
    } catch (err) {
      // Strictly stay on login page if login fails; expose authentic error dialog
      this.showErrorDialog('教务登录 / 同步失败', err);
    } finally {
      this.busy = false;
      this.statusBanner = '';
    }
  }

  private async handleResyncActiveSemester(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.savedLogin === null) {
      this.toast('请先登录教务账号');
      return;
    }
    this.busy = true;
    this.statusBanner = '正在连接学校教务系统…';
    try {
      const currentLogin: SavedLogin = this.savedLogin;
      const download: SemesterDownloadResult = await this.api.withAutoRenew(
        currentLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          const bizList: BusinessType[] = await this.api.getBusinessTypes(active.session);
          let targetBiz: BusinessType = bizList[0];
          if (this.stored !== null) {
            for (let i = 0; i < bizList.length; i++) {
              if (bizList[i].id === this.stored.snapshot.businessId) {
                targetBiz = bizList[i];
                break;
              }
            }
          }
          const catalog: SemesterCatalog = await this.api.getSemesterCatalog(active.session, targetBiz);
          let targetSem: Semester = catalog.semesters[0];
          const preferredSemId: string = this.stored !== null ? this.stored.snapshot.semesterId : catalog.currentId;
          for (let i = 0; i < catalog.semesters.length; i++) {
            if (catalog.semesters[i].id === preferredSemId) {
              targetSem = catalog.semesters[i];
              break;
            }
          }
          return await this.api.downloadFullSemester(
            active.session,
            targetBiz,
            targetSem,
            (done: number, total: number) => {
              this.statusBanner = `正在刷新课表（第 ${done} / ${total} 周）…`;
            }
          );
        }
      );

      await this.store.saveSemesterDownload(this.savedLogin.account, download, true);
      await this.reloadFromDatabase(false);
      this.toast(`课表已更新（共 ${download.courses.length} 次安排，个人调课已保留）`);
    } catch (err) {
      this.showErrorDialog('同步失败（已保留原有课表）', err);
    } finally {
      this.busy = false;
      this.statusBanner = '';
    }
  }

  private async handleLoadRemoteSemesters(): Promise<void> {
    if (this.busy || this.savedLogin === null) {
      return;
    }
    this.busy = true;
    this.statusBanner = '正在获取全部学期目录…';
    try {
      const savedSet: Set<string> = new Set<string>();
      for (let i = 0; i < this.savedSnapshots.length; i++) {
        savedSet.add(this.savedSnapshots[i].id);
      }
      const options: SemesterOption[] = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          const bizList: BusinessType[] = await this.api.getBusinessTypes(active.session);
          const collected: SemesterOption[] = [];
          for (let b = 0; b < bizList.length; b++) {
            const biz: BusinessType = bizList[b];
            const catalog: SemesterCatalog = await this.api.getSemesterCatalog(active.session, biz);
            for (let s = 0; s < catalog.semesters.length; s++) {
              const sem: Semester = catalog.semesters[s];
              const key: string = buildSemesterKey(biz.id, sem.id);
              const opt: SemesterOption = {
                business: biz,
                semester: sem,
                key: key,
                saved: savedSet.has(key)
              };
              collected.push(opt);
            }
          }
          return collected;
        }
      );
      this.remoteSemesters = options;
      this.toast(`已加载 ${options.length} 个学期`);
    } catch (err) {
      this.showErrorDialog('获取学期列表失败', err);
    } finally {
      this.busy = false;
      this.statusBanner = '';
    }
  }

  private async handleSwitchOrPullSemester(option: SemesterOption): Promise<void> {
    if (this.busy) {
      return;
    }
    const existing: StoredSemester | null = await this.store.loadSemester(option.key);
    if (existing !== null) {
      await this.store.setCurrentKey(option.key);
      await this.reloadFromDatabase(true);
      this.showSettingsSheet = false;
      this.toast(`已切换至 ${option.semester.label}`);
      return;
    }
    if (this.savedLogin === null) {
      return;
    }
    this.busy = true;
    this.statusBanner = `正在下载 ${option.semester.label}…`;
    try {
      const download: SemesterDownloadResult = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          return await this.api.downloadFullSemester(
            active.session,
            option.business,
            option.semester,
            (done: number, total: number) => {
              this.statusBanner = `下载 ${option.semester.label}（${done}/${total}周）…`;
            }
          );
        }
      );
      await this.store.saveSemesterDownload(this.savedLogin.account, download, true);
      await this.reloadFromDatabase(true);
      this.showSettingsSheet = false;
      this.toast(`已下载并切换至 ${option.semester.label}`);
    } catch (err) {
      this.showErrorDialog('下载学期失败', err);
    } finally {
      this.busy = false;
      this.statusBanner = '';
    }
  }

  private async handleSwitchLocalSnapshot(snap: SnapshotRow): Promise<void> {
    await this.store.setCurrentKey(snap.id);
    this.examsLoaded = false;
    this.examTasks = [];
    await this.reloadFromDatabase(true);
    this.showSettingsSheet = false;
    this.toast(`已切换至 ${snap.semesterLabel}`);
  }

  private openAddCourseEditor(): void {
    if (this.activeSemester === null) {
      return;
    }
    const range: DateRange = computeWeekRange(this.activeSemester, this.currentWeek);
    const today: string = todayIsoDate();
    const defaultDate: string = (today >= range.start && today <= range.end) ? today : range.start;
    this.editorIsEdit = false;
    this.editorTarget = null;
    this.editName = '';
    this.editDate = defaultDate;
    this.editStartTime = '14:00';
    this.editEndTime = '15:40';
    this.editTeachers = '';
    this.editRooms = '';
    this.editNotes = '';
    this.editWeekStart = `${this.currentWeek}`;
    this.editWeekEnd = `${this.currentWeek}`;
    this.showEditorSheet = true;
  }

  private openEditCourseEditor(course: SchoolCourse): void {
    this.selectedCourse = null;
    this.editorIsEdit = true;
    this.editorTarget = course;
    this.editName = course.name;
    this.editDate = course.date;
    this.editStartTime = formatMinutesToTime(course.startMinute);
    this.editEndTime = formatMinutesToTime(course.endMinute);
    this.editTeachers = course.teachers.join('、');
    this.editRooms = course.rooms.join('、');
    this.editNotes = course.notes;
    this.editWeekStart = `${this.currentWeek}`;
    this.editWeekEnd = `${this.currentWeek}`;
    this.showEditorSheet = true;
  }

  private splitTextList(raw: string): string[] {
    const normalized: string = raw.replace(/，/g, ',').replace(/、/g, ',');
    const parts: string[] = normalized.split(',');
    const list: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const s: string = parts[i].trim();
      if (s.length > 0) {
        list.push(s);
      }
    }
    return list;
  }

  private async handleSaveCourseEdit(): Promise<void> {
    if (this.stored === null || this.activeSemester === null) {
      return;
    }
    try {
      const startMin: number = parseTimeToMinutes(this.editStartTime);
      const endMin: number = parseTimeToMinutes(this.editEndTime);
      const teachers: string[] = this.splitTextList(this.editTeachers);
      const rooms: string[] = this.splitTextList(this.editRooms);
      const semRange: DateRange = {
        start: this.activeSemester.startDate,
        end: this.activeSemester.endDate
      };

      const scope: string = this.stored.snapshot.id;
      const candidateCourses: SchoolCourse[] = [];

      if (this.editorIsEdit && this.editorTarget !== null) {
        // Keep all other courses except target for overlap validation
        const target: SchoolCourse = this.editorTarget;
        const targetOccKey: string = target.originalKey.length > 0
          ? target.originalKey
          : buildOccurrenceKey(target.lessonId, target.date, target.startMinute, target.endMinute);

        for (let i = 0; i < this.effectiveCourses.length; i++) {
          const c: SchoolCourse = this.effectiveCourses[i];
          const sameManual: boolean = target.manual && c.localId === target.localId;
          const sameSchool: boolean = !target.manual &&
            ((c.originalKey.length > 0 && c.originalKey === targetOccKey) ||
              buildOccurrenceKey(c.lessonId, c.date, c.startMinute, c.endMinute) === targetOccKey);
          if (!sameManual && !sameSchool) {
            candidateCourses.push(c);
          }
        }

        const updated: SchoolCourse = {
          lessonId: target.lessonId,
          name: this.editName.trim(),
          date: this.editDate.trim(),
          startMinute: startMin,
          endMinute: endMin,
          teachers: teachers.length > 0 ? teachers : ['待定教师'],
          rooms: rooms,
          localId: target.localId.length > 0 ? target.localId : `edit_${Date.now()}`,
          originalKey: target.manual ? '' : targetOccKey,
          notes: this.editNotes.trim(),
          manual: target.manual,
          modified: !target.manual
        };
        candidateCourses.push(updated);
        validateCourseRules(candidateCourses, semRange);

        const payload: LocalChangePayload = {
          lessonId: updated.lessonId,
          name: updated.name,
          date: updated.date,
          startMinute: updated.startMinute,
          endMinute: updated.endMinute,
          teachers: updated.teachers,
          rooms: updated.rooms,
          notes: updated.notes,
          manual: updated.manual
        };
        const row: LocalChangeRow = {
          id: updated.localId,
          scope: scope,
          originalKey: updated.originalKey,
          deleted: false,
          payload: JSON.stringify(payload)
        };
        await this.store.putLocalChange(row);
        await this.reloadFromDatabase(false);
        this.showEditorSheet = false;
        this.toast('单次课程已更新');
      } else {
        // Multi-week batch manual add
        const wStart: number = parseInt(this.editWeekStart.trim(), 10);
        const wEnd: number = parseInt(this.editWeekEnd.trim(), 10);
        const maxWeek: number = computeWeekCount(this.activeSemester);
        if (isNaN(wStart) || isNaN(wEnd) || wStart < 1 || wEnd > maxWeek || wStart > wEnd) {
          throw new SchoolFailure(`周次范围无效，应为 1 到 ${maxWeek} 周且起始周不大于结束周。`);
        }

        for (let i = 0; i < this.effectiveCourses.length; i++) {
          candidateCourses.push(this.effectiveCourses[i]);
        }

        const rowsToInsert: LocalChangeRow[] = [];
        const baseStamp: number = Date.now();
        for (let w = wStart; w <= wEnd; w++) {
          const offsetDays: number = (w - this.currentWeek) * 7;
          const occDate: string = addDays(this.editDate.trim(), offsetDays);
          const localId: string = `manual_${baseStamp}_${w}_${Math.floor(Math.random() * 1000)}`;
          const created: SchoolCourse = {
            lessonId: localId,
            name: this.editName.trim(),
            date: occDate,
            startMinute: startMin,
            endMinute: endMin,
            teachers: teachers.length > 0 ? teachers : ['待定教师'],
            rooms: rooms,
            localId: localId,
            originalKey: '',
            notes: this.editNotes.trim(),
            manual: true,
            modified: false
          };
          candidateCourses.push(created);

          const payload: LocalChangePayload = {
            lessonId: created.lessonId,
            name: created.name,
            date: created.date,
            startMinute: created.startMinute,
            endMinute: created.endMinute,
            teachers: created.teachers,
            rooms: created.rooms,
            notes: created.notes,
            manual: true
          };
          const row: LocalChangeRow = {
            id: localId,
            scope: scope,
            originalKey: '',
            deleted: false,
            payload: JSON.stringify(payload)
          };
          rowsToInsert.push(row);
        }

        validateCourseRules(candidateCourses, semRange);
        await this.store.putLocalChanges(rowsToInsert);
        await this.reloadFromDatabase(false);
        this.showEditorSheet = false;
        this.toast(`已添加 ${rowsToInsert.length} 次课程安排`);
      }
    } catch (err) {
      this.showErrorDialog('无法保存课程', err);
    }
  }

  private async handleDeleteSingleCourse(course: SchoolCourse): Promise<void> {
    if (this.stored === null) {
      return;
    }
    try {
      if (course.manual && course.localId.length > 0) {
        await this.store.deleteLocalChange(course.localId);
      } else {
        const origKey: string = course.originalKey.length > 0
          ? course.originalKey
          : buildOccurrenceKey(course.lessonId, course.date, course.startMinute, course.endMinute);
        const delRow: LocalChangeRow = {
          id: course.localId.length > 0 ? course.localId : `del_${Date.now()}`,
          scope: this.stored.snapshot.id,
          originalKey: origKey,
          deleted: true,
          payload: ''
        };
        await this.store.putLocalChange(delRow);
      }
      this.selectedCourse = null;
      await this.reloadFromDatabase(false);
      this.toast('已删除本次课程（不影响其他周）');
    } catch (err) {
      this.showErrorDialog('删除失败', err);
    }
  }

  private async handleRestoreSchoolCourse(course: SchoolCourse): Promise<void> {
    if (course.localId.length === 0) {
      return;
    }
    try {
      await this.store.deleteLocalChange(course.localId);
      this.selectedCourse = null;
      await this.reloadFromDatabase(false);
      this.toast('已恢复学校教务原安排');
    } catch (err) {
      this.showErrorDialog('恢复失败', err);
    }
  }

  private async handleExportBackup(): Promise<void> {
    try {
      const data: TimetableBackupData = await this.store.exportBackupData();
      const saved: boolean = await exportBackupToFile(this.getContextSafely(), data);
      if (saved) {
        this.toast('课表备份已导出（不含教务密码）');
      }
    } catch (err) {
      this.showErrorDialog('导出备份失败', err);
    }
  }

  private async handlePickBackup(): Promise<void> {
    try {
      const preview: BackupPreview | null = await pickAndReadBackupFile(this.getContextSafely());
      if (preview !== null) {
        this.backupPreview = preview;
      }
    } catch (err) {
      this.showErrorDialog('读取备份失败', err);
    }
  }

  private async handleConfirmRestoreBackup(): Promise<void> {
    if (this.backupPreview === null) {
      return;
    }
    try {
      await this.store.restoreBackupData(this.backupPreview.data);
      this.backupPreview = null;
      this.showSettingsSheet = false;
      await this.reloadFromDatabase(true);
      this.toast('备份已成功恢复');
    } catch (err) {
      this.showErrorDialog('恢复备份失败', err);
    }
  }

  private async handleThemeChange(mode: ThemeMode): Promise<void> {
    this.themeMode = mode;
    await this.store.setThemeMode(mode);
    this.syncSystemBarColor();
  }

  private async handleSignOut(): Promise<void> {
    await this.vault.clear();
    await this.store.clearAllTimetableData();
    this.savedLogin = null;
    this.stored = null;
    this.activeSemester = null;
    this.effectiveCourses = [];
    this.savedSnapshots = [];
    this.remoteSemesters = [];
    this.activeTab = 0;
    this.gradeReport = null;
    this.campuses = [];
    this.selectedCampusId = '';
    this.selectedBuildingId = '';
    this.roomOccupancy = null;
    this.examTasks = [];
    this.examsLoaded = false;
    this.showSettingsSheet = false;
    this.toast('已退出账号并清除本机凭据与课表');
  }

  private switchTab(tabIndex: number): void {
    this.activeTab = tabIndex;
    if (tabIndex === 1 && this.gradeReport === null && !this.gradesLoading) {
      this.handleLoadGrades();
    } else if (tabIndex === 2 && this.campuses.length === 0 && !this.roomsLoading) {
      this.handleLoadCampusesAndRooms();
    } else if (tabIndex === 3 && !this.examsLoaded && !this.examsLoading) {
      this.handleLoadExamTasks();
    } else if (tabIndex === 4) {
      this.secondClassMounted = true;
    }
  }

  private async handleLoadGrades(): Promise<void> {
    if (this.gradesLoading) {
      return;
    }
    if (this.savedLogin === null) {
      this.toast('请先登录安理教务账号');
      return;
    }
    this.gradesLoading = true;
    try {
      const bizId: string = this.stored !== null ? this.stored.snapshot.businessId : '';
      const report: GradeReport = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          let resolvedBizId: string = bizId;
          let targetBiz: BusinessType | null = null;
          const bizList: BusinessType[] = await this.api.getBusinessTypes(active.session);
          if (resolvedBizId.length === 0) {
            targetBiz = bizList[0];
            resolvedBizId = targetBiz.id;
          } else {
            for (let i = 0; i < bizList.length; i++) {
              if (bizList[i].id === resolvedBizId) {
                targetBiz = bizList[i];
                break;
              }
            }
            if (targetBiz === null) {
              targetBiz = bizList[0];
              resolvedBizId = targetBiz.id;
            }
          }
          const catalog: SemesterCatalog = await this.api.getSemesterCatalog(active.session, targetBiz);
          const semMap: Map<string, string> = new Map<string, string>();
          for (let i = 0; i < catalog.semesters.length; i++) {
            semMap.set(catalog.semesters[i].id, catalog.semesters[i].label);
          }
          return await this.api.getExamGrades(active.session, resolvedBizId, semMap);
        }
      );
      this.gradeReport = report;
    } catch (err) {
      this.showErrorDialog('成绩查询失败', err);
    } finally {
      this.gradesLoading = false;
    }
  }

  private async handleLoadCampusesAndRooms(): Promise<void> {
    if (this.roomsLoading) {
      return;
    }
    if (this.savedLogin === null) {
      this.toast('请先登录安理教务账号');
      return;
    }
    this.roomsLoading = true;
    try {
      const list: CampusItem[] = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          return await this.api.getCampusBuildings(active.session);
        }
      );
      this.campuses = list;
      if (list.length > 0) {
        let campus: CampusItem = list[0];
        if (this.selectedCampusId.length > 0) {
          for (let i = 0; i < list.length; i++) {
            if (list[i].id === this.selectedCampusId) {
              campus = list[i];
              break;
            }
          }
        }
        this.selectedCampusId = campus.id;
        if (campus.buildings.length > 0) {
          let targetBuildingId: string = campus.buildings[0].id;
          for (let j = 0; j < campus.buildings.length; j++) {
            if (campus.buildings[j].id === this.selectedBuildingId) {
              targetBuildingId = campus.buildings[j].id;
              break;
            }
          }
          this.selectedBuildingId = targetBuildingId;
          this.roomsLoading = false;
          await this.handleFetchBuildingOccupancy(this.roomQueryDate, targetBuildingId);
          return;
        }
      }
    } catch (err) {
      this.showErrorDialog('教学楼加载失败', err);
    } finally {
      this.roomsLoading = false;
    }
  }

  private async handleFetchBuildingOccupancy(isoDate: string, buildingId: string): Promise<void> {
    if (this.savedLogin === null || buildingId.length === 0) {
      return;
    }
    this.roomsLoading = true;
    try {
      const day: BuildingOccupancyDay = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          return await this.api.getBuildingOccupancy(active.session, isoDate, buildingId);
        }
      );
      this.roomOccupancy = day;
    } catch (err) {
      this.showErrorDialog('空教室查询失败', err);
    } finally {
      this.roomsLoading = false;
    }
  }

  private handleSelectCampus(campusId: string): void {
    this.selectedCampusId = campusId;
    for (let i = 0; i < this.campuses.length; i++) {
      if (this.campuses[i].id === campusId) {
        const bList: BuildingItem[] = this.campuses[i].buildings;
        if (bList.length > 0) {
          this.selectedBuildingId = bList[0].id;
          this.handleFetchBuildingOccupancy(this.roomQueryDate, bList[0].id);
        } else {
          this.selectedBuildingId = '';
          this.roomOccupancy = null;
        }
        break;
      }
    }
  }

  private handleSelectBuilding(buildingId: string): void {
    this.selectedBuildingId = buildingId;
    this.handleFetchBuildingOccupancy(this.roomQueryDate, buildingId);
  }

  private handleSelectRoomDate(isoDate: string): void {
    this.roomQueryDate = isoDate;
    if (this.selectedBuildingId.length > 0) {
      this.handleFetchBuildingOccupancy(isoDate, this.selectedBuildingId);
    }
  }

  private async handleLoadExamTasks(): Promise<void> {
    if (this.examsLoading) {
      return;
    }
    if (this.savedLogin === null || this.stored === null) {
      this.toast('请先登录并同步课表');
      return;
    }
    this.examsLoading = true;
    try {
      const bizId: string = this.stored.snapshot.businessId;
      const semId: string = this.stored.snapshot.semesterId;
      const tasks: ExamTaskItem[] = await this.api.withAutoRenew(
        this.savedLogin,
        async (fresh: SavedLogin) => {
          await this.vault.save(fresh);
          this.savedLogin = fresh;
        },
        async (active: SavedLogin) => {
          return await this.api.getExamTasks(active.session, bizId, semId);
        }
      );
      this.examTasks = tasks;
      this.examsLoaded = true;
    } catch (err) {
      this.showErrorDialog('考试安排查询失败', err);
    } finally {
      this.examsLoading = false;
    }
  }

  private jumpToWeek(weekNum: number): void {
    this.currentWeek = weekNum;
    this.showWeekPicker = false;
    this.swiperController.changeIndex(weekNum - 1, true);
  }

  private jumpToToday(): void {
    if (this.activeSemester === null) {
      return;
    }
    const target: number = computeInitialWeek(this.activeSemester, todayIsoDate());
    this.jumpToWeek(target);
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (!this.initialized) {
        this.buildLoadingPlaceholder()
      } else if (this.activeSemester === null) {
        this.buildLoginScreen()
      } else {
        this.buildTimetableWorkspace()
      }

      if (this.selectedCourse !== null) {
        this.buildCourseDetailModal(this.selectedCourse)
      }

      if (this.showWeekPicker && this.activeSemester !== null) {
        this.buildWeekPickerModal()
      }

      if (this.showEditorSheet) {
        this.buildCourseEditorModal()
      }

      if (this.showSettingsSheet) {
        this.buildSettingsModal()
      }

      if (this.backupPreview !== null) {
        this.buildBackupPreviewModal(this.backupPreview)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bgPage)
  }

  @Builder
  private buildLoadingPlaceholder() {
    Column() {
      LoadingProgress()
        .width(40)
        .height(40)
        .color(this.palette().accent)
      Text(this.statusBanner || '正在启动时课…')
        .fontSize(14)
        .fontColor(this.palette().textSecondary)
        .margin({ top: 12 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private buildLoginScreen() {
    Scroll() {
      Column() {
        Column() {
          Row() {
            Image($r('app.media.app_icon'))
              .width(52)
              .height(52)
              .borderRadius(26)
              .margin({ right: 12 })
            Column() {
              Text('安理课表')
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette().textPrimary)
              Text('纯客户端直连安理教务 · 支持重叠课程并排显示')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .margin({ top: 4 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: this.getTopSafeVp() + 24, bottom: 22 })

        Column() {
          Text('使用本人教务账号登录（非官方）')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .margin({ bottom: 16 })

          Text('学号')
            .fontSize(12)
            .fontColor(this.palette().textSecondary)
            .margin({ bottom: 6 })
          TextInput({ placeholder: '请输入本人学号', text: this.accountInput })
            .height(46)
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textMuted)
            .onChange((v: string) => {
              this.accountInput = v;
            })

          Text('教务密码')
            .fontSize(12)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 14, bottom: 6 })
          TextInput({ placeholder: '默认一般为身份证后六位', text: this.passwordInput })
            .type(InputType.Password)
            .height(46)
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textMuted)
            .onChange((v: string) => {
              this.passwordInput = v;
            })

          Text('提示：账号为本人学号，教务初始密码默认一般为身份证后六位（若已修改请填写新密码）。')
            .fontSize(11)
            .lineHeight(17)
            .fontColor(this.palette().textMuted)
            .margin({ top: 8 })

          if (this.statusBanner.length > 0) {
            Row() {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(this.palette().accent)
              Text(this.statusBanner)
                .fontSize(12)
                .fontColor(this.palette().accent)
                .margin({ left: 8 })
            }
            .width('100%')
            .margin({ top: 14 })
          }

          Button(this.busy ? '正在同步全学期…' : '登录并同步当前学期')
            .width('100%')
            .height(46)
            .margin({ top: 20 })
            .borderRadius(12)
            .backgroundColor(this.palette().accent)
            .fontColor('#FFFFFF')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .enabled(!this.busy)
            .onClick(() => {
              this.handleLoginAndSync();
            })

          Row() {
            Button('教务网页版兜底')
              .layoutWeight(1)
              .height(40)
              .borderRadius(10)
              .backgroundColor(this.palette().bgElevated)
              .fontColor(this.palette().textPrimary)
              .fontSize(13)
              .onClick(() => {
                router.pushUrl({ url: 'pages/SchoolPortalPage' });
              })

            Button('恢复本地备份')
              .layoutWeight(1)
              .height(40)
              .margin({ left: 10 })
              .borderRadius(10)
              .backgroundColor(this.palette().bgElevated)
              .fontColor(this.palette().textPrimary)
              .fontSize(13)
              .onClick(() => {
                this.handlePickBackup();
              })
          }
          .width('100%')
          .margin({ top: 12 })
        }
        .width('100%')
        .padding(20)
        .borderRadius(18)
        .backgroundColor(this.palette().bgSurface)
        .border({ width: 0.6, color: this.palette().borderSubtle })
        .alignItems(HorizontalAlign.Start)

        Column() {
          Text('非官方第三方开源客户端说明')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text('• 本软件为个人学习开源工具，非安徽理工大学官方应用。\n• 零中转服务器：仅凭本人账号在本地直连学校系统，凭据经鸿蒙 AssetStoreKit 硬件加密保存在本机。\n• 课表、成绩及考场安排最终请以学校官方教务系统为准。')
            .fontSize(12)
            .lineHeight(20)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 6 })
        }
        .width('100%')
        .padding(16)
        .margin({ top: 16 })
        .borderRadius(14)
        .backgroundColor(this.palette().bgSurface)
        .border({ width: 0.5, color: this.palette().borderSubtle })
        .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxWidth: 520 })
        .padding({ left: 18, right: 18, bottom: this.getBottomSafeVp() + 24 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  private buildTimetableWorkspace() {
    Column() {
      // Main tab body (Stack keeps SecondClass WebView alive once opened)
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.activeTab === 0) {
          this.buildScheduleTabBody()
        } else if (this.activeTab === 1) {
          GradesTabView({
            report: this.gradeReport,
            loading: this.gradesLoading,
            isDark: this.effectiveIsDark(),
            topSafeVp: this.getTopSafeVp(),
            onRefresh: () => {
              this.handleLoadGrades();
            }
          })
        } else if (this.activeTab === 2) {
          FreeRoomsTabView({
            campuses: this.campuses,
            selectedCampusId: this.selectedCampusId,
            selectedBuildingId: this.selectedBuildingId,
            selectedDate: this.roomQueryDate,
            occupancy: this.roomOccupancy,
            loading: this.roomsLoading,
            isDark: this.effectiveIsDark(),
            topSafeVp: this.getTopSafeVp(),
            onSelectCampus: (campusId: string) => {
              this.handleSelectCampus(campusId);
            },
            onSelectBuilding: (buildingId: string) => {
              this.handleSelectBuilding(buildingId);
            },
            onSelectDate: (isoDate: string) => {
              this.handleSelectRoomDate(isoDate);
            },
            onRefresh: () => {
              if (this.campuses.length === 0) {
                this.handleLoadCampusesAndRooms();
              } else if (this.selectedBuildingId.length > 0) {
                this.handleFetchBuildingOccupancy(this.roomQueryDate, this.selectedBuildingId);
              }
            }
          })
        } else if (this.activeTab === 3) {
          ExamsTabView({
            tasks: this.examTasks,
            loaded: this.examsLoaded,
            loading: this.examsLoading,
            semesterLabel: this.activeSemester !== null ? this.activeSemester.label : '',
            isDark: this.effectiveIsDark(),
            topSafeVp: this.getTopSafeVp(),
            onRefresh: () => {
              this.handleLoadExamTasks();
            }
          })
        }

        if (this.secondClassMounted) {
          Column() {
            SecondClassTabView({
              isDark: this.effectiveIsDark(),
              topSafeVp: this.getTopSafeVp()
            })
          }
          .width('100%')
          .height('100%')
          .visibility(this.activeTab === 4 ? Visibility.Visible : Visibility.None)
        }
      }
      .layoutWeight(1)
      .width('100%')

      // Native 5-tab bottom bar with adaptive safe-area padding & wide-screen centering
      Column() {
        Row() {
          this.buildBottomTabItem('课表', 0)
          this.buildBottomTabItem('成绩', 1)
          this.buildBottomTabItem('空教室', 2)
          this.buildBottomTabItem('考试', 3)
          this.buildBottomTabItem('二课', 4)
        }
        .width('100%')
        .constraintSize({ maxWidth: 640 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        top: 5,
        bottom: this.getBottomSafeVp() + 2,
        left: 4,
        right: 4
      })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { top: 0.5 }, color: this.palette().borderSubtle })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildBottomTabItem(label: string, index: number) {
    Column() {
      Column()
        .width(20)
        .height(3)
        .borderRadius(2)
        .backgroundColor(this.activeTab === index ? this.palette().accent : Color.Transparent)
        .margin({ bottom: 4 })
      Text(label)
        .fontSize(13)
        .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.activeTab === index ? this.palette().accent : this.palette().textMuted)
    }
    .layoutWeight(1)
    .padding({ top: 2, bottom: 4 })
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.switchTab(index);
    })
  }

  @Builder
  private buildScheduleTabBody() {
    Column() {
      // Top app bar with Mate 70 Pro safe-area padding
      Row() {
        Column() {
          Row() {
            Text(`第 ${this.currentWeek} 周`)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Text(' ▾')
              .fontSize(14)
              .fontColor(this.palette().accent)
          }
          if (this.activeSemester !== null) {
            Text(this.activeSemester.label)
              .fontSize(11)
              .fontColor(this.palette().textMuted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 2 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .onClick(() => {
          this.showWeekPicker = true;
        })

        Row() {
          this.buildHeaderPill('今', () => {
            this.jumpToToday();
          })
          this.buildHeaderPill('同步', () => {
            this.handleResyncActiveSemester();
          })
          this.buildHeaderPill('+', () => {
            this.openAddCourseEditor();
          })
          this.buildHeaderPill('设置', () => {
            this.showSettingsSheet = true;
          })
        }
      }
      .width('100%')
      .padding({
        top: this.getTopSafeVp() + 4,
        bottom: 6,
        left: 14,
        right: 10
      })
      .backgroundColor(this.palette().bgSurface)

      if (this.statusBanner.length > 0) {
        Row() {
          LoadingProgress()
            .width(15)
            .height(15)
            .color(this.palette().accent)
          Text(this.statusBanner)
            .fontSize(12)
            .fontColor(this.palette().accent)
            .margin({ left: 8 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 7, bottom: 7 })
        .backgroundColor(this.palette().accentSoft)
      }

      if (this.activeSemester !== null) {
        Swiper(this.swiperController) {
          ForEach(this.weekNumbers, (weekNum: number) => {
            TimelineWeekGrid({
              semester: this.activeSemester as Semester,
              weekNumber: weekNum,
              allCourses: this.effectiveCourses,
              isDark: this.effectiveIsDark(),
              onSelectCourse: (course: SchoolCourse) => {
                this.selectedCourse = course;
              }
            })
          }, (weekNum: number) => `${this.currentKey}_w_${weekNum}`)
        }
        .index(this.currentWeek - 1)
        .loop(false)
        .indicator(false)
        .layoutWeight(1)
        .width('100%')
        .onChange((index: number) => {
          this.currentWeek = index + 1;
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildHeaderPill(label: string, action: () => void) {
    Text(label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().textPrimary)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .margin({ left: 6 })
      .borderRadius(9)
      .backgroundColor(this.palette().bgElevated)
      .onClick(() => {
        action();
      })
  }

  @Builder
  private buildCourseDetailModal(course: SchoolCourse) {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.selectedCourse = null;
        })

      Column() {
        Row() {
          Text(course.name)
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
          if (course.manual) {
            this.buildStatusTag('手动课程', this.palette().accent, this.palette().accentSoft)
          } else if (course.modified) {
            this.buildStatusTag('已单次调课', this.palette().accent, this.palette().accentSoft)
          }
        }
        .width('100%')

        Column() {
          this.buildDetailRow('上课日期', course.date)
          this.buildDetailRow('上课时间', `${formatMinutesToTime(course.startMinute)} — ${formatMinutesToTime(course.endMinute)}`)
          this.buildDetailRow('任课教师', course.teachers.join('、'))
          this.buildDetailRow('上课地点', course.rooms.length > 0 ? course.rooms.join('、') : '未指定教室')
          if (course.notes.length > 0) {
            this.buildDetailRow('课程备注', course.notes)
          }
        }
        .width('100%')
        .margin({ top: 14 })

        Row() {
          Button('单次调课 / 编辑')
            .layoutWeight(1)
            .height(42)
            .borderRadius(10)
            .backgroundColor(this.palette().accent)
            .fontColor('#FFFFFF')
            .fontSize(14)
            .onClick(() => {
              this.openEditCourseEditor(course);
            })

          Button('删除本次')
            .height(42)
            .margin({ left: 10 })
            .padding({ left: 16, right: 16 })
            .borderRadius(10)
            .backgroundColor(this.palette().dangerSoft)
            .fontColor(this.palette().danger)
            .fontSize(14)
            .onClick(() => {
              this.handleDeleteSingleCourse(course);
            })
        }
        .width('100%')
        .margin({ top: 18 })

        if (course.modified && course.localId.length > 0) {
          Button('恢复教务系统原安排')
            .width('100%')
            .height(40)
            .margin({ top: 10 })
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .fontColor(this.palette().textPrimary)
            .fontSize(13)
            .onClick(() => {
              this.handleRestoreSchoolCourse(course);
            })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 520 })
      .padding({ left: 20, right: 20, top: 20, bottom: this.getBottomSafeVp() + 20 })
      .borderRadius({ topLeft: 20, topRight: 20 })
      .backgroundColor(this.palette().bgSurface)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildStatusTag(text: string, fg: string, bg: string) {
    Text(text)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(fg)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .borderRadius(8)
      .backgroundColor(bg)
  }

  @Builder
  private buildDetailRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(this.palette().textMuted)
        .width(74)
      Text(value)
        .fontSize(14)
        .fontColor(this.palette().textPrimary)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }

  @Builder
  private buildWeekPickerModal() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.showWeekPicker = false;
        })

      Column() {
        Row() {
          Text('切换周次')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Blank()
          Text('回到本周')
            .fontSize(13)
            .fontColor(this.palette().accent)
            .onClick(() => {
              this.jumpToToday();
            })
        }
        .width('100%')
        .margin({ bottom: 14 })

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(this.weekNumbers, (w: number) => {
            Text(`第 ${w} 周`)
              .fontSize(13)
              .fontWeight(w === this.currentWeek ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(w === this.currentWeek ? '#FFFFFF' : this.palette().textPrimary)
              .width('22%')
              .height(38)
              .textAlign(TextAlign.Center)
              .margin({ right: '3%', bottom: 10 })
              .borderRadius(9)
              .backgroundColor(w === this.currentWeek ? this.palette().accent : this.palette().bgElevated)
              .onClick(() => {
                this.jumpToWeek(w);
              })
          }, (w: number) => `pick_${w}`)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: 520 })
      .padding({ left: 18, right: 12, top: 18, bottom: this.getBottomSafeVp() + 18 })
      .borderRadius({ topLeft: 20, topRight: 20 })
      .backgroundColor(this.palette().bgSurface)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildCourseEditorModal() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.showEditorSheet = false;
        })

      Scroll() {
        Column() {
          Row() {
            Text(this.editorIsEdit ? '单次调课 / 编辑课程' : '添加手动课程（实验 / 课设）')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Blank()
            Text('关闭')
              .fontSize(14)
              .fontColor(this.palette().textMuted)
              .onClick(() => {
                this.showEditorSheet = false;
              })
          }
          .width('100%')
          .margin({ bottom: 14 })

          this.buildEditorField('课程名称', '例如：大学物理实验', this.editName, (v: string) => {
            this.editName = v;
          })
          this.buildEditorField('上课日期 (YYYY-MM-DD)', '2026-11-29', this.editDate, (v: string) => {
            this.editDate = v;
          })

          Row() {
            Column() {
              Text('开始时间 (08:00起)')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .margin({ bottom: 4 })
              TextInput({ placeholder: '14:00', text: this.editStartTime })
                .height(42)
                .borderRadius(9)
                .backgroundColor(this.palette().bgElevated)
                .fontColor(this.palette().textPrimary)
                .onChange((v: string) => {
                  this.editStartTime = v;
                })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Column() {
              Text('结束时间 (最晚22:00)')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .margin({ bottom: 4 })
              TextInput({ placeholder: '15:40', text: this.editEndTime })
                .height(42)
                .borderRadius(9)
                .backgroundColor(this.palette().bgElevated)
                .fontColor(this.palette().textPrimary)
                .onChange((v: string) => {
                  this.editEndTime = v;
                })
            }
            .layoutWeight(1)
            .margin({ left: 10 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .margin({ bottom: 10 })

          if (!this.editorIsEdit) {
            Row() {
              Column() {
                Text('起始周次')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
                  .margin({ bottom: 4 })
                TextInput({ placeholder: '1', text: this.editWeekStart })
                  .type(InputType.Number)
                  .height(42)
                  .borderRadius(9)
                  .backgroundColor(this.palette().bgElevated)
                  .fontColor(this.palette().textPrimary)
                  .onChange((v: string) => {
                    this.editWeekStart = v;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column() {
                Text('结束周次（支持批量）')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
                  .margin({ bottom: 4 })
                TextInput({ placeholder: '1', text: this.editWeekEnd })
                  .type(InputType.Number)
                  .height(42)
                  .borderRadius(9)
                  .backgroundColor(this.palette().bgElevated)
                  .fontColor(this.palette().textPrimary)
                  .onChange((v: string) => {
                    this.editWeekEnd = v;
                  })
              }
              .layoutWeight(1)
              .margin({ left: 10 })
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .margin({ bottom: 10 })
          }

          this.buildEditorField('任课教师（多个用顿号隔开）', '例如：张老师', this.editTeachers, (v: string) => {
            this.editTeachers = v;
          })
          this.buildEditorField('上课地点', '例如：厚德馆 B204', this.editRooms, (v: string) => {
            this.editRooms = v;
          })
          this.buildEditorField('备注（可选）', '例如：带实验报告与计算器', this.editNotes, (v: string) => {
            this.editNotes = v;
          })

          Button('保存课程安排')
            .width('100%')
            .height(44)
            .margin({ top: 10 })
            .borderRadius(11)
            .backgroundColor(this.palette().accent)
            .fontColor('#FFFFFF')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .onClick(() => {
              this.handleSaveCourseEdit();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 20, bottom: this.getBottomSafeVp() + 24 })
        .borderRadius({ topLeft: 20, topRight: 20 })
        .backgroundColor(this.palette().bgSurface)
      }
      .constraintSize({ maxHeight: '88%', maxWidth: 520 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildEditorField(
    label: string,
    placeholder: string,
    val: string,
    onChange: (v: string) => void
  ) {
    Column() {
      Text(label)
        .fontSize(12)
        .fontColor(this.palette().textSecondary)
        .margin({ bottom: 4 })
      TextInput({ placeholder: placeholder, text: val })
        .height(42)
        .borderRadius(9)
        .backgroundColor(this.palette().bgElevated)
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textMuted)
        .onChange((v: string) => {
          onChange(v);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: 10 })
  }

  @Builder
  private buildSettingsModal() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.showSettingsSheet = false;
        })

      Scroll() {
        Column() {
          Row() {
            Text('课表设置与学期管理')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Blank()
            Text('关闭')
              .fontSize(14)
              .fontColor(this.palette().textMuted)
              .onClick(() => {
                this.showSettingsSheet = false;
              })
          }
          .width('100%')
          .margin({ bottom: 14 })

          // Account status
          Column() {
            Row() {
              Text(`当前学号：${this.savedLogin !== null ? this.savedLogin.account : '离线备份模式'}`)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
                .layoutWeight(1)
              Text('v2.0.4')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette().accent)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor(this.palette().accentSoft)
            }
            .width('100%')
            if (this.stored !== null) {
              Text(`上次同步：${formatTimestamp(this.stored.snapshot.successfulAt)} · 共 ${this.stored.snapshot.occurrenceCount} 次课`)
                .fontSize(12)
                .fontColor(this.palette().textMuted)
                .margin({ top: 4 })
            }
          }
          .width('100%')
          .padding(14)
          .borderRadius(12)
          .backgroundColor(this.palette().bgElevated)
          .alignItems(HorizontalAlign.Start)

          // Theme switcher
          Text('外观主题')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 16, bottom: 8 })
          Row() {
            this.buildThemeBtn('跟随系统', 'system')
            this.buildThemeBtn('浅色', 'light')
            this.buildThemeBtn('深色', 'dark')
          }
          .width('100%')

          // Local saved semesters
          Text('本机已保存学期')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 16, bottom: 8 })
          ForEach(this.savedSnapshots, (snap: SnapshotRow) => {
            Row() {
              Column() {
                Text(snap.semesterLabel)
                  .fontSize(14)
                  .fontWeight(snap.id === this.currentKey ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.palette().textPrimary)
                Text(`${snap.businessName} · ${snap.startDate} 至 ${snap.endDate}`)
                  .fontSize(11)
                  .fontColor(this.palette().textMuted)
                  .margin({ top: 2 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (snap.id === this.currentKey) {
                Text('当前')
                  .fontSize(11)
                  .fontColor(this.palette().accent)
              }
            }
            .width('100%')
            .padding(12)
            .margin({ bottom: 8 })
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .onClick(() => {
              this.handleSwitchLocalSnapshot(snap);
            })
          }, (snap: SnapshotRow) => snap.id)

          if (this.savedLogin !== null) {
            Button(this.busy ? '加载中…' : '从教务拉取历史 / 其他学期')
              .width('100%')
              .height(40)
              .margin({ top: 4 })
              .borderRadius(10)
              .backgroundColor(this.palette().accentSoft)
              .fontColor(this.palette().accent)
              .fontSize(13)
              .enabled(!this.busy)
              .onClick(() => {
                this.handleLoadRemoteSemesters();
              })
          }

          if (this.remoteSemesters.length > 0) {
            Column() {
              ForEach(this.remoteSemesters, (opt: SemesterOption) => {
                Row() {
                  Text(`${opt.semester.label} (${opt.business.name})`)
                    .fontSize(13)
                    .fontColor(this.palette().textPrimary)
                    .layoutWeight(1)
                  Text(opt.saved ? '切换' : '下载')
                    .fontSize(12)
                    .fontColor(this.palette().accent)
                }
                .width('100%')
                .padding({ top: 9, bottom: 9, left: 10, right: 10 })
                .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })
                .onClick(() => {
                  this.handleSwitchOrPullSemester(opt);
                })
              }, (opt: SemesterOption) => opt.key)
            }
            .width('100%')
            .margin({ top: 8 })
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
          }

          // Backup & Portal actions
          Text('数据备份与教务网页')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 16, bottom: 8 })

          Row() {
            Button('导出 JSON 备份')
              .layoutWeight(1)
              .height(40)
              .borderRadius(10)
              .backgroundColor(this.palette().bgElevated)
              .fontColor(this.palette().textPrimary)
              .fontSize(13)
              .onClick(() => {
                this.handleExportBackup();
              })

            Button('恢复 JSON 备份')
              .layoutWeight(1)
              .height(40)
              .margin({ left: 10 })
              .borderRadius(10)
              .backgroundColor(this.palette().bgElevated)
              .fontColor(this.palette().textPrimary)
              .fontSize(13)
              .onClick(() => {
                this.handlePickBackup();
              })
          }
          .width('100%')

          Button('打开安理教务网页版（兜底查看）')
            .width('100%')
            .height(40)
            .margin({ top: 10 })
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .fontColor(this.palette().textPrimary)
            .fontSize(13)
            .onClick(() => {
              this.showSettingsSheet = false;
              router.pushUrl({ url: 'pages/SchoolPortalPage' });
            })

          Button('退出账号并清除本机数据')
            .width('100%')
            .height(42)
            .margin({ top: 14 })
            .borderRadius(10)
            .backgroundColor(this.palette().dangerSoft)
            .fontColor(this.palette().danger)
            .fontSize(14)
            .onClick(() => {
              this.handleSignOut();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 20, bottom: this.getBottomSafeVp() + 24 })
        .borderRadius({ topLeft: 20, topRight: 20 })
        .backgroundColor(this.palette().bgSurface)
        .alignItems(HorizontalAlign.Start)
      }
      .constraintSize({ maxHeight: '88%', maxWidth: 520 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildThemeBtn(label: string, mode: ThemeMode) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.themeMode === mode ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.themeMode === mode ? '#FFFFFF' : this.palette().textPrimary)
      .layoutWeight(1)
      .height(36)
      .textAlign(TextAlign.Center)
      .margin({ right: mode === 'dark' ? 0 : 8 })
      .borderRadius(9)
      .backgroundColor(this.themeMode === mode ? this.palette().accent : this.palette().bgElevated)
      .onClick(() => {
        this.handleThemeChange(mode);
      })
  }

  @Builder
  private buildBackupPreviewModal(preview: BackupPreview) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#77000000')
        .onClick(() => {
          this.backupPreview = null;
        })

      Column() {
        Text('确认恢复课表备份？')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
        Text(`导出时间：${formatTimestamp(preview.createdAt)}\n包含学期：${preview.semesterLabels.join('、')}\n学校课程记录：${preview.courseCount} 条\n个人调课 / 手动课程：${preview.changeCount} 条`)
          .fontSize(13)
          .lineHeight(22)
          .fontColor(this.palette().textSecondary)
          .margin({ top: 10 })

        Row() {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .borderRadius(10)
            .backgroundColor(this.palette().bgElevated)
            .fontColor(this.palette().textPrimary)
            .fontSize(14)
            .onClick(() => {
              this.backupPreview = null;
            })

          Button('覆盖恢复')
            .layoutWeight(1)
            .height(40)
            .margin({ left: 10 })
            .borderRadius(10)
            .backgroundColor(this.palette().accent)
            .fontColor('#FFFFFF')
            .fontSize(14)
            .onClick(() => {
              this.handleConfirmRestoreBackup();
            })
        }
        .width('100%')
        .margin({ top: 16 })
      }
      .width('86%')
      .constraintSize({ maxWidth: 460 })
      .padding(20)
      .borderRadius(16)
      .backgroundColor(this.palette().bgSurface)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
