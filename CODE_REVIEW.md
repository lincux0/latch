# Latch 代码审查与 Windows 本地验证

2026-12-16 · `origin/master` / `01f4248` · Android · **暂缓正式发布**

本次克隆自 `https://github.com/lincux0/latch`。与 `v1.1.5`（`d764729`）相比，HEAD 仅修改了 README、PROGRESS 和 UI_SPEC。以下按影响排序，行号均指向该 HEAD。P0 会在用户确认前越过安全边界，P1 涉及误操作、数据丢失、资源或发布风险，P2 影响可靠性和使用体验。源码审查与本次模拟器观察分列，未经过实机重现的问题按静态证据判定。

## P0 · 发布阻断

### 01 首次连接在确认指纹前就向服务器认证

- **证据**　`rust/src/ssh/actor.rs:52-61,416-430,737-761,793-815`，`lib/features/hosts/state/host_controllers.dart:284-293,329-360`，`lib/features/hosts/presentation/hosts_page.dart:204-240,330-353`。
- **根因与影响**　Rust 对 FirstUse 返回允许，随后执行认证、在内存中固定指纹并发布 Connected。Flutter 收到成功后才弹窗，批量连接还要等所有尝试结束。密码认证时，点拒绝已无法撤回发给未核验服务器的密码。指纹查询异常被吞掉，可沿用旧值或因空值直接跳过弹窗。已固定指纹发生变化时，现有比较会拒绝连接。
- **最小修复**　将首次握手停在主机密钥检查处，向 UI 提交绑定主机、端点和本次连接的待确认指纹。接受且核对一致后才允许认证和进入工作区。拒绝、超时、指纹缺失或页面销毁均终止。单连和批量共用门禁，测试拒绝时认证调用次数为零。现有 `test/features/hosts/hosts_page_test.dart:227-252,312-332` 只覆盖弹窗与事后处理。

### 02 多行命令可能把后续高危操作判为只读

- **证据**　`rust/src/security/mod.rs:47-58,172-178,503-514,658-662`，`rust/src/api/session.rs:71-81`，`lib/features/command_deck/presentation/command_deck_page.dart:242-248,315-347`。
- **根因与影响**　词法器先用 `is_whitespace()` 消耗换行，后面的换行分段分支不可达。关闭回车发送后可输入多行，后续命令会被当成首条命令的参数。UI 与 Rust 同用这套判断，重复预检仍可能漏掉高危确认。
- **最小修复**　先识别引号外的行结束符，再跳过水平空白。保留引号内换行和转义续行语义，对所有分段取最高风险。加入 LF、CRLF、注释后换行以及未确认执行被拒绝的测试，仅做解析和门禁断言。

## P1 · 高优先级

### 03 编辑在线主机后可能在错误的 VPS 上执行命令

- **证据**　`lib/features/hosts/presentation/host_card.dart:105-112,214-225`，`lib/features/hosts/presentation/host_form_sheet.dart:63-78`，`lib/features/hosts/state/host_controllers.dart:33-54,137-151`，`lib/features/workspace/presentation/host_workspace_page.dart:41-66`，`rust/src/api/session.rs:77-81`。
- **根因与影响**　允许在线编辑地址、端口、用户名和凭证，保存时沿用 ID，运行状态和 SSH 会话保持不变。卡片可直接打开标有新端点的工作区，命令仍按相同 ID 路由给原连接。清除持久化指纹无法切换现有连接。
- **最小修复**　连接参数或凭证变化时先阻止操作，取消在途连接并确认旧会话已关闭，再保存并要求重新连接。仅改显示名时保留会话。信任回写也要核对端点和连接代次。

### 04 重试时新订阅先收到上次失败，本次成功也可能跳过信任提示

- **证据**　`rust/src/ssh/actor.rs:216-249,677-680`，`lib/features/hosts/data/host_session_gateway.dart:46-48`，`lib/features/hosts/state/host_controllers.dart:277-295,357-360`。
- **根因与影响**　上次状态为 Failed 时，Connect 先追加新 sink 并广播旧状态，之后才进入 Connecting。Dart 的一次性结果被旧 Failed 提前完成。随后即使连上，页面也已经走完失败分支，可能显示错误却出现在线入口。
- **最小修复**　新尝试先进入 Connecting 再发布，只为复用中的连接回放当前状态。给尝试分配序号，覆盖“失败后同 ID 重试成功”的完整状态序列。

