import { relationalStore } from '@kit.ArkData';
import common from '@ohos.app.ability.common';
import {
  CourseRow,
  LocalChangePayload,
  LocalChangeRow,
  SchoolCourse,
  SchoolFailure,
  Semester,
  SnapshotRow,
  StoredSemester,
  ThemeMode,
  TimetableBackupData,
  buildOccurrenceKey,
  buildSemesterKey
} from '../models/TimetableModels';
import { sortCourses } from '../models/DateTimeUtils';
import { SemesterDownloadResult } from './SchoolApi';

export class TimetableStore {
  private store: relationalStore.RdbStore | null = null;

  public async init(context: common.UIAbilityContext): Promise<void> {
    if (this.store !== null) {
      return;
    }
    const config: relationalStore.StoreConfig = {
      name: 'shike_timetable.db',
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const rdb: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    await rdb.executeSql(
      'CREATE TABLE IF NOT EXISTS school_snapshot (' +
      'id TEXT PRIMARY KEY NOT NULL, ' +
      'ownerKey TEXT NOT NULL, ' +
      'businessId TEXT NOT NULL, ' +
      'businessName TEXT NOT NULL, ' +
      'semesterId TEXT NOT NULL, ' +
      'semesterLabel TEXT NOT NULL, ' +
      'startDate TEXT NOT NULL, ' +
      'endDate TEXT NOT NULL, ' +
      'weekStart INTEGER NOT NULL, ' +
      'weekCount INTEGER NOT NULL, ' +
      'occurrenceCount INTEGER NOT NULL, ' +
      'successfulAt INTEGER NOT NULL)'
    );
    await rdb.executeSql(
      'CREATE TABLE IF NOT EXISTS school_courses (' +
      'snapshotId TEXT NOT NULL, ' +
      'lessonId TEXT NOT NULL, ' +
      'date TEXT NOT NULL, ' +
      'startMinute INTEGER NOT NULL, ' +
      'endMinute INTEGER NOT NULL, ' +
      'name TEXT NOT NULL, ' +
      'teachersJson TEXT NOT NULL, ' +
      'roomsJson TEXT NOT NULL, ' +
      'PRIMARY KEY(snapshotId, lessonId, date, startMinute, endMinute))'
    );
    await rdb.executeSql(
      'CREATE TABLE IF NOT EXISTS local_changes (' +
      'id TEXT PRIMARY KEY NOT NULL, ' +
      'scope TEXT NOT NULL, ' +
      'originalKey TEXT NOT NULL, ' +
      'deleted INTEGER NOT NULL, ' +
      'payload TEXT NOT NULL)'
    );
    await rdb.executeSql(
      'CREATE TABLE IF NOT EXISTS timetable_meta (' +
      'k TEXT PRIMARY KEY NOT NULL, ' +
      'v TEXT NOT NULL)'
    );
    this.store = rdb;
  }

  private requireStore(): relationalStore.RdbStore {
    if (this.store === null) {
      throw new SchoolFailure('本地课表数据库尚未初始化。');
    }
    return this.store;
  }

  public async getMeta(key: string): Promise<string> {
    const db: relationalStore.RdbStore = this.requireStore();
    const rs: relationalStore.ResultSet = await db.querySql('SELECT v FROM timetable_meta WHERE k = ?', [key]);
    try {
      if (rs.goToFirstRow()) {
        return rs.getString(0);
      }
      return '';
    } finally {
      rs.close();
    }
  }

  public async setMeta(key: string, value: string): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    await db.executeSql('INSERT OR REPLACE INTO timetable_meta (k, v) VALUES (?, ?)', [key, value]);
  }

  public async getThemeMode(): Promise<ThemeMode> {
    const raw: string = await this.getMeta('theme_mode');
    if (raw === 'light' || raw === 'dark' || raw === 'system') {
      return raw;
    }
    return 'system';
  }

  public async setThemeMode(mode: ThemeMode): Promise<void> {
    await this.setMeta('theme_mode', mode);
  }

  public async getCurrentKey(): Promise<string> {
    return await this.getMeta('current_key');
  }

  public async setCurrentKey(key: string): Promise<void> {
    await this.setMeta('current_key', key);
  }

