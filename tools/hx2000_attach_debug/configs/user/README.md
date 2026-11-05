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

从 `../templates/dcsm_password.example.psd1` 复制到本目录，例如 `hx280025_password.psd1`，在本地填写密码；不要将密码贴到聊天或工单。再在用户 cfg 中加入：

```tcl
set ATTACH_PASSWORD_FILE hx280025_password.psd1
```

只允许同目录的简单 `.psd1` 文件名，不允许路径、变量或 Tcl。文件中的每个 Zone 必须包含四个带引号的八位十六进制字符串，不写 `0x`，顺序对应 CSMKEY0、CSMKEY1、CSMKEY2、CSMKEY3，不倒序、不按字节翻转。模板占位符会被拒绝。Zone1/Zone2 独立配置；采集要求两个 Zone 都开放，因此完成影子/锁存初始化后两个 Zone 都受保护时，必须填写两套密码，不会在缺少第二套密码时先写入第一套 KEY。初始化本身只有读取操作；无需 KEY 即已开放的 Zone 可省略密码。

本目录默认不进入 Git。密码文件不会复制到采集结果，也不保存其摘要；所选 cfg 副本仅含文件名引用。PrepareOnly 检查密码文件格式但不验证密码正确性，也不连接板卡。认证开始后，后端命令和输出日志停止写入直至进程退出，避免延迟回显泄露凭据；结构化阶段、区域状态及采集数据仍保存。SRAM 原始文件本身可能包含客户程序保存的敏感信息，请按客户数据要求保管。