### 05 身份校验前已取出明文，失败的连接还会保留凭证

- **证据**　`lib/core/security/credential_vault.dart:66-81,84-112`，`rust/src/security/mod.rs:12-27`，`rust/src/ssh/actor.rs:236-261,664-674,853-872`，`rust/src/ssh/registry.rs:40-47`。
- **根因与影响**　单连和批量都先读取明文 JSON 再验证身份，拒绝时明文已进入 Dart 堆。Rust 的 AuthPayload 转换逐字段移动，但首次失败或重试耗尽时 Actor 仍持有 SecretAuth，无法触发析构擦除。交互认证还会为每个隐藏输入提示复制密码，包含并非密码的提示。
- **最小修复**　身份校验通过后才读密文存储中的值，批量仍只验证一次。终态失败时释放凭证，后续显式重试重新取用。仅明确的密码提示才自动填答，其他挑战交给用户或拒绝。测试拒绝时存储读取为零。

### 06 部分变更命令因参数匹配被当作只读

- **证据**　`rust/src/security/mod.rs:1469-1496,1631-1673`，`lib/features/command_deck/presentation/command_deck_page.dart:321-339`。
- **根因与影响**　Docker 分支只要任意位置出现 `-v` 就判安全，子命令中的卷挂载参数也会命中。包管理器同样把详细输出参数视为版本查询。白名单还对具有文件输出选项的 sort 无条件放行。用户即便保留变更确认，也收不到提示。
- **最小修复**　按工具和子命令解析选项位置，只有明确的查询形式可直发。为卷参数、详细输出和写文件选项补充分类测试，无法判明时至少保留确认。

### 07 Agent 切换时输入与实际 PTY 没有绑定

- **证据**　`lib/features/agent_console/presentation/agent_console_page.dart:120-125,197-252,279-343,539-550,1127-1167`，`rust/src/ssh/actor.rs:529-553`，`rust/src/api/session.rs:213-221`。
- **根因与影响**　切换时先改标题并取消 Dart 订阅，旧 PTY 要到新附着成功才被替换。发送按钮只取决于文本，输入仅带 hostId。加载中、无会话或附着失败时，旧 PTY 仍可能收到消息。多个异步请求也只检查 mounted，过期结果能覆盖新选择或订阅。
- **最小修复**　切换时先停用输入、快捷键和审批，显式解除旧附着。每次选择递增代次，在每个异步返回点和事件回调核对。新附着确认后才启用发送，Rust 校验附着标识。

### 08 断线重连后 Agent 仍显示可用，发送失败会丢草稿

- **证据**　`rust/src/ssh/actor.rs:640-662`，`lib/features/agent_console/presentation/agent_console_page.dart:314-343,1130-1167`，`README.md:192`。
- **根因与影响**　断线清空 agent，恢复只重排监控。页面不处理 PTY 流结束，也未监听连接恢复来重新附着。界面保留旧会话，发送前先清空输入，失败只报错。
- **最小修复**　流结束时进入“待重新附着”状态，恢复后对原会话只附着一次，保留手动重试。发送成功才清除对应草稿，期间新增的输入必须保留，禁止自动重发。

### 09 长命令占住整个 Actor，超时未覆盖开通道阶段

- **证据**　`rust/src/ssh/actor.rs:193-209,273-280,434-447,571-587`，`rust/src/ssh/exec.rs:16-29,52-54`。
- **根因与影响**　Actor 在事件循环内直接等待完整 exec 和监控采样，同主机断开、输入、重连与后端事件只能排队。最长 300 秒的参数只约束读取，开通道和发起 exec 还没有这层超时。用户可能长时间无法主动断开。
- **最小修复**　按同一截止时间约束打开、请求和读取，把长读写交给有并发上限、可取消的任务。Actor 保留状态变更与代次检查，断开时取消旧任务。用延迟通道验证断开和输入响应时间。

### 10 PTY 的 32 KiB 只限制单批，积压无上限且关闭会丢尾部

