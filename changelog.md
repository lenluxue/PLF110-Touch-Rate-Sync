![PLF110 Touch-Rate-Sync](assets/IMG_20261003_094440.webp)

# Changelog

## v1.0.12

- 移除设备型号和项目号启动校验，删除 `device_check.sh`、`ALLOWED_MODELS` 和 `ALLOWED_PROJECTS`。
- 安装不再因机型或项目号不匹配而退出；文档同步说明只检查触控接口兼容性。

## v1.0.11

- 优化模块管理器显示的模块描述，改为面向用户的简短说明。

## v1.0.10

- 移除应用白名单：删除 `apps.txt`、`ONLY_FOR_LISTED_APPS` 和 `APP_LIST_FILE`。
- 移除前台应用查询逻辑，模块在屏幕亮起时对所有应用生效。
- 状态文件不再输出 `foreground` 和 `app_allowed`。
- 构建清单和 README 已同步移除白名单说明。

## v1.0.9

- Action 按钮改为音量键菜单：音量上/下移动选项，电源键确认。
- 菜单项：`2.5×`、`2×`、`1.5×`、`原厂`、`全局 360`、`打包诊断包`、`退出`。
- 选择结果写入 `/data/adb/touch_rate_sync/mode`，守护进程按模式计算目标值。
- 状态文件增加 `mode` 字段，诊断包增加运行模式信息。

## v1.0.8

- 失活/退出恢复写入失败不再误记为成功，后续周期继续重试；退出恢复增加读回校验。
- 启动前校验配置，非法值回落安全默认值并记录警告。
- 移除 BusyBox ash 不兼容的 `10#` 算术写法。
- 增加 `dumpsys display` 回退，避免 `cmd display get-displays` 失败时无法读取刷新率。
- Binder 就绪探测和触控命令使用显式 `/system/bin/timeout`。
- 卸载前核对 PID 确实属于本模块守护进程。
- 诊断临时目录使用 PID 唯一命名并在退出时清理；修复 `/dev/tcm_hbp*` 展开。
- 构建先写临时 ZIP 再原子替换。
- 新增映射与解析回归测试。

## v1.0.7

- 使用 KernelSU BusyBox standalone Shell 和内建解析，降低后台子进程开销。
- 默认 3 秒显示轮询、1.5 秒触控读回；保留写后校验、重试、设备校验、单实例锁和退出恢复。
- KernelSU 专版，需要 `/data/adb/ksu/bin/busybox`。

## v1.0.5

- 更新有效速率标签。

## v1.0.4

- 增加设备型号和项目号校验。
