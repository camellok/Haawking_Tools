# 现场操作速查

当前是待板上验收的开发候选，先在专用演示板完成 [验证步骤](hardware_validation.md)。客户使用已有固件时不需要演示工程或 ELF。

使用前确认目标芯片未加密。研发已确认加密芯片无法通过当前方式进行现场调试采集。

1. 保持样机独立供电，Probe 预先物理连接，USB 暂不接电脑。
2. 样机发生停止工作后再接 Probe USB；不要复位、断电或启动 IDE 下载调试。
3. 进入工具目录，设置 IDE 路径，选择正确的预置配置。HX2800137 选择对应 hx2800137 目录；需要改速度/传输/序列号时用 configs/user 派生配置。

```powershell
$env:HAAWKING_IDE_ROOT = 'D:\Haawking-IDE-2.3.17'
.\scripts\capture.ps1 -Config .\configs\templates\hx280025\attach.cfg -PrepareOnly
.\scripts\capture.ps1 -Config .\configs\templates\hx280025\attach.cfg -Output .\captures\现场_001
$LASTEXITCODE
```

输出目录必须是新目录。PrepareOnly 不接触硬件；正式采集会 Halt。运行中观察阶段、字节数和无进展倒计时；默认连续 120 秒无有效进展才结束等待，之后有界清理并返回。不要因为界面处于等待阶段就反复按 Ctrl+C。

4. 保留整个采集目录。完整采集、退出前确认 Halt 且后端清理成功、无读回异常警告时返回 0（Complete）；缺项或读回警告返回 1（Partial）。返回 2 也可能有可用数据，查看 summary.txt 与 manifest.json。
5. 把目录交给支持人员，或在本机/另一电脑离线分析：

```powershell
.\scripts\analyze.ps1 -Capture .\captures\现场_001
# 有对应 ELF 时，进一步解析函数、栈和对象。
.\scripts\analyze.ps1 -Capture .\captures\现场_001 -Elf .\客户固件.elf -Variable g_status
```

无 ELF 基础分析不需要 IDE。ELF 由提供者确认匹配，布局相容不证明固件身份。变量仅接受全局/文件静态对象名称；结构体/数组查询整个对象，不输入表达式。结果写到独立新目录，详细内容见 report.txt/report.json。

采集后目标预期保持 Halt，不由工具自动继续运行；已验证范围见板上验证记录。CSR 不是故障原因定论。完整 SRAM 及分析副本可能含客户数据，传递前按客户要求处理。

详细说明：[采集](capture.md) · [离线分析](analyze.md) · [兼容性](compatibility.md) · [演示](../demos/README.md)。
