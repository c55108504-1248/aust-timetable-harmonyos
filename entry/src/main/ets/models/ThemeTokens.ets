export interface AppPalette {
  bgPage: string;
  bgSurface: string;
  bgElevated: string;
  borderSubtle: string;
  gridLine: string;
  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  accent: string;
  accentSoft: string;
  todayBg: string;
  todayText: string;
  danger: string;
  dangerSoft: string;
  nowLine: string;
}

export interface CourseColorToken {
  bg: string;
  border: string;
  title: string;
  meta: string;
}

const LIGHT_PALETTE: AppPalette = {
  bgPage: '#F5F7FA',
  bgSurface: '#FFFFFF',
  bgElevated: '#EDF2F9',
  borderSubtle: '#E2E8F0',
  gridLine: '#EAEFF5',
  textPrimary: '#0F172A',
  textSecondary: '#475569',
  textMuted: '#94A3B8',
  accent: '#1A63EB',
  accentSoft: '#EBF2FF',
  todayBg: '#1A63EB',
  todayText: '#FFFFFF',
  danger: '#DC2626',
  dangerSoft: '#FEE2E2',
  nowLine: '#EF4444'
};

const DARK_PALETTE: AppPalette = {
  bgPage: '#0B1018',
  bgSurface: '#131A26',
  bgElevated: '#1C2636',
  borderSubtle: '#263246',
  gridLine: '#1D2738',
  textPrimary: '#F1F5F9',
  textSecondary: '#CBD5E1',
  textMuted: '#64748B',
  accent: '#4F8CFF',
  accentSoft: '#1A2B4C',
  todayBg: '#3B82F6',
  todayText: '#FFFFFF',
  danger: '#F87171',
  dangerSoft: '#3B1820',
  nowLine: '#FB7185'
};

const LIGHT_COURSE_COLORS: CourseColorToken[] = [
  { bg: '#EBF3FF', border: '#93C5FD', title: '#1E3A8A', meta: '#3B5998' },
  { bg: '#ECFDF5', border: '#6EE7B7', title: '#065F46', meta: '#047857' },
  { bg: '#FFF7ED', border: '#FDBA74', title: '#9A3412', meta: '#C2410C' },
  { bg: '#F5F3FF', border: '#C4B5FD', title: '#4C1D95', meta: '#6D28D9' },
  { bg: '#FDF2F8', border: '#F9A8D4', title: '#831843', meta: '#BE185D' },
  { bg: '#ECFEFF', border: '#67E8F9', title: '#155E75', meta: '#0E7490' },
  { bg: '#FEFCE8', border: '#FDE047', title: '#713F12', meta: '#A16207' },
  { bg: '#F1F5F9', border: '#CBD5E1', title: '#1E293B', meta: '#475569' }
];

const DARK_COURSE_COLORS: CourseColorToken[] = [
  { bg: '#172540', border: '#2D4B82', title: '#BFDBFE', meta: '#93C5FD' },
  { bg: '#112D24', border: '#1E5A46', title: '#A7F3D0', meta: '#6EE7B7' },
  { bg: '#331E12', border: '#6E3E1E', title: '#FED7AA', meta: '#FDBA74' },
  { bg: '#251C3D', border: '#4D3882', title: '#DDD6FE', meta: '#C4B5FD' },
  { bg: '#351728', border: '#6D2851', title: '#FBCFE8', meta: '#F9A8D4' },
  { bg: '#102D35', border: '#1D5B6B', title: '#A5F3FC', meta: '#67E8F9' },
  { bg: '#302A12', border: '#69591D', title: '#FEF08A', meta: '#FDE047' },
  { bg: '#1E2736', border: '#3A4A63', title: '#E2E8F0', meta: '#94A3B8' }
];

export function getAppPalette(isDark: boolean): AppPalette {
  return isDark ? DARK_PALETTE : LIGHT_PALETTE;
}

export function getCourseColor(courseName: string, isDark: boolean): CourseColorToken {
  let hash: number = 0;
  for (let i = 0; i < courseName.length; i++) {
    hash = ((hash << 5) - hash + courseName.charCodeAt(i)) | 0;
  }
  const palette: CourseColorToken[] = isDark ? DARK_COURSE_COLORS : LIGHT_COURSE_COLORS;
  const idx: number = Math.abs(hash) % palette.length;
  return palette[idx];
}
