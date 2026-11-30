import { BuildingItem, BuildingOccupancyDay, CampusItem, ClassroomOccupancy } from '../models/TimetableModels';
import { addDays, formatShortMonthDay, isoWeekday, todayIsoDate, weekdayShortLabel } from '../models/DateTimeUtils';
import { AppPalette, getAppPalette } from '../models/ThemeTokens';

interface SlotFilterOption {
  id: string;
  label: string;
  unitIndices: number[]; // 0-based unit indices (e.g., [0, 1] for 1-2节)
}

const SLOT_FILTERS: SlotFilterOption[] = [
  { id: 'ALL', label: '全部教室', unitIndices: [] },
  { id: 'U12', label: '1-2节空闲', unitIndices: [0, 1] },
  { id: 'U34', label: '3-4节空闲', unitIndices: [2, 3] },
  { id: 'U56', label: '5-6节空闲', unitIndices: [4, 5] },
  { id: 'U78', label: '7-8节空闲', unitIndices: [6, 7] },
  { id: 'U910', label: '9-10节空闲', unitIndices: [8, 9] }
];

@Component
export struct FreeRoomsTabView {
  @Prop campuses: CampusItem[] = [];
  @Prop selectedCampusId: string = '';
  @Prop selectedBuildingId: string = '';
  @Prop selectedDate: string = '';
  @Prop occupancy: BuildingOccupancyDay | null = null;
  @Prop loading: boolean = false;
  @Prop isDark: boolean = false;
  @Prop topSafeVp: number = 40;

  onSelectCampus: (campusId: string) => void = () => {};
  onSelectBuilding: (buildingId: string) => void = () => {};
  onSelectDate: (isoDate: string) => void = () => {};
  onRefresh: () => void = () => {};

  @State slotFilterId: string = 'ALL';
  @State roomSearch: string = '';

  private palette(): AppPalette {
    return getAppPalette(this.isDark);
  }

  private currentBuildings(): BuildingItem[] {
    for (let i = 0; i < this.campuses.length; i++) {
      if (this.campuses[i].id === this.selectedCampusId) {
        return this.campuses[i].buildings;
      }
    }
    return this.campuses.length > 0 ? this.campuses[0].buildings : [];
  }

  private getSlotOption(id: string): SlotFilterOption {
    for (let i = 0; i < SLOT_FILTERS.length; i++) {
      if (SLOT_FILTERS[i].id === id) {
        return SLOT_FILTERS[i];
      }
    }
    return SLOT_FILTERS[0];
  }

  private filteredRooms(): ClassroomOccupancy[] {
    if (this.occupancy === null) {
      return [];
    }
    const slotOpt: SlotFilterOption = this.getSlotOption(this.slotFilterId);
    const kw: string = this.roomSearch.trim().toLowerCase();
    const result: ClassroomOccupancy[] = [];

    for (let i = 0; i < this.occupancy.rooms.length; i++) {
      const r: ClassroomOccupancy = this.occupancy.rooms[i];
      if (kw.length > 0 && r.roomName.toLowerCase().indexOf(kw) < 0) {
        continue;
      }
      if (slotOpt.unitIndices.length > 0) {
        let allFree: boolean = true;
        for (let k = 0; k < slotOpt.unitIndices.length; k++) {
          const idx: number = slotOpt.unitIndices[k];
          if (idx < r.occupyUnits.length && r.occupyUnits[idx]) {
            allFree = false;
            break;
          }
        }
        if (!allFree) {
          continue;
        }
      }
      result.push(r);
    }
    return result;
  }

  private visibleUnits(room: ClassroomOccupancy): boolean[] {
    const limit: number = room.occupyUnits.length > 10 ? 12 : Math.max(room.occupyUnits.length, 10);
    const arr: boolean[] = [];
    for (let i = 0; i < limit; i++) {
      arr.push(i < room.occupyUnits.length ? room.occupyUnits[i] : false);
    }
    return arr;
  }

  private dateQuickLabel(isoDate: string): string {
    const today: string = todayIsoDate();
    if (isoDate === today) {
      return '今天';
    }
    if (isoDate === addDays(today, 1)) {
      return '明天';
    }
    if (isoDate === addDays(today, 2)) {
      return '后天';
    }
    return `${formatShortMonthDay(isoDate)} ${weekdayShortLabel(isoWeekday(isoDate))}`;
  }

