# 配置基础（第 1 步）

- `templates/`：受维护的 OpenOCD 连接模板、芯片采集描述和可复制的用户参数样本。
- `user/`：用户从样本派生的命名参数文件，不直接执行 Tcl，不提交真实用户配置。

第 2 步的 capture.ps1 将支持直接选择 `templates/<chip>/attach.cfg`，或选择 `user/<board>.cfg`。同一型号的型号身份、SRAM、CSR 仍取自模板，不在用户文件重复定义。

目前仅完成配置阶段解析和范围/原厂来源检查。JTAG/cJTAG、CSR 可读性、全部 SRAM 可访问性、USB 接入无复位、后端退出保持 Halt 均未板上认证。

来源为两套用户工程自带的原厂 `config/haawking.cfg`、Flash/RAM 链接脚本及 `.haawking`：HX280025C EDD 与 HX2800137 EDE。描述文件候选 SRAM 合计分别为 44 KiB、32 KiB，不把例程栈段当作客户固定栈边界；更全面的芯片物理内存覆盖仍需可靠资料/硬件验证。额外厂商寄存器与未知内存地址不会自动扫描。

bank 描述保留厂商初始化所需元数据；不执行 init、probe、复位、解锁、擦写或分配 SRAM 工作区。GDB 编程和 memory-map 自动 probe 路径保持禁用。需要读 SRAM 的具体会话只在新采集端中实现。
