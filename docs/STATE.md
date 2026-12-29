# 状态

更新：2026-12-29

## 现在

日常记账用 Tidemark（从 2026-11-16 起）；iCost 导出（2026-11-15，2658 行）已导入，iPhone 与 Mac 同步一致。
视觉全面重设计为简洁现代风格：中性暗底（#0C0B0E / #161519 / #211F25，浅色 #F5F4F7 / 白 / #EEECEF）配自适应 0.5pt 细边与浅色微阴影的 `SurfaceCard`，统一 20/12/8pt 圆角与 4pt 间距体系，恢复字重层级（Hero/标题 `.semibold`、数字 `.medium`），粉 #D93B86 主按钮改白字高对比、薄荷绿 #3DD9A0（浅色 #0A875C）达标 AA 对比度；收支汇总卡与汇总表里 Income 保持中性主色，仅 Balance 标正负语义色。
去噪与拍平：去除卡片标题彩框、拍平分析摘要表与持仓分组多层嵌套、持仓敞口卡改为轻量化细边卡+占比微条、设置页整合为 4 组并替换彩虹图标为中性单色圆标、应用锁与删除卡视觉重构、录入键盘按数字/运算/完成分层。
核心体验与功能：iPhone 备注与数字键盘互斥防挤压、计算器实时小数回显与无遮罩输入、独立 `ledgerPeriod`、账单详情 Hero 卡与逐项编辑、录入页长按分类直接修改图标/名称、信用与借入统一「欠款」正数口径、可点交互图表与模板一键记账，全站响应式隐藏金额与零编译警告。

## 下一步

- 用户在 TestFlight 1.2.0 (2) 实测最新 UI 与收支配色；iCloud Drive/Tidemark 里 11-16、11-18、11-20 三个测试备份待同意后删除；「YEB Credit」名字暂定。

## 注意

- 余额对齐前备份在 ~/Library/Application Support/Tidemark Backups/（before-balances-20261118、before-import-20261115）。账户图标没加模型字段，改类型或名称即可换图标。
- 调试开关（仅 Debug）：TIDEMARK_SHOTS（+_ENTRY、_AMOUNTS）、TIDEMARK_ACCOUNT_SEED、TIDEMARK_PERF*、TIDEMARK_IMPORT_TEST。
- 跑测试时 app 宿主用内存库、不写自动备份（TidemarkSchema.isTesting）；当天备份若比已有文件少 5% 以上（至少 20 条）另存为 -smaller.json，不覆盖。源码不写注释。新增同步类型要先跑 TIDEMARK_SYNC_SCHEMA=1 再到 CloudKit Console 部署。
- 本地快照测试 ZZSnapshotLocal.testRenderLedger 偶尔超时，重跑即过；合并前以 TEST SUCCEEDED 为准。
- 新系统 Vision 会把部分右对齐金额倒着读（如「SL DSL$」），ScreenshotOCRService.reread 对这类行裁剪后重识别；数量里的字母 O/l 按 0/1 修正。