  build() {
    Column() {
      // Header
      Row() {
        Column() {
          Text('空教室查询')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Text('绿格为空闲自习 · 蓝格为已占用（第1—10/12节）')
            .fontSize(11)
            .fontColor(this.palette().textMuted)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.loading ? '查询中…' : '刷新')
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
        bottom: 10,
        left: 16,
        right: 16
      })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })

      // Filters card
      Column() {
        // Date picker bar
        Row() {
          Text('‹ 前一天')
            .fontSize(12)
            .fontColor(this.palette().accent)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(8)
            .backgroundColor(this.palette().bgElevated)
            .onClick(() => {
              this.onSelectDate(addDays(this.selectedDate || todayIsoDate(), -1));
            })

          Text(`${this.selectedDate || todayIsoDate()} (${this.dateQuickLabel(this.selectedDate || todayIsoDate())})`)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.onSelectDate(todayIsoDate());
            })

          Text('后一天 ›')
            .fontSize(12)
            .fontColor(this.palette().accent)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(8)
            .backgroundColor(this.palette().bgElevated)
            .onClick(() => {
              this.onSelectDate(addDays(this.selectedDate || todayIsoDate(), 1));
            })
        }
        .width('100%')

        // Campus pills (if multiple campuses)
        if (this.campuses.length > 0) {
          Scroll() {
            Row() {
              ForEach(this.campuses, (campus: CampusItem) => {
                Text(campus.name)
                  .fontSize(12)
                  .fontWeight(campus.id === this.selectedCampusId ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(campus.id === this.selectedCampusId ? '#FFFFFF' : this.palette().textSecondary)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8 })
                  .borderRadius(12)
                  .backgroundColor(campus.id === this.selectedCampusId ? this.palette().accent : this.palette().bgElevated)
                  .onClick(() => {
                    this.onSelectCampus(campus.id);
                  })
              }, (campus: CampusItem) => `camp_${campus.id}`)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 10 })
        }

        // Building pills
        if (this.currentBuildings().length > 0) {
          Scroll() {
            Row() {
              ForEach(this.currentBuildings(), (b: BuildingItem) => {
                Text(b.name)
                  .fontSize(12)
                  .fontWeight(b.id === this.selectedBuildingId ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(b.id === this.selectedBuildingId ? this.palette().accent : this.palette().textSecondary)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8 })
                  .borderRadius(10)
                  .backgroundColor(b.id === this.selectedBuildingId ? this.palette().accentSoft : this.palette().bgElevated)
                  .border({
                    width: 0.6,
                    color: b.id === this.selectedBuildingId ? this.palette().accent : Color.Transparent
                  })
                  .onClick(() => {
                    this.onSelectBuilding(b.id);
                  })
              }, (b: BuildingItem) => `bld_${b.id}`)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 8 })
        }

        // Slot filter + search bar
        Scroll() {
          Row() {
            ForEach(SLOT_FILTERS, (opt: SlotFilterOption) => {
              Text(opt.label)
                .fontSize(11)
                .fontWeight(this.slotFilterId === opt.id ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(this.slotFilterId === opt.id ? '#FFFFFF' : this.palette().textSecondary)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .margin({ right: 6 })
                .borderRadius(10)
                .backgroundColor(this.slotFilterId === opt.id
                  ? (this.isDark ? '#059669' : '#10B981')
                  : this.palette().bgElevated)
                .onClick(() => {
                  this.slotFilterId = opt.id;
                })
            }, (opt: SlotFilterOption) => opt.id)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ top: 8 })

        TextInput({ placeholder: '筛选教室号（例如 204、B301）', text: this.roomSearch })
          .height(36)
          .fontSize(13)
          .margin({ top: 8 })
          .borderRadius(9)
          .backgroundColor(this.palette().bgElevated)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textMuted)
          .onChange((v: string) => {
            this.roomSearch = v;
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(this.palette().bgSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette().borderSubtle })

      // Results area
      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(34)
            .height(34)
            .color(this.palette().accent)
          Text('正在查询教室占用情况…')
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
            .margin({ top: 10 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.campuses.length === 0) {
        Column() {
          Text('尚未加载教学楼列表')
            .fontSize(15)
            .fontColor(this.palette().textPrimary)
          Button('加载校区与空教室')
            .height(40)
            .margin({ top: 14 })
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
      } else if (this.filteredRooms().length === 0) {
        Column() {
          Text('当前筛选条件下没有符合的教室')
            .fontSize(14)
            .fontColor(this.palette().textMuted)
          Text('可尝试切换其他教学楼或放宽节次条件')
            .fontSize(12)
            .fontColor(this.palette().textMuted)
            .margin({ top: 6 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll() {
          Column() {
            Text(`共匹配 ${this.filteredRooms().length} 间教室`)
              .fontSize(12)
              .fontColor(this.palette().textMuted)
              .width('100%')
              .margin({ bottom: 8 })

            ForEach(this.filteredRooms(), (room: ClassroomOccupancy) => {
              this.buildRoomCard(room)
            }, (room: ClassroomOccupancy, idx: number) => `${room.buildingName}_${room.roomName}_${idx}`)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 26 })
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
  private buildRoomCard(room: ClassroomOccupancy) {
    Column() {
      Row() {
        Text(room.roomName)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text(`${room.roomType ? room.roomType + ' · ' : ''}容量 ${room.roomCapacity || '-'}`)
          .fontSize(11)
          .fontColor(this.palette().textMuted)
      }
      .width('100%')

      Row() {
        ForEach(this.visibleUnits(room), (occupied: boolean, idx: number) => {
          Column() {
            Text(`${idx + 1}`)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(occupied ? '#FFFFFF' : (this.isDark ? '#6EE7B7' : '#047857'))
          }
          .layoutWeight(1)
          .height(24)
          .margin({ right: idx === this.visibleUnits(room).length - 1 ? 0 : 3 })
          .borderRadius(5)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(occupied
            ? (this.isDark ? '#334155' : '#3B82F6')
            : (this.isDark ? '#0F2E23' : '#D1FAE5'))
        }, (_occupied: boolean, idx: number) => `u_${idx}`)
      }
      .width('100%')
      .margin({ top: 10 })
    }
    .width('100%')
    .padding(12)
    .margin({ bottom: 8 })
    .borderRadius(12)
    .backgroundColor(this.palette().bgSurface)
    .border({ width: 0.5, color: this.palette().borderSubtle })
  }
}
