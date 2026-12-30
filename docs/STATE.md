# 状态

更新：2026-12-30（审查修复后发 1.2.0 (4)）

## 现在

日常记账用 Tidemark（从 2026-11-16 起），以 iPhone 为主，Mac 保持可编译、测试通过；iCost 导出已导入，两端同步一致。
投资页：修复编辑持仓闪退（SwiftData 先插入再建关系、非导航弹窗去掉键盘工具栏、删除前先关弹窗再延迟删、已删对象守卫、Vision 回调重复 resume、图表区间越界）；持仓只能手动新建（HoldingEditorSheet），截图只更新已有持仓的价格（portfolioCreationLocked 默认开）。
截图识别：已有持仓名写入 customWords、取前 3 候选、超长图分块、折行基金名合并、按表头与「收益/(金额-收益)≈收益率」区分持有收益与昨日收益、两列截图按已知持仓定向解析；匹配支持自定义名、省略号前缀、1 字错字（数字和末字必须一致，QDII 份额也区分 A/C）；同一持仓被多行命中时只保留一行，其余降为「是否同一只？」。
UI 统一：所有弹窗与表单改用 DesignSystem 的 ModalBar、SegmentedCapsule、FormCard 系列、AmountPad/AmountPadSheet、CurrencyPickerSheet、DateQuickSheet、CategoryGridPicker，全站不再有系统数字键盘输入框和分段控件。

## 下一步

- 用户在 TestFlight 1.2.0 (4) 实测投资页编辑与截图更新价格；识别仍错的截图发来补夹具。
- iCloud Drive/Tidemark 里 11-16、11-18、11-20 三个测试备份待同意后删除；「YEB Credit」名字暂定。

## 注意

- 余额对齐前备份在 ~/Library/Application Support/Tidemark Backups/（before-balances-20261118、before-import-20261115）。
- 调试开关（仅 Debug）：TIDEMARK_SHOTS（+_ENTRY、_AMOUNTS）、TIDEMARK_ACCOUNT_SEED、TIDEMARK_PERF*、TIDEMARK_IMPORT_TEST。
- 测试宿主用内存库、不写自动备份（TidemarkSchema.isTesting）；ScreenshotImportSession 默认 creationLocked=false 只为兼容旧测试，app 里传 AppState 的值。
- 新建 SwiftData 对象一律先 insert 再设关系；./build.sh 会 rm -rf ~/Library/Caches/tidemark-dd*，不要和 iOS 构建并行跑。
- ZZSnapshotLocal.testRenderLedger 偶尔超时，重跑即过；新增同步类型先跑 TIDEMARK_SYNC_SCHEMA=1 再到 CloudKit Console 部署。
