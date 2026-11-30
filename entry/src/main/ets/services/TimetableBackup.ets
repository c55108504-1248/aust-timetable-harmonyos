import { picker, fileIo } from '@kit.CoreFileKit';
import common from '@ohos.app.ability.common';
import {
  BackupEnvelope,
  BackupPreview,
  SchoolFailure,
  TimetableBackupData
} from '../models/TimetableModels';
import { sha256Lower, utf8Decode, utf8Encode } from './SchoolProtocol';

const MAX_BACKUP_BYTES: number = 16 * 1024 * 1024;

export async function encodeBackupJson(data: TimetableBackupData): Promise<string> {
  const payload: string = JSON.stringify(data);
  const checksum: string = await sha256Lower(payload);
  const envelope: BackupEnvelope = {
    format: 'shike-timetable',
    version: 1,
    checksum: checksum,
    payload: payload
  };
  const json: string = JSON.stringify(envelope);
  if (utf8Encode(json).byteLength > MAX_BACKUP_BYTES) {
    throw new SchoolFailure('课表数据过大，暂时无法导出。');
  }
  return json;
}

export async function decodeBackupJson(rawText: string): Promise<BackupPreview> {
  let envelope: BackupEnvelope;
  try {
    envelope = JSON.parse(rawText) as BackupEnvelope;
  } catch (_e) {
    throw new SchoolFailure('备份文件不是有效的 JSON 格式。');
  }
  if (envelope.format !== 'shike-timetable') {
    throw new SchoolFailure('这不是「时课」格式的备份文件。');
  }
  if (envelope.version !== 1) {
    throw new SchoolFailure(`不支持的备份版本：v${envelope.version}。`);
  }
  if (!envelope.payload || !envelope.checksum) {
    throw new SchoolFailure('备份文件不完整。');
  }
  const actualHash: string = await sha256Lower(envelope.payload);
  if (actualHash !== envelope.checksum) {
    throw new SchoolFailure('备份文件校验失败，文件可能已损坏或被修改。');
  }

  let data: TimetableBackupData;
  try {
    data = JSON.parse(envelope.payload) as TimetableBackupData;
  } catch (_e) {
    throw new SchoolFailure('备份内容损坏，无法读取。');
  }
  if (!Array.isArray(data.snapshots) || data.snapshots.length === 0) {
    throw new SchoolFailure('备份文件中不包含任何学期课表。');
  }
  const labels: string[] = [];
  for (let i = 0; i < data.snapshots.length; i++) {
    labels.push(data.snapshots[i].semesterLabel);
  }
  const preview: BackupPreview = {
    createdAt: data.createdAt,
    semesterLabels: labels,
    courseCount: Array.isArray(data.courses) ? data.courses.length : 0,
    changeCount: Array.isArray(data.changes) ? data.changes.length : 0,
    data: data
  };
  return preview;
}

export async function exportBackupToFile(
  context: common.UIAbilityContext,
  data: TimetableBackupData
): Promise<boolean> {
  const jsonStr: string = await encodeBackupJson(data);
  const saveOptions: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
  const stamp: string = new Date().toISOString().slice(0, 10);
  saveOptions.newFileNames = [`shike-backup-${stamp}.json`];
  const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
  const uris: string[] = await documentPicker.save(saveOptions);
  if (uris.length === 0) {
    return false;
  }
  const file: fileIo.File = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  try {
    const bytes: Uint8Array = utf8Encode(jsonStr);
    fileIo.writeSync(file.fd, bytes.buffer);
  } finally {
    fileIo.closeSync(file);
  }
  return true;
}

export async function pickAndReadBackupFile(
  context: common.UIAbilityContext
): Promise<BackupPreview | null> {
  const selectOptions: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
  selectOptions.maxSelectNumber = 1;
  selectOptions.fileSuffixFilters = ['.json'];
  const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
  const uris: string[] = await documentPicker.select(selectOptions);
  if (uris.length === 0) {
    return null;
  }
  const file: fileIo.File = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
  try {
    const stat: fileIo.Stat = fileIo.statSync(file.fd);
    if (stat.size <= 0 || stat.size > MAX_BACKUP_BYTES) {
      throw new SchoolFailure('备份文件体积异常，请重新选择。');
    }
    const buf: ArrayBuffer = new ArrayBuffer(stat.size);
    fileIo.readSync(file.fd, buf);
    const text: string = utf8Decode(new Uint8Array(buf));
    return await decodeBackupJson(text);
  } finally {
    fileIo.closeSync(file);
  }
}
