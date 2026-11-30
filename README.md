# 时课 · 安理（HarmonyOS NEXT 纯血鸿蒙原生版）

面向安徽理工大学（AUST）学生的纯客户端直连、零中转服务器校园工具应用。

> **双端项目仓库**：
> - **HarmonyOS NEXT 原生版（本仓库）**：ArkTS / Stage 模型，原生适配鸿蒙手机、折叠屏与鸿蒙平板
> - **Android 手机与平板双端版**：[c55108504-1248/aust-timetable-android](https://github.com/c55108504-1248/aust-timetable-android)

---

## 基本信息

- **包名**：`com.aust.hm.shike`
- **模型契约**：Stage 模型 / ArkTS 严格模式 / `compatibleSdkVersion: 5.0.0(12)`
- **适配形态**：直板手机、折叠屏、鸿蒙平板（横竖屏与分屏小窗自适应）
- **开源协议**：[MIT License](./LICENSE)
- **致谢**：教务接口协议与时间轴交互设计参考开源项目 [klonoa629/shike](https://github.com/klonoa629/shike)（MIT License）。

---

## 核心功能

- **零中转直连安理教务**：基于 `@kit.NetworkKit` 直连学校移动教务接口 `https://jwglyd.aust.edu.cn/app-ws/ws/app-service`，4 并发拉取全学期课表，支持 Token 过期自动续期；同步失败保留原有课表并如实展示诊断错误。
- **硬件级凭据加密**：通过 `@kit.AssetStoreKit` 将学号、密码与会话密钥保存在本机硬件安全区，不经过任何第三方中转服务器。
- **全天一屏自适应时间轴周视图**：
  - `08:00—22:00` 真实分钟比例排布 + 实时红色时间指针（`#EF4444`），支持 `Swiper` 左右切周与浅色/深色/跟随系统三模式；
  - 直板手机竖屏（高度 `>= 490vp`）一屏铺满免滚动；平板横屏、折叠屏与分屏小窗（`< 490vp`）自动启用 `Scroll` 滚动兜底防晚课裁切；
  - 网格内部紧凑文字锁定 `vp` 字号防系统大字体撑破列宽，详情弹窗保持 `fp` 便于大字阅读；实时监听 `avoidAreaChange` 与 `windowSizeChange` 适配状态栏/导航条与窗口旋转。
- **独立单次调课与多周排课**：基于 `@kit.ArkData`（SQLite 四表隔离架构），重新同步教务不覆盖个人调课；支持单次调课、删除、恢复教务原安排，以及实验课/课设的多周批量手动添加。
- **四大教务功能 + 第二课堂原生扫码（五标签页）**：
  - **课表**：多学期切换与 `shike-timetable` v1（含 SHA-256 校验）JSON 备份导入导出（与 Android 版互通）；
  - **成绩**：GPA / 总学分看板、按学期筛选、单科展开平时/期中/期末分项成绩；
  - **空教室**：日期/校区/教学楼/节次筛选与 1—12 节占用可视化矩阵；
  - **考试**：考场座位号、考试时间与天数倒计时胶囊；
  - **第二课堂**：内嵌 `win.9xueqi.com` 容器保活，桥接鸿蒙原生 `@kit.ScanKit` 系统级扫码相机（支持变焦、闪光灯与相册识图），宽屏自动居中约束。
- **教务网页版兜底**：内置 `@kit.ArkWeb` 域名白名单页面直达教务网页端。

---

## 本地构建与真机签名运行

本开源仓库不包含任何个人签名证书与私钥文件，克隆后按以下步骤使用 DevEco Studio 自动签名即可运行：

1. 安装 **DevEco Studio**（HarmonyOS NEXT SDK `5.0.0(12)` 及以上）。
2. 克隆仓库并在 DevEco Studio 中打开项目根目录。
3. 连接 HarmonyOS NEXT 真机（开启开发者模式与 USB/无线调试），进入 **File → Project Structure → Signing Configs**，登录华为账号并勾选 **Automatically generate signature**，自动生成本机调试签名（写入本地 `build-profile.json5`，请勿将含本机路径与密码的 `build-profile.json5` 提交到公共仓库）。
4. 点击 DevEco Studio 的 **Run** 按钮即可编译安装到真机，或在项目根目录执行：
   ```bash
   hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
   ```

---

## 免责声明

- 本项目为安徽理工大学学生个人学习与开源作品，**非安徽理工大学官方应用**，与学校及教务系统供应商无任何隶属关系。
- 应用所有网络请求均在用户设备端直接与学校官方教务服务器及第二课堂站点通信，不收集、不上传、不中转任何用户账号、密码或课表数据。
- 请合理合法使用本软件，切勿高频恶意请求学校服务器。
