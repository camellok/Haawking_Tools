# HX2000 Attach Debug

用于客户样机长时间运行/试产停滞后的状态采集与离线分析。目标是不复位、不烧录、不修改客户程序，使用厂商工具链读取寄存器与可访问 SRAM；匹配 ELF 在事后用于函数、调用栈及全局/静态变量解析。

**当前为开发候选。未加密 HX280025C EDD 的 JTAG 组合已通过正常运行、软件停滞、寄存器/SRAM 采集、离线分析及退出保持 Halt 功能验证。HX2800137、cJTAG 和其他后端组合待测，电气层面的现场保持验收尚未完成。**

| 目录 | 职责 |
| --- | --- |
| scripts/ | capture.ps1、analyze.ps1 与内部实现 |
| configs/templates/ | HX2800137 EDE、HX280025 EDD 预置模板与采集描述 |
| configs/user/ | 用户基于模板形成的受限连接参数文件 |
| demos/ | 随工具提供、可移除的两个型号演示，共用一份应用代码 |
| docs/ | 正式工具使用和兼容性说明 |

[现场速查](docs/quick_start.md) · [采集](docs/capture.md) · [离线分析](docs/analyze.md) · [配置](configs/README.md) · [演示](demos/README.md) · [兼容性](docs/compatibility.md) · [板上验证](docs/hardware_validation.md)

使用 Windows PowerShell 5.1 或 Windows PowerShell 7 调用用户 IDE 自带厂商工具，不依赖 GDB Python，也不需要额外 Python/Node 运行环境。已通过的组合和待验证事项见兼容性说明。

本工具适用于未加密芯片。使用前确认目标芯片未加密。

运行环境以 HAAWKING_IDE_ROOT 指向用户 IDE，采集不要求 ELF，不要求客户程序定义任何专用变量或 Trap Handler。演示不是工具运行依赖。步骤、输出和限制见 [采集说明](docs/capture.md)。

采集和分析目录属于用户数据，可能包含客户程序状态，默认不应提交 Git。保留整个采集目录供支持人员复查。演示是工具使用的验证材料，不是客户固件例程或工具不可分离的依赖。
