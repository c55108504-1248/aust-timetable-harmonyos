export class SchoolFailure extends Error {
  public readonly detail: string;

  constructor(message: string, detail: string = '') {
    super(message);
    this.name = 'SchoolFailure';
    this.detail = detail;
  }
}

export class SchoolSessionExpired extends SchoolFailure {
  constructor(detail: string = '') {
    super('登录已失效，请重新登录。', detail);
    this.name = 'SchoolSessionExpired';
  }
}

export interface SchoolSession {
  token: string;
  secret: string;
  identity: string;
}

export interface SavedLogin {
  account: string;
  password: string;
  session: SchoolSession;
}

export interface BusinessType {
  id: string;
  name: string;
}

export interface Semester {
  id: string;
  label: string;
  startDate: string; // YYYY-MM-DD
  endDate: string;   // YYYY-MM-DD
  weekStart: number; // 1 = Monday, 7 = Sunday
}

export interface SemesterCatalog {
  currentId: string;
  semesters: Semester[];
}

export interface DateRange {
  start: string; // YYYY-MM-DD
  end: string;   // YYYY-MM-DD
}

export interface SchoolCourse {
  lessonId: string;
  name: string;
  date: string;       // YYYY-MM-DD
  startMinute: number; // minutes since 00:00 (e.g. 480 for 08:00)
  endMinute: number;   // minutes since 00:00 (e.g. 580 for 09:40)
  teachers: string[];
  rooms: string[];
  localId: string;     // empty string for unedited school occurrence
  originalKey: string; // composite key if overriding a school occurrence
  notes: string;
  manual: boolean;     // true if added manually
  modified: boolean;   // true if edited locally from a school course
}

export interface SnapshotRow {
  id: string; // semesterKey(businessId, semesterId)
  ownerKey: string;
  businessId: string;
  businessName: string;
  semesterId: string;
  semesterLabel: string;
  startDate: string;
  endDate: string;
  weekStart: number;
  weekCount: number;
  occurrenceCount: number;
  successfulAt: number;
}

export interface CourseRow {
  snapshotId: string;
  lessonId: string;
  date: string;
  startMinute: number;
  endMinute: number;
  name: string;
  teachersJson: string;
  roomsJson: string;
}

export interface LocalChangePayload {
  lessonId: string;
  name: string;
  date: string;
  startMinute: number;
  endMinute: number;
  teachers: string[];
  rooms: string[];
  notes: string;
  manual: boolean;
}

export interface LocalChangeRow {
  id: string;
  scope: string; // semesterKey
  originalKey: string; // empty string if manual addition
  deleted: boolean;
  payload: string; // JSON string of LocalChangePayload (or empty if deleted)
}

export interface StoredSemester {
  snapshot: SnapshotRow;
  schoolCourses: SchoolCourse[];
  localChanges: LocalChangeRow[];
}

export interface SemesterOption {
  business: BusinessType;
  semester: Semester;
  key: string;
  saved: boolean;
}

export interface TimetableBackupData {
  createdAt: number;
  currentKey: string;
  snapshots: SnapshotRow[];
  courses: CourseRow[];
  changes: LocalChangeRow[];
}

export interface BackupEnvelope {
  format: string;
  version: number;
  checksum: string;
  payload: string;
}

export interface BackupPreview {
  createdAt: number;
  semesterLabels: string[];
  courseCount: number;
  changeCount: number;
  data: TimetableBackupData;
}

export type ThemeMode = 'system' | 'light' | 'dark';

export interface CourseEditDraft {
  isEdit: boolean;
  editingCourse: SchoolCourse | null;
  name: string;
  date: string;
  startTime: string;
  endTime: string;
  teachersText: string;
  roomsText: string;
  notes: string;
  weekStartNum: number;
  weekEndNum: number;
}

export function buildSemesterKey(businessId: string, semesterId: string): string {
  return `${businessId.length}:${businessId}${semesterId}`;
}

export function buildOccurrenceKey(
  lessonId: string,
  date: string,
  startMinute: number,
  endMinute: number
): string {
  return `${lessonId}|${date}|${startMinute}|${endMinute}`;
}

// ---------- Grades ----------
export interface ExamGradeSubItem {
  type: string;
  scoreText: string;
  passed: boolean;
}

export interface CourseGradeItem {
  lessonId: string;
  courseName: string;
  courseCredit: string;
  courseGp: string;
  scoreText: string;
  passed: boolean;
  subGrades: ExamGradeSubItem[];
}

export interface SemesterGradeGroup {
  semesterId: string;
  semesterLabel: string;
  semesterGp: string;
  semesterCredits: string;
  lessons: CourseGradeItem[];
}

export interface GradeReport {
  totalGp: string;
  totalCredits: string;
  semesters: SemesterGradeGroup[];
}

// ---------- Free Classrooms ----------
export interface BuildingItem {
  id: string;
  name: string;
}

export interface CampusItem {
  id: string;
  name: string;
  buildings: BuildingItem[];
}

export interface ClassroomOccupancy {
  roomName: string;
  campusName: string;
  buildingName: string;
  floor: string;
  roomCapacity: string;
  roomType: string;
  occupyUnits: boolean[]; // true = occupied, false = free
}

export interface BuildingOccupancyDay {
  date: string;
  maxUnit: number;
  rooms: ClassroomOccupancy[];
}

// ---------- Exam Schedule ----------
export interface ExamTaskItem {
  courseName: string;
  date: string;
  timeStart: string;
  timeEnd: string;
  placeName: string;
  examTypeName: string;
  finished: boolean;
}

