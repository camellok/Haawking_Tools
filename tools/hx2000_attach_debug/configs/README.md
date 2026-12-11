# 配置基础（第 1 步）

- `templates/`：受维护的 OpenOCD 连接模板、芯片采集描述和可复制的用户参数样本。
- `user/`：用户从样本派生的命名参数文件，不直接执行 Tcl，不提交真实用户配置。

capture.ps1 支持直接选择 `templates/<chip>/attach.cfg`，或选择 `user/<board>.cfg`。型号身份、SRAM、CSR 取自模板。catalog.json 的 SHA256 检查用于发现误修改，不替代软件签名。

未加密 HX280025C EDD 的指定 JTAG 组合已通过 CSR、全部声明 SRAM 采集及退出保持 Halt 功能验证；HX2800137、cJTAG 和电气现场保持仍待测，详见 [板上验证](../docs/hardware_validation.md)。退出保持验证由文档记录，不需要用户填写认证字段。

来源为两套用户工程自带的原厂 `config/haawking.cfg`、Flash/RAM 链接脚本及 `.haawking`：HX280025C EDD 与 HX2800137 EDE。描述文件候选 SRAM 合计分别为 44 KiB、32 KiB，不把例程栈段当作客户固定栈边界；更全面的芯片物理内存覆盖仍需可靠资料/硬件验证。额外厂商寄存器与未知内存地址不会自动扫描。

bank 描述保留厂商初始化所需元数据；模板自身不执行 init、probe、复位、解锁、擦写或分配 SRAM 工作区。采集端显式启动 init 完成连接初始化，之后请求 Halt，再连接 GDB 读取状态。GDB 编程和 memory-map 自动 probe 路径保持禁用。USB 接入及厂商后端隐含行为仍需板上验证。

工具适用于未加密芯片。连接参数填写方法见 [用户配置](user/README.md)。
