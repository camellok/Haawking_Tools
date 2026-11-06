# 用户配置

从 `../templates/<chip>/user_config.cfg` 复制一份，按板卡命名，例如 `customer_board.cfg`。原始模板保持不变，用户配置不会随升级覆盖，也默认不进入 Git。

用户文件采用受限的 `.cfg` 语法，只允许空行、整行 `#` 注释和单行 `set` 字面量：

```tcl
set ATTACH_TEMPLATE hx280025_edd
set ATTACH_TRANSPORT jtag
set ATTACH_SPEED_KHZ 1000
# set ATTACH_ADAPTER_SERIAL "12345678"
```

`ATTACH_TEMPLATE` 必填，必须匹配已发布模板 ID；其他值可省略而采用模板默认。transport 仅接受模板声明的值，速度限制为 1–5000 kHz，序列号为受支持的字母、数字及 `._:-` 字符。不接受重复键、未知键、多条命令、变量替换、方括号求值、反斜杠转义、source 或其他 Tcl 代码。

采集入口在主机侧将这些内容解析为数据，再将受支持的参数交给已知模板。用户文件不会直接交给 OpenOCD 执行。不能把 IDE 下载 cfg 或整个 attach.cfg 复制到这里当作用户配置；需要新的芯片范围、Probe 驱动或执行流程时由维护者增加并验证模板。

加载器已实现。使用 `capture.ps1 -Config .\configs\user\customer_board.cfg`；加 `-PrepareOnly` 可检查配置和工具路径，不连接硬件。

## 带密码的芯片

0.4.0-dev 起只维护一个用户 cfg，连接参数和密码都写在里面，不再使用独立密码文件。下面展示字段名；将占位符替换为实际密码后使用，不要把真实密码贴到聊天或工单：

```tcl
set ATTACH_ZONE1_KEY0 KEY0_HERE
set ATTACH_ZONE1_KEY1 KEY1_HERE
set ATTACH_ZONE1_KEY2 KEY2_HERE
set ATTACH_ZONE1_KEY3 KEY3_HERE
set ATTACH_ZONE2_KEY0 KEY0_HERE
set ATTACH_ZONE2_KEY1 KEY1_HERE
set ATTACH_ZONE2_KEY2 KEY2_HERE
set ATTACH_ZONE2_KEY3 KEY3_HERE
```

每项是八位十六进制数，可带 `0x`、可加双引号，例如 `set ATTACH_ZONE1_KEY0 0x12345678`。占位符、非十六进制、位数不符、重复键、未知字段和同一 Zone 只填部分 KEY 都会被拒绝。Zone1/Zone2 独立配置；一个 Zone 要么四项都填，要么全部省略。完成影子/锁存初始化后仍受保护的 Zone 必须有对应密码，所有必要密码齐全才开始任何 KEY 写入。无需 KEY 即已开放的 Zone 可省略密码。

每个 CSMKEYx 内的最低有效位/字节在右侧：`0x12345678` 的最低有效字节是 `78`。芯片按小端存储时，地址递增对应字节 `78 56 34 12`，但 cfg 仍填 `12345678`，不做字节翻转。KEY0、KEY1、KEY2、KEY3 分别对应同编号寄存器，不将四项当作一个大整数倒序填写。

本目录默认不进入 Git。含密码的 cfg 不会原样复制到采集结果：`configuration/selected_input.cfg` 由校验过的型号、传输、速度和序列号重新生成，不包含 KEY 字段或原始注释；InputSha256 只对这个脱敏副本计算，InputFingerprintScope 为 SanitizedConfiguration。修改密码不会改变该指纹；它不验证密码正确性或密码身份。模板的 ConfigSha256/ProfileSha256 仍校验无密码的受维护文件。

PrepareOnly 检查字段格式，但不验证密码正确性，也不启动后端或连接板卡。敏感初始化开始后，后端命令和输出日志停止写入直至退出，避免延迟回显泄露凭据；结构化阶段、区域状态及采集数据仍保存。SRAM 原始文件本身可能包含客户程序保存的敏感信息，请按客户数据要求保管。

旧配置中的 ATTACH_PASSWORD_FILE 会明确报错，不再打开其引用的文件。迁移时按 KEY0..3 顺序把对应 Zone 的四个字符串填入 cfg，校验无误后移除旧引用和独立文件；不要同时保留两种写法。