- **证据**　`rust/src/throttle/mod.rs:11-43,76-111,160-215`，`rust/src/agent/pty.rs:55-70,98-112,151-154`，`lib/features/agent_console/presentation/agent_console_page.dart:428-431`。
- **根因与影响**　生产路径不断向 VecDeque 追加，每 24 ms 最多取一批，理论排空约 1.30 MiB/s，持续超速会增加内存和延迟。关闭直接退出，余量丢失。Dart 逐批独立解码，跨批中文会出现替换字符。测试中的 run_coalescer 有满批发送和关闭排空逻辑，实际 PTY 没有调用它。
- **最小修复**　统一批处理路径，设置总字节上限并向读取端施加背压。正常结束时排空，消费者已关闭时及时退出。Dart 按会话增量解码。直接测试生产路径的峰值、尾批和跨批字符。

### 11 删除主机后会话仍常驻，页面退出未可靠释放原生订阅

- **证据**　`rust/src/api/session.rs:24-29,55-64,200-211`，`rust/src/ssh/registry.rs:15-47`，`rust/src/ssh/actor.rs:253-268,467-477,590-610,677-680`，`lib/features/agent_console/presentation/agent_console_page.dart:108-125`。
- **根因与影响**　全局注册表持有发送端，断开只重置部分字段，生产代码未调用 remove。每个已删除的主机仍能留下 Actor 和配置。订阅依赖下一次投递失败清理，持续解析失败的监控和无输出的 PTY 缺少及时回收路径。
- **最小修复**　删除主机时按句柄身份移除并关闭 Actor，避免并发误删新连接。监控和 PTY 提供按订阅标识解除的接口，最后一个订阅退出时停止对应任务，保留正常的跨标签监控。

### 12 前台恢复任务可能覆盖用户的断开操作

- **证据**　`lib/core/lifecycle/app_lifecycle_reconnect_scope.dart:23-38`，`lib/features/hosts/state/host_controllers.dart:364-378,382-455`。
- **根因与影响**　已有恢复任务去重，但恢复开始时一次性快照所有主机，逐台处理时不复核状态。等待第一台期间若手动断开第二台，轮到它仍会改成恢复中并发起请求。已返回的旧结果也能覆盖较新的断开状态。
- **最小修复**　每台主机独立维护连接代次，断开时作废。调用前和每次等待后复核代次与状态。用两台主机和延迟网关测试，确保主动断开后不会再探测或回写。

### 13 主机列表解析失败会被当作空列表，后续保存覆盖原记录

- **证据**　`lib/features/hosts/data/host_repository.dart:13-36`，`lib/features/hosts/models/host_profile.dart:55-64`，`lib/features/hosts/state/host_controllers.dart:31-53`，`lib/features/hosts/presentation/hosts_page.dart:75-79`。
- **根因与影响**　单条记录字段类型错误就会使整次解析返回空列表。加载中或读取失败时也允许新增，保存从空值出发整表覆盖，原主机和固定指纹可能一起丢失。
- **最小修复**　区分首次空库、加载中和损坏。未成功加载前禁用整表写入，解析失败保留原文并提示恢复，按条隔离坏记录。

### 14 发布 APK 依赖仓库内的共享调试签名

- **证据**　`android/app/build.gradle.kts:7-10,22-29,46-52`，受 Git 跟踪的 `android/app/ci-debug.p12`，`.github/workflows/build_android.yml:120-128,142-153`，`README.md:171-180,200`，提交 `013ddd9`。
- **根因与影响**　内测为便于覆盖安装而共享签名材料和解锁信息，release 也直接使用，缺失时退回 debug。能读取仓库的人可使用同一签名身份。对持有 VPS 凭证的客户端，这不满足正式分发的信任要求。
- **最小修复**　内测与生产使用不同应用 ID 和签名。正式密钥放入受保护的签名环境，缺失时拒绝发布。为已有内测安装说明迁移方式，避免承诺换签后可直接覆盖。

### 14a Windows 上原生编译失败，Gradle 仍产出无法启动的 APK（模拟器复现）

