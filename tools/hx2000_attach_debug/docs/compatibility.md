# 当前验证范围

状态日期：2026-10-27。当前为本地开发候选，没有板上认证组合，未发布 GitHub Release。

| 项目 | 已完成 | 尚未确认 |
| --- | --- | --- |
| Windows PowerShell 5.1 / PowerShell 7 | 本机 5.1.19041.6456 / 7.6.5 回归 | 企业受管客户环境、其他系统版本 |
| IDE 后端 | IDE 2.3.17 自带 OpenOCD V2.5.32 配置解析；GDB 12.1 真实离线解析 | 其他 IDE/后端版本及实际调试行为 |
| HX2800137 EDE / HX280025C EDD | 原厂 Debug 构建，两模式；32 KiB / 44 KiB 合成 SRAM 的采集→分析闭环 | 全部声明 SRAM 和 CSR 的实际可读性 |
| JTAG / cJTAG | 两模板配置解析 | 两芯片与具体 Probe、速率、transport 的板上组合 |
| 调用栈与对象 | 真实 demo ELF + 合成数据：停滞 5 层、正常状态 3 层；5 个对象 | 所有优化/异常现场和复杂类型 |
| 现场保持 | 脚本无 reset/erase/program/unlock/resume；退出有界 | USB 接入、初始化、后端退出是否实际无复位/保持 Halt |

配置内 ExitHaltVerified 均为 false，VerificationStatus 保留未板上认证状态；数据读全也返回 Partial。模拟服务使用本机回环端口，不能替代 Probe 验证。此前现场出现的 HAAWKING LINK 110V1-ISO 也尚未通过本版真实验证。

不扫描外设/未知地址。SRAM 来自用户原厂链接布局，不代表芯片资料和全部物理存储的最终确认。不同芯片修订、Probe、电源接线和 IDE 版本分别记录验证结果，不把某个组合推广至所有客户。

当前无需新增 Python、Node、C++ 运行库或 GDB Python。FullLanguage、脚本策略、厂商子进程、本机回环和输出文件权限需客户 IT 允许；本工具不修改执行策略、不要求默认管理员运行。离线 ELF 辅助分析仅需 GDB，不需要连接设备。

发布候选包含脚本、模板、说明及两个独立演示源码工程；不捆绑 IDE 工具链。开发过程中已验证移除 demos/_dev 后脚本独立工作。确认新的硬件组合后由维护者更新验证记录及模板，不能直接让客户改内部认证字段。
