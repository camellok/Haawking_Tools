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

本工具仅适用于未加密芯片。用户 cfg 只填写上述连接参数，使用前确认目标芯片未加密。本目录中的板卡配置默认由 Git 忽略。