- **证据**　`rust_builder/cargokit/build_tool/lib/src/android_environment.dart:57-60`、`rust_builder/cargokit/run_build_tool.cmd:84-91`、`rust_builder/cargokit/gradle/plugin.gradle:73-89`、`lib/main.dart:9-10`。本机 [第二轮日志](../Android/LatchReview/20261216-01f4248/build-105805.txt) 同时出现 `SEVERE: Cargokit BuildTool failed with error` 和 `exit=0`。APK 内只有 libflutter.so 和 libdartjni.so。冷启动等待 14,695 ms 后返回 timeout，[启动截图](../Android/LatchReview/20261216-01f4248/screenshots/00-initial-launch.png) 停在 Flutter 图标。20 秒日志出现 `Unhandled Exception: Invalid argument(s): Failed to load dynamic library 'liblatch_core.so'`。
- **根因与影响**　官方 NDK 压缩包直接解压后有 Clang 和 source.properties，但缺少 Cargokit 检查的 package.xml。它尝试调用本机新版 sdkmanager 重装，包名被拆开，出现 `Package ndk not found`。Windows 构建链没有可靠传递失败，打包也没有验证目标库存在。入口等待 RustLib.init，初始化失败时未进入 runApp。只检查进程存活、FATAL 和 UnsatisfiedLinkError 会漏检。
- **最小修复**　批处理显式保留并返回 Dart 工具的最终退出码，Gradle 在预期 ABI 缺库时失败，CI 解包复核，并要求冒烟测试看见应用首屏。此次只修正本机 SDK 安装，项目门禁仍未修改。没有证据表明已发布的 ARM64 包也缺库。

## P2 · 可靠性与 UI

### 15 监控面板会把旧样本显示成在线，时间轴也会压缩断线间隔

- **证据**　`lib/features/monitor/presentation/monitor_page.dart:91-109,158-168,188-191,234-235`，`lib/features/workspace/presentation/host_workspace_page.dart:41-50`，`lib/core/gateway/host_console_gateway.dart:17-20`，`lib/widgets/metric_sparkline.dart:55-64,96-107`，`rust/src/ssh/actor.rs:586-623`。
- **根因与影响**　只要曾有样本，监控卡就显示在线，可能与顶栏的恢复中或失败冲突。采样失败在底层可被静默忽略。图表按样本序号乘配置间隔标秒数，忽略实际执行时间和断线空档，0.5 秒数据又被取整。8.5 字号下精读刻度也困难。
- **最小修复**　状态统一取连接控制器，旧样本标出最后更新时间。使用 Rust 时间戳绘制横轴，长空档断线，半秒保留小数。窄卡减少文字刻度并提高字号。

### 16 Agent 探测失败或长对话被截断时显示为空

- **证据**　`rust/src/api/session.rs:138-162`，`rust/src/ssh/exec.rs:9,94-115`，`rust/src/agent/tmux.rs:431-432,1031-1036,1073-1092,1179-1191`，`lib/features/agent_console/presentation/agent_console_page.dart:367-381,743-759`。
- **根因与影响**　脚本抑制错误，接口忽略退出码和截断位。超过 512 KiB 时可能丢失结束标记，解析器把缺标记或坏 JSON 返回为空列表。静默刷新会拿空结果覆盖已有对话。
- **最小修复**　区分成功空集与探测失败，传递截断和解析错误。刷新失败保留已有内容，超限时减小条数或分页。

### 17 tmux 名称不能唯一标识原会话

- **证据**　`rust/src/agent/tmux.rs:1265-1289,1312-1318`，`rust/src/api/session.rs:174-188`。
- **根因与影响**　同一来源的 ID 清洗后只保留末 12 个字符，空值使用同一名称。不同 ID 如有相同后缀就会复用旧 tmux，返回前未核验完整 ID。此处能确认的是会话映射冲突。
- **最小修复**　使用来源和完整 ID 的稳定摘要，复用前检查关联元数据，冲突时拒绝附着。增加同后缀、清洗后相同和空值测试。

### 18 键盘展开后，Agent 固定控件会挤掉正文和审批空间

- **证据**　`lib/features/agent_console/presentation/agent_console_page.dart:462-503,527-537,638-670,905-965,1001-1058,1074-1103`，`test/features/agent_console/agent_console_page_test.dart:158-168`。
- **根因与影响**　只有正文可伸缩，三行顶部、审批区、快捷栏和最长五行输入坞同时占高。仅审批区的上下内边距、图标、两段间距和按钮就至少 100 逻辑像素，快捷栏和输入坞还要至少 132。键盘压缩后若正文区可用总高只有 220，尚未计顶部就已超出。SafeArea 只处理边缘避让。现有 360×800 测试未覆盖这种组合。此为布局约束推算，未取得设备溢出日志。
- **最小修复**　按剩余高度折叠顶部与快捷栏，输入框限高并内部滚动，保留审批主操作。补横屏、键盘、审批同时出现的工作区测试，检查异常及按钮可点击性。