  public async listSnapshots(): Promise<SnapshotRow[]> {
    const db: relationalStore.RdbStore = this.requireStore();
    const rs: relationalStore.ResultSet = await db.querySql(
      'SELECT id, ownerKey, businessId, businessName, semesterId, semesterLabel, startDate, endDate, weekStart, weekCount, occurrenceCount, successfulAt ' +
      'FROM school_snapshot ORDER BY startDate DESC'
    );
    const list: SnapshotRow[] = [];
    try {
      while (rs.goToNextRow()) {
        const row: SnapshotRow = {
          id: rs.getString(0),
          ownerKey: rs.getString(1),
          businessId: rs.getString(2),
          businessName: rs.getString(3),
          semesterId: rs.getString(4),
          semesterLabel: rs.getString(5),
          startDate: rs.getString(6),
          endDate: rs.getString(7),
          weekStart: rs.getLong(8),
          weekCount: rs.getLong(9),
          occurrenceCount: rs.getLong(10),
          successfulAt: rs.getLong(11)
        };
        list.push(row);
      }
    } finally {
      rs.close();
    }
    return list;
  }

  public async loadSemester(snapshotId: string): Promise<StoredSemester | null> {
    const snapshots: SnapshotRow[] = await this.listSnapshots();
    let target: SnapshotRow | null = null;
    for (let i = 0; i < snapshots.length; i++) {
      if (snapshots[i].id === snapshotId) {
        target = snapshots[i];
        break;
      }
    }
    if (target === null) {
      return null;
    }
    const db: relationalStore.RdbStore = this.requireStore();
    const courses: SchoolCourse[] = [];
    const rsC: relationalStore.ResultSet = await db.querySql(
      'SELECT lessonId, date, startMinute, endMinute, name, teachersJson, roomsJson ' +
      'FROM school_courses WHERE snapshotId = ? ORDER BY date ASC, startMinute ASC',
      [snapshotId]
    );
    try {
      while (rsC.goToNextRow()) {
        const teachers: string[] = JSON.parse(rsC.getString(5)) as string[];
        const rooms: string[] = JSON.parse(rsC.getString(6)) as string[];
        const course: SchoolCourse = {
          lessonId: rsC.getString(0),
          date: rsC.getString(1),
          startMinute: rsC.getLong(2),
          endMinute: rsC.getLong(3),
          name: rsC.getString(4),
          teachers: teachers,
          rooms: rooms,
          localId: '',
          originalKey: '',
          notes: '',
          manual: false,
          modified: false
        };
        courses.push(course);
      }
    } finally {
      rsC.close();
    }

    const changes: LocalChangeRow[] = await this.listChangesForScope(snapshotId);
    const stored: StoredSemester = {
      snapshot: target,
      schoolCourses: courses,
      localChanges: changes
    };
    return stored;
  }

  public async loadActiveSemester(): Promise<StoredSemester | null> {
    const curKey: string = await this.getCurrentKey();
    if (curKey.length > 0) {
      const active: StoredSemester | null = await this.loadSemester(curKey);
      if (active !== null) {
        return active;
      }
    }
    const all: SnapshotRow[] = await this.listSnapshots();
    if (all.length === 0) {
      return null;
    }
    await this.setCurrentKey(all[0].id);
    return await this.loadSemester(all[0].id);
  }

  public async saveSemesterDownload(
    ownerAccount: string,
    download: SemesterDownloadResult,
    setAsCurrent: boolean
  ): Promise<StoredSemester> {
    const db: relationalStore.RdbStore = this.requireStore();
    const key: string = buildSemesterKey(download.business.id, download.semester.id);
    const now: number = Date.now();

    db.beginTransaction();
    try {
      await db.executeSql(
        'INSERT OR REPLACE INTO school_snapshot ' +
        '(id, ownerKey, businessId, businessName, semesterId, semesterLabel, startDate, endDate, weekStart, weekCount, occurrenceCount, successfulAt) ' +
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          key,
          ownerAccount,
          download.business.id,
          download.business.name,
          download.semester.id,
          download.semester.label,
          download.semester.startDate,
          download.semester.endDate,
          download.semester.weekStart,
          download.weekCount,
          download.courses.length,
          now
        ]
      );
      await db.executeSql('DELETE FROM school_courses WHERE snapshotId = ?', [key]);
      for (let i = 0; i < download.courses.length; i++) {
        const c: SchoolCourse = download.courses[i];
        await db.executeSql(
          'INSERT OR REPLACE INTO school_courses ' +
          '(snapshotId, lessonId, date, startMinute, endMinute, name, teachersJson, roomsJson) ' +
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          [
            key,
            c.lessonId,
            c.date,
            c.startMinute,
            c.endMinute,
            c.name,
            JSON.stringify(c.teachers),
            JSON.stringify(c.rooms)
          ]
        );
      }
      if (setAsCurrent) {
        await db.executeSql('INSERT OR REPLACE INTO timetable_meta (k, v) VALUES (?, ?)', ['current_key', key]);
      }
      db.commit();
    } catch (err) {
      db.rollBack();
      throw new SchoolFailure('保存本地课表失败。', String(err));
    }

