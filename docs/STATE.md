# 状态

更新：2026-12-24

## 现在

日常记账用 Tidemark（从 2026-11-16 起）；iCost 导出（2026-11-15，2658 行）已导入，iPhone 与 Mac 同步一致。
配色是「中性黑 + 粉」：底色和卡片用近黑（#0E0D10 / #18161B / #221F26，浅色 #F6F5F7 / 白），文字灰阶，粉和 ACdian 一致，深浅色都是 #D93B86，实心粉只留给主按钮（+、完成、导入）和对冲类资产；分段切换选中用中性 DS.selection，侧栏和日历选中用淡粉底 + 粉字。收支语义色：支出和负数粉（#D93B86），收入和正数薄荷绿 #3DD9A0（浅色 #0F9E6E）。
图标：除账户外全站用无色线条 SF Symbols（灰底圆，无 emoji）。分类图标写在分类名里（\u{E000}符号名\u{E001}，CategoryName.symbol/compose），显示、搜索、编辑框和 iCost 导出都去掉；没标记的按关键词匹配（EntryGlyph）。「设置 › 分类」与录入页均可改名和换图标：录入页长按任意一级/二级分类（Mac 右键）弹出「修改」直接打开 CategoryEditor（图标库 Resources/CategoryIcons 1466 个）；还没记过账的新分类只存本机。投资页指数图标是灰色单色。
App 图标：书签「水位」（粗边框空心书签，下半是浪形水面），颜色取自 ACdian（粉 #D93B86、黑 #141217）：iPhone 浅色粉底黑标、深色黑底粉标、Tinted 黑底中灰标；Mac 用粉底版。源文件 Design/AppIcon 四个 SVG。
录入与详情已精简：删除录入页齿轮与 ⌃ 展开按钮、旧全量表单 TransactionEditor、小票识图 OCR（Image 芯片、Mac 截图记账、拖图识票）和详情页无用的 Edit 卡片与 Image 行，以及未用的 ChartComponents。点开账单进入 RecordDetailView 逐项编辑，金额类字段直接复用 EntryPad（editing 模式，备注一起保存）。
设置里可选默认支出、收入账户（DefaultAccounts，存本机 UserDefaults）；两端设置只留短标题。右下角录入按钮只在账本页出现。iPhone 账本页顶部只剩标题和月份切换；隐藏金额小眼睛在各页大金额标签旁。投资页密码锁已删，iPhone 整个 App 锁保留。字体 SF Pro Rounded、等宽数字，共用 TS 与卡片组件。
资产页照 iCost 排版，账户图标用开源圆形图标（Resources/AccountIcons）；余额已对齐（2026-11-18），负债记在「YEB Credit」。

## 下一步

- 用户在 TestFlight 1.1.7 (19) 试精简后的录入页与长按分类修改名称/图标；iCloud Drive/Tidemark 里 11-16、11-18、11-20 三个测试备份待同意后删除；「YEB Credit」名字暂定。

## 注意

- 余额对齐前备份在 ~/Library/Application Support/Tidemark Backups/（before-balances-20261118、before-import-20261115）。账户图标没加模型字段，改类型或名称即可换图标。
- 调试开关（仅 Debug）：TIDEMARK_SHOTS（+_ENTRY、_AMOUNTS）、TIDEMARK_ACCOUNT_SEED、TIDEMARK_PERF*、TIDEMARK_IMPORT_TEST。
- 跑测试时 app 宿主用内存库、不写自动备份（TidemarkSchema.isTesting）；当天备份若比已有文件少 5% 以上（至少 20 条）另存为 -smaller.json，不覆盖。源码不写注释。新增同步类型要先跑 TIDEMARK_SYNC_SCHEMA=1 再到 CloudKit Console 部署。
- 本地快照测试 ZZSnapshotLocal.testRenderLedger 偶尔超时，重跑即过；合并前以 TEST SUCCEEDED 为准。
- 新系统 Vision 会把部分右对齐金额倒着读（如「SL DSL$」），ScreenshotOCRService.reread 对这类行裁剪后重识别；数量里的字母 O/l 按 0/1 修正。