### 19 首页恢复横幅遮盖首卡，终端快捷键过密

- **证据**　`lib/features/hosts/presentation/hosts_page.dart:81-105,158-164`，`lib/widgets/connection_status_banner.dart:19-35`，`lib/features/hosts/presentation/host_card.dart:50-96`，`lib/features/agent_console/presentation/agent_console_page.dart:1001-1058`，`lib/core/theme/app_tokens.dart:10-16`。
- **根因与影响**　横幅覆盖列表且忽略触摸，顶部没有预留位置，首卡标题和菜单可能被遮住却仍可点。终端 8 键平分一行，320 宽度扣除两侧 32、内部 16 和每键 4 后，每键仅约 30，方向键和中断键易误触。
- **最小修复**　把横幅放进正常布局或放到对应主机卡内。终端保留常用键并允许横向滚动，扩大触控区，优先保留正文宽度和清晰的操作层次。

### 20 命令完成会清掉新草稿，历史输出也无总上限

- **证据**　`lib/features/command_deck/presentation/command_deck_page.dart:75-83,237-264,341-357`，`rust/src/ssh/exec.rs:9,108-116`。
- **根因与影响**　执行期间输入框仍可编辑，旧请求成功后一律清空当前内容。每个命令块都插入列表并保留完整输出，单条 512 KiB 的限制无法限制整个工作区的内存占用。
- **最小修复**　提交时保存草稿版本，仅在版本未变时清空。给历史设置条数和累计字节预算，淘汰最旧输出并保留明确提示。

### 21 同版本重复发布会让标签、安装包来源和本地版本显示不一致

- **证据**　`.github/workflows/build_android.yml:13-14,120-128,142-166`，`pubspec.yaml:4`，`lib/core/app_info.dart:6-9`，`android/app/build.gradle.kts:42-43`。
- **根因与影响**　现有标签分支使用 `--clobber` 替换附件和说明，仅新建时绑定提交。同版本再次构建时，标签可能仍指向旧代码。本地默认包版本仍为 1.0.8+1008，关于页显示 1.1.5。当前 v1.1.5 标签至 HEAD 只有文档差异，未据此认定线上附件已错配。
- **最小修复**　正式发布使用唯一版本，已有标签先比对提交，不一致时停止。统一项目版本来源，CI 仅覆盖构建号并校验包内版本与关于页。
- **模拟器复核**　最终 Debug APK 的 aapt 输出为 `versionName='1.0.8'`、`versionCode='5008'`，而[关于页](../Android/LatchReview/20261216-01f4248/screenshots/09-about.png)显示 1.1.5。5008 是本次按 ABI 拆包后的实际值，不能用 pubspec 中的 1008 代替。

### 22 表单修正后仍显示已失效的必填错误

- **证据**　`lib/features/hosts/presentation/host_form_sheet.dart:59-62,100-114,128-134,225-230`。[空表提交](../Android/LatchReview/20261216-01f4248/screenshots/03-validation.png)后补全名称、地址和密码，[三个字段仍显示红框和必填错误](../Android/LatchReview/20261216-01f4248/screenshots/05-form.png)。未经进一步编辑，再次提交即成功保存。
- **根因与最小修复**　当前只在提交时触发校验。第一次提交失败后开启交互校验，或只对已报错且发生编辑的字段重新校验，输入有效后及时移除对应提示。

### 23 横屏键盘展开时遮挡密码框

- **证据**　`lib/widgets/app_bottom_sheet.dart:19-31,58-119`，`lib/features/hosts/presentation/host_form_sheet.dart:213-230`。[竖屏键盘](../Android/LatchReview/20261216-01f4248/screenshots/04-keyboard.png)下可以看到完整密码框。保持密码框聚焦旋转至[横屏](../Android/LatchReview/20261216-01f4248/screenshots/11-landscape-keyboard.png)，键盘从 y=394 px 开始，输入框可见部分为 y=308–394 px，底边被截断。没有 RenderFlex 报错。
- **根因与最小修复**　抽屉手柄、标题和说明固定在滚动区外，横屏键盘挤压后剩余视口不足一行输入框的高度。短视口时收起说明、让标题随内容滚动，旋转完成后将焦点字段滚入可视区。此项只在添加主机页复现，与第 18 项 Agent 静态风险分开。

### 24 首屏有两个同等醒目的添加入口，应用标识仍是 Flutter 默认图形