    const loaded: StoredSemester | null = await this.loadSemester(key);
    if (loaded === null) {
      throw new SchoolFailure('课表已保存但读取失败。');
    }
    return loaded;
  }

  public async listChangesForScope(scope: string): Promise<LocalChangeRow[]> {
    const db: relationalStore.RdbStore = this.requireStore();
    const rs: relationalStore.ResultSet = await db.querySql(
      'SELECT id, scope, originalKey, deleted, payload FROM local_changes WHERE scope = ? ORDER BY id ASC',
      [scope]
    );
    const list: LocalChangeRow[] = [];
    try {
      while (rs.goToNextRow()) {
        const row: LocalChangeRow = {
          id: rs.getString(0),
          scope: rs.getString(1),
          originalKey: rs.getString(2),
          deleted: rs.getLong(3) !== 0,
          payload: rs.getString(4)
        };
        list.push(row);
      }
    } finally {
      rs.close();
    }
    return list;
  }

  public async putLocalChange(change: LocalChangeRow): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    await db.executeSql(
      'INSERT OR REPLACE INTO local_changes (id, scope, originalKey, deleted, payload) VALUES (?, ?, ?, ?, ?)',
      [change.id, change.scope, change.originalKey, change.deleted ? 1 : 0, change.payload]
    );
  }

  public async putLocalChanges(changes: LocalChangeRow[]): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    db.beginTransaction();
    try {
      for (let i = 0; i < changes.length; i++) {
        const ch: LocalChangeRow = changes[i];
        await db.executeSql(
          'INSERT OR REPLACE INTO local_changes (id, scope, originalKey, deleted, payload) VALUES (?, ?, ?, ?, ?)',
          [ch.id, ch.scope, ch.originalKey, ch.deleted ? 1 : 0, ch.payload]
        );
      }
      db.commit();
    } catch (err) {
      db.rollBack();
      throw new SchoolFailure('写入本地调课记录失败。', String(err));
    }
  }

  public async deleteLocalChange(id: string): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    await db.executeSql('DELETE FROM local_changes WHERE id = ?', [id]);
  }

  public async clearAllTimetableData(): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    db.beginTransaction();
    try {
      await db.executeSql('DELETE FROM school_courses');
      await db.executeSql('DELETE FROM school_snapshot');
      await db.executeSql('DELETE FROM local_changes');
      await db.executeSql('DELETE FROM timetable_meta WHERE k = ?', ['current_key']);
      db.commit();
    } catch (err) {
      db.rollBack();
      throw new SchoolFailure('清空本地课表失败。', String(err));
    }
  }

  public async exportBackupData(): Promise<TimetableBackupData> {
    const db: relationalStore.RdbStore = this.requireStore();
    const snapshots: SnapshotRow[] = await this.listSnapshots();
    if (snapshots.length === 0) {
      throw new SchoolFailure('当前没有可备份的课表数据。');
    }
    const currentKey: string = await this.getCurrentKey() || snapshots[0].id;

    const courses: CourseRow[] = [];
    const rsC: relationalStore.ResultSet = await db.querySql(
      'SELECT snapshotId, lessonId, date, startMinute, endMinute, name, teachersJson, roomsJson FROM school_courses'
    );
    try {
      while (rsC.goToNextRow()) {
        const row: CourseRow = {
          snapshotId: rsC.getString(0),
          lessonId: rsC.getString(1),
          date: rsC.getString(2),
          startMinute: rsC.getLong(3),
          endMinute: rsC.getLong(4),
          name: rsC.getString(5),
          teachersJson: rsC.getString(6),
          roomsJson: rsC.getString(7)
        };
        courses.push(row);
      }
    } finally {
      rsC.close();
    }

    const changes: LocalChangeRow[] = [];
    const rsL: relationalStore.ResultSet = await db.querySql(
      'SELECT id, scope, originalKey, deleted, payload FROM local_changes'
    );
    try {
      while (rsL.goToNextRow()) {
        const row: LocalChangeRow = {
          id: rsL.getString(0),
          scope: rsL.getString(1),
          originalKey: rsL.getString(2),
          deleted: rsL.getLong(3) !== 0,
          payload: rsL.getString(4)
        };
        changes.push(row);
      }
    } finally {
      rsL.close();
    }

    const data: TimetableBackupData = {
      createdAt: Date.now(),
      currentKey,
      snapshots,
      courses,
      changes
    };
    return data;
  }

  public async restoreBackupData(data: TimetableBackupData): Promise<void> {
    const db: relationalStore.RdbStore = this.requireStore();
    db.beginTransaction();
    try {
      await db.executeSql('DELETE FROM school_courses');
      await db.executeSql('DELETE FROM school_snapshot');
      await db.executeSql('DELETE FROM local_changes');

      for (let i = 0; i < data.snapshots.length; i++) {
        const s: SnapshotRow = data.snapshots[i];
        await db.executeSql(
          'INSERT OR REPLACE INTO school_snapshot ' +
          '(id, ownerKey, businessId, businessName, semesterId, semesterLabel, startDate, endDate, weekStart, weekCount, occurrenceCount, successfulAt) ' +
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            s.id, s.ownerKey, s.businessId, s.businessName, s.semesterId, s.semesterLabel,
            s.startDate, s.endDate, s.weekStart, s.weekCount, s.occurrenceCount, s.successfulAt
          ]
        );
      }
      for (let i = 0; i < data.courses.length; i++) {
        const c: CourseRow = data.courses[i];
        await db.executeSql(
          'INSERT OR REPLACE INTO school_courses ' +
          '(snapshotId, lessonId, date, startMinute, endMinute, name, teachersJson, roomsJson) ' +
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          [c.snapshotId, c.lessonId, c.date, c.startMinute, c.endMinute, c.name, c.teachersJson, c.roomsJson]
        );
      }
      for (let i = 0; i < data.changes.length; i++) {
        const ch: LocalChangeRow = data.changes[i];
        await db.executeSql(
          'INSERT OR REPLACE INTO local_changes (id, scope, originalKey, deleted, payload) VALUES (?, ?, ?, ?, ?)',
          [ch.id, ch.scope, ch.originalKey, ch.deleted ? 1 : 0, ch.payload]
        );
      }
      await db.executeSql('INSERT OR REPLACE INTO timetable_meta (k, v) VALUES (?, ?)', ['current_key', data.currentKey]);
      db.commit();
    } catch (err) {
      db.rollBack();
      throw new SchoolFailure('恢复备份数据失败，原有课表未受损。', String(err));
    }
  }
}

