# 密码合入用户 cfg：2026-11-06

用户明确希望减少文件，将独立密码文件合入用户cfg；已在短设计中确认迁移、移除独立文件、配置归档脱敏及非密码指纹，用户回复“可以”后实施。本轮没有连接硬件或启动真实后端，上一轮的硬件测试暂停保持有效。

## 当前行为（0.4.0-dev）

- 同一个cfg接受ATTACH_ZONE1_KEY0..3、ATTACH_ZONE2_KEY0..3。各项恰好8位hex，可带0x或双引号，主机内部归一为8位大写字符串，保留KEY0..3顺序，无字节翻转。
- 一个Zone要么4项齐全，要么完全省略。未知字段、部分字段、重复字段、占位符、非hex、错误长度及可执行Tcl被拒绝，不在错误中回显值。
- ATTACH_PASSWORD_FILE只用于给出明确迁移提示，运行时不再加载独立PSD1。维护的独立密码样本已移除；两个型号user_config.cfg内包含注释掉的KEY字段占位示例，无默认密码。
- 不再复制原始用户cfg。configuration/selected_input.cfg由已校验的模板ID、transport、speed、可选serial重新生成；不含任何KEY字段、原始注释或密码存在标记。
- InputSha256对这个重建副本的UTF8字节计算；Configuration.InputFingerprintScope=SanitizedConfiguration明确语义。密码变更不影响指纹，非密码连接参数变更会影响。模板ConfigSha256/ProfileSha256仍保留原用途。旧采集包不修改。
- 密码仍不在OS argv，不进入后端日志；认证时的日志抑制和先Tcl认证后GDB流程保持。SRAM本身可能含客户程序敏感数据，不声称原始内存已脱敏。

## 实际本地迁移

使用现有configs/user/hx280025_board.cfg，不新增另一份运行配置。先将旧引用指向的本地PSD1读入内存，构建同目录候选cfg，新解析器验证并逐项比较两个Zone全部8项。全部一致后原子替换原cfg，再重新解析、逐项核对，最后移除旧hx280025_password.psd1。未输出值，未保存含密码的备份或摘要。候选文件已被原子替换消耗，没有残留额外运行文件。

当前cfg PrepareOnly：Prepared/0，型号HX280025C_EDD，HardwareAccess=false；原独立文件不存在。configs/user仍由Git忽略，真实密码不纳入提交。

测试复制逻辑改为只复制维护的scripts与templates，创建空configs/user，不再把客户真实配置/凭据拷入临时夹具。清理了13份先前agent夹具configs/user下的同名独立密码副本：仅当内容逐项匹配当前两区密码、路径位于_dev/.../artifacts内且不是链接时才非递归移除。不修改任何captures/ELF/客户输出。

## 验证

输出位于_dev/hx2000_attach_debug/artifacts/20261106_inline_config，全部忽略：

- input_ps51/input_ps7：各20项通过，包含合法单/双Zone、0x/引号/无密码、非法格式/部分字段/重复/未知/执行语句/旧引用，以及独立SDK常量检查。
- 指纹测试：改变密码时原文件摘要变化，但脱敏内容和指纹不变，且不等于原文件摘要；改变速度时脱敏指纹变化。
- capture_ps51/capture_ps7：各8项模拟采集通过，覆盖双型号、不同Link Pointer、单区已开放、认证拒绝、缺密码、超时。逐文件检查模拟密钥不出现在捕获文本；注释中的模拟密钥也不出现在归档；归档副本SHA与manifest.InputSha256一致且Scope正确。
- 本地真实cfg只做PrepareOnly和字段迁移比较，不进行真实认证。

## 待接续

PC/SP与应用SRAM全零问题未解决，本轮没有重启硬件排查。下一步严格遵照fix_20261105_cross_zone_attach.md的已知运行状态接管测试，等待用户准备通知后再运行。不能将此次配置简化或离线回归视为板上现场有效性通过。

保留用户未提交的hx2800137/hx280025 launch及025 language.settings.xml。未修改IDE配置、演示应用或固件，未推送远端。