- **证据**　`lib/features/hosts/presentation/hosts_page.dart:41-48,75-80,148-156`、`lib/features/settings/presentation/about_page.dart:23-35`、`android/app/src/main/AndroidManifest.xml:6-8`。[空列表](../Android/LatchReview/20261216-01f4248/screenshots/01-home.png)中央与右下角同时出现两个青绿色实心添加按钮，均打开同一表单。首页、系统启动图和关于页都使用 Flutter 标志，首页没有 Latch 名称。
- **根因与最小修复**　悬浮按钮不区分列表是否为空，品牌图片与启动器仍使用框架图形。空列表仅保留中央主操作，已有主机再显示悬浮按钮。统一使用产品自己的图标，补齐启动器与应用内资源。

## 构建与模拟器实测摘要

首轮检查缺少 Flutter、NDK 和 Android Rust 目标。本次按授权在 D 盘安装后，用同一提交的独立副本复测。原仓库源码、配置与锁文件保持不变。未连接真实 VPS，未触发远端工作流。下列宿主 Rust 结果沿用首轮同一提交的实测。

| 项目 | 本次结果 |
|---|---|
| Rust 环境 | 当前用户 `RUSTUP_HOME=D:\Android\Rustup`。保留 C 盘原安装，D 盘 stable 1.97.1 已核验 Windows 宿主、`x86_64-linux-android` 和 `i686-linux-android`。后者由 `rust_builder/cargokit/gradle/plugin.gradle:148-151` 的 Debug 逻辑额外请求 |
| `rust/ → cargo test` | **68 通过，0 失败**。README 第 136 行的 67 为旧计数 |
| `rust/ → cargo check` | **通过**，Windows 宿主目标 |
| `flutter doctor -v` | **通过**，No issues found。Flutter stable 3.50.3 / Dart 3.14.3，安装于 `D:\Android\flutter`，bin 已加入用户 PATH。Flutter 使用 Android Studio 自带 JBR 25.0.3 |
| 依赖与分析 | `flutter pub get --enforce-lockfile` 成功。`flutter analyze --no-pub` **无问题**，进程耗时 53.5 秒 |
| Flutter 测试 | `flutter test --no-pub --reporter expanded` **68 通过，0 失败**，进程耗时 54.0 秒。README 第 137 行的 66 为旧计数 |
| SDK / NDK / AVD | `D:\Android\Sdk`，Build Tools 36.0.0，Gradle 自动补装 Platform 35 和 CMake 3.22.1。NDK r28c 位于 `ndk\28.2.13676358`，已核验 package.xml、source.properties 和 Clang 19.0.1。只读、无快照启动 Verify_API36，adb 实测 Android 16 / API 36、x86_64、1080×2400、420 dpi |
| 单架构构建 | `flutter build apk --debug --target-platform android-x64 --split-per-abi --no-pub`。最终成功轮耗时 **190.97 秒**，Gradle 占 187.8 秒，复用了前两轮缓存。[APK](../Android/LatchReview/20261216-01f4248/app-x86_64-debug.apk) **124,105,275 字节（118.36 MiB）**。aapt 和 ZIP 清单均确认只有 x86_64，内含 libflutter.so、libdartjni.so 和 liblatch_core.so |
| 安装与冷启动 | adb install 成功。`com.latch.latch/.MainActivity` 返回 Status ok、COLD、TotalTime 7,660 ms、WaitTime 7,676 ms。首屏可交互。此为单次 Debug 模拟器观测 |
| 20 秒 logcat | 采集 20.026 秒，582 行，应用 PID 4960 共 58 行。FATAL、UnsatisfiedLinkError、RenderFlex overflowed、Rust panic、Flutter 未处理异常及应用 ANR 均为 0。应用进程另有一条 ashmem 固定内存 API 已弃用提示。安装前曾见模拟器 SystemUI 无响应，返回桌面后恢复，未计入应用异常 |

**构建过程**　[首轮](../Android/LatchReview/20261216-01f4248/build-104655.txt) 570.14 秒，`:local_auth_android:compileDebugKotlin` 报 `Could not close incremental caches`。把 Pub 缓存从 C 盘复制到 D 盘，设当前用户 `PUB_CACHE=D:\Android\PubCache`，按原锁文件离线还原后未复发。未单独证明跨盘是唯一原因。第二轮 234.17 秒，产出 81.26 MiB 的缺库包，启动失败，见 14a。改用官方命令行工具 19 登记同版 NDK，核对版本和 Clang 哈希后重建，[第三轮](../Android/LatchReview/20261216-01f4248/build-110704.txt) 通过。保留现有命令行工具 23，未改 Gradle 或 Cargokit。