export function snapshotToSemester(s: SnapshotRow): Semester {
  const sem: Semester = {
    id: s.semesterId,
    label: s.semesterLabel,
    startDate: s.startDate,
    endDate: s.endDate,
    weekStart: s.weekStart
  };
  return sem;
}

export function mergeEffectiveCourses(stored: StoredSemester): SchoolCourse[] {
  const overrideMap: Map<string, LocalChangeRow> = new Map<string, LocalChangeRow>();
  const manualList: LocalChangeRow[] = [];

  for (let i = 0; i < stored.localChanges.length; i++) {
    const ch: LocalChangeRow = stored.localChanges[i];
    if (ch.originalKey.length > 0) {
      overrideMap.set(ch.originalKey, ch);
    } else if (!ch.deleted) {
      manualList.push(ch);
    }
  }

  const merged: SchoolCourse[] = [];
  for (let i = 0; i < stored.schoolCourses.length; i++) {
    const c: SchoolCourse = stored.schoolCourses[i];
    const key: string = buildOccurrenceKey(c.lessonId, c.date, c.startMinute, c.endMinute);
    const ch: LocalChangeRow | undefined = overrideMap.get(key);
    if (ch === undefined) {
      merged.push(c);
    } else if (!ch.deleted && ch.payload.length > 0) {
      const p: LocalChangePayload = JSON.parse(ch.payload) as LocalChangePayload;
      const edited: SchoolCourse = {
        lessonId: p.lessonId,
        name: p.name,
        date: p.date,
        startMinute: p.startMinute,
        endMinute: p.endMinute,
        teachers: p.teachers,
        rooms: p.rooms,
        localId: ch.id,
        originalKey: ch.originalKey,
        notes: p.notes,
        manual: false,
        modified: true
      };
      merged.push(edited);
    }
  }

  for (let i = 0; i < manualList.length; i++) {
    const ch: LocalChangeRow = manualList[i];
    if (ch.payload.length > 0) {
      const p: LocalChangePayload = JSON.parse(ch.payload) as LocalChangePayload;
      const added: SchoolCourse = {
        lessonId: p.lessonId,
        name: p.name,
        date: p.date,
        startMinute: p.startMinute,
        endMinute: p.endMinute,
        teachers: p.teachers,
        rooms: p.rooms,
        localId: ch.id,
        originalKey: '',
        notes: p.notes,
        manual: true,
        modified: false
      };
      merged.push(added);
    }
  }

  return sortCourses(merged);
}