**本机证据**　[分析](../Android/LatchReview/20261216-01f4248/analyze.txt) · [测试](../Android/LatchReview/20261216-01f4248/test.txt) · [缺库时日志](../Android/LatchReview/20261216-01f4248/initial-20s.log) · [最终启动](../Android/LatchReview/20261216-01f4248/launch.txt) · [最终 20 秒日志](../Android/LatchReview/20261216-01f4248/launch-20s.log) · [交互期应用日志](../Android/LatchReview/20261216-01f4248/interaction-app.log)。最终包 SHA-256 为 `838e3408c473d37a2f2cb791d8e1a0c0d75ad71157b4d1d92e2e3eb38b78d1da`。

## UI 实际截图审查

共留存 [12 张模拟器原始截图](../Android/LatchReview/20261216-01f4248/screenshots/)，包括缺库时的启动界面。使用虚构主机和文档保留地址走完空列表、添加、校验、保存、切换主题与查看关于页，未发起网络连接。测试应用已卸载，模拟器和本次 adb 已关闭。截图和日志随本机验证目录保存，未加入仓库。

| 观察位置 | 结果与设计建议 |
|---|---|
| [添加主机](../Android/LatchReview/20261216-01f4248/screenshots/02-add.png)和键盘 | 竖屏下能完成保存。校验反馈滞后和横屏遮挡见 22、23，优先保证编辑中的字段完整可见 |
| [浅色主机卡](../Android/LatchReview/20261216-01f4248/screenshots/06-host.png)与[深色主机卡](../Android/LatchReview/20261216-01f4248/screenshots/10-host-dark.png) | 主机名、状态、主操作层级清楚。未连接时仍显示 `-- ms` 占位胶囊，可在首次获得有效测量值后再展示，减轻列表视觉负担 |
| [浅色设置](../Android/LatchReview/20261216-01f4248/screenshots/07-settings.png)与[深色设置](../Android/LatchReview/20261216-01f4248/screenshots/08-dark.png) | 主题切换生效。深色下关闭状态的滑块与轨道明度接近，尤其是“变更命令无需确认”。建议提高关闭态滑块对比度，保留当前确认策略说明 |
| [关于页](../Android/LatchReview/20261216-01f4248/screenshots/09-about.png) | 版本差异见 21，品牌辨识问题见 24。优先统一包内版本与产品图标 |

本次没有可授权使用的 SSH 测试服务器，未实测首次信任、在线监控、命令台、Agent、弱网重连和真实生物识别。未覆盖 ARM64 Release 或真机。不能据此认定第 18 项已重现或已排除。

**核查边界**　对照根目录三份文档与 Git 历史复核了 Rust、FFI、Flutter、Android 和 CI 路径。当前 `rust/Cargo.lock` 未命中 openssl、libssh2、ssh2 或 aws-lc-rs。未确认跨 await 持有同步锁、确定性死锁、tmux Shell 注入、业务 TODO 桩或参考工程残留。对比 `45c8068`、`2a87954` 与前版，清空按钮移除及跨标签持续采样的断言调整与需求一致，未确证大文件误替换或断言退化。这些静态检查不覆盖真机、远端 Shell 和真实弱网。

## 可发布度与优先修复 Top 3

**暂缓正式发布，也不建议当前版本接入生产 VPS。** 本次 x86_64 Debug 启动及离线页面冒烟通过，两个 P0 仍未修复。正式分发前应完成独立签名、原生库打包门禁和 ARM64 真机验证，并在隔离测试主机上验证首次认证顺序、断网恢复与会话切换。

1. **把信任确认放到 SSH 认证之前**，同时修复重试回放与身份验证前读取凭证。拒绝或无法核对指纹时，认证次数必须为零。
2. **修正命令分段与参数分类**，确保多行和复合输入按最高风险决策，关闭变更确认也不能放行未确认的高危命令。
3. **让显示目标与实际连接一致**，编辑主机、切换 Agent、断开及恢复时作废旧请求和旧附着。任何输入都只能到达当前已核验的目标。
